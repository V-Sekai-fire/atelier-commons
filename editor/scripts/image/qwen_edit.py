# SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
# SPDX-License-Identifier: MIT
"""Make or edit one image on this computer with Qwen-Image-Edit-2511.

The image model behind hair designs and lip relief: a prompt and up to three
input images in, one PNG out. The denoiser is the 4-bit GGUF build with the
4-step Lightning LoRA; the text encoder and VAE are the publisher's own files.
It needs an NVIDIA GPU: --probe reports the device, and --serve refuses the CPU.

    qwen_edit.py --probe --root DIR
    qwen_edit.py --serve --root DIR

DIR holds the files Companion downloaded and verified (see
services/local-image-assets.mjs): the diffusers folder `qwen/`, the GGUF file
and the LoRA file. --serve reads one JSON request per line on stdin,

    {"id": "...", "prompt": "...", "images": ["in.png"], "width": 1024,
     "height": 1024, "seed": 1289, "out": "out.png"}

and answers one JSON line on stdout: {"id": "...", "ok": true, "seconds": 31.2}
or {"id": "...", "error": "..."}. Image paths are files in the job folder
Companion owns. Loading takes over a minute, so the process is kept between
requests; closing stdin ends it.
"""
import contextlib
import json
import math
import os
import sys
import time
from pathlib import Path

GGUF = "qwen-image-edit-2511-Q4_K_M.gguf"
LORA = "Qwen-Image-Edit-2511-Lightning-4steps-V1.0-bf16.safetensors"
STEPS = 4
SIDES = range(256, 1537)
MAX_INPUTS = 3


@contextlib.contextmanager
def stdout_to_stderr():
    """The JSON replies own stdout. Libraries print there while they load, some
    from native code, so point the descriptor at stderr for that time."""
    sys.stdout.flush()
    saved = os.dup(1)
    os.dup2(2, 1)
    try:
        yield
    finally:
        sys.stdout.flush()
        os.dup2(saved, 1)
        os.close(saved)


def expected(root):
    """Presence by size, from the manifest Companion wrote beside the files.
    Their SHA-256 was checked when they were downloaded; hashing 31 GB again on
    every start would take longer than the load."""
    manifest = json.loads((root / "manifest.json").read_text())
    for item in manifest["files"]:
        path = root / item["path"]
        if not path.is_file() or path.stat().st_size != item["bytes"]:
            raise ValueError(
                "Image model file is missing or the wrong size: " + item["path"]
            )


def load(root):
    import torch
    from diffusers import (
        FlowMatchEulerDiscreteScheduler,
        GGUFQuantizationConfig,
        QwenImageEditPlusPipeline,
        QwenImageTransformer2DModel,
    )

    if not torch.cuda.is_available():
        return None, "cpu"
    dtype = torch.bfloat16
    repo = str(root / "qwen")
    transformer = QwenImageTransformer2DModel.from_single_file(
        str(root / GGUF),
        quantization_config=GGUFQuantizationConfig(compute_dtype=dtype),
        torch_dtype=dtype,
        config=repo,
        subfolder="transformer",
        local_files_only=True,
    )
    # The schedule the Lightning LoRA was distilled for (from its model card).
    scheduler = FlowMatchEulerDiscreteScheduler.from_config(
        {
            "base_image_seq_len": 256,
            "base_shift": math.log(3),
            "invert_sigmas": False,
            "max_image_seq_len": 8192,
            "max_shift": math.log(3),
            "num_train_timesteps": 1000,
            "shift": 1.0,
            "shift_terminal": None,
            "stochastic_sampling": False,
            "time_shift_type": "exponential",
            "use_beta_sigmas": False,
            "use_dynamic_shifting": True,
            "use_exponential_sigmas": False,
            "use_karras_sigmas": False,
        }
    )
    pipe = QwenImageEditPlusPipeline.from_pretrained(
        repo,
        transformer=transformer,
        scheduler=scheduler,
        torch_dtype=dtype,
        local_files_only=True,
    )
    pipe.load_lora_weights(str(root), weight_name=LORA, local_files_only=True)
    # The parts take turns on the card: together they do not fit in 24 GB.
    pipe.enable_model_cpu_offload()
    pipe.set_progress_bar_config(disable=True)
    return pipe, "cuda"


def generate(pipe, request, folder):
    import torch
    from PIL import Image

    prompt = request.get("prompt")
    width, height = request.get("width", 1024), request.get("height", 1024)
    names = request.get("images", [])
    if not isinstance(prompt, str) or not prompt.strip() or len(prompt) > 6000:
        raise ValueError("Invalid prompt")
    if width not in SIDES or height not in SIDES or width % 16 or height % 16:
        raise ValueError("Invalid image size")
    if not isinstance(names, list) or len(names) > MAX_INPUTS:
        raise ValueError("Too many input images")

    def inside(name):
        # Only bare file names in the job folder: no paths from the request.
        if not isinstance(name, str) or Path(name).name != name:
            raise ValueError("Invalid image name")
        return folder / name

    images = [Image.open(inside(n)).convert("RGB") for n in names]
    # The model edits; with nothing to edit it paints on a plain canvas.
    if not images:
        images = [Image.new("RGB", (width, height), (200, 200, 200))]
    seed = int(request.get("seed", 0)) & 0x7FFFFFFF
    image = pipe(
        image=images,
        prompt=prompt,
        negative_prompt=" ",
        true_cfg_scale=1.0,
        width=width,
        height=height,
        num_inference_steps=STEPS,
        generator=torch.Generator("cpu").manual_seed(seed),
    ).images[0]
    image.save(inside(request.get("out", "")), "PNG")


def reply(message):
    sys.stdout.write(json.dumps(message) + "\n")
    sys.stdout.flush()


def main(argv):
    args = dict(zip(argv[1::2], argv[2::2]))
    if argv[:1] not in (["--probe"], ["--serve"]) or not {"--root"} <= set(args) <= {
        "--root",
        "--jobs",
    }:
        sys.exit("Usage: qwen_edit.py --probe|--serve --root DIR [--jobs DIR]")
    root = Path(args["--root"])
    expected(root)
    with stdout_to_stderr():
        pipe, backend = load(root)
    if argv[0] == "--probe":
        if backend == "cuda":
            # One small image through every part: text encoder, denoiser, VAE.
            import tempfile

            with tempfile.TemporaryDirectory() as tmp, stdout_to_stderr():
                generate(
                    pipe,
                    {
                        "prompt": "A plain gray square.",
                        "width": 256,
                        "height": 256,
                        "out": "probe.png",
                    },
                    Path(tmp),
                )
                if (Path(tmp) / "probe.png").stat().st_size < 100:
                    raise ValueError("Image model failed its self-test")
        reply({"backend": backend})
        return
    if backend != "cuda":
        sys.exit("The local image model needs an NVIDIA GPU")
    folder = Path(args.get("--jobs", "."))
    reply({"ready": True})
    for line in sys.stdin:
        if not line.strip():
            continue
        request = {}
        try:
            request = json.loads(line)
            started = time.time()
            with stdout_to_stderr():
                generate(pipe, request, folder)
            reply(
                {
                    "id": request.get("id"),
                    "ok": True,
                    "seconds": round(time.time() - started, 1),
                }
            )
        except Exception as error:  # one bad request must not end the worker
            reply(
                {
                    "id": request.get("id") if isinstance(request, dict) else None,
                    "error": str(error)[:300],
                }
            )


if __name__ == "__main__":
    main(sys.argv[1:])

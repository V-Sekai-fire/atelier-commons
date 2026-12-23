# SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
# SPDX-License-Identifier: MIT
"""Bake a voice into face curves with NVIDIA Audio2Face-3D v3.0.

stdin: mono 16 kHz float32 PCM. stdout: one FAC2 record.
The network moves the skin of a performer's face. Its window, state and constant
noise follow NVIDIA's Audio2Face-3D SDK (MIT). Each frame is then solved onto the
performer's own ARKit shapes, whose names both of the editor's faces share. The
shape files lie beside the network.
"""
import contextlib
import hashlib
import io
import json
import os
from pathlib import Path
import struct
import sys

import numpy as np

RATE, FPS = 16000, 60
WINDOW, HOP = RATE, RATE // 2  # One second in, its middle half second out.
LEAD = RATE // 4  # The part of a window before its middle.
FRAMES, KEEP = 60, slice(15, 45)
SKIN, GEOMETRY = 72006, 88831  # The skin comes first in the predicted geometry.
OUT_FPS, OUT_HOP = 50, 320

ACTORS = ("Claire", "James", "Mark")
EMOTIONS = (
    "amazement anger cheekiness disgust fear grief joy outofbreath pain sadness"
).split()
# The performances the editor offers, by the ids in services/performances.mjs.
PERFORMANCES = {
    "tender": ("Claire", "fear"),
    "uplifting": ("Mark", "amazement"),
    "soulful": ("Mark", "pain"),
    "playful": ("Mark", "cheekiness"),
    "gritty": ("Mark", "disgust"),
}

# The shape file of each performer, from services/lipsync.mjs.
SHAPES = {
    "Claire": "bcb1fde2c7384fe9ec3cf9932b0fdeeda01fe4a1e42bba3817bba14e7f1716d3",
    "Mark": "a13234c0fa07e5c3bea3b2f4ad1d5c17fcec5482285607a2c3cd79099ed81297",
}
RIDGE = 0.01

# ARKit shape -> Unified Expressions shapes (VRCFaceTracking names). One shape
# can drive several. These are the poses that NVIDIA's solver settings switch on,
# without mouthClose: it means a different thing on every rig, and the jaw and
# lips describe the same mouth without it.
UNIFIED = {
    "browDownLeft": ["BrowLowererLeft", "BrowPinchLeft"],
    "browDownRight": ["BrowLowererRight", "BrowPinchRight"],
    "browInnerUp": ["BrowInnerUpLeft", "BrowInnerUpRight"],
    "browOuterUpLeft": ["BrowOuterUpLeft"],
    "browOuterUpRight": ["BrowOuterUpRight"],
    "cheekPuff": ["CheekPuffLeft", "CheekPuffRight"],
    "cheekSquintLeft": ["CheekSquintLeft"],
    "cheekSquintRight": ["CheekSquintRight"],
    "eyeBlinkLeft": ["EyeClosedLeft"],
    "eyeBlinkRight": ["EyeClosedRight"],
    "eyeSquintLeft": ["EyeSquintLeft"],
    "eyeSquintRight": ["EyeSquintRight"],
    "eyeWideLeft": ["EyeWideLeft"],
    "eyeWideRight": ["EyeWideRight"],
    "jawForward": ["JawForward"],
    "jawOpen": ["JawOpen"],
    "mouthDimpleLeft": ["MouthDimpleLeft"],
    "mouthDimpleRight": ["MouthDimpleRight"],
    "mouthFrownLeft": ["MouthFrownLeft"],
    "mouthFrownRight": ["MouthFrownRight"],
    "mouthFunnel": [
        "LipFunnelUpperLeft",
        "LipFunnelUpperRight",
        "LipFunnelLowerLeft",
        "LipFunnelLowerRight",
    ],
    "mouthLowerDownLeft": ["MouthLowerDownLeft"],
    "mouthLowerDownRight": ["MouthLowerDownRight"],
    "mouthPressLeft": ["MouthPressLeft"],
    "mouthPressRight": ["MouthPressRight"],
    "mouthPucker": [
        "LipPuckerUpperLeft",
        "LipPuckerUpperRight",
        "LipPuckerLowerLeft",
        "LipPuckerLowerRight",
    ],
    "mouthRollLower": ["LipSuckLowerLeft", "LipSuckLowerRight"],
    "mouthRollUpper": ["LipSuckUpperLeft", "LipSuckUpperRight"],
    "mouthShrugLower": ["MouthRaiserLower"],
    "mouthShrugUpper": ["MouthRaiserUpper"],
    "mouthSmileLeft": ["MouthCornerPullLeft", "MouthCornerSlantLeft"],
    "mouthSmileRight": ["MouthCornerPullRight", "MouthCornerSlantRight"],
    "mouthStretchLeft": ["MouthStretchLeft"],
    "mouthStretchRight": ["MouthStretchRight"],
    "mouthUpperUpLeft": ["MouthUpperUpLeft"],
    "mouthUpperUpRight": ["MouthUpperUpRight"],
    "noseSneerLeft": ["NoseSneerLeft"],
    "noseSneerRight": ["NoseSneerRight"],
}


def predict(s, x, actor, emotion):
    """Yield the skin's offsets from the neutral face, half a second at a time."""
    identity = np.zeros((1, len(ACTORS)), np.float32)
    identity[0, ACTORS.index(actor)] = 1
    mood = np.zeros((1, 30, len(EMOTIONS)), np.float32)
    mood[..., EMOTIONS.index(emotion)] = 1
    # One fixed noise, as the SDK does, so repeated bakes of a recording match.
    noise = np.random.default_rng(0).standard_normal(
        (1, 3, FRAMES, GEOMETRY), dtype=np.float32
    )
    # What stays the same is sent to the GPU once. The noise alone is 64 MB.
    import onnxruntime as ort

    device = "cuda" if s.get_providers()[0] == "CUDAExecutionProvider" else "cpu"
    fixed = {
        name: ort.OrtValue.ortvalue_from_numpy(value, device, 0)
        for name, value in (("identity", identity), ("emotion", mood), ("noise", noise))
    }
    state = ort.OrtValue.ortvalue_from_numpy(
        np.zeros((2, 2, 1, 256), np.float32), device, 0
    )
    padded = np.pad(x, (LEAD, WINDOW + HOP))
    for start in range(0, len(x), HOP):
        run = s.io_binding()
        run.bind_cpu_input("window", padded[None, start : start + WINDOW])
        for name, value in (*fixed.items(), ("input_latents", state)):
            run.bind_ortvalue_input(name, value)
        run.bind_output("prediction", "cpu")
        run.bind_output("output_latents", device)
        s.run_with_iobinding(run)
        geometry, state = run.get_outputs()
        yield geometry.numpy()[0, KEEP, :SKIN]


def load_shapes(model, actor):
    """The solve's inputs: names, vertices, the shapes there and their Gram matrix."""
    data = Path(model).with_name(f"audio2face_3d_v3_{actor.lower()}.npz").read_bytes()
    if hashlib.sha256(data).hexdigest() != SHAPES[actor]:
        raise ValueError("Voice shapes failed their checksum")
    names = list(UNIFIED)
    with np.load(io.BytesIO(data)) as z:
        points = z["frontalMask"]
        project = np.stack([z[n][points].ravel() for n in names])
    gram = project.astype(np.float64) @ project.T
    gram += RIDGE * np.trace(gram) / len(gram) * np.eye(len(gram))
    return names, points, project, gram


def solve(gram, target, rounds=200):
    """Bounded least squares by coordinate descent: weights stay in 0..1."""
    w = np.zeros_like(target)
    for _ in range(rounds):
        moved = 0.0
        for j in range(len(gram)):
            new = np.clip(w[j] + (target[j] - gram[j] @ w) / gram[j, j], 0, 1)
            moved = max(moved, float(np.abs(new - w[j]).max(initial=0)))
            w[j] = new
        if moved < 1e-3:
            break
    return w


def mirror(names, w):
    """Average each left and right pair, as NVIDIA's solver settings ask."""
    at = {n: i for i, n in enumerate(names)}
    for n, i in at.items():
        j = at.get(n[:-4] + "Right") if n.endswith("Left") else None
        if j is not None:
            w[i] = w[j] = (w[i] + w[j]) / 2
    return w


def blink(names, w, seed=0x1A3E):
    """The network rarely shuts the eyes. Add a blink every 2 to 5 seconds from a
    fixed seed: shut in 80 ms, open in 170 ms. A wider lid motion always wins."""
    rng = np.random.default_rng(seed)
    shut, reopen = round(0.08 * FPS), round(0.17 * FPS)
    curve = np.concatenate(
        [np.linspace(0, 1, shut + 1)[1:], np.linspace(1, 0, reopen + 1)[1:]]
    )
    curve = curve * curve * (3 - 2 * curve)
    lids = [names.index("eyeBlinkLeft"), names.index("eyeBlinkRight")]
    start = int(rng.uniform(1, 3) * FPS)
    while start + len(curve) <= w.shape[1]:
        part = w[:, start : start + len(curve)]
        for lid in lids:
            part[lid] = np.maximum(part[lid], curve)
        start += int(rng.uniform(2, 5) * FPS)
    return w


def animate(s, model, x, performance):
    """Weights [shape, frame] at 60 fps for one of PERFORMANCES."""
    actor, emotion = PERFORMANCES[performance]
    names, points, project, gram = load_shapes(model, actor)
    # Only the vertices the solve reads are kept from each half second.
    target = [
        project @ skin.reshape(len(skin), -1, 3)[:, points].reshape(len(skin), -1).T
        for skin in predict(s, x, actor, emotion)
    ]
    w = solve(gram, np.concatenate(target, 1).astype(np.float64))
    return names, blink(names, mirror(names, w))


def to_unified(names, w, samples):
    """60 fps ARKit weights -> 50 fps Unified Expressions shapes."""
    t = np.minimum(np.arange(samples // OUT_HOP) / OUT_FPS, (w.shape[1] - 1) / FPS)
    src = np.arange(w.shape[1]) / FPS
    shapes, cols = [], []
    for name, curve in zip(names, w):
        for shape in UNIFIED[name]:
            shapes.append(shape)
            cols.append(np.interp(t, src, curve))
    return shapes, np.clip(np.stack(cols, 1), 0, 1)


def fac2(names, values, samples):
    """FAC1's layout. The new magic says that the jaw channel opens the jaw, so
    the player does not have to work it out from the lips."""
    active = np.flatnonzero(np.any(values > 0, axis=0))
    header = json.dumps([names[i] for i in active], separators=(",", ":")).encode()
    body = np.rint(values[:, active] * 65535).astype("<u2").tobytes()
    return (
        struct.pack("<4sIII", b"FAC2", samples, len(header), len(active))
        + header
        + body
    )


@contextlib.contextmanager
def stdout_to_stderr():
    """The baked record owns stdout. ONNX Runtime's CUDA loader prints there, from
    native code, when a GPU cannot start, so point the descriptor at stderr."""
    sys.stdout.flush()
    saved = os.dup(1)
    os.dup2(2, 1)
    try:
        yield
    finally:
        sys.stdout.flush()
        os.dup2(saved, 1)
        os.close(saved)


def session(model, digest):
    with open(model, "rb") as f:
        data = f.read()
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError("Voice model failed its checksum")
    import onnxruntime as ort

    options = ort.SessionOptions()
    options.log_severity_level = 3
    # The CUDA runtime carries its CUDA and cuDNN libraries as PyPI wheels. The
    # CPU runtime has no CUDA provider, and a GPU that cannot start falls back.
    want = ["CUDAExecutionProvider", "CPUExecutionProvider"]
    have = ort.get_available_providers()
    with stdout_to_stderr():
        if want[0] in have and hasattr(ort, "preload_dlls"):
            ort.preload_dlls()
        s = ort.InferenceSession(
            data, options, providers=[p for p in want if p in have]
        )
    backend = "cuda" if s.get_providers()[0] == want[0] else "cpu"
    return s, backend


def bake(s, model, x, performance):
    names, w = animate(s, model, x, performance)
    return fac2(*to_unified(names, w, len(x)), len(x))


def main(argv):
    args = dict(zip(argv[1::2], argv[2::2]))
    performance = args.pop("--performance", "tender")
    if (
        argv[:1] not in (["--pcm"], ["--probe"])
        or set(args) != {"--model", "--sha256"}
        or performance not in PERFORMANCES
    ):
        sys.exit(
            "Usage: a2f.py --pcm|--probe --model FILE --sha256 HEX [--performance ID]"
        )
    s, backend = session(args["--model"], args["--sha256"])
    if argv[0] == "--probe":
        record = bake(s, args["--model"], np.zeros(3200, np.float32), performance)
        assert record[:4] == b"FAC2" and struct.unpack_from("<I", record, 4)[0] == 3200
        print(json.dumps({"backend": backend}))
        return
    # Only mono 16 kHz PCM crosses the loopback connection. No user paths.
    x = np.frombuffer(sys.stdin.buffer.read(), dtype="<f4")
    if not OUT_HOP <= len(x) <= RATE * 600 or not np.isfinite(x).all():
        raise ValueError("Invalid PCM")
    sys.stdout.buffer.write(bake(s, args["--model"], x, performance))


if __name__ == "__main__":
    main(sys.argv[1:])

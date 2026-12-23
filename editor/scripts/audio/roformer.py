# SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
# SPDX-License-Identifier: MIT
"""Isolate the vocal stem from a music mix with a Mel-Band RoFormer ONNX model.

stdin: interleaved stereo float32 PCM at RATE (the editor decodes the uploaded
file to this). stdout: mono 16 kHz float32 PCM of the vocal stem, ready for the
LAM-A2E lip-sync bake (scripts/speech/lam.py), so the separation and lip-sync
stages chain with no extra resampling.

The graph holds the network only. It takes the STFT of one 8 s stereo segment,
`stft` [1, 2, 1025, 801, 2] (channel, bin, frame, real and imaginary), and
returns the STFT of the vocals, `vocals_stft`, in the same shape. The transform
and its inverse are here, in NumPy, and match torch.stft as the model was
trained: 2048-point periodic Hann window, hop 441, centered with reflect padding.

The model runs under onnxruntime on the CUDA provider only. On the CPU it is far
slower than real time, so --pcm refuses to run there and --probe reports "cpu",
which Companion treats as not installed. The weights are verified by SHA-256
before the session is created.
"""
import hashlib
import json
import sys

import numpy as np

RATE = 44100  # the model's rate, and the rate the editor decodes the mix to
OUT_RATE = 16000  # the voice model's input rate (mono)
N_FFT = 2048
HOP = 441
SEGMENT = 352800  # samples per run: 8 s, 801 frames
STEP = SEGMENT // 2  # segments overlap by half and cross-fade
INPUT_NAME = "stft"
OUTPUT_NAME = "vocals_stft"

WINDOW = (0.5 - 0.5 * np.cos(2 * np.pi * np.arange(N_FFT) / N_FFT)).astype(np.float32)


def stft(x):
    """x: float32 [channels, samples] -> [channels, bins, frames, 2]."""
    pad = N_FFT // 2
    x = np.pad(x, ((0, 0), (pad, pad)), mode="reflect")
    frames = 1 + (x.shape[1] - N_FFT) // HOP
    index = np.arange(N_FFT)[None, :] + HOP * np.arange(frames)[:, None]
    spec = np.fft.rfft(x[:, index] * WINDOW, axis=-1)  # [channels, frames, bins]
    spec = spec.transpose(0, 2, 1)
    return np.stack((spec.real, spec.imag), axis=-1).astype(np.float32)


def istft(spec, length):
    """spec: [channels, bins, frames, 2] -> float32 [channels, length]."""
    z = (spec[..., 0] + 1j * spec[..., 1]).transpose(0, 2, 1)
    frames = np.fft.irfft(z, n=N_FFT, axis=-1) * WINDOW  # [channels, frames, n_fft]
    count = frames.shape[1]
    total = N_FFT + HOP * (count - 1)
    out = np.zeros((frames.shape[0], total), np.float64)
    norm = np.zeros(total, np.float64)
    square = WINDOW.astype(np.float64) ** 2
    for i in range(count):
        out[:, i * HOP : i * HOP + N_FFT] += frames[:, i]
        norm[i * HOP : i * HOP + N_FFT] += square
    pad = N_FFT // 2
    out = out[:, pad : pad + length] / np.maximum(norm[pad : pad + length], 1e-11)
    return out.astype(np.float32)


def session(model, digest):
    with open(model, "rb") as f:
        data = f.read()
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError("Separation model failed its checksum")
    import onnxruntime as ort

    # The CUDA and cuDNN libraries come from PyPI wheels in this environment.
    if hasattr(ort, "preload_dlls"):
        ort.preload_dlls()
    options = ort.SessionOptions()
    options.log_severity_level = 3
    want = ["CUDAExecutionProvider", "CPUExecutionProvider"]
    have = ort.get_available_providers()
    providers = [p for p in want if p in have] or ["CPUExecutionProvider"]
    s = ort.InferenceSession(data, options, providers=providers)
    backend = "cuda" if s.get_providers()[0] == "CUDAExecutionProvider" else "cpu"
    return s, backend


def segment(s, block):
    """block: float32 [2, SEGMENT] -> the vocals of that segment, same shape."""
    out = s.run([OUTPUT_NAME], {INPUT_NAME: stft(block)[None]})[0][0]
    return istft(out, SEGMENT)


def separate(s, stereo):
    """stereo: float32 [2, samples] at RATE -> vocals [2, samples]. Segments
    overlap by half under a raised-cosine fade, so their seams are inaudible.
    The ends are reflected out by the overlap so that every sample is covered by
    two segments."""
    n = stereo.shape[1]
    border = SEGMENT - STEP
    mode = "reflect" if n > border else "constant"
    x = np.pad(stereo, ((0, 0), (border, border)), mode=mode)
    total = x.shape[1]
    out = np.zeros((2, total), np.float32)
    weight = np.zeros(total, np.float32)
    fade = (
        0.5 - 0.5 * np.cos(2 * np.pi * (np.arange(SEGMENT) + 0.5) / SEGMENT)
    ).astype(np.float32)
    start = 0
    while True:
        block = x[:, start : start + SEGMENT]
        have = block.shape[1]
        if have < SEGMENT:
            block = np.pad(block, ((0, 0), (0, SEGMENT - have)))
        out[:, start : start + have] += segment(s, block)[:, :have] * fade[:have]
        weight[start : start + have] += fade[:have]
        if start + SEGMENT >= total:
            break
        start += STEP
    out /= np.maximum(weight, 1e-6)
    return out[:, border : border + n]


def run(s, pcm):
    from scipy.signal import resample_poly

    stereo = np.frombuffer(pcm, dtype="<f4").reshape(-1, 2).T
    if not np.isfinite(stereo).all():
        raise ValueError("Invalid PCM")
    mono = separate(s, np.ascontiguousarray(stereo)).mean(axis=0)
    return resample_poly(mono, OUT_RATE // 100, RATE // 100).astype("<f4")


def main(argv):
    args = dict(zip(argv[1::2], argv[2::2]))
    if argv[:1] not in (["--pcm"], ["--probe"]) or set(args) != {"--model", "--sha256"}:
        sys.exit("Usage: roformer.py --pcm|--probe --model FILE --sha256 HEX")
    s, backend = session(args["--model"], args["--sha256"])
    if argv[0] == "--probe":
        # One silent segment through the model: the session loads, the provider
        # resolves and the graph takes and returns the shapes this file expects.
        # Without a GPU only the provider is reported.
        if backend == "cuda":
            out = segment(s, np.zeros((2, SEGMENT), np.float32))
            if out.shape != (2, SEGMENT) or not np.isfinite(out).all():
                raise ValueError("Separation model failed its self-test")
        print(json.dumps({"backend": backend}))
        return
    if backend != "cuda":
        sys.exit("Vocal separation needs an NVIDIA GPU")
    pcm = sys.stdin.buffer.read()
    if len(pcm) % 8 or not (8 <= len(pcm) <= RATE * 8 * 600):
        raise ValueError("Expected interleaved stereo float32 PCM")
    sys.stdout.buffer.write(run(s, pcm).tobytes())


if __name__ == "__main__":
    main(sys.argv[1:])

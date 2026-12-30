# SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
# SPDX-License-Identifier: MIT
"""Run the Lean-emitted neighbourhood attention kernel (na2d.slang) from PyTorch through slangpy.

na2d(q, k, v, kernel_size, dilation): q and k are [B, H, W, heads, d], v is [B, H, W, heads, dv], as NATTEN's na2d
takes them. The kernel itself is emitted from Lean (Na2d.lean, LeanSlang); nothing here does arithmetic on the data.
"""
import os
from pathlib import Path

import numpy as np
import slangpy as spy
import torch

_state = {}


def _kernel(name="na2d"):
    key = (name, os.environ.get("NA2D_DEVICE", "automatic"))
    if key not in _state:
        folder = Path(os.environ.get("NA2D_SLANG_DIR", Path(__file__).resolve().parent))
        device = spy.Device(
            type=getattr(spy.DeviceType, key[1]),
            compiler_options={"include_paths": [folder]},
        )
        program = device.load_program(str(folder / (name + ".slang")), ["main"])
        _state[key] = (device, device.create_compute_kernel(program))
    return _state[key]


def na2d(q, k, v, kernel_size, dilation=1, scale=None, kernel="na2d"):
    # Batches and heads do not interact. A tensor past the largest buffer the device holds is run one batch and one
    # head at a time; one head of the upsampler's largest call is 1 GiB.
    limit = int(os.environ.get("NA2D_MAX_BYTES", 0)) or 2**30
    if v.numel() * 4 > limit and (q.shape[0] > 1 or q.shape[3] > 1):
        rows = [
            torch.cat(
                [
                    na2d(
                        q[b : b + 1, :, :, h : h + 1],
                        k[b : b + 1, :, :, h : h + 1],
                        v[b : b + 1, :, :, h : h + 1],
                        kernel_size,
                        dilation,
                        scale,
                        kernel,
                    )
                    for h in range(q.shape[3])
                ],
                dim=3,
            )
            for b in range(q.shape[0])
        ]
        return torch.cat(rows, dim=0)
    device, compute = _kernel(kernel)
    B, H, W, heads, d = q.shape
    dv = v.shape[-1]
    kh, kw = (
        (kernel_size, kernel_size)
        if isinstance(kernel_size, int)
        else tuple(kernel_size)
    )
    dlh, dlw = (dilation, dilation) if isinstance(dilation, int) else tuple(dilation)
    # PyTorch and this device share one card: give back what PyTorch only holds in its cache first.
    if torch.cuda.is_available():
        torch.cuda.empty_cache()
    if os.environ.get("NA2D_LOG"):
        free, total = torch.cuda.mem_get_info() if torch.cuda.is_available() else (0, 0)
        print(
            f"na2d: q {tuple(q.shape)} v {tuple(v.shape)} kernel {(kh, kw)} dilation {(dlh, dlw)} | value bytes {v.numel() * 4 / 2**20:.0f} MiB | card free {free / 2**30:.1f} of {total / 2**30:.1f} GiB",
            flush=True,
        )
    usage = spy.BufferUsage.shader_resource
    # The buffers are kept and reused: one call holds about 2.5 GiB at the upsampler's size, and a fresh set per
    # call is not released in time on a card PyTorch is also using.
    pool = _state.setdefault(("buffers", id(device)), {})

    def held(name, nbytes, extra=0):
        if pool.get(name) is None or pool[name].size != nbytes:
            pool[name] = device.create_buffer(
                size=nbytes, struct_size=4, usage=usage | extra
            )
        return pool[name]

    def ro(name, t):
        # One flat, owned, C-ordered float32 array: slangpy rejects views and non-contiguous data.
        a = np.array(
            t.detach().to(torch.float32).cpu().contiguous().numpy(),
            dtype=np.float32,
            order="C",
        ).reshape(-1)
        b = held(name, a.nbytes)
        # In 64 MiB pieces, each submitted before the next: one upload of the whole 1 GiB value tensor is refused
        # inside the pipeline, where PyTorch holds most of the machine's memory.
        step = 64 * 2**20
        for off in range(0, a.nbytes, step):
            enc = device.create_command_encoder()
            enc.upload_buffer_data(b, off, a[off // 4 : (off + step) // 4])
            device.submit_command_buffer(enc.finish())
            device.wait_for_idle()
        return b

    # In slabs of at most 64 MiB of output: a single dispatch over the upsampler's tensor runs long enough for the
    # Windows display driver to reset the device, and a 1 GiB result cannot be read back in one piece.
    threads = B * H * W * heads
    slab = int(os.environ.get("NA2D_SLAB", 0)) or max(1, (64 * 2**20) // (dv * 4))
    dst = held("dst", min(slab, threads) * dv * 4, spy.BufferUsage.unordered_access)
    bound = {"q": ro("q", q), "k": ro("k", k), "val": ro("val", v), "dst": dst}
    out = np.empty(threads * dv, dtype=np.float32)
    for first in range(0, threads, slab):
        count = min(slab, threads - first)
        compute.dispatch(
            thread_count=[count, 1, 1],
            vars={
                **bound,
                "params": {
                    "B": B,
                    "H": H,
                    "W": W,
                    "heads": heads,
                    "d": d,
                    "dv": dv,
                    "kh": kh,
                    "kw": kw,
                    "dlh": dlh,
                    "dlw": dlw,
                    "first": first,
                    "scale": float(d**-0.5 if scale is None else scale),
                },
            },
        )
        out[first * dv : (first + count) * dv] = dst.to_numpy().view(np.float32)[
            : count * dv
        ]
    out = torch.from_numpy(out).reshape(B, H, W, heads, dv)
    return out.to(device=v.device, dtype=v.dtype)

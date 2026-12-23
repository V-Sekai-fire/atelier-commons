# SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
# SPDX-License-Identifier: MIT
"""On a machine without NATTEN: the Lean-emitted kernel on the GPU against NATTEN's saved outputs."""
import sys
import time
import numpy as np
import torch

sys.path.insert(0, sys.argv[1])
import na2d_slang

ref = np.load(sys.argv[2])
ok = True
n = 0
while f"{n}_q" in ref:
    q, k, v, want = (torch.from_numpy(ref[f"{n}_{x}"]) for x in ("q", "k", "v", "out"))
    ks, dl = (int(x) for x in ref[f"{n}_cfg"])
    t = time.time()
    got = na2d_slang.na2d(q, k, v, ks, dl)
    dt = time.time() - t
    bad = na2d_slang.na2d(q, k, v, ks, dl, kernel="na2d_control")
    rel = ((got - want).abs().max() / want.abs().max()).item()
    ctl = ((bad - want).abs().max() / want.abs().max()).item()
    good = rel < 1e-4 and ctl > 1e-2
    ok &= good
    print(
        "PASS" if good else "FAIL",
        tuple(q.shape),
        "kernel",
        ks,
        "dilation",
        dl,
        "difference %.1e | planted control %.1e | %.2f s" % (rel, ctl, dt),
    )
    n += 1
dev = na2d_slang._state[
    ("na2d", __import__("os").environ.get("NA2D_DEVICE", "automatic"))
][0]
print(
    "device:",
    dev.info.adapter_name,
    "|",
    dev.info.type,
    "|",
    "ALL PASS" if ok else "FAILED",
)
sys.exit(0 if ok else 1)

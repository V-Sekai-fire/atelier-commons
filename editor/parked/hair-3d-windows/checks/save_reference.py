# SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
# SPDX-License-Identifier: MIT
"""Save inputs and NATTEN's compiled-kernel outputs, so a machine without NATTEN can check the Lean kernel."""
import sys
import numpy as np
import torch
from natten import na2d

torch.manual_seed(1)
out = {}
cases = [
    (16, 16, 2, 64, 256, 9, 1),
    (19, 21, 2, 64, 256, 9, 2),
    (24, 20, 4, 16, 16, 7, 1),
    (30, 30, 1, 32, 32, 5, 3),
    (14, 15, 2, 48, 96, 5, 2),
    (64, 64, 1, 64, 256, 9, 1),
]
for n, (h, w, heads, d, dv, ks, dl) in enumerate(cases):
    q, k = (torch.randn(1, h, w, heads, d, device="cuda") for _ in range(2))
    v = torch.randn(1, h, w, heads, dv, device="cuda")
    a = na2d(q, k, v, kernel_size=ks, dilation=dl, stride=1, backend="cutlass-fna")
    for name, t in (("q", q), ("k", k), ("v", v), ("out", a)):
        out[f"{n}_{name}"] = t.cpu().numpy()
    out[f"{n}_cfg"] = np.array([ks, dl])
np.savez_compressed(sys.argv[1], **out)
print("saved", len(cases), "cases")

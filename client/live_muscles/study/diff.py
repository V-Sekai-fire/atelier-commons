# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
"""How far a run's poses are from its clip's, and in which joints."""
import mujoco
import numpy as np
import sys

m = mujoco.MjModel.from_binary_path("baked/body.mjb")
clip, run = sys.argv[1:3]
r = np.fromfile(f"baked/{clip}.qpos", np.float32).reshape(-1, m.nq)[2:]
q = np.fromfile(f"baked/{run}.poses", np.float32).reshape(-1, m.nq)
n = len(q)
r = r[:n]
for t in [0, 2, 5, 10, 15, 20, 30, 40, 60, 100]:
    if t >= n:
        break
    d = np.zeros(m.nv)
    mujoco.mj_differentiatePos(m, d, 1, r[t].astype(float), q[t].astype(float))
    print(
        t,
        "root mm",
        (d[:3] * 1e3).round(0),
        "rad",
        d[3:6].round(2),
        [
            (m.joint(int(m.dof_jntid[i])).name, round(float(d[i]), 2))
            for i in (np.argsort(-abs(d[6:]))[:7] + 6)
        ],
    )

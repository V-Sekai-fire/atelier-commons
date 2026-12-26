# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
"""Where a run lacks torque, and its figures over time."""
import mujoco
import numpy as np
import sys

m = mujoco.MjModel.from_binary_path("baked/body.mjb")
dep = {m.eq_obj1id[e] for e in range(m.neq)}
names = ["root%d" % i for i in range(6)] + [
    m.joint(j).name for j in range(1, m.njnt) if j not in dep
]
for p in sys.argv[1:]:
    t = np.genfromtxt(f"baked/{p}.csv", delimiter=",", names=True)
    L = np.fromfile(f"baked/{p}.lacking", np.float32).reshape(-1, m.nv)[:, : len(names)]
    o = np.argsort(-abs(L).mean(0))[:12]
    print(
        p,
        [
            (
                names[i],
                round(float(abs(L[:, i]).mean()), 1),
                round(float(abs(L[:, i]).max()), 1),
            )
            for i in o
        ],
    )
    for i in range(0, len(t), max(1, len(t) // 24)):
        print(
            i,
            "root %.0f/%.0f wanted %.0f miss %.0f err %.0f mm act %.3f floor %.0f sat %d it %d worst %s"
            % (
                t["root_newtons"][i],
                t["root_torque"][i],
                t["wanted"][i],
                t["missing"][i],
                t["error"][i] * 1e3,
                t["activation"][i],
                t["floor"][i],
                t["saturated"][i],
                t["iterations"][i],
                names[int(np.argmax(abs(L[i])))],
            ),
        )

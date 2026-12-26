# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
"""A film of a run: the clip with the activations computed for it, beside the simulated body."""
import os

os.environ.setdefault("MUJOCO_GL", "egl")
import mujoco
import numpy as np
import subprocess
import sys
from inspect_model import drive_model

s = drive_model()
s.visual.global_.offwidth = 640
s.visual.global_.offheight = 720
m = s.compile()
d = mujoco.MjData(m)
m.tendon_width[:] = 0.006
r = mujoco.Renderer(m, 720, 640)
o = mujoco.MjvOption()
o.flags[mujoco.mjtVisFlag.mjVIS_TENDON] = 1
o.geomgroup[:] = 0
o.geomgroup[0] = 1
o.geomgroup[2] = 1
print(
    "groups",
    np.unique(m.geom_group),
    [(g, int((m.geom_group == g).sum())) for g in np.unique(m.geom_group)],
)
low, high = np.array([0.16, 0.27, 0.48]), np.array([1, 0.35, 0.12])
cam = mujoco.MjvCamera()
cam.distance = 2.6
cam.elevation = -8
cam.azimuth = 120
f = subprocess.Popen(
    [
        "ffmpeg",
        "-y",
        "-loglevel",
        "error",
        "-f",
        "rawvideo",
        "-pix_fmt",
        "rgb24",
        "-s",
        "1280x720",
        "-r",
        "50",
        "-i",
        "-",
        "-pix_fmt",
        "yuv420p",
        "-crf",
        "23",
        sys.argv[1],
    ],
    stdin=subprocess.PIPE,
)
for c in sys.argv[2:]:
    ref = np.fromfile(f"baked/{c}.qpos", np.float32).reshape(-1, m.nq)[2:]
    P = np.fromfile(f"baked/{c}.simulated.poses", np.float32).reshape(-1, m.nq)
    A = np.fromfile(f"baked/{c}.simulated.activations", np.float32).reshape(-1, m.nu)
    C = np.fromfile(f"baked/{c}.computed.activations", np.float32).reshape(-1, m.nu)
    for t in range(0, min(len(P), 400), 2):
        out = []
        for q, a in ((ref[t], C[t]), (P[t], A[t])):
            d.qpos[:] = q
            mujoco.mj_kinematics(m, d)
            mujoco.mj_comPos(m, d)
            mujoco.mj_camlight(m, d)
            mujoco.mj_tendon(m, d)
            k = np.clip(a, 0, 1)[:, None] ** 0.6
            m.tendon_rgba[:, :3] = low + (high - low) * k
            m.tendon_rgba[:, 3] = 1
            cam.lookat[:] = [ref[t][0], ref[t][1], 0.95]
            r.update_scene(d, cam, o)
            out.append(r.render())
        f.stdin.write(np.concatenate(out, 1).tobytes())
f.stdin.close()
f.wait()

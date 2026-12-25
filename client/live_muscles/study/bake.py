# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
"""Make the slim model and the smoothed motions the study runs on."""
import mujoco
import numpy as np
import sys
import os
from scipy.signal import butter, sosfiltfilt
from inspect_model import drive_model

os.makedirs("baked", exist_ok=True)
full = drive_model().compile()
spec = drive_model()
used = set()
for w in range(full.nwrap):
    if full.wrap_type[w] in (4, 5):
        used.add(full.geom(full.wrap_objid[w]).name)
gone = 0
for g in list(spec.geoms):
    if (
        g.type == mujoco.mjtGeom.mjGEOM_MESH or (g.contype == 0 and g.conaffinity == 0)
    ) and g.name not in used:
        spec.delete(g)
        gone += 1
for g in spec.geoms:
    if g.type == mujoco.mjtGeom.mjGEOM_PLANE:
        g.contype = 0
        g.conaffinity = 1
    elif g.contype:
        g.contype = 1
        g.conaffinity = 0  # floor only
for a in spec.actuators:
    a.ctrlrange = [0, 1]
for me in list(spec.meshes):
    spec.delete(me)
for b in spec.bodies:
    if b.name == "world":
        continue
    i = full.body(b.name).id
    b.explicitinertial = True
    b.mass = full.body_mass[i]
    b.ipos = full.body_ipos[i]
    b.iquat = full.body_iquat[i]
    b.inertia = full.body_inertia[i]
m = spec.compile()
print(
    "geoms",
    full.ngeom,
    "->",
    m.ngeom,
    "mesh",
    m.nmesh,
    "mass",
    full.body_mass.sum(),
    m.body_mass.sum(),
    "inertia diff",
    abs(full.body_inertia - m.body_inertia).max(),
)
d0, d1 = mujoco.MjData(full), mujoco.MjData(m)
for d, mm in ((d0, full), (d1, m)):
    d.qpos[7:] = 0.2 * np.random.default_rng(1).random(full.nq - 7)
    mujoco.mj_forward(mm, d)
print(
    "muscle length diff",
    abs(d0.actuator_length - d1.actuator_length).max(),
    "lengthrange",
    abs(full.actuator_lengthrange - m.actuator_lengthrange).max(),
    "acc0",
    abs(full.actuator_acc0 - m.actuator_acc0).max(),
)
mujoco.mj_saveModel(m, "baked/body.mjb")
print("bytes", os.path.getsize("baked/body.mjb"))
C = os.path.join(os.environ.get("LIVE_MUSCLES", "."), "clips/msh700-100hz-v2/traj100/")


def clip(name, cut):
    c = np.load(C + name + ".npz")
    q = np.zeros((len(c["qpos"]), m.nq))
    at = 0
    for n, t in zip(c["joint_names"], c["jnt_type"]):
        w = 7 if t == 0 else 1
        a = m.joint(str(n)).qposadr[0]
        q[:, a : a + w] = c["qpos"][:, at : at + w]
        at += w
    assert at == m.nq
    for i in range(1, len(q)):
        if q[i, 3:7] @ q[i - 1, 3:7] < 0:
            q[i, 3:7] *= -1
    if cut:
        q = sosfiltfilt(butter(2, cut, fs=100, output="sos"), q, axis=0)
        q[:, 3:7] /= np.linalg.norm(q[:, 3:7], axis=1, keepdims=True)
    for e in range(m.neq):
        a, b = m.jnt_qposadr[m.eq_obj1id[e]], m.jnt_qposadr[m.eq_obj2id[e]]
        x = q[:, b] - m.qpos0[b]
        q[:, a] = m.qpos0[a] + sum(m.eq_data[e, k] * x**k for k in range(5))
    q.astype(np.float32).tofile(f"baked/{name}.qpos")


for n in sys.argv[1:] or [
    "walk",
    "idle",
    "turn_left",
    "turn_around",
    "jog",
    "run",
    "crouch_walk",
    "crouch_idle",
    "walk_1",
    "start_walk",
    "stop_walk",
]:
    clip(
        n,
        6
        if n in ("idle", "crouch_idle") or not any(k in n for k in ("jog", "run"))
        else 10,
    )

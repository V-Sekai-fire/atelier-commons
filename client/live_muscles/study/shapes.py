# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
"""Writes ../muscle_skeleton.tsv from a baked body: python shapes.py baked/body.mjb"""
import mujoco
import numpy as np
import sys

m = mujoco.MjModel.from_binary_path(sys.argv[1])
d = mujoco.MjData(m)


def follow():
    for e in range(m.neq):
        a, b = m.jnt_qposadr[m.eq_obj1id[e]], m.jnt_qposadr[m.eq_obj2id[e]]
        x = d.qpos[b] - m.qpos0[b]
        d.qpos[a] = m.qpos0[a] + sum(m.eq_data[e, k] * x**k for k in range(5))
    mujoco.mj_forward(m, d)


def eng(v):
    return np.array([v[1], v[2], v[0]])


def f(v):
    return " ".join("%.4f" % (x + 0.0) for x in v)


MAP = {
    "pelvis": "hips",
    "lumbar5": "spine",
    "thoracic12": "chest",
    "thoracic1": "upperChest",
    "head_neck": "neck",
}
for s, S in (("l", "left"), ("r", "right")):
    MAP.update(
        {
            f"femur_{s}": S + "UpperLeg",
            f"tibia_{s}": S + "LowerLeg",
            f"talus_{s}": S + "Foot",
            f"calcn_{s}": S + "Foot",
            f"toes_{s}": S + "Toes",
            f"patella_{s}": S + "LowerLeg",
            f"clavicle_{s}": S + "Shoulder",
            f"scapula_{s}": S + "Shoulder",
            f"humerus_{s}": S + "UpperArm",
            f"ulna_{s}": S + "LowerArm",
            f"radius_{s}": S + "LowerArm",
            f"hand_{s}": S + "Hand",
        }
    )
mujoco.mj_resetData(m, d)
follow()


def name(b):
    return m.body(b).name


def vrm(b):
    while b > 0:
        if name(b) in MAP:
            return MAP[name(b)], b
        b = m.body_parentid[b]
    return "-", 0


floor = min(
    d.geom_xpos[g, 2] - m.geom_size[g, 1] * abs(d.geom_xmat[g, 8]) - m.geom_size[g, 0]
    for g in range(m.ngeom)
    if m.geom_type[g] == 3 and m.geom_contype[g]
)
print("# SPDX-License-Identifier: Apache-2.0")
print(
    "# Numbers of MS-Human-700 (LNS Group), from the MuJoCo Menagerie at commit 0b8773ab17a2472e819ac366cd9f73d4df352435, Apache-2.0,"
)
print(
    "# read out of the model and turned to other axes. The column vrm is ours and is by name and place."
)
print(
    "# Metres. Axes of the rest pose: x to the left, y up, z ahead; the soles at y = 0. The arms hang, this is no T-pose."
)
print(
    "# The person is 60.2 kg. The neck begins at y = %.3f, the hip joints are at y = %.3f."
    % (d.body("head_neck").xpos[2] - floor, d.body("femur_l").xpos[2] - floor)
)
print("\n[segments]\nsegment\tparent\tvrm\tjoint_centre_at_rest\tfrom_parent_length")
for b in range(1, m.nbody):
    p = m.body_parentid[b]
    c = eng(d.xpos[b] - [0, 0, floor])
    L = np.linalg.norm(d.xpos[b] - d.xpos[p]) if p else 0
    print(
        "\t".join(
            [
                name(b),
                name(p),
                vrm(b)[0] + ("" if name(b) in MAP else " (within)"),
                f(c),
                "%.4f" % L,
            ]
        )
    )
print("\n[shapes that muscles wrap around]")
print(
    "shape\tkind\tsegment\tvrm\tradius\thalf_length\tplace_in_segment_frame\tplace_from_segment_centre_rest_axes\taxis_rest_axes\tmuscles"
)
used = {}
for t in range(m.nu):
    te = m.actuator_trnid[t, 0]
    for w in range(m.tendon_adr[te], m.tendon_adr[te] + m.tendon_num[te]):
        if m.wrap_type[w] in (4, 5):
            used.setdefault(int(m.wrap_objid[w]), set()).add(t)
for g in sorted(used, key=lambda g: (m.geom_bodyid[g], g)):
    b = m.geom_bodyid[g]
    cyl = m.geom_type[g] == 5
    print(
        "\t".join(
            [
                m.geom(g).name,
                "cylinder" if cyl else "sphere",
                name(b),
                vrm(b)[0],
                "%.4f" % m.geom_size[g, 0],
                "%.4f" % m.geom_size[g, 1] if cyl else "-",
                f(m.geom_pos[g]),
                f(eng(d.geom_xpos[g] - d.xpos[b])),
                f(eng(d.geom_xmat[g].reshape(3, 3)[:, 2])) if cyl else "-",
                str(len(used[g])),
            ]
        )
    )
print("\n[straight and bent]")
print(
    "# The shapes above are rigid and the model has no skin and no volume of muscle, so it does not say how a joint swells."
)
print(
    "# What it says: how near the paths of the muscles that turn the joint pass to its centre. Opening: those that bend it on, and the others."
)
print(
    "joint\tdegrees\tside\tmuscles\tnearest_median\tnearest_smallest\tnearest_largest"
)


def seg(p, a, b):
    v = b - a
    n = v @ v
    t = np.clip((p - a) @ v / n, 0, 1) if n > 1e-12 else 0
    return np.linalg.norm(p - a - t * v)


for j, body in (
    ("hip_flexion_l", "femur_l"),
    ("knee_angle_l", "tibia_l"),
    ("shoulder_elv_l", "humerus_l"),
):
    lo, hi = np.degrees(m.joint(j).range)
    sign = 1 if abs(hi) >= abs(lo) else -1
    dof = m.joint(j).dofadr[0]
    groups = None
    for deg in (0, 45, 90, 120):
        if deg > max(abs(lo), abs(hi)):
            continue
        mujoco.mj_resetData(m, d)
        d.qpos[m.joint(j).qposadr[0]] = np.radians(sign * deg)
        follow()
        M = np.zeros((m.nu, m.nv))
        mujoco.mju_sparse2dense(
            M, d.actuator_moment, d.moment_rownnz, d.moment_rowadr, d.moment_colind
        )
        if groups is None:
            r = M[:, dof] * sign
            groups = {
                "bends it": np.where(r < -0.002)[0],
                "straightens it": np.where(r > 0.002)[0],
            }  # a muscle only shortens
        c = d.body(body).xpos
        for k, who in groups.items():
            v = []
            for t in who:
                te = m.actuator_trnid[t, 0]
                a = d.ten_wrapadr[te]
                pts = d.wrap_xpos.reshape(-1, 3)[a : a + d.ten_wrapnum[te]]
                v.append(min(seg(c, pts[i], pts[i + 1]) for i in range(len(pts) - 1)))
            if v:
                print(
                    "\t".join(
                        [
                            j,
                            str(deg),
                            k,
                            str(len(v)),
                            "%.4f" % np.median(v),
                            "%.4f" % min(v),
                            "%.4f" % max(v),
                        ]
                    )
                )

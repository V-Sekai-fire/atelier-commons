# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
"""The body the study runs on, and everything about it that matters, printed."""
import mujoco
import numpy as np
import sys
import os
import importlib.util

R = os.environ.get(
    "LIVE_MUSCLES", "."
)  # holds the checkouts musclemimic and menagerie; see README.md


def drive_model():
    s = importlib.util.spec_from_file_location(
        "r", R + "/musclemimic/musclemimic/environments/humanoids/ms_human_700_root.py"
    )
    r = importlib.util.module_from_spec(s)
    s.loader.exec_module(r)
    spec = mujoco.MjSpec.from_file(R + "/menagerie/ms_human_700/MS-Human-700.xml")
    r.prepare_spec(spec, {})
    return spec


if __name__ == "__main__":
    spec = drive_model()
    m = spec.compile()
    print(
        "nq",
        m.nq,
        "nv",
        m.nv,
        "nu",
        m.nu,
        "na",
        m.na,
        "geom",
        m.ngeom,
        "eq",
        m.neq,
        "tendon",
        m.ntendon,
        "nM",
        m.nM,
        "wrap",
        m.nwrap,
        "dt",
        m.opt.timestep,
        "integ",
        m.opt.integrator,
        "solver",
        m.opt.solver,
        "cone",
        m.opt.cone,
        "mass",
        m.body_mass.sum(),
        "pair",
        m.npair,
    )
    print(
        "dyntype",
        set(m.actuator_dyntype),
        "gain",
        set(m.actuator_gaintype),
        "bias",
        set(m.actuator_biastype),
        "trn",
        set(m.actuator_trntype),
    )
    print(
        "dynprm",
        np.unique(m.actuator_dynprm[:, :3], axis=0)[:5],
        "range",
        np.unique(m.actuator_ctrlrange, axis=0)[:4],
    )
    for j in range(m.njnt):
        print(
            j,
            m.joint(j).name,
            m.jnt_type[j],
            m.jnt_range[j].round(2),
            "stiff",
            m.jnt_stiffness[j],
            "damp",
            m.dof_damping[m.jnt_dofadr[j]],
            "arm",
            m.dof_armature[m.jnt_dofadr[j]],
            "fl",
            m.dof_frictionloss[m.jnt_dofadr[j]],
        )
    for e in range(m.neq):
        print(
            "eq",
            e,
            m.eq_type[e],
            m.eq(e).name,
            m.eq_obj1id[e],
            m.eq_obj2id[e],
            m.eq_data[e, :5],
        )
    for g in range(m.ngeom):
        if m.geom_contype[g] or m.geom_conaffinity[g]:
            print(
                "col",
                m.geom(g).name,
                m.geom_type[g],
                m.body(m.geom_bodyid[g]).name,
                m.geom_size[g].round(3),
                m.geom_contype[g],
                m.geom_conaffinity[g],
            )
    print([m.body(b).name for b in range(m.nbody)])
    for f in range(20):
        print(m.actuator(f * 35).name, end=" ")

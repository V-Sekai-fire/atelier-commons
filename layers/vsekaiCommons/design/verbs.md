# Verbs

This page covers the closed set the core is made of and its six verbs. Read [CORE.md](CORE.md) first. The build
verb has its own page, [build and party](build_and_party.md).

## Overview

The design minimizes primitives and maximizes use cases. A fixed core is also the only thing a gate can judge,
because a gate tells correct from wrong only where correct is pinned. The closed set is short:

- One computational intermediate representation (IR): RISC-V (`rv64imac`), reached through the GuestRV ECALL
  ABI. Behavior written in C, in Lean4 MicroC, or as a glTF `KHR_interactivity` graph lowers to it. There's no
  second behavior virtual machine.
- One geometric IR: an operation algebra (CSG, SDF, and Slug) plus one factored primitive, `loop × keyframes ×
  basis`, over a closed basis set. A temporal basis is motion, a geometric basis is animated or sampled
  geometry, and the `logic` basis is behavior. See [Geometry codes](geometry_codes.md#geometry-codes).
- One content primitive: OCI and casync content addressing, for assets, geometry, and motion alike.
- Six verbs, and no seventh.

| Verb      | What it does                                                                                          |
| --------- | ----------------------------------------------------------------------------------------------------- |
| `MOVE`    | The client sends a direction, never a position. The authority integrates it and clamps it to `V_MAX`. |
| `LAYER`   | Switches the stratum you're on, where the world allows it. A locked stratum refuses.                  |
| `USE`     | Interacts with a prop or fixture—grab, drag, or press—through the physics guest.                      |
| `SCULPT`  | Builds: commits a geometric-IR term to the one world. This is the central verb.                       |
| `COMMAND` | Carries a class-128 command: a heartbeat, an admin action, or a product action.                       |
| `TRAIN`   | Advances product-layer progression, such as a role or a skill. Content gates it, never a core op.     |

Combat composes from the physics guest and the verbs. It isn't a subsystem.

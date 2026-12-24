# Verbs

This page covers the closed set the core is made of and its six verbs. Read [CORE.md](CORE.md) first. The build
verb has its own page, [build and party](build_and_party.md), and so does what `LAYER` switches,
[overlays](overlays.md).

## Overview

Everything a person does in the world is one of six verbs, and everything in the world is made from three
kinds of part. The design minimizes primitives and maximizes use cases. A fixed core is also the only thing a
gate can judge, because a gate tells correct from wrong only where correct is pinned, and runs compare only
when every build does the same base amount of work. So the core fixes exactly the things that make this hard:
one world that isn't split, a moving crowd, who sees whom, a fair committed action, and a deterministic
re-step. It fixes nothing else. What you make is unbounded, and what you make it from is fixed. The closed set
is short:

- One computational intermediate representation (IR): RISC-V (`rv64imac`), reached through the GuestRV ECALL
  ABI. Behavior written in C, in Lean4 MicroC, or as a glTF `KHR_interactivity` graph lowers to it. There's no
  second behavior virtual machine.
- One geometric IR: an operation algebra (CSG, SDF, and Slug) plus one factored primitive, `loop × keyframes ×
  basis`, over a closed basis set. A temporal basis is motion, a geometric basis is animated or sampled
  geometry, and the `logic` basis is behavior. See [Geometry codes](geometry_codes.md#geometry-codes).
- One content primitive: content addressing, for assets, geometry, and motion alike. Intermediate artifacts are
  OCI artifacts in a registry, and delivery objects are fetched by a plain GET. See
  [content format](content_format.md).
- Six verbs, and no seventh.

| Verb      | What it does                                                                                          |
| --------- | ----------------------------------------------------------------------------------------------------- |
| `MOVE`    | The client sends a direction, never a position. The authority integrates it and clamps it to `V_MAX`. |
| `LAYER`   | Switches the overlay you're on, where the world allows it. A locked overlay refuses.                  |
| `USE`     | Interacts with a prop or fixture—grab, drag, or press—through the physics guest.                      |
| `SCULPT`  | Builds: commits a geometric-IR term to the one world. This is the central verb.                       |
| `COMMAND` | Carries a class-128 command: a heartbeat, an admin action, or a product action.                       |
| `TRAIN`   | Advances product-layer progression, such as a role or a skill. Content gates it, never a core op.     |

Combat composes from the physics guest and the verbs. It isn't a subsystem.

## Motion or action

> Decided, not yet built.

Every effect of a verb is motion or an action. Motion is shown at once and committed afterwards, and a failover
can lose it within the durability window. An action is acknowledged only after its commit and is never lost
once acknowledged. See [Motion and actions](tick.md#motion-and-actions).

| Verb      | Class                                                                                  | What its acknowledgment means                                                           |
| --------- | -------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------- |
| `MOVE`    | Motion                                                                                 | There's none. The client sees the result in the next tick's motion                      |
| `LAYER`   | Action                                                                                 | The switch is committed, and a restored world places the player on the new overlay      |
| `USE`     | Taking hold, letting go, and a press are actions. The motion of a held thing is motion | The hold, release, or press is committed. The motion of the held thing has none         |
| `SCULPT`  | Action                                                                                 | The build is committed. Everyone sees it from the tick after the commit, and it's saved |
| `COMMAND` | An admin or product command is an action. The heartbeat is an announcement             | The command is committed. The heartbeat has none                                        |
| `TRAIN`   | Action                                                                                 | The progression is committed                                                            |

An action that the island can't take now is answered "busy" or shown as pending. It's never acknowledged
early. See [A database stall](tick.md#a-database-stall).

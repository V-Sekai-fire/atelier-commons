# The V-Sekai Commons core (v1)

**Build anything in one shared world. It has to be made from this core, because the core is what the gate can
judge.**

The theme, the art, the avatars and what people build are yours. What is fixed is a small layer underneath: one
shared 3D world, players who see each other, and one committed action that the authority decides. The set is
closed: what is not listed is invalid, and numbers are append-only, never reused. Byte layouts are in
[PROTOCOL.md](PROTOCOL.md) and the numbers in [`core.json`](core.json).

This document is the plan on one sheet, then the contract.

## The plan

One sheet, as of 2026-12-21. It is rewritten when a step lands; it does not grow.

**Background.** Atelier is a place where people build in one shared, persistent world and are present in it
together. It has three parts, all in this repository. The authority is netphysd on this FoundationDB fork: it
holds the world and decides it. The client is a native Godot export, flat with an OpenXR mode, the Steam Frame
its first headset; its project will be `client/`. The web editor and its companion (`editor/`) author
characters today and are being replaced by authoring in the client. There is no web client.

**Current condition.**

- An island in play ticks 30 to 40 times a second. The target is 64.
- The wire carries props and commands only (`CLASS_PROP`, `CLASS_COMMAND`; ops GRAB, TAKE, STATE, RELEASE). No
  player is on the tick: a bot stands where its one cube is.
- On `main`, every session is fed every cube. The feed gate, the visibility gate and per-session halo 0 are on
  branches (pull requests #7, #8 and #10).
- There is no `client/` project. The web editor has no wire code and publishes nothing to the content face.

**Goal.** Two people on the authoritative tick see each other move in halo 0, in the native client: flat, then
OpenXR, then a person in a Steam Frame. After that, a character is authored, published and worn in the world.

**Analysis.** Three causes hold the gap open. The server knows cubes, not people, so presence has nothing to
relay. Each tick waits on its own FoundationDB commit, so the commit's latency caps the rate. No client speaks
the wire, so nothing a person does reaches the tick.

**Countermeasures and plan.** In order. Each step stands on the one before.

| #   | Step                                                          | Gate                                                          | Planted control, which must fail            | State       |
| --- | ------------------------------------------------------------- | ------------------------------------------------------------- | ------------------------------------------- | ----------- |
| 1   | Land the feed and visibility gates                            | the granted client sees its feed and its GRAB commits         | an ungranted player commits nothing         | #7, #8 open |
| 2   | Each session gets its own halo 0                              | on a live netphysd, every bot sees exactly its 50 m           | interest off: every viewer sees too much    | #10 open    |
| 3   | Players on the tick: `avatar`, `tracked_part`, MOVE, a relay  | the vis-check equals the oracle; same seed, same `Unseed`     | a client-sent position; a planted miss      | not started |
| 4   | Two people in the native client                               | the play-through walks, sees the peer move, reads a nameplate | relay stopped: it says so, no frozen ghost  | not started |
| 5   | The commit of tick N overlaps the step of tick N+1            | p99 commit latency under one tick period at the rate reached  | overlap off: the rate falls back            | not started |
| 6   | The full presence gate                                        | bots see the oracle's peers every tick, 8 of 8 seeds a level  | each planted defect found on 8 of 8         | not started |
| 7   | Author and publish a character                                | the artifact round-trips by digest                            | a tampered chunk fails its verify           | not started |
| 8   | Wear it in the world                                          | its player sees it in the headset, and so does a peer         | an artifact that fails verify is not drawn  | not started |

**Follow-up.** A step is done when its gate passes and its control fails in the same run, not when it compiles.
`nix run .#gates` runs every gate and prints the table for the pull request. A pull request that touches
`editor/` needs the `editor` gate.

## Overview

The design minimizes primitives and maximizes use cases. A fixed core is also the only thing a gate can judge:
it tells correct from wrong only where correct is pinned. The closed set is short.

- **One computational IR:** RISC-V (`rv64imac`), reached through the GuestRV ECALL ABI. Behaviour written in C,
  in Lean4 MicroC, or as a glTF `KHR_interactivity` graph lowers to it. There is no second behaviour VM.
- **One geometric IR:** an op algebra (CSG, SDF, Slug) plus one factored primitive, `loop × keyframes × basis`,
  over a closed basis set ([PROTOCOL.md → Geometry codes](PROTOCOL.md#geometry-codes)). A temporal basis is
  motion, a geometric basis is animated or sampled geometry, and the `logic` basis is behaviour.
- **One content primitive:** OCI/casync content-addressing, for assets, geometry and motion alike.
- **Six verbs**, and no seventh:

| Verb      | What it does                                                                                             |
| --------- | -------------------------------------------------------------------------------------------------------- |
| `MOVE`    | The client sends a direction, never a position. The authority integrates it and clamps it to `V_MAX`.    |
| `LAYER`   | Switch the stratum you are on, where the world allows it. A locked stratum refuses.                      |
| `USE`     | Interact with a prop or fixture — grab, drag, press — through the physics guest.                         |
| `SCULPT`  | Build: commit a geometric-IR term to the one world. The central verb.                                    |
| `COMMAND` | A packet class-128 command: heartbeat, admin, product actions.                                           |
| `TRAIN`   | Product-layer progression — a role, a skill — gated by content, never by a core op alone.                |

Combat composes from the physics guest and the verbs. It is not a subsystem.

**The party** is the one mechanic the core schedules: a seeded point that pulls the crowd together and jumps on
a fixed cadence ([`core.json`](core.json) `event`), so the hot island changes through a session. It is announced
as a `command`, not a new primitive. It is the moving crowd that the halos and the migration path must survive.

## The world

- **One shared 3D world.** Orientation is `SO3`. Positions are int64 micrometre, so precision is uniform across
  a ±61 AU frame. Everyone is in it at the same time.
- **Nothing is localized.** No shards, instances or copies. Two players next to each other always see each
  other, wherever and whenever they joined. The gate checks this.
- **Splitting the work is fine.** Inside the authority, divide the world however you like — Morton tiles, cores
  owning slices, islands with their own lease — as long as players cannot tell.
- **Re-step is stateless.** A world's working state lives in the FDB Tuple layer, not in the interpreter. Each
  tick reads its state, advances, writes it back and commits, so the VM between ticks is disposable.
- **64 ticks a second is the target**, a 15.6 ms budget. The FDB commit dominates it: the reference rate is 20
  and a physics island measures 30 to 40 ([The tick](#the-tick)).

## Strata and layers

A player is on exactly one stratum at a time, starting on a default one. A stratum is whatever the product makes
it: a plaza, a stage, a workshop.

- **No terrain grid.** The world is the built, committed state. Where you can go is where something was built.
- **Switching is `LAYER`.** It is valid when the target stratum is exposed where the player is and the player
  holds it. Asking for the stratum you are on is a harmless no-op.
- **Locked strata open through product content**, never through a core op alone.
- **Visibility crosses strata.** The vis-check is world-space distance, so a peer on an under-layer within halo
  0 is seen.
- **Membership is committed state**, so a re-stepped or migrated world places everyone identically.

## What every player sees

Visibility is concentric tile-halos: rings of Morton tiles around the viewer, graded on update rate and on
resolution ([`core.json`](core.json) `vis`).

| Halo  | Radius      | Update rate | Representation                           |
| ----- | ----------- | ----------- | ---------------------------------------- |
| 0     | ≤ 50 m      | 64 Hz       | full per-entity fidelity (the vis-check) |
| 1     | ≤ 200 m     | 16 Hz       | aggregated to a bounded impostor budget  |
| 2     | ≤ 800 m     | 4 Hz        | coarser impostors                        |
| _n_   | ≤ 50 m · 4ⁿ | 64 / 4ⁿ Hz  | bounded budget, coarsening outward       |
| outer | to ±61 AU   | on-change   | static scenery                           |

- **Halo 0 is the vis-check.** Everyone within 50 metres is seen at full rate, and nobody beyond 52 metres (a
  2-metre buffer against flicker). Under-layer peers are included.
- **The host's answer must equal the reference oracle exactly**, and the gate plants misses that must be caught.
- **Outer halos cost their budget, not their radius.** A shell's entity count grows as r³, so each ring is
  aggregated to a fixed representation count through the geometric IR.

## The tick

The authority is a deterministic-lockstep peer on a database, after Terrano and Bettner ("1500 Archers on a
28.8", GDC 2001): peers exchange commands, and a command runs a fixed number of turns after it is issued.

- **The turn delay is one tick (t+1).** Inputs committed during tick _t_ take effect at tick _t+1_.
- **A commit has one tick period to land, not one frame.** At 20 Hz that is 50 ms, against a commit of about
  13 ms. At 64 Hz it is 15.6 ms.
- **No commit blocks its own tick by design.** Tick _t+1_ steps while tick _t_ commits. netphysd does not do
  this yet: each island waits on its commit, which is step 5 of the plan.
- **The calibration rule:** the 99th-percentile commit latency stays below one tick period as islands and
  FoundationDB roles are added. Past that load the authority falls behind.
- **A late tick is never made up.** A transaction-system recovery stalls every island's commits together.

## The ECALL ABI

The guest talks to the host through a small, fixed ECALL ABI over the FDB Tuple layer
([PROTOCOL.md → The GuestRV ECALL ABI](PROTOCOL.md#the-guestrv-ecall-abi); numbers in [`core.json`](core.json)
`abi`).

- **The ops are fixed; the guest logic is not.** A guest is an ordinary `rv64imac` ELF that reads tuple keys,
  decides and commits. The host runs no game logic.
- **Guest → host:** set tuple bytes (op 30), commit them under an owner-key lease (op 32), report a result
  (op 1), exit (op 93). The commit is the only way state becomes durable.
- **Host → guest:** tuple bytes (op 31) and key-ordered range queries, so the guest sees the same bytes in the
  same order on every node.

## SCULPT: the committed action

SCULPT, meaning build, is the one action the core fixes. The authority meshes the build — a CSG/SDF/Slug op
tree or a `loop × keyframes × basis` expansion — and commits it to the one world under an owner-key lease (op
32), in the same tick. From the commit the build is seen by everyone and saved. Two nodes cannot both claim the
same owner key.

SCULPT is deterministic. The gate checks that a change replays to a bit-identical `Unseed`, so there is no
weighted outcomes table ([`core.json`](core.json) `sculpt`). A random pull, if a product has one, is not core.

## The migration path

A node holds a world, or an island of it, under an owner-key lease, and the durable state is in FDB. A fresh
node takes the lease, reads the committed state, and resumes the tick bit-identically. No VM state crosses.

The acceptance test: node A commits through its budget and reports 64. Node B, a fresh interpreter, resumes and
reaches 128 = 2·BUDGET. The planted `NO_RESUME` control reaches 64 and fails ([`core.json`](core.json)
`migration`).

## The gate

A change is done when it passes the gate, not when it compiles. Every change ships a planted control that must
fail in the same run, so a gate that always passes is caught.

| Check       | Pass condition                                                                 |
| ----------- | ------------------------------------------------------------------------------ |
| Determinism | two same-seed runs print a bit-identical `Unseed`; fork-free                   |
| No error    | no `SevError` trace event in the run                                           |
| Assertion   | the workload's own `expectReport` / `check()` holds                            |
| Vis-check   | host AOI (halo 0) matches the oracle; a planted miss is caught                 |
| Control     | the planted no-op / `NO_RESUME` control fails in the same run                  |
| Migration   | node A reports 64, node B resumes to 128 = 2·BUDGET                            |
| Presence    | bots see exactly the oracle's peers every tick, on 8 of 8 seeds a level        |
| Build       | the nix devShell builds; format, tidy and netphys pass over the non-vendored tree |

The presence gate runs in levels: the relay in simulation, then on a real network with loss and reordering,
then the client. A person in the headset is the last check and is never averaged into a rate.

## Capacity and passing

A tick costs `step(owned) + AOI(owned × neighbours-in-halo-0) + halo-read + commit(changed owned)`. At fixed
density the neighbours in the bubble are constant, so the cost is linear in owned entities, and linear in cores
when cores are added with world. The outer halos add only their bounded per-ring budget.

It stops being linear when density rises, when the party pins one tile to one core, and when the slowest core
gates the rest. The levers are big tiles relative to the halo radius, bounded per-tile density, and a cheap
per-entity cost.

On the wire an entity is a fixed 100-byte packet, so the send cost is 100 bytes × visible entities × rate. A
quiet entity sends nothing, the decoder dead-reckons so fewer frames are sent, and a looped keyframe is
`O(delta)`.

What is measured is one desk run of the migration gate at commit `7605721`. No player count, throughput or
cloud result is claimed.

## Rules

- **Closed-world.** An op, class, verb, content kind, geometric op or basis that is not listed is not valid.
  Numbering is append-only. There is no open extension range.
- **Nothing localized.** No shard, instance or per-player copy of the world. The vis-check enforces it.
- **Deterministic by construction.** Every FDB read is key-ordered and every container iterated is a
  `std::vector`. One `unordered_map` iteration breaks `Unseed` and fails the gate.
- **Every guest is content-addressed and sha-checked**: a first-party guest by a release of its source
  repository, player-authored logic by the digest of the blob in its `build` or `motion` artifact.
- **No engine on the runtime host.** The engine runs only as guest ELFs on GuestRV.

## Design notes

- **One factored primitive covers geometry, motion and behaviour.** The basis picks the use case; point clouds
  and Gaussian splats are bases, not new primitives.
- **Looped keyframes are temporal casync.** A quiet entity commits nothing per tick, because viewers
  extrapolate from its last keyframe. It ships only if the extrapolation satisfies the vis-check bit-exactly.
- **The accelerator design** — guest runs cut at their ECALLs into jobs, latency-bound work on the CPU and
  throughput-bound work on the GPU, the same bytes either way — is beside its code, in
  [`guests/microcKernel/ACCELERATOR.md`](../../../guests/microcKernel/ACCELERATOR.md).

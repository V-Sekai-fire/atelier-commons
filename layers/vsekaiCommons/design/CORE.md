# The V-Sekai Commons core (v1)

The V-Sekai Commons core is the fixed layer under everything built in one shared world: one shared 3D world,
players who see each other, and one committed action that the authority decides. This document gives the plan
on one sheet and then the core contract: the world, visibility, the tick, the guest interface, the committed
action, migration, and the gate. It is for developers who build on the core and for developers who change the
authority.

You can build anything in the one shared world. You make it from this core, because the core is what the gate
can judge. The theme, the art, the avatars, and what people build are yours. The core is fixed and closed:
anything that is not listed is invalid, and numbers are append-only and never reused.

For related information, see:

- [PROTOCOL.md](PROTOCOL.md) for the byte layouts of the four closed contracts.
- [`core.json`](core.json) for the numbers this document fixes, in the form that the gate, the client, and the
  authority read.
- [`guests/microcKernel/ACCELERATOR.md`](../../../guests/microcKernel/ACCELERATOR.md) for the accelerator
  design.

> **Note:** [The plan](#the-plan) is the roadmap. It is the only section of this document that carries
> status, dates, and work that is not done, and it is not part of the contract. Every section after it is
> reference material. A place where the implementation differs from the contract is listed under
> [Known limitations](#known-limitations).

## The plan

This section is the roadmap of the project, on one sheet. When a step lands, rewrite the sheet. Do not add to
it. The sheet is current as of December 22, 2026.

### Background

Atelier is a place where people build in one shared, persistent world and are present in it together. It has
three parts, all in this repository:

- The authority is netphysd on this FoundationDB fork. It holds the world and decides it.
- The client is a native Godot export with a flat mode and an OpenXR mode. The Steam Frame is its first
  headset. Its project will be `client/`.
- The web editor and its companion, in `editor/`, author characters today. Authoring in the client replaces
  them. There is no web client.

### Current condition

- An island in play ticks 30 to 40 times a second. The target is 64.
- The wire carries props and commands only: the classes `CLASS_PROP` and `CLASS_COMMAND`, and the operations
  GRAB, TAKE, STATE, and RELEASE. No player is on the tick, so a bot stands where its one cube is.
- Each session receives only the cubes in its player's halo 0. The feed gate and the visibility gate run on a
  live netphysd and pass on `main`.
- There is no `client/` project. The web editor has no wire code and publishes nothing to the content face.

### Goal

Two people on the authoritative tick see each other move in halo 0 in the native client: first flat, then in
OpenXR, and then with a person in a Steam Frame. After that, a person authors a character, publishes it, and
wears it in the world.

### Analysis

Three causes hold the gap open:

- The server knows cubes, not people, so presence has nothing to relay.
- Each tick waits on its own FoundationDB commit, so the latency of the commit caps the rate.
- No client speaks the wire, so nothing a person does reaches the tick.

### Countermeasures and plan

Take the steps in order. Each step stands on the one before it.

| Step | What to do                                                  | Gate                                                               | Planted control, which must fail              | State       |
| ---- | ----------------------------------------------------------- | ------------------------------------------------------------------ | --------------------------------------------- | ----------- |
| 1    | Land the feed and visibility gates                          | The granted client sees its feed, and its GRAB commits             | An ungranted player commits nothing           | Done        |
| 2    | Give each session its own halo 0                            | On a live netphysd, every bot sees exactly the players within 50 m | With interest off, every viewer sees too much | Done        |
| 3    | Put players on the tick: `avatar`, `tracked_part`, and MOVE | The vis-check equals the oracle, and one seed gives one `Unseed`   | A position sent by a client; a planted miss   | Not started |
| 4    | Bring two people into the native client                     | The play-through walks, sees the peer move, and reads a nameplate  | With the relay stopped, the client says so    | Not started |
| 5    | Overlap the commit of tick N with the step of tick N+1      | 99th-percentile commit latency stays under one tick period         | With the overlap off, the rate falls back     | Not started |
| 6    | Pass the full presence gate                                 | Bots see the oracle's peers every tick, on 8 of 8 seeds a level    | Each planted defect is found on 8 of 8        | Not started |
| 7    | Author and publish a character                              | The artifact round-trips by digest                                 | A tampered chunk fails its verification       | Not started |
| 8    | Wear the character in the world                             | Its player sees it in the headset, and so does a peer              | An artifact that fails to verify isn't drawn  | Not started |

### Follow-up

A step is done when its gate passes and its control fails in the same run, not when it compiles. To run every
gate and print the table for a pull request, run `nix run .#gates`. A pull request that touches `editor/` also
needs the `editor` gate.

## Overview

The design minimizes primitives and maximizes use cases. A fixed core is also the only thing a gate can judge,
because a gate tells correct from wrong only where correct is pinned.

### Concepts

This document uses the following terms. Each term has one meaning throughout.

- **Authority.** The process that holds the world and decides it. The authority is netphysd on this
  FoundationDB fork.
- **Node.** One process of the authority. A node holds a world, or an island of it.
- **Tick.** One step of the world. The world has one tick counter.
- **Guest.** An ordinary `rv64imac` ELF that reads tuple keys, decides, and commits. All logic runs in guests.
- **GuestRV.** The RISC-V (`rv64imac`) machine that runs a guest.
- **Host.** The side of the authority that runs GuestRV and answers the guest's ECALLs. The host runs no game
  logic.
- **Owner-key lease.** The claim under which a node commits. Two nodes cannot both claim the same owner key.
- **Island.** A part of the world that a node holds under its own lease.
- **Stratum.** A layer of the world that a player is on. See [Strata and layers](#strata-and-layers).
- **Halo.** A ring of Morton tiles around a viewer. See [What every player sees](#what-every-player-sees).
- **Vis-check.** The check that a player sees exactly the peers that halo 0 requires.
- **Oracle.** The reference answer that the vis-check compares the host's answer against.
- **Gate.** A check that decides whether a change is done. See [The gate](#the-gate).
- **Planted control.** A run that is wrong on purpose. It must fail in the same run as its gate.
- **`Unseed`.** The value that a simulation run prints. Two runs with the same seed must print the same
  `Unseed`, bit for bit.
- **Intermediate representation (IR).** The form that behavior or geometry lowers to.

### The closed set

The closed set is short:

- One computational IR: RISC-V (`rv64imac`), reached through the GuestRV ECALL ABI. Behavior written in C, in
  Lean4 MicroC, or as a glTF `KHR_interactivity` graph lowers to it. There is no second behavior virtual
  machine.
- One geometric IR: an operation algebra (CSG, SDF, and Slug) plus one factored primitive,
  `loop × keyframes × basis`, over a closed basis set. A temporal basis is motion, a geometric basis is animated
  or sampled geometry, and the `logic` basis is behavior. See [Geometry codes](PROTOCOL.md#geometry-codes).
- One content primitive: OCI and casync content addressing, for assets, geometry, and motion alike.
- Six verbs, and no seventh.

### Verbs

| Verb      | What it does                                                                                          |
| --------- | ----------------------------------------------------------------------------------------------------- |
| `MOVE`    | The client sends a direction, never a position. The authority integrates it and clamps it to `V_MAX`. |
| `LAYER`   | Switches the stratum you are on, where the world allows it. A locked stratum refuses.                 |
| `USE`     | Interacts with a prop or fixture (grab, drag, or press) through the physics guest.                    |
| `SCULPT`  | Builds: commits a geometric-IR term to the one world. This is the central verb.                       |
| `COMMAND` | Carries a class-128 command: a heartbeat, an admin action, or a product action.                       |
| `TRAIN`   | Advances product-layer progression, such as a role or a skill. Content gates it, never a core op.     |

Combat composes from the physics guest and the verbs. It is not a subsystem.

### The party

The party is the one mechanic the core schedules. It is a seeded point that pulls the crowd together and jumps
on a fixed cadence, so the hot island changes through a session. The authority announces it as a `command`,
not as a new primitive. The party is the moving crowd that the halos and the migration path must survive. For
its schedule, see `event` in [`core.json`](core.json).

## The world

- There is one shared 3D world. Orientation is `SO3`. Positions are 64-bit integer micrometers, so precision is
  uniform across a frame of ±61 astronomical units. Everyone is in the world at the same time.
- Nothing is localized. There are no shards, instances, or copies. Two players next to each other always see
  each other, wherever and whenever they joined. The gate checks this.
- You can split the work. Inside the authority, divide the world however you like (Morton tiles, cores that
  own slices, or islands with their own lease) as long as players cannot tell.
- Re-step is stateless. The working state of a world lives in the FoundationDB Tuple layer, not in the
  interpreter. Each tick reads its state, advances, writes it back, and commits, so the virtual machine between
  ticks is disposable.
- The target is 64 ticks a second, a budget of 15.6 ms. The FoundationDB commit dominates that budget. See
  [The tick](#the-tick).

## Strata and layers

A player is on exactly one stratum at a time and starts on a default one. A stratum is whatever the product
makes it: a plaza, a stage, or a workshop.

- There is no terrain grid. The world is the built, committed state, so you can go where something was built.
- To switch strata, use `LAYER`. The switch is valid when the target stratum is exposed where the player is and
  the player holds it. Asking for the stratum you are on does nothing.
- Product content opens a locked stratum. A core operation alone never does.
- Visibility crosses strata. The vis-check uses world-space distance, so a player sees a peer on an under-layer
  within halo 0.
- Membership is committed state, so a re-stepped or migrated world places everyone identically.

## What every player sees

Visibility is a set of concentric tile-halos: rings of Morton tiles around the viewer, graded by update rate
and by resolution. For the schedule, see `vis` in [`core.json`](core.json).

| Halo  | Radius      | Update rate | Representation                           |
| ----- | ----------- | ----------- | ---------------------------------------- |
| 0     | ≤ 50 m      | 64 Hz       | full per-entity fidelity (the vis-check) |
| 1     | ≤ 200 m     | 16 Hz       | aggregated to a bounded impostor budget  |
| 2     | ≤ 800 m     | 4 Hz        | coarser impostors                        |
| _n_   | ≤ 50 m · 4ⁿ | 64 / 4ⁿ Hz  | bounded budget, coarsening outward       |
| outer | to ±61 AU   | on-change   | static scenery                           |

- Halo 0 is the vis-check. A player sees everyone within 50 meters at the full rate and nobody beyond 52
  meters. The 2-meter buffer prevents flicker. Peers on an under-layer are included.
- The host's answer must equal the oracle exactly. The gate plants misses that the check must catch.
- An outer halo costs its budget, not its radius. The entity count of a shell grows with the cube of its
  radius, so the geometric IR aggregates each ring to a fixed representation count.

## The tick

The authority is a deterministic-lockstep peer built on a database. The model follows Terrano and Bettner,
"1500 Archers on a 28.8" (Game Developers Conference, 2001): peers exchange commands, and a command runs a
fixed number of turns after it is issued.

- The turn delay is one tick, written t+1. Inputs committed during tick _t_ take effect at tick _t+1_.
- A commit has one tick period to land, not one frame. At the reference rate of 20 ticks a second, the period
  is 50 ms and a commit takes about 13 ms. At 64 ticks a second, the period is 15.6 ms.
- By design, no commit blocks its own tick: tick _t+1_ steps while tick _t_ commits.
- To calibrate, keep the 99th-percentile commit latency below one tick period as you add islands and
  FoundationDB roles. Beyond that load, the authority falls behind.

> **Warning:** A tick that runs late is never made up. A recovery of the transaction system stalls the commits
> of every island together.

> **Note:** netphysd does not overlap the commit with the next step. See
> [Current limitations](#current-limitations).

## The ECALL ABI

The guest talks to the host through a small, fixed ECALL application binary interface (ABI) over the
FoundationDB Tuple layer. For the operation table, see
[The GuestRV ECALL ABI](PROTOCOL.md#the-guestrv-ecall-abi). For the numbers, see `abi` in
[`core.json`](core.json).

- The operations are fixed, and the guest logic is not. A guest reads tuple keys, decides, and commits. The
  host runs no game logic.
- From guest to host, the guest sets tuple bytes (op 30), commits them under an owner-key lease (op 32),
  reports a result (op 1), and exits (op 93). The commit is the only way state becomes durable.
- From host to guest, the host returns tuple bytes (op 31) and key-ordered range queries, so the guest sees the
  same bytes in the same order on every node.

## SCULPT: the committed action

SCULPT, which means build, is the one action the core fixes. The authority meshes the build (a CSG, SDF, or
Slug operation tree, or a `loop × keyframes × basis` expansion) and commits it to the one world under an
owner-key lease (op 32) in the same tick. From the commit, everyone sees the build and it is saved. Two nodes
cannot both claim the same owner key.

SCULPT is deterministic. The gate checks that a change replays to a bit-identical `Unseed`, so there is no
table of weighted outcomes. If a product has a random pull, the pull is not part of the core. See `sculpt` in
[`core.json`](core.json).

## The migration path

A node holds a world, or an island of it, under an owner-key lease, and the durable state is in FoundationDB. A
fresh node takes the lease, reads the committed state, and resumes the tick bit-identically. No
virtual-machine state crosses between them.

The acceptance test has three parts:

1. Node A commits through its budget and reports 64.
2. Node B, a fresh interpreter, resumes and reaches 128, which is twice the budget.
3. The planted `NO_RESUME` control reaches 64 and fails.

See `migration` in [`core.json`](core.json).

## The gate

A change is done when it passes the gate, not when it compiles. Every change ships a planted control that must
fail in the same run, which catches a gate that always passes.

| Check       | Pass condition                                                                      |
| ----------- | ----------------------------------------------------------------------------------- |
| Determinism | Two same-seed runs print a bit-identical `Unseed`, with no fork                     |
| No error    | The run emits no `SevError` trace event                                             |
| Assertion   | The workload's own `expectReport` or `check()` holds                                |
| Vis-check   | The host's area of interest for halo 0 matches the oracle; a planted miss is caught |
| Control     | The planted no-op or `NO_RESUME` control fails in the same run                      |
| Migration   | Node A reports 64, and node B resumes to 128                                        |
| Presence    | Bots see exactly the oracle's peers every tick, on 8 of 8 seeds a level             |
| Build       | The nix development shell builds; format, tidy, and netphys pass                    |

The presence gate runs in levels: the relay in simulation, then the relay on a real network with loss and
reordering, and then the client. A person in the headset is the last check. That finding is never averaged
into a rate.

## Capacity and passing

### The cost of a tick

A tick costs `step(owned) + AOI(owned × neighbors-in-halo-0) + halo-read + commit(changed owned)`, where AOI is
the area-of-interest pass. At a fixed density, the number of neighbors in the bubble is constant, so the cost
is linear in owned entities. The cost is also linear in cores when you add cores along with world. The outer
halos add only their bounded per-ring budget.

The cost stops being linear in three cases:

- Density rises.
- The party pins one tile to one core.
- The slowest core holds back the rest.

To keep the cost linear, use tiles that are big relative to the halo radius, bound the density of each tile,
and keep the cost of each entity low.

### The cost of the wire

On the wire, an entity is a fixed 100-byte packet, so the send cost is 100 bytes multiplied by the visible
entities and by the rate. A quiet entity sends nothing, the decoder dead-reckons so the authority sends fewer
frames, and a looped keyframe costs only its changes.

## Rules

- The world is closed. An operation, class, verb, content kind, geometric operation, or basis that is not
  listed is not valid. Numbering is append-only. There is no open extension range.
- Nothing is localized. There is no shard, instance, or per-player copy of the world. The vis-check enforces
  this rule.
- The system is deterministic by construction. Every FoundationDB read is key-ordered, and every container
  that is iterated is a `std::vector`. One iteration over an `unordered_map` breaks `Unseed` and fails the gate.
- Every guest is content-addressed and checked against its hash. A first-party guest is pinned by a release of
  its source repository. Player-authored logic is pinned by the digest of the blob in its `build` or `motion`
  artifact.
- No engine runs on the runtime host. The engine runs only as guest ELFs on GuestRV.

## Design notes

- One factored primitive covers geometry, motion, and behavior. The basis picks the use case. Point clouds and
  Gaussian splats are bases, not new primitives.
- Looped keyframes are casync in time. A quiet entity commits nothing per tick, because viewers extrapolate
  from its last keyframe. A loop ships only if its extrapolation satisfies the vis-check bit-exactly.
- The accelerator design is beside its code, in
  [`guests/microcKernel/ACCELERATOR.md`](../../../guests/microcKernel/ACCELERATOR.md). It cuts a guest run at
  its ECALLs into jobs, sends latency-bound work to the CPU and throughput-bound work to the GPU, and produces
  the same bytes either way.

## Known limitations

### Design limitations

These limitations come from the design of the core. Plan your product around them.

- **No extension range.** The set of operations, classes, verbs, content kinds, geometric operations, and
  bases is closed. See [Rules](#rules).
- **No random outcomes.** SCULPT has no table of weighted outcomes. A random pull belongs to the product. See
  [SCULPT: the committed action](#sculpt-the-committed-action).
- **A late tick is lost.** A tick that runs late is never made up. See [The tick](#the-tick).
- **A recovery stalls every island.** A recovery of the FoundationDB transaction system stalls the commits of
  every island together. See [The tick](#the-tick).
- **Cost is not always linear.** Rising density, the party, and the slowest core each break linear cost. See
  [Capacity and passing](#capacity-and-passing).

### Current limitations

These limitations describe netphysd as it runs, not the contract. Where a step of [the plan](#the-plan)
removes a limitation, the item names the step.

- **The commit blocks the tick.** Each island waits on its commit before it steps again. Step 5 of the plan
  removes the wait.
- **The tick rate is below the target.** A physics island measures 30 to 40 ticks a second. The target is 64.
- **One measurement.** The only measurement is one desk run of the migration gate at commit `7605721`. This
  document claims no player count, throughput, or cloud result.

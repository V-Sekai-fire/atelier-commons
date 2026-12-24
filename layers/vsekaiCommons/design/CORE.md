# The V-Sekai Commons core (v1)

Build anything in one shared world. You make it from this core, because the core is what the gate can judge.

The theme, the art, the avatars, and what people build are yours. A small layer underneath is fixed: one shared
3D world, players who see each other, and one committed action that the authority decides. The set is closed.
Anything that isn't listed is invalid, and numbers are append-only and never reused. For byte layouts, see
[PROTOCOL.md](PROTOCOL.md). For the numbers, see [`core.json`](core.json).

This document gives the plan on one sheet, and then the contract.

## The plan

The plan fits on one sheet. Rewrite it when a task lands; don't add to it. It's current as of December 24, 2026.

Funding for this work ends on December 25, 2026. What isn't reached by then stays in the table below with its
gate and its control, so the table is the handover.

### Background

Atelier is a place where people build in one shared, persistent world and are present in it together. It has
three parts:

- The authority is netphysd on this FoundationDB fork. It holds the world and decides it.
- The client is a native Godot export with a flat mode and an OpenXR mode. The Steam Frame is its first
  headset. Its project will be `client/`, brought in from `V-Sekai-fire/hidama-cube-sandbox`.
- The web editor and its companion, in `editor/`, author characters today. Authoring in the client replaces
  them. There's no web client.

### Current condition

- An island in play ticks 30 to 40 times a second. The target is 64.
- The wire carries props and commands only: the classes `CLASS_PROP` and `CLASS_COMMAND`, and the operations
  GRAB, TAKE, STATE, and RELEASE. No player is on the tick, so a bot stands where its one cube is.
- Each session receives only the cubes in its player's halo 0. The feed gate and the visibility gate run on a
  live netphysd and pass on `main`.
- A native client speaks the wire in its own repository and passes headless tests. It has no OpenXR code, and
  there's no `client/` project in this tree.
- There's no voice, no account, no inventory, and no script made in the world. Nothing lowers a glTF
  interactivity graph to a guest.

### Goal

A person in a headset is in the world with a bot. This comes first, and nothing is allowed to delay it. Then,
in the order of what that person gains next:

1. A body: a VRM avatar with spring bones and capsule colliders on the head and hands.
2. Voice, placed at the speaker's head.
3. Pointing that selects the intended target, in the world and on flat panels.
4. Building, and the party, which goes where building happened.
5. An inventory for things and for logic.
6. Scripts made by hand in 3D, in the logic language's four forms: GuestRV, gdrel, glTF interactivity, and
   shrubbery.
7. Accounts, with two providers (GitHub and VRoid Hub) on one account, kept in the map host.
8. The map as the directory of worlds, and a front door: landing page and documentation, user portal, staff
   portal.
9. Interop: glTF at the 2.1 draft, pinned at `KhronosGroup/glTF` branch `draft-2.1`, commit
   `8f63bfc62dd12d242f7c77944191725e4086785f`; VRChat avatars in and content out; scripts that reach outside.

The second participant is a bot, then a second person in the flat client, then a second headset.

### Analysis

Four causes hold the gap open:

- The server knows cubes, not people, so presence has nothing to relay.
- Each tick waits on its own FoundationDB commit, so the commit's latency caps the rate.
- The client isn't in the tree and has no headset mode, so nothing a person in a headset does reaches the tick.
- The authority is a program of its own, not actors on a recruited role, so new work has no role to join.

### Countermeasures and plan

These methods are decided:

- Every step is functional. A task adds one small thing to a system that already runs end to end, and a session
  check runs everything that has landed after each landing. A landing that breaks an earlier ability is
  reverted. A study or an interface page is never the only thing a task delivers.
- Work is stolen. The table is one queue. Any free worker takes any ready task, and a blocked task goes back
  with what it waits for.
- The frontier decides what stays. Success is written before the run, as numbers a script can check, over
  eight different situations for each ability. A change stays only if a level's success rises and none falls.
  What a person sees in the headset is recorded beside the rates and never averaged into them.
- Bots and players use one interface: one wire, one sign-in, and no message, field, route, or branch for one
  kind only.
- Server work is full actors on recruited roles: coroutines on the one run loop, state machines with
  mailboxes, state in FoundationDB rows, and no thread, lock, private loop, or wall-clock read.
- No FNV hashing. Every hash this work adds or touches is BLAKE3. A format that fixes another digest by its
  own specification keeps it.
- Documentation goes to `main` as the work goes. A task's page is on `main` before its code starts.
- The first session runs on the authority as it is, with the body as three held cubes. Sign-in is gated
  against a scripted provider. The server owns sound positions and traced reverb, and the client does the last
  head-tracked step. The authority stays on a desk beside the headset.

The table is the queue. A state is one of ready, taken, landed, or cut. "Ready after" names what must land
first. A cut task keeps its row.

| Task | What it is | Gate | Planted control, which must fail | State |
| --- | --- | --- | --- | --- |
| Step 1 | Land the feed and visibility gates | The granted client sees its feed, and its GRAB commits | An ungranted player commits nothing | Landed |
| Step 2 | Give each session its own halo 0 | On a live netphysd, every bot sees exactly the players within 50 m | With interest off, every viewer sees too much | Landed |
| `plan` | This sheet on `main` | Every task is a row with a gate, a control, and a state | A row with an empty cell is reported | Landed |
| `split` | The two documents divided into one-subject pages | Every old line is in exactly one page, and every link resolves | A planted dangling link is reported | Taken |
| `study_engine`, `study_guests`, `study_uro`, `study_logic`, `study_rest`, `actor_audit` | Reading the prior art and the four authority files. Not counted as progress | The first task that uses a finding works | That task's own control | Ready |
| `stand_ins` | A scripted head and hands for OpenXR, a scripted second client, a scripted sign-in provider | The session check runs with no person present | With the script stopped, the check reports no participant | Ready |
| `live_desk` | A cluster, the authority, a seeded zone, and a bot on one desk | The feed gate passes against it | An ungranted player commits nothing | Ready |
| `client_flat` | The client in `client/`, on the engine build it already works with, flat | The play-through connects, grabs, and sees the bot's cube move | With the relay stopped, the client says so | Ready |
| `map_merge` | The map host's integration and typed arguments, merged | Its suites and its contract gate pass on the merged head | Each suite's planted control | Ready |
| `headset_bot` | The client in OpenXR with a bot; head and hands as three held cubes; driven by the scripted stand-in and recorded | The recording shows the bot, and the bot's feed holds the three cubes | With the bot stopped, the check reports no peer | Ready after `client_flat`, `live_desk`, `stand_ins` |
| `engine_build` | One engine build with speech, spatial audio, and the lasso | The flat play-through passes on it | With the relay stopped, the client says so | Ready after `study_engine` |
| `vrm_local` | A VRM on the player, with spring bones and capsule colliders, that follows head and hands | Head and hand bones are within the stated distance of the scripted poses | With tracking unbound, the check fails | Ready after `client_flat` |
| `no_fnv` | A scan that fails on FNV; BLAKE3 in the common guest contract | The scan finds no FNV constant or function name | A planted FNV use is caught | Ready after `study_guests` |
| `actor_scan` | The thread scan extended to `fdbserver/netphys/` and the load client | The scan reports only what the audit lists | A planted thread is caught | Ready after `actor_audit` |
| `interfaces` | Numbers reserved once, and each seam fixed in its page. Not counted as progress | Every reserved number is in `core.json` and in one page | A number reserved twice is reported | Ready after `split` |
| `pointing` | The lasso, and a 3D hit mapped to a 2D point on a panel; a nearest-target pick if the build is late | A pointer aimed a few degrees off selects the intended target; a panel hit gives the expected point | With the lasso off, a near-miss selects the wrong target; a flipped axis | Ready after `engine_build` or `client_flat` |
| `authority_on_role` | The tick, leases, interest, and relay as actors on the recruited island-authority role, one responsibility at a time | The feed and visibility gates pass on the role; one seed gives one `Unseed` with faults on; a killed role is recruited again | With recruitment off, sessions don't resume | Ready after `interfaces`, `actor_audit` |
| `bots_as_actors` | The load bots as participants on the public wire, as actors | Committed state and every feed are the same whether inputs come from a client or a script | A bot-only field, a bot-only route, and a branch on kind are each caught | Ready after `actor_audit` |
| `players_on_tick` | `avatar`, `tracked_part`, and MOVE in the authority and the client | The vis-check equals the oracle, and one seed gives one `Unseed` | A position sent by a client; a planted miss | Ready after `interfaces`, `authority_on_role` |
| `speech_actor` | The speech actor on a recruited role, hosting the voice guest and forwarding within halo 0 | A speaker's frames reach exactly the listeners the oracle names; a killed role is recruited again | With interest off, a far listener hears; with recruitment off, voice stays down | Ready after `interfaces`, `study_guests` |
| `four_forms` | One script in GuestRV, gdrel, glTF interactivity, and shrubbery | The script answers the same questions in each form | A swapped edge in the graph; a dropped rule in gdrel; a changed instruction in the guest | Ready after `interfaces`, `study_logic` |
| `accounts` | Accounts, sessions, the device grant, and the VRoid Hub flow as machines in the map host, against a scripted provider | No valid token, no commit; a device code expires; two providers end on one account | A forged token; a stopped clock; a second account is made | Ready after `interfaces`, `study_uro`, `map_merge` |
| `wire_contract_gate` | The AsyncAPI document held to the code in both directions | Every class, command, and operation number is in both | A dropped class; a widened field; a misspelt operation | Ready after `interfaces` |
| `documents_rewrite` | The pages in Quarto, with figures, checks, and a style guide | Every page renders as web, EPUB, and PDF, and the name scan is clean | A planted person's name is reported | Ready after `split` |
| `body_on_tick` | The VRM body seen by the bot and by a second participant | Each peer's feed holds the avatar and its parts within the stated distance of the oracle | A planted miss | Ready after `players_on_tick`, `vrm_local` |
| `voice_heard` | A participant hears another, placed at the speaker's head | The frame is heard by the oracle's listeners within the stated delay | With interest off, a far listener hears | Ready after `speech_actor`, `engine_build`, `players_on_tick` |
| `build_and_party` | A build committed in its tick; the party follows the building | The build is in every halo-0 feed in its tick; the party's next point is where building happened | With the commit dropped, no feed shows the build | Ready after `players_on_tick` |
| `second_person_flat` | A second person in the flat client | Each of two clients sees the other move | With the relay stopped, the client says so | Ready after `players_on_tick` |
| `directory` | Zones as map objects; the client reads the map and joins the zone it names | The client joins the zone the map names | A map object that names no zone is refused | Ready after `accounts`, `map_merge`, `client_flat` |
| `front_door` | Landing page and documentation, user portal, staff portal; the certificate hash, rotated inside 14 days | The listener serves the hash of the certificate in use, which is under 14 days old | A certificate past 14 days fails the check | Ready after `accounts`, `map_merge` |
| `outside_port` | Scripts reach outside through outbox and inbox rows and one granted port | An outbox row leaves through the granted port, once | Without the grant, nothing leaves | Ready after `four_forms` |
| `inventory_store` | A person's inventory as rows on their account: things and logic | An entry is there after a restart; nobody takes from another's inventory | With the rule removed, they can | Ready after `accounts`, `interfaces` |
| `reverb_actor` | Traced reverb as a recruited actor, traced again when a build commits | The description is a function of the committed geometry and the seed | A build the tracer ignores | Ready after `voice_heard`, `build_and_party` |
| `script_in_3d` | Create and wire a script by hand; it runs | Three nodes and two wires on a cube: the committed effect equals the reference walk | A wire between ports of different types is accepted | Ready after `build_and_party`, `four_forms`, `pointing` |
| `inventory_in_hand` | The inventory on the wrist: pull a thing or a script out, put one back | A pulled entry is in every halo-0 feed in its tick and still in the inventory | A tampered content address is drawn; an entry whose terms forbid giving is given | Ready after `inventory_store`, `build_and_party`, `pointing` |
| `world_import` | One glTF scene with its script in as a world, and out again | The file validates against the pinned schemas and round-trips | A file that breaks a schema is accepted | Ready after `build_and_party`, `four_forms` |
| `vrchat_in` | A VRChat-style avatar or package brought in and worn | It arrives as an inventory entry and is seen by a peer | A tampered package is accepted | Ready after `body_on_tick`, `study_guests` |
| `sign_in_real` | One real sign-in with both providers on one account | The authority accepts the session | A forged token | Ready after `accounts`, `front_door`, `stand_ins` |
| `deploy` | The front door on the public deployment | The editor's files are byte-identical; one command rolls back | A changed editor file passes the dry check | Ready after `front_door`, `stand_ins` |
| `vrchat_out` | One avatar or prop out in a form that uploads. Nothing is uploaded by this work | The exported file passes the target's own checks | An entry whose terms forbid export is exported | Ready after `world_import`, `study_guests` |
| `second_headset` | Two people in headsets | A look by hand, recorded | None: it isn't a gate and isn't averaged into a rate | Ready after `second_person_flat`, a second device |
| `publish_documents` | The style guide and these pages published with the front door | The name scan is clean on what is published | A planted person's name is reported | Ready after `documents_rewrite`, `deploy` |
| `commit_overlap` | Overlap the commit of tick N with the step of tick N+1 | 99th-percentile commit latency stays under one tick period | With the overlap off, the rate falls back | Ready after `authority_on_role` |
| `presence_gate` | Pass the full presence gate | Bots see the oracle's peers every tick, on 8 of 8 seeds a level | Each planted defect is found on 8 of 8 | Ready after `players_on_tick` |
| `character_publish` | Author and publish a character | The artifact round-trips by digest | A tampered chunk fails its verification | Ready after `inventory_store` |
| `character_wear` | Wear the character in the world | Its player sees it in the headset, and so does a peer | An artifact that fails to verify isn't drawn | Ready after `character_publish`, `body_on_tick` |
| `handover` | This table true to the end state | Every row's state matches what is on `main` | A row marked landed with no commit is reported | Ready after everything that ran |

If time runs out, the cut is from the bottom of the table upward.

### Follow-up

A task is done when its gate passes and its control fails in the same run, not when it compiles. To run every
gate and print the table for a pull request, run `nix run .#gates`. A pull request that touches `editor/` also
needs the `editor` gate. A headset can't be driven by a gate, so the session itself is a look, by hand or by
the scripted stand-in, and what nobody could judge is written down as not judged.

## Overview

The design minimizes primitives and maximizes use cases. A fixed core is also the only thing a gate can judge,
because a gate tells correct from wrong only where correct is pinned. The closed set is short:

- One computational intermediate representation (IR): RISC-V (`rv64imac`), reached through the GuestRV ECALL
  ABI. Behavior written in C, in Lean4 MicroC, or as a glTF `KHR_interactivity` graph lowers to it. There's no
  second behavior virtual machine.
- One geometric IR: an operation algebra (CSG, SDF, and Slug) plus one factored primitive, `loop × keyframes ×
  basis`, over a closed basis set. A temporal basis is motion, a geometric basis is animated or sampled
  geometry, and the `logic` basis is behavior. See [Geometry codes](PROTOCOL.md#geometry-codes).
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

The party is the one mechanic the core schedules. It's a seeded point that pulls the crowd together and jumps
on a fixed cadence, so the hot island changes through a session. The authority announces it as a `command`,
not as a new primitive. It's the moving crowd that the halos and the migration path must survive. For its
schedule, see `event` in [`core.json`](core.json).

## The world

- There's one shared 3D world. Orientation is `SO3`. Positions are 64-bit integer micrometers, so precision is
  uniform across a frame of ±61 astronomical units. Everyone is in the world at the same time.
- Nothing is localized. There are no shards, instances, or copies. Two players next to each other always see
  each other, wherever and whenever they joined. The gate checks this.
- You can split the work. Inside the authority, divide the world however you like—Morton tiles, cores that own
  slices, or islands with their own lease—as long as players can't tell.
- Re-step is stateless. A world's working state lives in the FoundationDB Tuple layer, not in the interpreter.
  Each tick reads its state, advances, writes it back, and commits, so the virtual machine between ticks is
  disposable.
- The target is 64 ticks a second, a budget of 15.6 ms. The FoundationDB commit dominates that budget. The
  reference rate is 20 ticks a second, and a physics island measures 30 to 40. See [The tick](#the-tick).

## Strata and layers

A player is on exactly one stratum at a time and starts on a default one. A stratum is whatever the product
makes it: a plaza, a stage, or a workshop.

- There's no terrain grid. The world is the built, committed state, so you can go where something was built.
- To switch strata, use `LAYER`. The switch is valid when the target stratum is exposed where the player is and
  the player holds it. Asking for the stratum you're on does nothing.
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
- The host's answer must equal the reference oracle exactly. The gate plants misses that the check must catch.
- An outer halo costs its budget, not its radius. The entity count of a shell grows with the cube of its
  radius, so the geometric IR aggregates each ring to a fixed representation count.

## The tick

The authority is a deterministic-lockstep peer built on a database. The model follows Terrano and Bettner,
"1500 Archers on a 28.8" (Game Developers Conference, 2001): peers exchange commands, and a command runs a
fixed number of turns after it's issued.

- The turn delay is one tick, written t+1. Inputs committed during tick _t_ take effect at tick _t+1_.
- A commit has one tick period to land, not one frame. At 20 ticks a second, the period is 50 ms and a commit
  takes about 13 ms. At 64 ticks a second, the period is 15.6 ms.
- By design, no commit blocks its own tick: tick _t+1_ steps while tick _t_ commits. netphysd doesn't do this
  yet. Each island waits on its commit. The task `commit_overlap` of the plan removes the wait.
- To calibrate, keep the 99th-percentile commit latency below one tick period as you add islands and
  FoundationDB roles. Beyond that load, the authority falls behind.

> Important: A tick that runs late is never made up. A recovery of the transaction system stalls the commits of
> every island together.

## The ECALL ABI

The guest talks to the host through a small, fixed ECALL application binary interface (ABI) over the
FoundationDB Tuple layer. For the operation table, see
[The GuestRV ECALL ABI](PROTOCOL.md#the-guestrv-ecall-abi). For the numbers, see `abi` in
[`core.json`](core.json).

- The operations are fixed, and the guest logic isn't. A guest is an ordinary `rv64imac` ELF that reads tuple
  keys, decides, and commits. The host runs no game logic.
- From guest to host, the guest sets tuple bytes (op 30), commits them under an owner-key lease (op 32),
  reports a result (op 1), and exits (op 93). The commit is the only way state becomes durable.
- From host to guest, the host returns tuple bytes (op 31) and key-ordered range queries, so the guest sees the
  same bytes in the same order on every node.

## SCULPT: the committed action

SCULPT, which means build, is the one action the core fixes. The authority meshes the build—a CSG, SDF, or Slug
operation tree, or a `loop × keyframes × basis` expansion—and commits it to the one world under an owner-key
lease (op 32) in the same tick. From the commit, everyone sees the build and it's saved. Two nodes can't both
claim the same owner key.

SCULPT is deterministic. The gate checks that a change replays to a bit-identical `Unseed`, so there's no table
of weighted outcomes. If a product has a random pull, it isn't part of the core. See `sculpt` in
[`core.json`](core.json).

## The migration path

A node holds a world, or an island of it, under an owner-key lease, and the durable state is in FoundationDB. A
fresh node takes the lease, reads the committed state, and resumes the tick bit-identically. No virtual-machine
state crosses between them.

The acceptance test has three parts. Node A commits through its budget and reports 64. Node B, a fresh
interpreter, resumes and reaches 128, which is twice the budget. The planted `NO_RESUME` control reaches 64 and
fails. See `migration` in [`core.json`](core.json).

## The gate

A change is done when it passes the gate, not when it compiles. Every change ships a planted control that must
fail in the same run, which catches a gate that always passes.

| Check       | Pass condition                                                                    |
| ----------- | --------------------------------------------------------------------------------- |
| Determinism | Two same-seed runs print a bit-identical `Unseed`, with no fork                   |
| No error    | The run emits no `SevError` trace event                                           |
| Assertion   | The workload's own `expectReport` or `check()` holds                              |
| Vis-check   | The host's area of interest for halo 0 matches the oracle; a planted miss is caught |
| Control     | The planted no-op or `NO_RESUME` control fails in the same run                    |
| Migration   | Node A reports 64, and node B resumes to 128                                      |
| Presence    | Bots see exactly the oracle's peers every tick, on 8 of 8 seeds a level           |
| Build       | The nix development shell builds; format, tidy, and netphys pass                  |

The presence gate runs in levels: the relay in simulation, then the relay on a real network with loss and
reordering, and then the client. A person in the headset is the last check. That finding is never averaged
into a rate.

## Capacity and passing

A tick costs `step(owned) + AOI(owned × neighbors-in-halo-0) + halo-read + commit(changed owned)`, where AOI is
the area-of-interest pass. At a fixed density, the number of neighbors in the bubble is constant, so the cost
is linear in owned entities. It's also linear in cores when you add cores along with world. The outer halos add
only their bounded per-ring budget.

The cost stops being linear in three cases: when density rises, when the party pins one tile to one core, and
when the slowest core holds back the rest. To keep it linear, use tiles that are big relative to the halo
radius, bound the density of each tile, and keep the cost of each entity low.

On the wire, an entity is a fixed 100-byte packet, so the send cost is 100 bytes multiplied by the visible
entities and by the rate. A quiet entity sends nothing, the decoder dead-reckons so the authority sends fewer
frames, and a looped keyframe costs only its changes.

The only measurement is one desk run of the migration gate at commit `7605721`. This document claims no player
count, throughput, or cloud result.

## Rules

- The world is closed. An operation, class, verb, content kind, geometric operation, or basis that isn't listed
  isn't valid. Numbering is append-only. There's no open extension range.
- Nothing is localized. There's no shard, instance, or per-player copy of the world. The vis-check enforces it.
- The system is deterministic by construction. Every FoundationDB read is key-ordered, and every container
  that's iterated is a `std::vector`. One iteration over an `unordered_map` breaks `Unseed` and fails the gate.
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

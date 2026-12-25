# Inventory: physics, kernels and scale

This page lists what exists in this repository for the physics guest and its recorded experiments, the kernels written
in Lean, the accelerator design, the proved spatial codes, and the reference game used to study scale. It is one page
of [the inventory](innovations.md), which says how an entry is laid out and what each state means.

State of this page: written on December 24, 2026 from the tree at commit `ef3f6f4`. Nothing was run for it. A result
is quoted from the file that records it, and is marked "as recorded".

## The physics guest

### The physics guest

- **What it is:** Rigid cubes solved by augmented vertex block descent, written in Lean 4, with the contact and solve
  loops as kernels, and run as an `rv64imac` guest that the authority steps.
- **Where:** [`guests/avbd/lean/Cube/Engine.lean`], [`guests/avbd/lean/Cube/Guest.lean`], [`guests/avbd/slang/`],
  [`guests/avbd/guest/`].
- **State:** [built and gated][states]. Gate [`netphys-tools`][gates] drives a pinned release of the guest (`.#avbd-guest`, from
  [`V-Sekai-fire/interactor-avbd-guest`]) with [`resident_proof`] and [`flowrv_differential`].
- **Evidence:** The gated file is the pinned release, not a build of this source. The instruction count against
  another engine is 0.58 to 0.70, as recorded on December 6, 2026.
- **Used by:** [tick](tick.md) and [avatars and props](avatars_and_props.md); the tasks [`live_desk`][plan] and
  [`build_and_party`][plan].
- **Easy to forget because:** the header of [`Engine.lean`] still describes an older solver.
- **Related:** [the resident world](innovations_authority.md#the-resident-world-and-its-proof), [Lean programs as
  guests](innovations_interpreter_and_logic.md#lean-programs-as-guests).

### The guest's frontier and translation checks

- **What it is:** Seven levels of eight seeds with three planted defects, and a check that the result is bit-exact
  when the world is moved by whole metres out to about 61 astronomical units.
- **Where:** [`guests/avbd/frontier.sh`], [`guests/avbd/translation.sh`], [`guests/avbd/tools/gate.sh`].
- **State:** [built and ungated][states]. The scripts carry their own controls (no iterations, a wide margin, gravity reversed,
  a nudge of 1e-11 m), but no gate of this repository runs them, and the nested workflow file doesn't run here.
- **Evidence:** The page says six levels; the script has seven.
- **Used by:** [gate](gate.md), as an example of levels and seeds.
- **Easy to forget because:** the physics has its own gate that the gate runner never calls.
- **Related:** [frontier learning records](innovations_tooling.md#frontier-learning-records).

### The held cube that launched its neighbours

- **What it is:** A recorded live drag replayed offline. The cause was a held cube driven at any speed to a hand 2.6 m
  away; the fix caps its speed at 1.25 times the hand's, with a floor of 3 m/s.
- **Where:** [`guests/avbd/spike/drag-launch/`], [`guests/avbd/lean/Cube/DragLaunch.lean`]; an earlier attempt in
  [`guests/avbd/spike/preserve/`].
- **State:** [experiment with a recorded result][states]: the frontier rose from 28 to 38 of 48, and the worst neighbour's
  flight fell from 56.69 m to 0.34 m. The fix is in the engine.
- **Evidence:** One check of the experiment is not calibrated (2 of 8), as its page records. The earlier attempt's
  explanation is marked superseded.
- **Used by:** [tick](tick.md#motion-and-actions).
- **Easy to forget because:** Not applicable.
- **Related:** [hand tracking](innovations_authority.md#hand-tracking).

### The weld

- **What it is:** One constraint of six rows, "child equals parent plus offset", for holds, mounts and trains.
- **Where:** [`guests/avbd/spike/weld-hold/`], [`guests/avbd/lean/Cube/Weld.lean`].
- **State:** [experiment with a recorded result][states]: 0 micrometres of error at one astronomical unit, and equal to or
  better than the driven hold.
- **Evidence:** A Lean oracle only.
- **Used by:** [avatars and props](avatars_and_props.md); the task [`tapered_capsule_collider`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [bodies of several kinds in one solver](#bodies-of-several-kinds-in-one-solver).

### Bodies of several kinds in one solver

- **What it is:** Contacts, welds and springs in one sweep, with one rule for success: at rest, with a residual of at
  most 1 mm. With it comes a plan of six steps to bring these bodies to the live world.
- **Where:** [`guests/avbd/spike/avbd-bodies/README.md`], [`guests/avbd/spike/avbd-bodies/PLAN.md`],
  [`guests/avbd/lean/Cube/Bodies.lean`].
- **State:** [experiment with a recorded result][states]: three cases pass with residuals of 0.5, 0.0 and 0.000002 mm, and both
  controls fail at 1900 and 2302 mm. The plan beyond its first step is parked.
- **Evidence:** A Lean oracle only. The plan still says chain and cloth fail.
- **Used by:** [avatars and props](avatars_and_props.md); the tasks [`vrm_local`][plan] and [`body_on_tick`][plan].
- **Easy to forget because:** spring bones on the authority's side would start here, not from nothing.
- **Related:** [spring bones added at load](innovations_client_and_editor.md#spring-bones-added-at-load).

### The constraint row as one gate

- **What it is:** A note that compiles every kind of constraint to one row of the solver, and likens rows to relations
  of the logic language.
- **Where:** [`guests/avbd/lean/Cube/Gate.lean`].
- **State:** [model or proof only][states]. One contact row is checked; the bridge to the logic engine is only described.
- **Evidence:** See the file.
- **Used by:** [geometric IR](geometric_ir.md#two-irs-joined-at-the-logic-basis).
- **Easy to forget because:** Not applicable.
- **Related:** [the guest as relational rules](innovations_interpreter_and_logic.md#the-guest-as-relational-rules).

### The ground as placed data

- **What it is:** 256 cubes placed from slots in Morton order as data, with a general operation that places a body.
- **Where:** [`guests/avbd/spike/ground-uses/`], [`guests/avbd/lean/Cube/Uses.lean`].
- **State:** [experiment with a recorded result][states]: placing and starting give equal digests on all four islands; controls
  for row order, zero pitch and an unknown operation are caught.
- **Evidence:** In its first step one planted defect passes when it shouldn't, as its page records.
- **Used by:** [world](world.md#the-start-state).
- **Easy to forget because:** Not applicable.
- **Related:** [scene placement rows](innovations_authority.md#scene-placement-rows).

### Sleeping islands at scale

- **What it is:** A scaled model of 156,716 players with 20 things each, with resting islands asleep.
- **Where:** [`guests/avbd/spike/cpk-sleep/`].
- **State:** [experiment with a recorded result][states]: 3137 projected cores awake, 710 asleep, and 1312 with a poke every 10
  seconds; the worst tick was 128 ms in the poke run. Recorded on December 7, 2026.
- **Evidence:** Sleep is switched on in the guest.
- **Used by:** [limits](limits.md) and [tick](tick.md#capacity-and-passing).
- **Easy to forget because:** Not applicable.
- **Related:** [silent islands](innovations_authority.md#silent-islands).

### The solver compared with two other engines

- **What it is:** One start state run in this solver and in two other physics engines, a reference engine used as an
  oracle for resting stacks, and a timing on one core.
- **Where:** [`guests/avbd/spike/differential/`], [`guests/avbd/spike/mujoco-oracle/`], [`guests/avbd/spike/industry-par/`].
- **State:** [experiment with a recorded result][states]: better on a fall and a tower, worse on a slide and a throw (the throw
  ends 891 mm off against 50 mm); an eight-cube tower's error fell from 22.0 to 7.3 mm after the detection margin was
  separated from the rest depth; time is 0.54 to 1.02 of the other engine's awake, and 3.0 on one layout. Recorded on
  December 7, 2026.
- **Evidence:** Friction and squeeze-out faults are recorded with no fix. The oracle is valid on one seed.
- **Used by:** [limits](limits.md).
- **Easy to forget because:** Not applicable.
- **Related:** [the physics guest](#the-physics-guest).

### Solver speed-ups that were rejected

- **What it is:** Fewer iterations, an accelerated iteration, substeps, symmetric sweeps, one global solve over all
  bodies, and an integer constraint solver.
- **Where:** [`guests/avbd/spike/solver-acceleration/`], [`guests/avbd/spike/global-solve/`].
- **State:** [decided not built][states]. The first group is recorded as "all rejected"; the global solve holds only at 20 to
  100 times the cost; the integer solver "fails as a tick solver" and was stopped on December 7, 2026.
- **Evidence:** A 136-brick pyramid took 173 ms cold and 0.24 ms warm. One script of the ladder was written and never
  run.
- **Used by:** nothing.
- **Easy to forget because:** each is a natural thing to propose again.
- **Related:** [coloured blocks over cores](#coloured-blocks-over-cores).

### Coloured blocks over cores

- **What it is:** The solve split into coloured blocks across threads, where the answer depends on the number of
  blocks and never on the number of threads.
- **Where:** [`guests/avbd/spike/coloured-cores/`].
- **State:** [experiment with a recorded result][states]: a best gain of 1.24 times, usually 1.04 to 1.09, because contacts and
  the broad phase stay on one core.
- **Evidence:** The setting of four blocks and two threads passes 7 of 7 levels and catches 21 of 21 defects.
- **Used by:** [limits](limits.md).
- **Easy to forget because:** the same colouring idea was reused for commits in the reference game, where it works on
  transactions.
- **Related:** [block-coloured commits](#block-coloured-commits).

### The engine in a browser

- **What it is:** The same tick and frame compiled to threaded WebAssembly for a page.
- **Where:** [`guests/avbd/lean/Cube/Page.lean`], [`guests/avbd/guest/page_main.c`], [`guests/avbd/guest/build-wasm.sh`].
- **State:** [built and ungated][states]. No result is recorded. The build script holds paths of one machine.
- **Evidence:** None.
- **Used by:** nothing. There is no web client.
- **Easy to forget because:** Not applicable.
- **Related:** [the physics guest](#the-physics-guest).

## Kernels and the accelerator

### One kernel source for processor and graphics card

- **What it is:** A kernel written once in MicroC inside Lean, with a lane index, a barrier and shared arrays. Lean
  defines its meaning and refuses a kernel whose result depends on lane order. It is printed to a shading language and
  to C.
- **Where:** `guests/microcKernel/lean/MicroCKernel.lean`, `guests/microcKernel/lean/Emit.lean`,
  `guests/microcKernel/run_proof.sh`, `guests/microcKernel/host/`.
- **State:** [experiment with a recorded result][states]: the same bytes from Lean, two graphics cards, a software rasteriser, a
  native processor and `rv64imac`, with median round trips of 29.4, 43.1 and 47.2 microseconds, and all four planted
  defects refused. Recorded on December 19, 2026.
- **Evidence:** `gates/tick-lanes.sh` builds the printer but doesn't run this proof. A timing on host-visible buffers
  ran 70 times slower than on device memory.
- **Used by:** [design notes](design_notes.md#the-machine).
- **Easy to forget because:** Not applicable.
- **Related:** [the interpreter written once in
  Lean](innovations_interpreter_and_logic.md#the-interpreter-written-once-in-lean).

### The accelerator design

- **What it is:** A design for a recruited role that runs guest kernels on a processor or a graphics card: one guest
  file describes a group of lanes, runs are cut at guest calls into jobs, and jobs are routed by latency. It also sets
  out exact numbers on graphics cards (order-independent sums in small limbs, then checked single precision, then
  doubles as three singles), and lists what was rejected.
- **Where:** `guests/microcKernel/ACCELERATOR.md`.
- **State:** [model or proof only][states]. Only the printer the graphics path depends on is built. The exact-number scheme has
  no code and "needs sweeps before it is trusted".
- **Evidence:** Rejected, with reasons in the note: direct shader code, native kernels, many scalar machines, vector
  instructions in place of lanes, a compiler framework, and work inside storage servers. The ruling is that only
  RISC-V runs.
- **Used by:** [voice](voice.md) and [atelier](atelier.md); the tasks [`reverb_actor`][plan] and [`speech_actor`][plan].
- **Easy to forget because:** it moved twice and now sits in a guest's directory, with only a pointer from the
  citation file.
- **Related:** [one kernel source](#one-kernel-source-for-processor-and-graphics-card).

### The model converter

- **What it is:** A converter from a trained model's exchange format to a pinned tensor format, which refuses other
  versions and checks its output against a reference runtime.
- **Where:** `guests/microcKernel/frontend/onnx_to_stablehlo.py`; [`flake.nix`] (earlier version) (`.#onnx-to-stablehlo` and its check).
- **State:** [built and gated][states], by a check of the flake and not by a script under `gates/`. Planted controls: perturbed
  weights, another format version, and a symbolic dimension.
- **Evidence:** Lowering from the tensor format to kernels isn't built.
- **Used by:** [voice](voice.md).
- **Easy to forget because:** the gate runner doesn't list it.
- **Related:** [the accelerator design](#the-accelerator-design).

### The tick lanes

- **What it is:** The area-of-interest scan as lane kernels, one zone for each group and one pair of players for each
  lane, with proofs that a Morton prefix is a tree node and that the scan is complete.
- **Where:** `guests/microcKernel/lean/TickLanes.lean`, `guests/microcKernel/lean/TickLanesEmit.lean`,
  `guests/microcKernel/FLOW_LANES.md`, `guests/microcKernel/run_tick_lanes_proof.sh`.
- **State:** [built and gated][states]. Gate [`tick-lanes`][gates]; planted controls: two kernels with a race must be refused.
- **Evidence:** Wall time, speed-up and bot count are "not established", as the note records. The byte comparison and
  one printer defect are checked only by the script the gate doesn't run.
- **Used by:** [presence](presence.md) and [tick](tick.md#capacity-and-passing).
- **Easy to forget because:** Not applicable.
- **Related:** [the kinetic certificate](#the-kinetic-certificate).

### The kinetic certificate

- **What it is:** An analysis that treats the 2 m band between entering and leaving halo 0 as a certificate of a
  kinetic data structure: a pair that stays inside its band raises no event, so a quiet pair costs no message, and the
  cost for each actor is in proportion to the events, not to the population.
- **Where:** `guests/microcKernel/FLOW_LANES.md`, `guests/microcKernel/CORE_FLOOR.md`, the theorems `sees_band` and
  `sees_fixpoint` in `guests/microcKernel/lean/VisCheck.lean`.
- **State:** [model or proof only][states]. The proofs are built by [`tick-lanes`][gates]; the quiet control is counted by
  `scaling_differential`.
- **Evidence:** A gap of about 109 times between a cold and a steady tick at 4096 players, as recorded.
- **Used by:** [presence](presence.md#why-rings-and-not-one-radius) and [tick](tick.md#capacity-and-passing); the task
  [`players_on_tick`][plan].
- **Easy to forget because:** it is the argument for why dead reckoning and the band are cheap, and it is written in a
  guest's notes.
- **Related:** [motion samples](innovations_authority.md#motion-samples-and-the-position-predictor), [message
  growth](innovations_authority.md#message-growth-with-population).

### The floor on cores

- **What it is:** A lower bound for 22,000 players from compute, the speed of light and the quorum: about 8 cores
  across exactly 3 separated nodes at most about 300 km apart.
- **Where:** `guests/microcKernel/CORE_FLOOR.md`.
- **State:** [model or proof only][states]. The note says it "is not a validated capacity run".
- **Evidence:** The same note explains poor scaling by connected UDP pinning a player to a process. That is a reading
  of the code with no measurement, and [the plan](CORE.md#follow-up) says the cause of the wall isn't measured.
- **Used by:** [limits](limits.md).
- **Easy to forget because:** Not applicable.
- **Related:** [the commit wall](#the-commit-wall).

## Proved spatial codes

### The proved Morton code

- **What it is:** A two-dimensional Morton encode and decode specified in Lean, proved to round-trip and to be
  injective for all 16-bit coordinates, and printed as C.
- **Where:** [`layers/vsekaiCommons/morton/lean/GarrisonMorton.lean`], [`layers/vsekaiCommons/morton/lean/Export.lean`] (earlier version),
  [`layers/vsekaiCommons/morton/morton2d_gen.c`], [`layers/vsekaiCommons/morton/morton2d_gen.h`].
- **State:** [built and gated][states]. Gate [`morton-regen`][gates] fails when the committed C isn't what Lean prints. It has no planted
  control.
- **Evidence:** The same facts are proved again in `TickLanes.lean`.
- **Used by:** [world](world.md) and [design notes](design_notes.md).
- **Easy to forget because:** the authority places islands with a different, three-dimensional code written by hand.
- **Related:** [placement by position](innovations_authority.md#placement-by-position).

### The view scan and the row kernels

- **What it is:** A fixed-point decision of keep, near or enter over a run of players, in a one-pass form and a
  two-pass form that vectorises; and two small kernels that decode a row's state byte and decide which write is newer.
- **Where:** [`layers/vsekaiCommons/morton/lean/GarrisonScan.lean`], [`GarrisonRow.lean`] and [`GarrisonBits.lean`] in the
  same directory; [`layers/vsekaiCommons/morton/scan_run_gen.c`], [`layers/vsekaiCommons/morton/row_gen.c`].
- **State:** [built and gated][states]. Gate [`morton-regen`][gates].
- **Evidence:** The row kernels are compiled but nothing calls them. A proved population count is built and has no
  user. A vector file names a test that isn't in the tree.
- **Used by:** [presence](presence.md).
- **Easy to forget because:** the keep and enter decision exists in four places: here, in the tick lanes, in the
  visibility check and in the reference game.
- **Related:** [the visibility check](innovations_authority.md#the-visibility-check).

### The Morton radix tree

- **What it is:** A tree over players sorted by Morton code, in which a box query returns contiguous runs.
- **Where:** [`layers/vsekaiCommons/morton/morton_tree.hpp`].
- **State:** [built and ungated][states]. It is compiled into the reference game and has no test of its own.
- **Evidence:** Its comments cite tools that aren't in the tree.
- **Used by:** nothing in the contract.
- **Easy to forget because:** Not applicable.
- **Related:** [the tick lanes](#the-tick-lanes).

## The reference game and scale

### The reference game on the database

- **What it is:** A fishing game from a public scaling challenge, as single-threaded processes that share the world
  only through the database, with a browser client, bots and a referee.
- **Where:** [`layers/vsekaiCommons/game/`] (earlier version) (`server/`, `tidepool/`, `tidecore/`, `udp/`, `wire/`, `json/`, `tickpool/`,
  `bot/`, `web/`, `tool/`), [`layers/vsekaiCommons/fdb/fdb_layer.hpp`].
- **State:** [built and gated][states]. Gate [`tidepool`][gates] builds it and runs two codec tests. It does not run the game.
- **Evidence:** The referee's pass marks are constants in [`layers/vsekaiCommons/game/bot/tidepool_bot.cpp`] (earlier version). It ticks
  at 20 a second, not the contract's 32. Parallel loops run in order on one thread by decision: parallelism comes from
  more processes.
- **Used by:** [limits](limits.md) and [lockstep](lockstep.md); the open items at the end of [the
  plan](CORE.md#follow-up).
- **Easy to forget because:** the fork's own notes still list `tidepool`, `tidecore`, `tickpool`, `udp`, `wire` and
  `json` as layers of their own; they are directories of the game.
- **Related:** [the commit wall](#the-commit-wall).

### Block-coloured commits

- **What it is:** Players are cut into blocks by Morton code and each block commits in its own transaction; the
  database's conflict check verifies the colouring. A player crossing between blocks stays in the source block's row
  until the destination's commit is confirmed, so nobody is ever missing from the database.
- **Where:** [`layers/vsekaiCommons/fdb/fdb_layer_fdb.cpp`], [`layers/vsekaiCommons/game/server/world.cpp`] (earlier version),
  [`layers/vsekaiCommons/game/server/world.hpp`] (earlier version).
- **State:** [built and ungated][states]. The audit that counts crossings is off by default and no option sets it.
- **Evidence:** None recorded.
- **Used by:** [tick](tick.md#write-behind-commits) and [lockstep](lockstep.md); the task [`write_behind`][plan].
- **Easy to forget because:** it is a worked design for committing many actors without one large transaction, and it
  is in the game, not in the authority.
- **Related:** [coloured blocks over cores](#coloured-blocks-over-cores).

### Two copies, the relay between them and the load tools

- **What it is:** Two servers that own separate ranges of blocks on one cluster; a copy that reads its peers'
  committed rows and shows those players to its own clients; a load client that writes the real rows and reports
  commit latency; and a sweep of one to eight writers pinned to cores.
- **Where:** [`layers/vsekaiCommons/game/web/run_two_copy_gate.sh`], [`run_relay_gate.sh`], [`run_tide_mako_gate.sh`] and
  [`run_isolated_cores_sweep.sh`] in the same directory; [`layers/vsekaiCommons/game/tool/tide_mako.cpp`].
- **State:** [built and ungated][states]. Each script describes a control (both copies as one process, no relay, one cell for
  all writers); no gate runs them and no result is recorded.
- **Evidence:** One script cites an evidence page that isn't in the tree. The cluster scripts disagree about the
  storage engine.
- **Used by:** the open items at the end of [the plan](CORE.md#follow-up); the task [`roles_together`][plan].
- **Easy to forget because:** they need a live cluster, so the gate runner leaves them out.
- **Related:** [ghosts and failover](innovations_authority.md#ghosts-and-failover).

### The reference game's codecs

- **What it is:** The 100-byte packet and a tuple-encoded row written again from the Lean specification; a reader of
  positions that doesn't unpack the whole row; and a bit-identical packing of a whole player for handing a player
  between copies.
- **Where:** [`layers/vsekaiCommons/game/server/fabric.hpp`] (earlier version), [`fabric_test.cpp`] (earlier version), `decode_xy_test.cpp`, [`sim_row.hpp`] and
  [`sim_row_test.cpp`] in the same directory.
- **State:** [built and gated][states] for the position reader and the player row (gate [`tidepool`][gates]; planted controls: a negative
  coordinate, a truncated row, a wrong version, a corrupted field). The packet test is built with three controls of
  its own and isn't run by the gate.
- **Evidence:** The hand-off the row was made for isn't built, as [the plan](CORE.md#follow-up) records.
- **Used by:** [entity packet](entity_packet.md).
- **Easy to forget because:** Not applicable.
- **Related:** [the wire codec](innovations_authority.md#the-wire-codec).

### Server modes that are switched off

- **What it is:** Modes of the game's server that exist in code with their defaults never changed: surveys of history,
  chaining of read versions, not waiting for commits, a time budget for the database, reading the world back, and
  several planted defects.
- **Where:** [`layers/vsekaiCommons/game/server/world.hpp`] (earlier version).
- **State:** [parked][states]. The server's command line reads none of them.
- **Evidence:** Their comments cite tools that aren't in the tree.
- **Used by:** nothing.
- **Easy to forget because:** "not waiting for commits" and "a time budget for the database" are rules of the
  redesigned tick, and a first form of each is here.
- **Related:** [the tick redesign](innovations_authority.md#the-tick-redesign).

### The commit wall

- **What it is:** The game stops scaling at about 1,000 commits a second. One commit blamed a limit on open files; a
  correction the same day withdrew that.
- **Where:** commits `6604f9b` and `e7df626`; `49ce9db` for the tick's cuts made toward 22,000 players; [the
  plan](CORE.md#follow-up).
- **State:** [experiment with a recorded result][states]: the cause isn't measured, and the ramp from 1,000 to 22,000 players
  was "not measured here".
- **Evidence:** What remains is written in the plan: a harness pinned to cores, ruling out the bots' limit and the
  database's rate keeper, then the ramp.
- **Used by:** [limits](limits.md).
- **Easy to forget because:** one note in the tree still gives a cause as if it were known.
- **Related:** [the floor on cores](#the-floor-on-cores).

[`Engine.lean`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/lean/Cube/Engine.lean
[`fabric_test.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/game/server/fabric_test.cpp
[`flake.nix`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/flake.nix
[`flowrv_differential`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/flowrv_differential.cpp
[`GarrisonBits.lean`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/morton/lean/GarrisonBits.lean
[`GarrisonRow.lean`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/morton/lean/GarrisonRow.lean
[`guests/avbd/frontier.sh`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/frontier.sh
[`guests/avbd/guest/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/guest
[`guests/avbd/guest/build-wasm.sh`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/guest/build-wasm.sh
[`guests/avbd/guest/page_main.c`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/guest/page_main.c
[`guests/avbd/lean/Cube/Bodies.lean`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/lean/Cube/Bodies.lean
[`guests/avbd/lean/Cube/DragLaunch.lean`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/lean/Cube/DragLaunch.lean
[`guests/avbd/lean/Cube/Engine.lean`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/lean/Cube/Engine.lean
[`guests/avbd/lean/Cube/Gate.lean`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/lean/Cube/Gate.lean
[`guests/avbd/lean/Cube/Guest.lean`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/lean/Cube/Guest.lean
[`guests/avbd/lean/Cube/Page.lean`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/lean/Cube/Page.lean
[`guests/avbd/lean/Cube/Uses.lean`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/lean/Cube/Uses.lean
[`guests/avbd/lean/Cube/Weld.lean`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/lean/Cube/Weld.lean
[`guests/avbd/slang/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/slang
[`guests/avbd/spike/avbd-bodies/PLAN.md`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/spike/avbd-bodies/PLAN.md
[`guests/avbd/spike/avbd-bodies/README.md`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/spike/avbd-bodies/README.md
[`guests/avbd/spike/coloured-cores/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/spike/coloured-cores
[`guests/avbd/spike/cpk-sleep/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/spike/cpk-sleep
[`guests/avbd/spike/differential/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/spike/differential
[`guests/avbd/spike/drag-launch/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/spike/drag-launch
[`guests/avbd/spike/global-solve/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/spike/global-solve
[`guests/avbd/spike/ground-uses/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/spike/ground-uses
[`guests/avbd/spike/industry-par/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/spike/industry-par
[`guests/avbd/spike/mujoco-oracle/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/spike/mujoco-oracle
[`guests/avbd/spike/preserve/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/spike/preserve
[`guests/avbd/spike/solver-acceleration/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/spike/solver-acceleration
[`guests/avbd/spike/weld-hold/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/spike/weld-hold
[`guests/avbd/tools/gate.sh`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/tools/gate.sh
[`guests/avbd/translation.sh`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/translation.sh
[`layers/vsekaiCommons/fdb/fdb_layer.hpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/fdb/fdb_layer.hpp
[`layers/vsekaiCommons/fdb/fdb_layer_fdb.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/fdb/fdb_layer_fdb.cpp
[`layers/vsekaiCommons/game/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/game
[`layers/vsekaiCommons/game/bot/tidepool_bot.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/game/bot/tidepool_bot.cpp
[`layers/vsekaiCommons/game/server/fabric.hpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/game/server/fabric.hpp
[`layers/vsekaiCommons/game/server/world.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/game/server/world.cpp
[`layers/vsekaiCommons/game/server/world.hpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/game/server/world.hpp
[`layers/vsekaiCommons/game/tool/tide_mako.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/game/tool/tide_mako.cpp
[`layers/vsekaiCommons/game/web/run_two_copy_gate.sh`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/game/web/run_two_copy_gate.sh
[`layers/vsekaiCommons/morton/lean/Export.lean`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/morton/lean/Export.lean
[`layers/vsekaiCommons/morton/lean/GarrisonMorton.lean`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/morton/lean/GarrisonMorton.lean
[`layers/vsekaiCommons/morton/lean/GarrisonScan.lean`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/morton/lean/GarrisonScan.lean
[`layers/vsekaiCommons/morton/morton2d_gen.c`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/morton/morton2d_gen.c
[`layers/vsekaiCommons/morton/morton2d_gen.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/morton/morton2d_gen.h
[`layers/vsekaiCommons/morton/morton_tree.hpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/morton/morton_tree.hpp
[`layers/vsekaiCommons/morton/row_gen.c`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/morton/row_gen.c
[`layers/vsekaiCommons/morton/scan_run_gen.c`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/morton/scan_run_gen.c
[`resident_proof`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/resident_proof.cpp
[`run_isolated_cores_sweep.sh`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/game/web/run_isolated_cores_sweep.sh
[`run_relay_gate.sh`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/game/web/run_relay_gate.sh
[`run_tide_mako_gate.sh`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/game/web/run_tide_mako_gate.sh
[`sim_row.hpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/game/server/sim_row.hpp
[`sim_row_test.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/game/server/sim_row_test.cpp
[`V-Sekai-fire/interactor-avbd-guest`]: https://github.com/V-Sekai-fire/interactor-avbd-guest
[gates]: innovations_tooling.md#every-gate
[plan]: CORE.md#countermeasures-and-plan
[states]: innovations.md#how-to-read-an-entry

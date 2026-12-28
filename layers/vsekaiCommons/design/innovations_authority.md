# Inventory: the authority

This page lists what exists in this repository for the authority: the program that holds an island, its leases, who
may act, what each session is fed, how motion is predicted, and the role that is to replace the program. It is one
page of [the inventory](innovations.md), which says how an entry is laid out and what each state means.

State of this page: written on December 24, 2026 from the tree at commit `ef3f6f4` and from the branches named in each
entry. Nothing was run for it. A result is quoted from the file that records it, and is marked "as recorded".

## The program and its seams

### The authority program

- **What it is:** One process that steps the physics guest of each island it holds and commits every tick under that
  island's lease. It serves sessions over WebTransport and takes GRAB, TAKE, STATE and RELEASE.
- **Where:** [`fdbserver/netphys/netphysd_main.cpp`] (earlier version), [`fdbserver/netphys/NetphysCore.h`] (earlier version),
  [`fdbserver/netphys/run_local.sh`].
- **State:** [built and gated][states]. The gates are [`netphysd-seal`][gates], [`feed-gate`][gates] and [`vis-gate`][gates]; their controls are in the
  entries below.
- **Evidence:** `tick.md` records 28 to 38 ticks a second under load, unevenly, as recorded. The fork's notes record a
  step of 4 to 13 ms and a commit of 12 to 14 ms for an island in play.
- **Used by:** [tick](tick.md#what-each-authority-does-today); the tasks Step 1, Step 2 and [`live_desk`][plan].
- **Easy to forget because:** the role in [`fdbserver/islandauthority/`] (earlier version) is the future home, so a reader may look there
  and find an empty tick.
- **Related:** [the recruited role](#the-island-authority-as-a-recruited-role), [the tick
  redesign](#the-tick-redesign).

### The layer and its two seams

- **What it is:** The authority's logic is a library that names no runtime type. Seam A is a transaction concept
  (`get`, `getRange`, `set`, `clear`, `commit`, `onError`, `reset`); seam B is a small input and output driver (clock,
  entropy, datagrams in and out). The same code runs over the simulator, over the client library, and over an
  in-memory transaction with planted faults.
- **Where:** [`fdbserver/netphys/INetphysTxn.h`], [`fdbserver/netphys/IIoDriver.h`], [`fdbserver/netphys/CARVE_MAP.md`],
  [`fdbserver/netphys/tools/MemTxn.h`], [`fdbserver/workloads/NetphysFlowTxn.h`].
- **State:** [built and gated][states]. [`netphysd-seal`][gates] proves the boundary; [`netphys-tools`][gates] runs the layer over [`MemTxn.h`].
- **Evidence:** [`CARVE_MAP.md`] lists what moved and what stays in the workload. It still describes the carve as a plan
  in places.
- **Used by:** [tick](tick.md); the task [`authority_on_role`][plan].
- **Easy to forget because:** the in-memory transaction with armed commit faults is under `tools/`, so a new proof may
  be written against a live cluster when it needs none.
- **Related:** [the seal](#the-seal), [the simulation driver](#the-simulation-driver-of-the-layer).

### The seal

- **What it is:** A check that a change to the fork's own sources rebuilds neither the client library nor the exported
  runtime, and that the program links only what it names and starts with no cluster.
- **Where:** `gates/netphysd-seal.sh`, `gates/scripts/check_library_leaves_out_hidama.py`, [`flake.nix`] (earlier version)
  (`lib.hidamaPaths`).
- **State:** [built and gated][states]. Gate [`netphysd-seal`][gates]; planted controls: a byte appended to `flow/Error.cpp` must move
  all three derivations, and lease mode with no node id must exit with an error.
- **Evidence:** The gate's own comments record that it once tested a program that was not the checkout's, because the
  wrong source was laid.
- **Used by:** [design notes](design_notes.md#the-layers-rule); every task that builds the program.
- **Easy to forget because:** Not applicable.
- **Related:** [the layer and its two seams](#the-layer-and-its-two-seams).

### The simulation driver of the layer

- **What it is:** A simulation workload that drives the carved layer over the simulator's sockets and transactions:
  many sessions, requests routed to the access check, and a STATE feed to every session.
- **Where:** [`fdbserver/workloads/NetphysServer.cpp`], [`fdbserver/workloads/NetphysServer.toml`].
- **State:** [built and ungated][states]. No script under `gates/` names the workload.
- **Evidence:** The `.toml` states the pass rule (no fork, two runs with one `Unseed`). No result is recorded in the
  tree.
- **Used by:** nothing yet. The task [`authority_on_role`][plan] replaces it.
- **Easy to forget because:** it is a workload among the upstream ones and no gate runs it.
- **Related:** [the owner loop's simulation twin](#the-program-on-the-databases-own-runtime).

### The program on the database's own runtime

- **What it is:** A second build of the authority on the database's run loop and coroutines, built apart from the
  fork. It serves WebTransport with no cluster and hosts no island yet. With it come three proofs: the edge keeps no
  stale state behind a full socket, no lease call resumes a freed frame, and an owner loop that keeps one commit in
  flight while it steps the next tick.
- **Where:** [`packaging/netphys-flow/NetphysdFlow.cpp`] (earlier version), `packaging/netphys-flow/NetphysFlowEdge.h`,
  [`packaging/netphys-flow/NetphysFlowEdgeProof.cpp`] (earlier version), [`packaging/netphys-flow/NetphysFlowProof.cpp`],
  [`packaging/netphys-flow/sim/NetphysFlow.cpp`].
- **State:** [built and gated][states]. Gates [`netphysd-flow`][gates], [`netphysd-flow-asan`][gates] and [`netphysd-flow-sim`][gates]. Planted control: a
  resume into a freed frame must be stopped by the address sanitizer. The first and third gates have no planted
  control in their scripts.
- **Evidence:** `tick.md` names the owner loop as "the starting point for write-behind".
- **Used by:** [tick](tick.md#what-each-authority-does-today); the tasks [`authority_on_role`][plan] and [`write_behind`][plan].
- **Easy to forget because:** it is under [`packaging/`] (earlier version), where a reader expects installers. The overlap of one tick's
  commit with the next tick's step is already written there.
- **Related:** [the freed frame after a stall](#the-freed-frame-after-a-stall), [the tick
  redesign](#the-tick-redesign).

### The freed frame after a stall

- **What it is:** A recorded defect and its reproduction: when a database call stalls past a five-second give-up, the
  program resumes a coroutine frame that is already freed.
- **Where:** [`fdbserver/netphys/bug-a-fdb-stall-uaf.md`], [`packaging/netphys-flow/NetphysFlowProof.cpp`],
  `gates/netphysd-flow-asan.sh`.
- **State:** [experiment with a recorded result][states]. The note records four crashes, each at the give-up while the database
  was frozen or two of three servers were killed. The fix is proved on the runtime port only.
- **Evidence:** `gates/netphysd-flow-asan.sh` with its planted resume.
- **Used by:** [tick](tick.md#a-database-stall); the task [`write_behind`][plan].
- **Easy to forget because:** the note sits beside the sources, not in a design page.
- **Related:** [the drive loop](#the-drive-loop).

### The drive loop

- **What it is:** The program's event loop on Linux and Windows: a drive sleeps while its transaction is in flight
  even with a datagram queued, in place of spinning.
- **Where:** [`fdbserver/netphys/NetphysDrive.h`] (earlier version), `fdbserver/netphys/NetphysHost.h`,
  [`fdbserver/netphys/tools/drive_spin_proof.cpp`] (earlier version).
- **State:** [built and gated][states]. Gates [`netphys-tools`][gates] and [`windows-cross`][gates]; planted control: a drive that waits on the
  loop's whole set must wake too often.
- **Evidence:** The audit on branch `handover/desk-notes` records a data race on the ready queue of this loop.
- **Used by:** the task [`actor_scan`][plan], which lists it as an exception to remove.
- **Easy to forget because:** Not applicable.
- **Related:** [the actor scan](#the-actor-scan).

## Leases and ownership

### Island leases and fencing

- **What it is:** Each island has a lease row (owner, epoch, expiry) and a committed-tick counter. Every tick commit
  reads owner and epoch and moves the counter forward by exactly one, so a commit from a stale owner is refused and a
  commit that landed is never applied twice. Expiry governs only how fast a failover is.
- **Where:** [`fdbserver/netphys/NetphysLease.h`], [`fdbserver/netphys/NetphysKeys.h`],
  [`fdbserver/netphys/tools/lease_differential.cpp`], [`fdbserver/netphys/tools/IslandLeaseReference.h`].
- **State:** [built and gated][states]. Gate [`netphys-tools`][gates], step [`lease_differential`], which runs each operation against a
  reference written from the Lean specification and runs planted controls that must be caught. Its ninth part runs the
  owner loop's tick commit under armed commit faults.
- **Evidence:** `tick.md` records a term of 3000 ms, renewed every third of the term, with the expiry written from the
  wall clock.
- **Used by:** [tick](tick.md#the-lease-under-a-stall); the tasks [`authority_on_role`][plan], [`roles_together`][plan] and
  [`write_behind`][plan].
- **Easy to forget because:** the one-step move of the counter already settles an unknown commit result. A new
  idempotency scheme isn't needed.
- **Related:** [ghosts and failover](#ghosts-and-failover), [silent islands](#silent-islands).

### Ghosts and failover

- **What it is:** A node that does not own an island follows it as a ghost, replays its inputs, and adopts it at a
  target tick through the fence. Three proofs cover the adoption, the replay, and a cube thrown from one island to
  another.
- **Where:** [`fdbserver/netphys/tools/ghost_differential.cpp`], [`fdbserver/netphys/tools/ghost_replay_proof.cpp`] (earlier version),
  [`fdbserver/netphys/tools/throw_across_proof.cpp`].
- **State:** [built and gated][states]. Gate [`netphys-tools`][gates]; each tool carries its own planted controls.
- **Evidence:** [`ghost_replay_proof.cpp`] (earlier version) uses a coupling pass so that a dropped or reordered input changes the result.
- **Used by:** [tick](tick.md#restoring-or-moving-an-island); the task [`roles_together`][plan].
- **Easy to forget because:** the tools model the world with a few bodies; no live run with two nodes is in a gate.
- **Related:** [island leases and fencing](#island-leases-and-fencing), [placement by
  position](#placement-by-position).

### Silent islands

- **What it is:** An island whose cubes all sleep, with no hold, no pending operation, no forced snapshot and no
  staged retry, ticks once a second. Its commit carries a digest only and renews the lease.
- **Where:** [`fdbserver/netphys/NetphysSilent.h`], [`fdbserver/netphys/tools/silent_island_proof.cpp`].
- **State:** [built and gated][states]. Gate [`netphys-tools`][gates], step [`silent_island_proof`].
- **Evidence:** A scaled study in [`guests/avbd/spike/cpk-sleep/README.md`] projects 3137 cores awake against 710
  asleep, as recorded on December 7, 2026.
- **Used by:** [tick](tick.md#what-each-authority-does-today); the task [`write_behind`][plan].
- **Easy to forget because:** the saving is in the authority's loop, not in the physics guest, so a capacity estimate
  made from the guest misses it.
- **Related:** [sleep in the physics guest](innovations_physics_and_scale.md#sleeping-islands-at-scale).

### Placement by position

- **What it is:** An island's centroid is a Morton code, and nodes divide the code's range, so islands near each other
  land on one node. A request for an island another node owns is answered directly or forwarded.
- **Where:** [`fdbserver/netphys/NetphysMorton.h`], [`fdbserver/netphys/NetphysRoute.h`],
  [`fdbserver/netphys/tools/route_differential.cpp`], [`fdbserver/netphys/run_routing_gate.sh`].
- **State:** [built and gated][states] for the encoder and the placement rule ([`netphys-tools`][gates], step [`route_differential`]). The
  two-node run in [`run_routing_gate.sh`] is in no gate.
- **Evidence:** [`route_differential.cpp`] checks the encoder against fixed vectors of the positional-key specification.
- **Used by:** [overlays](overlays.md#the-directory-and-islands) and [directory](directory.md); the task
  [`roles_together`][plan].
- **Easy to forget because:** a second, two-dimensional Morton code generated from Lean is under
  [`layers/vsekaiCommons/morton/`] (earlier version), and the two aren't the same code.
- **Related:** [the proved Morton code](innovations_physics_and_scale.md#the-proved-morton-code).

### Ownership by nearness

- **What it is:** A rule for which player's node should own an island: the depth of the smallest octree cell that
  holds both points, with a challenger taking over only when two levels deeper.
- **Where:** [`fdbserver/netphys/NetphysProximity.h`], [`fdbserver/netphys/tools/proximity_differential.cpp`].
- **State:** [built and gated][states]. Gate [`netphys-tools`][gates], step [`proximity_differential`], against a shared vector stream with
  a pinned fingerprint.
- **Evidence:** The fingerprint is FNV and is on the allowlist of [hashing](hashing.md#the-fnv-that-is-left).
- **Used by:** nothing yet.
- **Easy to forget because:** no page of the contract names it.
- **Related:** [placement by position](#placement-by-position).

### Merging and splitting islands

- **What it is:** A broad phase that predicts when bodies of two islands will touch, and a canonical-order digest that
  shows a merge gives the same world on every node.
- **Where:** [`fdbserver/netphys/NetphysMerge.h`] (earlier version), [`fdbserver/netphys/tools/merge_differential.cpp`] (earlier version).
- **State:** [parked][states]. The code is built and its tool runs in [`netphys-tools`][gates], but merging is switched off on the live
  program, so a held cube does not touch the cubes of another island.
- **Evidence:** The digest is FNV; draft pull request 41 (branch `no-fnv-and-four-forms`, commit `8f1abb2`) moves it
  to BLAKE3.
- **Used by:** nothing yet.
- **Easy to forget because:** it is off by an environment switch, so the running world never shows it.
- **Related:** [ghosts and failover](#ghosts-and-failover).

### Node identity from the machine

- **What it is:** A node's lease owner id comes from an explicit number or, failing that, from a hash of a stable
  machine id.
- **Where:** [`fdbserver/netphys/NetphysNodeId.h`] (earlier version).
- **State:** [built and gated][states]. Gate [`netphysd-seal`][gates], step "netphysd takes its node id from NETPHYSD_MACHINE_ID", with
  the control that neither variable set must fail.
- **Evidence:** The hash is FNV. [hashing](hashing.md#the-fnv-that-is-left) lists it as changing every owner id once
  when replaced.
- **Used by:** [tick](tick.md#the-lease-under-a-stall).
- **Easy to forget because:** Not applicable.
- **Related:** [island leases and fencing](#island-leases-and-fencing).

## Who may act

### Relationship-based access control

- **What it is:** Every GRAB, TAKE, STATE and RELEASE is one serializable transaction that reads who holds and who
  controls the cube, checks the grant, and writes the new holder, controller and clock. Two players grabbing one cube
  can never both succeed. A commit whose result is unknown is replayed and first asks whether its own write already
  landed.
- **Where:** [`rebacApply`] (earlier version) in [`fdbserver/netphys/NetphysCore.h`] (earlier version); [`fdbserver/netphys/tools/rebac_differential.cpp`];
  [`fdbserver/netphys/tools/rebac_property.cpp`].
- **State:** [built and gated][states]. Gate [`netphys-tools`][gates]: [`rebac_differential`] (ten rows), [`rebac_property`] (the whole
  matrix of state, action, player and commit fault against a model written from the specification), and two planted
  builds, `rebac_property_plant_noguard` and `rebac_property_plant_blind`, which must exit non-zero.
- **Evidence:** [`CHANGELOG.md`] (earlier version) at the root records three passes on December 18, 2026: the first retry fix applied
  landed commits twice and was corrected; out-of-range actions are refused.
- **Used by:** [verbs](verbs.md) and [inventory](inventory.md#who-may-do-what); the tasks Step 1, [`players_on_tick`][plan]
  and [`inventory_store`][plan].
- **Easy to forget because:** no page of the contract uses the name, and the function is inside a 726-line core
  header. Also, the live program never reads the grants, so a player granted nothing can grab a free cube: the check
  exists and its caller doesn't ask it.
- **Related:** [grants as rules](#grants-as-rules-in-the-relational-engine), [the landed-commit
  predicate](#the-landed-commit-predicate), [the conflict probe](#the-conflict-probe).

### Grants as rules in the relational engine

- **What it is:** Access as data: membership, subgroup and grant facts with two rules, queried recursively over a
  cyclic group graph, so `can_read` follows transitive membership and still terminates.
- **Where:** [`fdbserver/workloads/FlowRVStoreRebac.toml`], [`fdbserver/workloads/guests/rebac_check_guest.c`],
  [`fdbserver/workloads/RelEngine.cpp`].
- **State:** [built and gated][states]. Gate [`guestrv`][gates]: two seeds, two runs each, one `Unseed`, no severity-40 event. No planted
  control.
- **Evidence:** The workload's header states the facts and rules it seeds.
- **Used by:** [logic](logic.md) and [identity](identity.md#creators-the-circle-and-the-creator-name); the task
  [`inventory_store`][plan].
- **Easy to forget because:** it is a test definition, and the name on it is an abbreviation that no page spells out.
- **Related:** [the relational engine](innovations_interpreter_and_logic.md#the-relational-engine).

### The landed-commit predicate

- **What it is:** A Lean statement of the question the retry asks: do the rows read back already hold what this action
  would have written? It is proved and printed as C.
- **Where:** [`layers/vsekaiCommons/morton/lean/RebacLanded.lean`].
- **State:** [model or proof only][states]. The regeneration gate builds the proof; the C in [`NetphysCore.h`] (earlier version) is mirrored by
  hand, so drift between them isn't caught here.
- **Evidence:** The file notes that equal post-state is a faithful test only for RELEASE.
- **Used by:** [tick](tick.md#unknown-commit-results).
- **Easy to forget because:** it is filed in the Morton directory, which has nothing to do with access.
- **Related:** [relationship-based access control](#relationship-based-access-control).

### The conflict probe

- **What it is:** Two concurrent GRAB transactions on one cube against a real cluster; exactly one commits and the
  other sees a conflict.
- **Where:** [`fdbserver/netphys/tools/conflict_probe.cpp`].
- **State:** [built and ungated][states]. It is a build target but not in the flake's tool list and in no gate step. It uses a
  thread.
- **Evidence:** None recorded in the tree.
- **Used by:** nothing yet.
- **Easy to forget because:** the fork's own rule says a tool wired in fewer than three places is run by no gate; this
  is one.
- **Related:** [relationship-based access control](#relationship-based-access-control).

## What a session is sent

### The visibility check

- **What it is:** The rule for halo 0: a peer enters at 50 m and is kept to 52 m, measured in world space, so the
  layer a peer is on never decides sight.
- **Where:** `fdbserver/netphys/NetphysVisCheck.h`, `fdbserver/netphys/tools/vischeck_differential.cpp`,
  `guests/microcKernel/lean/VisCheck.lean`.
- **State:** [built and gated][states]. Gates [`netphys-tools`][gates] (4096 vectors with a pinned fingerprint) and [`tick-lanes`][gates] (the
  Lean specification reproduces the fingerprint, and proves that switching off the band, or counting distance for each
  layer, changes it).
- **Evidence:** The Lean function agrees on the corpus vectors, not for all inputs, as recorded in the file.
- **Used by:** [presence](presence.md) and [gate](gate.md#what-the-gate-checks); the tasks Step 2 and [`presence_gate`][plan].
- **Easy to forget because:** its proof is under the kernel guest's directory.
- **Related:** [interest](#interest-for-each-session), [the visibility gate](#the-visibility-gate).

### Interest for each session

- **What it is:** Each session is sent only the cubes in its player's halo 0, from where the cubes that player holds
  are. A cube at rest isn't streamed. A session whose player holds nothing is fed everything.
- **Where:** `fdbserver/netphys/NetphysInterest.h`, `fdbserver/netphys/tools/interest_differential.cpp`.
- **State:** [built and gated][states]. Gate [`netphys-tools`][gates], step `interest_differential`; planted controls: a table that feeds
  everyone and a table that forgets are caught.
- **Evidence:** [`CHANGELOG.md`] (earlier version) at the root, December 21, 2026: 53,964 sends in place of 230,400, and the live run 4 of
  4, as recorded.
- **Used by:** [presence](presence.md); the tasks Step 2, [`players_on_tick`][plan] and [`speech_actor`][plan].
- **Easy to forget because:** a player has no position of its own; it stands where its held cubes are.
- **Related:** [the visibility check](#the-visibility-check).

### The visibility gate

- **What it is:** Four bots on a live program, with a judge that compares what each bot was fed with the oracle of who
  is within 50 m, and thresholds for welcome time, jitter, rate and bandwidth.
- **Where:** `gates/vis-gate.sh`, `fdbserver/netphys/NetphysVisGate.h`,
  `fdbserver/netphys/tools/visgate_differential.cpp`, `gates/scripts/check_vis_verdict.py`.
- **State:** [built and gated][states]. Gate [`vis-gate`][gates]; planted controls: a bot placed beside its place gets no verdict, and a
  program that feeds everyone everything is caught.
- **Evidence:** A client walk records a drop at 52.3 m and a return at 50.3 m (`client/README.md`).
- **Used by:** [gate](gate.md#the-presence-gate); the tasks Step 2 and [`presence_gate`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [the load client](#the-load-client-the-bring-up-client-and-the-seeder).

### Message growth with population

- **What it is:** A count of one-way messages for each viewer in each tick as the population grows at fixed density,
  to show the cost is flat.
- **Where:** `fdbserver/netphys/tools/scaling_differential.cpp`, `guests/microcKernel/CORE_FLOOR.md`.
- **State:** [built and gated][states]. Gate [`netphys-tools`][gates], step `scaling_differential`; planted controls: a crowding world
  and a quiet world.
- **Evidence:** Exponents +0.002 cold and +0.026 steady; crowding +1.017; quiet exactly 0, as recorded in
  `CORE_FLOOR.md`.
- **Used by:** [tick](tick.md#capacity-and-passing) and [limits](limits.md).
- **Easy to forget because:** the result is written in the kernel guest's notes.
- **Related:** [the kinetic certificate](innovations_physics_and_scale.md#the-kinetic-certificate).

### The feed and its heartbeat

- **What it is:** The stream of entity packets a session receives: each cube's state, a full state when a session
  comes up, a pacer that keeps what it has not sent, and a heartbeat command for each island carrying owner, epoch,
  tick and durable tick.
- **Where:** [`fdbserver/netphys/NetphysFeed.h`] (earlier version), [`fdbserver/netphys/NetphysFeed.cpp`] (earlier version),
  [`fdbserver/netphys/tools/space_feed_proof.cpp`] (earlier version), [`fdbserver/netphys/tools/heartbeat_golden.csv`].
- **State:** [built and gated][states]. Gates [`netphys-tools`][gates] (step [`space_feed_proof`] (earlier version)) and [`feed-gate`][gates].
- **Evidence:** The proof's header records the defect it was written for: a joining client must get all 16 cubes of
  each island.
- **Used by:** [commands](commands.md#the-heartbeat) and [entity packet](entity_packet.md); the tasks Step 1 and
  [`live_desk`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [the feed gate](#the-feed-gate), [the wire codec](#the-wire-codec).

### The feed gate

- **What it is:** The one end-to-end check: a fresh cluster, a seeded zone, the live program and a bot. A granted
  bot's grabs must commit and its cubes must come back on the feed.
- **Where:** `gates/feed-gate.sh`, [`fdbserver/netphys/run_feed_gate.sh`] (earlier version).
- **State:** [built and gated][states]. Gate [`feed-gate`][gates]; planted control: an ungranted player commits nothing.
- **Evidence:** [the plan](CORE.md#the-plan) records that the control does not test what it names, because the program
  never reads the grants.
- **Used by:** the tasks Step 1 and [`live_desk`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [relationship-based access control](#relationship-based-access-control).

### Coalescing of pushes

- **What it is:** Of several state pushes for one cube from one session in one tick, only the newest is applied.
- **Where:** [`fdbserver/netphys/NetphysIncoming.h`].
- **State:** [built and ungated][states]. No tool names it; it is exercised through [`resident_proof`] and [`space_feed_proof`] (earlier version).
- **Evidence:** None recorded.
- **Used by:** [tick](tick.md#write-behind-commits); the task [`write_behind`][plan].
- **Easy to forget because:** coalescing is a rule of the redesigned tick, and a small form of it is already in the
  program.
- **Related:** [the tick redesign](#the-tick-redesign).

### The wire codec

- **What it is:** The 100-byte entity packet, the class and operation numbers, and the three rotation codes (swing
  about two axes, twist about the up axis), ported from the Lean specification.
- **Where:** [`fdbserver/netphys/NetphysWire.h`] (earlier version), [`fdbserver/netphys/NetphysWire.cpp`] (earlier version),
  [`fdbserver/netphys/netphys_rotation_codes.h`].
- **State:** [built and gated][states] through the proofs that decode it ([`netphys-tools`][gates]).
- **Evidence:** The golden vectors are those of [`V-Sekai-fire/contract-entity-packet`].
- **Used by:** [entity packet](entity_packet.md); the task [`wire_contract_gate`][plan].
- **Easy to forget because:** three more ports of the same packet exist: in the reference game, in the client, and in
  the editor.
- **Related:** [the reference game's codec](innovations_physics_and_scale.md#the-reference-games-codecs).

## Motion, holds and prediction

### Motion samples and the position predictor

- **What it is:** Dead reckoning in whole numbers. A motion sample is 36 bytes: position in micrometres, three
  velocity codes and three rotation codes. From three consecutive velocity codes a modified Akima ("makima") curve
  predicts the position some ticks ahead, the same on every machine.
- **Where:** [`fdbserver/netphys/netphys_motion_sample.h`], [`fdbserver/netphys/tools/predict_differential.cpp`],
  [`fdbserver/netphys/tools/predict_golden.csv`].
- **State:** [built and gated][states]. Gate [`netphys-tools`][gates], step [`predict_differential`], against vectors printed by
  `Predict.lean` of [`V-Sekai-fire/contract-entity-packet`]; planted control: rounding toward the floor.
- **Evidence:** Rotation is held, not predicted; the header says an integer spherical form is to come.
- **Used by:** [entity packet](entity_packet.md) and [tick](tick.md#motion-and-actions); the tasks [`smoothness`][plan] and
  [`players_on_tick`][plan].
- **Easy to forget because:** the entity packet page names the specification in one paragraph about golden tests, and
  the plan names dead reckoning only to say one use of it was replaced. No page says that a port, its vectors and a
  gate are in this tree, or that the client doesn't use them.
- **Related:** [hand tracking](#hand-tracking), [the client's
  buffer](innovations_client_and_editor.md#the-interpolation-buffer).

### Hand tracking

- **What it is:** The authority keeps a track of a holding hand (position, three ticks of velocity, rotation, ticks
  since the last correction), so a client may send a thinned stream of pushes and the held cube still follows the path
  it would have followed with a push every tick. The held cube is welded to a target that leads the hand along its
  velocity.
- **Where:** [`fdbserver/netphys/netphys_hand_track.h`].
- **State:** [built and gated][states]. Gate [`netphys-tools`][gates]: `resident_proof holdsample`, `holdfeed`, `heldframes` and
  `holdinsolver`.
- **Evidence:** A recorded drag was replayed in [`guests/avbd/spike/drag-launch/README.md`][]: the worst neighbour's
  flight fell from 56.69 m to 0.34 m, as recorded.
- **Used by:** [tick](tick.md#motion-and-actions); the tasks [`headset_bot`][plan] and [`players_on_tick`][plan].
- **Easy to forget because:** the header is C99 beside the C++ sources and is shared with the guest.
- **Related:** [motion samples](#motion-samples-and-the-position-predictor), [the hold lease](#the-hold-lease).

### The hold lease

- **What it is:** A hold lapses after 64 island ticks with no accepted push and no GRAB, and the cube falls. A still
  hand sends a keyframe every 16 ticks. The release is retried each tick and must be idempotent.
- **Where:** [`fdbserver/netphys/NetphysHold.h`], [`fdbserver/netphys/tools/hold_differential.cpp`].
- **State:** [built and gated][states]. Gate [`netphys-tools`][gates]: [`hold_differential`], and `resident_proof holdlease`, `release` and
  `throw`.
- **Evidence:** The numbers are written for a period of 1/64 second; the contract's tick is 32 a second.
- **Used by:** [tick](tick.md#what-derives-from-the-tick).
- **Easy to forget because:** Not applicable.
- **Related:** [hand tracking](#hand-tracking).

### The resident world and its proof

- **What it is:** The physics guest stays loaded in memory between ticks. One tool drives it through a scripted
  session and proves, among other things, that a double run gives bit-identical digests for each tick, that a tick's
  frames come from memory and dead-reckon onto the island's path, and that a prop's frame carries its angular
  velocity.
- **Where:** [`fdbserver/netphys/tools/resident_proof.cpp`].
- **State:** [built and gated][states]. Gate [`netphys-tools`][gates], twelve steps named [`resident_proof`], on the pinned guest release.
- **Evidence:** The gate runs the released guest file, not one built from [`guests/avbd/`].
- **Used by:** [tick](tick.md); the task [`authority_on_role`][plan].
- **Easy to forget because:** one 2554-line tool holds twelve separate proofs under one name.
- **Related:** [the physics guest](innovations_physics_and_scale.md#the-physics-guest).

### Snapshot rows

- **What it is:** A cube's transform row is exactly a motion sample, so what is stored and what is sent are one
  layout.
- **Where:** [`fdbserver/netphys/NetphysSnapshot.h`].
- **State:** [built and gated][states] through [`resident_proof`] ([`netphys-tools`][gates]).
- **Evidence:** None recorded beyond the proofs.
- **Used by:** [tick](tick.md#write-behind-commits).
- **Easy to forget because:** Not applicable.
- **Related:** [motion samples](#motion-samples-and-the-position-predictor).

## Rows and stored state

### Scene placement rows

- **What it is:** A zone's start world is data: placement rows, read at RESET and applied as PLACE operations in one
  input buffer of at most 255.
- **Where:** [`fdbserver/netphys/NetphysScene.h`], [`fdbserver/netphys/tools/scene_rows_proof.cpp`],
  [`fdbserver/netphys/tools/seed.cpp`] (earlier version).
- **State:** [built and gated][states]. Gate [`netphys-tools`][gates], step [`scene_rows_proof`].
- **Evidence:** [`guests/avbd/spike/ground-uses/README.md`] records that PLACE and START give equal digests on four
  islands.
- **Used by:** [world](world.md#the-start-state); the tasks [`build_and_party`][plan] and [`world_import`][plan].
- **Easy to forget because:** a build command needs a way to put a body in the world, and PLACE is already one.
- **Related:** [the store's tuple codec and catalog](#the-stores-tuple-codec-and-catalog).

### The store's tuple codec and catalog

- **What it is:** Version 1 of a relational store over the database: a tuple codec with integers out to plus or minus
  2^64 - 1, and a catalog of relations whose later versions only append columns.
- **Where:** [`fdbserver/netphys/StoreTuple.h`], [`fdbserver/netphys/StoreCatalog.h`],
  [`fdbserver/netphys/tools/store_tuple_differential.cpp`], [`fdbserver/netphys/tools/store_catalog_differential.cpp`],
  the corpora [`fdbserver/netphys/tools/store-tuple-v1.txt`] and [`store-rows-v1.txt`].
- **State:** [built and gated][states]. Gates [`netphys-tools`][gates] (against corpora generated by the Lean specification) and
  [`fdb-runtime`][gates] (the codec packs as the database's own tuple layer does).
- **Evidence:** Each corpus names the commit it came from.
- **Used by:** [world](world.md#the-migration-path) and [inventory](inventory.md#where-it-lives); the task
  [`inventory_store`][plan].
- **Easy to forget because:** the scene rows are its only user, so it reads as a detail of the scene.
- **Related:** [the key inventory](#the-key-inventory).

### The key inventory

- **What it is:** A table of every key the program and its tools build, one row for each builder and tag, with shape,
  codec, writers and readers, and a check that the table and the code agree.
- **Where:** [`fdbserver/netphys/key_inventory.tsv`] (earlier version), [`fdbserver/netphys/key_inventory.md`] (earlier version),
  `gates/scripts/check_netphys_key_inventory.py`.
- **State:** [built and gated][states]. Gate [`netphys-tools`][gates], first step; the self-test runs a planted fixture and fails unless
  unlisted, stale and unresolved keys are each flagged.
- **Evidence:** Not applicable.
- **Used by:** [world](world.md#the-migration-path); the task [`interfaces`][plan].
- **Easy to forget because:** it has the word "inventory" in its name and is not a person's inventory.
- **Related:** [the store's tuple codec and catalog](#the-stores-tuple-codec-and-catalog).

### The scan for hosting names

- **What it is:** A check that the authority's sources name no hosting vendor.
- **Where:** `gates/scripts/check_netphys_vendor_names.py`.
- **State:** [built and gated][states]. Gate [`netphys-tools`][gates], second step, with a self-test.
- **Evidence:** Not applicable.
- **Used by:** nothing in the contract.
- **Easy to forget because:** Not applicable.
- **Related:** [the published-name scan](innovations_tooling.md#the-published-name-scan).

### Metrics posted under a grant

- **What it is:** The program summarises its ticks (rate, step mean and maximum, commit wait mean and maximum, awake
  cubes, sessions) and posts them to a collector only if a grant row names the node. The sink's address and attributes
  are rows too.
- **Where:** [`fdbserver/netphys/NetphysServerGauges.h`], [`fdbserver/netphys/NetphysMetricsSink.h`],
  [`fdbserver/netphys/NetphysMetricsPost.h`] (earlier version), [`fdbserver/netphys/tools/server_gauges_proof.cpp`].
- **State:** [built and gated][states]. Gate [`netphys-tools`][gates]: `server_gauges_proof check` and `control`; planted controls: a
  dropped step maximum is caught, and a node with no grant sends nothing.
- **Evidence:** A window with no ticks gives zeros, never a non-number, as the proof states.
- **Used by:** [outside](outside.md): it is the one place where a program reaches outside only under a grant; the task
  [`outside_port`][plan].
- **Easy to forget because:** it reads as monitoring, but it is the working example of "without the grant, nothing
  leaves".
- **Related:** [the TLS glue](innovations_transport_and_hashing.md#the-second-tls-library).

## Clients of the authority

### The load client, the bring-up client and the seeder

- **What it is:** Three programs: bots that connect, grab, stream poses and judge what they are fed; a small client
  that brings up one session; and a seeder that writes the guest, a zone's world and the grants.
- **Where:** [`fdbserver/netphys/tools/netphys_loadclient.cpp`] (earlier version), [`fdbserver/netphys/netphys_wtclient.cpp`] (earlier version),
  [`fdbserver/netphys/tools/seed.cpp`] (earlier version).
- **State:** [built and gated][states]. Gate [`netphys-tools`][gates] (the load client's self-test against a loopback stub; the bring-up
  client starts), [`netphysd-seal`][gates] (the seeder starts), [`feed-gate`][gates] and [`vis-gate`][gates].
- **Evidence:** Not applicable.
- **Used by:** [bots and players](bots_and_players.md); the tasks [`live_desk`][plan] and [`bots_as_actors`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [the visibility gate](#the-visibility-gate).

### The toss test

- **What it is:** A script that tosses a box in a reference physics engine and checks inertia, contact settings and
  that two runs give one digest.
- **Where:** [`fdbserver/netphys/tools/physics_toss_test.py`].
- **State:** [built and ungated][states]. It dates from an earlier physics guest.
- **Evidence:** None recorded.
- **Used by:** nothing yet.
- **Easy to forget because:** Not applicable.
- **Related:** [the physics guest](innovations_physics_and_scale.md#the-physics-guest).

## The role that replaces the program

### The island authority as a recruited role

- **What it is:** The cluster controller recruits a worker that claims zone 0's lease and commits an empty fenced tick
  each period. It is level 1: no guest steps yet.
- **Where:** [`fdbserver/islandauthority/IslandAuthority.cpp`] (earlier version), [`fdbserver/workloads/IslandAuthorityGate.cpp`] (earlier version),
  [`fdbserver/workloads/IslandAuthorityGate.toml`], [`fdbserver/workloads/IslandAuthorityGate-control.toml`].
- **State:** [built and ungated][states]. The workload has a pass definition and a planted control (with the knob off, no role
  is recruited and the check fails), but no script under `gates/` runs it.
- **Evidence:** [`CHANGELOG.md`] (earlier version) at the root, December 18, 2026: not green at first on seeds 202 and 303, then green on
  101, 202 and 303, with the control failing on all three, as recorded. The same work found that a non-database
  exception becomes an unknown error in the run loop.
- **Used by:** [tick](tick.md#what-each-authority-does-today); the task [`authority_on_role`][plan].
- **Easy to forget because:** it is off by a knob.
- **Related:** [the relay level](#the-relay-level-of-the-role).

### The relay level of the role

- **What it is:** The role accepts sessions, checks grants on GRAB, hands each viewer the held cubes within halo 0 in
  each tick, and writes poses behind in fenced commits that can be sent again. Its machines follow the map host's
  state-machine pattern.
- **Where:** branch `authority-on-role`, commit `6e11885`: `fdbserver/islandauthority/island_machine.h`,
  `fdbserver/islandauthority/island_relay.h`, `fdbserver/islandauthority/island_relay.cpp`,
  `fdbserver/islandauthority/island_interest.h`, `gates/island_relay.sh`; the page
  `layers/vsekaiCommons/design/authority.md` on that branch.
- **State:** [built and gated][states], on the branch only (draft pull request 43). Gate [`island_relay`][gates]: nine situations with
  nine control files and five planted misses.
- **Evidence:** 8 of 8 situations with one `Unseed` on both runs, and each planted miss found in 8 of 8, run on a
  development build and not through the gate runner, as recorded on the branch. No run puts a cube near the 50 m and
  52 m lines.
- **Used by:** the task [`authority_on_role`][plan].
- **Easy to forget because:** it is not on `main`, and its page is on the branch too. It checks grants, which the live
  program doesn't.
- **Related:** [interest for each session](#interest-for-each-session), [state
  machines](innovations_map_host.md#state-machines-with-mailboxes).

### Several instances of the role

- **What it is:** Three instances are recruited; each takes a free zone from a list, and a standby takes over when a
  lease passes.
- **Where:** branch `authority-on-role`, commit `6e11885`: `fdbserver/islandauthority/island_relay.cpp` and the
  cluster controller's recruitment.
- **State:** [built and gated][states], on the branch only. Gate [`island_relay`][gates], part `roles`: two zones, contention, and each
  killed in turn.
- **Evidence:** 6 of 6 runs on a development build, as recorded on the branch. The world's oracle across islands isn't
  exercised. The plan on `main` still says [`roles_together`][plan] is not built.
- **Used by:** the task [`roles_together`][plan].
- **Easy to forget because:** the plan's row disagrees with the branch.
- **Related:** [ghosts and failover](#ghosts-and-failover).

### The actor scan

- **What it is:** A scan of the authority's sources that fails on a thread, a lock, a private event loop, a sleep, a
  system clock or a random source, against a list of exceptions that may only shrink.
- **Where:** branch `authority-on-role`, commit `6e11885`: `gates/actor_scan.sh`, `gates/scripts/actor_scan.sh`,
  `gates/scripts/actor_scan_exceptions.tsv`. On `main`, the map host's own thread scan is a step of
  `gates/spatial_fabric.sh`.
- **State:** [built and gated][states], on the branch only. Planted controls: a planted thread, one more sleep in a listed file,
  and a new file with a private loop.
- **Evidence:** 81 lines in 8 files are excepted, and the role's own directory has none, as recorded on the branch.
- **Used by:** the task [`actor_scan`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [the drive loop](#the-drive-loop).

### The tick redesign

- **What it is:** The contract for a tick that degrades when late: motion relayed at once and written behind in
  coalesced spans, one commit in flight for each island, bounded catch-up and then slower time, and a timeout for each
  transaction.
- **Where:** [tick](tick.md), with its numbers in [`layers/vsekaiCommons/design/core.json`] (earlier version). A small explicit-state
  model of the commit and lease rules is on branch `handover/desk-notes`, commit `5e57fb3`, at `models/tick_model.js`.
- **State:** [model or proof only][states]. No authority behaves this way. The model is not on `main` and no gate runs it.
- **Evidence:** [The plan](CORE.md#the-plan) records that each rule removed from the model breaks it.
- **Used by:** the tasks [`tick_page`][plan] and [`write_behind`][plan].
- **Easy to forget because:** the page reads as a description of what runs. The model that checked it is on a branch
  that isn't for merging.
- **Related:** [the program on the database's own runtime](#the-program-on-the-databases-own-runtime),
  [lockstep](lockstep.md).

### Defects the checks have found and nobody has fixed

- **What it is:** A list kept so that each defect is fixed once. The live program never reads the grants. Held-cube
  packets carry tick 0. Sessions are keyed by source address. The player id is whatever the client writes, and RESET
  is committed with no check. The certificate's root expires with its leaf.
- **Where:** [the plan](CORE.md#current-condition); `client/README.md`; the audit on branch `handover/desk-notes`,
  commit `5e57fb3`, at `studies/E_actor_audit.md`.
- **State:** [experiment with a recorded result][states]. A client run as a player granted nothing grabbed a cube, as recorded
  in `client/README.md`.
- **Evidence:** See the three sources above.
- **Used by:** the tasks [`authority_on_role`][plan], [`players_on_tick`][plan] and [`front_door`][plan].
- **Easy to forget because:** the fullest list is on a branch that isn't for merging.
- **Related:** [relationship-based access control](#relationship-based-access-control).

[`CARVE_MAP.md`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/CARVE_MAP.md
[`CHANGELOG.md`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/CHANGELOG.md
[`fdbserver/islandauthority/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/islandauthority
[`fdbserver/islandauthority/IslandAuthority.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/islandauthority/IslandAuthority.cpp
[`fdbserver/netphys/bug-a-fdb-stall-uaf.md`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/bug-a-fdb-stall-uaf.md
[`fdbserver/netphys/CARVE_MAP.md`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/CARVE_MAP.md
[`fdbserver/netphys/IIoDriver.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/IIoDriver.h
[`fdbserver/netphys/INetphysTxn.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/INetphysTxn.h
[`fdbserver/netphys/key_inventory.md`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/key_inventory.md
[`fdbserver/netphys/key_inventory.tsv`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/key_inventory.tsv
[`fdbserver/netphys/netphys_hand_track.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/netphys_hand_track.h
[`fdbserver/netphys/netphys_motion_sample.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/netphys_motion_sample.h
[`fdbserver/netphys/netphys_rotation_codes.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/netphys_rotation_codes.h
[`fdbserver/netphys/netphys_wtclient.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/netphys_wtclient.cpp
[`fdbserver/netphys/NetphysCore.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysCore.h
[`fdbserver/netphys/netphysd_main.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/netphysd_main.cpp
[`fdbserver/netphys/NetphysDrive.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysDrive.h
[`fdbserver/netphys/NetphysFeed.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysFeed.cpp
[`fdbserver/netphys/NetphysFeed.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysFeed.h
[`fdbserver/netphys/NetphysHold.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysHold.h
[`fdbserver/netphys/NetphysIncoming.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysIncoming.h
[`fdbserver/netphys/NetphysKeys.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysKeys.h
[`fdbserver/netphys/NetphysLease.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysLease.h
[`fdbserver/netphys/NetphysMerge.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysMerge.h
[`fdbserver/netphys/NetphysMetricsPost.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysMetricsPost.h
[`fdbserver/netphys/NetphysMetricsSink.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysMetricsSink.h
[`fdbserver/netphys/NetphysMorton.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysMorton.h
[`fdbserver/netphys/NetphysNodeId.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysNodeId.h
[`fdbserver/netphys/NetphysProximity.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysProximity.h
[`fdbserver/netphys/NetphysRoute.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysRoute.h
[`fdbserver/netphys/NetphysScene.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysScene.h
[`fdbserver/netphys/NetphysServerGauges.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysServerGauges.h
[`fdbserver/netphys/NetphysSilent.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysSilent.h
[`fdbserver/netphys/NetphysSnapshot.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysSnapshot.h
[`fdbserver/netphys/NetphysWire.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysWire.cpp
[`fdbserver/netphys/NetphysWire.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysWire.h
[`fdbserver/netphys/run_feed_gate.sh`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/run_feed_gate.sh
[`fdbserver/netphys/run_local.sh`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/run_local.sh
[`fdbserver/netphys/run_routing_gate.sh`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/run_routing_gate.sh
[`fdbserver/netphys/StoreCatalog.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/StoreCatalog.h
[`fdbserver/netphys/StoreTuple.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/StoreTuple.h
[`fdbserver/netphys/tools/conflict_probe.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/conflict_probe.cpp
[`fdbserver/netphys/tools/drive_spin_proof.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/drive_spin_proof.cpp
[`fdbserver/netphys/tools/ghost_differential.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/ghost_differential.cpp
[`fdbserver/netphys/tools/ghost_replay_proof.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/ghost_replay_proof.cpp
[`fdbserver/netphys/tools/heartbeat_golden.csv`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/heartbeat_golden.csv
[`fdbserver/netphys/tools/hold_differential.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/hold_differential.cpp
[`fdbserver/netphys/tools/IslandLeaseReference.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/IslandLeaseReference.h
[`fdbserver/netphys/tools/lease_differential.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/lease_differential.cpp
[`fdbserver/netphys/tools/MemTxn.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/MemTxn.h
[`fdbserver/netphys/tools/merge_differential.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/merge_differential.cpp
[`fdbserver/netphys/tools/netphys_loadclient.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/netphys_loadclient.cpp
[`fdbserver/netphys/tools/physics_toss_test.py`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/physics_toss_test.py
[`fdbserver/netphys/tools/predict_differential.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/predict_differential.cpp
[`fdbserver/netphys/tools/predict_golden.csv`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/predict_golden.csv
[`fdbserver/netphys/tools/proximity_differential.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/proximity_differential.cpp
[`fdbserver/netphys/tools/rebac_differential.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/rebac_differential.cpp
[`fdbserver/netphys/tools/rebac_property.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/rebac_property.cpp
[`fdbserver/netphys/tools/resident_proof.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/resident_proof.cpp
[`fdbserver/netphys/tools/route_differential.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/route_differential.cpp
[`fdbserver/netphys/tools/scene_rows_proof.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/scene_rows_proof.cpp
[`fdbserver/netphys/tools/seed.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/seed.cpp
[`fdbserver/netphys/tools/server_gauges_proof.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/server_gauges_proof.cpp
[`fdbserver/netphys/tools/silent_island_proof.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/silent_island_proof.cpp
[`fdbserver/netphys/tools/space_feed_proof.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/space_feed_proof.cpp
[`fdbserver/netphys/tools/store-tuple-v1.txt`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/store-tuple-v1.txt
[`fdbserver/netphys/tools/store_catalog_differential.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/store_catalog_differential.cpp
[`fdbserver/netphys/tools/store_tuple_differential.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/store_tuple_differential.cpp
[`fdbserver/netphys/tools/throw_across_proof.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/throw_across_proof.cpp
[`fdbserver/workloads/FlowRVStoreRebac.toml`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/FlowRVStoreRebac.toml
[`fdbserver/workloads/guests/rebac_check_guest.c`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/guests/rebac_check_guest.c
[`fdbserver/workloads/IslandAuthorityGate-control.toml`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/IslandAuthorityGate-control.toml
[`fdbserver/workloads/IslandAuthorityGate.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/IslandAuthorityGate.cpp
[`fdbserver/workloads/IslandAuthorityGate.toml`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/IslandAuthorityGate.toml
[`fdbserver/workloads/NetphysFlowTxn.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/NetphysFlowTxn.h
[`fdbserver/workloads/NetphysServer.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/NetphysServer.cpp
[`fdbserver/workloads/NetphysServer.toml`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/NetphysServer.toml
[`fdbserver/workloads/RelEngine.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/RelEngine.cpp
[`flake.nix`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/flake.nix
[`ghost_replay_proof.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/ghost_replay_proof.cpp
[`guests/avbd/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd
[`guests/avbd/spike/cpk-sleep/README.md`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/spike/cpk-sleep/README.md
[`guests/avbd/spike/drag-launch/README.md`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/spike/drag-launch/README.md
[`guests/avbd/spike/ground-uses/README.md`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/spike/ground-uses/README.md
[`hold_differential`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/hold_differential.cpp
[`layers/vsekaiCommons/design/core.json`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/design/core.json
[`layers/vsekaiCommons/morton/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/morton
[`layers/vsekaiCommons/morton/lean/RebacLanded.lean`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/morton/lean/RebacLanded.lean
[`lease_differential`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/lease_differential.cpp
[`MemTxn.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/MemTxn.h
[`NetphysCore.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysCore.h
[`packaging/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/packaging
[`packaging/netphys-flow/NetphysdFlow.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/packaging/netphys-flow/NetphysdFlow.cpp
[`packaging/netphys-flow/NetphysFlowEdgeProof.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/packaging/netphys-flow/NetphysFlowEdgeProof.cpp
[`packaging/netphys-flow/NetphysFlowProof.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/packaging/netphys-flow/NetphysFlowProof.cpp
[`packaging/netphys-flow/sim/NetphysFlow.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/packaging/netphys-flow/sim/NetphysFlow.cpp
[`predict_differential`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/predict_differential.cpp
[`proximity_differential`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/proximity_differential.cpp
[`rebac_differential`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/rebac_differential.cpp
[`rebac_property`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/rebac_property.cpp
[`rebacApply`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysCore.h#L263
[`resident_proof`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/resident_proof.cpp
[`route_differential.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/route_differential.cpp
[`route_differential`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/route_differential.cpp
[`run_routing_gate.sh`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/run_routing_gate.sh
[`scene_rows_proof`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/scene_rows_proof.cpp
[`silent_island_proof`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/silent_island_proof.cpp
[`space_feed_proof`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/space_feed_proof.cpp
[`store-rows-v1.txt`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/store-rows-v1.txt
[`V-Sekai-fire/contract-entity-packet`]: https://github.com/V-Sekai-fire/contract-entity-packet
[gates]: innovations_tooling.md#every-gate
[plan]: CORE.md#countermeasures-and-plan
[states]: innovations.md#how-to-read-an-entry

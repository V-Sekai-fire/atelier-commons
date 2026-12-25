# Changelog

This page covers the history of these pages: what changed and when, newest first. Read [CORE.md](CORE.md)
first. The entries before 21 December 2026 are those of the earlier documents, kept as they were written, so
they name sections and files that no longer exist.

## The pages

- 2026-12-25: [the map host and accounts](where_the_work_stands.md#the-map-host-and-accounts) say which suites have
  run and which haven't. The map host lands only together with its repairs.
- 2026-12-25: [where the work stands](where_the_work_stands.md) is added: each piece that isn't on `main`, with what
  is proved, what has never been run, its faults, its next steps, and its branch, and the questions for the project's
  owner. The plan's table is brought to the same state.
- 2026-12-25: rules decided this month are written down, none of them built on `main`: a timeline for each person,
  mailboxes instead of timers and repeats, one copy on its way, and how far back others are drawn, with the
  comparison, on [moving](moving.md#a-timeline-for-each-person); [one frame](entity_packet.md#one-frame);
  [everybody is shown](presence.md#everybody-is-shown); 144 frames a second and no blending between clips, on
  [client](client.md#the-frame-rate); and the catch-up of [carried
  cubes](tick.md#carried-cubes-and-the-translated-guest).
- 2026-12-25: [the plan](CORE.md#the-plan) is checked against `main`. Its table now holds what isn't started and had
  no row: shapes, content storage, the look, the social layer, and more. A row says when only the
  simulator or a check by hand has tested a thing. Pages that said a build bakes to glTF, that the client doesn't
  dead-reckon, or that the engine isn't published are corrected.
- 2026-12-25: a person is sent when they depart from what a viewer was told, and [again when it was
  lost](entity_packet.md#when-an-avatar-is-sent). There are no keyframes and no repeats, and silence removes nobody. An
  `avatar` has `crossings`, and a `tracked_part` has `turning`. `players.avatar_gone_after_ticks` is gone. Requests may be
  made [on a stream](commands.md#on-a-stream), with the answers "rests" and "taken". An authority with this rule needs a
  client with it.
- 2026-12-25: [`MOVE`](commands.md#move) names the tick of the island's people at which its direction takes effect, and says
  again those of up to seven ticks before. Its run is 64 bytes. The authority keeps
  [a timeline for each person](moving.md#a-timeline-for-each-person), so a lost or late datagram changes nothing that's told
  in time, and a crossing to another island is told too.
- 2026-12-25: a [tracked part](entity_packet.md#the-payload-of-a-tracked-part) from a client has its place in the world, and
  the client's own root of the same tick, in the place of an offset. It names its layout, 1. So the wire has no local
  frame left. The authority is replaced first, or together with the client.
- 2026-12-25: [the wire has one frame](entity_packet.md#one-frame), the world's: nothing has a parent, and a receiver never
  moves one entity by another. The one exception, a tracked part from a client, is named and is to be removed.
- 2026-12-25: the wire of a session is an AsyncAPI document, `asyncapi.yaml`, held in both directions to `core.json` and
  to the codecs of the authority and the client. [Social](social.md) and [client](client.md) say that everybody is shown
  at any distance, in less detail, that people are sent as intents, and what of it is still being built.
- 2026-12-24: a person is sent when the viewer's own steps would be wrong, and once a second, and no longer in every tick.
  See [when an avatar is sent](entity_packet.md#when-an-avatar-is-sent). Bit 15 of an avatar's `parts` says that the
  person has left, and `players.avatar_gone_after_ticks` goes from 32 to 100. Nobody is cut off at 52 m any more:
  [the rings](presence.md#what-every-player-sees) lower the rate and the detail alone. An authority with this rule
  needs a client with it.
- 2026-12-24: a session whose player a later one has taken is told so with `BYE`. See
  [when a later connection takes the player](commands.md#when-a-later-connection-takes-the-player).
- 2026-12-24: `tick` in an `avatar` and a `tracked_part` counts the steps of the island's people, 32 a second, and no longer
  the heartbeat's tick, because people walk while a commit is on its way. [Who is gone](entity_packet.md#when-a-person-is-gone)
  is read from the avatars alone. The bytes don't change.
- 2026-12-24: the party, the Like, `LAYER`, and the session's commands have numbers and [layouts](commands.md), and so do
  the operations of a request and [the answers](commands.md#requests-and-answers) "busy" and "pending".
  `command_vectors.json` has known answers. `REDIRECT` holds the endpoint in bytes, because the authority's proposal cut
  a long one short.
- 2026-12-24: the client sends `MOVE` and its tracked parts, and draws other people as bodies when an authority sends
  them. The pages say that this is held to a scripted relay, and that no authority on `main` does it. The client's
  checks have a gate, `gates/client.sh`.
- 2026-12-24: the wire of a person on the tick is fixed: `avatar`, `tracked_part`, and [`MOVE`](commands.md#move),
  with [the step](moving.md#the-step) that the authority takes. Every number of the wire is reserved once, in
  `wire` of `core.json`, and command type 2 is kept for the build. `gates/interfaces.sh` holds the pages and the
  code to it. netphysd's packet reader took the retired class 3 as a class, and now drops it.
- 2026-12-24: the OCI registry and ORAS are left out, because object storage does the same job. Content, with its
  editable source, is kept in object storage. Programs are archives on releases. This replaces the entry below on
  two classes of format. See [storage](storage.md).
- 2026-12-24: packet class 3, `persona`, is retired. It named participants that aren't players, so it told bots
  apart. Nothing sent it. See [classes](entity_packet.md#classes).
- 2026-12-24: [the plan](CORE.md#the-plan) is triaged against the tree and the branches. The rows say what is on
  `main`, what runs in the simulator only, and what waits for a decision.
- 2026-12-24: content has two classes of format. Intermediate formats are OCI artifacts in a registry, through
  ORAS. Delivery formats are objects fetched by a plain GET from object storage with the S3 interface. A
  delivery object can always be made again from the registry's record. See
  [content format](content_format.md) and [storage](storage.md).
- 2026-12-24: the [distance](distance.md) page is added: the delay of New York–Tokyo and London–Sydney from
  cited measurements, what each participant experiences at the contract's numbers, proposals that change
  nothing yet, and the checks. The plan gains the task `distance`, and the gate gains the level "at distance".
- 2026-12-24: what the cut of 21 December dropped is restored, section by section, into one-subject pages:
  [moving](moving.md), [social](social.md), [client](client.md), [atelier](atelier.md),
  [the geometric IR](geometric_ir.md), [party](party.md), [sustainability](sustainability.md),
  [lockstep](lockstep.md), and this page, with additions to the world, presence, gate, limits, notes, tick, and
  wire pages. Each restored part is marked with its state. The front page opens with what the place is, and
  the game loop is back on it. A creator is defined by a circle and a creator name.
- 2026-12-24: the two documents are divided into one-subject pages with two front pages, `CORE.md` and
  `PROTOCOL.md`. The tick is fixed at 32 a second, and every other rate is stated in ticks.
- 2026-12-21: the design is cut to two documents, `CORE.md` and `PROTOCOL.md`, with the plan on one sheet.
  `PRD.md`, `ATELIER.md`, `GEOMETRY.md`, `LOCKSTEP.md`, `BURNDOWN.md`, and `CHANGELOG.md` leave the tree. Their
  text is in the history of the repository.

## The earlier documents

### `PRD.md`

- 2026-12-21: the client is a native Godot export, flat with an OpenXR mode, built from a project in this
  repository (`client/`, to come). This reverses the 2026-12-20 WebXR ruling: there is no web client at this
  stage, `game/web/app.js` is not the base, and the standalone OpenXR overlay stays archived (§2.5, §3, §7, §10).

- 2026-12-20: the web editor gains WebXR, so the client enters VR in the browser — including on the Steam
  Frame — with no separate native build. The standalone OpenXR overlay is archived, superseded by
  WebXR in the web client (§2.5, §7).

- 2026-12-19: VR presence moves first, with the Valve Steam Frame as the first headset and native client.
  Presence adds no role: the netphys authority relays tracked parts in halo 0, and only an avatar's resting
  place commits through FoundationDB's roles. Bots, which are players under the vis-check, carry a new
  presence gate judged by frontier learning (§6).

- 2026-12-16: editorial pass to Apple public-documentation voice — shorter declarative sentences, active and
  confident, fewer nested asides. No content, contract, link, or number changed.
- v1 (Draft) — 2026-12-15: initial draft. The build-and-share world on the closed core; three closed wire
  contracts (`PROTOCOL.md`); geometry is the CSG/SDF/Slug IR (`GEOMETRY.md`). The
  party (the swarm event); the content lifecycle with the Like as its give-only demand signal (§2.5, §8).

### `CORE.md`

- v1 (Draft) — 2026-12-15: initial draft. Closed-world core: one computational IR (RISC-V), one geometric IR
  (`GEOMETRY.md`), one content primitive, and the six verbs; the entity packet is the wire
  (`PROTOCOL.md`).

### `PROTOCOL.md`

- v1 (Draft) — 2026-12-15: initial draft. Three closed contracts (GuestRV ECALL ABI, the entity packet, the
  content face); the entity packet tracks `V-Sekai-fire/contract-entity-packet`.

### `GEOMETRY.md`

- v1 (Draft) — 2026-12-15: initial draft. One op algebra (CSG/SDF/Slug/transform) plus one factored primitive
  (`loop × keyframes × basis`) over a closed basis enumeration; point clouds and Gaussian splats as bases;
  glTF 2.0 the bake target; behaviour as the `logic` basis (`KHR_interactivity` / C / Lean4-MicroC lower to
  the one RISC-V IR); the `loop` is a cyclic phase after WalkTheDog / DeepPhase (`Ψ(A, φ) = A⁰ sin(2πφ) +
  A¹ cos(2πφ)`, amplitude A quantized with FSQ); the decode is deterministic in-build (spike 5040), with
  fidelity and the `logic` clock source left open.

### `ACCELERATOR.md`

- v1 (Draft) — 2026-12-20: the accelerator device is a per-datacenter choice. `--locality-accelerator` is a
  locality carried on a process and grouped by its `dcid`, so each datacenter declares and chooses its own
  hardware and the role is recruited only where a device is named; because a job's bytes do not depend on
  where it ran, datacenters of unlike hardware produce identical results and share the `result/` memo, so the
  choice moves only where work runs, never what it computes (§"The role and the keyspace").
- v1 (Draft) — 2026-12-19: initial draft. Only RISC-V runs: kernels written once in Lean MicroC compile to
  `rv64imac` ELFs with a SIMT extension; GuestRV, written once in MicroC, runs them on the CPU and, printed to
  Slang, on both GPUs; guest runs are cut into Flow jobs at their ECALLs, latency-bound jobs on the CPU and
  throughput-bound jobs on the GPUs; tensor work enters as ONNX, then StableHLO 1.22.0, then MicroC kernels;
  sums as three `int16` limbs; gates of four kinds; and the first proof, the MicroC printers bit-identical
  across Lean, both GPUs, llvmpipe, native x86 and `rv64imac`.
- v1 (Draft) — 2026-12-19: the RISC-V specification, through sail-riscv and Spike, judges GuestRV; FlowRV is
  checked on legal programs only and is to be deleted. Added the GuestRV proof: GuestRV's `rv64i` step in
  MicroC matches its gold on both cards, llvmpipe, native x86 and `rv64imac`, with zero differences from
  sail-riscv and Spike, at 72 to 102 times below the direct kernel on the cards.
- v1 (Draft) — 2026-12-19: ONNX enters through jaxonnxruntime in the flake: `onnx-to-stablehlo` refuses any
  version but jax 0.12.0 with fourth version number 1, with StableHLO 1.22.0 (API 9), checks its outputs
  against onnxruntime 1.27.1, and writes StableHLO text and a 1.22.0 portable artifact.
- v1 (Draft) — 2026-12-19: GuestRV gains part of Zve64x (VLEN 128): vsetvl*, the vector CSRs, unit-stride loads
  and stores, integer arithmetic, shifts, compares, merges, reductions and the scalar moves. It grows by frontier
  learning, recorded in `guests/microcKernel/CHANGELOG.md`: six levels of 8 seeds each, judged by sail-riscv, each
  calibrated by a planted defect found 8 of 8. The vector register file slows the GPU speed program by a third.
- v1 (Draft) — 2026-12-19: GuestRV gains the rest of Zve64x memory as sail-riscv orders it: strided, indexed
  and segment accesses, whole-register and mask loads and stores, and fault-only-first loads. The seventh level,
  `memory-modes`, is 8 of 8 with its planted defect found 8 of 8, and the six earlier levels stay 8 of 8.
- v1 (Draft) — 2026-12-19: GuestRV gains Zve64x integer multiply, divide and multiply-add (divide by shift and
  subtract, since MicroC has none). A store that runs past the window's end now writes its bytes below the end
  before it faults, as sail does; the frontier found that in code earlier seeds had passed. The eighth level,
  `multiply-divide`, is 8 of 8 with its planted defect found 8 of 8 (iterations 5 and 6).
- v1 (Draft) — 2026-12-19: GuestRV gains Zve64x widening and narrowing integer instructions: widening add,
  subtract, multiply and multiply-add, widening reductions, narrowing shifts, and vzext/vsext, with sail-riscv's
  register-overlap rules. The ninth level, `widen-narrow`, is 8 of 8 with its planted defect found 8 of 8
  (iteration 7). Random words found the next frontier, fixed-point arithmetic.
- v1 (Draft) — 2026-12-19: GuestRV gains Zve64x fixed-point arithmetic (saturating add and subtract, vsmul,
  scaling shifts, averaging add and subtract, narrowing clips, rounding by vxrm and vxsat) and `vmv<n>r.v`. It
  follows sail 0.12 bug for bug where Spike differs (vssubu leaves vxsat clear). All ten levels are 8 of 8 with
  their planted defects found 8 of 8 (iteration 8).

### `ATELIER.md`

- 2026-12-21: the product is named Atelier, and the document is renamed from `ANIME-ATELIER.md` to
  `ATELIER.md`. Earlier entries name both as they were called then. The web editor in `editor/` still carries
  the old name in its own files, its data folder and its deploy host.
- 2026-12-21 (revision 6): the world client is the native Godot client, and the web editor and its companion
  are the authoring path being replaced; the editor is not an XR client. Presence comes first and authoring
  second, so §4 is the presence bar and §6 is reordered. The burn-down is corrected to the code: the feed gate
  passes on an unmerged branch, and the wire has no player classes and no MOVE (§1, §3, §4, §6, §7, §8).
- 2026-12-21 (revision 5): the editor and its companion move into this repository as `editor/`, and
  the repository of the editor is archived, so the system is three parts in one repository (§3, §7).
- 2026-12-20 (revision 4): the Godot OpenXR app is removed and its repository archived; the
  browser editor is the WebXR XR client, so the system is three parts across two repositories
  (that of the editor and this one), and the repository names throughout are aligned to the real repos —
  the authority named for this repository, with the archived public `datasource-commons` kept only as the
  upstream the fork descends from. v0 is reframed to one person authoring a character and seeing it in the
  headset through WebXR; shared presence and the authority game loop move to a later multiplayer stage
  (§1, §3, §4, §6, §7, §8).
- 2026-12-20 (revision 3): the authority server drops the "server-companion" — its GPU compute is its own
  logic, run on the CPU or the GPU by what the datacenter has, so a CPU-only authority and a GPU-equipped one
  compute the same world. Only editors have a companion, and a player is a plain client. The editor's
  companion stays the editor's local authoring service and reaches the authority as a client, not a
  datacenter; the server remains the one datacenter and single source of authoritative world state
  (§1, §3.2, §3.3).
- 2026-12-19 (revision 2): The editor's companion is no longer a FoundationDB node or a notional
  datacenter. It is the editor's dedicated local authoring service — the Humanoit Companion loopback surface
  and the cloth/hair/bake solvers — holding no world state and reaching the authority as a client. With that,
  it moves into the repository of the editor alongside the editor (parts 1 and 2), and
  this repository carries the FoundationDB server alone (part 3). The FoundationDB server is the
  system's only datacenter and the only holder of world state; the per-player-datacenter federation question
  is retired. Supersedes the two-notional-datacenters framing of the prior revision.

- 2026-12-19 (revision): Re-spined on the four-part architecture — the nixiefx editor; the player
  companion, a FoundationDB node on the player's machine as a notional separate datacenter that does the
  authoring compute; the FoundationDB server, the authority and a second datacenter carrying the
  server-companion GPU role; and the Godot OpenXR app for the Steam Frame. The player companion and the
  server are two notional datacenters of **one** FoundationDB fork, so the four parts live in **three**
  private, FOSS, pinned-upstream overlay repositories on V-Sekai-fire (a publishing cadence, not a license
  change), the FoundationDB one a private fork of `datasource-commons`. The editor authors and the Godot
  app runs, both reaching FoundationDB directly. v0 is **presence + the game loop** (the
  islands-over-WebTransport authoritative tick) as the thinnest four-part thread. Supersedes the initial
  draft below.
- 2026-12-19: v1 (Draft). The Gall's-law remake of anime-atelier, a character atelier that is a product on
  the Commons core. The three seeds (the Nixie editor, the nix shell, the Companion); minimum presence as
  the v0 bar (PRD §2.5, §6); the one new editor ↔ Companion protocol; and a burn-down whose first working
  slice is co-presence, with Slice 1 (the netphysd `avatar`/`tracked_part` relay) named as new
  datasource-commons work.

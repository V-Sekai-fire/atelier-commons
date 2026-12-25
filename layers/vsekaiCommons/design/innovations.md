# Inventory of experiments and innovations

This page is the index of everything that was built, modelled, measured, parked or removed in this repository, so that
nobody proposes to build again what exists. Read it before proposing to build something. It isn't
[inventory](inventory.md), which is a person's things and logic in the world.

State of this inventory: written on December 24, 2026 from the tree at commit `ef3f6f4`, from the branches present
beside it, and from the history of `main`. It covers this repository only. Nothing was run to write it: a result is
quoted from the file that records it and marked "as recorded". It has 173 entries on eight pages. It is a snapshot, so
when a task lands, change its entry in the same commit.

What a name links to: this repository isn't public yet, but an earlier state of it is, in
[`V-Sekai-fire/datasource-commons`]. A file, a folder, a function or a commit is a link where a reader can open it, at
one fixed commit there. With nothing beside it, the file there is byte for byte the one here. "(earlier version)"
beside it says that the one here has changed since. A name in code letters with no link isn't public yet.

## How to read an entry

Every entry has the same seven lines:

- **What it is:** one or two plain sentences.
- **Where:** exact paths, and the branch and commit when it isn't on `main`.
- **State:** one of the seven states below, then the gate and its planted controls where there is one.
- **Evidence:** the gate, tool, workload or measurement, and the last result the tree records.
- **Used by:** the page of the contract and the task of [the plan](CORE.md#the-plan) that rely on it, or "nothing
  yet".
- **Easy to forget because:** where a reader would look and not find it, or "Not applicable".
- **Related:** other entries.

The states:

| State | What it means |
| --- | --- |
| built and gated | Code that a script under `gates/` checks. The entry names the gate and its planted controls |
| built and ungated | Code that no gate checks, even if it has a pass rule or a control of its own |
| model or proof only | A Lean proof, a design or a model with no running code behind it |
| experiment with a recorded result | Something tried once, with the result and where it is written |
| parked | Kept, and not in use or not built by default |
| removed | Taken out, with the commit that removed it |
| decided not built | Proposed and ruled out |

An entry that is on a branch keeps the state it has there, and its "Where" names the branch.

## The pages

| Page | What it covers | Entries |
| --- | --- | --- |
| [the authority](innovations_authority.md) | The program that holds an island, leases, access, what a session is sent, motion and prediction, rows, and the recruited role | 44 |
| [the interpreter and the logic language](innovations_interpreter_and_logic.md) | The RISC-V interpreters, guest programs, the relational engine, and the forms of a script | 16 |
| [the map host](innovations_map_host.md) | The map served from the cluster, its Lean models, carriers, overlay and accounts | 22 |
| [transport, content addressing and hashing](innovations_transport_and_hashing.md) | The QUIC stack and the WebTransport edge, certificates, the chunker, BLAKE3 and the FNV scan | 11 |
| [physics, kernels and scale](innovations_physics_and_scale.md) | The physics guest and its experiments, kernels in Lean, the accelerator design, proved spatial codes, the reference game | 27 |
| [the client, the engine and the editor](innovations_client_and_editor.md) | The native client, the engine pins, the web editor and its companion | 22 |
| [gates, builds and documentation tooling](innovations_tooling.md) | Every gate and what it proves, the gate runner, the build outputs, the documents' tooling | 18 |
| [removed, reversed and parked](innovations_removed.md) | What was taken out, what was reversed, and the branches | 13 |

By state: 94 built and gated, 31 built and ungated, 18 experiments with a recorded result, 9 models or proofs only, 9
parked, 8 removed, and 4 decided not built. Of the 94, 11 are gated only on a branch that isn't merged.

## Forgotten in the last revision

Each line is something that exists and that today's pages or plan don't mention where a reader would look. The page
named is the one that should say it. Nothing here was changed in those pages.

- Relationship-based access control. The check of who may grab, take, push and release is built, property-tested and
  has planted builds. No page uses the words, and the plan's rows for players and inventory don't name it. It belongs
  in [verbs](verbs.md), in "Who may do what" of [inventory](inventory.md), and in the row [`players_on_tick`][plan]. See [the
  entry](innovations_authority.md#relationship-based-access-control).
- Dead reckoning. A motion sample's velocity codes and the whole-number position predictor are ported and gated here,
  and the authority tracks a hand so that pushes can be thinned. [tick](tick.md#motion-and-actions) and
  [client](client.md) don't say so, and the row [`smoothness`][plan] describes only the client's buffer. See [motion
  samples](innovations_authority.md#motion-samples-and-the-position-predictor) and [hand
  tracking](innovations_authority.md#hand-tracking).
- The kinetic-certificate argument for why the 2 m band and dead reckoning make a quiet pair cost nothing. It belongs
  in "Why rings and not one radius" of [presence](presence.md). See [the
  entry](innovations_physics_and_scale.md#the-kinetic-certificate).
- Hiding the wearer's own head. The avatar add-on on `main` can do it, and a local branch uses it. [avatars and
  props](avatars_and_props.md) and the row [`vrm_local`][plan] don't mention it. See [the
  entry](innovations_client_and_editor.md#hiding-the-wearers-own-head).
- The avatar itself. [client](client.md#what-exists-today) says there is no VRM on `main`, and the row [`vrm_local`][plan]
  says arms don't work. An avatar loads on `main`, its arms are solved, and springs are added at load. See [the avatar
  and its arms](innovations_client_and_editor.md#the-avatar-and-its-arms).
- Tapered capsules. The primitive and its wire code are in [geometric IR](geometric_ir.md) and [geometry
  codes](geometry_codes.md); [avatars and props](avatars_and_props.md) and the row [`tapered_capsule_collider`][plan] don't
  point at them. See [the entry](innovations_client_and_editor.md#tapered-capsules).
- State machines with mailboxes. The plan names the manner and not the header that defines it. It belongs in the
  plan's countermeasures and in "The machines" of [identity](identity.md). See [the
  entry](innovations_map_host.md#state-machines-with-mailboxes).
- One order across several processes, by version stamp. The row [`roles_together`][plan] should point at it. See [the
  entry](innovations_map_host.md#one-order-across-hubs).
- The contract gate of a wire document. The row [`wire_contract_gate`][plan] is "ready" as if new; the map host's gate already
  holds a document to its code in both directions. [bots and players](bots_and_players.md#gates) should say so. See
  [the entry](innovations_map_host.md#the-wire-as-an-asyncapi-document).
- Several instances of the role. The row [`roles_together`][plan] says "Not built"; a branch records them built and run. See
  [the entry](innovations_authority.md#several-instances-of-the-role).
- The chunk store of the content format. [content format](content_format.md) names the chunker's header and says
  chunks are stored in the store; it doesn't say that the chunker has a gate and that the store is switched off and
  built by nothing. See [the chunk store](innovations_transport_and_hashing.md#the-chunk-store).
- The store's tuple codec and catalog. "Where it lives" of [inventory](inventory.md) and the migration path of
  [world](world.md) don't name the store that already has a codec and a gate. See [the
  entry](innovations_authority.md#the-stores-tuple-codec-and-catalog).
- Scene placement rows and the PLACE operation. [world](world.md#the-start-state) names them; [build and
  party](build_and_party.md) designs a build command without naming the operation that already places a body from a
  row. See [the entry](innovations_authority.md#scene-placement-rows).
- Session certificates with a 13-day cap. [front door](front_door.md) asks for a certificate under 14 days old and
  doesn't name the mint. See [the entry](innovations_transport_and_hashing.md#session-certificates).
- A guest that migrates between two interpreters through committed rows. "Restoring or moving an island" of
  [tick](tick.md) doesn't mention it. See [the
  entry](innovations_interpreter_and_logic.md#the-engines-main-loop-as-a-migrating-guest).
- Block-coloured commits and the hand-over of a crossing player. "Write-behind commits" of [tick](tick.md) doesn't
  mention the worked design in the reference game. See [the
  entry](innovations_physics_and_scale.md#block-coloured-commits).
- The accelerator design. [voice](voice.md) plans traced reverb and speech on recruited roles and doesn't point at the
  design for running kernels on a graphics card. See [the
  entry](innovations_physics_and_scale.md#the-accelerator-design).
- Correctly rounded sine, cosine and arcsine. "Determinism" of [geometric IR](geometric_ir.md) should name them. See
  [the entry](innovations_map_host.md#correctly-rounded-trigonometry).
- The session check for other roles, on the accounts branch. [identity](identity.md) should say how the authority is
  to ask. See [accounts](innovations_map_host.md#accounts-and-the-device-grant).
- The map host's listener on a real port with TLS. The map host's own design page says no socket was ever opened, and
  [front door](front_door.md) doesn't name it. See [the
  entry](innovations_map_host.md#the-listener-on-a-real-port-with-tls).
- What is built and in no gate. The plan marks the client's rows "landed", and no gate runs a client check.
  [gate](gate.md#running-the-gate) should list what the runner doesn't run. See [the
  list](innovations_tooling.md#what-is-built-and-in-no-gate).
- The frontier-learning records. [gate](gate.md) describes the method and doesn't point at the three records of it.
  See [the entry](innovations_tooling.md#frontier-learning-records).
- A player has no position of its own. Interest is computed from where the cubes a player holds are, and a player
  holding nothing is fed everything. [presence](presence.md) doesn't say this about what runs. See
  [interest](innovations_authority.md#interest-for-each-session).
- The ideas of the earlier product document that the restoring commits didn't bring back. See [the
  list](innovations_removed.md#ideas-of-the-earlier-documents-that-no-page-carries).

## Duplicated or superseded

Each line names two or more things that do one job, and which one stands.

- The relational engine has two copies. The one in [`fdbserver/netphys/RelEngine.h`] (earlier version) stands: the map host, the scene
  rows and the metrics grant read it. The one in [`fdbserver/workloads/`] (earlier version) serves only the interpreter workloads.
- The FlowRV step function has three copies: the layer's, the workload's and a reference. The layer's stands. The
  reference is kept apart on purpose, for the differential.
- There are two RISC-V interpreters. FlowRV stands, because it is what runs. The one written in Lean is meant to
  replace it and lacks five extensions.
- There are four authorities: the program, the simulation driver of the layer, the owner loop on the database's
  runtime, and the recruited role. The program stands today. The role stands once the tick, leases, interest and relay
  have moved to it.
- Interest is written twice: for the program on `main`, and for the role on its branch. Both use the same visibility
  check, which stands.
- The rule "enter at 50 m, keep to 52 m" is in four places: the visibility check, its Lean proof, the tick lanes and
  the view-scan kernel of the reference game. The visibility check stands for the contract; the last two are the
  reference game's.
- There are two Morton codes: three-dimensional and written by hand for placing islands, and two-dimensional and
  proved in Lean for the reference game. Each stands for its own use, and neither is proved to agree with the other.
- The entity packet has four ports: the authority's, the reference game's, the client's and the editor's. The Lean
  specification stands over all of them, through its golden vectors.
- There are two leases: a guest's guarded commit on a key, and the island lease. The island lease stands for islands.
- There are two ways a client connects: entity packets on the authority's WebTransport edge, and Socket.IO on a
  WebSocket or on WebTransport datagrams for the map host. Both stand, each for its service.
- Content is addressed in two ways: rows keyed by SHA-256 for a stored guest, and the chunker with SHA-512/256 for the
  content artifact format. The content format's way stands for artifacts.
- The map host prints numbers in two ways: the older printer on `main`, and the canonical printer on the branches,
  which supersedes it.
- The stock map's behaviour was established twice: by one replay on a real database, which can't be repeated from the
  tree, and by the transcription of its SQL to Lean, which a gate runs. The transcription stands.
- The two map branches each carry a gold file, and the files differ. Neither stands until a merge prints one.
- There are two scans for threads: a step of the map host's gate on `main`, and the actor scan on a branch. The actor
  scan is to stand for all server code.
- There are two files named `core.json`: this contract's, and the reference game's at 20 ticks a second. This
  contract's stands; the other should say that it is a game's numbers.
- A person's motion is smoothed in two ways that aren't joined: the client's interpolation buffer, and the authority's
  predictor over velocity codes. Both stand, and the client doesn't use the second.
- The lasso exists once, in the engine. The script port was removed and must not come back.
- The documents' tooling exists once, in `layers/vsekaiCommons/documentation/`. The rewrite as Quarto source on a branch is
  superseded.
- The slowing of a quiet world is done twice, at two levels: sleep inside the physics guest, and the silent island's
  slower tick in the authority. Both stand.
- The names of the session certificates are defined in two headers of the authority with the same values. One should
  include the other.
- Each vendored protocol library is in the tree twice, one copy nested in the other. The outer copy stands; the build
  doesn't use the inner one.

## Not found

Each line is something this inventory was asked to find and didn't, with where it was looked for.

- A generator of tapered capsules. Searched by name in `client/`, [`guests/`] (earlier version), [`layers/`] (earlier version) and `editor/`. This tree has
  the primitive's definition, its wire code and the plan's row only. The shape is in the custom engine build, and the
  generator is elsewhere in the organisation's work.
- The Lean model of the authority that the access check is modelled on.
  [`layers/vsekaiCommons/morton/lean/RebacLanded.lean`] and [`fdbserver/netphys/tools/rebac_property.cpp`] cite it; the
  model itself is in the specification's repository, not here.
- `Predict.lean`. Only its C port and its printed vectors are here; the source is in
  [`V-Sekai-fire/contract-entity-packet`].
- The model of the redesigned tick on `main`. It is on the orphan branch `handover/desk-notes` only.
- The harness that replayed the map's script on a real database. It was never committed on any branch.
- The layer directories `tidecaller`, `fdblayer`, `containers`, `pubsub`, `taskbucket`, `compressedColumn` and
  `bulkload`. [`layers/`] (earlier version) holds `documentation/` and `vsekaiCommons/` only; `tidepool`, `tidecore`, `tickpool`, `udp`,
  `wire` and `json` are under [`layers/vsekaiCommons/game/`] (earlier version).
- Additions by the fork to a root `design/` directory. The directory isn't in the tree; it was upstream's and went
  with the overlay.
- Pins of the engine's speech, lasso, transparency and capsule builds on `main`. They are on a local branch only. For
  HTTP/3, the flake pins an engine commit, and a study on the notes branch found no such module in that pin. Spatial
  audio is in no build.
- The client's use of head hiding on `main`. It is on a local branch; only the add-on's capability is on `main`.
- The compiler and kernel of the logic language. They are fetched by the flake, not carried.
- A gate for the client. None exists.
- The levels and seeds of the presence gate as code. [gate](gate.md#the-presence-gate) describes them; the nearest
  code is the visibility gate with four bots.
- References to open pull requests. None are present locally, so pull request numbers here come from the plan and from
  commit subjects. That draft 45 is the Quarto rewrite branch is an inference.
- The last result of any gate. The runner writes its table outside the repository, so the tree records what each gate
  proves and not whether it last passed.

[`fdbserver/netphys/RelEngine.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/RelEngine.h
[`fdbserver/netphys/tools/rebac_property.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/rebac_property.cpp
[`fdbserver/workloads/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads
[`guests/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests
[`layers/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers
[`layers/vsekaiCommons/game/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/game
[`layers/vsekaiCommons/morton/lean/RebacLanded.lean`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/morton/lean/RebacLanded.lean
[`V-Sekai-fire/contract-entity-packet`]: https://github.com/V-Sekai-fire/contract-entity-packet
[`V-Sekai-fire/datasource-commons`]: https://github.com/V-Sekai-fire/datasource-commons
[plan]: CORE.md#countermeasures-and-plan

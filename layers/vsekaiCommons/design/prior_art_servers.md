# Prior art: networking and servers, content and storage

This page says what servers, transports, wire contracts and content stores exist in the organisations' other
public repositories, so that a task of the plan in [CORE.md](CORE.md) starts from it. It is part of
[prior art](prior_art.md), which gives the shape of an entry and how the repositories were read.

State: a catalogue, not a contract. Read on 23 December 2026 from the public interface of the host, without a
sign-in. Nothing here was built or run for this page. "Evidence" is what a repository's own files record.

## The hidama line

The hidama repositories are the authority before it was carved into this tree, and the place where its design,
its Lean specifications and its RFD serials are still kept.

### `V-Sekai-fire/hidama-netphysd`

- **What it is.** The physics authority server and the code that composes the layers under it: the game wire,
  the tools, and the guests. It also holds `hidama-fdb/`, the design tree: Lean specifications, spikes, and the
  RFD serial register at `hidama-fdb/docs/rfd/SERIALS.md`.
- **Kind.** Service; Lean specifications; design record.
- **State.** Active as the design record. Public. Last push 17 December 2026. Ten branches, among them
  `spec/morton-proximity` and `spike/5036-flowrv-kanren`.
- **License.** The host reports Apache-2.0; the root file agrees, with a REUSE file and five license texts
  for its parts.
- **Evidence.** Seven workflows, and the tools' planted controls. A security readiness document is under
  `hidama-fdb/docs/compliance/`; it says of itself that it is not a claim of compliance.
- **Where it meets this project.** [tick](tick.md), [transport](transport.md), [commands](commands.md) and
  [front door](front_door.md); tasks `authority_on_role`, `players_on_tick`, `front_door`. Brought in:
  `fdbserver/netphys/` is the carve of it, with `CARVE_MAP.md` as the map. The two must be kept in step when
  the ABI or the relational model changes.
- **Related.** The four layer repositories below, `V-Sekai-fire/hidama-cube-sandbox`.

### The layers: `V-Sekai-fire/hidama-logic-store`, `V-Sekai-fire/hidama-island`, `V-Sekai-fire/hidama-flowrv`, `V-Sekai-fire/hidama-wt`

- **What they are.** The authority as four libraries. Logic store: the relations (facts, rules,
  content-addressed blobs) and the only code that builds their keys. Island: the transactions that own an
  island's rows, with lease, routing, merge, the Morton index and the referee, and the inventory of every key.
  FlowRV: the deterministic interpreter and its input and output seam. WT: WebTransport over QUIC with a
  session certificate authority, and the session feed.
- **Kind.** Library.
- **State.** Open. Public. Last pushes 11 December, 11 December, 22 December and 5 December 2026.
- **License.** The host reports Apache-2.0 for each; the root files agree, each with a REUSE file. The WT
  library vendors a TLS library and a QUIC library under their own licenses.
- **Evidence.** Not read for each.
- **Where they meet this project.** [tick](tick.md), [guest calls](guest_calls.md) and
  [transport](transport.md). Brought in as the carve: `fdbserver/netphys/` and `contrib/fz/`.
- **Related.** `V-Sekai-fire/hidama-logic-language`.

### `V-Sekai-fire/hidama-fdb`

- **What it is.** The first form of the store: a relational-logic store with strong consistency on the
  database, authored and verified in Lean.
- **Kind.** Design record and Lean specifications.
- **State.** Archived on the host; its content continues under `hidama-fdb/` in
  `V-Sekai-fire/hidama-netphysd`. Public. Last push 5 December 2026.
- **License.** The host reports MIT; the root file agrees, with a REUSE file.
- **Evidence.** Its Lean proofs.
- **Where it meets this project.** [lockstep](lockstep.md) and [tick](tick.md). Referenced only.
- **Related.** `V-Sekai-fire/hidama-netphysd`.

### `V-Sekai-fire/hidama-cube-sandbox`

- **What it is.** The cube sandbox's client: a native engine project that speaks the authority's wire over
  WebTransport, with headless tests.
- **Kind.** Client project.
- **State.** Active. Public. Last push 20 December 2026. Eight branches, each a separate piece of work:
  `client/xr-rig`, `client/toon-shader`, `client/store-publish`, `dev/morton-proximity`, `spike/wasm-engine`,
  `wip/renderers-and-grab`, and two more.
- **License.** The host reports MIT; the root file agrees, with a REUSE file.
- **Evidence.** Its headless tests.
- **Where it meets this project.** [client](client.md); tasks `client_flat` and `headset_bot`. Brought in:
  `client/` is vendored from its `main` at commit `30719286df21`. The branches are not brought in: `client/xr-rig`
  and `client/toon-shader` should be compared with what `client/` has since grown.
- **Related.** `V-Sekai-fire/cube-sandbox` (the earlier page in a browser, archived, no license reported),
  `V-Sekai-fire/netphys-cube-sandbox` (an earlier resident-guest form, no license reported).

## Accounts and the earlier back ends

### `V-Sekai-fire/contract-zone-backend`

- **What it is.** The service that registers zone servers, stores and serves uploaded assets, and signs people
  in: sign-in by three providers through an authorization code, several providers on one account, time-based
  codes and passkeys, and a device grant where the service itself is the authorization server, which suits a
  headset.
- **Kind.** Service (Elixir), read here as a specification.
- **State.** Open. Public. Last push 6 December 2026. Tags to `v0.3.0-dev.1`. Forty-five branches are under
  `archive/`.
- **License.** The host reports MIT; the root file agrees.
- **Evidence.** Its own tests, among them a device grant test.
- **Where it meets this project.** [identity](identity.md); tasks `accounts` and `sign_in_real`. Referenced
  only: the source is read, not run. Two things found when it was read: the state check on the provider
  callback compares a value with itself, and a locked account is not refused at password sign-in. A port must
  not copy either.
- **Related.** `V-Sekai/uro`.

### `V-Sekai/uro`

- **What it is.** The community's back end that the service above descends from: accounts, content, and a
  directory of servers.
- **Kind.** Service (Elixir).
- **State.** Open. Public. Last push 24 April 2026. Tags to `base-v1.1.1`.
- **License.** The host reports MIT.
- **Evidence.** Its own tests.
- **Where it meets this project.** [identity](identity.md); task `accounts`. Referenced only. Its pull request
  122, open and unmerged since August 2025, adds sign-in through an avatar hosting service: an authorization
  code strategy, a small patch so that a version header is sent, and a flow for a native application that
  opens a browser and receives the token on a local port. The pull request's own warnings: the token is
  exposed to anything listening on that port, the provider gives no e-mail address so a placeholder is used,
  and other providers are barred from that flow.
- **Related.** `V-Sekai/godot_uro` (the engine plugin that talks to it), `V-Sekai/flux-config`,
  `V-Sekai/dokku-uro-deploy`, `V-Sekai/uro-desktop-app`.

### The multiplayer fabric repositories

The fabric was the line before hidama: a zone server inside the engine, a back end, and a relay.

- `V-Sekai-fire/entities-multiplayer-fabric-abyssal`: an underwater XR zone as an engine project, with a zone
  server, an observer client and a headless observer. MIT. Last push 1 November 2026.
- `V-Sekai-fire/entities-multiplayer-fabric-rx`: the community client on the fabric. MIT.
- `V-Sekai-fire/service-multiplayer-fabric-hosting`: a container composition that runs the whole back end on
  one host. MIT.
- `V-Sekai-fire/service-fabric-monolith`: one machine that runs the database, the secret store, the back end
  and the zone server under one supervisor. Archived. MIT.
- `V-Sekai-fire/service-zone`: one zone as one deployable domain, with the rule that members sharing a memory
  ring must sit on one machine. Archived. MIT.
- `V-Sekai-archive/multiplayer-fabric`, `V-Sekai-archive/multiplayer-fabric-xr`,
  `V-Sekai-archive/multiplayer-fabric-deploy`, `V-Sekai-archive/multiplayer-fabric-fly`,
  `V-Sekai-archive/multiplayer-fabric-storage`, `V-Sekai-archive/multiplayer-fabric-monado`: the fabric's
  first repositories: a zone console, a minimum headset client, deployment and storage configuration, and an
  open XR runtime's setup for tests. Archived; most report no license.
- `V-Sekai-archive/transport-multiplayer-fabric-zone-server`: a WebTransport zone server in Elixir with an
  interest broadcaster. Archived. No license reported.
- `V-Sekai-archive/interactor-authority`: one zone's single writer, ticking at 20 Hz. Apache-2.0. Last push
  10 October 2026.
- `V-Sekai-archive/contract-interest-mgmt`, `V-Sekai-archive/contract-connection-fsm`,
  `V-Sekai-archive/contract-http3-queue`, `V-Sekai-archive/contract-protocol`: Lean models of who sees whom
  and the order of solving, of a connection's states and recovery, of the transport's concurrency, and of the
  fabric's service bounds. MIT. These are prior art for [presence](presence.md) and [transport](transport.md).
- `V-Sekai-archive/interactor-tla-game-networking-model`: a model of game networking in a specification
  language. MIT.
- `V-Sekai/network_manager`, `V-Sekai/entity_manager`, `V-Sekai/godot_network_demo`: the community client's
  networking stack with joining in mid-session, its entity framework, and a test of the engine's replication.
  MIT.

### Relays and transports

#### `V-Sekai-fire/transport-zone-relay`

- **What it is.** A zone relay in C: a state machine that equals the router model on a recorded trace, attached
  to two UDP sockets and a 64 Hz tick, with a load generator. It reads no byte of a frame.
- **Kind.** Service, with an AsyncAPI document.
- **State.** Experiment with a recorded result. Public. Last push 25 November 2026.
- **License.** The host reports MIT; the root file agrees.
- **Evidence.** The recorded trace it must reproduce.
- **Where it meets this project.** [transport](transport.md) and [voice](voice.md); task `speech_actor`: a
  relay that forwards without reading is what the speech actor does for voice. Referenced only, and as a
  model: it is plain C with sockets, not an actor on the database's run loop.
- **Related.** `V-Sekai-fire/interactor-zone-router-guest`, `V-Sekai-fire/interactor-observer-guest`.

#### Smaller transport work, one line each

- `V-Sekai-fire/mixer-broadcaster`: a relay in Elixir, over HTTP/3 and WebTransport only, that sends a late
  joiner the last pose of every entity and forwards each pose as one 100-byte packet. MIT, with a REUSE file.
  Last push 22 November 2026.
- `V-Sekai-fire/mixer`: an archived fork of a real-time collaboration add-on for a 3D editor. GPL-3.0: nothing
  of it may be copied into this tree.
- `V-Sekai-fire/multiplayer-fabric-webtransport`: a fork of Elixir bindings to a WebTransport library. MPL-2.0.
- `V-Sekai-archive/webtransportd`: a daemon that starts a child process for each WebTransport session and pipes
  bytes to it. BSD-2-Clause. Archived. Its frame codec is vendored on the engine branch `dev/http3`.
- `V-Sekai-archive/transport-gateway-c`, `V-Sekai-archive/transport-ingest-c`,
  `V-Sekai-archive/transport-gateway-python`, `V-Sekai-archive/transport-ingest-python`,
  `V-Sekai-archive/transport-picoquic`, `V-Sekai-archive/transport-fanout`: the fabric's edges: control
  streams and input datagrams terminated in C over a QUIC library, each terminated a second time in another
  language on a stack that shares nothing with the first, and a fan-out of entity packets filtered by
  interest. MIT, except `transport-picoquic`, which reports none.
- `V-Sekai-archive/contract-wt`: a second WebTransport client and server, used to test the first. MIT.
- `V-Sekai-archive/godot-zenoh`: a multiplayer peer for the engine over a publish and subscribe protocol. MIT.
- `V-Sekai/interactor-enet`, `V-Sekai-archive/interactor-elixir-enet`, `V-Sekai-archive/entities-enet-godot`:
  a reliable UDP protocol implemented again in Elixir and Erlang. Apache-2.0.
- `V-Sekai-archive/service-phoenix-uro-webrtc-signaling`, `V-Sekai-archive/sample-webrtc-signaling`: signaling
  for peer connections in a lobby. MIT for the first.
- `V-Sekai-archive/godot-network-rollback`, `V-Sekai/godot-network-synchronizer`: forks of rollback and of
  prediction with rewinding for the engine. MIT.

## Wire contracts and spatial proofs

### `V-Sekai-fire/contract-entity-packet`

- **What it is.** The Lean 4 source of truth for the fixed-size, all-integer, 100-byte entity packet, with
  property tests and emitted codecs.
- **Kind.** Lean specification.
- **State.** Finished for the present layout. Public. Last push 6 December 2026.
- **License.** The host reports MIT; the root file agrees.
- **Evidence.** Golden tests.
- **Where it meets this project.** [entity packet](entity_packet.md) and [PROTOCOL.md](PROTOCOL.md). Brought
  in: its emitted C header is vendored, and the design's citation file names it.
- **Related.** `V-Sekai-fire/entity-packet-compression-bench` (does a 64-bit position cost more than a 32-bit
  one after compression with a dictionary: a benchmark on synthetic data, MIT),
  `V-Sekai-fire/interactor-packet-residual-guest`, `V-Sekai-fire/repository-entity-store`.

### `V-Sekai-fire/contract-spatial-oracle`

- **What it is.** Lean 4 proofs for the Morton code and the predictive bounding-volume hierarchy, and the
  generator of their C header.
- **Kind.** Lean specification and proof.
- **State.** Active. Public. Last push 21 December 2026.
- **License.** The host reports MIT; the root file agrees.
- **Evidence.** The proofs build.
- **Where it meets this project.** [presence](presence.md) and [world](world.md). The Morton code in
  `layers/morton/` is generated from Lean specifications in this tree and compared by a gate; this repository
  is the earlier home of the same proofs.
- **Related.** `V-Sekai-archive/lean-predictive-bvh`, `V-Sekai-archive/lean-predictive-bvh-research`,
  `V-Sekai-archive/interactor-spatial-oracle`.

## The server challenge and the database forks

- `V-Sekai-fire/mmo-server-challenge`: a fork of a third party's challenge to hold as many concurrent players
  as possible on one fixed machine. MIT. Last push 22 December 2026.
- `V-Sekai-fire/foundationdb-tidepool`: the challenge's sample game on the database, with the world's state as
  keys. Archived. No license reported.
- `V-Sekai-fire/garrison-sandbox-fire`: an entry to the challenge: a survival game whose server is a database
  layer, with every tick committed and the tick run on all cores as colored blocks. No license reported. Last
  push 22 December 2026. Its documents mention writing one glTF 2.1 file for each model, as prose only.
- `V-Sekai-fire/transport-feed-entity-servers`: a Lean port of an entry to an earlier challenge. Archived. MIT.
- `V-Sekai-fire/datasource-foundationdb`, `V-Sekai-fire/datasource-commons`: forks of the database; the second
  is archived and reports no license. This tree is their successor.
- `V-Sekai-fire/codegraph-commons`: the database server with a code graph for coding agents built in.
  Apache-2.0. Last push 21 December 2026. It is a second use of the same fork, and not on the plan's path.
- `V-Sekai-fire/datasource-store`, `V-Sekai-fire/datasource-exqlite`: SQLite whose pages live in the database
  through a custom file layer, as a native process and as an Elixir library. The first is Apache-2.0 or MIT;
  the second is MIT.
- `V-Sekai-fire/entities-database-roundtable`: one workload run against several databases, side by side. MIT.
- `V-Sekai/cockroach`, `V-Sekai/godot-mvsqlite`, `V-Sekai/elixir-mvsqlite`, `V-Sekai/godot-vsk-sqlite`,
  `V-Sekai/godot-libsql`: the databases the earlier back ends used, as forks or wrappers.

## Content and storage

### casync and content addressing

- `V-Sekai/casync-llvm-mingw`: a compiler toolchain for three host systems, stored as one shared chunk store.
  No license reported for the repository. Last push 28 August 2026.
- `V-Sekai/casync-v-sekai-game`: how the community client's versions are kept as chunks, with the last three
  versions retained. No license reported.
- `V-Sekai/multiplayer-fabric-casync-seed`: a chunk store for the zone server's guest programs. No license
  reported.
- `V-Sekai-archive/multiplayer-fabric-desync`, `V-Sekai-archive/desync`, `V-Sekai-archive/desync-v-sekai-fire`:
  forks of a second implementation of casync. BSD-3-Clause.
- `V-Sekai-archive/casync`: an archived fork of casync itself. LGPL-2.1: link only, do not copy source into
  this tree. This tree's casync parts in `contrib/fz/` are its own.
- `V-Sekai-archive/fabric-casync-central`, `V-Sekai-archive/datasource-launcher-chunks`,
  `V-Sekai-archive/transport-asset`: chunk stores for releases and for a launcher's updates, and a
  content-addressed chunk edge. MIT, except the first, which reports none.
- `V-Sekai-archive/interactor-sqlar-cas`, `V-Sekai-archive/service-sqlar-cas`: a chunk store in the casync wire
  format inside an SQLite archive, and a service that serves it with encryption. Apache-2.0 and MIT.
- `V-Sekai-archive/V-Sekai-fire-casync-archives`: archives kept as chunks. MIT. Last push May 2024.

These serve [content format](content_format.md) and [inventory](inventory.md); tasks `inventory_store` and
`character_publish`.

### `V-Sekai-fire/rfds`

- **What it is.** The workspace's design record: 280 requests for discussion, a logbook and working
  agreements, each a source that checks its own shape when it compiles.
- **Kind.** Design record.
- **State.** Active. Public. Last push 17 December 2026.
- **License.** The host reports Apache-2.0; the root has both an Apache-2.0 file and an MIT file.
- **Evidence.** The project that renders the records also gates them.
- **Where it meets this project.** Many pages. The records that bear on content: RFD 1036 (the packaging
  convention), RFD 1141 (publishing artifacts), RFD 2431 (internal assets are OpenUSD, and transmission is
  glTF, VRM or a zipped OpenUSD package). On voice: RFD 2401. On certificates: RFD 2145 (lifetimes).
  Referenced only. RFD 2431 should be compared with [interop](interop.md), and any difference recorded on
  that page.
- **Related.** `V-Sekai-fire/hidama-netphysd` (the hidama RFD serials),
  `V-Sekai-archive/request-for-discussion`, `V-Sekai-archive/logbook`.

### Stores and file layers, one line each

- `V-Sekai-fire/datasource-seaweedfs`: a vendored object and file store built for one host system against the
  database. Apache-2.0.
- `V-Sekai-archive/entities-godot-ipfs`: a content-addressed network's client for the engine. MIT.
- `V-Sekai-archive/datasource-versitygw-local`, `V-Sekai-archive/dokku-seaweedfs`: object store set-ups. MIT.
- `V-Sekai/godot_package_manager`, `V-Sekai-archive/v-sekai-asset-library`: a fork of a package manager plugin
  and an early asset library. Apache-2.0 and MIT.

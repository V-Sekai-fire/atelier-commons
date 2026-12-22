# Anime Atelier: the character atelier on the Commons (v1)

**Status:** Draft · **Contributors:** K. S. Ernest (iFire) Lee; V-Sekai

## 1. Overview

Anime Atelier is a three-part system for authoring 3D characters and living in one shared world with them:
the native Godot client, which joins the world flat or in a headset through OpenXR — the Valve Steam Frame
first — and over time takes over authoring; the web editor and its companion — a browser editor and a local
authoring service on the author's own machine — which author characters today and are being replaced; and the
FoundationDB server that is the world's authority and its one datacenter, its logic running on the CPU or the
GPU by what it has. It is the Humanoit editor's workflow, remade by Gall's law as a product on the V-Sekai
Commons core.

The FoundationDB server is the one datacenter and the single source of world authority. Neither the browser
editor nor the editor's companion is FoundationDB: the editor authors in the browser, the companion does the
authoring compute on the author's machine, and the native client draws the world. All of them reach the
authority as clients. Only the server holds world state, and only it is a datacenter. What that datacenter
runs on is its own choice, and because a job's bytes do not depend on where it ran
([ACCELERATOR.md](ACCELERATOR.md)) a CPU-only authority and a GPU-equipped one compute the same world.

Gall's law is the reason for the remake. A complex system that works is invariably found to have evolved
from a simple system that worked; a complex system designed from scratch never works. The inherited
Humanoit fork is a large editor built outward from the tool. Anime Atelier starts instead from the
simplest thing that works — two people seeing each other move in one shared world — and grows authoring, and
then the rest of the product, on top of that, slice by slice.

Everything here is FOSS, as all of V-Sekai's code is. It ships as private V-Sekai-fire repositories during
development (§7), so the game follows an update-release cadence ([PRD.md](PRD.md) §8), but private is the
release schedule, not a license — the code stays FOSS (MIT). "Closed," in the Commons design, is a third
thing again: it names only the *closed, complete set of primitives* the core fixes so the gate can referee
a change ([CORE.md](CORE.md)). Anime Atelier composes from that set and adds no new core primitive.

Anime Atelier is a product layer, like the build-and-share world the PRD describes ([PRD.md](PRD.md)). It
authors `avatar` content — VRM characters — and the first thing it stands up is shared presence with other
people, the Commons' presence-first bar ([PRD.md](PRD.md) §2.5). One person authoring a character and
publishing it is the stage it grows into next (§4, §6). The reference headset is the Valve Steam Frame,
reached by the native client through OpenXR.

## 2. What it uses from the Commons

Anime Atelier adds no subsystem. It draws on what the core already fixes:

- **The one shared world and the six verbs.** One persistent, single-shard world; `MOVE`, `USE`, `LAYER`,
  `SCULPT`, `COMMAND`, `TRAIN`, with no seventh ([CORE.md](CORE.md)).
- **The entity packet and its classes.** The 100-byte envelope carries a player as an `avatar` (class 1)
  with `tracked_part` (class 2) entities for head, hands, and hips; a non-player presence is a `persona`
  (class 3) ([PROTOCOL.md](PROTOCOL.md#classes)). Anime Atelier defines no new class.
- **The vis-check.** Who sees whom is halo 0: everyone within 50 m at full rate, nobody past 52 m
  (2 m hysteresis), under-layer peers by world-space distance ([CORE.md](CORE.md#what-every-player-sees),
  [PRD.md](PRD.md) §5).
- **The tick and the authority.** The world steps on the authoritative island tick ([LOCKSTEP.md](LOCKSTEP.md));
  netphysd holds each island under a lease and relays presence on its existing tick (`fdbserver/netphys/`).
  The clients draw; the authority decides.
- **The content face.** A character is an `avatar` artifact — a VRM, OCI/ORAS over casync chunks
  (SHA-512/256), fetched over HTTP/3 ([PROTOCOL.md](PROTOCOL.md#the-content-artifact-format)). Saving a
  character is publishing that artifact; there is no separate export.

Of these, the presence primitives — the entity packet classes, the vis-check, and the authoritative tick — are
drawn on first (§4); the content face and the editor↔companion wire serve the authoring stage after it (§6).

The authority wire (the entity packet), the guest ABI, and the content face are fixed in the Commons
contract. Anime Atelier changes none of them. It adds one wire of its own, and only one: the local
contract between the browser editor and its companion (§5).

## 3. The three parts

The system is three parts in one repository (§7). The native Godot client is the world client; its project
will be `client/`. The nixiefx web editor and its companion are today's authoring side on the author's machine
and share the `editor/` directory. The FoundationDB server is the rest of the tree.

### 3.1 The native Godot client (part 1)

The world client is a native Godot export, built from a project in this repository on the engine pinned at
`.#godot-engine-source`. It runs flat, and enters VR through OpenXR — on the Steam Frame and on desktop and
standalone headsets alike. It connects on the native QUIC path, joins the world, and draws what the authority
sends; it never decides world state. This is the role the archived `atelier-xr` held, and it returns to this
repository ([PRD.md](PRD.md) §7, "The client path"). The project is not in the tree yet. Over time it takes
over character authoring from the web editor (§3.2).

### 3.2 The nixiefx web editor and its companion (part 2)

The authoring side today is a browser Three.js editor built on the Nixie widget set that already lives in the
Humanoit tree (`src/app/nixie/`: brand, color, navigation, panels, picker, project-bar). It is reused, not
reinvented. The pattern is nixiefx's (nixiefx.com): zero-install, no account, a Chromium File System
Access API app whose projects stay in a folder on the author's own computer, with LLM skills shipped for
coding agents. It authors VRM `avatar` content, talking to its companion (§5). It authors; it never joins the
world and never decides world state. It is the path being replaced: it is kept working while authoring moves
into the native client, and it gains no client role.

The editor's companion is a local authoring service on the author's own machine — the editor's dedicated
back end, not a FoundationDB node and not a datacenter. It does the authoring compute: the cloth, hair, and
bake solvers the browser cannot run. It is the Humanoit Companion — a loopback HTTP server with an exact-path
allowlist and a pairing step (§5) — and it keeps its working state on the drive. It belongs to the editor and
serves only it; it holds no world state, and it reaches the FoundationDB authority as a client, the way any
client does. Only the web editor has a companion: a player in the headset is a plain client (§3.1), and the
authority server has none — its GPU compute is its own logic (§3.3), not a companion.

The companion reaches the authority as an ordinary client, not as a peer datacenter: the authority decides
world state, and the companion only authors content into it. How the companion pairs with the editor and
authenticates to the authority as a client is an open design question (§8).

### 3.3 The FoundationDB server (part 3)

The Commons authority and the world's only datacenter: `atelier-commons` / netphysd — one persistent,
single-shard world, islands under leases, and the entity-packet relay in halo 0 (`fdbserver/netphys/`). It
runs the game loop: a tick integrates each player's MOVE, steps each island's guest, and commits changed owned
state under the island's lease. The native client, the web editor and its companion all reach it as clients.

The server has no companion. Its GPU work is simply its own logic, run on whatever the datacenter has: a guest
run is cut at its ECALLs into Flow jobs, latency-bound work stays on the CPU and throughput-bound work goes to
the GPUs ([ACCELERATOR.md](ACCELERATOR.md)), and because RISC-V integer arithmetic and a race-free kernel mean
the same thing in any lane order, a job's bytes do not depend on where it ran. A CPU-only authority and a
GPU-equipped one compute the same world.

This server is the only FoundationDB deployment in the system and the only thing that holds world state. The
editor's companion (§3.2) is a local authoring service, and the editor (§3.2) and the native client (§3.1) are
clients; none is a datacenter.

### A note on the nix shell

The reproducible nix devShell is the build and run gate, and the on-drive home that replaces Humanoit's
`~/Humanoit`, so the drive can detach and resume on another computer with nothing the work needs left in
`/home`. It underlies all three parts; it is not itself a runtime part.

## 4. The first bar: two people in one world

The first working system is two players on the authoritative tick, each seeing the other move. It is the
Commons' presence-first bar ([PRD.md](PRD.md) §2.5, §6).

- **Players on the tick.** The authority integrates each player's MOVE under the island tick and relays each
  player's `avatar` and `tracked_part` entities to the players in halo 0, with no commit per tick. Only a
  resting place commits.
- **Bots first.** A bot is a player, so bots carry the gates before any person does: the visibility
  differential and the presence gate.
- **Then the native client.** The Godot client joins the same tick flat, then through OpenXR, then on the
  Steam Frame with a person in it.

Authoring is the next stage (§6), not the first: a character authored in the web editor, baked by its
companion (§5), published as an `avatar` artifact on the FoundationDB content face (VRM, OCI/ORAS over casync,
[PROTOCOL.md](PROTOCOL.md)), and worn in the world. Saving is publishing; there is no separate export.

## 5. The editor ↔ companion protocol (the only new local wire)

The Commons wire (the entity packet, the ECALL ABI, the content face) is fixed, and the clients speak it
unchanged. Anime Atelier adds exactly one wire of its own: the local loopback contract between the nixiefx
editor and its companion. The companion presents a small local surface on loopback — an exact-origin check
and private-network CORS — so the browser can hand it the authoring work it cannot run itself.

| Path group | Purpose                                                                  |
| ---------- | ------------------------------------------------------------------------ |
| pairing    | Approve a browser origin and open a session; the drive-local trust.      |
| status     | What the companion offers right now (tools and solvers present).         |
| session    | Open and close a working session against on-drive state.                 |
| content    | Import and export a VRM `avatar` artifact to and from the content face.  |
| jobs       | Hand the companion a bake or solve job (cloth, hair, bake).              |

The exact-path allowlist is a **security boundary**, as the inherited server puts it — "Exact paths only.
Never expose a new local middleware or file API by accident." It is not a closed-primitive-set design
contract; the "closed, complete set" framing belongs to the Commons core, where the gate depends on it, not
here. A fork may add a path. What the allowlist guarantees is that the companion never grows a local
file or network surface by accident. The native client needs no such surface: it reaches the world over the
fixed Commons wire, on the native QUIC path ([PROTOCOL.md](PROTOCOL.md#transport)).

## 6. Burn-down (Gall's-law order, presence first)

Each slice names its gate and a planted control that must fail in the same run. A slice is done when it
passes the gate, not when it compiles.

**First — shared presence.** The Commons presence-first bar ([PRD.md](PRD.md) §2.5, §6).

- [ ] **Land the island → client gates.** The WebTransport feed gate (`fdbserver/netphys/run_feed_gate.sh`)
  stands up a single-node fork cluster, a seeded island, netphysd on the edge, and a client, and asserts the
  EntityPacket STATE feed reaches the client and a GRAB commits. It runs and passes on the branch of pull
  request #8, with the visibility gate of #7 beside it; neither is on `main`. Gate: the granted client sees its
  feed and commits; the control, an ungranted player, commits nothing and fails. Every presence slice stands
  on this.
- [ ] **Each session gets its own halo 0.** netphysd feeds every cube to every session, so the visibility
  gate's expected verdict is `fail`: every viewer sees too much. The per-session interest (branch
  `work/halo-0`) makes it `pass`. Gate: the visibility gate on a live netphysd, expected `pass`, nobody
  missing a peer in their halo. Control: a bot beside its place makes the verdict `unsound`.
- [ ] **netphysd carries players.** This is the change minimum presence needs, and it does not exist yet:
  `NetphysWire.h` carries only `CLASS_PROP` (4) and `CLASS_COMMAND` (128) and the ops GRAB, TAKE, STATE and
  RELEASE, so a bot stands where its one cube is. Add the `avatar` and `tracked_part` classes the contract
  defines, and MOVE: the client sends a direction, never a position, and the authority integrates it under the
  tick and clamps to `V_MAX`. Add the halo-0 relay — no commit per tick, resting place at the silent-island
  rate. Gate: the vis-check differential matches the reference oracle (50 m enter, 52 m leave, under-layer
  peers included) and the workload is BUGGIFY-green (two same-seed runs print a bit-identical `Unseed`,
  fork-free, no `SevError`); a planted miss is caught. Control: a client-sent position (a teleport) — the
  authority refuses it.
- [ ] **Two people in halo 0, in the native client.** The Godot client joins the authoritative island tick on
  the native QUIC path: it sends MOVE and draws two avatars moving in halo 0, a headless bot as the peer. Flat
  first, then OpenXR on desktop and standalone, then the Steam Frame. Gate: the play-through walks, sees the
  peer move, and reads the nameplate once. Controls: the relay stopped — the client shows the lost-connection
  state, not a frozen ghost; and OpenXR unavailable (no runtime or refused) — the client stays in its flat
  view and says so, rather than presenting an empty headset session.
- [ ] **The tick reaches its rate.** An island in play runs at 30 to 40 ticks a second, because each tick
  waits on its own commit. Overlap the commit of tick N with the step of tick N+1
  ([LOCKSTEP.md](LOCKSTEP.md); V-Sekai-fire/hidama-netphysd#74). Gate: the 99th-percentile commit latency stays
  under one tick period at the rate reached, and the workload is BUGGIFY-green. Control: with the overlap off,
  the rate falls back to the commit-bound one.
- [ ] **The full presence gate** ([PRD.md](PRD.md) §6): eight seeds a level, planted defects found, the Frame
  with a person in it as the last lane.

**Then — authoring.**

- [ ] **Author and publish.** A character authored in the nixiefx web editor is handed to the editor's
  companion, which bakes it (cloth, hair, bake) and publishes it as an `avatar` artifact on the FoundationDB
  content face (VRM, OCI/ORAS over casync). Gate: the published artifact round-trips — baked, published, and
  fetched back by digest. Control: a tampered chunk fails the casync (SHA-512/256) verify.
- [ ] **Wear it in the world.** The native client loads the published `avatar` and draws it for its player
  and for the peers in halo 0. Gate: a person in the headset sees their own character, head and hands
  tracked, and a peer sees the same one. Control: an artifact whose digest does not verify is not drawn, and
  the client says so.
- [ ] **Then:** stand up the authority's GPU logic (the ACCELERATOR.md GPU path); settle how the editor's
  companion authenticates to the authority as a client (§8); then move authoring into the native client —
  face, hair, cloth — as producers of `avatar` content that commit through SCULPT and save and share as
  OCI/casync artifacts, and retire the web editor once the native client covers what it does.

## 7. The repositories (private overlays, FOSS)

Three parts, one repository, `atelier-commons`. The nixiefx web editor and its companion
are today's authoring side on the author's machine, and they are carried in `editor/` as a project of their
own, built by the same nix flake on a nixpkgs pin of its own. The native Godot client's project will be
`client/`, on the engine fetched at `.#godot-engine-source`; it is not in the tree yet. The rest of the tree is a *pinned-upstream overlay* — a nix flake that fetches a
pinned upstream base and carries only additive deltas, the way `datasource-commons` already overlays Apple
FoundationDB. Where each part is:

| Where             | Parts it carries                                             | Pinned upstream it overlays                             |
| ----------------- | ------------------------------------------------------------ | ------------------------------------------------------- |
| `client/` (to come) | part 1 — the native Godot client, flat and OpenXR | the Godot engine pinned at `.#godot-engine-source` |
| `editor/`         | part 2 — the nixiefx web editor and its companion (being replaced) | the Humanoit / nixiefx editor and the Nixie widgets     |
| the rest of the tree | part 3 — the FoundationDB authority server (its logic on CPU or GPU) | a **private fork** of `datasource-commons` (which overlays Apple FDB 8.0) |

The editor's former repository, `atelier-editor`, is archived: `editor/` is its `main` at `eac1ac4`, and its
earlier history stays there. The Godot OpenXR app's repository, `atelier-xr`, is archived too and stays so:
its role returns as the native client in this repository. `atelier-commons` is a private fork of the public `datasource-commons`; GitHub
would name the fork after its upstream, so it is renamed to read as the game's repository, not another copy of
the public fork.

All of it is **FOSS** and **private during development**. Each part carries its own license notice: the
editor is MIT, and the FoundationDB overlay keeps upstream's Apache-2.0. Private is the game-publishing cadence
([PRD.md](PRD.md) §8: serialized update-release drops), not a license or an openness claim — the code
stays FOSS, and "closed" still names only the Commons primitive set. The FoundationDB repository is a
private *fork* of the public `datasource-commons`, not a privacy change to it, so the public Apache-2.0
upstream and its conventions are left intact. Every component carried into a repository clears a license
audit first (no license-damages exposure across any component), and all state lives on the drive, never
only in `/home`.

## 8. Honest scope and constraints

- The drive travels. Nothing the work needs lives only off `/mnt/fire`, and the editor's companion keeps no
  `~/Humanoit` home.
- The editor's companion is built (`editor/companion/`) and pairs with the web editor. How it authenticates to
  the authority as a client — and the trust boundary for a client on the author's machine — are open design
  questions, and it publishes nothing to the content face yet.
- The native Godot client is the client, and it is not in this tree yet: there is no `client/` project. The
  web editor has no OpenXR, WebXR or wire code and gains none, and `atelier-xr` stays archived
  ([PRD.md](PRD.md) §7). Shared presence is the first stage and authoring the second (§6).
- Shared presence is new work: `NetphysWire.h` carries no `avatar`/`tracked_part` classes and no MOVE yet, so
  the netphysd halo-0 relay the contract defines does not exist.
- The authority's GPU logic is new. ACCELERATOR.md's GPU printer is the only part of that path built so
  far; the GPU role in the authority datacenter is not stood up.
- The island → client loop is proven only on an unmerged branch: the feed gate passes there (pull request #8)
  and is not on `main` (§6).
- The native client uses the native QUIC path (picoquic). WebTransport remains the wire's web path, with no
  client on it at this stage. The WebSocket bridge (`layers/vsekaiCommons/game/web/ws_bridge.cpp` and the
  tidepool `app.js`) is ruled out as the base, so it is not the client this builds on.
- The FoundationDB repository is a private fork of the public `datasource-commons`. Forking keeps the
  public upstream and its conventions; it does not retract what is already public.
- Commits follow the root and fork `AGENTS.md`: author and committer
  `K. S. Ernest (iFire) Lee <fire@users.noreply.github.com>`, sentence-case imperative subjects, no
  prefixes, no AI attribution.
- This doc is a draft. Reconcile it against [design-doc-template.md](../../../design/design-doc-template.md)
  once the design settles, mapping these sections onto the template's Objective, Requirements, Detailed
  Design, and Testing sections.

## Changelog

Moved to [CHANGELOG.md](CHANGELOG.md).

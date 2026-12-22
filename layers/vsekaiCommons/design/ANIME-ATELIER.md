# Anime Atelier: the character atelier on the Commons (v1)

**Status:** Draft · **Contributors:** K. S. Ernest (iFire) Lee; V-Sekai

## 1. Overview

Anime Atelier is a three-part system for authoring 3D characters and living in one shared world with them:
a browser editor that also enters VR through WebXR, so it is the XR client too — on the Valve Steam Frame and
on desktop and standalone headsets, with no separate native build; the editor's companion — a local authoring
service on the author's own machine — that does the authoring compute; and the FoundationDB server that is the
world's authority and its one datacenter, its logic running on the CPU or the GPU by what it has. It is the
Humanoit editor's workflow, remade by Gall's law as a product on the V-Sekai Commons core.

The FoundationDB server is the one datacenter and the single source of world authority. Neither the browser
editor nor the editor's companion is FoundationDB: the editor authors in the browser and renders in the
headset through WebXR, the companion does the authoring compute on the author's machine, and both reach the
authority as clients. Only the server holds world state, and only it is a datacenter. What that datacenter
runs on is its own choice, and because a job's bytes do not depend on where it ran
([ACCELERATOR.md](ACCELERATOR.md)) a CPU-only authority and a GPU-equipped one compute the same world.

Gall's law is the reason for the remake. A complex system that works is invariably found to have evolved
from a simple system that worked; a complex system designed from scratch never works. The inherited
Humanoit fork is a large editor built outward from the tool. Anime Atelier starts instead from the
simplest thing that works — one person authoring a character and seeing it in the headset through WebXR —
and grows the editor, and then shared presence with other people, on top of that, slice by slice.

Everything here is FOSS, as all of V-Sekai's code is. It ships as private V-Sekai-fire repositories during
development (§7), so the game follows an update-release cadence ([PRD.md](PRD.md) §8), but private is the
release schedule, not a license — the code stays FOSS (MIT). "Closed," in the Commons design, is a third
thing again: it names only the *closed, complete set of primitives* the core fixes so the gate can referee
a change ([CORE.md](CORE.md)). Anime Atelier composes from that set and adds no new core primitive.

Anime Atelier is a product layer, like the build-and-share world the PRD describes ([PRD.md](PRD.md)). It
authors `avatar` content — VRM characters — and the first thing it stands up is one person authoring a
character and seeing it in the headset through WebXR; shared presence with other people, the Commons'
presence-first bar ([PRD.md](PRD.md) §2.5), is the stage it grows into next (§4, §6). The reference headset is
the Valve Steam Frame, reached through the same WebXR client.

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

Of these, the content face and the editor↔companion wire serve v0 (§4); the presence primitives — the entity
packet classes, the vis-check, and the authoritative tick — are drawn on at the later multiplayer stage (§6).

The authority wire (the entity packet), the guest ABI, and the content face are fixed in the Commons
contract. Anime Atelier changes none of them. It adds one wire of its own, and only one: the local
contract between the browser editor and its companion (§5).

## 3. The three parts

The system is three parts in one repository (§7). The nixiefx editor — which is also the WebXR client —
and its companion are the authoring side on the author's machine and share the `editor/` directory; the
FoundationDB server is the rest of the tree.

### 3.1 The nixiefx editor and WebXR client (part 1)

The front end is a browser Three.js editor built on the Nixie widget set that already lives in the
Humanoit tree (`src/app/nixie/`: brand, color, navigation, panels, picker, project-bar). It is reused, not
reinvented. The pattern is nixiefx's (nixiefx.com): zero-install, no account, a Chromium File System
Access API app whose projects stay in a folder on the author's own computer, with LLM skills shipped for
coding agents. It authors VRM `avatar` content, talking to its companion (§5). It authors; it
never decides world state.

The same browser app is the XR client: it enters VR through WebXR — on the Steam Frame and on desktop and
standalone headsets alike — and renders the character in the headset, so there is no separate native build.
This is the role the retired Godot OpenXR app held; WebXR in the editor supersedes it, and its overlay
`atelier-xr` is archived ([PRD.md](PRD.md) §7, "The client path").

### 3.2 The editor's companion (part 2)

The editor's companion is a local authoring service on the author's own machine — the editor's dedicated
back end, not a FoundationDB node and not a datacenter. It does the authoring compute: the cloth, hair, and
bake solvers the browser cannot run. It is the Humanoit Companion — a loopback HTTP server with an exact-path
allowlist and a pairing step (§5) — and it keeps its working state on the drive. It belongs to the editor and
serves only it; it holds no world state, and it reaches the FoundationDB authority as a client, the way any
client does. Only editors have a companion: a player in the headset is a plain client (§3.1), and the
authority server has none — its GPU compute is its own logic (§3.3), not a companion.

The companion reaches the authority as an ordinary client, not as a peer datacenter: the authority decides
world state, and the companion only authors content into it. How the companion pairs with the editor and
authenticates to the authority as a client is an open design question (§8).

### 3.3 The FoundationDB server (part 3)

The Commons authority and the world's only datacenter: `atelier-commons` / netphysd — one persistent,
single-shard world, islands under leases, and the entity-packet relay in halo 0 (`fdbserver/netphys/`). It
runs the game loop: a tick integrates each player's MOVE, steps each island's guest, and commits changed owned
state under the island's lease. The editor (including its WebXR mode) and its companion both reach it as
clients.

The server has no companion. Its GPU work is simply its own logic, run on whatever the datacenter has: a guest
run is cut at its ECALLs into Flow jobs, latency-bound work stays on the CPU and throughput-bound work goes to
the GPUs ([ACCELERATOR.md](ACCELERATOR.md)), and because RISC-V integer arithmetic and a race-free kernel mean
the same thing in any lane order, a job's bytes do not depend on where it ran. A CPU-only authority and a
GPU-equipped one compute the same world.

This server is the only FoundationDB deployment in the system and the only thing that holds world state. The
editor's companion (§3.2) is a local authoring service and the editor (§3.1) is a client; neither is a
datacenter.

### A note on the nix shell

The reproducible nix devShell is the build and run gate, and the on-drive home that replaces Humanoit's
`~/Humanoit`, so the drive can detach and resume on another computer with nothing the work needs left in
`/home`. It underlies all three parts; it is not itself a runtime part.

## 4. The v0 bar: author a character, see it in the headset

The first working system is one person's thread through all three parts, with no second person yet.

- **Author and bake.** A character is authored in the nixiefx editor and handed to the editor's companion,
  which runs the cloth, hair, and bake solvers the browser cannot (§5) and publishes the result as an
  `avatar` artifact on the FoundationDB content face (VRM, OCI/ORAS over casync, [PROTOCOL.md](PROTOCOL.md)).
  Saving is publishing; there is no separate export.
- **See it in the headset.** The same browser app enters VR through WebXR and renders the authored `avatar`
  in the headset — desktop and standalone first, the Steam Frame the same way. One person, their own
  character, in XR.
- **The three-part thread.** Editor authors → companion bakes → content face holds the `avatar` → the
  editor's WebXR client loads and renders it, while the authority holds the content and runs its GPU compute
  as its own logic ([ACCELERATOR.md](ACCELERATOR.md)). That is v0.

Shared presence — the authoritative game loop, the netphysd halo-0 relay, and two people seeing each other —
is the next stage (§6), not v0. It is the Commons' presence-first bar ([PRD.md](PRD.md) §2.5, §6), which
Anime Atelier adopts once the single-user thread stands; multiplayer is integrated in a later stage.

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
file or network surface by accident. The editor's WebXR client needs no such surface: it reaches the world
over the fixed Commons WebTransport wire (at the multiplayer stage, §6).

## 6. Burn-down (Gall's-law order, single-user thread first)

Each slice names its gate and a planted control that must fail in the same run. A slice is done when it
passes the gate, not when it compiles.

**v0 — one person, their own character, in XR.**

- [ ] **Slice 0 — author and publish.** A character authored in the nixiefx editor is handed to the editor's
  companion, which bakes it (cloth, hair, bake) and publishes it as an `avatar` artifact on the FoundationDB
  content face (VRM, OCI/ORAS over casync). Gate: the published artifact round-trips — baked, published, and
  fetched back by digest. Control: a tampered chunk fails the casync (SHA-512/256) verify.
- [ ] **Slice 1 — see it in the headset.** The editor enters VR through WebXR (desktop and standalone first,
  then the Steam Frame) and renders the authored `avatar`. Gate: a person in the headset sees their own
  character, head and hands tracked. Control: WebXR unavailable (no device or refused) — the editor stays in
  its flat view and says so, rather than presenting an empty headset session.

**Later stage — shared presence (multiplayer).** Anime Atelier adopts the Commons presence-first bar
([PRD.md](PRD.md) §2.5, §6) once the single-user thread stands.

- [ ] **Prove the island → client loop.** Run the WebTransport feed gate end to end
  (`fdbserver/netphys/run_feed_gate.sh`). It is written but has never run through: it stands up a single-node
  fork cluster, a seeded island, netphysd on the edge, and a client, and asserts the EntityPacket STATE feed
  reaches the client and a GRAB commits. Gate: the granted client sees its feed and commits; the control, an
  ungranted player, commits nothing and fails. Every presence slice stands on this.
- [ ] **netphysd relays presence.** This is the `atelier-commons` change minimum presence needs, and it does
  not exist yet: `NetphysWire.h` carries only `CLASS_PROP` (4) and `CLASS_COMMAND` (128), not the
  `avatar`/`tracked_part` classes the contract defines. Add them and the halo-0 relay — no commit per tick,
  resting place at the silent-island rate. Gate: the vis-check differential matches the reference oracle
  (50 m enter, 52 m leave, under-layer peers included) and the workload is BUGGIFY-green (two same-seed runs
  print a bit-identical `Unseed`, fork-free, no `SevError`); a planted miss is caught.
- [ ] **Two people in halo 0, in XR.** The editor's WebXR client joins the authoritative island tick over
  WebTransport: it sends MOVE (a direction, never a position), the authority integrates under the tick and
  clamps to `V_MAX`, and the client draws two avatars moving in halo 0, a headless bot as the peer. Gate: the
  play-through walks, sees the peer move, and reads the nameplate once. Controls: the relay stopped — the
  client shows the lost-connection state, not a frozen ghost; and a client-sent position (a teleport) — the
  authority refuses it.
- [ ] **Then:** stand up the authority's GPU logic (the ACCELERATOR.md GPU path); settle how the editor's
  companion pairs with the editor and authenticates to the authority as a client (§8); then the full presence
  gate ([PRD.md](PRD.md) §6, eight seeds a level, planted defects found, the Frame with a person in it as the
  last lane); then grow the Humanoit editor — face, hair, cloth — as producers of `avatar` content that commit
  through SCULPT and save and share as OCI/casync artifacts.

## 7. The repositories (private overlays, FOSS)

Three parts, one repository, `atelier-commons`. The nixiefx editor — the WebXR client too — and its companion
are the one authoring side on the author's machine, and they are carried in `editor/` as a project of their
own, built by the same nix flake on a nixpkgs pin of its own. The rest of the tree is a *pinned-upstream overlay* — a nix flake that fetches a
pinned upstream base and carries only additive deltas, the way `datasource-commons` already overlays Apple
FoundationDB. Where each part is:

| Where             | Parts it carries                                             | Pinned upstream it overlays                             |
| ----------------- | ------------------------------------------------------------ | ------------------------------------------------------- |
| `editor/`         | parts 1 and 2 — the nixiefx editor (and its WebXR client) and its companion | the Humanoit / nixiefx editor and the Nixie widgets     |
| the rest of the tree | part 3 — the FoundationDB authority server (its logic on CPU or GPU) | a **private fork** of `datasource-commons` (which overlays Apple FDB 8.0) |

The editor's former repository, `atelier-editor`, is archived: `editor/` is its `main` at `eac1ac4`, and its
earlier history stays there. The retired Godot OpenXR app's repository, `atelier-xr`, is archived too; WebXR in
the editor supersedes it. `atelier-commons` is a private fork of the public `datasource-commons`; GitHub
would name the fork after its upstream, so it is renamed to read as the game's repository, not another copy of
the public fork.

Both are **MIT (FOSS)** and **private during development**. Private is the game-publishing cadence
([PRD.md](PRD.md) §8: serialized update-release drops), not a license or an openness claim — the code
stays FOSS, and "closed" still names only the Commons primitive set. The FoundationDB repository is a
private *fork* of the public `datasource-commons`, not a privacy change to it, so the public Apache-2.0
upstream and its conventions are left intact. Every component carried into a repository clears a license
audit first (no license-damages exposure across any component), and all state lives on the drive, never
only in `/home`.

## 8. Honest scope and constraints

- The drive travels. Nothing the work needs lives only off `/mnt/fire`, and the editor's companion keeps no
  `~/Humanoit` home.
- The editor's companion is a design intent, not a built thing. How it pairs with the editor and
  authenticates to the authority as a client — and the trust boundary for a client on the author's machine —
  are open design questions.
- The Godot OpenXR app is retired: XR ships through the editor's WebXR client, and the overlay `atelier-xr`
  is archived ([PRD.md](PRD.md) §7). v0 is one person authoring a character and seeing it in the headset;
  shared presence (multiplayer) is deferred to a later stage (§6).
- Shared presence is the later multiplayer stage (§6), not v0, and is new work: `NetphysWire.h` carries no
  `avatar`/`tracked_part` classes yet, so the netphysd halo-0 relay the contract defines does not exist.
- The authority's GPU logic is new. ACCELERATOR.md's GPU printer is the only part of that path built so
  far; the GPU role in the authority datacenter is not stood up.
- The island → client WebTransport loop is unproven; it is the first slice of the later multiplayer stage
  (§6), run through the feed gate.
- The transport is WebTransport only. The WebSocket bridge (`layers/vsekaiCommons/game/web/ws_bridge.cpp`
  and the tidepool `app.js`) is ruled out as the base, so it is not the client this builds on.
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

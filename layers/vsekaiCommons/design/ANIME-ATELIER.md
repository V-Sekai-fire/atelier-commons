# Anime Atelier: the character atelier on the Commons (v1)

**Status:** Draft · **Contributors:** K. S. Ernest (iFire) Lee; V-Sekai

## 1. Overview

Anime Atelier is a four-part system for authoring 3D characters and living in one shared world with them:
a browser editor; the editor's companion — a full FoundationDB datacenter on the author's own machine — that
does the authoring compute; the FoundationDB server that is the world's authority, its logic running on the
CPU or the GPU by what the datacenter has; and a Godot OpenXR app for the headset. It is the Humanoit editor's
workflow, remade by Gall's law as a product on the V-Sekai Commons core.

The FoundationDB authority is the single source of authoritative world state, but it is no longer the system's
only datacenter: the editor's companion is itself a full FoundationDB datacenter, on the author's machine. The
browser editor and the Godot app are not FoundationDB — the editor authors in the browser, the app renders in
the headset, and both reach the authority as clients — but the companion is a FoundationDB datacenter in its
own right. A datacenter runs its logic on whatever hardware it has, CPU or GPU, and because a job's bytes do
not depend on where it ran ([ACCELERATOR.md](ACCELERATOR.md)), datacenters of unlike hardware agree on the
result. Only the authority holds the authoritative world state; how an editor datacenter federates with it —
its replication role and what it is trusted to hold — is an open question (§8).

Gall's law is the reason for the remake. A complex system that works is invariably found to have evolved
from a simple system that worked; a complex system designed from scratch never works. The inherited
Humanoit fork is a large editor built outward from the tool. Anime Atelier starts instead from the
simplest thing that works in the Commons — two people moving and seeing each other in one world — and
grows the editor on top of that, slice by slice.

Everything here is FOSS, as all of V-Sekai's code is. It ships as private V-Sekai-fire repositories during
development (§7), so the game follows an update-release cadence ([PRD.md](PRD.md) §8), but private is the
release schedule, not a license — the code stays FOSS (MIT). "Closed," in the Commons design, is a third
thing again: it names only the *closed, complete set of primitives* the core fixes so the gate can referee
a change ([CORE.md](CORE.md)). Anime Atelier composes from that set and adds no new core primitive.

Anime Atelier is a product layer, like the build-and-share world the PRD describes ([PRD.md](PRD.md)). It
authors `avatar` content — VRM characters — and the first thing it stands up is the player's own presence.
The reference headset is the Valve Steam Frame, and presence comes first ([PRD.md](PRD.md) §2.5).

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

The authority wire (the entity packet), the guest ABI, and the content face are fixed in the Commons
contract. Anime Atelier changes none of them. It adds one wire of its own, and only one: the local
contract between the browser editor and its companion (§5).

## 3. The four parts

The system is four parts across three repositories (§7). The nixiefx editor and its companion are the
authoring side on the player's machine and share a repository; the FoundationDB server and the Godot app
are the other two.

### 3.1 The nixiefx editor (part 1)

The front end is a browser Three.js editor built on the Nixie widget set that already lives in the
Humanoit tree (`src/app/nixie/`: brand, color, navigation, panels, picker, project-bar). It is reused, not
reinvented. The pattern is nixiefx's (nixiefx.com): zero-install, no account, a Chromium File System
Access API app whose projects stay in a folder on the author's own computer, with LLM skills shipped for
coding agents. It authors VRM `avatar` content, talking to its companion (§5). It authors; it
never decides world state.

### 3.2 The editor's companion (part 2)

The editor's companion is a full FoundationDB datacenter on the author's own machine — the editor's dedicated
back end and a FoundationDB datacenter in its own right. It does the authoring compute: the cloth, hair, and
bake solvers the browser cannot run, its logic running on the CPU or the GPU by what the machine has. It is
the Humanoit Companion grown into a datacenter — a loopback HTTP surface with an exact-path allowlist and a
pairing step (§5) over the local FoundationDB — and it keeps its state on the drive. It belongs to the editor
and serves only it. Only editors have a companion: a player is a plain client (§3.4), and the authority server
has no companion — it has logic that runs on the CPU or the GPU (§3.3).

Making the companion a datacenter rather than an untrusted client is the design change this version records.
What an editor datacenter is trusted to hold and commit, its replication role in the Commons cluster, and how
a transient author machine joins and leaves a multi-datacenter FoundationDB deployment are the open questions
it raises (§8). The authority stays the single source of authoritative world state.

### 3.3 The FoundationDB server (part 3)

The Commons authority: `datasource-commons` / netphysd — one persistent, single-shard world, islands under
leases, and the entity-packet relay in halo 0 (`fdbserver/netphys/`). It runs the game loop: a tick
integrates each player's MOVE, steps each island's guest, and commits changed owned state under the island's
lease. The Godot app reaches it as a client; the editor's companion is a peer datacenter (§3.2).

The server has no companion. Its GPU work is simply its own logic, run on whatever the datacenter has: a guest
run is cut at its ECALLs into Flow jobs, latency-bound work stays on the CPU and throughput-bound work goes to
the GPUs ([ACCELERATOR.md](ACCELERATOR.md)), and because RISC-V integer arithmetic and a race-free kernel mean
the same thing in any lane order, a job's bytes do not depend on where it ran. A CPU-only authority and a
GPU-equipped one compute the same world.

The authority is the single source of authoritative world state. It is no longer the system's only
FoundationDB datacenter, though: the editor's companion (§3.2) is a datacenter too. The browser editor and the
Godot app are not FoundationDB.

### 3.4 The Godot OpenXR app for the Steam Frame (part 4)

The in-world runtime client. The Steam Frame is a slow XR device (aarch64, OpenXR, the Mobile renderer;
[PRD.md](PRD.md) §7), so the client is deliberately thin: it renders the world and tracks head, hands, and
hips, and offloads compute to the server. The same Godot codebase runs desktop OpenXR. It reaches
FoundationDB Commons directly over native WebTransport. The work already lives on the drive at
`5-repository/godot-4-8-stable` and `5-repository/hidama-cube-sandbox` (the toon shader, the XR rig, and
the WebGL2 export).

### A note on the nix shell

The reproducible nix devShell is the build and run gate, and the on-drive home that replaces Humanoit's
`~/Humanoit`, so the drive can detach and resume on another computer with nothing the work needs left in
`/home`. It underlies all four parts; it is not itself a runtime part.

## 4. Minimum presence + the game loop (the v0 bar)

The first working system is two things at once, the thinnest thread that still touches all four parts.

- **The game loop.** The authoritative island tick runs over WebTransport. A player sends a MOVE
  **direction**, never a position; the authority integrates it under the tick and clamps it to `V_MAX`
  (= 500000 µm/tick, [PROTOCOL.md](PROTOCOL.md)); each island steps and commits under its lease, and the
  next island ticks ([LOCKSTEP.md](LOCKSTEP.md)). This is the islands-over-WebTransport loop, not the
  WebSocket bridge.
- **Presence rides the loop.** Each player is an `avatar` with `tracked_part` head, hands, and hips relayed
  in halo 0 at full rate. A nameplate sends once, on entry. There is no commit per tick; only an avatar's
  resting place commits, through FoundationDB's own roles, at the silent-island rate ([PRD.md](PRD.md) §2.5).
- **The four-part thread.** A character is authored in the nixiefx editor and baked by the editor's companion
  datacenter → published as an `avatar` artifact on the FoundationDB content face → two people, both moving
  under MOVE, see each other in halo 0, rendered by the Godot OpenXR app, while the authority runs the
  server-side GPU compute as its own logic. That is v0.

The full presence gate ([PRD.md](PRD.md) §6) — eight seeds a level, planted defects that must be found, the
Frame with a person in it as the last lane — is what v0 grows into. v0 is the thread, not the gate.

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
file or network surface by accident. The Godot app needs no such surface: it reaches the world over the
fixed Commons WebTransport wire.

## 6. Burn-down (Gall's-law order, thinnest four-part thread first)

Each slice names its gate and a planted control that must fail in the same run. A slice is done when it
passes the gate, not when it compiles.

- [ ] **Slice 0 — prove the island → client loop.** Run the WebTransport feed gate end to end
  (`fdbserver/netphys/run_feed_gate.sh`). It is written but has never run through: it stands up a
  single-node fork cluster, a seeded island, netphysd on the edge, and a client, and asserts the
  EntityPacket STATE feed reaches the client and a GRAB commits. Gate: the granted client sees its feed and
  commits; the control, an ungranted player, commits nothing and fails. Every presence slice stands on this.
- [ ] **Slice 1 — netphysd relays presence.** This is the datasource-commons change minimum presence
  needs, and it does not exist yet: `NetphysWire.h` carries only `CLASS_PROP` (4) and `CLASS_COMMAND`
  (128), not the `avatar`/`tracked_part` classes the contract defines. Add them and the halo-0 relay — no
  commit per tick, resting place at the silent-island rate. Gate: the vis-check differential matches the
  reference oracle (50 m enter, 52 m leave, under-layer peers included) and the workload is BUGGIFY-green
  (two same-seed runs print a bit-identical `Unseed`, fork-free, no `SevError`); a planted miss is caught.
- [ ] **Slice 2 — the Godot app draws presence in the live loop.** The Godot OpenXR app (desktop OpenXR
  first) joins the authoritative island tick over WebTransport: it sends MOVE, the authority integrates
  under the tick and clamps to `V_MAX`, and the app draws two avatars moving in halo 0, a headless bot as
  the peer. Gate: the play-through walks, sees the peer move, and reads the nameplate once. Controls: the
  relay stopped — the app shows the lost-connection state, not a frozen ghost; and a client-sent position
  (a teleport) — the authority refuses it.
- [ ] **Slice 3 — close the four-part thread.** The editor's companion bakes a character authored in the
  nixiefx editor → the `avatar` VRM lands on the content face → the Godot app loads it as the presence
  body. All four parts in one thread (the authority's GPU logic may run on the CPU here). This is the
  v0 bar met.
- [ ] **Slice 4 and after (post-v0).** Stand up the authority's GPU logic (the ACCELERATOR.md GPU path);
  settle how the editor's companion datacenter federates with the authority and what it is trusted to hold
  and commit (§8); then the physical Steam Frame; then the full presence gate ([PRD.md](PRD.md) §6); then grow the
  Humanoit editor — face, hair, cloth — as producers of `avatar` content that commit through SCULPT and save
  and share as OCI/casync artifacts. The editor features are use cases on the running presence slice, not the
  foundation under it.

## 7. The repositories (private overlays, FOSS)

Four parts, three repositories, because the nixiefx editor and its companion are the one authoring side on
the player's machine. Each repository is a *pinned-upstream overlay* — a nix flake that fetches a pinned
upstream base and carries only additive deltas, the way `datasource-commons` already overlays Apple
FoundationDB. The three private repositories:

| Repository              | Parts it carries                                             | Pinned upstream it overlays                             |
| ----------------------- | ------------------------------------------------------------ | ------------------------------------------------------- |
| `anime-atelier-editor`  | parts 1 and 2 — the nixiefx editor and its companion (a FoundationDB datacenter on the author's machine) | the Humanoit / nixiefx editor and the Nixie widgets, over the `datasource-commons` FDB fork |
| `anime-atelier-commons` | part 3 — the FoundationDB authority server (its logic on CPU or GPU) | a **private fork** of `datasource-commons` (which overlays Apple FDB 8.0) |
| `anime-atelier-xr`      | part 4 — the Godot OpenXR app                                | a pinned `godot-4-8-stable` and `hidama-cube-sandbox`   |

`anime-atelier-commons` is a private fork of the public `datasource-commons`; GitHub would name the fork
after its upstream, so it is renamed to read as the game's repository, not another copy of the public fork.

All three are **MIT (FOSS)** and **private during development**. Private is the game-publishing cadence
([PRD.md](PRD.md) §8: serialized update-release drops), not a license or an openness claim — the code
stays FOSS, and "closed" still names only the Commons primitive set. The FoundationDB repository is a
private *fork* of the public `datasource-commons`, not a privacy change to it, so the public Apache-2.0
upstream and its conventions are left intact. Every component carried into a repository clears a license
audit first (no license-damages exposure across any component), and all state lives on the drive, never
only in `/home`.

## 8. Honest scope and constraints

- The drive travels. Nothing the work needs lives only off `/mnt/fire`, and the editor's companion keeps no
  `~/Humanoit` home.
- The editor's companion is a design intent, not a built thing. As of this version it is a full FoundationDB
  datacenter, not an untrusted client; what it is trusted to hold and commit, its replication role in the
  Commons cluster, how a transient author machine joins and leaves a multi-datacenter deployment, and whether
  the editor repository must therefore carry the FoundationDB fork alongside the editor are the open questions
  this change raises.
- Presence in netphysd is new work (Slice 1), not something the tree already does. The contract defines the
  `avatar` and `tracked_part` classes; the netphysd relay does not yet carry them.
- The authority's GPU logic is new. ACCELERATOR.md's GPU printer is the only part of that path built so
  far; the GPU role in the authority datacenter is not stood up.
- The island → client WebTransport loop is unproven until Slice 0 runs the feed gate through.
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

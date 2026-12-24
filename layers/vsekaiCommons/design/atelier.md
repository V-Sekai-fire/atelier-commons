# Atelier

This page covers Atelier, the character atelier on the Commons: its three parts, its first bar, the one local
wire it adds, and where each part lives. Read [CORE.md](CORE.md) first, then [client](client.md).

> Partly built. The web editor and its companion are in `editor/` and author characters. The client is in
> `client/`. The authority is the rest of the tree. No character is published to the content face or worn in
> the world yet.

## What it is

Atelier is a system of three parts for authoring 3D characters and living in one shared world with them:

- The native Godot client joins the world flat or in a headset through OpenXR, the Steam Frame first. Over time
  it takes over authoring.
- The web editor and its companion are a browser editor and a local authoring service on the author's own
  machine. They author characters today and are being replaced.
- The FoundationDB server is the world's authority and its one datacenter. Its logic runs on the CPU or the GPU,
  by what it has.

It's the workflow of the Humanoit editor, remade by Gall's law as a product on the Commons core. A complex
system that works is invariably found to have evolved from a simple system that worked, and a complex system
designed from scratch never works. The inherited editor is a large tool built outward from the tool. Atelier
starts from the simplest thing that works, which is two people who see each other move in one shared world, and
grows authoring and then the rest on top of that, slice by slice.

Atelier is a product layer, like the build-and-share world. It authors `avatar` content, which is VRM
characters, and it adds no core primitive. "Closed", in this design, names only the closed, complete set of
primitives that the core fixes so that a gate can judge a change. It isn't a license and it isn't secrecy: all
of the code is free and open-source software, kept private during development because releases follow a
cadence. See [sustainability](sustainability.md).

## What it uses from the Commons

- The one shared world and the six verbs. See [verbs](verbs.md).
- The entity packet and its classes: a player is an `avatar` with `tracked_part` entities, and a presence
  that isn't a player is a `persona`. Atelier defines no class. See [entity packet](entity_packet.md).
- The vis-check, which is halo 0. See [presence](presence.md).
- The tick and the authority. The clients draw, and the authority decides. See [tick](tick.md).
- The content face. A character is an `avatar` artifact. Saving a character is publishing that artifact, so
  there's no separate export. The companion's publishing step records it in the registry and derives the
  delivery objects. The editor in the browser only fetches delivery objects. See
  [content format](content_format.md) and [storage](storage.md).

The presence primitives are drawn on first. The content face and the wire between the editor and its companion
serve authoring, which comes after.

## The three parts

### The native Godot client

The world client is in `client/`. See [client](client.md). The earlier OpenXR application had a repository of
its own, which is archived, and its role is in this client.

### The web editor and its companion

- The editor is a Three.js editor in the browser, built on a widget set that the inherited editor already had.
  It needs no install and no account, and its projects stay in a folder on the author's own computer. It ships
  skills for coding agents.
- It authors VRM `avatar` content. It never joins the world and never decides world state. It has no OpenXR,
  no WebXR, and no wire code, and it gains none.
- It's the path being replaced. It's kept working while authoring moves into the native client, and it gains
  no client role.
- The companion is a local authoring service on the author's own machine. It's the editor's back end, not a
  FoundationDB node and not a datacenter. It does the authoring compute that a browser can't: the cloth, hair,
  and bake solvers.
- The companion is a loopback HTTP server with an exact-path allowlist and a pairing step. It keeps its working
  state on the author's drive, holds no world state, and reaches the authority as a client.
- Only the web editor has a companion. A player in a headset is a plain client, and the authority has none.

### The FoundationDB server

- It's the Commons authority and the world's only datacenter: one persistent world with no shards, islands
  under leases, and the relay of entity packets in halo 0 (`fdbserver/netphys/`).
- It runs [the game loop](CORE.md#the-game-loop). The client, the editor, and the companion all reach it as
  clients. Only the server holds world state.
- Its GPU work is its own logic, run on whatever the datacenter has. A guest run is cut at its ECALLs into
  jobs, and a job's bytes don't depend on where it ran, so an authority with only CPUs and one with GPUs compute
  the same world. See [`guests/microcKernel/ACCELERATOR.md`](../../../guests/microcKernel/ACCELERATOR.md).
  The GPU role isn't stood up in the authority.

The reproducible nix shell is the build and run gate under all three parts. It isn't a part that runs.

## The first bar: two people in one world

The first working system is two players on the authoritative tick, each seeing the other move.

- Players on the tick. The authority integrates each player's `MOVE` and relays each player's `avatar` and
  `tracked_part` entities to the players in halo 0, with no commit for each tick. Only a resting place commits.
- Bots first. A bot is a player, so bots carry the gates before any person does.
- Then the native client: flat, then through OpenXR, then on the Steam Frame with a person in it.

Authoring is the next stage, not the first: a character authored in the web editor, baked by its companion,
published as an `avatar` artifact, and worn in the world.

Today the bar isn't reached: no player is on the tick, and a person's head and hands are three held cubes. The
steps are rows of [the plan](CORE.md#the-plan): `players_on_tick`, `body_on_tick`, `presence_gate`,
`character_publish`, and `character_wear`. The plan's table replaced this page's own burn-down. Its first two
items, the feed and visibility gates and a halo 0 for each session, have landed as steps 1 and 2.

## The wire between the editor and its companion

The Commons wire is fixed, and the clients speak it unchanged. Atelier adds exactly one wire of its own: the
local loopback contract between the editor and its companion. The companion checks the exact origin and
answers only on the private network, so the browser can hand it the work it can't run itself.

| Path group | Purpose                                                                 |
| ---------- | ----------------------------------------------------------------------- |
| pairing    | Approve a browser origin and open a session: trust local to the drive   |
| status     | What the companion offers right now: the tools and solvers present      |
| session    | Open and close a working session against state on the drive             |
| content    | Import and export a VRM `avatar` artifact to and from the content face  |
| jobs       | Hand the companion a bake or solve job: cloth, hair, bake               |

The exact-path allowlist is a security boundary. As the inherited server puts it: "Exact paths only. Never
expose a new local middleware or file API by accident." It isn't a closed set in the core's sense. A fork may
add a path. What the allowlist guarantees is that the companion never grows a local file or network surface by
accident. The native client needs no such surface.

The companion is built (`editor/companion/`) and pairs with the editor. It publishes nothing to the content
face yet. How it authenticates to the authority as a client, and the trust boundary for a client on the
author's machine, are open.

## Where each part lives

Three parts are in one repository.

| Where                | What it carries                                           | License                    |
| -------------------- | --------------------------------------------------------- | -------------------------- |
| `client/`            | The native Godot client, flat and OpenXR                  | MIT                        |
| `editor/`            | The web editor and its companion, which are being replaced | MIT                        |
| The rest of the tree | The FoundationDB authority, its logic on CPU or GPU       | Apache-2.0, as upstream is |

- The editor's former repository is archived. `editor/` is its `main`, and its earlier history stays there.
- Each part carries its own license notice. Private is the cadence of publishing, not a license and not a
  claim about openness.
- Every component brought into the tree clears a license audit first.

## What comes after

Stand up the authority's GPU logic. Settle how the companion authenticates to the authority. Then move
authoring into the native client, as face, hair, and cloth that produce `avatar` content, commit through
SCULPT, and are saved and shared as content artifacts. Retire the web editor once the native client covers
what it does.

A character creator over a parametric body, and the stages of a garment, exist as prior art. See
[the parametric body](prior_art_physics.md#the-parametric-body) and
[cloth and garments](prior_art_physics.md#cloth-and-garments).

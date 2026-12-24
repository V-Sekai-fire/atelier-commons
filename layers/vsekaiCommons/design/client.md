# Client

This page covers the world client: what it is, how a person gets in, and the look it draws. Read
[wire transport](transport.md) first, then [avatars and props](avatars_and_props.md).

> Partly built. The client is in `client/`: it runs flat against a live authority and in OpenXR through a
> stand-in runtime, and it draws the cube sandbox. The look, the avatars, and building by hand are decided, not
> yet built. See [What exists today](#what-exists-today).

## The native Godot client is the client

- It's a Godot export, built from the project in `client/`. It connects, joins the world, and draws what the
  authority sends. It never decides world state.
- It's flat first, with a VR mode. The free flat build is the front door and needs no headset. The same build
  enters a high-fidelity VR mode through OpenXR, on desktop headsets and on standalone ones. The Steam Frame is
  the first headset.
- The VR mode carries what only works in VR: building with your hands. It's never a worse flat game, and it's
  never the gate on access.
- It's one codebase across flat and XR. Both share the authority and the wire, and what the client draws comes
  from them alone.
- It fetches content as delivery objects, by a plain HTTPS GET, and checks each against its address. It never
  speaks to a registry. See [storage](storage.md).
- There's no web client at this stage. The earlier reference client for the web isn't the base. The web editor
  in `editor/` authors characters, is being replaced by authoring in this client, and never joins the world.
  See [atelier](atelier.md).

## The approach

The draw is simple: you build in one shared, persistent world that isn't split into copies, with your hands.
Two kinds of product do well in this space: platforms with broad reach, and works of distinctive craft. The
Commons combines distinctive craft with reach that has no friction:

- Free access without friction. The flat mode is the front door, so the draw is reachable without a headset.
- A distinctive look that survives the front door, scaled for each platform.
- A VR mode for what is intrinsic to VR.

## The look

> Decided, not yet built. The client draws cubes today, with none of this.

- Avatars are VRM files that people upload. Their MToon materials are the baseline.
- They're drawn through a cel shader that can do PBR lighting, lit by a volumetric solution for global
  illumination.
- Shaders and performance come in tiers for each platform. The desktop and VR tier is the native Forward+
  renderer on Vulkan.
- Colors are validated in OKLab by a checker that runs, not by eye.
- The client draws the world and the interface for building. The authority sends the shared state.

## Building by hand

> Decided, not yet built.

A person builds with the meshing pen: a tool in the hand that places and shapes a term of the geometric IR. In
a headset, a piece lands within reach of the pen or the arm. In the flat client, it lands along a cursor ray.
The pen emits the geometric IR directly. See [the build loop](build_and_party.md#the-build-loop) and
[the geometric IR](geometric_ir.md).

## What exists today

- The project is the cube sandbox, brought in from `V-Sekai-fire/hidama-cube-sandbox` under its MIT license.
  Its own page is [`client/README.md`](../../../client/README.md).
- It runs on an engine build with WebTransport over picoquic, OpenXR, and glTF. That build is an editor binary.
  The export template of the same release has no OpenXR and no glTF, so an exported build is flat only today.
  The engine pinned at `.#godot-engine-source` is a different one, and the client doesn't build on it.
- It runs flat against a live authority with a bot: it grabs a cube, carries it, and sees the bot's cube move.
- It runs in OpenXR through a stand-in runtime, with a scripted head and hands. A tracked person is three held
  cubes, which is temporary. A person in a real headset hasn't tried it.
- When OpenXR can't start, the client stays flat and logs it. When the authority can't be reached, its banner
  says so.
- Pointing is a plain cone pick. A pose-source layer lets every check run with no OpenXR.
- There's no VRM on `main`, no shader of the look, no meshing pen, no `MOVE`, and no sign-in.

The tasks are in [the plan](CORE.md#the-plan): `client_flat`, `headset_bot`, `pointing`, `vrm_local`, and
`engine_build`.

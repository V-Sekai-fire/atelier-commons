# Client

This page covers the world client: what it is, how a person gets in, and the look it draws. Read
[wire transport](transport.md) first, then [avatars and props](avatars_and_props.md).

> Partly built. The client is in `client/`: it runs flat against a live authority and in OpenXR through a
> stand-in runtime, and it draws the cube sandbox, the wearer's own avatar, and the people an authority sends. The look and building by
> hand are decided, not yet built. See [What exists today](#what-exists-today).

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
- It fetches content from object storage, by a plain HTTPS GET, and checks each object against its address. See [storage](storage.md).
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

## The frame rate

> Decided, not yet reached. Nothing has been measured in a real headset.

The goal is 144 frames a second, which leaves 6.9 ms for a frame. It isn't 90. The authority's tick stays at
32 a second, and the client draws [between the ticks](moving.md#how-others-are-drawn).

## How people move

> Decided, not yet built. See [legs](where_the_work_stands.md#legs).

- **No blending between clips.** When another recorded walk fits better, it takes over at once. There's no cross-fade
  and no inertialization, so no pose is drawn that nobody ever recorded. The clip is chosen so that the change is
  small, and a foot that stands stays where it is.
- **A hand that nobody tracks swings by the feet,** ahead with the other side's foot. It isn't taken from the clip,
  because there it jumps at every change.
- A tracked head or hand is always where the person has it.
- The avatar stays stylized. When the data is unsure, motion is calm and simple.

Whether the rule also forbids three short easings of foot and pelvis is
[an open question](where_the_work_stands.md#the-easing-of-foot-and-pelvis).

## Building by hand

> Decided, not yet built.

A person builds with the meshing pen: a tool in the hand that places and shapes a term of the geometric IR. In
a headset, a piece lands within reach of the pen or the arm. In the flat client, it lands along a cursor ray.
The pen emits the geometric IR directly. See [the build loop](build_and_party.md#the-build-loop) and
[the geometric IR](geometric_ir.md).

## What exists today

- The project is the cube sandbox, brought in from `V-Sekai-fire/hidama-cube-sandbox` under its MIT license.
  Its own page is [`client/README.md`](../../../client/README.md).
- It runs on an engine build with WebTransport over picoquic, OpenXR, glTF, speech, the lasso, order-independent
  transparency, and tapered capsule shapes. That build is a Windows editor binary, published on a release and
  pinned by hash. It has no export template. The one of an earlier release has no OpenXR and no glTF, so an
  exported build is flat only today. The engine pinned at `.#godot-engine-source` is a different one, and the client doesn't build on it.
- It runs flat against a live authority with a bot: it grabs a cube, carries it, and sees the bot's cube move.
- It runs in OpenXR through a stand-in runtime, with a scripted head and hands. A tracked person is three held
  cubes, which is temporary. A person in a real headset hasn't tried it.
- When OpenXR can't start, the client stays flat and logs it. When the authority can't be reached, its banner
  says so.
- Pointing is a plain cone pick. A pose-source layer lets every check run with no OpenXR. The lasso exists
  once, in the engine. Its port to script was removed and isn't to come back.
- A VRM avatar loads on `main`. It's sized to the person, its head turns with tracking, its arms are solved by
  a two-bone solver, and springs are added to its hair, ears, tail, and skirt at load. The wearer's own head is
  hidden from the wearer's eyes. Capsule colliders on the head and arms are made at load. See [the avatar and its arms](innovations_client_and_editor.md#the-avatar-and-its-arms),
  [spring bones](innovations_client_and_editor.md#spring-bones-added-at-load), and [head hiding](innovations_client_and_editor.md#hiding-the-wearers-own-head).
- Other participants are drawn through an interpolation buffer. Past the newest sample they're
  dead-reckoned by a port of the authority's predictor. See
  [Motion and actions](tick.md#motion-and-actions).
- The client sends [`MOVE`](commands.md#move) and its tracked parts, and draws every person whom an authority sends as
  a VRM body, with the head and hands from the packets, the arms solved, the springs stepped locally, and the feet
  kept on the floor. The drawing is measured against a scripted relay, and `gates/island_edge.sh` has two clients with
  no window see each other through the recruited role. With an authority that doesn't take people, as netphysd doesn't
  unless it's told to, a person is three held cubes. Every peer wears the same avatar, because no message says which
  one a person wears.
- Between two packets the client steps each person by the authority's own rule, so an authority needs to send one only
  when their walk changes, and now and then. A person goes when the authority says so, not when a few datagrams are
  lost.
- Everybody who is sent is drawn, however far they are, and as a whole avatar. netphysd sends everybody in the island
  when people are on, and the role those within 50 m. Being built: everybody from the role, and less detail with
  distance. See [Seeing everyone nearby](social.md#seeing-everyone-nearby).
- The client's goal is 144 frames a second in a headset, 6.9 ms a frame, with 500 people on the screen. It's a goal,
  and not measured with a crowd.
- There's no shader of the look, no meshing pen, no sign-in, and no voice. The party, the Like, and what is featured
  are local previews.
- `gates/client.sh` runs the client's checks that need no server, on the pinned engine. It needs a WSL desk, because
  that engine is built for Windows only. For what else no gate runs, see
  [what is built and in no gate](innovations_tooling.md#what-is-built-and-in-no-gate).

The tasks are in [the plan](CORE.md#the-plan): `client_flat`, `headset_bot`, `pointing`, `vrm_local`,
`players_on_tick`, `body_on_tick`, and `engine_build`.

## Prior art for the client

None of this is in the tree. Each is in the inventory of prior art.

- Order-independent transparency with its test scenes, shader templates, and a map of the toon shader's
  parameters. See [rendering](prior_art_engine.md#rendering).
- A driver for the web's graphics interface and web templates, for a client in a browser. The contract has no
  web client at this stage. See [the engine line](prior_art_engine.md#the-engine-line).
- A scaler of the XR rig by arm span. See [tracking and devices](prior_art_avatars.md#tracking-and-devices-one-line-each).
- Branches of the client's own source repository, for an XR rig, a toon shader, and publishing to a store. See
  [the hidama line](prior_art_servers.md#the-hidama-line).

# Prior art: avatars, interaction, voice and audio

This page says what work on avatars, on interaction in a headset, and on voice and audio exists in the
organisations' other public repositories, so that a task of the plan in [CORE.md](CORE.md) starts from it. It is
part of [prior art](prior_art.md), which gives the shape of an entry and how the repositories were read.

State: a catalogue, not a contract. Read on 23 December 2026 from the public interface of the host, without a
sign-in. Nothing here was built or run for this page. "Evidence" is what a repository's own files record.

## Avatars

### [`V-Sekai-fire/godot-vrm`]

- **What it is.** The organisation's fork of the VRM add-on: an importer and exporter for VRM 0 and VRM 1
  avatars, with spring bones, sphere and capsule colliders, and the toon shader. It loads a `.vrm` at run time
  through the engine's glTF document with one extension registered.
- **Kind.** Add-on.
- **State.** Finished at a release: tag [`v2.1.1`]. Public. Last push 19 October 2026. Ten branches, among them
  `vrma` (VRM animation) and `no-override-spring-bone`.
- **License.** The host does not recognise it, because the license file opens with a note. The files say MIT,
  and that the sample models under [`vrm_samples/`] have their own terms: do not ship the samples.
- **Evidence.** None scripted in the repository. Its README says the spring bones are GDScript and need
  optimization, and that it is compatible with 4.0 and newer; this tree's client runs it on 4.8.
- **Where it meets this project.** [avatars and props](avatars_and_props.md) and [client](client.md); tasks
  [`vrm_local`][plan], [`body_on_tick`][plan], [`character_wear`][plan]. Brought in: `client/addons/vrm` and
  [`client/addons/Godot-MToon-Shader`].
- **Related.** [`V-Sekai/godot-vrm`] (its parent, last pushed 8 July 2026), [`V-Sekai/Godot-MToon-Shader`],
  [`V-Sekai/godot-vrm-test-bank`] (CC0-1.0 test files).

Head hiding is in this add-on and was forgotten once already: [`addons/vrm/vrm_utils.gd`] has
`perform_head_hiding`, which reads a head hiding setting and a first-person layer mask from the import state and
makes a second mesh with the head's vertices removed, so a first-person camera does not see the inside of the
wearer's head while everyone else sees the whole avatar.

### [`V-Sekai/vsk_avatar`], [`V-Sekai/vsk_vrm_avatar_tool`], [`V-Sekai/vsk_importer_exporter`]

- **What they are.** The community client's avatar layer: a common interface to an avatar (with a head
  controller), a tool that turns a VRM into that client's avatar form, and the import and export pipeline for
  its content.
- **Kind.** Add-on.
- **State.** Open, not active. Public. Last push 25 January 2025 for each.
- **License.** The host reports MIT for each.
- **Evidence.** None recorded in the files read.
- **Where they meet this project.** [avatars and props](avatars_and_props.md); task [`vrm_local`][plan]. Referenced
  only. They are written for the community client's own entity system, so a part is copied, not the whole.
- **Related.** [`V-Sekai/v-sekai-game`], [`V-Sekai/vsk_entities`], [`V-Sekai/vsk_map`].

### [`V-Sekai/unidot_importer`]

- **What it is.** An add-on that converts a Unity package or asset folder into engine scenes and resources.
- **Kind.** Add-on.
- **State.** Finished at a release: tag [`v1.2.0-assetlib`]. Public. Last push 14 October 2026.
- **License.** The host reports MIT.
- **Evidence.** Not read.
- **Where it meets this project.** [interop](interop.md); task [`vrchat_in`][plan]. Referenced only. No guest form of
  it was found in any public repository: [`V-Sekai-fire/udon2godot`] runs it headless from a script, and that is
  the nearest thing. Bringing it in is the add-on plus a headless import step.
- **Related.** [`chibifire-stages/unidot_importer`] (a fork), [`V-Sekai-fire/udon2godot`],
  [`V-Sekai-fire/guidpack-yamlld`].

### [`V-Sekai-fire/udon2godot`]

- **What it is.** A compiler from the scripts of VRChat worlds to the sandbox's safe script dialect, with a
  run-time add-on that gives the converted scripts a world interface, and a route from a Unity asset folder
  to an engine project through the importer above.
- **Kind.** Tool, and add-on.
- **State.** Open. Public. Last push 2 October 2026. A fork on the host. Two branches.
- **License.** The host reports BSD-2-Clause; the root file agrees.
- **Evidence.** Not read.
- **Where it meets this project.** [interop](interop.md) and [logic](logic.md); tasks [`vrchat_in`][plan] and
  [`world_import`][plan]. Referenced only. It goes one way, in: it cannot make something that uploads.
- **Related.** [`V-Sekai/unidot_importer`], [`V-Sekai-archive/interactor-udon-flat`] (the reverse of the script
  compiler's source language: assembly to readable code, MIT).

### [`V-Sekai-fire/guidpack-yamlld`]

- **What it is.** A converter between a package of assets keyed by identifier and YAML-LD, both ways, without
  losing a byte of the archive.
- **Kind.** Tool.
- **State.** Open. Public. Last push 26 November 2026.
- **License.** The host reports Apache-2.0; the root file agrees, with a REUSE file.
- **Evidence.** Its README states the round trip is exact.
- **Where it meets this project.** [interop](interop.md); tasks [`vrchat_in`][plan] and [`vrchat_out`][plan]. Referenced only.
  It is a container converter and knows nothing of an avatar's descriptor.
- **Related.** [`V-Sekai-fire/lean-yaml-ld`].

### VRChat out: [`V-Sekai-archive/VRMConverterForVRChat`], [`V-Sekai-archive/usd-converter-for-vrchat`]

- **What they are.** Forks of two third-party converters that run inside the Unity editor: VRM to a VRChat
  avatar, and OpenUSD to a VRChat avatar.
- **Kind.** Tool (forks).
- **State.** The first is open, last push 10 October 2026. The second is archived, last push 23 May 2026.
  Public.
- **License.** The host reports MPL-2.0 for both. MPL-2.0 is a file-level copyleft: a changed file stays under
  it.
- **Evidence.** Not read.
- **Where they meet this project.** [interop](interop.md); task [`vrchat_out`][plan]. Referenced only. Both need the
  Unity editor, which is why the plan says that nothing is uploaded by this project.
- **Related.** [`V-Sekai-archive/aria-usd-unity`], [`V-Sekai-archive/aria-usd-vrm`] (archived conversion packages
  between Unity packages, VRM and OpenUSD; no license file).

### The two characters: Maro and Mire

Only these two named characters are used as sample avatars. No other named sample avatar is to be used, in a
test, a figure or a default.

#### [`chibifire-stages/character-marocchino`] (Maro)

- **What it is.** A free original character model with its humanoid bone map and an OpenUSD copy. It has no
  VRM: it is there as a 3D editor file and as FBX with separate textures.
- **Kind.** Asset.
- **State.** Finished. Public. Last push 29 September 2026.
- **License.** The host reports Apache-2.0; the files say Apache-2.0, as the author ships it. The author's own
  summary, kept in [`readme/`], also prohibits use for slander or in offensive contexts.
- **Evidence.** Its citation file records each change made on the way to the OpenUSD copy.
- **Where it meets this project.** [avatars and props](avatars_and_props.md); tasks [`character_publish`][plan] and
  [`character_wear`][plan]. Referenced only (`client/README.md` names it). Wearing her needs a VRM made from the
  editor file.
- **Related.** [`V-Sekai/entities-obstacle-course`], which opens with her.

#### [`chibifire-stages/character-mille-mire-feuille`], [`chibifire-stages/character-mire`], [`chibifire-stages/character-mire-cafemohka`] (Mire)

- **What they are.** The second free original character. The first repository holds the author's files and an
  OpenUSD copy; the second holds an engine project that has her as a VRM; the third is the author's original
  release.
- **Kind.** Asset.
- **State.** Finished. Public. Last pushes 29 September 2026, 5 February 2023 (archived) and 17 December 2023
  (archived).
- **License.** The host reports Apache-2.0 for the first, MIT for the second and none recognised for the third.
  The files of the first and third say Apache-2.0, with the condition in the author's summary that the source
  is credited or the license file is kept with the model. The MIT of the second is that project's code, not
  the model.
- **Evidence.** The first's citation file records the changes made for the OpenUSD copy.
- **Where they meet this project.** [avatars and props](avatars_and_props.md) and [client](client.md); task
  [`vrm_local`][plan]. Brought in by reference: the client fetches `VRM_mire.vrm` from
  [`chibifire-stages/character-mire`] at a pinned commit, checks its SHA-256, and keeps it outside the tree, with
  the model's own notice in `client/tools/MIRE_NOTICE.txt`.
- **Related.** [`chibifire-stages/character-marocchino`].

### Avatar tools, one line each

- [`V-Sekai-fire/model-explorer`], [`V-Sekai/entities-model-explorer`], [`V-Sekai/entities-explorer-core`],
  [`V-Sekai/entities-obstacle-course`][]: a viewer for models, materials and animations, its shared scripts, and
  its twin that walks a character on an obstacle course to test locomotion. MIT. Last pushes November 2026.
- [`V-Sekai-fire/interactor-headfit-guest`][]: a sandbox-module guest that fits the parametric body's head to a
  target and carries a shared set of facial expressions across. MIT.
- [`V-Sekai-fire/interactor-bake-guest`], [`V-Sekai-fire/interactor-udim-unpack-guest`][]: sandbox-module guests that
  cull transparent triangles and pack an avatar's textures into one atlas, and that unpack tiled textures. MIT;
  the second keeps its upstream algorithm's notice.
- [`V-Sekai-fire/skin-tokens-ggml`], [`V-Sekai-fire/interactor-skintokens-guest`],
  [`V-Sekai-fire/interactor-skintokens-rig-guest`], [`V-Sekai-fire/interactor-skintokens-auto-rig`][]: a learned
  automatic rigger as a native program, as a sandbox-module guest, as its host project, and as a model image.
  Apache-2.0 and MIT as the host reports; the weights have their own terms, which were not read.
- [`V-Sekai-fire/entities-godot-sandbox-robust-weight-transfer`],
  [`V-Sekai/godot-robust-skin-weights-transfer`][]: skin weights carried from a body to a garment by inpainting,
  as a sandbox-module guest project and as a fork of the published sample code. MIT.
- [`V-Sekai/many_bone_ik`], [`V-Sekai/godot-renik`], [`V-Sekai/renik`][]: a multi-chain inverse-kinematics solver with
  constraints, and a humanoid rig solver as an extension and as script. MIT for the first two; the host does
  not recognise the third's.
- [`V-Sekai-archive/contract-swing-twist-kusudama`], [`V-Sekai-archive/entities-humanoid-rom`][]: a Lean model of a
  swing-twist solver with cone limits, and range-of-motion rules for a humanoid. MIT. Last pushes October 2026.
- [`V-Sekai/godot-humanoid`], [`V-Sekai/godot-humanoid-project`][]: a humanoid pose coded as muscle values and back,
  meant for compact network transfer. Apache-2.0. Last push 10 August 2025.
- [`V-Sekai/godot-pmx`], [`V-Sekai/godot-miku-miku-dance-vrm-vsekai`], [`V-Sekai/ANIM_mmd_vrm_sample`][]: importers and
  samples for another avatar format. MIT.
- [`V-Sekai/godot-shader-motion`], [`V-Sekai/blender-shader-motion`], [`V-Sekai/shader-motion-video-to-anims`],
  [`V-Sekai/shader-motion-navy-lead-ostrich`][]: motion stored in a video and read back as animation. MIT.
- [`chibifire-stages/godot-xr-avatar`][]: a fork of a full-body avatar demonstration for a headset. MIT. Last push
  27 August 2022.
- [`chibifire-stages/omi-chan`], [`V-Sekai/omi-personality-transform-script`][]: a standards group's mascot avatar
  assets (fork, no license reported) and a script that adds personality data to a glTF binary (MIT).
- [`chibifire-stages/open-character-creator`][]: an archived open avatar creator for the web. MIT.
- [`V-Sekai-fire/anime-atelier`][]: an archived fork of an open-source character editor for the browser, with body
  and face sculpting, strand hair, garments and animation. MIT. Last push 20 December 2026. The editor in
  `editor/` of this tree is the same line of work; see [atelier](atelier.md).

## Interaction

### [`V-Sekai/interaction_system`]

- **What it is.** An add-on that turns a pointer in 3D into events on things and on flat panels: each control
  of a panel gets an anchor in 3D, the lasso picks the anchor, and the click goes to the control. It holds a
  script port of the lasso's ranking.
- **Kind.** Add-on.
- **State.** Not finished, by its own README. Public. Last push 6 February 2026.
- **License.** The host reports MIT; the root file agrees.
- **Evidence.** None recorded.
- **Where it meets this project.** [logic](logic.md); tasks [`pointing`][plan], [`script_in_3d`][plan], [`inventory_in_hand`][plan].
  Referenced only. It needs [`V-Sekai/canvas_plane`] on its branch `interaction_system`, and it takes mouse
  events only: an XR source is still to write.
- **Related.** [`V-Sekai/canvas_plane`] (panels in 3D; maps a hit to a pixel), [`V-Sekai-archive/lasso`],
  [`V-Sekai-archive/entities-multiplayer-fabric-interaction-system`] (a later copy, last push 26 April 2026).

### [`V-Sekai-archive/lasso`], [`V-Sekai/godot-lasso`], [`V-Sekai-fire/interactor-lasso-guest`]

- **What they are.** Three forms of selection at a distance. The first is the engine module that ranks targets
  inside a cone from the pointer; the engine branches carry it as a subrepo. The second is an extension with a
  different method, selection by Voronoi regions with Delaunay refinement. The third is the cone lasso as a
  guest program, with Lean tests of its math.
- **Kind.** Engine module; add-on (extension); guest program for the engine's sandbox module.
- **State.** Open. Public. Last pushes 12 April 2026, 19 November 2025 and 25 November 2026.
- **License.** The host reports MIT for each.
- **Evidence.** The guest's Lean tests. Proofs of input delivery are on [`archived/lasso`] of
  [`V-Sekai-fire/entities-godot`].
- **Where they meet this project.** [logic](logic.md); task [`pointing`][plan]. The module is in the `engine/*`
  branches of [`V-Sekai-fire/godot-4-8-stable`]; this tree's client has a nearest-target pick with the same
  interface until that build is the client's.
- **Related.** [`V-Sekai/interaction_system`].

### [`V-Sekai-fire/interactor-xr-pilot`]

- **What it is.** A server that lets an agent see what an OpenXR application shows and move a head and hands
  to drive it, with no person in the headset.
- **Kind.** Tool.
- **State.** Open. Public. Last push 26 November 2026.
- **License.** The host reports Apache-2.0; the root file is MIT text. The two disagree, so read the files
  before reuse.
- **Evidence.** Not read beyond the README.
- **Where it meets this project.** [bots and players](bots_and_players.md) and [gate](gate.md); tasks
  [`stand_ins`][plan] and [`headset_bot`][plan]. Referenced only: this tree has its own scripted head and hands. It is the
  means to drive the real OpenXR path where the scripted source stops.
- **Related.** [`V-Sekai-archive/interactor-oxrsys`], [`V-Sekai-archive/transport-oxrsys`] (forks).

### [`V-Sekai/transport-xr-grid`]

- **What it is.** An interaction tool for a headset: grabbing and moving the world on a grid.
- **Kind.** Add-on, with its engine branch [`dev/xr-grid`].
- **State.** Open. Public. Last push 11 February 2026.
- **License.** The host reports MIT.
- **Evidence.** Not read.
- **Where it meets this project.** [moving](moving.md). Referenced only.
- **Related.** [`V-Sekai-fire/transport-meshing-pen`], which uses a world grab.

### Tracking and devices, one line each

- [`V-Sekai-fire/frame-eye-osc`][]: a fork that reads a standalone headset's eye tracking and sends gaze, blinks and
  squints as OSC avatar parameters. The host does not recognise the license; the files are under REUSE with
  MIT. Last push 26 November 2026.
- [`V-Sekai-fire/Open-tobii`][]: a fork of a Linux driver for a desktop eye tracker, with gaze and head-pose
  clients. MIT. Last push 30 November 2026.
- [`V-Sekai-fire/interactor-healthkit-osc`][]: a phone application that sends a watch's heart rate as OSC. MIT.
- [`V-Sekai-fire/entities-multiplayer-fabric-rx`][]: the community client with an add-on, `xr_rig_calibrator`, that
  scales the XR rig by the ratio of the avatar's arm span to a reference rig's, and assigns extra trackers to
  the nearest bone. It uses rest-pose spans only; nothing measures the person. MIT. Last push 6 December 2026.
- [`V-Sekai/V-Sekai-faceless`][]: an archived driver that guesses the headset's pose from the controllers, to use
  controllers without a headset. No license reported.
- [`V-Sekai/sar1_vr_manager`], [`V-Sekai/sar1_mocap_manager`], [`V-Sekai/input_manager`],
  [`V-Sekai/extended_kinematic_body`][]: the community client's interface to VR platforms, its motion capture
  serialisation, its input layer and its character body. MIT. Last push 25 January 2025.
- [`V-Sekai/V-Sekai.mediapipe-labeler`], [`chibifire-stages/kalido-odd-shade-spider`][]: labelling for, and a solver
  on top of, camera-based face and pose tracking. MIT.
- [`V-Sekai-archive/project-babble`], [`V-Sekai-archive/openseeface-gd`][]: forks of a mouth tracker and of a
  camera face tracker's engine client. Apache-2.0 and MIT.
- [`V-Sekai-archive/entities-interaction-sim`][]: room-scale interaction mechanics with labelled frames. MIT. Last
  push 18 October 2026.
- [`V-Sekai/avatar_vr_demo`], [`V-Sekai/avatar_collider_vr_demo`][]: minimal projects for tuning a VR player
  controller and avatar inverse kinematics. MIT.

The body calibration and motion capture organisation is on [physics and bodies](prior_art_physics.md).

## Voice and audio

### [`V-Sekai-fire/interactor-voice-guest`]

- **What it is.** The voice codec as a guest: Opus at 48 kHz, mono, 20 ms frames, each packet a 16-bit
  sequence number and one Opus frame. The decoder writes a concealed frame for each lost packet and drops a
  late or repeated one. Its encoder settings equal the engine speech module's, so the two can exchange
  packets.
- **Kind.** Guest program for the engine's sandbox module. It is not a FlowRV guest for the authority: the
  codec source is plain C and would be linked again for that.
- **State.** Finished at a tag: [`v0.0.0-20261125171646-35420490ead0`]. Public. Last push 25 November 2026.
- **License.** The host reports MIT; the files agree, and the citation file records Opus as BSD-3-Clause.
- **Evidence.** A Lean test package, a loopback gate with two planted controls (a corrupted packet, a wrong
  frame size), and two workflows.
- **Where it meets this project.** [voice](voice.md); tasks [`speech_actor`][plan] and [`voice_heard`][plan]. Referenced only.
  Bringing it in for the authority takes the codec source built as an rv64imac guest, and a relay, which
  nothing has yet.
- **Related.** [`V-Sekai-fire/godot-4-8-stable`] branch [`dev/speech`], [`V-Sekai/godot-speech`],
  [`V-Sekai-fire/rfds`] (RFD 2401 decides voice as datagrams; RFD 2437, voice as its own native slice, is
  abandoned).

### [`V-Sekai/godot-speech`]

- **What it is.** The speech processor and compressor the engine branch carries as a subrepo, with a
  demonstration project that frames packets and sends them unreliably.
- **Kind.** Engine module.
- **State.** Archived on the host. Public. Last push 13 May 2026.
- **License.** The host reports MIT.
- **Evidence.** Not read.
- **Where it meets this project.** [voice](voice.md); task [`speech_actor`][plan]. In the engine by subrepo on
  [`dev/speech`]; not in this tree.
- **Related.** [`V-Sekai-archive/voip-test-project`], [`V-Sekai-archive/godot_voip_experimental`] (an archived
  fork).

### Spatial audio

Spatial audio with ambisonics and traced reverb is the engine branch [`dev/spatial-audio`], described on
[engine and rendering](prior_art_engine.md). Its reverb is a bake, not a trace each frame, and its tracer is
seeded by the probe's index, so the same input gives the same result. Smaller pieces, one line each:

- [`V-Sekai/godot-spatial-audio-project`][]: a test project for spatial audio. The host does not recognise the
  license; the root file is MIT text. Last push 8 January 2023.
- [`V-Sekai/godot-steamaudio`], [`V-Sekai/godot-steamaudio-sample-project`], [`V-Sekai-archive/godot-steam-audio`][]:
  forks of a third party's spatial audio integration and its sample. MIT for the integration code; the
  library it wraps has its own license, which was not read.
- [`V-Sekai-archive/entities-sponza-godot-audio`][]: a test scene for audio in a large interior. MIT.
- [`V-Sekai/V-Sekai.flac`][]: a fork of a lossless audio module. MIT.

### Lip movement, one line each

- [`chibifire-stages/visemenet-inference`], [`chibifire-stages/visemenet-data`][]: a fork of an inference
  demonstration that drives mouth shapes from speech, and its data pointer. Apache-2.0 for the code; the data
  repository reports no license and fetches weights whose terms were not read.
- [`chibifire-stages/mfcc-viseme-gan`][]: an archived copy of a talking-face model. The host reports MIT.
- [`V-Sekai-archive/godot-whisper`][]: a fork of a speech-to-text extension. MIT.

[`addons/vrm/vrm_utils.gd`]: https://github.com/V-Sekai-fire/godot-vrm/blob/dfadba0dfb11ea39d53f667d7613bc8c7aa9bcd2/addons/vrm/vrm_utils.gd
[`archived/lasso`]: https://github.com/V-Sekai-fire/entities-godot/tree/f7bf876a183ecd45e8c8869a7e26dd3892f2e140
[`chibifire-stages/character-marocchino`]: https://github.com/chibifire-stages/character-marocchino
[`chibifire-stages/character-mille-mire-feuille`]: https://github.com/chibifire-stages/character-mille-mire-feuille
[`chibifire-stages/character-mire-cafemohka`]: https://github.com/chibifire-stages/character-mire-cafemohka
[`chibifire-stages/character-mire`]: https://github.com/chibifire-stages/character-mire
[`chibifire-stages/godot-xr-avatar`]: https://github.com/chibifire-stages/godot-xr-avatar
[`chibifire-stages/kalido-odd-shade-spider`]: https://github.com/chibifire-stages/kalido-odd-shade-spider
[`chibifire-stages/mfcc-viseme-gan`]: https://github.com/chibifire-stages/mfcc-viseme-gan
[`chibifire-stages/omi-chan`]: https://github.com/chibifire-stages/omi-chan
[`chibifire-stages/open-character-creator`]: https://github.com/chibifire-stages/open-character-creator
[`chibifire-stages/unidot_importer`]: https://github.com/chibifire-stages/unidot_importer
[`chibifire-stages/visemenet-data`]: https://github.com/chibifire-stages/visemenet-data
[`chibifire-stages/visemenet-inference`]: https://github.com/chibifire-stages/visemenet-inference
[`client/addons/Godot-MToon-Shader`]: https://github.com/V-Sekai-fire/godot-vrm/tree/dfadba0dfb11ea39d53f667d7613bc8c7aa9bcd2/addons/Godot-MToon-Shader "carried from V-Sekai-fire/godot-vrm"
[`dev/spatial-audio`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/8bd7c05733bf5e97402bf18b3e9374a98579b813
[`dev/speech`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/2adfe24488252c7e37c4f0f13635bf46445cc25d
[`dev/xr-grid`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/52479da6debcb7d3dbb42e2f807ae7a0ccc94fd2
[`readme/`]: https://github.com/chibifire-stages/character-marocchino/tree/dcd38ff7f6f2ea10a584dca383a6b7c3fab27d36/readme
[`V-Sekai-archive/aria-usd-unity`]: https://github.com/V-Sekai-archive/aria-usd-unity
[`V-Sekai-archive/aria-usd-vrm`]: https://github.com/V-Sekai-archive/aria-usd-vrm
[`V-Sekai-archive/contract-swing-twist-kusudama`]: https://github.com/V-Sekai-archive/contract-swing-twist-kusudama
[`V-Sekai-archive/entities-humanoid-rom`]: https://github.com/V-Sekai-archive/entities-humanoid-rom
[`V-Sekai-archive/entities-interaction-sim`]: https://github.com/V-Sekai-archive/entities-interaction-sim
[`V-Sekai-archive/entities-multiplayer-fabric-interaction-system`]: https://github.com/V-Sekai-archive/entities-multiplayer-fabric-interaction-system
[`V-Sekai-archive/entities-sponza-godot-audio`]: https://github.com/V-Sekai-archive/entities-sponza-godot-audio
[`V-Sekai-archive/godot-steam-audio`]: https://github.com/V-Sekai-archive/godot-steam-audio
[`V-Sekai-archive/godot-whisper`]: https://github.com/V-Sekai-archive/godot-whisper
[`V-Sekai-archive/godot_voip_experimental`]: https://github.com/V-Sekai-archive/godot_voip_experimental
[`V-Sekai-archive/interactor-oxrsys`]: https://github.com/V-Sekai-archive/interactor-oxrsys
[`V-Sekai-archive/interactor-udon-flat`]: https://github.com/V-Sekai-archive/interactor-udon-flat
[`V-Sekai-archive/lasso`]: https://github.com/V-Sekai-archive/lasso
[`V-Sekai-archive/openseeface-gd`]: https://github.com/V-Sekai-archive/openseeface-gd
[`V-Sekai-archive/project-babble`]: https://github.com/V-Sekai-archive/project-babble
[`V-Sekai-archive/transport-oxrsys`]: https://github.com/V-Sekai-archive/transport-oxrsys
[`V-Sekai-archive/usd-converter-for-vrchat`]: https://github.com/V-Sekai-archive/usd-converter-for-vrchat
[`V-Sekai-archive/voip-test-project`]: https://github.com/V-Sekai-archive/voip-test-project
[`V-Sekai-archive/VRMConverterForVRChat`]: https://github.com/V-Sekai-archive/VRMConverterForVRChat
[`V-Sekai-fire/anime-atelier`]: https://github.com/V-Sekai-fire/anime-atelier
[`V-Sekai-fire/entities-godot-sandbox-robust-weight-transfer`]: https://github.com/V-Sekai-fire/entities-godot-sandbox-robust-weight-transfer
[`V-Sekai-fire/entities-godot`]: https://github.com/V-Sekai-fire/entities-godot
[`V-Sekai-fire/entities-multiplayer-fabric-rx`]: https://github.com/V-Sekai-fire/entities-multiplayer-fabric-rx
[`V-Sekai-fire/frame-eye-osc`]: https://github.com/V-Sekai-fire/frame-eye-osc
[`V-Sekai-fire/godot-4-8-stable`]: https://github.com/V-Sekai-fire/godot-4-8-stable
[`V-Sekai-fire/godot-vrm`]: https://github.com/V-Sekai-fire/godot-vrm
[`V-Sekai-fire/guidpack-yamlld`]: https://github.com/V-Sekai-fire/guidpack-yamlld
[`V-Sekai-fire/interactor-bake-guest`]: https://github.com/V-Sekai-fire/interactor-bake-guest
[`V-Sekai-fire/interactor-headfit-guest`]: https://github.com/V-Sekai-fire/interactor-headfit-guest
[`V-Sekai-fire/interactor-healthkit-osc`]: https://github.com/V-Sekai-fire/interactor-healthkit-osc
[`V-Sekai-fire/interactor-lasso-guest`]: https://github.com/V-Sekai-fire/interactor-lasso-guest
[`V-Sekai-fire/interactor-skintokens-auto-rig`]: https://github.com/V-Sekai-fire/interactor-skintokens-auto-rig
[`V-Sekai-fire/interactor-skintokens-guest`]: https://github.com/V-Sekai-fire/interactor-skintokens-guest
[`V-Sekai-fire/interactor-skintokens-rig-guest`]: https://github.com/V-Sekai-fire/interactor-skintokens-rig-guest
[`V-Sekai-fire/interactor-udim-unpack-guest`]: https://github.com/V-Sekai-fire/interactor-udim-unpack-guest
[`V-Sekai-fire/interactor-voice-guest`]: https://github.com/V-Sekai-fire/interactor-voice-guest
[`V-Sekai-fire/interactor-xr-pilot`]: https://github.com/V-Sekai-fire/interactor-xr-pilot
[`V-Sekai-fire/lean-yaml-ld`]: https://github.com/V-Sekai-fire/lean-yaml-ld
[`V-Sekai-fire/model-explorer`]: https://github.com/V-Sekai-fire/model-explorer
[`V-Sekai-fire/Open-tobii`]: https://github.com/V-Sekai-fire/Open-tobii
[`V-Sekai-fire/rfds`]: https://github.com/V-Sekai-fire/rfds
[`V-Sekai-fire/skin-tokens-ggml`]: https://github.com/V-Sekai-fire/skin-tokens-ggml
[`V-Sekai-fire/transport-meshing-pen`]: https://github.com/V-Sekai-fire/transport-meshing-pen
[`V-Sekai-fire/udon2godot`]: https://github.com/V-Sekai-fire/udon2godot
[`V-Sekai/ANIM_mmd_vrm_sample`]: https://github.com/V-Sekai/ANIM_mmd_vrm_sample
[`V-Sekai/avatar_collider_vr_demo`]: https://github.com/V-Sekai/avatar_collider_vr_demo
[`V-Sekai/avatar_vr_demo`]: https://github.com/V-Sekai/avatar_vr_demo
[`V-Sekai/blender-shader-motion`]: https://github.com/V-Sekai/blender-shader-motion
[`V-Sekai/canvas_plane`]: https://github.com/V-Sekai/canvas_plane
[`V-Sekai/entities-explorer-core`]: https://github.com/V-Sekai/entities-explorer-core
[`V-Sekai/entities-model-explorer`]: https://github.com/V-Sekai/entities-model-explorer
[`V-Sekai/entities-obstacle-course`]: https://github.com/V-Sekai/entities-obstacle-course
[`V-Sekai/extended_kinematic_body`]: https://github.com/V-Sekai/extended_kinematic_body
[`V-Sekai/godot-humanoid-project`]: https://github.com/V-Sekai/godot-humanoid-project
[`V-Sekai/godot-humanoid`]: https://github.com/V-Sekai/godot-humanoid
[`V-Sekai/godot-lasso`]: https://github.com/V-Sekai/godot-lasso
[`V-Sekai/godot-miku-miku-dance-vrm-vsekai`]: https://github.com/V-Sekai/godot-miku-miku-dance-vrm-vsekai
[`V-Sekai/Godot-MToon-Shader`]: https://github.com/V-Sekai/Godot-MToon-Shader
[`V-Sekai/godot-pmx`]: https://github.com/V-Sekai/godot-pmx
[`V-Sekai/godot-renik`]: https://github.com/V-Sekai/godot-renik
[`V-Sekai/godot-robust-skin-weights-transfer`]: https://github.com/V-Sekai/godot-robust-skin-weights-transfer
[`V-Sekai/godot-shader-motion`]: https://github.com/V-Sekai/godot-shader-motion
[`V-Sekai/godot-spatial-audio-project`]: https://github.com/V-Sekai/godot-spatial-audio-project
[`V-Sekai/godot-speech`]: https://github.com/V-Sekai/godot-speech
[`V-Sekai/godot-steamaudio-sample-project`]: https://github.com/V-Sekai/godot-steamaudio-sample-project
[`V-Sekai/godot-steamaudio`]: https://github.com/V-Sekai/godot-steamaudio
[`V-Sekai/godot-vrm-test-bank`]: https://github.com/V-Sekai/godot-vrm-test-bank
[`V-Sekai/godot-vrm`]: https://github.com/V-Sekai/godot-vrm
[`V-Sekai/input_manager`]: https://github.com/V-Sekai/input_manager
[`V-Sekai/interaction_system`]: https://github.com/V-Sekai/interaction_system
[`V-Sekai/many_bone_ik`]: https://github.com/V-Sekai/many_bone_ik
[`V-Sekai/omi-personality-transform-script`]: https://github.com/V-Sekai/omi-personality-transform-script
[`V-Sekai/renik`]: https://github.com/V-Sekai/renik
[`V-Sekai/sar1_mocap_manager`]: https://github.com/V-Sekai/sar1_mocap_manager
[`V-Sekai/sar1_vr_manager`]: https://github.com/V-Sekai/sar1_vr_manager
[`V-Sekai/shader-motion-navy-lead-ostrich`]: https://github.com/V-Sekai/shader-motion-navy-lead-ostrich
[`V-Sekai/shader-motion-video-to-anims`]: https://github.com/V-Sekai/shader-motion-video-to-anims
[`V-Sekai/transport-xr-grid`]: https://github.com/V-Sekai/transport-xr-grid
[`V-Sekai/unidot_importer`]: https://github.com/V-Sekai/unidot_importer
[`V-Sekai/V-Sekai-faceless`]: https://github.com/V-Sekai/V-Sekai-faceless
[`V-Sekai/v-sekai-game`]: https://github.com/V-Sekai/v-sekai-game
[`V-Sekai/V-Sekai.flac`]: https://github.com/V-Sekai/V-Sekai.flac
[`V-Sekai/V-Sekai.mediapipe-labeler`]: https://github.com/V-Sekai/V-Sekai.mediapipe-labeler
[`V-Sekai/vsk_avatar`]: https://github.com/V-Sekai/vsk_avatar
[`V-Sekai/vsk_entities`]: https://github.com/V-Sekai/vsk_entities
[`V-Sekai/vsk_importer_exporter`]: https://github.com/V-Sekai/vsk_importer_exporter
[`V-Sekai/vsk_map`]: https://github.com/V-Sekai/vsk_map
[`V-Sekai/vsk_vrm_avatar_tool`]: https://github.com/V-Sekai/vsk_vrm_avatar_tool
[`v0.0.0-20261125171646-35420490ead0`]: https://github.com/V-Sekai-fire/interactor-voice-guest/releases/tag/v0.0.0-20261125171646-35420490ead0
[`v1.2.0-assetlib`]: https://github.com/V-Sekai/unidot_importer/releases/tag/v1.2.0-assetlib
[`v2.1.1`]: https://github.com/V-Sekai-fire/godot-vrm/releases/tag/v2.1.1
[`vrm_samples/`]: https://github.com/V-Sekai-fire/godot-vrm/tree/dfadba0dfb11ea39d53f667d7613bc8c7aa9bcd2/vrm_samples
[plan]: CORE.md#countermeasures-and-plan

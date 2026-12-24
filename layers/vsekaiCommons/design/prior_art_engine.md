# Prior art: engine and rendering, splats, impostors and level of detail

This page says what engine and rendering work exists in the organisations' other public repositories, so that a
task of the plan in [CORE.md](CORE.md) starts from it instead of making it again. It is part of
[prior art](prior_art.md), which gives the shape of an entry and how the repositories were read.

State: a catalogue, not a contract. Read on 23 December 2026 from the public interface of the host, without a
sign-in. Nothing here was built or run for this page. "Evidence" is what a repository's own files record.

## The engine line

### [`V-Sekai-fire/godot-4-8-stable`]

- **What it is.** The organisation's line of the Godot engine at 4.8. `master` is the upstream 4.8 release with
  no change. Each feature is a branch of its own on top of it, and an `engine/*` branch is several features
  merged for one build.
- **Kind.** Engine, with one engine branch for each feature (the table below).
- **State.** Active. Public. Last push 24 December 2026. 69 branches, no release tag.
- **License.** The host reports MIT, and the root license file is the engine's MIT text. Each vendored library
  keeps its own license under [`thirdparty/`]; the ones a branch adds are named in the table's notes.
- **Evidence.** The engine's own unit tests and workflows. The branches for transparency carry their own test
  scenes and a status file. Nothing on a feature branch is checked by this repository's gates.
- **Where it meets this project.** [client](client.md), [voice](voice.md), [logic](logic.md) and
  [avatars and props](avatars_and_props.md); tasks [`engine_build`][plan], [`pointing`][plan], [`speech_actor`][plan], [`reverb_actor`][plan]
  and [`tapered_capsule_collider`][plan]. Brought in by pin only: the flake fetches the commit
  [`780382cd0c1f`] (branch [`pins/assembled-25471dd2`]) as `.#godot-engine-source`, and that tree has no speech,
  no spatial audio and no WebTransport module. A build from an `engine/*` branch is what [`engine_build`][plan] needs:
  a pin of that branch's commit and a build of it for the client's platform.
- **Related.** [`V-Sekai-fire/entities-godot`], [`V-Sekai-fire/hidama-cube-sandbox`],
  [`V-Sekai-fire/interactor-voice-guest`], [`V-Sekai-archive/lasso`].

Every branch below has the same kind (engine branch), the same license (MIT with the vendored libraries' own),
and is public. "Commits" counts the commits the branch has that `master` lacks; nine of them on most branches
are shared build and workflow commits. The date is the last commit on the branch.

Branches that add a feature the plan can use:

| Branch | Commits | Last commit | What it adds | Serves |
|---|---|---|---|---|
| [`dev/speech`] | 46 | 15 December 2026 | The speech module: capture, resampling, echo cancellation, noise suppression with voice detection, Opus encoding at 48 kHz in 20 ms frames, a jitter buffer and playback for each speaker. It vendors Opus 1.6.1 (BSD-3-Clause), a resampler (BSD-2-Clause), a noise suppressor (BSD-3-Clause) and an echo canceller whose license entry was not found in the branch's third-party list | [`speech_actor`][plan], [`voice_heard`][plan]; [voice](voice.md) |
| [`dev/spatial-audio`] | 24 | 15 December 2026 | Spatial audio in the audio server: a bus type that sends each 3D voice through third-order ambisonics and a head-related transfer function, room nodes, and a baked reverb probe volume traced over the scene's triangles with an acoustic material for each. It vendors an ambisonics library (Apache-2.0), a linear algebra library (MPL-2.0 for the parts used) and a transform library (BSD-style) | [`reverb_actor`][plan]; [voice](voice.md) |
| [`dev/http3`] | 5 | 15 December 2026 | The module for QUIC, HTTP/3 and WebTransport on native platforms and, on the web, through the browser's WebTransport. It vendors a QUIC library, a TLS library and a WebTransport frame codec | [transport](transport.md); the client's wire |
| [`dev/http3-native-parity`] | 7 | 19 December 2026 | [`dev/http3`] and two more commits: connect the WebTransport peer to a URL on native platforms, and end a session whose connection closes before it is accepted | [transport](transport.md) |
| [`dev/order-independent-transparency`] | 53 | 24 December 2026 | Order-independent transparency by a froxel grid of transmittance, with test scenes (crossing quads, a window behind a window, dense hair) and a status file that compares it with the published method it follows | [client](client.md): hair and glass on avatars |
| [`dev/oit-compat`] | 73 | 15 December 2026 | The same transparency for the compatibility renderer, with timings of the splat step on three machines | [client](client.md) |
| [`dev/shader-templates`] | 5 | 15 December 2026 | Shader templates in the rendering server | cel shading: a toon shader written once for every renderer |
| [`dev/shader-templates-oit`] | 41 | 15 December 2026 | Shader templates together with the transparency work | as the two above |
| [`dev/tapered-capsules`] | 4 | 15 December 2026 | Tapered capsule and tapered cylinder shapes and meshes | [`tapered_capsule_collider`][plan]; [avatars and props](avatars_and_props.md) |
| [`dev/csg`] | 4 | 15 December 2026 | Patches to the CSG module | [the geometric IR](geometric_ir.md) |
| [`dev/csg-vertex-attributes`] | 5 | 15 December 2026 | A second UV set, color and skin weights carried through CSG booleans | [the geometric IR](geometric_ir.md); a skinned garment made by CSG |
| [`dev/cassie`] | 76 | 15 December 2026 | The 3D sketching module: pen strokes to a curve network and a surface | [`build_and_party`][plan]; [build and party](build_and_party.md) |
| [`dev/sandbox`] | 18 | 15 December 2026 | The sandbox as an engine module, with an ELF resource saver | every sandbox-module guest; see [guests and logic](prior_art_guests.md) |
| [`dev/libriscv-madvise-guard`] | 9 | 15 December 2026 | The sandbox module and a fix to the guest's memory advice call | as above |
| [`dev/xr-grid`] | 19 | 15 December 2026 | Engine changes for the XR grid interaction tool | [client](client.md) |
| [`dev/gltf-parallel-image-decode`] | 4 | 15 December 2026 | The images of a glTF file decoded on the worker threads | [interop](interop.md): a faster avatar load |
| [`dev/webgpu`] | 109 | 15 December 2026 | A WebGPU rendering driver | a client in a browser |
| [`dev/web-template-flake`], [`dev/web-template-flake-build`] | 110, 11 | 15 December 2026 | Web export templates built from a nix flake, refused without WebGPU | a client in a browser |
| [`dev/platform-web`] | 6 | 15 December 2026 | Web build fixes for exceptions and threads | a client in a browser |
| [`dev/double-release`], [`dev/double-release-no-fdb-link-gate`] | 32, 18 | 15 December 2026 | Double-precision builds and their release workflow, and a check that the editor starts without the database client library | the client is double precision |
| [`dev/mcp`], [`wip/mcp-cpp-migration`] | 1, 4 | 15 December 2026 | A bridge that lets an agent inspect and drive the editor and a running project | [`stand_ins`][plan]; a bot that reads the scene |
| [`dev/open-telemetry`] | 12 | 15 December 2026 | A telemetry module with a write-ahead log | measurement of a session |
| [`dev/sqlite`] | 31 | 15 December 2026 | An SQLite module, with the database's own file layer taken out again | local storage in the client |
| [`dev/keychain`] | 10 | 15 December 2026 | Access to the operating system's secret store | [`sign_in_real`][plan]: a session token kept on the device |
| [`dev/resource-whitelist`], [`dev/resource-loading`], [`dev/tests`] | 12, 6, 5 | 15 December 2026 | A whitelist on resource loading, with tests against embedded null bytes | [interop](interop.md): loading a file a stranger made |
| [`dev/assets`] | 31 | 15 December 2026 | The predictive bounding-volume hierarchy and the generated Morton code in the engine, with a tick harness | [presence](presence.md) |
| [`dev/native-media`], [`dev/movie-writer-readback`], [`dev/movie-writer-ffmpeg-nut`], [`dev/lottie`] | 14, 7, 7, 13 | 15 December 2026 | Native video playback, movie recording with asynchronous readback and a second container, and a vector animation loader | recording a session; figures |
| [`dev/language-model`] | 44 | 15 December 2026 | A tensor runtime and a language model in the engine | none on the plan's path |
| [`work/hddagi-port`] | 32 | 19 December 2026 | An unfinished port of an upstream global illumination proposal onto 4.8, with unresolved conflicts | none yet: global illumination |
| [`dev/xatlas-true-rotation`] | 5 | 15 December 2026 | Lightmap charts turned instead of mirrored | baked scenes |

Branches that are merges of the above for one build:

| Branch | Commits | Last commit | What it is |
|---|---|---|---|
| [`engine/transport-speech-lasso`], [`engine/transport-speech-lasso-first`] | 54 | 24 December 2026 | [`dev/speech`], [`dev/http3`] and the lasso module on 4.8. The same commit under two names. This is the build the plan names for [`engine_build`][plan] |
| [`engine/transport-speech-lasso-transparency`] | 105 | 24 December 2026 | The above with order-independent transparency |
| [`engine/transport-speech-lasso-transparency-raster-only`] | 106 | 24 December 2026 | The above with the compute splat removed: the splat is rasterized only |
| [`engine/transport-speech-lasso-transparency-bilinear`] | 108 | 24 December 2026 | An experiment: the transmittance lookup blended across four neighboring tiles, with the dense hair scene to measure it |
| [`engine/transport-speech-lasso-transparency-capsules`] | 111 | 24 December 2026 | Transport, speech, lasso, transparency and tapered capsules |
| [`engine/transport-speech-lasso-transparency-capsules-2`] | 115 | 24 December 2026 | The above with the dense hair scene and the status file |
| [`engine/transport-speech-lasso-transparency-capsules-smooth-lookup`] | 115 | 24 December 2026 | An experiment: hardware linear filtering with a two-slice bias, and an edge-aware blend |
| [`engine/transport-speech-lasso-transparency-capsules-paper`] | 116 | 24 December 2026 | An experiment: the published method whole (optical depth, linear splat, one filtered read) |
| [`pins/assembled-25471dd2`] | 5 | 18 December 2026 | The assembled tree this repository pins. One commit on an older base |
| [`work/engine-tools`] | 47 | 19 December 2026 | The nix build, WebTransport parity and the movie writers merged for tool builds |
| [`dev/4-8-main`] | 31 | 15 December 2026 | The repository's working base: the nix flake, a development shell, and the assembly system removed |
| [`dev/nix`], [`dev/nix-http3`] | 24, 31 | 19 December 2026 | The nix build with a shared compile cache, alone and with WebTransport |

Branches that only maintain the build, with one line each so that the list is complete: [`dev/blocklist-avx`]
(pins the processor baseline), [`dev/build-scripts`], [`dev/call-gui-input`], [`dev/ci-ar-response-file`],
[`dev/ci-fixes`], [`dev/d3d12-download-retry`], [`dev/lint-cleanup`], [`dev/lint-config`], [`dev/variants-resume`] (every
official build variant at both precisions), [`dev/citation`], [`dev/core-extension`] (binds one stop call),
[`dev/core-primitives`], [`dev/eigen`] (one vendored copy of a linear algebra library), [`dev/glslang`] and
[`dev/metal-cpp`] (one shared commit), [`dev/no-boot-logo`], [`dev/physics-3d`], [`dev/platform-macos`],
[`dev/scene-misc`], [`dev/server-rendering`], [`dev/witness-cpp`] (a vendored property-testing library).

### [`V-Sekai-fire/entities-godot`]

- **What it is.** The engine line before [`V-Sekai-fire/godot-4-8-stable`]. Every branch is under `archived/`, and
  each is one feature as it stood on the older base. Its releases are still the engine builds the client runs
  on.
- **Kind.** Engine, with archived engine branches.
- **State.** Archived on the host. Public. Last push 15 December 2026. 70 branches.
- **License.** The host reports MIT; the files agree.
- **Evidence.** Release [`v0.0.0-20261208040009-1437b1cd6e5a`] publishes build-information files beside each
  binary that state the options it was built with.
- **Where it meets this project.** [client](client.md) and [logic](logic.md); tasks [`client_flat`][plan],
  [`headset_bot`][plan] and [`pointing`][plan]. Brought in by pin: `.#client-engine-windows` fetches that release's Windows
  editor and export template. The C++ lasso the plan uses is its branch [`archived/lasso`].
- **Related.** [`V-Sekai-fire/godot-4-8-stable`], [`V-Sekai-fire/entities-assembly`], [`V-Sekai-fire/entities-zone`].

Archived branches that hold a feature no current branch carries, or an older form of one:

| Branch | What it holds | Serves |
|---|---|---|
| [`archived/lasso`] | The lasso as an engine module: a point database that ranks targets by distance and angle from a pointer, with hysteresis and a redirect by a stick flick. Lean proofs of input delivery sit beside it | `pointing`; [logic](logic.md) |
| [`archived/openxr-face-tracking`], [`archived/openxr-face-minimal-build`] | Face tracking through OpenXR | [avatars and props](avatars_and_props.md): expressions |
| [`archived/joint-limitation`], [`archived/limitations-4.8`], [`archived/composable-ik-primitive`] | Joint limits and a composable inverse-kinematics primitive | [`vrm_local`][plan]: arms that follow hands |
| [`archived/module-resonance-audio`], [`archived/resonance-audio`] | The older form of spatial audio | [`reverb_actor`][plan] |
| [`archived/module-pixel-stream`] | Streaming the engine's picture to a remote viewer | none on the plan's path |
| [`archived/predictive-bvh`] | The predictive bounding-volume hierarchy in the engine | [presence](presence.md) |
| [`archived/entity-packet-integral`], [`archived/engine-fabric-core`], [`archived/multiplayer-fabric`], [`archived/multiplayer-fabric-asset`], [`archived/fabric-0.1.0`] to [`archived/fabric-0.2.4`] | The earlier multiplayer line inside the engine: the integral entity packet, the fabric core and its asset module, by release | [entity packet](entity_packet.md) |
| [`archived/kimodo`], [`archived/motion-bricks`], [`archived/skin-tokens`], [`archived/pixal3d`], [`archived/rf-detr`], [`archived/vision-model`], [`archived/language-model`], [`archived/ggml`] | Machine-learning models as engine modules, later moved out into guests | none on the plan's path |
| [`archived/cineform`], [`archived/cineform-movie-writer`], [`archived/movie-writer-async-readback`], [`archived/native-media-web`] | Recording and playback | recording a session |
| [`archived/module-sandbox`], [`archived/sandbox`], [`archived/sandbox-before-upgrade`], [`archived/vsk-sandbox-4.7`] | The sandbox module at earlier points | guests |
| [`archived/double-precision-mobile`], [`archived/mobile-double-view-precision-97dab7a6`] | Double precision in the mobile renderer | a headset that runs the client itself |
| [`archived/game`], [`archived/module-game`] | A game module | none |

The remaining `archived/*` branches are formatting, citation and build branches.

### [`V-Sekai-fire/entities-godot-4-8`], [`V-Sekai-fire/entities-godot-4.7`], [`V-Sekai-fire/entities-zone`], [`V-Sekai-fire/entities-assembly`]

- **What they are.** Three more engine trees and the tool that made them. `entities-godot-4-8` holds bug fixes
  backported to 4.8, one to a branch. `entities-godot-4.7` is 4.7 with the same kind of fixes and no feature.
  `entities-zone` holds the assembled double-precision engine as release tags. `entities-assembly` is the recipe
  and the driver that merged feature branches into one branch and published it.
- **Kind.** Engine; tool.
- **State.** `entities-godot-4-8` open, last push 27 November 2026. The other three are archived on the host,
  last pushes between 25 November and 6 December 2026. All public.
- **License.** The host reports MIT for each; the files agree.
- **Evidence.** Their own workflows.
- **Where they meet this project.** Referenced only. The assembly method is replaced by plain merges on
  `engine/*` branches; the backports matter when the client's engine moves.
- **Related.** [`V-Sekai-fire/godot-4-8-stable`].

### [`V-Sekai-archive/multiplayer-fabric-godot-archived`]

- **What it is.** The feature branches of the engine line before [`V-Sekai-fire/entities-godot`].
- **Kind.** Engine, with archived engine branches.
- **State.** Archived line; the repository itself is open on the host. Public. Last push 13 June 2026.
- **License.** The host reports MIT.
- **Evidence.** Not read.
- **Where it meets this project.** Referenced only. It holds the first forms of features that have a current
  branch ([`archived/lasso`][4cb5eb7b1a5d91778dd0585bd1c9d4c6c04d77d3], [`archived/speech`], [`archived/spatial-audio`], [`archived/spatial-audio-server`],
  [`archived/tapered-capsule-shape`], [`archived/module-http3`], [`archived/predictive-bvh`][0c08b81d43e846e874b93b5a50fb0fb7beafb5c3]), and two that have
  none: [`archived/module-openvr`] and [`archived/vulkan-video`].
- **Related.** [`V-Sekai-fire/entities-godot`].

### [`V-Sekai/godot`], [`V-Sekai/world-godot`], [`V-Sekai/world-build`], [`V-Sekai/world-grid`], [`V-Sekai/world-grid-tools`], [`V-Sekai/vsk-merge`]

- **What they are.** The community organisation's engine line: a fork of the engine, the build repositories for
  its editor, the grid engine line and its build harness, and the scripts that merged branches into one.
- **Kind.** Engine; tool.
- **State.** `godot` last pushed 9 November 2026. `world-godot`, `world-build` and `world-grid` are archived on
  the host. All public.
- **License.** The host reports MIT for each.
- **Evidence.** Their own workflows.
- **Where they meet this project.** Referenced only. Nothing of them is in this tree.
- **Related.** [`V-Sekai/v-sekai-game`].

## Rendering

### [`V-Sekai-fire/entities-order-independent-transparency`]

- **What it is.** A test project that draws the engine's froxel transparency on overlapping boxes and hair
  strands and compares it with sorted blending.
- **Kind.** Tool: a test stack for an engine branch.
- **State.** Experiment with a recorded result. Public. Last push 13 November 2026.
- **License.** The host reports Apache-2.0; the root license file is MIT text. The two disagree, so read the
  files before reuse.
- **Evidence.** Its own scripted comparison.
- **Where it meets this project.** [client](client.md). Referenced only. It needs an engine from
  [`dev/order-independent-transparency`].
- **Related.** [`V-Sekai-fire/godot-4-8-stable`].

### [`V-Sekai-fire/entities-godot-toon-shaders`], [`V-Sekai/Godot-MToon-Shader`]

- **What they are.** Toon shaders for avatars. The first holds ports with editor inspectors and one map of
  parameters that carries a material's settings from one shader to another. The second is the port of the
  VRM toon shader that the VRM add-on uses.
- **Kind.** Add-on.
- **State.** Open. Public. Last pushes 1 November 2026 and 8 July 2026.
- **License.** The host does not recognise the first's license; its root file is MIT text. The second is MIT.
- **Evidence.** None recorded in the files read.
- **Where they meet this project.** [avatars and props](avatars_and_props.md) and [client](client.md); task
  [`vrm_local`][plan]. The second is in this tree as [`client/addons/Godot-MToon-Shader`], from
  [`V-Sekai-fire/godot-vrm`]. The first is referenced only; bringing it in is a copy of one shader directory.
- **Related.** [`V-Sekai-fire/godot-vrm`].

### Smaller rendering work, one line each

- [`V-Sekai/godot_planar_reflection`][]: an add-on for portals and mirrors that work in a headset. MIT. Last push
  18 April 2025.
- [`V-Sekai/godot_xr_vignette`][]: a tunneling shader for comfort in a headset. Apache-2.0. Last push 25 January
  2025.
- [`V-Sekai/godot-mtlx`], [`V-Sekai/godot-materialx`], [`V-Sekai/mtlx_json_converter`][]: MaterialX in the engine, as a
  module fork, a converter to visual shaders, and a converter to JSON. MIT.
- [`V-Sekai-archive/contract-vsekai-materialx`], [`V-Sekai-archive/contract-materialx-shaders-lean`][]: physically
  based, toon and vector-outline shading as stock MaterialX nodes emitted to a shading language from Lean.
  Apache-2.0 and MIT. Last pushes October 2026. These bear on [the geometric IR](geometric_ir.md), which names
  the vector outline renderer.
- [`V-Sekai-fire/interactor-slughorn`][]: a fork-like copy of a vector outline text renderer for a scene graph. MIT.
- [`V-Sekai-fire/contract-cineform-movie-writer`][]: an extension that records the engine's frames to a wavelet
  intermediate codec. Archived. The host reports Apache-2.0; the root file is MIT text.
- [`V-Sekai/godot_vat3`], [`V-Sekai/godot-seurat`], [`V-Sekai/seurat`][]: vertex animation textures, and an editor plugin
  and a fork of a scene simplification tool that turns a complex scene into a few textured quads for a fixed
  viewing region. MIT, MIT and Apache-2.0.

## Splats, impostors and level of detail

### [`V-Sekai-archive/entities-godot-3dgs`]

- **What it is.** An editor add-on that loads Gaussian splats from glTF with the `KHR_gaussian_splatting`
  extension and draws each splat as a quad with one spatial shader.
- **Kind.** Add-on.
- **State.** Experiment. Public. Last push 14 October 2026. Three branches: `main`, `screen-quad-renderer`
  (a brute-force sort and an eye offset, not merged), and [`dev/splat-webgpu-varyings`].
- **License.** The host reports MIT; the root file is MIT text. The shader's comments show that it was adapted
  from a viewer the files do not name, so the license of that source is not verified.
- **Evidence.** None: no test, and no stereo test.
- **Where it meets this project.** [presence](presence.md) (distant scenery) and [interop](interop.md).
  Referenced only. Not ready: `main` does not sort splats, reads scale as a logarithm where the ratified
  extension says linear, takes its focal length once at import, and targets the compatibility renderer while
  the client is on the forward renderer. Bringing it in takes a sort, the scale fix, a live camera, and a
  stereo check.
- **Related.** [`V-Sekai-archive/3dgs-ply2gltf`] (a fork of a converter from splat point files to glTF),
  [`V-Sekai-archive/godot-gaussian-splatting`] (an archived fork of a third party's renderer).

### [`V-Sekai-fire/interactor-impostor-guest`]

- **What it is.** A reader and renderer for a third party's box impostor captures: a few oriented boxes, each
  with six face images of color and depth, drawn by a shader that marches the depth inside the box and writes
  true depth, so the impostor is lit and shadowed. It does not make captures.
- **Kind.** Guest program for the engine's sandbox module. It is not a FlowRV guest for the authority.
- **State.** Experiment. Public. Last push 22 December 2026. One branch, no release.
- **License.** The host reports MIT; the files agree, and one source file is under MIT and Apache-2.0 together.
  The tool that makes captures is not in the format's published source, so captures come from that third
  party's service: this is a dependency with no license to run it oneself.
- **Evidence.** Its own check script runs native, headless and rendering tests with planted controls and
  mutated shaders. Its README says no build is made by a workflow, no ELF is shipped, and the stereo path is
  written and not tested on a headset.
- **Where it meets this project.** [presence](presence.md), halo 1 and halo 2. Referenced only. A capture is
  one frozen pose, so it suits props and scenery, not a moving avatar. Bringing it in takes a way to make
  captures that the project may run, and the sandbox module in the client's engine.
- **Related.** [`V-Sekai-fire/interactor-remesh-guest`], [`V-Sekai-archive/godot-imposter`].

### [`V-Sekai-fire/interactor-remesh-guest`]

- **What it is.** A voxel remesher, a simplifier and a level-of-detail chain builder for avatar meshes, on
  flat arrays.
- **Kind.** Guest program for the engine's sandbox module.
- **State.** Open. Public. Last push 22 November 2026.
- **License.** The host reports MIT; the root file agrees.
- **Evidence.** Not read beyond the README.
- **Where it meets this project.** [presence](presence.md) and [avatars and props](avatars_and_props.md). An
  avatar loaded at run time gets no levels of detail from the engine's glTF loader, so this is where they
  would come from. Referenced only.
- **Related.** [`V-Sekai-fire/interactor-bake-guest`].

### Smaller level-of-detail work, one line each

- [`V-Sekai-archive/godot-imposter`][]: a fork of an octahedral impostor baker for the engine. MIT. Last push
  21 September 2024.
- [`V-Sekai-archive/three-nanite`][]: a fork of a virtualized geometry experiment for the web. MIT.
- [`V-Sekai-archive/godot-mesh_lod-module`][]: an archived fork of a level-of-detail module from before the engine
  had its own. MIT.

### Studied, not adopted

A third party's project that binds Gaussian splats to a VRM skeleton was studied on 23 December 2026. It is not
the organisations' work and is not adopted. The reasons: its container is its own format and not the ratified
glTF extension; it carries no expressions; the avatar is made from a scan of a real person, which is not how
the atelier makes a character; and its sample assets are outside its code's license.

[0c08b81d43e846e874b93b5a50fb0fb7beafb5c3]: https://github.com/V-Sekai-archive/multiplayer-fabric-godot-archived/tree/0c08b81d43e846e874b93b5a50fb0fb7beafb5c3
[4cb5eb7b1a5d91778dd0585bd1c9d4c6c04d77d3]: https://github.com/V-Sekai-archive/multiplayer-fabric-godot-archived/tree/4cb5eb7b1a5d91778dd0585bd1c9d4c6c04d77d3
[`780382cd0c1f`]: https://github.com/V-Sekai-fire/godot-4-8-stable/commit/780382cd0c1f1ab873a8af5a150882c0aba754ee
[`archived/cineform-movie-writer`]: https://github.com/V-Sekai-fire/entities-godot/tree/b0a3d6d1a38a1506a19fc8a2a96005693e0b3273
[`archived/cineform`]: https://github.com/V-Sekai-fire/entities-godot/tree/c826a87b79d3613cf8dff42133cc5d830c6485cc
[`archived/composable-ik-primitive`]: https://github.com/V-Sekai-fire/entities-godot/tree/1b0a69eeddc9dc08a57cd0bf94f1700e29e937fb
[`archived/double-precision-mobile`]: https://github.com/V-Sekai-fire/entities-godot/tree/c00ee8e36c4c4eb68929f1afd593a861bddd6692
[`archived/engine-fabric-core`]: https://github.com/V-Sekai-fire/entities-godot/tree/ae9f51a5b93ee5e5b2218b6d336960fe02fa3757
[`archived/entity-packet-integral`]: https://github.com/V-Sekai-fire/entities-godot/tree/ee25e38b3f1ee943e9d38e12c3cf75644e971f07
[`archived/fabric-0.1.0`]: https://github.com/V-Sekai-fire/entities-godot/tree/af5dc1898d84c6920a6cff6c183710ee0d69be6c
[`archived/fabric-0.2.4`]: https://github.com/V-Sekai-fire/entities-godot/tree/2aa2f29ddfaf5fb4d05174172faa2aab97e2bb3a
[`archived/game`]: https://github.com/V-Sekai-fire/entities-godot/tree/20bfebcb304dc491b4de73a4798110d4f66b943f
[`archived/ggml`]: https://github.com/V-Sekai-fire/entities-godot/tree/c0a055f3047dc7c51a791c0d6bc1d6fbeeb7044d
[`archived/joint-limitation`]: https://github.com/V-Sekai-fire/entities-godot/tree/9e498f10d43fcf694ad14aec80cf685b71277247
[`archived/kimodo`]: https://github.com/V-Sekai-fire/entities-godot/tree/ffa08d6314abb7cfdd304269d43ff26d0487d4c9
[`archived/language-model`]: https://github.com/V-Sekai-fire/entities-godot/tree/9b6f468325756fbdda11ef9915f12581230fa3f4
[`archived/lasso`]: https://github.com/V-Sekai-fire/entities-godot/tree/f7bf876a183ecd45e8c8869a7e26dd3892f2e140
[`archived/limitations-4.8`]: https://github.com/V-Sekai-fire/entities-godot/tree/7588b35b4edd016436c1c763dd0b9ccff829fe14
[`archived/mobile-double-view-precision-97dab7a6`]: https://github.com/V-Sekai-fire/entities-godot/tree/01796fe1a704d45c6dec110dddbbdd2376a773e7
[`archived/module-game`]: https://github.com/V-Sekai-fire/entities-godot/tree/d5492729e20ceb087f946e1f1734a783f56ce3c8
[`archived/module-http3`]: https://github.com/V-Sekai-archive/multiplayer-fabric-godot-archived/tree/8d1b36e4a4d04d37ad25dc54d6e8fa295c84882a
[`archived/module-openvr`]: https://github.com/V-Sekai-archive/multiplayer-fabric-godot-archived/tree/92ae009b711335ee4eec4fbba784c22d69337c99
[`archived/module-pixel-stream`]: https://github.com/V-Sekai-fire/entities-godot/tree/142545c52d4189b021ae76bc624ba08863f843fc
[`archived/module-resonance-audio`]: https://github.com/V-Sekai-fire/entities-godot/tree/fb80ac8c3788cafa9d3b3b4ce8e98f5903a11191
[`archived/module-sandbox`]: https://github.com/V-Sekai-fire/entities-godot/tree/88a36ed8794b64ff2f68f2fa24131e75c68d3ac6
[`archived/motion-bricks`]: https://github.com/V-Sekai-fire/entities-godot/tree/c5939056b672314447fdde70f5adb56327f3110c
[`archived/movie-writer-async-readback`]: https://github.com/V-Sekai-fire/entities-godot/tree/d37eac92cbb1051c9bbe9dbda71ebb50fc357c60
[`archived/multiplayer-fabric-asset`]: https://github.com/V-Sekai-fire/entities-godot/tree/a4d7a35965239bf927d7c54f601e97608ad78e5a
[`archived/multiplayer-fabric`]: https://github.com/V-Sekai-fire/entities-godot/tree/b165a61728960df0f7437ff78e8595d4c3baa1ce
[`archived/native-media-web`]: https://github.com/V-Sekai-fire/entities-godot/tree/a49bf881288688d49bb637cb4bf4514093a07756
[`archived/openxr-face-minimal-build`]: https://github.com/V-Sekai-fire/entities-godot/tree/6661e760a6a9edb0e85c0c7d1c6b19af1626736a
[`archived/openxr-face-tracking`]: https://github.com/V-Sekai-fire/entities-godot/tree/e02866e59e9d4ac0beeb4db0bac511921d48f87a
[`archived/pixal3d`]: https://github.com/V-Sekai-fire/entities-godot/tree/f2e59ad0f28f5b3b5da8fd86980d5a2e063db980
[`archived/predictive-bvh`]: https://github.com/V-Sekai-fire/entities-godot/tree/025c9000d66d4be7bf8b2b64cc9c24ecc9ebc45d
[`archived/resonance-audio`]: https://github.com/V-Sekai-fire/entities-godot/tree/b80101007a8d82a243b17a20672446fe65c214fc
[`archived/rf-detr`]: https://github.com/V-Sekai-fire/entities-godot/tree/1fa7dcd9d2353379c44161fc20db8de2b2e66426
[`archived/sandbox-before-upgrade`]: https://github.com/V-Sekai-fire/entities-godot/tree/ecee46407c6074f8e0b77c2d869190f756321953
[`archived/sandbox`]: https://github.com/V-Sekai-fire/entities-godot/tree/34225c63f3c015d01c2abba71caccca3f13834ae
[`archived/skin-tokens`]: https://github.com/V-Sekai-fire/entities-godot/tree/a29f6f6bfaff5796924d0275894c8e6d3ac9d798
[`archived/spatial-audio-server`]: https://github.com/V-Sekai-archive/multiplayer-fabric-godot-archived/tree/3da546bddd1f03ae715f9b5c5715d0c5fe45f7c7
[`archived/spatial-audio`]: https://github.com/V-Sekai-archive/multiplayer-fabric-godot-archived/tree/9d0f77914b480a1273304f7388fa88ad8312eac8
[`archived/speech`]: https://github.com/V-Sekai-archive/multiplayer-fabric-godot-archived/tree/5f640a082a720e202c697859828a8f85ec23d897
[`archived/tapered-capsule-shape`]: https://github.com/V-Sekai-archive/multiplayer-fabric-godot-archived/tree/6d88ebde3a9a4429a648f7ddbad41eb5bbf62544
[`archived/vision-model`]: https://github.com/V-Sekai-fire/entities-godot/tree/a5a65c39dd861897468c9c9438193cc88152eae9
[`archived/vsk-sandbox-4.7`]: https://github.com/V-Sekai-fire/entities-godot/tree/8f6a95c30c9a20b85f3cc9e4d804dacca169e5a8
[`archived/vulkan-video`]: https://github.com/V-Sekai-archive/multiplayer-fabric-godot-archived/tree/245a9e49cb38df9a17014b1c31c11e38bc2f5f51
[`client/addons/Godot-MToon-Shader`]: https://github.com/V-Sekai-fire/godot-vrm/tree/dfadba0dfb11ea39d53f667d7613bc8c7aa9bcd2/addons/Godot-MToon-Shader "carried from V-Sekai-fire/godot-vrm"
[`dev/4-8-main`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/7d1b2084bae98d5b0cd208d15b0ce2c24ca9c1f4
[`dev/assets`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/358a0f746fd2a65cf7f62b4ab496b4c771987cd2
[`dev/blocklist-avx`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/8120ed2579695230ee36b15b6cb51a3a65a35623
[`dev/build-scripts`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/1c4a028b32683504634474a4b4a27b8b60e7200a
[`dev/call-gui-input`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/3cb6c81c4d090491d0e54d61449a4df5a0aa0422
[`dev/cassie`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/44cc2cf6748dc833521eaab74139f14fb3b49656
[`dev/ci-ar-response-file`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/142fca0bddd9b478cd5f671e28bbd94ec72b9610
[`dev/ci-fixes`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/3a1f7ba664cda744aaf5e0091a4eb38773a50276
[`dev/citation`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/7593b7fa3408157b6915d86bb639da5c43eab667
[`dev/core-extension`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/f08b5d6058a20493df93bd1521d0a0a6d7a01ef9
[`dev/core-primitives`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/f827fa43cac43bca62beb775fb8866fc9c133192
[`dev/csg-vertex-attributes`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/cc4595843c90bccc1812db2145b62269d4d2490d
[`dev/csg`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/8b812174fb4cc1a12b7d379fcc7ef8f7be186869
[`dev/d3d12-download-retry`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/9418706f56b788880355765a4339c0ab8587824c
[`dev/double-release-no-fdb-link-gate`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/2125a176574b4ed0b16eb6aaa447e579bf439ad5
[`dev/double-release`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/4422d1fc7077757717b4574c04c7e8044d654a06
[`dev/eigen`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/07b7900fe127dcaf5dfc54ff2e42be3e54f0be49
[`dev/glslang`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/a59bfead6008f44001534d6a434e5f374b6a7e52
[`dev/gltf-parallel-image-decode`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/c7efc9ed6e7a886e884f9ee7ed0f0f53ac63e37a
[`dev/http3-native-parity`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/8e3b2802d24942337d54d3f18357fe71a8a4e795
[`dev/http3`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/7c4f4ab40c8ebdc9a8442706820baaf52bdb7b2e
[`dev/keychain`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/9aa7c33780274a2fa177f77ccc8862a51fc6a04c
[`dev/language-model`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/282277bb23c6587f8f97290d8255522c251d9df7
[`dev/libriscv-madvise-guard`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/fa0a83b7613f4ea16ed27204d391e3a47e0b8b97
[`dev/lint-cleanup`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/42464bea768959f091f3122cb969a837b4910d39
[`dev/lint-config`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/9aa71778cb9dbfde79467184bef2423bc582d6a1
[`dev/lottie`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/decf8314e85ac14998ffeadb4f7f471db232096f
[`dev/mcp`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/4cab85dbcda6fa1727138361c12affdec92b1b8e
[`dev/metal-cpp`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/a59bfead6008f44001534d6a434e5f374b6a7e52
[`dev/movie-writer-ffmpeg-nut`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/6ba74256a410590270e43f27628a3c32690b4a93
[`dev/movie-writer-readback`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/fea2d17bc12425676b5783d03825c07894de0c7d
[`dev/native-media`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/6882bca686e8c3a3a7b0dfaa62bdd6e39a3fb3f2
[`dev/nix-http3`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/e9d52e8f8266c4a4648a70b4d1df482ec6781199
[`dev/nix`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/86cb386fdcf52e98f947533304002499e54a4c07
[`dev/no-boot-logo`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/2cb3aa756dc2f4286419b53afe3ae28009968468
[`dev/oit-compat`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/9eb2cc3bd21506d1f7d80c3b61b884b9dbe9bfc7
[`dev/open-telemetry`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/a13b0329f3c859abfa84e67a9ec17642c8697290
[`dev/order-independent-transparency`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/fcd657dca191e8ea060d417efa9fa868381f88c8
[`dev/physics-3d`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/2b90c64a9a175053beabeb92d943cfd68c4fb7d8
[`dev/platform-macos`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/bfa79ffe7bcff1cb0c8a8e0709890a3ca5bfb633
[`dev/platform-web`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/844f4b099e7a89a90720a7589bafc931ba77ace0
[`dev/resource-loading`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/869f32734eea9c36b83840f63fb6bb7df8676d08
[`dev/resource-whitelist`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/78c19dcdf57432dd28c3c051ea37eeab521abf73
[`dev/sandbox`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/3ced78d99d053d1b5b12acd1c8e685c581b2576b
[`dev/scene-misc`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/941f48e6eb1e5c7a68272e73a401e633e5d1f7d5
[`dev/server-rendering`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/5154c3f2f8b10461d6c342a5eba44219e731e6ba
[`dev/shader-templates-oit`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/f7b096472bd6226f9eb7804f33a089394061120d
[`dev/shader-templates`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/d44c1ed09d36de934fa85bfa5373da9a059b1978
[`dev/spatial-audio`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/8bd7c05733bf5e97402bf18b3e9374a98579b813
[`dev/speech`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/2adfe24488252c7e37c4f0f13635bf46445cc25d
[`dev/splat-webgpu-varyings`]: https://github.com/V-Sekai-archive/entities-godot-3dgs/tree/1ccf1ac9a4b35d18b8fd6686df8dc17aedd7418c
[`dev/sqlite`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/0d79fa0f94d303004a1d06fde4d0730f69ebbe8c
[`dev/tapered-capsules`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/381d8b7410b0648a713b8d9b6ba8e37f5c0552a1
[`dev/tests`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/dd3ff7125b05d84f928f15ced7f1d07df2131ead
[`dev/variants-resume`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/621ca52490d37489d8c72bd9d2f93e03540af53d
[`dev/web-template-flake-build`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/e274f0a646833d82f086cf20a903162b8b98fb2b
[`dev/web-template-flake`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/ef9ee9fd84945409c9c014d786563d8821b59087
[`dev/webgpu`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/e2c725f8706a43b21620812370e5744bf55f4685
[`dev/witness-cpp`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/4bff92312f50b2b9db6878e060b6274f499e39d9
[`dev/xatlas-true-rotation`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/5febe7d99c93b6b0caffc626b03144245910a569
[`dev/xr-grid`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/52479da6debcb7d3dbb42e2f807ae7a0ccc94fd2
[`engine/transport-speech-lasso-first`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/74e07582f18d7cd0cc4e1373a500aa8a831d4ac4
[`engine/transport-speech-lasso-transparency-bilinear`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/bd75c7a74a111ff213dae9572d1e65e4b9f41144
[`engine/transport-speech-lasso-transparency-capsules-2`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/2f0795f5b226e00af2a628bffcea62cbd31bbb42
[`engine/transport-speech-lasso-transparency-capsules-paper`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/4902139275ef48a334c84a17eccf11df8165c6e6
[`engine/transport-speech-lasso-transparency-capsules-smooth-lookup`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/1c17af5a180301839e3eeea4abb6a70d507f4860
[`engine/transport-speech-lasso-transparency-capsules`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/2fbc8e51a4f4a6d52740d23bcce8754d703bb6f8
[`engine/transport-speech-lasso-transparency-raster-only`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/2a100d05699afb80bc53b01eeb03b099764e12e3
[`engine/transport-speech-lasso-transparency`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/329bf53e1417332430849cda9688ef0fb6ac2562
[`engine/transport-speech-lasso`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/74e07582f18d7cd0cc4e1373a500aa8a831d4ac4
[`pins/assembled-25471dd2`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/780382cd0c1f1ab873a8af5a150882c0aba754ee
[`thirdparty/`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/6b1d9928daae3867beddb1110a99468b4b09cf34/thirdparty
[`V-Sekai-archive/3dgs-ply2gltf`]: https://github.com/V-Sekai-archive/3dgs-ply2gltf
[`V-Sekai-archive/contract-materialx-shaders-lean`]: https://github.com/V-Sekai-archive/contract-materialx-shaders-lean
[`V-Sekai-archive/contract-vsekai-materialx`]: https://github.com/V-Sekai-archive/contract-vsekai-materialx
[`V-Sekai-archive/entities-godot-3dgs`]: https://github.com/V-Sekai-archive/entities-godot-3dgs
[`V-Sekai-archive/godot-gaussian-splatting`]: https://github.com/V-Sekai-archive/godot-gaussian-splatting
[`V-Sekai-archive/godot-imposter`]: https://github.com/V-Sekai-archive/godot-imposter
[`V-Sekai-archive/godot-mesh_lod-module`]: https://github.com/V-Sekai-archive/godot-mesh_lod-module
[`V-Sekai-archive/lasso`]: https://github.com/V-Sekai-archive/lasso
[`V-Sekai-archive/multiplayer-fabric-godot-archived`]: https://github.com/V-Sekai-archive/multiplayer-fabric-godot-archived
[`V-Sekai-archive/three-nanite`]: https://github.com/V-Sekai-archive/three-nanite
[`V-Sekai-fire/contract-cineform-movie-writer`]: https://github.com/V-Sekai-fire/contract-cineform-movie-writer
[`V-Sekai-fire/entities-assembly`]: https://github.com/V-Sekai-fire/entities-assembly
[`V-Sekai-fire/entities-godot-4-8`]: https://github.com/V-Sekai-fire/entities-godot-4-8
[`V-Sekai-fire/entities-godot-4.7`]: https://github.com/V-Sekai-fire/entities-godot-4.7
[`V-Sekai-fire/entities-godot-toon-shaders`]: https://github.com/V-Sekai-fire/entities-godot-toon-shaders
[`V-Sekai-fire/entities-godot`]: https://github.com/V-Sekai-fire/entities-godot
[`V-Sekai-fire/entities-order-independent-transparency`]: https://github.com/V-Sekai-fire/entities-order-independent-transparency
[`V-Sekai-fire/entities-zone`]: https://github.com/V-Sekai-fire/entities-zone
[`V-Sekai-fire/godot-4-8-stable`]: https://github.com/V-Sekai-fire/godot-4-8-stable
[`V-Sekai-fire/godot-vrm`]: https://github.com/V-Sekai-fire/godot-vrm
[`V-Sekai-fire/hidama-cube-sandbox`]: https://github.com/V-Sekai-fire/hidama-cube-sandbox
[`V-Sekai-fire/interactor-bake-guest`]: https://github.com/V-Sekai-fire/interactor-bake-guest
[`V-Sekai-fire/interactor-impostor-guest`]: https://github.com/V-Sekai-fire/interactor-impostor-guest
[`V-Sekai-fire/interactor-remesh-guest`]: https://github.com/V-Sekai-fire/interactor-remesh-guest
[`V-Sekai-fire/interactor-slughorn`]: https://github.com/V-Sekai-fire/interactor-slughorn
[`V-Sekai-fire/interactor-voice-guest`]: https://github.com/V-Sekai-fire/interactor-voice-guest
[`V-Sekai/godot-materialx`]: https://github.com/V-Sekai/godot-materialx
[`V-Sekai/godot-mtlx`]: https://github.com/V-Sekai/godot-mtlx
[`V-Sekai/Godot-MToon-Shader`]: https://github.com/V-Sekai/Godot-MToon-Shader
[`V-Sekai/godot-seurat`]: https://github.com/V-Sekai/godot-seurat
[`V-Sekai/godot_planar_reflection`]: https://github.com/V-Sekai/godot_planar_reflection
[`V-Sekai/godot_vat3`]: https://github.com/V-Sekai/godot_vat3
[`V-Sekai/godot_xr_vignette`]: https://github.com/V-Sekai/godot_xr_vignette
[`V-Sekai/godot`]: https://github.com/V-Sekai/godot
[`V-Sekai/mtlx_json_converter`]: https://github.com/V-Sekai/mtlx_json_converter
[`V-Sekai/seurat`]: https://github.com/V-Sekai/seurat
[`V-Sekai/v-sekai-game`]: https://github.com/V-Sekai/v-sekai-game
[`V-Sekai/vsk-merge`]: https://github.com/V-Sekai/vsk-merge
[`V-Sekai/world-build`]: https://github.com/V-Sekai/world-build
[`V-Sekai/world-godot`]: https://github.com/V-Sekai/world-godot
[`V-Sekai/world-grid-tools`]: https://github.com/V-Sekai/world-grid-tools
[`V-Sekai/world-grid`]: https://github.com/V-Sekai/world-grid
[`v0.0.0-20261208040009-1437b1cd6e5a`]: https://github.com/V-Sekai-fire/entities-godot/releases/tag/v0.0.0-20261208040009-1437b1cd6e5a
[`wip/mcp-cpp-migration`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/7f7f1b3e6d855371ab3aaa44bfc6e1fd278c8b2f
[`work/engine-tools`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/0f99dd66cf4ecd6b2f26841cd576e6714e2227fd
[`work/hddagi-port`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/7cf2e61de061a577cf32629504dfb3a2fa261178
[plan]: CORE.md#countermeasures-and-plan

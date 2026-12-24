# Prior art: engine and rendering, splats, impostors and level of detail

This page says what engine and rendering work exists in the organisations' other public repositories, so that a
task of the plan in [CORE.md](CORE.md) starts from it instead of making it again. It is part of
[prior art](prior_art.md), which gives the shape of an entry and how the repositories were read.

State: a catalogue, not a contract. Read on 23 December 2026 from the public interface of the host, without a
sign-in. Nothing here was built or run for this page. "Evidence" is what a repository's own files record.

## The engine line

### `V-Sekai-fire/godot-4-8-stable`

- **What it is.** The organisation's line of the Godot engine at 4.8. `master` is the upstream 4.8 release with
  no change. Each feature is a branch of its own on top of it, and an `engine/*` branch is several features
  merged for one build.
- **Kind.** Engine, with one engine branch for each feature (the table below).
- **State.** Active. Public. Last push 24 December 2026. 69 branches, no release tag.
- **License.** The host reports MIT, and the root license file is the engine's MIT text. Each vendored library
  keeps its own license under `thirdparty/`; the ones a branch adds are named in the table's notes.
- **Evidence.** The engine's own unit tests and workflows. The branches for transparency carry their own test
  scenes and a status file. Nothing on a feature branch is checked by this repository's gates.
- **Where it meets this project.** [client](client.md), [voice](voice.md), [logic](logic.md) and
  [avatars and props](avatars_and_props.md); tasks `engine_build`, `pointing`, `speech_actor`, `reverb_actor`
  and `tapered_capsule_collider`. Brought in by pin only: the flake fetches the commit
  `780382cd0c1f` (branch `pins/assembled-25471dd2`) as `.#godot-engine-source`, and that tree has no speech,
  no spatial audio and no WebTransport module. A build from an `engine/*` branch is what `engine_build` needs:
  a pin of that branch's commit and a build of it for the client's platform.
- **Related.** `V-Sekai-fire/entities-godot`, `V-Sekai-fire/hidama-cube-sandbox`,
  `V-Sekai-fire/interactor-voice-guest`, `V-Sekai-archive/lasso`.

Every branch below has the same kind (engine branch), the same license (MIT with the vendored libraries' own),
and is public. "Commits" counts the commits the branch has that `master` lacks; nine of them on most branches
are shared build and workflow commits. The date is the last commit on the branch.

Branches that add a feature the plan can use:

| Branch | Commits | Last commit | What it adds | Serves |
|---|---|---|---|---|
| `dev/speech` | 46 | 15 December 2026 | The speech module: capture, resampling, echo cancellation, noise suppression with voice detection, Opus encoding at 48 kHz in 20 ms frames, a jitter buffer and playback for each speaker. It vendors Opus 1.6.1 (BSD-3-Clause), a resampler (BSD-2-Clause), a noise suppressor (BSD-3-Clause) and an echo canceller whose license entry was not found in the branch's third-party list | `speech_actor`, `voice_heard`; [voice](voice.md) |
| `dev/spatial-audio` | 24 | 15 December 2026 | Spatial audio in the audio server: a bus type that sends each 3D voice through third-order ambisonics and a head-related transfer function, room nodes, and a baked reverb probe volume traced over the scene's triangles with an acoustic material for each. It vendors an ambisonics library (Apache-2.0), a linear algebra library (MPL-2.0 for the parts used) and a transform library (BSD-style) | `reverb_actor`; [voice](voice.md) |
| `dev/http3` | 5 | 15 December 2026 | The module for QUIC, HTTP/3 and WebTransport on native platforms and, on the web, through the browser's WebTransport. It vendors a QUIC library, a TLS library and a WebTransport frame codec | [transport](transport.md); the client's wire |
| `dev/http3-native-parity` | 7 | 19 December 2026 | `dev/http3` and two more commits: connect the WebTransport peer to a URL on native platforms, and end a session whose connection closes before it is accepted | [transport](transport.md) |
| `dev/order-independent-transparency` | 53 | 24 December 2026 | Order-independent transparency by a froxel grid of transmittance, with test scenes (crossing quads, a window behind a window, dense hair) and a status file that compares it with the published method it follows | [client](client.md): hair and glass on avatars |
| `dev/oit-compat` | 73 | 15 December 2026 | The same transparency for the compatibility renderer, with timings of the splat step on three machines | [client](client.md) |
| `dev/shader-templates` | 5 | 15 December 2026 | Shader templates in the rendering server | cel shading: a toon shader written once for every renderer |
| `dev/shader-templates-oit` | 41 | 15 December 2026 | Shader templates together with the transparency work | as the two above |
| `dev/tapered-capsules` | 4 | 15 December 2026 | Tapered capsule and tapered cylinder shapes and meshes | `tapered_capsule_collider`; [avatars and props](avatars_and_props.md) |
| `dev/csg` | 4 | 15 December 2026 | Patches to the CSG module | [the geometric IR](geometric_ir.md) |
| `dev/csg-vertex-attributes` | 5 | 15 December 2026 | A second UV set, color and skin weights carried through CSG booleans | [the geometric IR](geometric_ir.md); a skinned garment made by CSG |
| `dev/cassie` | 76 | 15 December 2026 | The 3D sketching module: pen strokes to a curve network and a surface | `build_and_party`; [build and party](build_and_party.md) |
| `dev/sandbox` | 18 | 15 December 2026 | The sandbox as an engine module, with an ELF resource saver | every sandbox-module guest; see [guests and logic](prior_art_guests.md) |
| `dev/libriscv-madvise-guard` | 9 | 15 December 2026 | The sandbox module and a fix to the guest's memory advice call | as above |
| `dev/xr-grid` | 19 | 15 December 2026 | Engine changes for the XR grid interaction tool | [client](client.md) |
| `dev/gltf-parallel-image-decode` | 4 | 15 December 2026 | The images of a glTF file decoded on the worker threads | [interop](interop.md): a faster avatar load |
| `dev/webgpu` | 109 | 15 December 2026 | A WebGPU rendering driver | a client in a browser |
| `dev/web-template-flake`, `dev/web-template-flake-build` | 110, 11 | 15 December 2026 | Web export templates built from a nix flake, refused without WebGPU | a client in a browser |
| `dev/platform-web` | 6 | 15 December 2026 | Web build fixes for exceptions and threads | a client in a browser |
| `dev/double-release`, `dev/double-release-no-fdb-link-gate` | 32, 18 | 15 December 2026 | Double-precision builds and their release workflow, and a check that the editor starts without the database client library | the client is double precision |
| `dev/mcp`, `wip/mcp-cpp-migration` | 1, 4 | 15 December 2026 | A bridge that lets an agent inspect and drive the editor and a running project | `stand_ins`; a bot that reads the scene |
| `dev/open-telemetry` | 12 | 15 December 2026 | A telemetry module with a write-ahead log | measurement of a session |
| `dev/sqlite` | 31 | 15 December 2026 | An SQLite module, with the database's own file layer taken out again | local storage in the client |
| `dev/keychain` | 10 | 15 December 2026 | Access to the operating system's secret store | `sign_in_real`: a session token kept on the device |
| `dev/resource-whitelist`, `dev/resource-loading`, `dev/tests` | 12, 6, 5 | 15 December 2026 | A whitelist on resource loading, with tests against embedded null bytes | [interop](interop.md): loading a file a stranger made |
| `dev/assets` | 31 | 15 December 2026 | The predictive bounding-volume hierarchy and the generated Morton code in the engine, with a tick harness | [presence](presence.md) |
| `dev/native-media`, `dev/movie-writer-readback`, `dev/movie-writer-ffmpeg-nut`, `dev/lottie` | 14, 7, 7, 13 | 15 December 2026 | Native video playback, movie recording with asynchronous readback and a second container, and a vector animation loader | recording a session; figures |
| `dev/language-model` | 44 | 15 December 2026 | A tensor runtime and a language model in the engine | none on the plan's path |
| `work/hddagi-port` | 32 | 19 December 2026 | An unfinished port of an upstream global illumination proposal onto 4.8, with unresolved conflicts | none yet: global illumination |
| `dev/xatlas-true-rotation` | 5 | 15 December 2026 | Lightmap charts turned instead of mirrored | baked scenes |

Branches that are merges of the above for one build:

| Branch | Commits | Last commit | What it is |
|---|---|---|---|
| `engine/transport-speech-lasso`, `engine/transport-speech-lasso-first` | 54 | 24 December 2026 | `dev/speech`, `dev/http3` and the lasso module on 4.8. The same commit under two names. This is the build the plan names for `engine_build` |
| `engine/transport-speech-lasso-transparency` | 105 | 24 December 2026 | The above with order-independent transparency |
| `engine/transport-speech-lasso-transparency-raster-only` | 106 | 24 December 2026 | The above with the compute splat removed: the splat is rasterized only |
| `engine/transport-speech-lasso-transparency-bilinear` | 108 | 24 December 2026 | An experiment: the transmittance lookup blended across four neighboring tiles, with the dense hair scene to measure it |
| `engine/transport-speech-lasso-transparency-capsules` | 111 | 24 December 2026 | Transport, speech, lasso, transparency and tapered capsules |
| `engine/transport-speech-lasso-transparency-capsules-2` | 115 | 24 December 2026 | The above with the dense hair scene and the status file |
| `engine/transport-speech-lasso-transparency-capsules-smooth-lookup` | 115 | 24 December 2026 | An experiment: hardware linear filtering with a two-slice bias, and an edge-aware blend |
| `engine/transport-speech-lasso-transparency-capsules-paper` | 116 | 24 December 2026 | An experiment: the published method whole (optical depth, linear splat, one filtered read) |
| `pins/assembled-25471dd2` | 5 | 18 December 2026 | The assembled tree this repository pins. One commit on an older base |
| `work/engine-tools` | 47 | 19 December 2026 | The nix build, WebTransport parity and the movie writers merged for tool builds |
| `dev/4-8-main` | 31 | 15 December 2026 | The repository's working base: the nix flake, a development shell, and the assembly system removed |
| `dev/nix`, `dev/nix-http3` | 24, 31 | 19 December 2026 | The nix build with a shared compile cache, alone and with WebTransport |

Branches that only maintain the build, with one line each so that the list is complete: `dev/blocklist-avx`
(pins the processor baseline), `dev/build-scripts`, `dev/call-gui-input`, `dev/ci-ar-response-file`,
`dev/ci-fixes`, `dev/d3d12-download-retry`, `dev/lint-cleanup`, `dev/lint-config`, `dev/variants-resume` (every
official build variant at both precisions), `dev/citation`, `dev/core-extension` (binds one stop call),
`dev/core-primitives`, `dev/eigen` (one vendored copy of a linear algebra library), `dev/glslang` and
`dev/metal-cpp` (one shared commit), `dev/no-boot-logo`, `dev/physics-3d`, `dev/platform-macos`,
`dev/scene-misc`, `dev/server-rendering`, `dev/witness-cpp` (a vendored property-testing library).

### `V-Sekai-fire/entities-godot`

- **What it is.** The engine line before `V-Sekai-fire/godot-4-8-stable`. Every branch is under `archived/`, and
  each is one feature as it stood on the older base. Its releases are still the engine builds the client runs
  on.
- **Kind.** Engine, with archived engine branches.
- **State.** Archived on the host. Public. Last push 15 December 2026. 70 branches.
- **License.** The host reports MIT; the files agree.
- **Evidence.** Release `v0.0.0-20261208040009-1437b1cd6e5a` publishes build-information files beside each
  binary that state the options it was built with.
- **Where it meets this project.** [client](client.md) and [logic](logic.md); tasks `client_flat`,
  `headset_bot` and `pointing`. Brought in by pin: `.#client-engine-windows` fetches that release's Windows
  editor and export template. The C++ lasso the plan uses is its branch `archived/lasso`.
- **Related.** `V-Sekai-fire/godot-4-8-stable`, `V-Sekai-fire/entities-assembly`, `V-Sekai-fire/entities-zone`.

Archived branches that hold a feature no current branch carries, or an older form of one:

| Branch | What it holds | Serves |
|---|---|---|
| `archived/lasso` | The lasso as an engine module: a point database that ranks targets by distance and angle from a pointer, with hysteresis and a redirect by a stick flick. Lean proofs of input delivery sit beside it | `pointing`; [logic](logic.md) |
| `archived/openxr-face-tracking`, `archived/openxr-face-minimal-build` | Face tracking through OpenXR | [avatars and props](avatars_and_props.md): expressions |
| `archived/joint-limitation`, `archived/limitations-4.8`, `archived/composable-ik-primitive` | Joint limits and a composable inverse-kinematics primitive | `vrm_local`: arms that follow hands |
| `archived/module-resonance-audio`, `archived/resonance-audio` | The older form of spatial audio | `reverb_actor` |
| `archived/module-pixel-stream` | Streaming the engine's picture to a remote viewer | none on the plan's path |
| `archived/predictive-bvh` | The predictive bounding-volume hierarchy in the engine | [presence](presence.md) |
| `archived/entity-packet-integral`, `archived/engine-fabric-core`, `archived/multiplayer-fabric`, `archived/multiplayer-fabric-asset`, `archived/fabric-0.1.0` to `archived/fabric-0.2.4` | The earlier multiplayer line inside the engine: the integral entity packet, the fabric core and its asset module, by release | [entity packet](entity_packet.md) |
| `archived/kimodo`, `archived/motion-bricks`, `archived/skin-tokens`, `archived/pixal3d`, `archived/rf-detr`, `archived/vision-model`, `archived/language-model`, `archived/ggml` | Machine-learning models as engine modules, later moved out into guests | none on the plan's path |
| `archived/cineform`, `archived/cineform-movie-writer`, `archived/movie-writer-async-readback`, `archived/native-media-web` | Recording and playback | recording a session |
| `archived/module-sandbox`, `archived/sandbox`, `archived/sandbox-before-upgrade`, `archived/vsk-sandbox-4.7` | The sandbox module at earlier points | guests |
| `archived/double-precision-mobile`, `archived/mobile-double-view-precision-97dab7a6` | Double precision in the mobile renderer | a headset that runs the client itself |
| `archived/game`, `archived/module-game` | A game module | none |

The remaining `archived/*` branches are formatting, citation and build branches.

### `V-Sekai-fire/entities-godot-4-8`, `V-Sekai-fire/entities-godot-4.7`, `V-Sekai-fire/entities-zone`, `V-Sekai-fire/entities-assembly`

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
- **Related.** `V-Sekai-fire/godot-4-8-stable`.

### `V-Sekai-archive/multiplayer-fabric-godot-archived`

- **What it is.** The feature branches of the engine line before `V-Sekai-fire/entities-godot`.
- **Kind.** Engine, with archived engine branches.
- **State.** Archived line; the repository itself is open on the host. Public. Last push 13 June 2026.
- **License.** The host reports MIT.
- **Evidence.** Not read.
- **Where it meets this project.** Referenced only. It holds the first forms of features that have a current
  branch (`archived/lasso`, `archived/speech`, `archived/spatial-audio`, `archived/spatial-audio-server`,
  `archived/tapered-capsule-shape`, `archived/module-http3`, `archived/predictive-bvh`), and two that have
  none: `archived/module-openvr` and `archived/vulkan-video`.
- **Related.** `V-Sekai-fire/entities-godot`.

### `V-Sekai/godot`, `V-Sekai/world-godot`, `V-Sekai/world-build`, `V-Sekai/world-grid`, `V-Sekai/world-grid-tools`, `V-Sekai/vsk-merge`

- **What they are.** The community organisation's engine line: a fork of the engine, the build repositories for
  its editor, the grid engine line and its build harness, and the scripts that merged branches into one.
- **Kind.** Engine; tool.
- **State.** `godot` last pushed 9 November 2026. `world-godot`, `world-build` and `world-grid` are archived on
  the host. All public.
- **License.** The host reports MIT for each.
- **Evidence.** Their own workflows.
- **Where they meet this project.** Referenced only. Nothing of them is in this tree.
- **Related.** `V-Sekai/v-sekai-game`.

## Rendering

### `V-Sekai-fire/entities-order-independent-transparency`

- **What it is.** A test project that draws the engine's froxel transparency on overlapping boxes and hair
  strands and compares it with sorted blending.
- **Kind.** Tool: a test stack for an engine branch.
- **State.** Experiment with a recorded result. Public. Last push 13 November 2026.
- **License.** The host reports Apache-2.0; the root license file is MIT text. The two disagree, so read the
  files before reuse.
- **Evidence.** Its own scripted comparison.
- **Where it meets this project.** [client](client.md). Referenced only. It needs an engine from
  `dev/order-independent-transparency`.
- **Related.** `V-Sekai-fire/godot-4-8-stable`.

### `V-Sekai-fire/entities-godot-toon-shaders`, `V-Sekai/Godot-MToon-Shader`

- **What they are.** Toon shaders for avatars. The first holds ports with editor inspectors and one map of
  parameters that carries a material's settings from one shader to another. The second is the port of the
  VRM toon shader that the VRM add-on uses.
- **Kind.** Add-on.
- **State.** Open. Public. Last pushes 1 November 2026 and 8 July 2026.
- **License.** The host does not recognise the first's license; its root file is MIT text. The second is MIT.
- **Evidence.** None recorded in the files read.
- **Where they meet this project.** [avatars and props](avatars_and_props.md) and [client](client.md); task
  `vrm_local`. The second is in this tree as `client/addons/Godot-MToon-Shader`, from
  `V-Sekai-fire/godot-vrm`. The first is referenced only; bringing it in is a copy of one shader directory.
- **Related.** `V-Sekai-fire/godot-vrm`.

### Smaller rendering work, one line each

- `V-Sekai/godot_planar_reflection`: an add-on for portals and mirrors that work in a headset. MIT. Last push
  18 April 2025.
- `V-Sekai/godot_xr_vignette`: a tunneling shader for comfort in a headset. Apache-2.0. Last push 25 January
  2025.
- `V-Sekai/godot-mtlx`, `V-Sekai/godot-materialx`, `V-Sekai/mtlx_json_converter`: MaterialX in the engine, as a
  module fork, a converter to visual shaders, and a converter to JSON. MIT.
- `V-Sekai-archive/contract-vsekai-materialx`, `V-Sekai-archive/contract-materialx-shaders-lean`: physically
  based, toon and vector-outline shading as stock MaterialX nodes emitted to a shading language from Lean.
  Apache-2.0 and MIT. Last pushes October 2026. These bear on [the geometric IR](geometric_ir.md), which names
  the vector outline renderer.
- `V-Sekai-fire/interactor-slughorn`: a fork-like copy of a vector outline text renderer for a scene graph. MIT.
- `V-Sekai-fire/contract-cineform-movie-writer`: an extension that records the engine's frames to a wavelet
  intermediate codec. Archived. The host reports Apache-2.0; the root file is MIT text.
- `V-Sekai/godot_vat3`, `V-Sekai/godot-seurat`, `V-Sekai/seurat`: vertex animation textures, and an editor plugin
  and a fork of a scene simplification tool that turns a complex scene into a few textured quads for a fixed
  viewing region. MIT, MIT and Apache-2.0.

## Splats, impostors and level of detail

### `V-Sekai-archive/entities-godot-3dgs`

- **What it is.** An editor add-on that loads Gaussian splats from glTF with the `KHR_gaussian_splatting`
  extension and draws each splat as a quad with one spatial shader.
- **Kind.** Add-on.
- **State.** Experiment. Public. Last push 14 October 2026. Three branches: `main`, `screen-quad-renderer`
  (a brute-force sort and an eye offset, not merged), and `dev/splat-webgpu-varyings`.
- **License.** The host reports MIT; the root file is MIT text. The shader's comments show that it was adapted
  from a viewer the files do not name, so the license of that source is not verified.
- **Evidence.** None: no test, and no stereo test.
- **Where it meets this project.** [presence](presence.md) (distant scenery) and [interop](interop.md).
  Referenced only. Not ready: `main` does not sort splats, reads scale as a logarithm where the ratified
  extension says linear, takes its focal length once at import, and targets the compatibility renderer while
  the client is on the forward renderer. Bringing it in takes a sort, the scale fix, a live camera, and a
  stereo check.
- **Related.** `V-Sekai-archive/3dgs-ply2gltf` (a fork of a converter from splat point files to glTF),
  `V-Sekai-archive/godot-gaussian-splatting` (an archived fork of a third party's renderer).

### `V-Sekai-fire/interactor-impostor-guest`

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
- **Related.** `V-Sekai-fire/interactor-remesh-guest`, `V-Sekai-archive/godot-imposter`.

### `V-Sekai-fire/interactor-remesh-guest`

- **What it is.** A voxel remesher, a simplifier and a level-of-detail chain builder for avatar meshes, on
  flat arrays.
- **Kind.** Guest program for the engine's sandbox module.
- **State.** Open. Public. Last push 22 November 2026.
- **License.** The host reports MIT; the root file agrees.
- **Evidence.** Not read beyond the README.
- **Where it meets this project.** [presence](presence.md) and [avatars and props](avatars_and_props.md). An
  avatar loaded at run time gets no levels of detail from the engine's glTF loader, so this is where they
  would come from. Referenced only.
- **Related.** `V-Sekai-fire/interactor-bake-guest`.

### Smaller level-of-detail work, one line each

- `V-Sekai-archive/godot-imposter`: a fork of an octahedral impostor baker for the engine. MIT. Last push
  21 September 2024.
- `V-Sekai-archive/three-nanite`: a fork of a virtualized geometry experiment for the web. MIT.
- `V-Sekai-archive/godot-mesh_lod-module`: an archived fork of a level-of-detail module from before the engine
  had its own. MIT.

### Studied, not adopted

A third party's project that binds Gaussian splats to a VRM skeleton was studied on 23 December 2026. It is not
the organisations' work and is not adopted. The reasons: its container is its own format and not the ratified
glTF extension; it carries no expressions; the avatar is made from a scan of a real person, which is not how
the atelier makes a character; and its sample assets are outside its code's license.

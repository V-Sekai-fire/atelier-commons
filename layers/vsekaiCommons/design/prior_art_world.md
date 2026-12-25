# Prior art: world building, documentation and operations

This page says what work on building a world by hand, on scene export and bake, on documentation, and on
operations exists in the organisations' other public repositories, so that a task of the plan in
[CORE.md](CORE.md) starts from it. It is part of [prior art](prior_art.md), which gives the shape of an entry
and how the repositories were read.

State: a catalogue, not a contract. Read on 23 December 2026 from the public interface of the host, without a
sign-in. Nothing here was built or run for this page. "Evidence" is what a repository's own files record.

## World building

### [`V-Sekai-fire/transport-meshing-pen`]

- **What it is.** The meshing pen: an XR project in which a person draws a character and an outfit with their
  hands and wears it. It holds the hand end of the loop (strokes, pinch, world grab and the controller
  bindings), and the stages run as guest programs the project loads.
- **Kind.** Client project.
- **State.** Open. Public. Last push 22 November 2026.
- **License.** The host reports MIT; the root file agrees.
- **Evidence.** Not read.
- **Where it meets this project.** [build and party](build_and_party.md) and [atelier](atelier.md); tasks
  [`build_and_party`][plan], [`script_in_3d`][plan] and [`character_publish`][plan]. Referenced only. Its strokes are the input that
  SCULPT needs in a headset; bringing them in is the stroke and grab scripts on this tree's client.
- **Related.** [`V-Sekai-fire/interactor-sketch-mesh-guest`], [`V-Sekai/transport-xr-grid`].

### The sketching line: [`V-Sekai-fire/interactor-sketch-mesh-guest`], [`V-Sekai-fire/entities-cassie-flow-project`], [`V-Sekai/interactor-sketch`], [`V-Sekai/interactor-cassie`], [`V-Sekai/datasource-cassie`]

- **What they are.** Sketching curves and surfaces in 3D, after a published method. In order: the stage as a
  guest (pen strokes to a curve network, a surfaced mesh and its sketch graph, with a Lean specification); an
  engine project that drives the pen, mesh and curve network operators and checks each stage against a
  recorded golden; the engine variation of the method; the method's original application for another engine;
  and its dataset of recorded sketches.
- **Kind.** Guest program for the engine's sandbox module; tool; engine module; dataset.
- **State.** The first two were last pushed 22 November and 24 October 2026; the other three in 2021 to
  May 2026. All public.
- **License.** The host reports MIT for each.
- **Evidence.** The recorded goldens of the second.
- **Where they meet this project.** [build and party](build_and_party.md) and
  [the geometric IR](geometric_ir.md); task [`build_and_party`][plan]. Referenced only. The engine branch [`dev/cassie`]
  carries the module.
- **Related.** [`V-Sekai-archive/entities-curvenet-godot`], [`V-Sekai-archive/interactor-tool-godot-curvenet`]
  (a profile-curve deformer for the engine).

### CSG and signed distance fields

- The engine branches [`dev/csg`] and [`dev/csg-vertex-attributes`], on [engine and rendering](prior_art_engine.md):
  CSG booleans that keep a second UV set, color and skin weights.
- [`V-Sekai-archive/csg_manifold`], [`V-Sekai-archive/godot-csg-manifold`][]: the first work that put a manifold
  boolean library under the engine's CSG, since merged upstream. MIT. Last pushes 2022.
- [`V-Sekai-archive/manifold`][]: a fork of that boolean library. Apache-2.0.
- [`V-Sekai/CSGDeformTest`][]: a fork of a test project for a CSG node that deforms. MIT. Last push
  13 November 2024.
- [`V-Sekai-archive/CSGTerrain`][]: a fork of terrain made by CSG. MIT.
- [`V-Sekai-fire/interactor-garment-dress`][]: a garment made by CSG union from data and kept as one skinned mesh,
  on [physics and bodies](prior_art_physics.md). It is the nearest thing to a build made of operations.
- [`V-Sekai-fire/interactor-garment-proxy`][]: a shape repaired as the level surface of a distance field.
- [`V-Sekai/voxel_mesh`], [`V-Sekai-archive/openvdb`][]: forks of a voxel module for the engine and of a sparse
  volume library. The host does not recognise the first's license.

These serve [the geometric IR](geometric_ir.md) and [geometry codes](geometry_codes.md). No repository read for
this page holds the geometric IR itself: it is this tree's.

### Meshing tools, one line each

- [`V-Sekai-fire/contract-tris-to-quads-guest`], [`V-Sekai-fire/quad-codec`][]: triangles to quads by a bounded
  solve in Lean, and a codec for quad meshes. MIT for the first; none reported for the second.
- [`V-Sekai-fire/interactor-constrained-delaunay-2d-triangulation-cli`][]: a command-line tool around a constrained
  Delaunay triangulation with hole removal, with JSON in and out. MIT.
- [`V-Sekai-fire/interactor-geodesiac-path`], [`V-Sekai/TOOL_geodesiac_path`],
  [`V-Sekai/TOOL_intrinsic_triangulations`][]: forks for geodesic paths and intrinsic triangulations on a surface.
  MIT.
- [`V-Sekai/TOOL_coacd`][]: a fork of approximate convex decomposition, for colliders. MIT.
- [`V-Sekai/TOOL_quad_mesh_generator`][]: a fork of a quad mesher. GPL-3.0: do not copy into this tree.
- [`V-Sekai/godot-subdiv`][]: a fork of fast subdivision for the engine. MIT.
- [`V-Sekai/godot-ply`], [`V-Sekai/godot-primitive-tools`][]: a fork of box modeling in the editor, and an archived
  proof of concept for primitives. MIT.
- [`V-Sekai-archive/contract-triangulation`][]: a Lean result on why a mesher that must keep its boundary cannot
  also bound its triangles. MIT.
- [`V-Sekai-fire/wings`][]: a fork of a subdivision modeler. The host does not recognise the license.

### Scene export and bake

#### [`V-Sekai-fire/interactor-scene-bake-guest`]

- **What it is.** A cut-down engine that runs as a RISC-V guest, plays a list of calls (create, set, get,
  call) and packs the result with the engine's own packed scene and binary saver. A call list goes in and an
  engine scene comes out, and the reverse.
- **Kind.** Guest program with its own host. It is neither a sandbox-module guest nor a FlowRV guest.
- **State.** Active. Public. Last push 24 December 2026. Two branches.
- **License.** The host reports MIT; the files say MIT and Apache-2.0, with a REUSE file.
- **Evidence.** Not read beyond the README.
- **Where it meets this project.** [interop](interop.md), which names it; tasks [`world_import`][plan] and
  [`build_and_party`][plan]. Referenced only. It knows no glTF and no VRM, so it is the bake to the engine's scene
  form, not the import.
- **Related.** [`V-Sekai-fire/interactor-usd-guest`], [`V-Sekai-archive/entities-zone-baker`].

#### Smaller export and bake work, one line each

- [`V-Sekai/godot-http-gltf2-binary`][]: a web server in the engine that exports the edited scene as a binary
  glTF. The host reports MIT. Last push 24 March 2025.
- [`V-Sekai-archive/entities-zone-baker`][]: a minimal project for headless validation and export of the earlier
  client's content. MIT. Last push 20 October 2026.
- [`V-Sekai-fire/interactor-usd-guest`], [`V-Sekai/godot-usd`], [`V-Sekai-archive/interactor-ufbx-to-openusd`][]:
  OpenUSD read in a guest, imported through a 3D editor, and written from FBX. MIT, MIT and Apache-2.0.
- [`V-Sekai/FBX2glTF`], [`V-Sekai/godot-ufbx`], [`V-Sekai/fbx-udim-unpack`][]: an archived fork of a converter from FBX
  to glTF, an archived FBX importer since merged upstream, and a fork of a tool that unpacks tiled textures.
- [`V-Sekai/godot_scene_merge`], [`V-Sekai/godot-skeleton-merge-tool`], [`V-Sekai/TEST_splerger`],
  [`V-Sekai/V-Sekai.splerger`], [`V-Sekai/mesh_combiner`], [`V-Sekai/static_baker`][]: tools that merge meshes,
  materials and skeletons, for fewer draw calls.
- [`V-Sekai/glTF`], [`V-Sekai/gltf-transform`], [`V-Sekai-archive/gltf-toolkit`], [`V-Sekai-archive/python-gltf-document`][]:
  forks of the format's specification and of two toolkits, and a document model in a script language.
- [`V-Sekai/godot-3dc-sample`][]: a project that tests the format's commerce conformance. MIT.

### Scenes and stages, one line each

- [`V-Sekai-fire/entities-sakuragaoka-station`][]: a procedurally generated, cel-shaded station town, built again
  from its generation code as an add-on. MIT. Last push 1 November 2026. It is a ready world to stand in.
- [`chibifire-stages/entities-scene-japanese-classroom`][]: a classroom scene with baked lighting, set up as a
  world for the community client. The host does not recognise the license; the root file is MIT text.
- [`chibifire-stages/kenney-stage`], [`chibifire-stages/quaternius-stage`], [`chibifire-stages/thebasemesh-stage`][]:
  OpenUSD copies of three public-domain asset libraries. CC0-1.0.
- [`chibifire-stages/elaina-summerwhitedress-stage`][]: an OpenUSD stage of a third party's character. Its files
  say CC-BY-4.0, which requires credit. It is a named character other than the two the project uses: do not
  use it as a sample.
- [`chibifire-stages/dance-dance-machine`], [`chibifire-stages/dance-floor-3d-asset`][]: forks of two prop models.
  CC0-1.0.
- [`V-Sekai/S_Concept_First_Station`], [`V-Sekai/ANIM_test_assets`][]: a concept scene and a motion capture clip.
  CC0-1.0.
- [`V-Sekai-archive/entities-scene-morning-in-a-cafe`], [`V-Sekai-archive/entities-scene-room-1107`],
  [`V-Sekai-archive/entities-env-cafe`], [`V-Sekai-archive/entities-vsk-sleepy-fox-cafe`][]: interior scenes. The
  host does not recognise the license of three of them: read each before use.
- [`V-Sekai-archive/interactor-test-fbx-kenney`], [`V-Sekai-archive/interactor-test-fbx-polyhaven`],
  [`V-Sekai-archive/interactor-test-fbx-quaternius`], [`V-Sekai-archive/interactor-test-fbx-thebasemesh`][]: test
  corpora of public-domain FBX models with reference meshes, for checking an importer. CC0-1.0. The other
  `interactor-test-fbx-*` repositories are CC-BY-4.0 or CC-BY-SA-4.0.

## Documentation

### [`V-Sekai/manuals`]

- **What it is.** The community's manuals, with decision records.
- **Kind.** Design record and documentation.
- **State.** Open. Public. Last push 28 August 2026.
- **License.** The host reports MIT; the root file agrees.
- **Evidence.** None scripted that was read.
- **Where it meets this project.** [notes on the design](design_notes.md). Referenced only.
- **Related.** [`V-Sekai-archive/multiplayer-fabric-manuals`], [`V-Sekai-fire/rfds`].

### Records, lists and guides, one line each

- [`V-Sekai-fire/rfds`][]: the design record, on [networking and servers](prior_art_servers.md).
- [`V-Sekai-archive/request-for-discussion`], [`V-Sekai-archive/logbook`],
  [`V-Sekai-fire/interactor-infrastructure-logbook`][]: the earlier record, and two logbooks of measured results
  kept beside their retractions. MIT, Apache-2.0 and MIT. Archived.
- [`V-Sekai-archive/multiplayer-fabric-manuals`], [`V-Sekai-archive/contract-multiplayer-fabric-archive`][]:
  architecture decisions and reference documents for the fabric, and its rejected and superseded decisions.
  MIT.
- [`V-Sekai-archive/godot-style-guide`][]: the earliest style guide, for engine code. MIT. Archived, 2021.
- [`chibifire-stages/ue5-style-guide`][]: a fork of a third party's style guide for naming assets. MIT.
- [`V-Sekai/awesome-v-sekai`], [`V-Sekai-archive/awesome-v-sekai-fire`][]: lists of the organisations' projects.
  CC-BY-4.0. They are the inventories before this one and are not kept current.
- [`V-Sekai-fire/repository-public-inventory`][]: the licenses of the public repositories of `V-Sekai-fire`, read
  without a sign-in, as citation files. MIT. Last push 22 November 2026. It is the same method as this
  catalogue's, for one organisation and for licenses only.
- [`V-Sekai/vsk-world-manifest`], [`V-Sekai-fire/contract-manifest-fabric`][]: lists of repositories to check out
  together. MIT and Apache-2.0 as the host reports.
- [`V-Sekai-archive/interactor-study-data-vsk`][]: a data lake of the organisations' repositories, issues and
  decision records, with studies that rank open tasks. MIT.
- [`V-Sekai-fire/contract-nix-gates-template`][]: a template for checks that run on a desk with no hosted runner,
  each with planted controls. MIT. Last push 22 December 2026. It is the method [gate](gate.md) uses.
- [`V-Sekai-fire/contract-witness-cpp`], [`V-Sekai-fire/contract-witness-mojo`],
  [`V-Sekai-fire/contract-lean-slang`], [`V-Sekai-fire/trust-lean`], [`V-Sekai-fire/lean-anvil`],
  [`V-Sekai-fire/lean-yaml-ld`], [`V-Sekai-fire/leanler`][]: tools for checking and generating code: a
  property-testing ladder in two languages, a shader syntax tree in Lean, verified code generation from Lean,
  machine code emitted from Lean, a YAML-LD reader and writer in Lean, and Lean functions called from Elixir.
  MIT where the host reports a license; `trust-lean` and `lean-anvil` report none.

## Operations

Repository names and one line each. This page gives no host, address or path.

- [`V-Sekai-fire/service-openbao`][]: the workspace's secret store, built with a storage backend on the database.
  MIT.
- [`V-Sekai-fire/openbao-fdb`][]: the secret store's source with that storage backend. MPL-2.0.
- [`V-Sekai-fire/service-bao-sqlite-fdb`][]: a secrets engine that runs only registered SQL statements. The host
  reports Apache-2.0; the root file is MIT text.
- [`V-Sekai-fire/service-openbao-tracekit`][]: a secrets engine that implements a signer and fails closed. MIT.
- [`V-Sekai-fire/service-multiplayer-fabric-generate-secrets`][]: a script that fills a deployment's secrets before
  its first start. MIT.
- [`V-Sekai-fire/flightcheck`][]: checks that run before a service starts and after a job ends. MIT.
- [`V-Sekai-fire/gha-actions`][]: mirrors of the workflow actions the organisation pins. No license reported for
  the repository.
- [`V-Sekai-fire/service-godot-build`][]: runs an engine repository's build matrix on a desk by reading its
  workflow. Archived. MIT.
- [`V-Sekai-fire/service-fabric-x86_64-linux`], [`V-Sekai-fire/service-fabric-x86_64-linux-bootc`],
  [`V-Sekai-fire/service-fabric-x86_64-linux-container`][]: installation of the earlier stack on a small machine,
  as a script, as a bootable image and as a hardened container. Apache-2.0 as the host reports.
- [`V-Sekai-fire/service-lean-powershell-dsl`][]: a Lean tool that generates shell scripts that are safe against
  quoting errors. No license reported.
- [`V-Sekai-fire/interactor-win64-mac-host`][]: runs a build for one desktop system on another through a
  translation layer. MIT.
- [`V-Sekai-fire/repository-riscv64-sysroot`][]: on [guests and logic](prior_art_guests.md).
- [`V-Sekai-fire/dot-hermes`], [`V-Sekai-fire/hermes-weftspun-manuals`], [`V-Sekai-fire/freehand`],
  [`V-Sekai-fire/transport-godot-mcp`], [`V-Sekai-fire/transport-erlang-mcp`], [`V-Sekai-fire/lean4-microc-mcp`],
  [`V-Sekai-fire/interactor-a2a`], [`V-Sekai-fire/a2a-mcp-adapter`][]: agent tooling: an agent's home, a manuals
  plugin, an agent harness, and servers and adapters for two agent protocols.
- [`V-Sekai/blender-packaging`], [`V-Sekai/homebrew-world`], [`V-Sekai/v-sekai-scoop-world`],
  [`V-Sekai/v-sekai-central`], [`V-Sekai/v-sekai-central-launcher`][]: packaging and a launcher for the community
  client.
- [`V-Sekai-archive/zone-backend-quadlet`], [`V-Sekai-archive/zone-baker-quadlet`],
  [`V-Sekai-archive/zone-server-quadlet`], [`V-Sekai-archive/cockroach-crdb-quadlet`],
  [`V-Sekai-archive/gha-runner-quadlet`], [`V-Sekai-archive/restic-backup-quadlet`],
  [`V-Sekai-archive/sccache-cache-quadlet`][]: service definitions for the earlier stack's parts. MIT.
- [`V-Sekai-archive/service-game-observability`][]: a metrics, logs and traces stack. MIT.
- [`V-Sekai-archive/transport-central-launcher`], [`V-Sekai-archive/fabric-godot-packaging`],
  [`V-Sekai-archive/homebrew-tap`], [`V-Sekai-archive/scoop-multiplayer-fabric`][]: a launcher that installs and
  updates a runtime as one binary, and packaging for the fabric.
- [`V-Sekai-archive/service-crossbuild-fedora`], [`V-Sekai-archive/osxcross`][]: a container that cross-builds for
  three desktop systems, and a fork of a cross toolchain. The vendor's development kit that the toolchain
  needs may not be redistributed.

[`chibifire-stages/dance-dance-machine`]: https://github.com/chibifire-stages/dance-dance-machine
[`chibifire-stages/dance-floor-3d-asset`]: https://github.com/chibifire-stages/dance-floor-3d-asset
[`chibifire-stages/elaina-summerwhitedress-stage`]: https://github.com/chibifire-stages/elaina-summerwhitedress-stage
[`chibifire-stages/entities-scene-japanese-classroom`]: https://github.com/chibifire-stages/entities-scene-japanese-classroom
[`chibifire-stages/kenney-stage`]: https://github.com/chibifire-stages/kenney-stage
[`chibifire-stages/quaternius-stage`]: https://github.com/chibifire-stages/quaternius-stage
[`chibifire-stages/thebasemesh-stage`]: https://github.com/chibifire-stages/thebasemesh-stage
[`chibifire-stages/ue5-style-guide`]: https://github.com/chibifire-stages/ue5-style-guide
[`dev/cassie`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/44cc2cf6748dc833521eaab74139f14fb3b49656
[`dev/csg-vertex-attributes`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/cc4595843c90bccc1812db2145b62269d4d2490d
[`dev/csg`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/8b812174fb4cc1a12b7d379fcc7ef8f7be186869
[`V-Sekai-archive/awesome-v-sekai-fire`]: https://github.com/V-Sekai-archive/awesome-v-sekai-fire
[`V-Sekai-archive/cockroach-crdb-quadlet`]: https://github.com/V-Sekai-archive/cockroach-crdb-quadlet
[`V-Sekai-archive/contract-multiplayer-fabric-archive`]: https://github.com/V-Sekai-archive/contract-multiplayer-fabric-archive
[`V-Sekai-archive/contract-triangulation`]: https://github.com/V-Sekai-archive/contract-triangulation
[`V-Sekai-archive/csg_manifold`]: https://github.com/V-Sekai-archive/csg_manifold
[`V-Sekai-archive/CSGTerrain`]: https://github.com/V-Sekai-archive/CSGTerrain
[`V-Sekai-archive/entities-curvenet-godot`]: https://github.com/V-Sekai-archive/entities-curvenet-godot
[`V-Sekai-archive/entities-env-cafe`]: https://github.com/V-Sekai-archive/entities-env-cafe
[`V-Sekai-archive/entities-scene-morning-in-a-cafe`]: https://github.com/V-Sekai-archive/entities-scene-morning-in-a-cafe
[`V-Sekai-archive/entities-scene-room-1107`]: https://github.com/V-Sekai-archive/entities-scene-room-1107
[`V-Sekai-archive/entities-vsk-sleepy-fox-cafe`]: https://github.com/V-Sekai-archive/entities-vsk-sleepy-fox-cafe
[`V-Sekai-archive/entities-zone-baker`]: https://github.com/V-Sekai-archive/entities-zone-baker
[`V-Sekai-archive/fabric-godot-packaging`]: https://github.com/V-Sekai-archive/fabric-godot-packaging
[`V-Sekai-archive/gha-runner-quadlet`]: https://github.com/V-Sekai-archive/gha-runner-quadlet
[`V-Sekai-archive/gltf-toolkit`]: https://github.com/V-Sekai-archive/gltf-toolkit
[`V-Sekai-archive/godot-csg-manifold`]: https://github.com/V-Sekai-archive/godot-csg-manifold
[`V-Sekai-archive/godot-style-guide`]: https://github.com/V-Sekai-archive/godot-style-guide
[`V-Sekai-archive/homebrew-tap`]: https://github.com/V-Sekai-archive/homebrew-tap
[`V-Sekai-archive/interactor-study-data-vsk`]: https://github.com/V-Sekai-archive/interactor-study-data-vsk
[`V-Sekai-archive/interactor-test-fbx-kenney`]: https://github.com/V-Sekai-archive/interactor-test-fbx-kenney
[`V-Sekai-archive/interactor-test-fbx-polyhaven`]: https://github.com/V-Sekai-archive/interactor-test-fbx-polyhaven
[`V-Sekai-archive/interactor-test-fbx-quaternius`]: https://github.com/V-Sekai-archive/interactor-test-fbx-quaternius
[`V-Sekai-archive/interactor-test-fbx-thebasemesh`]: https://github.com/V-Sekai-archive/interactor-test-fbx-thebasemesh
[`V-Sekai-archive/interactor-tool-godot-curvenet`]: https://github.com/V-Sekai-archive/interactor-tool-godot-curvenet
[`V-Sekai-archive/interactor-ufbx-to-openusd`]: https://github.com/V-Sekai-archive/interactor-ufbx-to-openusd
[`V-Sekai-archive/logbook`]: https://github.com/V-Sekai-archive/logbook
[`V-Sekai-archive/manifold`]: https://github.com/V-Sekai-archive/manifold
[`V-Sekai-archive/multiplayer-fabric-manuals`]: https://github.com/V-Sekai-archive/multiplayer-fabric-manuals
[`V-Sekai-archive/openvdb`]: https://github.com/V-Sekai-archive/openvdb
[`V-Sekai-archive/osxcross`]: https://github.com/V-Sekai-archive/osxcross
[`V-Sekai-archive/python-gltf-document`]: https://github.com/V-Sekai-archive/python-gltf-document
[`V-Sekai-archive/request-for-discussion`]: https://github.com/V-Sekai-archive/request-for-discussion
[`V-Sekai-archive/restic-backup-quadlet`]: https://github.com/V-Sekai-archive/restic-backup-quadlet
[`V-Sekai-archive/sccache-cache-quadlet`]: https://github.com/V-Sekai-archive/sccache-cache-quadlet
[`V-Sekai-archive/scoop-multiplayer-fabric`]: https://github.com/V-Sekai-archive/scoop-multiplayer-fabric
[`V-Sekai-archive/service-crossbuild-fedora`]: https://github.com/V-Sekai-archive/service-crossbuild-fedora
[`V-Sekai-archive/service-game-observability`]: https://github.com/V-Sekai-archive/service-game-observability
[`V-Sekai-archive/transport-central-launcher`]: https://github.com/V-Sekai-archive/transport-central-launcher
[`V-Sekai-archive/zone-backend-quadlet`]: https://github.com/V-Sekai-archive/zone-backend-quadlet
[`V-Sekai-archive/zone-baker-quadlet`]: https://github.com/V-Sekai-archive/zone-baker-quadlet
[`V-Sekai-archive/zone-server-quadlet`]: https://github.com/V-Sekai-archive/zone-server-quadlet
[`V-Sekai-fire/a2a-mcp-adapter`]: https://github.com/V-Sekai-fire/a2a-mcp-adapter
[`V-Sekai-fire/contract-lean-slang`]: https://github.com/V-Sekai-fire/contract-lean-slang
[`V-Sekai-fire/contract-manifest-fabric`]: https://github.com/V-Sekai-fire/contract-manifest-fabric
[`V-Sekai-fire/contract-nix-gates-template`]: https://github.com/V-Sekai-fire/contract-nix-gates-template
[`V-Sekai-fire/contract-tris-to-quads-guest`]: https://github.com/V-Sekai-fire/contract-tris-to-quads-guest
[`V-Sekai-fire/contract-witness-cpp`]: https://github.com/V-Sekai-fire/contract-witness-cpp
[`V-Sekai-fire/contract-witness-mojo`]: https://github.com/V-Sekai-fire/contract-witness-mojo
[`V-Sekai-fire/dot-hermes`]: https://github.com/V-Sekai-fire/dot-hermes
[`V-Sekai-fire/entities-cassie-flow-project`]: https://github.com/V-Sekai-fire/entities-cassie-flow-project
[`V-Sekai-fire/entities-sakuragaoka-station`]: https://github.com/V-Sekai-fire/entities-sakuragaoka-station
[`V-Sekai-fire/flightcheck`]: https://github.com/V-Sekai-fire/flightcheck
[`V-Sekai-fire/freehand`]: https://github.com/V-Sekai-fire/freehand
[`V-Sekai-fire/gha-actions`]: https://github.com/V-Sekai-fire/gha-actions
[`V-Sekai-fire/hermes-weftspun-manuals`]: https://github.com/V-Sekai-fire/hermes-weftspun-manuals
[`V-Sekai-fire/interactor-a2a`]: https://github.com/V-Sekai-fire/interactor-a2a
[`V-Sekai-fire/interactor-constrained-delaunay-2d-triangulation-cli`]: https://github.com/V-Sekai-fire/interactor-constrained-delaunay-2d-triangulation-cli
[`V-Sekai-fire/interactor-garment-dress`]: https://github.com/V-Sekai-fire/interactor-garment-dress
[`V-Sekai-fire/interactor-garment-proxy`]: https://github.com/V-Sekai-fire/interactor-garment-proxy
[`V-Sekai-fire/interactor-geodesiac-path`]: https://github.com/V-Sekai-fire/interactor-geodesiac-path
[`V-Sekai-fire/interactor-infrastructure-logbook`]: https://github.com/V-Sekai-fire/interactor-infrastructure-logbook
[`V-Sekai-fire/interactor-scene-bake-guest`]: https://github.com/V-Sekai-fire/interactor-scene-bake-guest
[`V-Sekai-fire/interactor-sketch-mesh-guest`]: https://github.com/V-Sekai-fire/interactor-sketch-mesh-guest
[`V-Sekai-fire/interactor-usd-guest`]: https://github.com/V-Sekai-fire/interactor-usd-guest
[`V-Sekai-fire/interactor-win64-mac-host`]: https://github.com/V-Sekai-fire/interactor-win64-mac-host
[`V-Sekai-fire/lean-anvil`]: https://github.com/V-Sekai-fire/lean-anvil
[`V-Sekai-fire/lean-yaml-ld`]: https://github.com/V-Sekai-fire/lean-yaml-ld
[`V-Sekai-fire/lean4-microc-mcp`]: https://github.com/V-Sekai-fire/lean4-microc-mcp
[`V-Sekai-fire/leanler`]: https://github.com/V-Sekai-fire/leanler
[`V-Sekai-fire/openbao-fdb`]: https://github.com/V-Sekai-fire/openbao-fdb
[`V-Sekai-fire/quad-codec`]: https://github.com/V-Sekai-fire/quad-codec
[`V-Sekai-fire/repository-public-inventory`]: https://github.com/V-Sekai-fire/repository-public-inventory
[`V-Sekai-fire/repository-riscv64-sysroot`]: https://github.com/V-Sekai-fire/repository-riscv64-sysroot
[`V-Sekai-fire/rfds`]: https://github.com/V-Sekai-fire/rfds
[`V-Sekai-fire/service-bao-sqlite-fdb`]: https://github.com/V-Sekai-fire/service-bao-sqlite-fdb
[`V-Sekai-fire/service-fabric-x86_64-linux-bootc`]: https://github.com/V-Sekai-fire/service-fabric-x86_64-linux-bootc
[`V-Sekai-fire/service-fabric-x86_64-linux-container`]: https://github.com/V-Sekai-fire/service-fabric-x86_64-linux-container
[`V-Sekai-fire/service-fabric-x86_64-linux`]: https://github.com/V-Sekai-fire/service-fabric-x86_64-linux
[`V-Sekai-fire/service-godot-build`]: https://github.com/V-Sekai-fire/service-godot-build
[`V-Sekai-fire/service-lean-powershell-dsl`]: https://github.com/V-Sekai-fire/service-lean-powershell-dsl
[`V-Sekai-fire/service-multiplayer-fabric-generate-secrets`]: https://github.com/V-Sekai-fire/service-multiplayer-fabric-generate-secrets
[`V-Sekai-fire/service-openbao-tracekit`]: https://github.com/V-Sekai-fire/service-openbao-tracekit
[`V-Sekai-fire/service-openbao`]: https://github.com/V-Sekai-fire/service-openbao
[`V-Sekai-fire/transport-erlang-mcp`]: https://github.com/V-Sekai-fire/transport-erlang-mcp
[`V-Sekai-fire/transport-godot-mcp`]: https://github.com/V-Sekai-fire/transport-godot-mcp
[`V-Sekai-fire/transport-meshing-pen`]: https://github.com/V-Sekai-fire/transport-meshing-pen
[`V-Sekai-fire/trust-lean`]: https://github.com/V-Sekai-fire/trust-lean
[`V-Sekai-fire/wings`]: https://github.com/V-Sekai-fire/wings
[`V-Sekai/ANIM_test_assets`]: https://github.com/V-Sekai/ANIM_test_assets
[`V-Sekai/awesome-v-sekai`]: https://github.com/V-Sekai/awesome-v-sekai
[`V-Sekai/blender-packaging`]: https://github.com/V-Sekai/blender-packaging
[`V-Sekai/CSGDeformTest`]: https://github.com/V-Sekai/CSGDeformTest
[`V-Sekai/datasource-cassie`]: https://github.com/V-Sekai/datasource-cassie
[`V-Sekai/fbx-udim-unpack`]: https://github.com/V-Sekai/fbx-udim-unpack
[`V-Sekai/FBX2glTF`]: https://github.com/V-Sekai/FBX2glTF
[`V-Sekai/gltf-transform`]: https://github.com/V-Sekai/gltf-transform
[`V-Sekai/glTF`]: https://github.com/V-Sekai/glTF
[`V-Sekai/godot-3dc-sample`]: https://github.com/V-Sekai/godot-3dc-sample
[`V-Sekai/godot-http-gltf2-binary`]: https://github.com/V-Sekai/godot-http-gltf2-binary
[`V-Sekai/godot-ply`]: https://github.com/V-Sekai/godot-ply
[`V-Sekai/godot-primitive-tools`]: https://github.com/V-Sekai/godot-primitive-tools
[`V-Sekai/godot-skeleton-merge-tool`]: https://github.com/V-Sekai/godot-skeleton-merge-tool
[`V-Sekai/godot-subdiv`]: https://github.com/V-Sekai/godot-subdiv
[`V-Sekai/godot-ufbx`]: https://github.com/V-Sekai/godot-ufbx
[`V-Sekai/godot-usd`]: https://github.com/V-Sekai/godot-usd
[`V-Sekai/godot_scene_merge`]: https://github.com/V-Sekai/godot_scene_merge
[`V-Sekai/homebrew-world`]: https://github.com/V-Sekai/homebrew-world
[`V-Sekai/interactor-cassie`]: https://github.com/V-Sekai/interactor-cassie
[`V-Sekai/interactor-sketch`]: https://github.com/V-Sekai/interactor-sketch
[`V-Sekai/manuals`]: https://github.com/V-Sekai/manuals
[`V-Sekai/mesh_combiner`]: https://github.com/V-Sekai/mesh_combiner
[`V-Sekai/S_Concept_First_Station`]: https://github.com/V-Sekai/S_Concept_First_Station
[`V-Sekai/static_baker`]: https://github.com/V-Sekai/static_baker
[`V-Sekai/TEST_splerger`]: https://github.com/V-Sekai/TEST_splerger
[`V-Sekai/TOOL_coacd`]: https://github.com/V-Sekai/TOOL_coacd
[`V-Sekai/TOOL_geodesiac_path`]: https://github.com/V-Sekai/TOOL_geodesiac_path
[`V-Sekai/TOOL_intrinsic_triangulations`]: https://github.com/V-Sekai/TOOL_intrinsic_triangulations
[`V-Sekai/TOOL_quad_mesh_generator`]: https://github.com/V-Sekai/TOOL_quad_mesh_generator
[`V-Sekai/transport-xr-grid`]: https://github.com/V-Sekai/transport-xr-grid
[`V-Sekai/v-sekai-central-launcher`]: https://github.com/V-Sekai/v-sekai-central-launcher
[`V-Sekai/v-sekai-central`]: https://github.com/V-Sekai/v-sekai-central
[`V-Sekai/v-sekai-scoop-world`]: https://github.com/V-Sekai/v-sekai-scoop-world
[`V-Sekai/V-Sekai.splerger`]: https://github.com/V-Sekai/V-Sekai.splerger
[`V-Sekai/voxel_mesh`]: https://github.com/V-Sekai/voxel_mesh
[`V-Sekai/vsk-world-manifest`]: https://github.com/V-Sekai/vsk-world-manifest
[plan]: CORE.md#countermeasures-and-plan

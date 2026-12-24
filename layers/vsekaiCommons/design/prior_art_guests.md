# Prior art: guests and logic

This page says what guest programs and what logic and planning work exist in the organisations' other public
repositories, so that a task of the plan in [CORE.md](CORE.md) starts from it. It is part of
[prior art](prior_art.md), which gives the shape of an entry and how the repositories were read.

State: a catalogue, not a contract. Read on 23 December 2026 from the public interface of the host, without a
sign-in. Nothing here was built or run for this page. "Evidence" is what a repository's own files record.

## Two kinds of guest, and they are not interchangeable

A repository named `*-guest` holds a RISC-V program that a host runs in a sandbox. There are two hosts, and a
guest made for one does not run on the other.

| | Sandbox-module guest | FlowRV guest |
|---|---|---|
| Host | The engine's sandbox module, in a client or a tool | The authority's interpreter, inside a database transaction |
| Machine | rv64gc, the `lp64d` calling convention, static, with a C++ standard library | rv64imac, `lp64`, freestanding, no standard library |
| Calls to the host | The sandbox interface: calls numbered from 500, variants and packed arrays, a pump for the GPU and for files | The ECALLs of [guest calls](guest_calls.md): set, commit, get, query, report, exit |
| Contract | [`V-Sekai-fire/contract-guest-runtime`] | [guest calls](guest_calls.md) in this tree |
| Floating point | Hardware floating point, and the GPU through the rendering device | None in the machine; determinism is the point |

Most guests below are sandbox-module guests. To use one on the authority, its plain source is built again as an
rv64imac guest against the ECALLs; the ELF does not move across.

## The common guest contract

### [`V-Sekai-fire/contract-guest-common-guest`]

- **What it is.** The headers that sandbox-module guests share: a BLAKE3 hash, the mesh wire format (vertices,
  triangles, loops, curves and knots as flat arrays; Y up, right-handed, meters), and a triangle
  bounding-volume hierarchy for closest-point and ray queries.
- **Kind.** Library.
- **State.** Open. Public. Last push 1 November 2026.
- **License.** The host reports MIT; the root file agrees, and the geometry files are under Apache-2.0 or MIT
  at the user's choice.
- **Evidence.** None in the repository: the BLAKE3 header has no known-answer vectors there.
- **Where it meets this project.** [hashing](hashing.md) and [guest calls](guest_calls.md); task [`no_fnv`][plan].
  Referenced only. This tree has its own BLAKE3, checked against the reference known answers.
- **Related.** [`V-Sekai-fire/contract-guest-runtime`].

The hashing rule of the contract: a guest hashes what it reads and what it computes with BLAKE3, and the host
compares that checksum. FNV is not allowed in anything new. A format that fixes another digest by its own
specification keeps it. Two things to know when reusing a guest: the shared BLAKE3 header gives a hexadecimal
string only, with no raw bytes and no keyed mode; and the runtime below vendors a cut of the engine's core,
whose own hash functions are not BLAKE3 and are the engine's business, not the guest's.

### [`V-Sekai-fire/contract-guest-runtime`]

- **What it is.** The runtime that sandbox-module guests build against: the sandbox interface, compute dispatch
  on the rendering device, fibers and a pump, a reduced engine core, and the shader runtime. A guest registers
  its functions in `main` and halts, and the host then calls them.
- **Kind.** Library.
- **State.** Open. Public. Last push 22 November 2026.
- **License.** The host reports MIT; the root file agrees. It vendors the sandbox (BSD-3-Clause) and a subset of
  the engine core (MIT).
- **Evidence.** Not read.
- **Where it meets this project.** [guest calls](guest_calls.md), by contrast: it is the other contract.
  Referenced only.
- **Related.** [`V-Sekai-fire/godot-sandbox`], [`V-Sekai-fire/entities-libriscv`],
  [`V-Sekai-fire/repository-riscv64-sysroot`], [`V-Sekai-fire/contract-ggml-rd-guest`].

### The runtimes under the contract, one line each

- [`V-Sekai-fire/godot-sandbox`][]: the organisation's fork of the sandbox, with a safe script dialect. BSD-3-Clause.
  Last push 26 November 2026. Branches [`dev/engine-module`], [`dev/web-jspi`] and [`dev/packed-array-calls`] are
  separate pieces of work.
- [`V-Sekai-fire/entities-libriscv`][]: a fork of the RISC-V emulator under the sandbox. BSD-3-Clause.
- [`V-Sekai-fire/hidama-flowrv`][]: the deterministic interpreter the hidama line runs its guests on, with its ELF
  loader and the seam for input and output. It is built for RV64GC there; this tree's authority machine is
  rv64imac. Apache-2.0, with a REUSE file. Last push 22 December 2026.
- [`V-Sekai-fire/repository-riscv64-sysroot`][]: headers and libraries for linking a RISC-V Linux program with no
  cross toolchain. MIT for the repository; the libraries keep their distributions' licenses.
- [`V-Sekai-fire/contract-ggml-rd-guest`][]: a tensor runtime's backend on the engine's rendering device, with
  kernels emitted from Lean and a CPU fallback, so that no guest carries a tensor runtime of its own. MIT.
- [`V-Sekai-fire/interactor-lean-guest`][]: builds a Lean 4 program as a static guest ELF. Apache-2.0.
- [`V-Sekai-fire/interactor-mojo-guest`][]: builds a program in another language as a guest ELF, doing the link
  step itself. Archived. MIT.
- [`V-Sekai-fire/entities-godot-sandbox-gdscript-compiler`][]: a compiler from the engine's script language to guest
  ELFs, with its own intermediate form, an optimizer, a verifier and an interpreter for differential tests.
  BSD-3-Clause. Last push 22 November 2026.
- [`V-Sekai-fire/interactor-guest-cnode`][]: a node of a distributed runtime that hosts a guest inside the engine
  as a library and answers calls over that runtime's distribution. No root license file; a REUSE file names
  the licenses.
- [`V-Sekai-fire/entities-unity-roundtable`], [`V-Sekai-fire/entities-unity-wamr-sandbox-roundtable`][]: benchmarks
  of a WebAssembly runtime against the RISC-V sandbox on four problems. MIT.
- [`V-Sekai-fire/godot-sandbox-programs-rwt`], [`V-Sekai-archive/entities-godot-sandbox-module`],
  [`V-Sekai-archive/service-zone-guest-godot`][]: a starting point for building guest programs, the sandbox as an
  engine module before the branch, and an experiment that boots the whole engine as a guest.

## Every guest, in one table

Each row is public. "Sandbox" means a sandbox-module guest; "script" means a sandbox-module guest written in the
safe script dialect; "FlowRV" means a guest for the authority's interpreter. The license is the one the host
reports; where the root file says otherwise, the row says so.

| Repository | Kind of guest | What it does | License | Last push |
|---|---|---|---|---|
| [`V-Sekai-fire/interactor-voice-guest`] | Sandbox | Voice as sequenced Opus packets with concealment of losses. See [avatars, interaction, voice](prior_art_avatars.md) | MIT | 25 November 2026 |
| [`V-Sekai-fire/interactor-scene-bake-guest`] | Its own host, not the sandbox module | A cut-down engine as a guest that plays a call list (create, set, get, call) and packs the result as an engine scene | MIT; the citation file says MIT and Apache-2.0 | 24 December 2026 |
| [`V-Sekai-fire/interactor-impostor-guest`] | Sandbox | Reads box impostor captures and draws them with depth. See [engine and rendering](prior_art_engine.md) | MIT | 22 December 2026 |
| [`V-Sekai-fire/interactor-mujoco-sandbox-demo-guest`] | Sandbox | A physics library with a public musculoskeletal model, stepped from script, bit for bit repeatable | MIT | 25 November 2026 |
| [`V-Sekai-fire/interactor-anny-follow-guest`] | Script | Poses the parametric body's 104 bones from the body placements of the musculoskeletal model | MIT | 25 November 2026 |
| [`V-Sekai-fire/interactor-anny-fit-guest`] | Sandbox | Fits the parametric body's sliders to segment lengths by a bounded quasi-Newton solve. A skeleton: no guest source yet | Apache-2.0 reported; root file MIT | 3 November 2026 |
| [`V-Sekai-fire/interactor-avbd-guest`] | An RV64 guest of the authority line; this tree carries it as `guests/avbd` | Rigid cubes by augmented vertex block descent, written in Lean with emitted kernels | Not recognised by the host; root file MIT | 15 December 2026 |
| [`V-Sekai-fire/interactor-jolt-guest`] | FlowRV tick interface, built rv64gc | A cube world on a third-party physics library, with the same tick interface as the muscle-physics world guest | MIT | 7 December 2026 |
| [`V-Sekai-fire/interactor-lasso-guest`] | Sandbox | Far-target picking by a pointing cone, with Lean tests | MIT | 25 November 2026 |
| [`V-Sekai-fire/interactor-bake-guest`] | Sandbox | Alpha culling and texture atlases for avatar meshes | MIT | 1 November 2026 |
| [`V-Sekai-fire/interactor-remesh-guest`] | Sandbox | Voxel remesh, simplification and level-of-detail chains | MIT | 22 November 2026 |
| [`V-Sekai-fire/interactor-udim-unpack-guest`] | Sandbox | Unpacks tiled textures | MIT | 22 November 2026 |
| [`V-Sekai-fire/interactor-usd-guest`] | Sandbox | Opens an OpenUSD package from bytes and answers with packed arrays of meshes, skeletons, skins and animation; writes curves, clips and meshes back | MIT | 18 November 2026 |
| [`V-Sekai-fire/interactor-sketch-mesh-guest`] | Sandbox | Pen strokes to a curve network, a surfaced mesh and a sketch graph | MIT | 22 November 2026 |
| [`V-Sekai-fire/contract-tris-to-quads-guest`] | Sandbox | Triangles to quads by a bounded quasi-Newton solve, ported to Lean | MIT | 22 November 2026 |
| [`V-Sekai-fire/interactor-cage-guest`] | Sandbox | A biharmonic cage bind and a cage fit in motion | MIT | 28 November 2026 |
| [`V-Sekai-fire/interactor-drape-guest`] | Sandbox | Cloth draped on a body, on the CPU and the GPU, from Lean kernels | MIT | 22 November 2026 |
| [`V-Sekai-fire/interactor-cloth-fit-guest`] | Sandbox, GPU only | A garment retargeted onto a new body without intersections | MIT | 22 November 2026 |
| [`V-Sekai-fire/interactor-garment-fit-guest`] | Sandbox | The garment fit, one phase a call, with a distance sampler emitted from Lean | MIT | 22 November 2026 |
| [`V-Sekai-fire/interactor-headfit-guest`] | Sandbox | The body model's head fit and expression transfer | MIT | 26 November 2026 |
| [`V-Sekai-fire/interactor-skintokens-guest`] | Sandbox | Automatic rigging by a learned model, returning a rigged binary glTF | Apache-2.0 reported; root file MIT | 26 November 2026 |
| [`V-Sekai-fire/interactor-skintokens-rig-guest`] | Host project for the above | Runs the rig guest on three GPU interfaces | MIT | 1 November 2026 |
| [`V-Sekai-fire/interactor-motion-guest`], [`V-Sekai-fire/interactor-motion-creation-guest`] | Sandbox | Text-to-motion and style-driven motion models, for checking a garment while the avatar moves | MIT; the models' weights have their own terms | 22 December 2026, 3 November 2026 |
| [`V-Sekai-fire/interactor-motion-matching-guest`] | Sandbox | Motion matching as a character controller | MIT | 11 December 2026 |
| [`V-Sekai-fire/interactor-pixal3d-guest`] | Sandbox | An image-to-3D model. Sources still to be copied in | MIT; weights not read | 22 November 2026 |
| [`V-Sekai-fire/interactor-seethrough-guest`] | Sandbox | An illustration to inpainted layers with depth | Apache-2.0; weights not read | 22 November 2026 |
| [`V-Sekai-fire/interactor-omnigen2-guest`] | Sandbox | An image editor model and its scoring, in Lean. First operation only | Apache-2.0; weights not read | 22 November 2026 |
| [`V-Sekai-fire/interactor-solidcraft-guest`] | Sandbox | A solid modeling engine's control interface as guest functions | Apache-2.0 | 22 November 2026 |
| [`V-Sekai-fire/interactor-fabric-zone-guest`] | Sandbox | The earlier fabric's zone, session certificate authority, transport and asset store as guests, with Lean tests | Not recognised by the host; root file MIT | 22 November 2026 |
| [`V-Sekai-fire/interactor-mixer-auth-guest`] | Sandbox | A player's key, its thumbprint and a signed nonce for a relay's door | MIT | 22 November 2026 |
| [`V-Sekai-fire/interactor-zone-router-guest`] | Script | The model of a zone that only routes: it hands each member the others' frames and reads none | MIT | 22 November 2026 |
| [`V-Sekai-fire/interactor-observer-guest`] | Script | One client's check of what a zone relays, by hashes and tags | MIT | 22 November 2026 |
| [`V-Sekai-fire/interactor-replica-guest`] | Script | A shared object as four replicas; an input applies when three reports agree | MIT | 22 November 2026 |
| [`V-Sekai-fire/interactor-curve-guest`] | Script | Remote parts drawn on a cubic curve through judged control points, behind the present | MIT | 22 November 2026 |
| [`V-Sekai-fire/interactor-packets-guest`] | Script | The entity packet codec, and the order of a body's 21 parts on the wire | MIT | 25 November 2026 |
| [`V-Sekai-fire/interactor-packet-residual-guest`] | Script | The 100-byte packet coded losslessly as a prediction and a residual | MIT | 22 November 2026 |
| [`V-Sekai-fire/interactor-otel-guest`] | Script | Spans, metrics and logs built as telemetry bodies that the host sends | MIT | 22 November 2026 |
| [`V-Sekai-archive/interactor-mcp-guest`] | Sandbox | A server for an agent to read the scene tree, as a guest | None reported | 14 October 2026 |
| [`V-Sekai-archive/hypercore-chat-guest`] | Sandbox | Peer-to-peer chat over a distributed hash table, in Lean | None reported | 12 October 2026 |
| [`V-Sekai-archive/interactor-rfdetr-seg-guest`] | Sandbox | Instance segmentation by a learned model | MIT; weights not read | 24 October 2026 |
| [`V-Sekai-archive/interactor-mujoco-cloth-sim`], [`V-Sekai-archive/interactor-taskweft-crowd`] | Sandbox | Deterministic cloth, and a deterministic station crowd, on the muscle-physics library as a guest | MIT | 10 October 2026 |
| [`V-Sekai-archive/interactor-multiplayer-fabric-elf-programs`] | Sandbox | Grid simulation kernels and a planner with a holographic memory | MIT | October 2026 |
| [`V-Sekai-archive/service-zone-guest-gyre`], [`V-Sekai-archive/service-zone-guest-middleham`] | Sandbox | A text game's client and state machine as guests. Archived | None reported | August 2026 |

[`V-Sekai-fire/interactor-presence`] and [`V-Sekai-fire/interactor-presence-gates`] are the parent of the
script guests above (archived, split on 13 November 2026) and the gates that join them on a real body, with
planted zones, senders and viewers that must each be named.

## Logic

### [`V-Sekai-fire/hidama-logic-language`]

- **What it is.** The logic language: rules as data, evaluated over facts. One program has four forms. The
  text form (`gdrel`) has two surfaces, one of its own and one in the engine's script syntax. The shrubbery form
  is the grouped token tree. The glTF form is a graph in `KHR_interactivity` with one draft vendor extension
  for relations. The guest form is goal bytecode placed in a section of a fixed runtime ELF.
- **Kind.** Library and tools, with a guest runtime. The guest it builds is rv64gc with `lp64d`, so it is not
  yet a FlowRV guest for this tree's rv64imac machine.
- **State.** Active. Public. Last push 15 December 2026. Branches [`dev/conde-select`], [`kernel/ground-share`],
  [`notes/proved-kernel`] and [`spike/relation-solver-vulkan`] are separate experiments. One tag,
  [`archive/gltf-interactivity-relations`], keeps the older operation vocabulary.
- **License.** The host reports Apache-2.0; the root file agrees, with a REUSE file.
- **Evidence.** Its own workflow runs the text to shrubbery and the text to graph conversions and its test
  script.
- **Where it meets this project.** [logic](logic.md); task [`four_forms`][plan]. Brought in by pin: the flake fetches
  commit [`e54717f71784`] and builds three of its tools. Of the twelve conversions between four forms, text to
  graph is gated here; text to shrubbery exists upstream; graph to text is partial; graph to guest is partial
  and silent on an operation it does not support; the rest are missing.
- **Related.** [`V-Sekai-fire/hidama-logic-store`], [`V-Sekai-archive/entities-khr-interactivity-samples`].

### Function block diagrams: [`V-Sekai-archive/interactor-taskweft-function-block-diagram`], [`V-Sekai-archive/interactor-taskweft-fbd-static`], [`V-Sekai-archive/interactor-taskweft-function-block-diagram-teacher`]

- **What they are.** A Lean compiler from IEC 61131-3 function block diagrams to a RISC-V guest; a Lean static
  analyser for IEC 60848 sequential charts; and a teacher model with datasets for the diagram language.
- **Kind.** Tool; Lean specification; dataset and model.
- **State.** The first two are archived on the host; the third is open. Public. Last pushes September and
  October 2026.
- **License.** The host reports MIT for the first and third and none for the second.
- **Evidence.** Not read.
- **Where they meet this project.** [logic](logic.md); task [`script_in_3d`][plan]: a diagram of blocks and wires is
  what a script made by hand in 3D looks like. Referenced only. No function block diagram editor was found in
  a public repository; these are a compiler, an analyser and a model.
- **Related.** [`V-Sekai-archive/glTF-InteractivityGraph-AuthoringTool`] (a fork of a third party's graph
  authoring tool, Apache-2.0, last push 20 June 2024), [`V-Sekai/godot_visual_script`] (a fork of the engine's
  former visual script as a module, MIT).

### Planners and personas

#### [`V-Sekai-fire/interactor-taskweft-persona`], [`V-Sekai-fire/interactor-persona-frontier`]

- **What they are.** A persona that answers from a planning domain instead of a neural network: a domain and a
  goal go in, an exact plan comes out. And a guide that walks a person through making a character, one step at
  a time.
- **Kind.** Lean program; tool.
- **State.** Open. Public. Last push 26 November 2026 for both.
- **License.** The host reports MIT for the first. It does not recognise the second's; its files say
  Apache-2.0 or MIT at the user's choice.
- **Evidence.** Not read.
- **Where they meet this project.** [bots and players](bots_and_players.md) and [atelier](atelier.md). Such a
  planner could decide what a bot does; the bot is a participant like any other, with no packet class of its own.
  Referenced only.
- **Related.** [`V-Sekai-fire/interactor-plan-lottie`] (draws a plan as an animated diagram),
  [`V-Sekai-fire/interactor-swiss-family-saga`].

#### The earlier planner line, one line each

- [`V-Sekai/godot-goal-task-planner`][]: a goal and task network planner as an engine module. The host does not
  recognise the license; the root file's first line is an MIT identifier. Last push 22 February 2026.
- [`V-Sekai-archive/interactor-taskweft`], [`V-Sekai-archive/mcp`], [`V-Sekai-archive/plans`],
  [`V-Sekai-archive/transport-mcp-client`][]: the planner plane, its server for agents, its planning domains as
  JSON-LD, and its client. MIT. Last pushes July to October 2026.
- [`V-Sekai-archive/mcp-aria-planner`], [`V-Sekai-archive/interactor-aria-planner`][]: a planner whose domains are
  written as `KHR_interactivity` graphs, and a temporal planner where a persona is its set of capabilities.
  MIT. The first is the nearest prior art to authoring logic as interactivity graphs.
- [`V-Sekai-archive/IPyHOP-temporal`], [`V-Sekai-archive/GTPyhop`][]: a re-entrant planner with time, and a fork of
  the planner it comes from. BSD-3-Clause for the first.
- [`V-Sekai/godot_hierarchical_task_network`], [`V-Sekai-archive/godot-htn-archived`],
  [`V-Sekai-archive/godot-goap`], [`V-Sekai-archive/godot-behavior-tree`], [`V-Sekai-archive/limbo-ai`][]: older
  planners and behavior trees for the engine, some of them forks.
- [`V-Sekai-archive/entities-lean-rebac`], [`V-Sekai-archive/interactor-rebac`][]: access control by relationships,
  as a Lean model and as graph traversal. MIT. These bear on [identity](identity.md): a creator's circle.
- [`V-Sekai-archive/entities-lean-combat`], [`V-Sekai-archive/entities-lean-loot`],
  [`V-Sekai-archive/entities-lean-progression`], [`V-Sekai-archive/entities-lean-shared`][]: game rules as Lean
  cores with shared types. MIT.

### Interactivity authoring, one line each

- [`V-Sekai-archive/entities-khr-interactivity-samples`][]: sample behavior graphs in the JSON form of
  `KHR_interactivity`, for testing a graph runtime or compiler. Apache-2.0. Last push 10 October 2026.
- [`V-Sekai/godot_visual_script`], [`V-Sekai-archive/godot-orchestrator`],
  [`V-Sekai-archive/runtime_godot_block_coding`][]: forks of three visual scripting systems for the engine.
- [`V-Sekai/javascript`], [`V-Sekai/javascript-archive`], [`V-Sekai-archive/godot-luau-script`][]: other script
  languages bound to the engine, as forks or archived modules.

[`archive/gltf-interactivity-relations`]: https://github.com/V-Sekai-fire/hidama-logic-language/releases/tag/archive/gltf-interactivity-relations
[`dev/conde-select`]: https://github.com/V-Sekai-fire/hidama-logic-language/tree/2f038b7b04fca044121e8f9d83b0198f0f6616ea
[`dev/engine-module`]: https://github.com/V-Sekai-fire/godot-sandbox/tree/8a61ddd47ed93bc0d098bbc22dd6ae67f1dfa031
[`dev/packed-array-calls`]: https://github.com/V-Sekai-fire/godot-sandbox/tree/1b77592075e32794d8677a48d58e8b2a46696d8e
[`dev/web-jspi`]: https://github.com/V-Sekai-fire/godot-sandbox/tree/9bd2bbcf59179594611247432e45b050171a2a25
[`e54717f71784`]: https://github.com/V-Sekai-fire/hidama-logic-language/commit/e54717f71784169fad272a09ed5a27f752d31e90
[`kernel/ground-share`]: https://github.com/V-Sekai-fire/hidama-logic-language/tree/6189f6d6d43cbe7a84b5dda9094d5a996e982543
[`notes/proved-kernel`]: https://github.com/V-Sekai-fire/hidama-logic-language/tree/4d61f8c5457dcf6470fac132e7548c71ed18caf9
[`spike/relation-solver-vulkan`]: https://github.com/V-Sekai-fire/hidama-logic-language/tree/4871306c342703e1d666b3cfac981a02c7579af2
[`V-Sekai-archive/entities-godot-sandbox-module`]: https://github.com/V-Sekai-archive/entities-godot-sandbox-module
[`V-Sekai-archive/entities-khr-interactivity-samples`]: https://github.com/V-Sekai-archive/entities-khr-interactivity-samples
[`V-Sekai-archive/entities-lean-combat`]: https://github.com/V-Sekai-archive/entities-lean-combat
[`V-Sekai-archive/entities-lean-loot`]: https://github.com/V-Sekai-archive/entities-lean-loot
[`V-Sekai-archive/entities-lean-progression`]: https://github.com/V-Sekai-archive/entities-lean-progression
[`V-Sekai-archive/entities-lean-rebac`]: https://github.com/V-Sekai-archive/entities-lean-rebac
[`V-Sekai-archive/entities-lean-shared`]: https://github.com/V-Sekai-archive/entities-lean-shared
[`V-Sekai-archive/glTF-InteractivityGraph-AuthoringTool`]: https://github.com/V-Sekai-archive/glTF-InteractivityGraph-AuthoringTool
[`V-Sekai-archive/godot-behavior-tree`]: https://github.com/V-Sekai-archive/godot-behavior-tree
[`V-Sekai-archive/godot-goap`]: https://github.com/V-Sekai-archive/godot-goap
[`V-Sekai-archive/godot-htn-archived`]: https://github.com/V-Sekai-archive/godot-htn-archived
[`V-Sekai-archive/godot-luau-script`]: https://github.com/V-Sekai-archive/godot-luau-script
[`V-Sekai-archive/godot-orchestrator`]: https://github.com/V-Sekai-archive/godot-orchestrator
[`V-Sekai-archive/GTPyhop`]: https://github.com/V-Sekai-archive/GTPyhop
[`V-Sekai-archive/hypercore-chat-guest`]: https://github.com/V-Sekai-archive/hypercore-chat-guest
[`V-Sekai-archive/interactor-aria-planner`]: https://github.com/V-Sekai-archive/interactor-aria-planner
[`V-Sekai-archive/interactor-mcp-guest`]: https://github.com/V-Sekai-archive/interactor-mcp-guest
[`V-Sekai-archive/interactor-mujoco-cloth-sim`]: https://github.com/V-Sekai-archive/interactor-mujoco-cloth-sim
[`V-Sekai-archive/interactor-multiplayer-fabric-elf-programs`]: https://github.com/V-Sekai-archive/interactor-multiplayer-fabric-elf-programs
[`V-Sekai-archive/interactor-rebac`]: https://github.com/V-Sekai-archive/interactor-rebac
[`V-Sekai-archive/interactor-rfdetr-seg-guest`]: https://github.com/V-Sekai-archive/interactor-rfdetr-seg-guest
[`V-Sekai-archive/interactor-taskweft-crowd`]: https://github.com/V-Sekai-archive/interactor-taskweft-crowd
[`V-Sekai-archive/interactor-taskweft-fbd-static`]: https://github.com/V-Sekai-archive/interactor-taskweft-fbd-static
[`V-Sekai-archive/interactor-taskweft-function-block-diagram-teacher`]: https://github.com/V-Sekai-archive/interactor-taskweft-function-block-diagram-teacher
[`V-Sekai-archive/interactor-taskweft-function-block-diagram`]: https://github.com/V-Sekai-archive/interactor-taskweft-function-block-diagram
[`V-Sekai-archive/interactor-taskweft`]: https://github.com/V-Sekai-archive/interactor-taskweft
[`V-Sekai-archive/IPyHOP-temporal`]: https://github.com/V-Sekai-archive/IPyHOP-temporal
[`V-Sekai-archive/limbo-ai`]: https://github.com/V-Sekai-archive/limbo-ai
[`V-Sekai-archive/mcp-aria-planner`]: https://github.com/V-Sekai-archive/mcp-aria-planner
[`V-Sekai-archive/mcp`]: https://github.com/V-Sekai-archive/mcp
[`V-Sekai-archive/plans`]: https://github.com/V-Sekai-archive/plans
[`V-Sekai-archive/runtime_godot_block_coding`]: https://github.com/V-Sekai-archive/runtime_godot_block_coding
[`V-Sekai-archive/service-zone-guest-godot`]: https://github.com/V-Sekai-archive/service-zone-guest-godot
[`V-Sekai-archive/service-zone-guest-gyre`]: https://github.com/V-Sekai-archive/service-zone-guest-gyre
[`V-Sekai-archive/service-zone-guest-middleham`]: https://github.com/V-Sekai-archive/service-zone-guest-middleham
[`V-Sekai-archive/transport-mcp-client`]: https://github.com/V-Sekai-archive/transport-mcp-client
[`V-Sekai-fire/contract-ggml-rd-guest`]: https://github.com/V-Sekai-fire/contract-ggml-rd-guest
[`V-Sekai-fire/contract-guest-common-guest`]: https://github.com/V-Sekai-fire/contract-guest-common-guest
[`V-Sekai-fire/contract-guest-runtime`]: https://github.com/V-Sekai-fire/contract-guest-runtime
[`V-Sekai-fire/contract-tris-to-quads-guest`]: https://github.com/V-Sekai-fire/contract-tris-to-quads-guest
[`V-Sekai-fire/entities-godot-sandbox-gdscript-compiler`]: https://github.com/V-Sekai-fire/entities-godot-sandbox-gdscript-compiler
[`V-Sekai-fire/entities-libriscv`]: https://github.com/V-Sekai-fire/entities-libriscv
[`V-Sekai-fire/entities-unity-roundtable`]: https://github.com/V-Sekai-fire/entities-unity-roundtable
[`V-Sekai-fire/entities-unity-wamr-sandbox-roundtable`]: https://github.com/V-Sekai-fire/entities-unity-wamr-sandbox-roundtable
[`V-Sekai-fire/godot-sandbox-programs-rwt`]: https://github.com/V-Sekai-fire/godot-sandbox-programs-rwt
[`V-Sekai-fire/godot-sandbox`]: https://github.com/V-Sekai-fire/godot-sandbox
[`V-Sekai-fire/hidama-flowrv`]: https://github.com/V-Sekai-fire/hidama-flowrv
[`V-Sekai-fire/hidama-logic-language`]: https://github.com/V-Sekai-fire/hidama-logic-language
[`V-Sekai-fire/hidama-logic-store`]: https://github.com/V-Sekai-fire/hidama-logic-store
[`V-Sekai-fire/interactor-anny-fit-guest`]: https://github.com/V-Sekai-fire/interactor-anny-fit-guest
[`V-Sekai-fire/interactor-anny-follow-guest`]: https://github.com/V-Sekai-fire/interactor-anny-follow-guest
[`V-Sekai-fire/interactor-avbd-guest`]: https://github.com/V-Sekai-fire/interactor-avbd-guest
[`V-Sekai-fire/interactor-bake-guest`]: https://github.com/V-Sekai-fire/interactor-bake-guest
[`V-Sekai-fire/interactor-cage-guest`]: https://github.com/V-Sekai-fire/interactor-cage-guest
[`V-Sekai-fire/interactor-cloth-fit-guest`]: https://github.com/V-Sekai-fire/interactor-cloth-fit-guest
[`V-Sekai-fire/interactor-curve-guest`]: https://github.com/V-Sekai-fire/interactor-curve-guest
[`V-Sekai-fire/interactor-drape-guest`]: https://github.com/V-Sekai-fire/interactor-drape-guest
[`V-Sekai-fire/interactor-fabric-zone-guest`]: https://github.com/V-Sekai-fire/interactor-fabric-zone-guest
[`V-Sekai-fire/interactor-garment-fit-guest`]: https://github.com/V-Sekai-fire/interactor-garment-fit-guest
[`V-Sekai-fire/interactor-guest-cnode`]: https://github.com/V-Sekai-fire/interactor-guest-cnode
[`V-Sekai-fire/interactor-headfit-guest`]: https://github.com/V-Sekai-fire/interactor-headfit-guest
[`V-Sekai-fire/interactor-impostor-guest`]: https://github.com/V-Sekai-fire/interactor-impostor-guest
[`V-Sekai-fire/interactor-jolt-guest`]: https://github.com/V-Sekai-fire/interactor-jolt-guest
[`V-Sekai-fire/interactor-lasso-guest`]: https://github.com/V-Sekai-fire/interactor-lasso-guest
[`V-Sekai-fire/interactor-lean-guest`]: https://github.com/V-Sekai-fire/interactor-lean-guest
[`V-Sekai-fire/interactor-mixer-auth-guest`]: https://github.com/V-Sekai-fire/interactor-mixer-auth-guest
[`V-Sekai-fire/interactor-mojo-guest`]: https://github.com/V-Sekai-fire/interactor-mojo-guest
[`V-Sekai-fire/interactor-motion-creation-guest`]: https://github.com/V-Sekai-fire/interactor-motion-creation-guest
[`V-Sekai-fire/interactor-motion-guest`]: https://github.com/V-Sekai-fire/interactor-motion-guest
[`V-Sekai-fire/interactor-motion-matching-guest`]: https://github.com/V-Sekai-fire/interactor-motion-matching-guest
[`V-Sekai-fire/interactor-mujoco-sandbox-demo-guest`]: https://github.com/V-Sekai-fire/interactor-mujoco-sandbox-demo-guest
[`V-Sekai-fire/interactor-observer-guest`]: https://github.com/V-Sekai-fire/interactor-observer-guest
[`V-Sekai-fire/interactor-omnigen2-guest`]: https://github.com/V-Sekai-fire/interactor-omnigen2-guest
[`V-Sekai-fire/interactor-otel-guest`]: https://github.com/V-Sekai-fire/interactor-otel-guest
[`V-Sekai-fire/interactor-packet-residual-guest`]: https://github.com/V-Sekai-fire/interactor-packet-residual-guest
[`V-Sekai-fire/interactor-packets-guest`]: https://github.com/V-Sekai-fire/interactor-packets-guest
[`V-Sekai-fire/interactor-persona-frontier`]: https://github.com/V-Sekai-fire/interactor-persona-frontier
[`V-Sekai-fire/interactor-pixal3d-guest`]: https://github.com/V-Sekai-fire/interactor-pixal3d-guest
[`V-Sekai-fire/interactor-plan-lottie`]: https://github.com/V-Sekai-fire/interactor-plan-lottie
[`V-Sekai-fire/interactor-presence-gates`]: https://github.com/V-Sekai-fire/interactor-presence-gates
[`V-Sekai-fire/interactor-presence`]: https://github.com/V-Sekai-fire/interactor-presence
[`V-Sekai-fire/interactor-remesh-guest`]: https://github.com/V-Sekai-fire/interactor-remesh-guest
[`V-Sekai-fire/interactor-replica-guest`]: https://github.com/V-Sekai-fire/interactor-replica-guest
[`V-Sekai-fire/interactor-scene-bake-guest`]: https://github.com/V-Sekai-fire/interactor-scene-bake-guest
[`V-Sekai-fire/interactor-seethrough-guest`]: https://github.com/V-Sekai-fire/interactor-seethrough-guest
[`V-Sekai-fire/interactor-sketch-mesh-guest`]: https://github.com/V-Sekai-fire/interactor-sketch-mesh-guest
[`V-Sekai-fire/interactor-skintokens-guest`]: https://github.com/V-Sekai-fire/interactor-skintokens-guest
[`V-Sekai-fire/interactor-skintokens-rig-guest`]: https://github.com/V-Sekai-fire/interactor-skintokens-rig-guest
[`V-Sekai-fire/interactor-solidcraft-guest`]: https://github.com/V-Sekai-fire/interactor-solidcraft-guest
[`V-Sekai-fire/interactor-swiss-family-saga`]: https://github.com/V-Sekai-fire/interactor-swiss-family-saga
[`V-Sekai-fire/interactor-taskweft-persona`]: https://github.com/V-Sekai-fire/interactor-taskweft-persona
[`V-Sekai-fire/interactor-udim-unpack-guest`]: https://github.com/V-Sekai-fire/interactor-udim-unpack-guest
[`V-Sekai-fire/interactor-usd-guest`]: https://github.com/V-Sekai-fire/interactor-usd-guest
[`V-Sekai-fire/interactor-voice-guest`]: https://github.com/V-Sekai-fire/interactor-voice-guest
[`V-Sekai-fire/interactor-zone-router-guest`]: https://github.com/V-Sekai-fire/interactor-zone-router-guest
[`V-Sekai-fire/repository-riscv64-sysroot`]: https://github.com/V-Sekai-fire/repository-riscv64-sysroot
[`V-Sekai/godot-goal-task-planner`]: https://github.com/V-Sekai/godot-goal-task-planner
[`V-Sekai/godot_hierarchical_task_network`]: https://github.com/V-Sekai/godot_hierarchical_task_network
[`V-Sekai/godot_visual_script`]: https://github.com/V-Sekai/godot_visual_script
[`V-Sekai/javascript-archive`]: https://github.com/V-Sekai/javascript-archive
[`V-Sekai/javascript`]: https://github.com/V-Sekai/javascript
[plan]: CORE.md#countermeasures-and-plan

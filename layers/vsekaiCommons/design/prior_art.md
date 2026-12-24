# Prior art: what the organisations' other repositories already hold

This page is the index of a standing catalogue. It says which experiments, tools, specifications and assets
exist in the public repositories of five organisations, outside this repository, so that a task of the plan in
[CORE.md](CORE.md) starts from what exists and nobody has to be reminded of it one piece at a time. What this
repository itself holds is catalogued on another page.

State: a catalogue, not a contract. It binds nothing. Read on 23 December 2026. A repository changes after it is
read, so an entry gives its last push, and a claim about a file is a claim about that day.

## How it was read

- The organisations are `V-Sekai-fire`, `V-Sekai`, `V-Sekai-archive`, `sinew-mocap` and `chibifire-stages`.
- Every repository was listed through the host's public interface, without a sign-in. That gives the name, the
  state, the last push, and the license the host derives.
- For a repository with a full entry on an area page, the opening of the README and the root license file
  were read from the default branch. A one-line entry for a fork, or for an older repository of
  `V-Sekai-archive`, can rest on the host's description alone. For the engine repository, every branch was
  read by its commits. For a few repositories the file tree was read.
- Notes that earlier studies in this work had made were used as a start and checked against the public files.
- Nothing fetched was built or run. "Evidence" in an entry is what the repository's own files record.
- No person is named, and no license's copyright line is quoted: an entry gives the license's name.

A name that can be opened is a link: a repository to its front page, and a branch, a commit, a release, a file or a
folder to the commit it was at when it was linked, on 24 December 2026. A path of this repository links to the
public repository that this one continues; "(earlier version)" beside it says that the file here has changed since,
and a path with no link isn't public yet.

## The shape of an entry

Every full entry has the same fields, in this order.

| Field | What it holds |
|---|---|
| Name | The organisation and repository, and the branch when the innovation is a branch |
| What it is | One or two plain sentences |
| Kind | Engine branch, engine module, add-on, guest program, service, library, Lean specification or proof, dataset or model, asset, design record, or tool. For a guest it says which kind: a guest for the engine's sandbox module, or a FlowRV guest for the authority. See [guests and logic](prior_art_guests.md) |
| State | Active, finished, experiment with a recorded result, scaffold with no working code, or archived; public; the last push |
| License | What the host reports and what the files say, with any term that restricts use |
| Evidence | Its own tests or gates, as its files record |
| Where it meets this project | The page of this contract and the task of the plan it serves; whether it is in this repository already, with the path and the pin, or only referenced; and what bringing it in would take |
| Related | Other entries |

A repository of less weight has one line with the same facts in short. A branch has a row in a table whose
shared facts are stated once above the table.

## The pages

By area:

- [engine and rendering, splats, impostors and level of detail](prior_art_engine.md): the engine line and each
  of its branches, toon shading, transparency, Gaussian splats, impostors.
- [avatars, interaction, voice and audio](prior_art_avatars.md): the VRM add-on, import from and export to
  other platforms, the two characters, the interaction system and the lasso, driving OpenXR without a person,
  the voice guest, speech, spatial audio.
- [guests and logic](prior_art_guests.md): the two kinds of guest, the common guest contract and its hashing
  rule, every guest in one table, the logic language and its four forms, function block diagrams, planners
  and personas.
- [physics and bodies](prior_art_physics.md): rigid bodies, the musculoskeletal work, the parametric body, cloth
  and garments, and the body calibration and motion capture organisation with its license findings.
- [networking and servers, content and storage](prior_art_servers.md): the hidama line, accounts and the
  earlier back ends, relays and transports, wire contracts, casync, the design record.
- [world building, documentation and operations](prior_art_world.md): the meshing pen, sketching, CSG, scene
  export and bake, stages, manuals and records, and operations by name only.

Every public repository, by organisation:

| Organisation | Public repositories | Described on an area page | Placed in an area by the list alone | Marked unrelated | List |
|---|---|---|---|---|---|
| `V-Sekai-fire` | 187 | 164 | 20 | 3 | [list](prior_art_list_v_sekai_fire.md) |
| `V-Sekai` | 240 | 125 | 108 | 7 | [list](prior_art_list_v_sekai.md) |
| `V-Sekai-archive` | 919 | 173 | 625 | 121 | [list](prior_art_list_v_sekai_archive.md) |
| `sinew-mocap` | 11 | 11 | 0 | 0 | [list](prior_art_list_others.md) |
| `chibifire-stages` | 35 | 20 | 10 | 5 | [list](prior_art_list_others.md) |

A repository "placed by the list alone" was put in an area by its name, and nothing of it was read. That is
625 of the 919 in `V-Sekai-archive`, where 350 repositories are forks of other people's projects. Read such
a repository before relying on its row.

## Already in this repository

| Repository | Where it is here | Pin |
|---|---|---|
| [`V-Sekai-fire/godot-4-8-stable`] | Fetched, not vendored: `.#godot-engine-source` | Commit [`780382cd0c1f`], the branch [`pins/assembled-25471dd2`]. It has no speech, spatial audio or WebTransport module |
| [`V-Sekai-fire/entities-godot`] | Fetched: `.#client-engine-windows`, the engine build that `client/` runs on | Release [`v0.0.0-20261208040009-1437b1cd6e5a`] |
| [`V-Sekai-fire/hidama-cube-sandbox`] | `client/` | Commit [`30719286df21`] of `main`; the tree has grown since |
| [`V-Sekai-fire/godot-vrm`] | `client/addons/vrm` and [`client/addons/Godot-MToon-Shader`] | Commit [`dfadba0dfb11`], the release 2.1.1 |
| [`chibifire-stages/character-mire`] | Not in the tree: the client fetches one file to a cache outside it | Commit [`cc9e4fb76fc5`], with the file's SHA-256 checked |
| [`V-Sekai-fire/hidama-logic-language`] | Fetched by the flake, which builds three of its tools | Commit [`e54717f71784`] |
| [`V-Sekai-fire/hidama-netphysd`], [`V-Sekai-fire/hidama-island`], [`V-Sekai-fire/hidama-logic-store`], [`V-Sekai-fire/hidama-flowrv`], [`V-Sekai-fire/hidama-wt`] | [`fdbserver/netphys/`] (earlier version) and [`contrib/fz/`] (earlier version), as a carve | No single commit: [`fdbserver/netphys/CARVE_MAP.md`] is the map |
| [`V-Sekai-fire/interactor-avbd-guest`] | [`guests/avbd`] | No commit recorded in the pages read |
| [`V-Sekai-fire/interactor-lean-guest`] | [`guests/lean`] | No commit recorded in the pages read |
| [`V-Sekai-fire/contract-entity-packet`] | Its emitted codec, used under [`fdbserver/netphys/`] (earlier version) and in `client/cube_sandbox/entity_packet.gd` | Tracked by name in [PROTOCOL.md](PROTOCOL.md) |
| [`V-Sekai-fire/anime-atelier`] | `editor/` is the same line of work | An archived fork; the README is the editor's |

Two of these have no recorded commit. Recording one is a small step that makes a later comparison possible.

## On the plan's path but not brought in

| Task | What it needs | Where it is |
|---|---|---|
| [`engine_build`][plan] | One engine with transport, speech and the lasso, built for the client's platform | [`V-Sekai-fire/godot-4-8-stable`], branch [`engine/transport-speech-lasso`]; with transparency and capsules, [`engine/transport-speech-lasso-transparency-capsules-2`] |
| [`pointing`][plan] | The lasso in C++, and a 3D hit mapped to a panel | [`V-Sekai-archive/lasso`] and the `engine/*` branches; [`V-Sekai/interaction_system`] with [`V-Sekai/canvas_plane`] |
| [`vrm_local`][plan] | Head hiding for first person; arms that follow hands; a body fitted to the person | [`V-Sekai-fire/godot-vrm`] (`perform_head_hiding`); [`V-Sekai-fire/entities-godot`] branches [`archived/joint-limitation`] and [`archived/composable-ik-primitive`]; the method of [`sinew-mocap/solve`] |
| [`tapered_capsule_collider`][plan] | The shape in the engine | [`V-Sekai-fire/godot-4-8-stable`], branch [`dev/tapered-capsules`] |
| [`speech_actor`][plan], [`voice_heard`][plan] | The codec as an rv64imac guest; a relay that forwards without reading | [`V-Sekai-fire/interactor-voice-guest`] (its plain C codec); [`V-Sekai-fire/transport-zone-relay`] as the model; branch [`dev/speech`] for the client side |
| [`reverb_actor`][plan] | A tracer and a reverb description | [`V-Sekai-fire/godot-4-8-stable`], branch [`dev/spatial-audio`] (a seeded bake, to be cut into steps for an actor) |
| [`four_forms`][plan] | The guest form of a script, and the missing conversions | [`V-Sekai-fire/hidama-logic-language`] (its graph-to-guest compiler, built rv64gc today) |
| [`script_in_3d`][plan] | Blocks and wires as a program | [`V-Sekai-archive/interactor-taskweft-function-block-diagram`]; [`V-Sekai-archive/entities-khr-interactivity-samples`]; [`V-Sekai-archive/mcp-aria-planner`] |
| [`accounts`][plan], [`sign_in_real`][plan] | Sessions, the device grant, the avatar-host sign-in | [`V-Sekai-fire/contract-zone-backend`]; [`V-Sekai/uro`], pull request 122 |
| [`vrchat_in`][plan] | A package or avatar brought in; scripts converted | [`V-Sekai/unidot_importer`]; [`V-Sekai-fire/udon2godot`]; [`V-Sekai-fire/guidpack-yamlld`] |
| [`vrchat_out`][plan] | A form that uploads | [`V-Sekai-archive/VRMConverterForVRChat`], which needs another engine's editor |
| [`world_import`][plan] | A scene baked from a call list | [`V-Sekai-fire/interactor-scene-bake-guest`] |
| [`build_and_party`][plan], [`character_publish`][plan] | Strokes in a headset; a curve network to a surface; a garment on a body | [`V-Sekai-fire/transport-meshing-pen`]; [`V-Sekai-fire/interactor-sketch-mesh-guest`]; the garment guests on [physics and bodies](prior_art_physics.md) |
| [`character_wear`][plan] | The two characters | [`chibifire-stages/character-marocchino`] (no VRM yet); [`chibifire-stages/character-mille-mire-feuille`] |
| [`presence_gate`][plan] | Impostors for halo 1 and halo 2; levels of detail for an avatar loaded at run time | [`V-Sekai-fire/interactor-impostor-guest`]; [`V-Sekai-fire/interactor-remesh-guest`] |
| [`stand_ins`][plan], [`headset_bot`][plan] | The real OpenXR path driven with no person | [`V-Sekai-fire/interactor-xr-pilot`] |
| [`inventory_store`][plan] | Content as chunks | The casync repositories on [networking and servers](prior_art_servers.md); RFD 1036 and RFD 1141 in [`V-Sekai-fire/rfds`] |
| [`front_door`][plan] | What a security readiness review expects of the three faces | [`V-Sekai-fire/hidama-netphysd`], the readiness document under [`hidama-fdb/docs/compliance/`] |

## Forgotten

Prior art that no page of the contract and no task of the plan mentions today, with the page that should point
at it.

| Prior art | Where it is | The page that should point at it |
|---|---|---|
| Head hiding for first person | [`V-Sekai-fire/godot-vrm`], [`addons/vrm/vrm_utils.gd`] | [avatars and props](avatars_and_props.md), [client](client.md) |
| The two characters, and that no other named sample is used | [`chibifire-stages/character-marocchino`], [`chibifire-stages/character-mille-mire-feuille`] | [avatars and props](avatars_and_props.md) |
| Order-independent transparency, with its test scenes | Branch [`dev/order-independent-transparency`]; [`V-Sekai-fire/entities-order-independent-transparency`] | [client](client.md) |
| Shader templates, and the toon shader parameter map | Branch [`dev/shader-templates`]; [`V-Sekai-fire/entities-godot-toon-shaders`] | [client](client.md) |
| Driving OpenXR with no person | [`V-Sekai-fire/interactor-xr-pilot`] | [bots and players](bots_and_players.md), [gate](gate.md) |
| The Gaussian splat add-on | [`V-Sekai-archive/entities-godot-3dgs`] | [presence](presence.md), [interop](interop.md) |
| The impostor guest, the remesh guest, and levels of detail for a run-time avatar | [`V-Sekai-fire/interactor-impostor-guest`], [`V-Sekai-fire/interactor-remesh-guest`] | [presence](presence.md) |
| The musculoskeletal work | [`V-Sekai-fire/interactor-mujoco-sandbox-demo-guest`], [`V-Sekai-fire/interactor-anny-follow-guest`], [`V-Sekai-fire/entities-muscle-course`] | [avatars and props](avatars_and_props.md) |
| Body calibration and motion capture, with its license findings | The organisation `sinew-mocap` | [avatars and props](avatars_and_props.md) |
| The rig scaler by arm span | [`V-Sekai-fire/entities-multiplayer-fabric-rx`], [`addons/xr_rig_calibrator`] | [client](client.md) |
| Joint limits, a composable inverse-kinematics primitive, face tracking through OpenXR | [`V-Sekai-fire/entities-godot`], branches under `archived/` | [avatars and props](avatars_and_props.md) |
| Eye tracking sent as avatar parameters | [`V-Sekai-fire/frame-eye-osc`], [`V-Sekai-fire/Open-tobii`] | [avatars and props](avatars_and_props.md) |
| Function block diagrams as programs | [`V-Sekai-archive/interactor-taskweft-function-block-diagram`] and its two companions | [logic](logic.md) |
| Planners and personas | [`V-Sekai-fire/interactor-taskweft-persona`], [`V-Sekai/godot-goal-task-planner`], [`V-Sekai-archive/interactor-taskweft`] | [bots and players](bots_and_players.md), [entity packet](entity_packet.md) (the persona class) |
| Interactivity sample graphs, and a planner whose domains are such graphs | [`V-Sekai-archive/entities-khr-interactivity-samples`], [`V-Sekai-archive/mcp-aria-planner`] | [logic](logic.md) |
| A compiler from the engine's script language to guests | [`V-Sekai-fire/entities-godot-sandbox-gdscript-compiler`] | [logic](logic.md), [guest calls](guest_calls.md) |
| The common guest contract, and that there are two kinds of guest | [`V-Sekai-fire/contract-guest-common-guest`], [`V-Sekai-fire/contract-guest-runtime`] | [guest calls](guest_calls.md), [hashing](hashing.md) |
| The zone relay that reads no frame, and the router and observer models | [`V-Sekai-fire/transport-zone-relay`], [`V-Sekai-fire/interactor-zone-router-guest`], [`V-Sekai-fire/interactor-observer-guest`] | [voice](voice.md), [transport](transport.md) |
| Lean models of interest, connection states and transport concurrency | [`V-Sekai-archive/contract-interest-mgmt`], [`V-Sekai-archive/contract-connection-fsm`], [`V-Sekai-archive/contract-http3-queue`] | [presence](presence.md), [transport](transport.md) |
| The design record and its serials | [`V-Sekai-fire/rfds`]; [`V-Sekai-fire/hidama-netphysd`] under [`hidama-fdb/docs/rfd/`] | [notes on the design](design_notes.md) |
| The record on asset forms (OpenUSD inside, glTF, VRM or a zipped package for transmission) | [`V-Sekai-fire/rfds`], RFD 2431 | [interop](interop.md) |
| Motion matching as a character controller | [`V-Sekai-fire/interactor-motion-matching-guest`], [`V-Sekai/godot-motion-matching`] | [moving](moving.md) |
| OpenUSD read in a guest | [`V-Sekai-fire/interactor-usd-guest`] | [interop](interop.md) |
| A ready world to stand in | [`V-Sekai-fire/entities-sakuragaoka-station`] | [world](world.md) |
| A character creator over the parametric body, and the garment stages | [`V-Sekai-archive/entities-anny-creator`]; the garment guests | [atelier](atelier.md) |
| A client in a browser: the WebGPU driver and web templates | Branches [`dev/webgpu`], [`dev/web-template-flake`] | [client](client.md) |
| The branches of the client's own source repository | [`V-Sekai-fire/hidama-cube-sandbox`][]: [`client/xr-rig`], [`client/toon-shader`], [`client/store-publish`] | [client](client.md) |
| The security readiness document | [`V-Sekai-fire/hidama-netphysd`], [`hidama-fdb/docs/compliance/`] | [front door](front_door.md), [identity](identity.md) |
| The same method as this catalogue, for licenses | [`V-Sekai-fire/repository-public-inventory`] | [gate](gate.md) |

## Restricted

Everything found whose license or terms forbid a use the project might assume.

| What | The restriction | What to do |
|---|---|---|
| [`sinew-mocap/mount-drift`][]: the trained weights of the calibrator | Trained with a published method's reference code that states no license; the weights are in a release, not the tree | Do not ship the weights. Retrain with code the project may use, or use the method of [`sinew-mocap/solve`] |
| `sinew-mocap`: nine of eleven repositories | No license file, so no permission to reuse, whatever identifiers the source files carry | Add a license file to each before anything is taken from them |
| [`V-Sekai-fire/musclemimic_models`], [`V-Sekai-fire/muscle-mimic`] | One arm model inside the full-body model is under BSD-3-Clause with a non-commercial restriction | Keep that arm data out of this tree and out of any published build |
| [`chibifire-stages/character-marocchino`] | Apache-2.0, and the author's summary also prohibits use for slander or in offensive contexts | Keep the author's [`readme/`] with the model; do not present her in such a context |
| [`chibifire-stages/character-mille-mire-feuille`], [`chibifire-stages/character-mire-cafemohka`] | Apache-2.0 on the condition that the source is credited or the license file is kept with the model | Keep the notice with every copy, as `client/tools/MIRE_NOTICE.txt` does |
| Any other named character | Two sample characters only are allowed | Do not use [`chibifire-stages/elaina-summerwhitedress-stage`] (CC-BY-4.0), the samples in [`V-Sekai-fire/godot-vrm`], or any other named avatar as a sample |
| [`V-Sekai-fire/godot-vrm`][]: [`vrm_samples/`] | The sample models have their own terms, outside the add-on's MIT | Do not copy the samples; this tree has only [`addons/`] |
| [`V-Sekai-fire/interactor-impostor-guest`] | The tool that makes captures is not published; captures come from a third party's service | Do not put the format on the path until captures can be made by a tool the project may run |
| [`V-Sekai-archive/entities-godot-3dgs`] | The shader was adapted from a viewer the files do not name | Find and record the source's license before reuse |
| [`V-Sekai-fire/mixer`] | GPL-3.0 | Copy nothing from it into this tree |
| [`V-Sekai/TOOL_quad_mesh_generator`], [`V-Sekai/blender-rignet`], [`V-Sekai/V-Sekai.rig_net`] | GPL-3.0 | Copy nothing from them into this tree |
| [`V-Sekai-archive/casync`] | LGPL-2.1 | Link only; this tree's casync parts are its own |
| [`V-Sekai-archive/VRMConverterForVRChat`], [`V-Sekai-archive/usd-converter-for-vrchat`], [`V-Sekai-fire/multiplayer-fabric-webtransport`], [`V-Sekai-fire/openbao-fdb`] | MPL-2.0: a changed file stays under it | Keep their files separate from Apache-2.0 files |
| Engine branch [`dev/speech`][]: the echo canceller | No entry for it was found in the branch's third-party license list | Add the entry before a build that includes it is published |
| Engine branch [`dev/spatial-audio`][]: the head-related transfer functions and the linear algebra library | The transfer function data has its own license file, not read; the library's tree also carries license files other than MPL-2.0 | Read both and list them in the build's notices |
| Model weights behind the rigging, motion, image and segmentation guests | The repositories are MIT or Apache-2.0; the weights have their own terms, which were not read | Read each model's terms before it is used |
| [`V-Sekai/preconditioner-for-cloth-and-deformable-body-simulation`], [`V-Sekai-archive/contract-anny`], and each repository a list marks "not recognised by the host" or "none reported" | No license the host can see | Read the files; without a license there is no permission |
| Repositories where the host and the root file disagree: [`V-Sekai-fire/entities-order-independent-transparency`], [`V-Sekai-fire/interactor-xr-pilot`], [`V-Sekai-fire/contract-cineform-movie-writer`], [`V-Sekai-fire/entities-muscle-course`], [`V-Sekai-fire/datasource-anny-render-corpus`], [`V-Sekai-fire/service-bao-sqlite-fdb`], [`V-Sekai-fire/interactor-anny-fit-guest`], [`V-Sekai-fire/interactor-skintokens-guest`] | The host reports Apache-2.0 and the root license file is MIT text | Make the two agree in each repository |
| The cross toolchain behind [`V-Sekai-archive/osxcross`] | The vendor's development kit may not be redistributed | Do not publish it |
| glTF `KHR_gaussian_splatting` | The specification's terms grant no patent license | Note it where splats are adopted |

## Could not read

Private repositories were deliberately not read and are not listed.

What else was not read, among the public repositories:

- The 899 repositories that the lists place by name alone, or mark unrelated: nothing of them was read.
- Branches other than the default one, except in the engine repository, where each branch was read by its
  commit subjects and not by its files.
- License texts in full, the weights of any model, and any release's files.
- Issues, pull requests and discussions, except the one pull request named on
  [networking and servers](prior_art_servers.md), which an earlier study had read.

[`30719286df21`]: https://github.com/V-Sekai-fire/hidama-cube-sandbox/commit/30719286df215f2f45e8722365afcc257b71f075
[`780382cd0c1f`]: https://github.com/V-Sekai-fire/godot-4-8-stable/commit/780382cd0c1f1ab873a8af5a150882c0aba754ee
[`addons/`]: https://github.com/V-Sekai-fire/godot-vrm/tree/dfadba0dfb11ea39d53f667d7613bc8c7aa9bcd2/addons
[`addons/vrm/vrm_utils.gd`]: https://github.com/V-Sekai-fire/godot-vrm/blob/dfadba0dfb11ea39d53f667d7613bc8c7aa9bcd2/addons/vrm/vrm_utils.gd
[`addons/xr_rig_calibrator`]: https://github.com/V-Sekai-fire/entities-multiplayer-fabric-rx/tree/c4717871c2533bb685c3468885078a698355e3de/addons/xr_rig_calibrator
[`archived/composable-ik-primitive`]: https://github.com/V-Sekai-fire/entities-godot/tree/1b0a69eeddc9dc08a57cd0bf94f1700e29e937fb
[`archived/joint-limitation`]: https://github.com/V-Sekai-fire/entities-godot/tree/9e498f10d43fcf694ad14aec80cf685b71277247
[`cc9e4fb76fc5`]: https://github.com/chibifire-stages/character-mire/commit/cc9e4fb76fc523aaa5d26a09facb485f4833c24f
[`chibifire-stages/character-marocchino`]: https://github.com/chibifire-stages/character-marocchino
[`chibifire-stages/character-mille-mire-feuille`]: https://github.com/chibifire-stages/character-mille-mire-feuille
[`chibifire-stages/character-mire-cafemohka`]: https://github.com/chibifire-stages/character-mire-cafemohka
[`chibifire-stages/character-mire`]: https://github.com/chibifire-stages/character-mire
[`chibifire-stages/elaina-summerwhitedress-stage`]: https://github.com/chibifire-stages/elaina-summerwhitedress-stage
[`client/addons/Godot-MToon-Shader`]: https://github.com/V-Sekai-fire/godot-vrm/tree/dfadba0dfb11ea39d53f667d7613bc8c7aa9bcd2/addons/Godot-MToon-Shader "carried from V-Sekai-fire/godot-vrm"
[`client/store-publish`]: https://github.com/V-Sekai-fire/hidama-cube-sandbox/tree/daa3c88301be009702ae195064e25ffcd82746a8
[`client/toon-shader`]: https://github.com/V-Sekai-fire/hidama-cube-sandbox/tree/710feb3b5894e9b8c690bba3c31d3e0d8d176d19
[`client/xr-rig`]: https://github.com/V-Sekai-fire/hidama-cube-sandbox/tree/cd1e8423267f3091294508d44f5b5d4658a02ef4
[`contrib/fz/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/contrib/fz
[`dev/order-independent-transparency`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/fcd657dca191e8ea060d417efa9fa868381f88c8
[`dev/shader-templates`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/d44c1ed09d36de934fa85bfa5373da9a059b1978
[`dev/spatial-audio`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/8bd7c05733bf5e97402bf18b3e9374a98579b813
[`dev/speech`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/2adfe24488252c7e37c4f0f13635bf46445cc25d
[`dev/tapered-capsules`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/381d8b7410b0648a713b8d9b6ba8e37f5c0552a1
[`dev/web-template-flake`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/ef9ee9fd84945409c9c014d786563d8821b59087
[`dev/webgpu`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/e2c725f8706a43b21620812370e5744bf55f4685
[`dfadba0dfb11`]: https://github.com/V-Sekai-fire/godot-vrm/commit/dfadba0dfb11ea39d53f667d7613bc8c7aa9bcd2
[`e54717f71784`]: https://github.com/V-Sekai-fire/hidama-logic-language/commit/e54717f71784169fad272a09ed5a27f752d31e90
[`engine/transport-speech-lasso-transparency-capsules-2`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/2f0795f5b226e00af2a628bffcea62cbd31bbb42
[`engine/transport-speech-lasso`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/74e07582f18d7cd0cc4e1373a500aa8a831d4ac4
[`fdbserver/netphys/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys
[`fdbserver/netphys/CARVE_MAP.md`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/CARVE_MAP.md
[`guests/avbd`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd
[`guests/lean`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/lean
[`hidama-fdb/docs/compliance/`]: https://github.com/V-Sekai-fire/hidama-netphysd/tree/5fa779cd3090ffc042f7ffe25689b84860a49b7e/hidama-fdb/docs/compliance
[`hidama-fdb/docs/rfd/`]: https://github.com/V-Sekai-fire/hidama-netphysd/tree/5fa779cd3090ffc042f7ffe25689b84860a49b7e/hidama-fdb/docs/rfd
[`pins/assembled-25471dd2`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/780382cd0c1f1ab873a8af5a150882c0aba754ee
[`readme/`]: https://github.com/chibifire-stages/character-marocchino/tree/dcd38ff7f6f2ea10a584dca383a6b7c3fab27d36/readme
[`sinew-mocap/mount-drift`]: https://github.com/sinew-mocap/mount-drift
[`sinew-mocap/solve`]: https://github.com/sinew-mocap/solve
[`V-Sekai-archive/casync`]: https://github.com/V-Sekai-archive/casync
[`V-Sekai-archive/contract-anny`]: https://github.com/V-Sekai-archive/contract-anny
[`V-Sekai-archive/contract-connection-fsm`]: https://github.com/V-Sekai-archive/contract-connection-fsm
[`V-Sekai-archive/contract-http3-queue`]: https://github.com/V-Sekai-archive/contract-http3-queue
[`V-Sekai-archive/contract-interest-mgmt`]: https://github.com/V-Sekai-archive/contract-interest-mgmt
[`V-Sekai-archive/entities-anny-creator`]: https://github.com/V-Sekai-archive/entities-anny-creator
[`V-Sekai-archive/entities-godot-3dgs`]: https://github.com/V-Sekai-archive/entities-godot-3dgs
[`V-Sekai-archive/entities-khr-interactivity-samples`]: https://github.com/V-Sekai-archive/entities-khr-interactivity-samples
[`V-Sekai-archive/interactor-taskweft-function-block-diagram`]: https://github.com/V-Sekai-archive/interactor-taskweft-function-block-diagram
[`V-Sekai-archive/interactor-taskweft`]: https://github.com/V-Sekai-archive/interactor-taskweft
[`V-Sekai-archive/lasso`]: https://github.com/V-Sekai-archive/lasso
[`V-Sekai-archive/mcp-aria-planner`]: https://github.com/V-Sekai-archive/mcp-aria-planner
[`V-Sekai-archive/osxcross`]: https://github.com/V-Sekai-archive/osxcross
[`V-Sekai-archive/usd-converter-for-vrchat`]: https://github.com/V-Sekai-archive/usd-converter-for-vrchat
[`V-Sekai-archive/VRMConverterForVRChat`]: https://github.com/V-Sekai-archive/VRMConverterForVRChat
[`V-Sekai-fire/anime-atelier`]: https://github.com/V-Sekai-fire/anime-atelier
[`V-Sekai-fire/contract-cineform-movie-writer`]: https://github.com/V-Sekai-fire/contract-cineform-movie-writer
[`V-Sekai-fire/contract-entity-packet`]: https://github.com/V-Sekai-fire/contract-entity-packet
[`V-Sekai-fire/contract-guest-common-guest`]: https://github.com/V-Sekai-fire/contract-guest-common-guest
[`V-Sekai-fire/contract-guest-runtime`]: https://github.com/V-Sekai-fire/contract-guest-runtime
[`V-Sekai-fire/contract-zone-backend`]: https://github.com/V-Sekai-fire/contract-zone-backend
[`V-Sekai-fire/datasource-anny-render-corpus`]: https://github.com/V-Sekai-fire/datasource-anny-render-corpus
[`V-Sekai-fire/entities-godot-sandbox-gdscript-compiler`]: https://github.com/V-Sekai-fire/entities-godot-sandbox-gdscript-compiler
[`V-Sekai-fire/entities-godot-toon-shaders`]: https://github.com/V-Sekai-fire/entities-godot-toon-shaders
[`V-Sekai-fire/entities-godot`]: https://github.com/V-Sekai-fire/entities-godot
[`V-Sekai-fire/entities-multiplayer-fabric-rx`]: https://github.com/V-Sekai-fire/entities-multiplayer-fabric-rx
[`V-Sekai-fire/entities-muscle-course`]: https://github.com/V-Sekai-fire/entities-muscle-course
[`V-Sekai-fire/entities-order-independent-transparency`]: https://github.com/V-Sekai-fire/entities-order-independent-transparency
[`V-Sekai-fire/entities-sakuragaoka-station`]: https://github.com/V-Sekai-fire/entities-sakuragaoka-station
[`V-Sekai-fire/frame-eye-osc`]: https://github.com/V-Sekai-fire/frame-eye-osc
[`V-Sekai-fire/godot-4-8-stable`]: https://github.com/V-Sekai-fire/godot-4-8-stable
[`V-Sekai-fire/godot-vrm`]: https://github.com/V-Sekai-fire/godot-vrm
[`V-Sekai-fire/guidpack-yamlld`]: https://github.com/V-Sekai-fire/guidpack-yamlld
[`V-Sekai-fire/hidama-cube-sandbox`]: https://github.com/V-Sekai-fire/hidama-cube-sandbox
[`V-Sekai-fire/hidama-flowrv`]: https://github.com/V-Sekai-fire/hidama-flowrv
[`V-Sekai-fire/hidama-island`]: https://github.com/V-Sekai-fire/hidama-island
[`V-Sekai-fire/hidama-logic-language`]: https://github.com/V-Sekai-fire/hidama-logic-language
[`V-Sekai-fire/hidama-logic-store`]: https://github.com/V-Sekai-fire/hidama-logic-store
[`V-Sekai-fire/hidama-netphysd`]: https://github.com/V-Sekai-fire/hidama-netphysd
[`V-Sekai-fire/hidama-wt`]: https://github.com/V-Sekai-fire/hidama-wt
[`V-Sekai-fire/interactor-anny-fit-guest`]: https://github.com/V-Sekai-fire/interactor-anny-fit-guest
[`V-Sekai-fire/interactor-anny-follow-guest`]: https://github.com/V-Sekai-fire/interactor-anny-follow-guest
[`V-Sekai-fire/interactor-avbd-guest`]: https://github.com/V-Sekai-fire/interactor-avbd-guest
[`V-Sekai-fire/interactor-impostor-guest`]: https://github.com/V-Sekai-fire/interactor-impostor-guest
[`V-Sekai-fire/interactor-lean-guest`]: https://github.com/V-Sekai-fire/interactor-lean-guest
[`V-Sekai-fire/interactor-motion-matching-guest`]: https://github.com/V-Sekai-fire/interactor-motion-matching-guest
[`V-Sekai-fire/interactor-mujoco-sandbox-demo-guest`]: https://github.com/V-Sekai-fire/interactor-mujoco-sandbox-demo-guest
[`V-Sekai-fire/interactor-observer-guest`]: https://github.com/V-Sekai-fire/interactor-observer-guest
[`V-Sekai-fire/interactor-remesh-guest`]: https://github.com/V-Sekai-fire/interactor-remesh-guest
[`V-Sekai-fire/interactor-scene-bake-guest`]: https://github.com/V-Sekai-fire/interactor-scene-bake-guest
[`V-Sekai-fire/interactor-sketch-mesh-guest`]: https://github.com/V-Sekai-fire/interactor-sketch-mesh-guest
[`V-Sekai-fire/interactor-skintokens-guest`]: https://github.com/V-Sekai-fire/interactor-skintokens-guest
[`V-Sekai-fire/interactor-taskweft-persona`]: https://github.com/V-Sekai-fire/interactor-taskweft-persona
[`V-Sekai-fire/interactor-usd-guest`]: https://github.com/V-Sekai-fire/interactor-usd-guest
[`V-Sekai-fire/interactor-voice-guest`]: https://github.com/V-Sekai-fire/interactor-voice-guest
[`V-Sekai-fire/interactor-xr-pilot`]: https://github.com/V-Sekai-fire/interactor-xr-pilot
[`V-Sekai-fire/interactor-zone-router-guest`]: https://github.com/V-Sekai-fire/interactor-zone-router-guest
[`V-Sekai-fire/mixer`]: https://github.com/V-Sekai-fire/mixer
[`V-Sekai-fire/multiplayer-fabric-webtransport`]: https://github.com/V-Sekai-fire/multiplayer-fabric-webtransport
[`V-Sekai-fire/muscle-mimic`]: https://github.com/V-Sekai-fire/muscle-mimic
[`V-Sekai-fire/musclemimic_models`]: https://github.com/V-Sekai-fire/musclemimic_models
[`V-Sekai-fire/Open-tobii`]: https://github.com/V-Sekai-fire/Open-tobii
[`V-Sekai-fire/openbao-fdb`]: https://github.com/V-Sekai-fire/openbao-fdb
[`V-Sekai-fire/repository-public-inventory`]: https://github.com/V-Sekai-fire/repository-public-inventory
[`V-Sekai-fire/rfds`]: https://github.com/V-Sekai-fire/rfds
[`V-Sekai-fire/service-bao-sqlite-fdb`]: https://github.com/V-Sekai-fire/service-bao-sqlite-fdb
[`V-Sekai-fire/transport-meshing-pen`]: https://github.com/V-Sekai-fire/transport-meshing-pen
[`V-Sekai-fire/transport-zone-relay`]: https://github.com/V-Sekai-fire/transport-zone-relay
[`V-Sekai-fire/udon2godot`]: https://github.com/V-Sekai-fire/udon2godot
[`V-Sekai/blender-rignet`]: https://github.com/V-Sekai/blender-rignet
[`V-Sekai/canvas_plane`]: https://github.com/V-Sekai/canvas_plane
[`V-Sekai/godot-goal-task-planner`]: https://github.com/V-Sekai/godot-goal-task-planner
[`V-Sekai/godot-motion-matching`]: https://github.com/V-Sekai/godot-motion-matching
[`V-Sekai/interaction_system`]: https://github.com/V-Sekai/interaction_system
[`V-Sekai/preconditioner-for-cloth-and-deformable-body-simulation`]: https://github.com/V-Sekai/preconditioner-for-cloth-and-deformable-body-simulation
[`V-Sekai/TOOL_quad_mesh_generator`]: https://github.com/V-Sekai/TOOL_quad_mesh_generator
[`V-Sekai/unidot_importer`]: https://github.com/V-Sekai/unidot_importer
[`V-Sekai/uro`]: https://github.com/V-Sekai/uro
[`V-Sekai/V-Sekai.rig_net`]: https://github.com/V-Sekai/V-Sekai.rig_net
[`v0.0.0-20261208040009-1437b1cd6e5a`]: https://github.com/V-Sekai-fire/entities-godot/releases/tag/v0.0.0-20261208040009-1437b1cd6e5a
[`vrm_samples/`]: https://github.com/V-Sekai-fire/godot-vrm/tree/dfadba0dfb11ea39d53f667d7613bc8c7aa9bcd2/vrm_samples
[plan]: CORE.md#countermeasures-and-plan

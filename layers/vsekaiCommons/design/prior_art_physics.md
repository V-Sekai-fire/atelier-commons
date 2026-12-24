# Prior art: physics and bodies

This page says what work on rigid-body physics, on the human body as a model, on cloth and garments, and on body
calibration and motion capture exists in the organisations' other public repositories, so that a task of the
plan in [CORE.md](CORE.md) starts from it. It is part of [prior art](prior_art.md), which gives the shape of an
entry and how the repositories were read.

State: a catalogue, not a contract. Read on 23 December 2026 from the public interface of the host, without a
sign-in. Nothing here was built or run for this page. "Evidence" is what a repository's own files record.

## Rigid bodies

### [`V-Sekai-fire/interactor-avbd-guest`]

- **What it is.** Rigid-cube physics by augmented vertex block descent, written in Lean 4. The hot loops, the
  contact records and the primal-dual solve are kernels emitted from Lean.
- **Kind.** Lean specification, and an RV64 guest program for the authority line.
- **State.** Active. Public. Last push 15 December 2026.
- **License.** The host does not recognise it; the root file is MIT text.
- **Evidence.** Lean tests in the repository; not read in detail.
- **Where it meets this project.** [tick](tick.md); the cube sandbox. Brought in: [`guests/avbd`] in this tree is
  the guest the authority steps. Its world digest there was an FNV mix when the tree was studied;
  [hashing](hashing.md) tracks what is left to replace.
- **Related.** [`V-Sekai-fire/interactor-jolt-guest`], [`V-Sekai-fire/hidama-netphysd`].

### [`V-Sekai-fire/interactor-jolt-guest`]

- **What it is.** The same cube world on a third-party rigid-body library, as a static guest with the tick
  interface of the muscle-physics world guest.
- **Kind.** Guest program with the authority's tick interface, built rv64gc.
- **State.** Experiment. Public. Last push 7 December 2026.
- **License.** The host reports MIT; the root file agrees. The library it builds on is MIT.
- **Evidence.** Not read.
- **Where it meets this project.** [tick](tick.md), as a second physics for comparison. Referenced only. It
  needs hardware floating point, which this tree's rv64imac machine does not have.
- **Related.** [`V-Sekai-fire/interactor-avbd-guest`], [`V-Sekai-archive/godot-jolt-sync`].

### Capsules

The tapered capsule and tapered cylinder shapes and meshes are the engine branch [`dev/tapered-capsules`], with
an older form on [`archived/tapered-capsule-shape`] of [`V-Sekai-archive/multiplayer-fabric-godot-archived`]; both
are on [engine and rendering](prior_art_engine.md). They serve the task [`tapered_capsule_collider`][plan].

### Smaller physics work, one line each

- [`V-Sekai/determinism_test`][]: a test project for making the engine's physics deterministic. MIT. Last push
  31 March 2023.
- [`V-Sekai-archive/godot-jolt-sync`], [`V-Sekai-archive/godot-jolt`][]: a synchronisation experiment on a rigid-body
  library, and a fork of that library's engine binding. MIT.
- [`V-Sekai/godot-active-ragdoll-physics-animations`], [`V-Sekai/godot-verlet-rope`], [`V-Sekai/hydro`],
  [`V-Sekai/vehicle-demo`][]: forks of an active ragdoll, a rope, buoyancy, and a vehicle demonstration. MIT.
- [`V-Sekai-archive/oculus-networked-physics-sample`][]: a fork of a third party's networked physics sample, the
  kind of scene the cube sandbox is.

## The body as a model

### The musculoskeletal work

#### [`V-Sekai-fire/interactor-mujoco-sandbox-demo-guest`]

- **What it is.** A rigid-body and muscle physics library built as a guest, loaded by an engine project and
  stepped from script. The host owns the tick, so a run repeats bit for bit on any machine. It carries a
  public musculoskeletal model of the human body: 90 bodies, 206 joints, 700 muscles.
- **Kind.** Guest program for the engine's sandbox module.
- **State.** Experiment with a recorded result. Public. Last push 25 November 2026.
- **License.** The host reports MIT; the root file agrees. The physics library and the body model are
  Apache-2.0.
- **Evidence.** Its README states the repeatability claim; the check behind it was not read.
- **Where it meets this project.** [avatars and props](avatars_and_props.md), for a body that is simulated and
  not only posed. No task of the plan names it. Referenced only.
- **Related.** [`V-Sekai-archive/entities-godot-mujoco`] (the same library as a physics server extension,
  Apache-2.0), [`V-Sekai-archive/repository-riscv64-mujoco`], [`V-Sekai-archive/interactor-mujoco-riscv64`]
  (the library built for RISC-V).

#### [`V-Sekai-fire/interactor-anny-follow-guest`]

- **What it is.** The avatar follows the muscle skeleton: a script that poses the parametric body's 104 bones
  from 21 driving bodies of the musculoskeletal model, with the mapping kept as data.
- **Kind.** Guest program for the engine's sandbox module, in the safe script dialect.
- **State.** Experiment with a recorded result. Public. Last push 25 November 2026.
- **License.** The host reports MIT; the root file agrees.
- **Evidence.** A gate that compares against a reference to 1e-9, with a planted control that swaps two rows.
- **Where it meets this project.** [avatars and props](avatars_and_props.md); task [`body_on_tick`][plan]. Referenced
  only. It gives orientations; it does not fit the body's shape to a person.
- **Related.** [`V-Sekai-fire/interactor-packets-guest`], which puts the 21 parts on the wire.

#### [`V-Sekai-fire/entities-muscle-course`]

- **What it is.** The obstacle course with the muscle skeleton under the skinned avatar: motion matching picks
  a clip, the musculoskeletal model runs inverse dynamics on it, and the avatar follows.
- **Kind.** Scaffold with no working code, by the earlier study of its files.
- **State.** Scaffold. Public. Last push 22 November 2026.
- **License.** The host reports Apache-2.0; the root file is MIT text, and the files say MIT or Apache-2.0.
- **Evidence.** None.
- **Where it meets this project.** No task. Referenced only.
- **Related.** [`V-Sekai/entities-obstacle-course`], [`V-Sekai-fire/interactor-motion-matching-guest`].

#### [`V-Sekai-fire/muscle-mimic`], [`V-Sekai-fire/musclemimic_models`]

- **What they are.** Forks of a published method for learning full-body musculoskeletal motor control, and of
  its body models.
- **Kind.** Dataset and model (forks).
- **State.** Open. Public. Last pushes 12 November and 30 October 2026.
- **License.** The host reports Apache-2.0 for both. A notice in the models says that one arm model inside the
  full-body model is under BSD-3-Clause with a non-commercial restriction. That arm data must not enter this
  tree or a published build.
- **Evidence.** Upstream's.
- **Where they meet this project.** None on the plan's path. Referenced only.
- **Related.** The repositories above.

### The parametric body

- [`V-Sekai-archive/contract-anny`][]: a fork-like copy of the third-party parametric human body model the other
  repositories build on. The host does not recognise its license; read its files before any use. Last push
  3 June 2026.
- [`V-Sekai-archive/contract-anny-kernels`][]: the body model's forward and backward kernels written in Lean and
  emitted to a shading language. MIT. Last push 25 October 2026.
- [`V-Sekai-archive/contract-anny-keypoint-anchors`], [`V-Sekai-archive/contract-hm08-partition`][]: where 133
  standard keypoints sit on the body's base mesh, and what the base mesh's vertex groups cover, stated in Lean.
  Apache-2.0.
- [`V-Sekai-archive/entities-anny-creator`][]: a character creator with sliders over the parametric body.
  Apache-2.0. Last push 24 October 2026. This is prior art for [atelier](atelier.md).
- [`V-Sekai-fire/datasource-anny-render-corpus`][]: a pipeline that renders labelled training frames of the body,
  with audits that gate a render. The host reports Apache-2.0; the root file is MIT text.
- [`V-Sekai-fire/interactor-anny-fit-guest`][]: the body's sliders fitted to segment lengths. A skeleton with no
  guest source.
- [`V-Sekai-archive/contract-bone-kernels`], [`V-Sekai-archive/contract-rotation-star`],
  [`V-Sekai-archive/interactor-motion-retarget`][]: an animation mixer's bone work as Lean kernels, a rotation
  solver with its proofs, and a motion clip retargeted onto a humanoid rig in Lean. MIT. October 2026.
- [`V-Sekai-archive/interactor-tool-godot-cage-deformer`], [`V-Sekai-archive/biharmonic-3d-coordinates-siggraph-2024`][]:
  a cage deformer for the engine and a copy of the published coordinates it uses. MIT.

## Cloth and garments

### [`V-Sekai-fire/interactor-drape-guest`], [`V-Sekai-fire/interactor-cloth-fit-guest`], [`V-Sekai-fire/interactor-garment-fit-guest`], [`V-Sekai-fire/interactor-cage-guest`]

- **What they are.** The stages that put a garment on a body. Drape: cloth by the same descent method as the
  cubes, from Lean kernels, on the CPU and the GPU. Cloth fit and garment fit: a garment retargeted onto a new
  body without intersections, the first on the GPU only and the second one phase a call with a distance
  sampler emitted from Lean. Cage: a biharmonic bind and a fit of the cage in motion.
- **Kind.** Guest programs for the engine's sandbox module.
- **State.** Experiments. Public. Last pushes 22 to 28 November 2026.
- **License.** The host reports MIT for each; the root files agree. The fit stages build on a trimmed copy of a
  third-party finite-element solver, whose license was not read.
- **Evidence.** Lean specifications beside each; their checks were not read.
- **Where they meet this project.** [atelier](atelier.md); tasks [`character_publish`][plan] and [`character_wear`][plan].
  Referenced only. The editor in `editor/` has its own drape.
- **Related.** [`sinew-mocap/solve`], which holds the host side of the fit.

### Smaller garment work, one line each

- [`V-Sekai-fire/interactor-garment-dress`][]: a low-poly dress as a wearable, welded, skinned garment made by CSG
  union from data, with planted controls. MIT. Last push 12 December 2026.
- [`V-Sekai-fire/interactor-garment-proxy`][]: prototypes for repairing a garment as the level surface of its
  unsigned distance field, so open edges close before the fit. MIT.
- [`V-Sekai-fire/TOOL_cloth_dynamics`], [`V-Sekai/TOOL_cloth_dynamics`], [`V-Sekai-fire/interactor-cloth-dynamics`][]:
  copies of a published differentiable cloth simulator with dry frictional contact. MIT.
- [`V-Sekai-fire/interactor-garment-code`], [`V-Sekai-fire/interactor-nvidia-warp-garment-code`][]: forks of a
  programming framework for parametric sewing patterns and of its simulation extension. MIT for the first;
  the host does not recognise the second's license, and it is archived.
- [`V-Sekai/preconditioner-for-cloth-and-deformable-body-simulation`][]: a mirror of a published GPU
  preconditioner. The host does not recognise the license: treat it as not licensed for reuse.
- [`V-Sekai-archive/interactor-retarget`], [`V-Sekai-archive/cloth-fit`][]: the earlier core of intersection-free
  garment retargeting and a fork of the published method.

## Body calibration and motion capture: the organisation `sinew-mocap`

All eleven repositories are public. They are a motion capture stack for fifteen inertial sensors on the body,
built in clusters of a core with ports and adapters. None has engine code: the cores run on recorded data.

### [`sinew-mocap/mount-drift`]

- **What it is.** A calibrator that recovers, for each sensor, how it is mounted on the limb and how its
  heading has drifted, continuously and without a pose to hold, by a small transformer network over a window
  of 32 frames. It also hosts the compute backend the clusters share.
- **Kind.** Library, with a model.
- **State.** Experiment with a recorded result: its own notes give about 18.5 degrees of error on held-out
  recordings, where the published method reports 15.2. Public. Last push 25 October 2026.
- **License.** The host reports none, and there is no root license file; most source files carry an MIT
  identifier. The trained weights are not in the tree and come from a release. The training scripts import the
  published method's reference code from outside the repository, and that reference code states no license.
  So the weights were trained with code nobody has permission to reuse: do not ship them.
- **Evidence.** One test, which only checks that the calibrator passes data through when there are no weights.
  A Lean file proves that drift, pose and mount cannot all be recovered from orientation alone.
- **Where it meets this project.** [avatars and props](avatars_and_props.md), for full-body tracking after
  head and hands. No task. Referenced only, and not to be adopted as it is.
- **Related.** [`sinew-mocap/solve`], [`V-Sekai-archive/contract-sinew-align`].

### [`sinew-mocap/solve`]

- **What it is.** The body solve: forward kinematics and linear-blend skinning of the parametric body, a
  rotation solver, a bounded quasi-Newton solver, the garment fit's host side, and a calibration from two or
  more known reference poses.
- **Kind.** Library, with Lean specifications.
- **State.** Active. Public. Last push 16 December 2026.
- **License.** The host reports MIT; a root MIT file was added on 16 December 2026, and files carry MIT or
  Apache-2.0-or-MIT identifiers.
- **Evidence.** The reference-pose calibration has a self-test with three planted controls. A Lean file for
  finding bone lengths from closed poses has only its first part.
- **Where it meets this project.** [avatars and props](avatars_and_props.md); task [`vrm_local`][plan]: the method of
  fitting a body to a person from a few known poses. Referenced only.
- **Related.** [`V-Sekai-fire/interactor-anny-fit-guest`], [`V-Sekai-fire/interactor-cloth-fit-guest`].

### [`sinew-mocap/measure`]

- **What it is.** A tape measure that follows the surface of the body: geodesic body measurements on the
  parametric body, for garments.
- **Kind.** Tool, with a Lean core.
- **State.** Active. Public. Last push 22 December 2026.
- **License.** The host reports MIT; the root file agrees.
- **Evidence.** A Lean test executable for the geodesic.
- **Where it meets this project.** [atelier](atelier.md). Referenced only.
- **Related.** [`V-Sekai-fire/interactor-geodesiac-path`].

### The rest of the organisation, one line each

- [`sinew-mocap/driver`][]: reads a sensor dongle's serial frames and sends them as OSC, with a terminal monitor.
  No license file; most files carry an MIT identifier. Last push 11 November 2026.
- [`sinew-mocap/viewer`][]: receives the OSC stream, calibrates from one held T-pose, solves the body and draws
  it, with an analytic two-bone arm. No license file. Last push 21 August 2026.
- [`sinew-mocap/vr-bridge`][]: presents the solved trackers to a desktop VR runtime as a driver and reads the
  headset and hand poses back as OSC. It uses that runtime's own interface, not OpenXR. No license file.
- [`sinew-mocap/osc-tester`][]: a Lean tool that sends one OSC message, for testing the stream. No license file.
- [`sinew-mocap/packaging`], [`sinew-mocap/homebrew-sinew`], [`sinew-mocap/scoop-bucket`],
  [`sinew-mocap/blender-extensions`][]: native packages, two package-manager lists and an extensions list for a
  3D editor. No license files.

The license finding for the whole organisation: only `measure` and `solve` have a license the host can see.
The other nine are, as published, not licensed for anyone else to reuse, whatever identifiers their files
carry.

### Related calibration work elsewhere, one line each

- [`V-Sekai-archive/contract-sinew-align`][]: a rotation fitter, as a Lean specification and a C port linked by
  tests. MIT. Last push 25 October 2026.
- [`V-Sekai-archive/interactor-pose-consensus`][]: four independent pose estimators, where a keypoint set is
  accepted when they agree. MIT.
- [`V-Sekai-archive/entities-tundra-and-vive-tracker-chest-mount`][]: a printable chest mount for two kinds of
  tracker. The host does not recognise the license.
- [`V-Sekai-archive/ReboSlime`], [`V-Sekai-archive/mount-drift`], [`V-Sekai-archive/solve`][]: forks of a bridge
  between two tracker systems, and of the two repositories above.

[`archived/tapered-capsule-shape`]: https://github.com/V-Sekai-archive/multiplayer-fabric-godot-archived/tree/6d88ebde3a9a4429a648f7ddbad41eb5bbf62544
[`dev/tapered-capsules`]: https://github.com/V-Sekai-fire/godot-4-8-stable/tree/381d8b7410b0648a713b8d9b6ba8e37f5c0552a1
[`guests/avbd`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd
[`sinew-mocap/blender-extensions`]: https://github.com/sinew-mocap/blender-extensions
[`sinew-mocap/driver`]: https://github.com/sinew-mocap/driver
[`sinew-mocap/homebrew-sinew`]: https://github.com/sinew-mocap/homebrew-sinew
[`sinew-mocap/measure`]: https://github.com/sinew-mocap/measure
[`sinew-mocap/mount-drift`]: https://github.com/sinew-mocap/mount-drift
[`sinew-mocap/osc-tester`]: https://github.com/sinew-mocap/osc-tester
[`sinew-mocap/packaging`]: https://github.com/sinew-mocap/packaging
[`sinew-mocap/scoop-bucket`]: https://github.com/sinew-mocap/scoop-bucket
[`sinew-mocap/solve`]: https://github.com/sinew-mocap/solve
[`sinew-mocap/viewer`]: https://github.com/sinew-mocap/viewer
[`sinew-mocap/vr-bridge`]: https://github.com/sinew-mocap/vr-bridge
[`V-Sekai-archive/biharmonic-3d-coordinates-siggraph-2024`]: https://github.com/V-Sekai-archive/biharmonic-3d-coordinates-siggraph-2024
[`V-Sekai-archive/cloth-fit`]: https://github.com/V-Sekai-archive/cloth-fit
[`V-Sekai-archive/contract-anny-kernels`]: https://github.com/V-Sekai-archive/contract-anny-kernels
[`V-Sekai-archive/contract-anny-keypoint-anchors`]: https://github.com/V-Sekai-archive/contract-anny-keypoint-anchors
[`V-Sekai-archive/contract-anny`]: https://github.com/V-Sekai-archive/contract-anny
[`V-Sekai-archive/contract-bone-kernels`]: https://github.com/V-Sekai-archive/contract-bone-kernels
[`V-Sekai-archive/contract-hm08-partition`]: https://github.com/V-Sekai-archive/contract-hm08-partition
[`V-Sekai-archive/contract-rotation-star`]: https://github.com/V-Sekai-archive/contract-rotation-star
[`V-Sekai-archive/contract-sinew-align`]: https://github.com/V-Sekai-archive/contract-sinew-align
[`V-Sekai-archive/entities-anny-creator`]: https://github.com/V-Sekai-archive/entities-anny-creator
[`V-Sekai-archive/entities-godot-mujoco`]: https://github.com/V-Sekai-archive/entities-godot-mujoco
[`V-Sekai-archive/entities-tundra-and-vive-tracker-chest-mount`]: https://github.com/V-Sekai-archive/entities-tundra-and-vive-tracker-chest-mount
[`V-Sekai-archive/godot-jolt-sync`]: https://github.com/V-Sekai-archive/godot-jolt-sync
[`V-Sekai-archive/godot-jolt`]: https://github.com/V-Sekai-archive/godot-jolt
[`V-Sekai-archive/interactor-motion-retarget`]: https://github.com/V-Sekai-archive/interactor-motion-retarget
[`V-Sekai-archive/interactor-mujoco-riscv64`]: https://github.com/V-Sekai-archive/interactor-mujoco-riscv64
[`V-Sekai-archive/interactor-pose-consensus`]: https://github.com/V-Sekai-archive/interactor-pose-consensus
[`V-Sekai-archive/interactor-retarget`]: https://github.com/V-Sekai-archive/interactor-retarget
[`V-Sekai-archive/interactor-tool-godot-cage-deformer`]: https://github.com/V-Sekai-archive/interactor-tool-godot-cage-deformer
[`V-Sekai-archive/mount-drift`]: https://github.com/V-Sekai-archive/mount-drift
[`V-Sekai-archive/multiplayer-fabric-godot-archived`]: https://github.com/V-Sekai-archive/multiplayer-fabric-godot-archived
[`V-Sekai-archive/oculus-networked-physics-sample`]: https://github.com/V-Sekai-archive/oculus-networked-physics-sample
[`V-Sekai-archive/ReboSlime`]: https://github.com/V-Sekai-archive/ReboSlime
[`V-Sekai-archive/repository-riscv64-mujoco`]: https://github.com/V-Sekai-archive/repository-riscv64-mujoco
[`V-Sekai-archive/solve`]: https://github.com/V-Sekai-archive/solve
[`V-Sekai-fire/datasource-anny-render-corpus`]: https://github.com/V-Sekai-fire/datasource-anny-render-corpus
[`V-Sekai-fire/entities-muscle-course`]: https://github.com/V-Sekai-fire/entities-muscle-course
[`V-Sekai-fire/hidama-netphysd`]: https://github.com/V-Sekai-fire/hidama-netphysd
[`V-Sekai-fire/interactor-anny-fit-guest`]: https://github.com/V-Sekai-fire/interactor-anny-fit-guest
[`V-Sekai-fire/interactor-anny-follow-guest`]: https://github.com/V-Sekai-fire/interactor-anny-follow-guest
[`V-Sekai-fire/interactor-avbd-guest`]: https://github.com/V-Sekai-fire/interactor-avbd-guest
[`V-Sekai-fire/interactor-cage-guest`]: https://github.com/V-Sekai-fire/interactor-cage-guest
[`V-Sekai-fire/interactor-cloth-dynamics`]: https://github.com/V-Sekai-fire/interactor-cloth-dynamics
[`V-Sekai-fire/interactor-cloth-fit-guest`]: https://github.com/V-Sekai-fire/interactor-cloth-fit-guest
[`V-Sekai-fire/interactor-drape-guest`]: https://github.com/V-Sekai-fire/interactor-drape-guest
[`V-Sekai-fire/interactor-garment-code`]: https://github.com/V-Sekai-fire/interactor-garment-code
[`V-Sekai-fire/interactor-garment-dress`]: https://github.com/V-Sekai-fire/interactor-garment-dress
[`V-Sekai-fire/interactor-garment-fit-guest`]: https://github.com/V-Sekai-fire/interactor-garment-fit-guest
[`V-Sekai-fire/interactor-garment-proxy`]: https://github.com/V-Sekai-fire/interactor-garment-proxy
[`V-Sekai-fire/interactor-geodesiac-path`]: https://github.com/V-Sekai-fire/interactor-geodesiac-path
[`V-Sekai-fire/interactor-jolt-guest`]: https://github.com/V-Sekai-fire/interactor-jolt-guest
[`V-Sekai-fire/interactor-motion-matching-guest`]: https://github.com/V-Sekai-fire/interactor-motion-matching-guest
[`V-Sekai-fire/interactor-mujoco-sandbox-demo-guest`]: https://github.com/V-Sekai-fire/interactor-mujoco-sandbox-demo-guest
[`V-Sekai-fire/interactor-nvidia-warp-garment-code`]: https://github.com/V-Sekai-fire/interactor-nvidia-warp-garment-code
[`V-Sekai-fire/interactor-packets-guest`]: https://github.com/V-Sekai-fire/interactor-packets-guest
[`V-Sekai-fire/muscle-mimic`]: https://github.com/V-Sekai-fire/muscle-mimic
[`V-Sekai-fire/musclemimic_models`]: https://github.com/V-Sekai-fire/musclemimic_models
[`V-Sekai-fire/TOOL_cloth_dynamics`]: https://github.com/V-Sekai-fire/TOOL_cloth_dynamics
[`V-Sekai/determinism_test`]: https://github.com/V-Sekai/determinism_test
[`V-Sekai/entities-obstacle-course`]: https://github.com/V-Sekai/entities-obstacle-course
[`V-Sekai/godot-active-ragdoll-physics-animations`]: https://github.com/V-Sekai/godot-active-ragdoll-physics-animations
[`V-Sekai/godot-verlet-rope`]: https://github.com/V-Sekai/godot-verlet-rope
[`V-Sekai/hydro`]: https://github.com/V-Sekai/hydro
[`V-Sekai/preconditioner-for-cloth-and-deformable-body-simulation`]: https://github.com/V-Sekai/preconditioner-for-cloth-and-deformable-body-simulation
[`V-Sekai/TOOL_cloth_dynamics`]: https://github.com/V-Sekai/TOOL_cloth_dynamics
[`V-Sekai/vehicle-demo`]: https://github.com/V-Sekai/vehicle-demo
[plan]: CORE.md#countermeasures-and-plan

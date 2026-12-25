# The geometric IR

This page covers the geometric IR: what a shape is stored as, the operation set, the one factored primitive,
and how a build bakes to glTF. Read [verbs](verbs.md) first. The numbers of the codes are in
[geometry codes](geometry_codes.md).

> Decided. The codes are fixed on their page. Nothing is built: no program here reads,
> evaluates, meshes, or bakes an operation tree, and no authority on `main` commits a build. Fitting the decode of a loop to trained motion is open.

## What it is

The geometric IR is written as a glTF 2.0 extension, `VSEKAI_geometry_csg_sdf`. It's one operation algebra
(CSG, SDF, Slug, and transforms) and one factored primitive, `loop × keyframes × basis`, over a closed,
append-only set of bases. It's the geometric parallel of the RISC-V computational IR: a small instruction set
that composes any shape and any sampled scene. It's deterministic, it can be evaluated again at any resolution,
and it's content-addressed. A new representation, such as a point cloud, Gaussian splats, or behavior, arrives
as a basis and never as a new primitive.

glTF 2.0 is the target for baking and delivery. The operation tree travels inside the GLB file. A plain glTF
viewer sees the baked triangle mesh, and a V-Sekai client evaluates the tree again at its own resolution. This
is graceful degradation, in the way of glTF.

The extension is written against glTF 2.0. It interacts with VRM, for avatars; with `KHR_mesh_quantization`,
whose integer vertex attributes fit the world's frame of 64-bit integer micrometers; and with meshopt and Draco,
for the baked mesh. Transforms at run time come from the [entity packet](entity_packet.md).

## A shape is its operations

A shape isn't stored as triangles first. It's stored as the operations that generate it, and baked to
triangles, or to 2D bands, for delivery. One representation then covers 3D solids, 2D vector art and text,
animation, and sampled scenes. It doesn't depend on resolution, and it's deterministic, so the bake faces the
same gate that the simulator does. The meshing pen emits this IR directly. See
[SCULPT](build_and_party.md#sculpt-the-committed-action).

The halos of [presence](presence.md) ride on that independence of resolution. Each outer ring evaluates the
same tree at a coarser resolution and aggregates what it holds to a bounded count. That's what lets visibility
reach the edge of the frame at a bounded cost.

## The operation set

Operation codes and basis codes are closed enumerations. A code that isn't listed is invalid, and codes are
only appended, never reused or renumbered. This is the discipline of the entity packet's classes.

- 3D signed-distance primitives: `sphere`, `box`, `rounded_box`, `capsule`, `tapered_capsule`, `plane`, and
  `torus`. Each is a signed distance function. The `tapered_capsule` has two radii, as a hull of a cone and
  spheres, and it's the primitive that the limbs of a body are approximated with.
- CSG operations: `union`, `intersection`, `difference`, and `smooth_union(k)`, the smooth minimum. A build
  is a tree of these over the primitives.
- Slug signed outlines, in 2D. This is the 2D analogue of an SDF: signed distance to Bézier outlines of glyphs
  and paths, in bands, for vector art and text at any resolution. It's the Slug algorithm of Eric Lengyel, who
  dedicated its patent (US 10,373,352) to the public domain in 2026 and publishes reference shaders under the
  MIT and Apache licenses. So the algorithm is implemented directly, with credit to him. The packaged
  commercial Slug Library is a separate product and isn't a dependency.
- Transforms are integer and quantized: a translation in 64-bit integer micrometers, a swing-twist rotation as
  in the entity packet, and a scale. Integral transforms keep the tree in the same deterministic, quantized
  world as the wire.

## The one factored primitive

Geometry that varies in time, deforms, or is sampled is a sum of coefficients times a basis, over an optional
loop. The basis names how its keyframe coefficients are evaluated: a linear expansion for the field and
temporal bases, and GuestRV for the `logic` basis. The basis is the only thing that varies. The table of bases
is on [geometry codes](geometry_codes.md#geometry-codes).

So the IR has two representations of one thing: the static tree of signed distances, and the expansion. The
static tree is the degenerate case with no loop and no coefficients.

The loop is a phase, after WalkTheDog (Li, Starke, Ye, and Sorkine-Hornung, SIGGRAPH 2024, which builds on
DeepPhase, SIGGRAPH 2022). The loop is a cyclic phase φ, not a frame counter.

- Each phase channel has a frequency `f` and a start phase `p`. Its angle at tick `t` is `2π(f·t + p)`, and
  the channel reads as `Ψ(A, φ) = A⁰ sin(2πφ) + A¹ cos(2πφ)`.
- The amplitude `A` is quantized with Finite Scalar Quantization: each scalar rounds to one of `L` fixed
  levels. So the codebook is the grid itself, identical on every node, and it isn't learned.
- In the integer world the phase wraps on `[0, 1)`, and the tick number drives it, not the clock stamp.
  `period_ticks` is the integer period, `p` is the start offset, and φ is `frac(tick / period_ticks + p)`. The
  tick is 32 a second, so a period that was written against 64 steps a second halves. See
  [What derives from the tick](tick.md#what-derives-from-the-tick).
- The decode is deterministic (spike 5040): the quantization of `A`, then the linear basis signal `Ψ(φ)`, then
  the learned decoder of WalkTheDog, frozen to fixed-point integers. Forward kinematics and skinning are a
  later stage of the body, not the decoder.
- The loop carries `period_ticks` and `p`, and the keyframes carry the quantized codes of `A`. The `logic`
  basis shares this phase (spike 5041). See [guest calls](guest_calls.md#the-guestrv-ecall-abi).
- These are open: the fidelity of the decode, which is the decoder's trained weights, the choice of `L`, and
  whether the fixed grid keeps the alignment across bodies; how φ advances so that a looped entity keeps playing
  while it's quiet and a re-stepped node agrees (spike 5048); and the place of the tick operation in the
  operation table.

Point clouds and Gaussian splats add no primitive. A point cloud is coefficients over a point or impulse
basis, and a splat scene is coefficients over an anisotropic Gaussian basis. A sum of Gaussians approximates a
smooth density or an SDF, and a point cloud is its sparse limit, so both belong to the same family as the SDF
primitives: a field as a basis expansion. Both are delivered as content artifacts and moved by the entity
packet. Drawing them is the client's concern, not a primitive, and glTF's extensions for splats are the path
they travel. They meet the determinism gate and the vis-check only where they feed authoritative state.
Normally they're appearance, extrapolated like other geometry.

Behavior adds no primitive either. A term with the `logic` basis carries a guest in its keyframes, and its
evaluator is GuestRV. Unlike the appearance of points and splats, a `logic` term always feeds authoritative
state. It runs as a guest, becomes durable only through the commit, and faces the determinism gate like any
other committed state.

## Two IRs, joined at the logic basis

The geometric IR and the one computational IR meet at a single point, the `logic` basis. So there's no second
virtual machine and no second type of content, and glTF is the common container.

- Geometry that is authored as CSG, SDF, or Slug, or as a term of the factored primitive, bakes to glTF, and
  the operation tree rides in the extension.
- Behavior is the `logic` basis of that same primitive. It's written in any of the four forms of
  [the logic language](logic.md), which arrive at the one RISC-V IR. It rides in the operation tree, in the GLB
  file, like any other node. The earlier text named three front ends: a glTF `KHR_interactivity` graph, C, and
  Lean4 MicroC.

## Determinism

Evaluation is fixed-point or integer where it can be. The bake is deterministic: dual contouring or marching
with fixed parameters for 3D, and tessellation of bands for 2D. Wherever it feeds authoritative state, it must
satisfy the vis-check and the determinism [gate](gate.md).

Sine, cosine, and arcsine that round correctly already exist: they're summed in whole numbers and answered
only when both bounds round to the same double, so the result is the same on every machine. They're on the map
host's branches, not on `main`. A guest that needs a deterministic sine can use them. See
[correctly rounded trigonometry](innovations_map_host.md#correctly-rounded-trigonometry).

## Baking to glTF

The operation tree becomes a triangle-mesh primitive in 3D, or tessellated bands in 2D. The GLB file carries
both the baked result and the tree, content-addressed. A plain glTF client uses the baked mesh, and a V-Sekai
client evaluates the tree again. A `logic` term has no baked form and isn't evaluated by a client: it rides
in the tree only, and the authority runs it on GuestRV.

## A node, as a sketch

```json
{
  "op": "0x12",
  "xform": { "t": [0, 0, 0], "r": [0, 0, 0], "s": [1, 1, 1] },
  "params": {},
  "children": [
    { "op": "0x02", "params": { "half": [1000000, 1000000, 1000000] } },
    { "op": "0x01", "params": { "radius": 1200000 } }
  ]
}
```

Codes are grouped by range so that they read easily, not for any meaning at run time. A code never changes
meaning once it's assigned.

## Known implementations

Godot's CSG, with a patch for UVs and skinning, is the meshing pen. The fork's work on CSG and SDF supplies the
evaluators and the bakers: a manifold SDF solver, a normalization of SDFs, a fit of body shapes to CSG, and an
approximation of bodies by superellipsoids. None of them is in this tree as a committed build path.

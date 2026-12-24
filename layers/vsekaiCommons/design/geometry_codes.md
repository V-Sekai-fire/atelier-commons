# Geometry

This page covers the codes of the geometric IR: the operations, the bases, and the loop. Read
[verbs](verbs.md) first. What the IR is, and why, is on [the geometric IR](geometric_ir.md).

## Geometry codes

A shape is stored as the operations that generate it and is baked to glTF 2.0 for delivery. The operation tree
rides in the GLB file as the extension `VSEKAI_geometry_csg_sdf`. A plain glTF viewer shows the baked mesh, and
a V-Sekai client evaluates the tree again at its own resolution. Code `0x00` is reserved.

| Code   | Op                     | Params                                  |
| ------ | ---------------------- | --------------------------------------- |
| `0x01` | `sphere`               | radius                                  |
| `0x02` | `box`                  | half-extents (x, y, z)                  |
| `0x03` | `rounded_box`          | half-extents, corner radius             |
| `0x04` | `capsule`              | half-height, radius                     |
| `0x05` | `tapered_capsule`      | half-height, radius a, radius b         |
| `0x06` | `plane`                | normal, offset                          |
| `0x07` | `torus`                | major radius, minor radius              |
| `0x10` | `union`                | children                                |
| `0x11` | `intersection`         | children                                |
| `0x12` | `difference`           | children (a − rest)                     |
| `0x13` | `smooth_union`         | children, blend k                       |
| `0x20` | `slug_outline`         | signed Bézier glyph/path bands (2D)     |
| `0x30` | `translate`            | int64-µm offset                         |
| `0x31` | `rotate`               | swing-twist (as the entity packet)      |
| `0x32` | `scale`                | per-axis factor                         |
| `0x40` | `loop_keyframes_basis` | basis code, loop, keyframe coefficients |

Code `0x20` is the Slug algorithm by Eric Lengyel, who dedicated its patent (US 10,373,352) to the public
domain.

The basis of a `0x40` node picks the use case. Appending a basis doesn't add a primitive.

| Code   | Basis                  | Gives                                                           |
| ------ | ---------------------- | --------------------------------------------------------------- |
| `0x00` | `temporal`             | motion                                                          |
| `0x01` | `morph`                | blendshape deformation                                          |
| `0x02` | `skin`                 | skeletal deformation                                            |
| `0x03` | `sdf_coeff`            | a shape as coefficients over SDF primitives                     |
| `0x04` | `point_impulse`        | a point cloud                                                   |
| `0x05` | `anisotropic_gaussian` | Gaussian splats (3DGS)                                          |
| `0x06` | `logic`                | behavior: the keyframes carry a guest that RISC-V evaluates   |

A node has the fields `op`, `xform` (with `t`, `r`, and `s`), `params`, and `children`. Translation is in
64-bit integer micrometers, and rotation is swing-twist. A `0x40` node carries `basis`, `loop`, and `keyframes`
instead of `children`:

```json
{ "op": "0x40", "basis": "0x05", "loop": { "period_ticks": 0, "phase": 0 }, "keyframes": [] }
```

The loop is a cyclic phase, after WalkTheDog (Li, Starke, Ye, and Sorkine-Hornung, SIGGRAPH 2024). A
`period_ticks` of 0 means no loop. Otherwise, the phase φ is `frac(tick / period_ticks + phase)`, where `tick`
is the island's tick count, at 32 a second, not the clock stamp. A period that was written against 64 steps a
second halves. A channel reads as `A⁰ sin(2πφ) + A¹ cos(2πφ)`. Its amplitude
is quantized on a fixed grid with Finite Scalar Quantization, so it's identical on every node. The fidelity of
the decode is open (spike 5040).

A `logic` term always feeds authoritative state. It has no baked form. It runs on GuestRV, becomes durable only
through the commit (op 32), and faces the determinism gate.

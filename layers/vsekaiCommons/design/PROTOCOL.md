# ABI and wire (v1)

This document specifies the four closed contracts of the V-Sekai Commons core at the level of bytes and
numbers: the interface between a guest and the host, the packet between the authority and a client, the format
of a content artifact, and the codes of a geometry tree. It is for developers who write a guest, a client, a
codec, or a node of the authority.

For related information, see:

- [CORE.md](CORE.md) for the core contract that these formats serve, and for the terms this document uses.
  [Concepts](CORE.md#concepts) defines them.
- [`core.json`](core.json) for the numbers.
- [The plan](CORE.md#the-plan) for the roadmap. This document carries no plan. A place where the
  implementation differs from the contract is listed under [Known limitations](#known-limitations).

## Conventions

- Everything is little-endian.
- Each contract is closed. It lists exactly what is valid. An unlisted operation, class, kind, or code is
  invalid: the receiver drops it, rejects it, or decodes it to nothing.
- Every number is append-only. A number is never reused or renumbered.

## The four contracts

- [The GuestRV ECALL ABI](#the-guestrv-ecall-abi). The GuestRV ECALL application binary interface (ABI) runs
  between guest and host, over the FoundationDB Tuple layer. The gate checks it. See
  [The ECALL ABI](CORE.md#the-ecall-abi).
- [The entity packet](#the-entity-packet). The entity packet runs between authority and client, and between
  nodes, over QUIC. It is 100 bytes, fixed in size, and all-integral. Its source of truth is the Lean
  specification in `V-Sekai-fire/contract-entity-packet` (`EntityPacket/Codec.lean`, MIT license), which is
  golden-tested there. The C, Python, and JavaScript codecs are emitted from it.
- [The content artifact format](#the-content-artifact-format). The content face carries OCI and casync
  artifacts over HTTP/3.
- [Geometry codes](#geometry-codes). The geometry codes name the operation tree a build is made of. A content
  artifact carries the tree.

## Transport

A client reaches the authority over QUIC, through one wrapper (`cube_sandbox_transport.gd`) that picks a
backend by platform. QUIC carries framing, reliability, ordering, and congestion control. The entity packet is
the fixed payload on top of it.

- **Native.** On a native platform (a desktop or a standalone headset), the wrapper uses picoquic directly,
  vendored under `contrib/fz/`. This is the path the client uses.
- **Web.** On the web, the wrapper uses WebTransport over HTTP/3 when `OS.has_feature("web")` is true.
- **Certificate.** The certificate is pinned. The client fetches the hash of the server's certificate from
  `/cert-hash` and pins it. The client does not trust a certificate authority chain.

## Ticks

- The world has one counter, which goes up by 1 every tick. The target is 64 Hz, a budget of 15.6 ms. See
  [The tick](CORE.md#the-tick).
- A tick commits under the owner-key lease (op 32). It steps and writes the changed state, and the commit runs
  to completion before the next tick.
- A silent island ticks cheaply. When nothing is held, pending, or forced, the island renews its lease with a
  digest only, about once a second. Its heartbeat still goes out.
- Each tick is stamped with a hybrid logical clock: an unsigned 64-bit value with 48 bits of milliseconds and
  16 bits of counter (`Hlc.lean`, `IslandClock.lean`). A node that starts to host an island reads the last
  committed stamp of the island and applies `Hlc.recv` before its first stamp, so no host stamps at or below a
  committed tick.
- A receiver keeps the newest tick for each `(zone, gid)` pair and drops a frame whose tick is strictly lower.

> **Note:** The stamp is a clock, not a step count. The difference between two stamps is not a number of
> ticks.

> **Warning:** A tick that runs late is never made up. There is no catch-up pass.

## The entity packet

The entity packet is the fixed application message. It is 100 bytes and all-integral, with no floating-point
values, so Lean models it exactly. It has no version field.

### Fields

| Bytes | Field         | Type      | Meaning                                                       |
| ----- | ------------- | --------- | ------------------------------------------------------------- |
| 0–3   | `gid`         | u32       | entity id                                                     |
| 4–27  | `pos`         | 3 × Int64 | absolute position, micrometers                                |
| 28–33 | `vel`         | 3 × Int16 | velocity, scaled against `V_MAX_UM_PER_TICK` = 500000 µm/tick |
| 34–39 | `accel`       | 3 × Int16 | acceleration, scaled against `A_MAX` = 2 × V_MAX (µm/tick²)   |
| 40–47 | `hlc`         | u64       | the island clock stamp (48 bits ms + 16 bits counter)         |
| 48–51 | `class_owner` | u32       | top byte = class, low 24 bits = owner                         |
| 52–55 | `sub_index`   | u32       | per-class sub-index                                           |
| 56–61 | `rot`         | 3 × Int16 | orientation, swing-twist (see [Rotation](#rotation))          |
| 62–97 | `payload`     | 36 bytes  | per-class payload                                             |
| 98–99 | reserved      | 2 bytes   | senders write zero, receivers ignore                          |

### Classes

The class is the top byte of `class_owner`. A byte that is not listed is not a class, and the receiver drops
the packet.

| Byte | Class          | What it is                               | `sub_index`          |
| ---- | -------------- | ---------------------------------------- | -------------------- |
| 0    | `unset`        | never a real packet (a zeroed buffer)    | 0                    |
| 1    | `avatar`       | a player's avatar root                   | 0                    |
| 2    | `tracked_part` | head, hands, hips of a player            | the part             |
| 3    | `persona`      | a simulated persona that is not a player | 0                    |
| 4    | `prop`         | a moving thing with a mesh               | the part (0 = whole) |
| 5    | `camera`       | a camera                                 | 0                    |
| 6    | `light`        | a light                                  | 0                    |
| 7    | `node`         | a transform with nothing to draw         | 0                    |
| 128  | `command`      | a command that fits in one packet        | the command type     |

### Commands

A `command` has no position, velocity, acceleration, or rotation. Its data is bytes 4–39 followed by bytes
56–97, read as one run of 78 bytes.

- The low 16 bits of `sub_index` are the command type.
- The high 16 bits of `sub_index` are the number of bytes used.
- Anything larger than the run goes to the chunk store, and the run holds its digest.

### Rotation

The `rot` field is a swing-twist decomposition of the orientation. It holds three codes:

- `swing_x` and `swing_z` are a rotation vector in the plane, at `32767` codes per π.
- The twist is about Y. It is circular, at `65536` codes per 2π.

The wire frame is right-handed: X is right, Y is up, and −Z is forward. The convention of another engine maps
in through a signed permutation named `Frame`.

### Heartbeat and prop payload

The island heartbeat is `command` type 1. The authority sends it to every session several times a second. Its
`class_owner` is `0x80000000`, and its `sub_index` is `0x00240001`. Its run carries these fields, in order:

- `zone` (u32)
- `owner` (u64), the node that holds the lease
- `epoch` (u64), the fence token of the lease
- `tick` (u64)
- `durable_tick` (u64), the last committed tick

The payload of a prop holds only what changes each tick:

- `ang_vel` (3 × Int16 at byte 62), at 1024 codes per radian per second
- `tick` (u64 at byte 68)

The meaning of `tick` depends on the sender:

- On a STATE frame from the authority, `tick` is the island stamp.
- On a push from a client, `tick` is the client's own tick, at 64 a second.
- A sender with no stamp writes 0, and the receiver orders the frames of that sender by arrival.

### Golden tests

`EntityPacket/Codec.lean` names each offset once. The file `packet_golden*.csv` holds 64 known packets, and the
differentials in `VERIFY.md` keep the C codec, the Python codec, and the engine in agreement. The prediction
kernel (`Predict.lean`, `PredictRot.lean`) dead-reckons in the decoder and does not change the wire.

## The GuestRV ECALL ABI

The guest is an ordinary `rv64imac` ELF. It reads and writes tuple bytes and commits through a closed set of
operations. For the numbers, see `abi` in [`core.json`](core.json).

### Operations

| Op   | Direction     | Name        | What it does                                                                   |
| ---- | ------------- | ----------- | ------------------------------------------------------------------------------ |
| `30` | Guest to host | `BYTE_SET`  | Stages tuple bytes at a key in the guest's working set.                        |
| `32` | Guest to host | `COMMIT`    | Commits the staged bytes under the owner-key lease. A node without it can't.   |
| `1`  | Guest to host | `REPORT`    | Reports a result to the host.                                                  |
| `93` | Guest to host | `EXIT`      | Exits the guest.                                                               |
| `31` | Host to guest | `BYTE_GET`  | Returns the tuple bytes at a key.                                              |
| —    | Host to guest | range query | Returns a key-ordered range of tuple entries, which is the same on every node. |

### Keys

The working state of the ABI is encoded with the FoundationDB Tuple layer (`FlowRVStore::encodeTuple`). Keys
are tuples, for example:

```
("godot", "mainloop", <entity>, <field>)
```

The `encodeTuple` function fixes the byte layout, so a fresh interpreter on another node decodes identical
bytes. Every read is key-ordered.

### The call of a logic guest

The host calls a `logic` guest each tick with the pair `[dt, t]`, where `t` is the time in seconds since the
start and `dt` is 1/64.

## The content artifact format

An artifact is an OCI object, pushed with ORAS, whose blobs are casync chunks hashed with SHA-512/256. The
chunks are stored in `FdbChunkStore` and fetched over HTTP/3. The set of kinds is closed.

| Kind     | What it holds                                                                                        |
| -------- | ---------------------------------------------------------------------------------------------------- |
| `avatar` | A VRM avatar. Its MToon materials are the baseline.                                                  |
| `scene`  | A world or a region of one: the start state, applied as build operations.                            |
| `build`  | A structure a player made, which is the committed result of SCULPT: an operation tree baked to glTF. |
| `motion` | A `loop × keyframes × basis` term: animation and, by the same algebra, sampled geometry.             |

- Behavior is not a kind. It is a term with the `logic` basis inside a `build` or a `motion`. The guest is an
  inline blob in that artifact, and the term holds the SHA-512/256 digest of the guest.
- To fetch an artifact, a client gets the manifest and then the blobs it is missing. A client never fetches a
  chunk twice, and a changed build sends only its changed chunks again.
- The pure parts of casync (the chunker, the index, and the hash) are in
  `contrib/fz/src/casync/casync_index.h`.
- A quiet entity ships no per-tick state. A keyframe is committed only when it changes, and a motion blob ships
  only when its extrapolation satisfies the vis-check bit-exactly.

## Geometry codes

A shape is stored as the operations that generate it and is baked to glTF 2.0 for delivery. The operation tree
rides in the GLB file as the extension `VSEKAI_geometry_csg_sdf`. A plain glTF viewer shows the baked mesh, and
a V-Sekai client evaluates the tree again at its own resolution.

### Operation codes

Code `0x00` is reserved.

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

### Basis codes

The basis of a `0x40` node picks the use case. Appending a basis does not add a primitive.

| Code   | Basis                  | Gives                                                       |
| ------ | ---------------------- | ----------------------------------------------------------- |
| `0x00` | `temporal`             | motion                                                      |
| `0x01` | `morph`                | blendshape deformation                                      |
| `0x02` | `skin`                 | skeletal deformation                                        |
| `0x03` | `sdf_coeff`            | a shape as coefficients over SDF primitives                 |
| `0x04` | `point_impulse`        | a point cloud                                               |
| `0x05` | `anisotropic_gaussian` | Gaussian splats (3DGS)                                      |
| `0x06` | `logic`                | behavior: the keyframes carry a guest that RISC-V evaluates |

A `logic` term always feeds authoritative state. It has no baked form. It runs on GuestRV, becomes durable only
through the commit (op 32), and faces the determinism gate.

### Nodes

A node has the fields `op`, `xform` (with `t`, `r`, and `s`), `params`, and `children`. Translation is in
64-bit integer micrometers, and rotation is swing-twist. A `0x40` node carries `basis`, `loop`, and `keyframes`
instead of `children`:

```json
{ "op": "0x40", "basis": "0x05", "loop": { "period_ticks": 0, "phase": 0 }, "keyframes": [] }
```

### The loop

The loop is a cyclic phase, after WalkTheDog (Li, Starke, Ye, and Sorkine-Hornung, SIGGRAPH 2024).

- A `period_ticks` of 0 means no loop.
- Otherwise, the phase φ is `frac(tick / period_ticks + phase)`, where `tick` is the step count at 64 Hz, not
  the clock stamp.
- A channel reads as `A⁰ sin(2πφ) + A¹ cos(2πφ)`.
- The amplitude of a channel is quantized on a fixed grid with Finite Scalar Quantization, so it is identical
  on every node.

## Known limitations

### Current limitations

These limitations describe the implementation and the open parts of the specification, not the contract.
Where a step of [the plan](CORE.md#the-plan) removes a limitation, the item names the step.

- **Classes on the wire.** netphysd sends only `prop` and `command`. Step 3 of the plan adds the player
  classes.
- **Web transport.** No client uses the web path of the [transport](#transport).
- **Tick rate.** The running rate is 20 Hz, and a physics island measures 30 to 40. The target is 64 Hz.
- **Phase clock.** How the phase clock advances, so that a looped entity keeps playing while it is quiet and a
  re-stepped guest agrees, is open (spike 5048).
- **Resident tick hypercall.** The resident tick hypercall is not in the [operation table](#operations).
- **Decode fidelity.** The fidelity of the decode of a [loop](#the-loop) channel is open (spike 5040).

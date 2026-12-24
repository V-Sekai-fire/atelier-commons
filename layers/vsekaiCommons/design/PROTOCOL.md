# ABI and wire (v1)

Everything is little-endian. There are four closed contracts. Each one lists exactly what's valid. An unlisted
operation, class, kind, or code is invalid: the receiver drops it, rejects it, or decodes it to nothing. Every
number is append-only and is never reused or renumbered.

- The GuestRV ECALL application binary interface (ABI) runs between guest and host, over the FoundationDB
  Tuple layer. The gate checks it. See [The ECALL ABI](CORE.md#the-ecall-abi).
- The entity packet runs between authority and client, and between nodes, over QUIC. It's 100 bytes, fixed in
  size, and all-integral. Its source of truth is the Lean specification in
  `V-Sekai-fire/contract-entity-packet` (`EntityPacket/Codec.lean`, MIT license), which is golden-tested there.
  The C, Python, and JavaScript codecs are emitted from it.
- The content face carries OCI and casync artifacts over HTTP/3.
- The geometry codes name the operation tree a build is made of. A content artifact carries the tree.

The working state of the ABI is encoded with the FoundationDB Tuple layer (`FlowRVStore::encodeTuple`), under
keys like `("godot","mainloop",...)`. Every read is key-ordered. For the numbers, see [`core.json`](core.json).

## Transport

A client reaches the authority over QUIC, through one wrapper (`cube_sandbox_transport.gd`) that picks a
backend by platform. QUIC carries framing, reliability, ordering, and congestion control. The entity packet is
the fixed payload on top of it.

- On a native platform—a desktop or a standalone headset—the wrapper uses picoquic directly, vendored under
  `contrib/fz/`. This is the path the client uses.
- On the web, the wrapper uses WebTransport over HTTP/3 when `OS.has_feature("web")` is true. No client uses
  this path at this stage.
- The certificate is pinned. The client fetches the hash of the server's certificate from `/cert-hash` and
  pins it, rather than trusting a certificate authority chain.

## Ticks

- The world has one counter, which goes up by 1 every tick. The target is 64 Hz, a budget of 15.6 ms. The
  running rate is 20 Hz, and a physics island measures 30 to 40. See [The tick](CORE.md#the-tick).
- A tick commits under the owner-key lease (op 32). It steps and writes the changed state, and the commit runs
  to completion before the next tick.
- A silent island ticks cheaply. When nothing is held, pending, or forced, the island renews its lease with a
  digest only, about once a second. Its heartbeat still goes out.
- Each tick is stamped with a hybrid logical clock: an unsigned 64-bit value with 48 bits of milliseconds and
  16 bits of counter (`Hlc.lean`, `IslandClock.lean`). A node that starts to host an island reads the island's
  last committed stamp and applies `Hlc.recv` before its first stamp, so no host stamps at or below a committed
  tick.
- A receiver keeps the newest tick for each `(zone, gid)` pair and drops a frame whose tick is strictly lower.
  The stamp is a clock, not a step count, so the difference between two stamps isn't a number of ticks.

> Important: A tick that runs late is never made up. There's no catch-up pass.

## The entity packet

The entity packet is the fixed application message. It's 100 bytes and all-integral, with no floating-point
values, so Lean models it exactly. It has no version field.

| Bytes | Field         | Type      | Meaning                                                       |
| ----- | ------------- | --------- | ------------------------------------------------------------- |
| 0–3   | `gid`         | u32       | entity id                                                     |
| 4–27  | `pos`         | 3 × Int64 | absolute position, micrometers                                |
| 28–33 | `vel`         | 3 × Int16 | velocity, scaled against `V_MAX_UM_PER_TICK` = 500000 µm/tick |
| 34–39 | `accel`       | 3 × Int16 | acceleration, scaled against `A_MAX` = 2 × V_MAX (µm/tick²)   |
| 40–47 | `hlc`         | u64       | the island clock stamp (48 bits ms + 16 bits counter)         |
| 48–51 | `class_owner` | u32       | top byte = class, low 24 bits = owner                         |
| 52–55 | `sub_index`   | u32       | per-class sub-index                                           |
| 56–61 | `rot`         | 3 × Int16 | orientation, swing-twist (below)                              |
| 62–97 | `payload`     | 36 bytes  | per-class payload                                             |
| 98–99 | reserved      | 2 bytes   | senders write zero, receivers ignore                          |

### Classes

The class is the top byte of `class_owner`. A byte that isn't listed isn't a class, and the receiver drops the
packet.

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

netphysd sends only `prop` and `command` today. The task `players_on_tick` of [the plan](CORE.md#the-plan) adds the
player classes.

A `command` has no position, velocity, acceleration, or rotation. Its data is bytes 4–39 followed by bytes
56–97, read as one run of 78 bytes. The low 16 bits of `sub_index` are the command type, and the high 16 bits
are the number of bytes used. Anything larger goes to the chunk store, and the run holds its digest.

### Rotation

The `rot` field is a swing-twist decomposition of the orientation. It holds swing_x and swing_z, a rotation
vector in the plane at `32767` codes per π, and a twist about Y, which is circular at `65536` codes per 2π. The
wire frame is right-handed: X is right, Y is up, and −Z is forward. Another engine's convention maps in through
a signed permutation named `Frame`.

### Heartbeat and prop payload

- The island heartbeat is `command` type 1. The authority sends it to every session several times a second.
  Its run carries `zone` (u32), `owner` (u64, the node that holds the lease), `epoch` (u64, the fence token of
  the lease), `tick` (u64), and `durable_tick` (u64, the last committed tick). Its `class_owner` is
  `0x80000000`, and its `sub_index` is `0x00240001`.
- The payload of a prop holds only what changes each tick: `ang_vel` (3 × Int16 at byte 62, at 1024 codes per
  radian per second) and `tick` (u64 at byte 68). On a STATE frame from the authority, `tick` is the island
  stamp. On a push from a client, it's the client's own tick, at 64 a second. A sender with no stamp writes 0,
  and the receiver orders its frames by arrival.

### Golden tests

`EntityPacket/Codec.lean` names each offset once. The file `packet_golden*.csv` holds 64 known packets, and the
differentials in `VERIFY.md` keep the C codec, the Python codec, and the engine in agreement. The prediction
kernel (`Predict.lean`, `PredictRot.lean`) dead-reckons in the decoder and doesn't change the wire.

## The GuestRV ECALL ABI

The guest is an ordinary `rv64imac` ELF. It reads and writes tuple bytes and commits through a closed set of
operations.

| Op   | Direction     | Name        | What it does                                                                  |
| ---- | ------------- | ----------- | ----------------------------------------------------------------------------- |
| `30` | Guest to host | `BYTE_SET`  | Stages tuple bytes at a key in the guest's working set.                       |
| `32` | Guest to host | `COMMIT`    | Commits the staged bytes under the owner-key lease. A node without it can't.  |
| `1`  | Guest to host | `REPORT`    | Reports a result to the host.                                                 |
| `93` | Guest to host | `EXIT`      | Exits the guest.                                                              |
| `31` | Host to guest | `BYTE_GET`  | Returns the tuple bytes at a key.                                             |
| —    | Host to guest | range query | Returns a key-ordered range of tuple entries, which is the same on every node. |

Keys are tuples, for example `("godot", "mainloop", <entity>, <field>)`. The `encodeTuple` function fixes the
byte layout, so a fresh interpreter on another node decodes identical bytes.

The host calls a `logic` guest each tick with the pair `[dt, t]`, where `t` is the time in seconds since the
start and `dt` is 1/64. Two items are open. The first is how the phase clock advances so that a looped entity
keeps playing while it's quiet and a re-stepped guest agrees (spike 5048). The second is the resident tick
hypercall, which isn't in the table yet.

## The content artifact format

An artifact is an OCI object, pushed with ORAS, whose blobs are casync chunks hashed with SHA-512/256. The
chunks are stored in `FdbChunkStore` and fetched over HTTP/3. The set of kinds is closed.

| Kind     | What it holds                                                                              |
| -------- | ------------------------------------------------------------------------------------------ |
| `avatar` | A VRM avatar. Its MToon materials are the baseline.                                        |
| `scene`  | A world or a region of one: the start state, applied as build operations.                  |
| `build`  | A structure a player made, which is the committed result of SCULPT: an operation tree baked to glTF. |
| `motion` | A `loop × keyframes × basis` term: animation and, by the same algebra, sampled geometry.   |

- Behavior isn't a kind. It's a term with the `logic` basis inside a `build` or a `motion`. The guest is an
  inline blob in that artifact, and the term holds the SHA-512/256 digest of the guest.
- To fetch an artifact, a client gets the manifest and then the blobs it's missing. A client never fetches a
  chunk twice, and a changed build sends only its changed chunks again. The pure parts of casync—the chunker,
  the index, and the hash—are in `contrib/fz/src/casync/casync_index.h`.
- A quiet entity ships no per-tick state. A keyframe is committed only when it changes, and a motion blob ships
  only when its extrapolation satisfies the vis-check bit-exactly.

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
is the step count at 64 Hz, not the clock stamp. A channel reads as `A⁰ sin(2πφ) + A¹ cos(2πφ)`. Its amplitude
is quantized on a fixed grid with Finite Scalar Quantization, so it's identical on every node. The fidelity of
the decode is open (spike 5040).

A `logic` term always feeds authoritative state. It has no baked form. It runs on GuestRV, becomes durable only
through the commit (op 32), and faces the determinism gate.

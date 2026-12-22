# ABI and wire (v1)

Everything is little-endian. There are four closed contracts. Each lists exactly what is valid: an unlisted op,
class, kind or code is invalid (dropped, rejected, or decoded to nothing), and every number is append-only,
never reused or renumbered.

- **The GuestRV ECALL ABI** — between guest and host, over the FDB Tuple layer
  ([CORE.md → The ECALL ABI](CORE.md#the-ecall-abi)). The gate checks it.
- **The entity packet** — between authority and client, and between nodes, over QUIC. 100 bytes, fixed-size,
  all-integral. The Lean source of truth is `V-Sekai-fire/contract-entity-packet` (`EntityPacket/Codec.lean`,
  MIT), golden-tested there; the C, Python and JS codecs are emitted from it.
- **The content face** — OCI/casync artifacts over HTTP/3.
- **The geometry codes** — the op tree a build is made of, carried in a content artifact.

The ABI's working state is FDB Tuple-encoded (`FlowRVStore::encodeTuple`, keys like `("godot","mainloop",...)`,
every read key-ordered). The numbers are in [`core.json`](core.json).

## Transport

A client reaches the authority over QUIC, through one wrapper (`cube_sandbox_transport.gd`) that picks a
backend by platform. QUIC carries framing, reliability, ordering and congestion control. The entity packet is
the fixed payload on top of it.

- **Native** (desktop, standalone headset): picoquic directly, vendored under `contrib/fz/`. This is the path
  the client uses.
- **Web:** WebTransport over HTTP/3, taken when `OS.has_feature("web")`. No client is on it at this stage.
- **Pin-only certificate.** The client fetches the server's certificate hash from `/cert-hash` and pins it,
  rather than trusting a CA chain.

## Ticks

- One counter for the world, up by 1 every tick. The target is 64 Hz, a 15.6 ms budget; the running rate is 20
  Hz and a physics island measures 30 to 40 ([CORE.md → The tick](CORE.md#the-tick)).
- A tick commits under the owner-key lease (op 32): it steps, writes changed state, and the commit runs to
  completion before the next tick.
- A silent island ticks cheaply. With nothing held, pending or forced, it does a digest-only lease renewal
  about once a second. Its heartbeat still goes out.
- Each tick is stamped with a hybrid logical clock: a `u64` of 48 bits of milliseconds and 16 bits of counter
  (`Hlc.lean`, `IslandClock.lean`). A node that starts to host an island reads the island's last committed
  stamp and applies `Hlc.recv` before its first, so no host stamps at or below a committed tick.
- A receiver keeps the newest tick per `(zone, gid)` and drops a frame whose tick is strictly lower. The stamp
  is a clock, not a step count: the difference of two stamps is not a tick count.

> Important: A tick that runs late is never made up. There is no catch-up pass.

## The entity packet

The fixed application message: 100 bytes, all-integral, no floats, so Lean models it exactly. There is no
version field.

| Bytes | Field         | Type      | Meaning                                                       |
| ----- | ------------- | --------- | ------------------------------------------------------------- |
| 0–3   | `gid`         | u32       | entity id                                                     |
| 4–27  | `pos`         | 3 × Int64 | absolute position, micrometres                                |
| 28–33 | `vel`         | 3 × Int16 | velocity, scaled against `V_MAX_UM_PER_TICK` = 500000 µm/tick |
| 34–39 | `accel`       | 3 × Int16 | acceleration, scaled against `A_MAX` = 2 × V_MAX (µm/tick²)   |
| 40–47 | `hlc`         | u64       | the island clock stamp (48 bits ms + 16 bits counter)         |
| 48–51 | `class_owner` | u32       | top byte = class, low 24 bits = owner                         |
| 52–55 | `sub_index`   | u32       | per-class sub-index                                           |
| 56–61 | `rot`         | 3 × Int16 | orientation, swing-twist (below)                              |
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

netphysd sends only `prop` and `command` today ([CORE.md → The plan](CORE.md#the-plan), step 3).

A `command` has no pos, vel, accel or rot. Its data is bytes 4–39 followed by 56–97, read as one 78-byte run.
`sub_index` splits into the command type (low 16 bits) and the bytes used (high 16 bits). Anything larger goes
to the chunk store, and the run holds its digest.

### Rotation, heartbeat and prop payload

- **`rot` is swing-twist:** swing_x and swing_z (a rotation vector in the plane, `32767` codes per π) plus
  twist about Y (circular, `65536` codes per 2π). The wire frame is right-handed, X-right / Y-up / −Z-forward.
  Other engines' conventions map in by a signed permutation `Frame`.
- **The island heartbeat is `command` type 1**, sent to every session several times a second. Its run carries
  `zone` (u32), `owner` (u64, the node holding the lease), `epoch` (u64, the lease fence token), `tick` (u64)
  and `durable_tick` (u64, the last committed tick). `class_owner` = `0x80000000`, `sub_index` = `0x00240001`.
- **A prop's payload holds only what changes each tick:** `ang_vel` (3 × Int16 at 62, 1024 codes per rad/s)
  and `tick` (u64 at 68). `tick` is the island stamp on an authority STATE frame and the client's own 64/s tick
  on a push. An unstamped sender writes 0 and is ordered by arrival.
- **Golden-tested.** `EntityPacket/Codec.lean` names each offset once. `packet_golden*.csv` (64 known packets)
  and `VERIFY.md`'s differentials keep the C codec, the Python codec and the engine in agreement. The
  prediction kernel (`Predict.lean`, `PredictRot.lean`) dead-reckons on the decoder and does not change the
  wire.

## The GuestRV ECALL ABI

The guest is an ordinary `rv64imac` ELF. It reads and writes tuple bytes and commits through a closed set of
ops.

| Op   | Direction    | Name        | Does                                                                              |
| ---- | ------------ | ----------- | --------------------------------------------------------------------------------- |
| `30` | guest → host | `BYTE_SET`  | Stage tuple bytes at a key in the guest's working set.                            |
| `32` | guest → host | `COMMIT`    | Commit the staged bytes under the owner-key lease. A node without it cannot.      |
| `1`  | guest → host | `REPORT`    | Report a result to the host.                                                      |
| `93` | guest → host | `EXIT`      | Exit the guest.                                                                   |
| `31` | host → guest | `BYTE_GET`  | Return the tuple bytes at a key.                                                  |
| —    | host → guest | range query | Return a key-ordered range of tuple entries, the same on every node.              |

Keys are tuples, for example `("godot", "mainloop", <entity>, <field>)`. `encodeTuple` fixes the byte layout,
so a fresh interpreter on another node decodes identical bytes.

A `logic` guest is called each tick with the pair `[dt, t]`: `t` is seconds since start and `dt = 1/64`. Two
items are open: how the phase clock advances so a looped entity keeps playing while quiet and a re-stepped
guest agrees (spike 5048), and the resident tick hypercall, which is not yet in the table above.

## The content artifact format

An artifact is an OCI/ORAS object whose blobs are casync chunks (SHA-512/256), stored in `FdbChunkStore` and
fetched over HTTP/3. The kinds are closed:

| Kind     | Holds                                                                                        |
| -------- | -------------------------------------------------------------------------------------------- |
| `avatar` | A VRM avatar. Its MToon materials are the baseline.                                          |
| `scene`  | A world or a region of it: the start state, applied as build ops.                            |
| `build`  | A player-made structure, the committed SCULPT result: a geometric op tree baked to glTF.     |
| `motion` | A `loop × keyframes × basis` term: animation and, by the same algebra, sampled geometry.     |

- **Behaviour is not a kind.** It is a `logic`-basis term inside a `build` or `motion`. The guest is an inline
  blob in that artifact, and the term holds its SHA-512/256 digest.
- **Fetching** is the manifest, then the blobs the client is missing. A chunk the client holds is never fetched
  twice, and a changed build re-sends only its changed chunks. casync's pure parts (chunker, index, hash) are
  in `contrib/fz/src/casync/casync_index.h`.
- **A quiet entity ships no per-tick state.** A keyframe is committed only on a delta, and a motion blob ships
  only when its extrapolation satisfies the vis-check bit-exactly.

## Geometry codes

A shape is stored as the ops that generate it and baked to glTF 2.0 for delivery. The op tree rides in the GLB
as the extension `VSEKAI_geometry_csg_sdf`: a plain glTF viewer sees the baked mesh, and a V-Sekai client
re-evaluates the tree at its own resolution. `0x00` is reserved.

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

`0x20` is Eric Lengyel's Slug algorithm, whose patent (US 10,373,352) he dedicated to the public domain.

The basis of `0x40` picks the use case. Appending a basis is not a new primitive.

| Code   | Basis                  | Gives                                                           |
| ------ | ---------------------- | --------------------------------------------------------------- |
| `0x00` | `temporal`             | motion                                                          |
| `0x01` | `morph`                | blendshape deformation                                          |
| `0x02` | `skin`                 | skeletal deformation                                            |
| `0x03` | `sdf_coeff`            | a shape as coefficients over SDF primitives                     |
| `0x04` | `point_impulse`        | a point cloud                                                   |
| `0x05` | `anisotropic_gaussian` | Gaussian splats (3DGS)                                          |
| `0x06` | `logic`                | behaviour — keyframes carry a guest the one RISC-V IR evaluates |

A node is `{ "op", "xform": { "t", "r", "s" }, "params", "children" }`, with int64-micrometre translation and
swing-twist rotation. A `0x40` node carries `basis`, `loop` and `keyframes` instead of `children`:

```json
{ "op": "0x40", "basis": "0x05", "loop": { "period_ticks": 0, "phase": 0 }, "keyframes": [] }
```

The loop is a cyclic phase, after WalkTheDog (Li, Starke, Ye and Sorkine-Hornung, SIGGRAPH 2024).
`period_ticks` 0 means no loop. Otherwise φ = `frac(tick / period_ticks + phase)`, where `tick` is the 64 Hz
step count, not the clock stamp. A channel reads as `A⁰ sin(2πφ) + A¹ cos(2πφ)`, and its amplitude is quantized
on a fixed grid (Finite Scalar Quantization), identical on every node. The decode's fidelity is open (spike
5040).

A `logic` term always feeds authoritative state. It has no baked form: it runs on GuestRV, becomes durable only
through the commit (op 32), and faces the determinism gate.

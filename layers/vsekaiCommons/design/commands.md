# Commands

This page covers the `command` class: how a command lies in the entity packet, and the commands that exist.
Read [entity packet](entity_packet.md) first.

## The layout of a command

A `command` has no position, velocity, acceleration, or rotation. Its data is bytes 4–39 followed by bytes
56–97, read as one run of 78 bytes. The low 16 bits of `sub_index` are the command type, and the high 16 bits
are the number of bytes used. Anything larger goes to the chunk store, and the run holds its digest.

## The heartbeat

- The island heartbeat is `command` type 1. The authority sends it to every session several times a second.
  Its run carries `zone` (u32), `owner` (u64, the node that holds the lease), `epoch` (u64, the fence token of
  the lease), `tick` (u64), and `durable_tick` (u64, the last committed tick). Its `class_owner` is
  `0x80000000`, and its `sub_index` is `0x00240001`. Every other byte is zero.

## The build commands

> Built in netphysd and in the flat client, and tested on a live server. See [the build loop](build_and_party.md#the-build-loop).

A piece is one term of the [geometric IR](geometric_ir.md): a primitive, its sizes, a color, a place, and a turn. It
fits in the run of one command, so a build is one datagram up, and one state down for each viewer.

| Type | Name       | Direction                  | Bytes | What it says                                               |
| ---- | ---------- | -------------------------- | ----- | ---------------------------------------------------------- |
| 2    | `BUILD`    | Up                         | 74    | Make this piece                                            |
| 3    | `BUILT`    | Down                       | 74    | This piece stands in the world                             |
| 4    | `REMOVE`   | Up, then down to viewers   | 16    | Take this piece away; it's gone                            |
| 5    | `ANSWER`   | Down, to the one who asked | 20    | What became of a request, after its commit                 |
| 6    | `STANDING` | Down                       | 4     | You've now been told of all that stands in this zone       |
| 7    | `MAKER`    | Up, then down to viewers   | 78    | The names shown on a player's pieces                       |

Every number is little-endian. A byte that a command doesn't define is zero, and a packet with another value there is
dropped. The table `fdbserver/netphys/tools/build_golden.csv` holds packets of each type. A third program writes it, and
the server and the client are both checked against it.

### A piece: `BUILD` and `BUILT`

| Offset | Field     | Type      | Meaning                                                                          |
| ------ | --------- | --------- | -------------------------------------------------------------------------------- |
| 0      | `zone`    | u32       | The zone that it stands in                                                       |
| 4      | `player`  | u32       | Who made it                                                                      |
| 8      | `number`  | u32       | In a `BUILD`, the builder's own number for the request. In a `BUILT`, the piece's `gid` |
| 12     | `circle`  | u32       | The circle that it's published under                                             |
| 16     | `creator` | u32       | The creator that it credits                                                      |
| 20     | `op`      | u8        | The primitive, by its [code](geometry_codes.md): sphere, box, capsule, or torus  |
| 21     | `colour`  | 3 × u8    | Red, green, blue                                                                 |
| 24     | `sizes`   | 3 × u32   | In micrometers; a size that the primitive doesn't have is zero                   |
| 36     | position  | 3 × Int64 | In micrometers                                                                   |
| 60     | turn      | 3 × Int16 | The swing-twist codes of the [entity packet](entity_packet.md)                   |
| 66     | `from_zone`, `from_gid` | 2 × u32 | The piece that this one was made from, or zeros                    |

The sizes are the radius of a sphere; the three half-extents of a box; half of the straight part and the radius of a
capsule; and the ring's radius and the tube's radius of a torus. Each is from 10 mm to 10 m. A place is at most 100 m from the
middle of its island on each axis. A zone holds at most 1,024 pieces.

### The rules

- **Refused, not clamped.** A piece that's out of range is answered with a refusal, and nothing is written. A piece that
  was moved or resized without a word isn't the one that the person made.
- **A request makes one piece.** The builder draws the request's number at random. The authority keeps it with the piece's
  `gid`, so a repeat is answered with the piece that the first one made. A `gid` is never given twice.
- **After the commit.** The piece, the request's number, and the zone's count are one transaction, which also reads the
  lease and the grant. The answer and every `BUILT` go out after it.
- **Only its maker** may remove a piece. The pieces that were made from it stay.
- **Told by mailbox.** The server keeps the newest word about each piece for each viewer, and at most one copy of it on
  its way. When the connection reports a loss, the newest word goes again. Nothing is repeated on a timer. See
  [moving](moving.md#a-timeline-for-each-person).
- **Silence says nothing.** A client never drops a piece because it hasn't heard of it. When a session opens, the
  server tells of all that stands, and sends `STANDING` once all of that has arrived. Only then does the client drop a
  piece that it remembered and wasn't told of.
- **Asked again on the heartbeat.** A client that has no answer when the island has beaten twice since asks again, under the
  same number.

### The answers

The run of an `ANSWER` is `zone`, `player`, `number`, `gid`, and a code, each a u32. A `REMOVE` is `zone`, `player`, `gid`,
and `number`.

| Code | Meaning                                                            |
| ---- | ------------------------------------------------------------------ |
| 0    | Committed                                                          |
| 1    | Denied: no grant to build here, or the piece is somebody else's    |
| 2    | Conflict. Reserved: the authority tries again itself               |
| 3    | The database didn't take it                                        |
| 4    | This node no longer holds the island                               |
| 5    | Out of range, or not a piece                                       |
| 6    | The zone is full                                                   |

### The names: `MAKER`

The run is `zone`, `player`, and then two names of 35 bytes each: the circle, which may be empty, and the creator name. They're
UTF-8, and the rest of each field is zero. A name with a control character, or with one that turns the direction of the
text around it, is dropped. The answer to a `MAKER` has the number 0. The newest name stands.

### What isn't there yet

- Nobody's name is checked. The present authority doesn't know who a session is, so a session can give any player's
  number and any name. That waits for `accounts`.
- The credit follows the piece that a piece was made from, and not its content. A single primitive is no work of its own: two
  people who both make a red ball haven't copied each other. The row that refuses the same work under a second circle comes
  with larger terms, which have a [content address](content_format.md#the-content-address).
- Nothing collides with a piece, and cubes pass through it. The client says so under "🧪 Labs".
- A term of more than one primitive doesn't fit in a run. It goes to the chunk store, and a command holds its digest.

## Commands to come

> Decided, not yet built.

The heartbeat gains two fields: the island's time scale, and the rung of [the ladder](tick.md#the-ladder) in
force. They follow the present 36 bytes of the run, which don't move. Their widths, their offsets, and the
encoding of the time scale as an integer aren't assigned yet. The heartbeat already carries the last committed
tick as `durable_tick`; a client reads it to tell shown motion from saved motion, and discards motion after it
when the `epoch` rises. See [Fixed step, catch-up, and slower time](tick.md#fixed-step-catch-up-and-slower-time).

The answers "busy" and "pending" to an action aren't numbered yet either. The commands for MOVE and the party aren't
numbered yet. The task `interfaces` of [the plan](CORE.md#the-plan) reserves each number once, in
[`core.json`](core.json) and on this page.

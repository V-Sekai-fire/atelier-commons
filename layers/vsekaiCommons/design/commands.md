# Commands

This page covers the `command` class: how a command lies in the entity packet, and the commands that exist.
Read [entity packet](entity_packet.md) first.

## The layout of a command

A `command` has no position, velocity, acceleration, or rotation. Its data is bytes 4–39 followed by bytes
56–97, read as one run of 78 bytes. The low 16 bits of `sub_index` are the command type, and the high 16 bits
are the number of bytes used. Anything larger goes to the chunk store, and the run holds its digest.

## The command types

Each number is reserved in `wire.command_types` of [`core.json`](core.json), and `gates/interfaces.sh` holds this
table to it.

| Type | Command     | Who sends it  | State                                                                   |
| ---- | ----------- | ------------- | ----------------------------------------------------------------------- |
| 1    | `heartbeat` | the authority | sent today                                                              |
| 2    | `build`     | a client      | the number is kept; the layout is [a proposal](#the-build-command-as-proposed) |
| 3    | `move`      | a client      | [the layout](#move) is fixed; no authority on `main` takes it           |

## The heartbeat

- The island heartbeat is `command` type 1. The authority sends it to every session several times a second.
  Its run carries `zone` (u32), `owner` (u64, the node that holds the lease), `epoch` (u64, the fence token of
  the lease), `tick` (u64), and `durable_tick` (u64, the last committed tick). Its `class_owner` is
  `0x80000000`, and its `sub_index` is `0x00240001`. Every other byte is zero.

## MOVE

A client sends `MOVE` once a tick for as long as its session is up, also when the person stands still. It's
command type 3, its `gid` is 0, its `class_owner` is `0x80000000`, and its `sub_index` is `0x00160003`. Its run is
22 bytes:

| Run   | Field         | Type  | Meaning                                                                 |
| ----- | ------------- | ----- | ----------------------------------------------------------------------- |
| 0–3   | `zone`        | u32   | the island                                                              |
| 4–7   | `player`      | u32   | the player who moves                                                    |
| 8–15  | `tick`        | u64   | the client's own tick, a count from 1 that rises with each `MOVE`       |
| 16–17 | `direction_x` | Int16 | the direction along the world's X, with 32767 as full                   |
| 18–19 | `direction_z` | Int16 | the direction along the world's Z, with 32767 as full                   |
| 20–21 | `parts`       | u16   | the parts that are tracked now, as in [the avatar](entity_packet.md#the-parts-of-a-body) |

- It holds no position, and there's nowhere in it to put one. What the authority does with the direction is
  [the step](moving.md#the-step).
- The authority drops a `MOVE` whose player isn't its session's player, whose length isn't 22, whose `parts` has
  a bit of no part, or in which any other byte isn't zero.
- It drops one whose `tick` isn't later than the newest that it took from the same connection. A new connection
  counts from the start. The same rule holds for each part's packets.
- It has no answer. The person's own `avatar` packet shows the result, and its `input_tick` says which `MOVE` it
  includes.
- A client sends its `tracked_part` packets only after the authority has sent it its own avatar. An authority
  that doesn't know players drops `MOVE` and sends no avatar, and the client is then three held cubes, as today.

## Commands to come

> Decided, not yet built.

The heartbeat gains two fields: the island's time scale, and the rung of [the ladder](tick.md#the-ladder) in
force. They follow the present 36 bytes of the run, which don't move. Their widths, their offsets, and the
encoding of the time scale as an integer aren't assigned yet. The heartbeat already carries the last committed
tick as `durable_tick`; a client reads it to tell shown motion from saved motion, and discards motion after it
when the `epoch` rises. See [Fixed step, catch-up, and slower time](tick.md#fixed-step-catch-up-and-slower-time).

The answers "busy" and "pending" to an action aren't numbered yet either.

### The build command, as proposed

> Proposed. The number is kept for it, and the layout isn't fixed. This is the command as a branch of the authority has it, not a command
> on `main`.

The build command is command type 2. Its run is 76 bytes, little-endian:

| Field           | Type      | Meaning                                              |
| --------------- | --------- | ---------------------------------------------------- |
| `zone`          | u32       | The zone the build lands in                          |
| `gid`           | u32       | The entity id of the build                           |
| `player`        | u32       | The player who builds                                |
| `circle`        | u32       | The circle it's published under                      |
| `creator`       | u32       | The creator name it credits                          |
| content address | 32 bytes  | The work: the SHA-512/256 of its casync index. See [The content address](content_format.md#the-content-address) |
| position        | 3 × Int64 | Where it lands, in micrometers                       |

- It writes two rows: `("build", zone, gid)`, and `("work", content address)`, whose value is the circle.
- It's answered after its commit, as every action is. See [Motion and actions](tick.md#motion-and-actions).
- The second row is what refuses the same work under a second circle. See
  [Creators: the circle and the creator name](identity.md#creators-the-circle-and-the-creator-name).

The party, the Like, entering an overlay, and the session's commands aren't numbered yet. The authority's branch
uses types from `0x7f01` for them, which are proposals. Each gets a number here, once, when its layout is fixed.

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

## Commands to come

> Decided, not yet built.

The heartbeat gains two fields: the island's time scale, and the rung of [the ladder](tick.md#the-ladder) in
force. They follow the present 36 bytes of the run, which don't move. Their widths, their offsets, and the
encoding of the time scale as an integer aren't assigned yet. The heartbeat already carries the last committed
tick as `durable_tick`; a client reads it to tell shown motion from saved motion, and discards motion after it
when the `epoch` rises. See [Fixed step, catch-up, and slower time](tick.md#fixed-step-catch-up-and-slower-time).

The answers "busy" and "pending" to an action aren't numbered yet either.

### The build command, as proposed

> Reserved: command type 2, reserved in [`core.json`](core.json) and on this page.
> This is the command as a branch of the authority has it, not a command
> on `main` yet.

The build command is command type 2. Its run is 76 bytes, little-endian,
split around the packet's fixed class/sub-index fields: the five u32s and
the first 24 address bytes fill data run A (bytes 4..47), the last 8
address bytes sit at bytes 62..69, and the position at bytes 70..93.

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

The commands for MOVE and the party aren't numbered yet, and the build command's number isn't reserved. The task `interfaces` of
[the plan](CORE.md#the-plan) reserves each number once, in [`core.json`](core.json) and on this page.

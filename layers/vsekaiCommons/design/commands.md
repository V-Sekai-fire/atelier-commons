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

The commands for MOVE, a build, and the party aren't numbered yet. The task `interfaces` of
[the plan](CORE.md#the-plan) reserves each number once, in [`core.json`](core.json) and on this page.

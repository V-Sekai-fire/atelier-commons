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
| 3    | `move`      | a client      | [the layout](#move) is fixed; both authorities take it                      |
| 4    | `party`     | the authority | [the layout](#the-party) is fixed; the recruited role sends it          |
| 5    | `like`      | a client      | [the layout](#the-like) is fixed; the recruited role takes it           |
| 6    | `layer`     | a client      | [the layout](#layer) is fixed; the recruited role takes it              |
| 7    | `hello`     | a client      | [the layout](#hello-welcome-and-bye) is fixed; the recruited role takes it |
| 8    | `welcome`   | the authority | [the layout](#hello-welcome-and-bye) is fixed; the recruited role sends it |
| 9    | `redirect`  | the authority | [the layout](#redirect) is fixed; both authorities send it              |
| 10   | `bye`       | either        | [the layout](#hello-welcome-and-bye) is fixed; the recruited role takes it, and netphysd sends it |

The run of each is also in `wire.command_runs` of `core.json`, for a program to read. The whole wire of a session,
with every message and who sends it, is `asyncapi.yaml` beside this page. `gates/wire_contract.sh` holds it to
`core.json` and to what the codecs of the authority and the client do, in both directions.

## The heartbeat

- The island heartbeat is `command` type 1. The authority sends it to every session several times a second.
  Its run carries `zone` (u32), `owner` (u64, the node that holds the lease), `epoch` (u64, the fence token of
  the lease), `tick` (u64), and `durable_tick` (u64, the last committed tick). Its `class_owner` is
  `0x80000000`, and its `sub_index` is `0x00240001`. Every other byte is zero.
- Its `tick` is that of the island's world, and says nothing of people. Their packets have
  [a count of their own](entity_packet.md#when-a-person-is-gone).

## MOVE

A client sends `MOVE` once a tick for as long as its session is up, also when the person stands still. It says which way
the person walks in one tick of the island's people, and again what it said for up to seven ticks before. It's command
type 3, its `gid` is 0, its `class_owner` is `0x80000000`, and its `sub_index` is `0x00400003`. Its run is 64 bytes:

| Run   | Field                | Type       | Meaning                                                                |
| ----- | -------------------- | ---------- | ---------------------------------------------------------------------- |
| 0–3   | `zone`               | u32        | the island whose tick `tick` is                                        |
| 4–7   | `player`             | u32        | the player who moves                                                   |
| 8–15  | `tick`               | u64        | the tick of the island's people at which this direction takes effect   |
| 16–17 | `direction_x`        | Int16      | the direction along the world's X, with 32767 as full                  |
| 18–19 | `direction_z`        | Int16      | the direction along the world's Z, with 32767 as full                  |
| 20–21 | `parts`              | u16        | the parts that are tracked now, as in [the avatar](entity_packet.md#the-parts-of-a-body) |
| 22    | `earlier_count`      | u8         | how many of the seven places at 24 are used, 0 to 7                    |
| 23    | `crossed`            | u8         | 0, or _c_ from 1 to 8: the first tick on this island was `tick` − (_c_ − 1) |
| 24–51 | `earlier`            | 14 × Int16 | seven places of an X and a Z: place _i_, from 1, is of the _i_-th tick before `tick` |
| 52–59 | `tick_there`         | u64        | with `crossed`, the last tick on the island before                     |
| 60–63 | `zone_there`         | u32        | with `crossed`, that island                                            |

- It holds no position, and there's nowhere in it to put one. What the authority does with the directions is
  [the step](moving.md#the-step), over [a timeline](moving.md#a-timeline-for-each-person).
- The earlier directions are there because a datagram may be lost: what one lost packet said is in the next seven.
- After a person crosses to another island, the client says so in eight packets, so that a lost one doesn't lose the
  crossing. Place _i_ is then of `tick` − _i_ on this island as long as _i_ is less than _c_, and otherwise of
  `tick_there` − (_i_ − _c_) on the island before. See [crossing to another island](moving.md#crossing-to-another-island).
- An unused place is zero, and so are bytes 52–63 of the run when `crossed` is 0.
- The authority drops a `MOVE` whose player isn't its session's player, whose length isn't 64, whose `parts` has
  a bit of no part, or in which any byte that should be zero isn't. A `MOVE` of the layout before this one had 22 bytes,
  so it's dropped.
- It has no answer. The person's own `avatar` packet shows the result, and its `input_tick` says the newest tick that a
  `MOVE` has told of.
- A client sends its `tracked_part` packets only after the authority has sent it its own avatar. An authority
  that doesn't know players drops `MOVE` and sends no avatar, and the client is then three held cubes, as today.

## The party

The authority says where the party is, to every session, as often as it sends the heartbeat. Its run is 44 bytes, and
its `sub_index` is `0x002c0004`:

| Run | Field | Type | Meaning |
| --- | --- | --- | --- |
| 0–3 | `zone` | u32 | the island |
| 4–11 | `seed` | u64 | the seed of the party's schedule |
| 12–19 | `period` | u64 | which period of the schedule this is |
| 20–27 | `x` | Int64 | the party's place along the world's X, in micrometers |
| 28–35 | `z` | Int64 | the party's place along the world's Z, in micrometers |
| 36–39 | `radius_millimeters` | u32 | the party's radius |
| 40–43 | `ticks_to_next_move` | u32 | island ticks until it moves |

It has no answer. The seed is in every announcement, so a session that joins late has it. Whether a world has one
party or an island has one isn't settled here: the announcement names an island either way.

## The Like

A participant gives a Like to a committed build. Its run is 20 bytes, and its `sub_index` is `0x00140005`:

| Run | Field | Type | Meaning |
| --- | --- | --- | --- |
| 0–3 | `zone` | u32 | the island |
| 4–7 | `gid` | u32 | the build's entity id |
| 8–15 | `commit_counter` | u64 | the island tick in the build's row, or 0 for whatever build stands there |
| 16–19 | `player` | u32 | the player who gives it |

Its [answer](#requests-and-answers) names the build's `gid`. It carries no identity and needs none, because a player's
second Like for one build changes nothing.

## LAYER

A participant enters [an overlay](overlays.md). Its run is 16 bytes, and its `sub_index` is `0x00100006`:

| Run | Field | Type | Meaning |
| --- | --- | --- | --- |
| 0–3 | `zone` | u32 | the island the participant is on |
| 4–7 | `player` | u32 | the player who enters |
| 8–11 | `overlay` | u32 | the overlay; 0 is the default overlay, which everyone may enter |
| 12–15 | `identity` | u32 | the request's identity, chosen by the sender |

Its answer has 9 bytes. It names the overlay where an answer names a `gid`, and repeats the identity.

## HELLO, WELCOME, and BYE

A connection says `HELLO` before anything else. The holder of the zone answers with `WELCOME`. `BYE` ends the
session. All three have one run of 16 bytes, and their `sub_index` is `0x00100007`, `0x00100008`, and
`0x0010000a`:

| Run | Field | Type | Meaning |
| --- | --- | --- | --- |
| 0–3 | `zone` | u32 | the island asked for, or the one that welcomes |
| 4–7 | `player` | u32 | the session's player |
| 8–15 | `token` | u64 | the session's secret |

- In a `HELLO`, token 0 asks for a new session, and any other token goes on with the session it names.
- In a `WELCOME`, token 0 says that the session has ended. The `player` is the session's, whatever the `HELLO` said.
- Whoever holds the token is the session, so it's never logged or shown.
- Nothing proves who a player is yet: a new session has the player its `HELLO` names. That's for
  [sign-in](identity.md) to close.
- A holder that can't take a `HELLO` now answers "busy" with `gid` 0, and the client says it again. A token that
  names no session of the zone is answered "denied" with `gid` 0, and the client says `HELLO` with token 0.

### When a later connection takes the player

A player is in the world once. When a second connection acts for a player, the first has lost them:

- The authority answers each further `MOVE` of the first with a `BYE` that has the zone, the player, and token 0. It
  hands that connection nobody and no cube, and takes nothing else from it.
- The client closes the connection, says that the player is now in use elsewhere, and doesn't connect again until the
  person asks for it. Two clients that each came back by themselves would take the player from one another for ever.
- The authority closes a connection that goes on after 32 of them.
- Until [sign-in](identity.md), nothing proves whose a player is. So whoever writes a player's number can end their
  session.

## REDIRECT

An authority that doesn't hold the zone of a `HELLO` answers with who does. Its run is 64 bytes, and its `sub_index`
is `0x00400009`:

| Run | Field | Type | Meaning |
| --- | --- | --- | --- |
| 0–3 | `zone` | u32 | the zone asked for |
| 4–11 | `owner` | u64 | the id of the authority in the zone's lease, or 0 when nobody holds it |
| 12–27 | `address` | bytes | that authority's IPv6 address, or its IPv4 address as `::ffff:a.b.c.d` |
| 28–29 | `port` | u16 | its port for sessions |
| 30–31 | `discovery_port` | u16 | the port that gives its certificate hash, or 0 when it has none |
| 32–63 | `certificate_hash` | bytes | the SHA-256 of its certificate, or zeros when it has none to give |

An authority whose endpoint isn't known has an `address` and a `port` of zeros. The client then waits, and says
`HELLO` again.

The endpoint is in bytes and not in the text of the endpoint row, because the text doesn't fit. With an IPv4 address
and a certificate hash the row is up to 71 characters, and a run has room for 65 after the owner.

## Requests and answers

A request about one cube isn't an entity packet. It's 13 bytes, or 17 with an identity: the operation (u8), then
`zone`, `gid`, and `player` (u32 each), then the identity (u32). An answer is 5 bytes, or 9 with an identity: the
answer (u8), then `gid` (u32), then the identity that it answers (u32). Unlike the rest of the wire, these numbers
have the most significant byte first. As a datagram, netphysd takes requests of 13 bytes only.

### On a stream

> netphysd has the code, and hasn't run with it yet. The client doesn't open the stream yet, and the recruited role
> doesn't take it.

A datagram may be lost, and a request then has no answer. So a client may open one stream with both directions, and make its
requests on it. Each message has its length before it, a u16 with the most significant byte first:

| Length | Message |
| --- | --- |
| 100 | a command packet, as in a datagram; netphysd passes over it |
| 17 | from the client: a request, and its number in the place of the identity |
| 9 | from the authority: an answer, and the number of the request that it answers |

- Any other length ends the stream. So does a second stream, which ends alone, and the first goes on.
- An answer goes back the way its request came.

### The operations

| Number | Name | What it asks |
| --- | --- | --- |
| 0 | `grab` | to take hold of a free cube |
| 1 | `take` | to take a cube over from its holder |
| 2 | `state` | to write the pose of a cube that it holds |
| 3 | `release` | to let a cube go |
| 4 | `reset` | to put the island's cubes back at their start; `gid` is 0 |

### The answers

| Number | Name | What it says |
| --- | --- | --- |
| 0 | `committed` | it's done, and it's saved |
| 1 | `denied` | the rules refuse it |
| 2 | `conflict` | another action came first, and this one isn't done |
| 3 | `error` | the request is wrong: another island's, or not the session's player's |
| 4 | `unknown` | never sent; a program may use it inside for an outcome that it doesn't know |
| 5 | `busy` | it isn't done and won't be, because the island takes no more now; ask again, as a new request |
| 6 | `pending` | it's held, and its real answer comes later |
| 7 | `rests` | the cube that was released has come to rest |
| 8 | `taken` | the cube that was released is somebody's again, or was put back at its start |

- "Pending" is the only answer that isn't final. A client goes on waiting, and doesn't ask for the same thing as a
  new request. An authority may send it any number of times, or never.
- "Busy" is sent only when it's certain that the action hasn't committed and can't. See
  [unknown commit results](tick.md#unknown-commit-results). A new request has a new identity.
- A client treats a number that it doesn't know as final and not done.
- "Rests" and "taken" are news of a cube after its release was committed. One of the two comes, once, on the stream, with
  the number of the release. A release in a datagram gets neither.
- netphysd sends the first four, and on the stream these two. The recruited role sends neither of the two.

## Known answers

`command_vectors.json` has packets of each command from 4 to 10, requests, and answers, with their fields, and packets
that a receiver drops. `gates/scripts/command_vectors.py` writes it, and `gates/interfaces.sh` checks it.

A receiver drops a command whose length isn't its run's, that comes from the wrong side, or in which any byte outside
its run isn't zero. It also drops a player of 0, or one of more than 24 bits.

## Commands to come

> Decided, not yet built.

The heartbeat gains two fields: the island's time scale, and the rung of [the ladder](tick.md#the-ladder) in
force. They follow the present 36 bytes of the run, which don't move. Their widths, their offsets, and the
encoding of the time scale as an integer aren't assigned yet. The heartbeat already carries the last committed
tick as `durable_tick`; a client reads it to tell shown motion from saved motion, and discards motion after it
when the `epoch` rises. See [Fixed step, catch-up, and slower time](tick.md#fixed-step-catch-up-and-slower-time).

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
| position        | 3 × Int64 | Where it lands in the world, in micrometers                       |

- It writes two rows: `("build", zone, gid)`, and `("work", content address)`, whose value is the circle.
- It's answered after its commit, as every action is. See [Motion and actions](tick.md#motion-and-actions).
- The second row is what refuses the same work under a second circle. See
  [Creators: the circle and the creator name](identity.md#creators-the-circle-and-the-creator-name).

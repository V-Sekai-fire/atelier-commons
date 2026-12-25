# Entity packet

This page covers the fixed 100-byte message, its classes, and its rotation. Read [PROTOCOL.md](PROTOCOL.md)
first. The layout of a command and the heartbeat are in [commands](commands.md).

## The entity packet

The entity packet is the fixed application message. It's 100 bytes and all-integral, with no floating-point
values, so Lean models it exactly and the codec is tested against golden packets without rebuilding an engine.
It has no version field: this is a stage of development with no promise of compatibility. The numbers are the
contract, and they're append-only.

| Bytes | Field         | Type      | Meaning                                                       |
| ----- | ------------- | --------- | ------------------------------------------------------------- |
| 0–3   | `gid`         | u32       | entity id                                                     |
| 4–27  | `pos`         | 3 × Int64 | absolute position, micrometers                                |
| 28–33 | `vel`         | 3 × Int16 | velocity, scaled against `V_MAX_UM_PER_TICK` = 500000 µm/tick |
| 34–39 | `accel`       | 3 × Int16 | acceleration, scaled against `A_MAX` = 2 × V_MAX (µm/tick²)   |
| 40–47 | `hlc`         | u64       | the island clock stamp (48 bits ms + 16 bits counter); not in a client's `tracked_part` |
| 48–51 | `class_owner` | u32       | top byte = class, low 24 bits = owner                         |
| 52–55 | `sub_index`   | u32       | per-class sub-index                                           |
| 56–61 | `rot`         | 3 × Int16 | orientation, swing-twist (below)                              |
| 62–97 | `payload`     | 36 bytes  | per-class payload                                             |
| 98–99 | reserved      | 2 bytes   | senders write zero, receivers ignore                          |

The "tick" in the scales of `vel` and `accel` is the physics substep of 1/64 second, not the island tick of
1/32 second. Full scale is 32 m/s. See [The rate](tick.md#the-rate).

### Classes

The class is the top byte of `class_owner`. A byte that isn't listed isn't a class, and the receiver drops the
packet. The Lean proofs show that an unlisted byte decodes to nothing.

| Byte | Class          | What it is                               | `sub_index`          |
| ---- | -------------- | ---------------------------------------- | -------------------- |
| 0    | `unset`        | never a real packet (a zeroed buffer)    | 0                    |
| 1    | `avatar`       | a player's avatar root                   | 0                    |
| 2    | `tracked_part` | head, hands, hips of a player            | the part             |
| 3    | retired        | not a class; the receiver drops it       |                      |
| 4    | `prop`         | a moving thing with a mesh               | the part (0 = whole) |
| 5    | `camera`       | a camera                                 | 0                    |
| 6    | `light`        | a light                                  | 0                    |
| 7    | `node`         | a transform with nothing to draw         | 0                    |
| 128  | `command`      | a command that fits in one packet        | the command type     |

Class 3 was `persona`, a presence that isn't a player. It told every receiver which participants are simulated,
which breaks [one wire](bots_and_players.md#one-wire), and nothing ever sent it. A guide or a performer is an
`avatar`, like anyone. Numbers aren't reused, so 3 stays empty.

Each number is reserved in `wire` of [`core.json`](core.json), and `gates/interfaces.sh` holds this table to it.

netphysd sends only `prop` and `command` today. The layouts of `avatar` and `tracked_part` are
[below](#the-avatar-and-its-parts).

### Rotation

The `rot` field is a swing-twist decomposition of the orientation. It holds swing_x and swing_z, a rotation
vector in the plane at `32767` codes per π, and a twist about Y, which is circular at `65536` codes per 2π. The
wire frame is right-handed: X is right, Y is up, and −Z is forward. Another engine's convention maps in through
a signed permutation named `Frame`.

### One frame

The wire knows no local frame. Every place, velocity, acceleration, and turn in a packet or a command is in the frame of
[the world](world.md#the-world), which is the same one on every island:

- A place is measured from the world's origin, along the world's axes. A velocity, an acceleration, and an angular
  velocity are along or about those axes too, and `rot` turns from them.
- Nothing has a parent. No packet says that a thing is attached to another, or that its place is counted from another's.
  A hand, a held cube, and a part of a prop each have their own place in the world.
- A receiver steps each packet by itself, with what is in that packet. It never moves one entity because another one
  moved. So a lost packet spoils one thing and nothing that hangs on it. Drawing is another matter: a head or hand that
  isn't tracked has no packet, and a client may keep it in a calm pose on the body it draws.
- A sender that works in a frame of its own, such as a hand over the floor of a room, converts before it sends.

There's no exception. A `tracked_part` from a client has two places in it, the part's and the client's own root, and both
are in the world. See [a tracked part from a client](#a-tracked-part-from-a-client).

### Heartbeat and prop payload

- The payload of a prop holds only what changes each tick: `ang_vel` (3 × Int16 at byte 62, at 1024 codes per
  radian per second) and `tick` (u64 at byte 68). A mesh and a scale don't change each tick, so they aren't in
  the payload. On a STATE frame from the authority, `tick` is the island
  stamp. On a push from a client, it's the client's own tick: a client sends once a tick, 32 a second. The
  client of today counts 64 a second. A sender with no stamp writes 0,
  and the receiver orders its frames by arrival.

### The avatar and its parts

> The layout is fixed, and the client and both authorities write and read it. netphysd does so only with
> `NETPHYSD_PEOPLE=1`. See the task `players_on_tick` of [the plan](CORE.md#the-plan).

A person is one `avatar` packet, which is their root, and one `tracked_part` packet for each part of their body
that is tracked. The root is a point on the floor that the authority alone moves. The parts are where the head
and the hands are around it.

In both classes, `gid` and the owner in `class_owner` are the player's number, `accel` is zero, and
`hlc` is the island clock's stamp, but in a part from a client. A packet whose `gid` isn't its owner, or whose owner is 0, is dropped. A
player's number is the same on every island, so `gid` names the person, and `zone` says which island speaks.

#### The parts of a body

The `sub_index` of a `tracked_part` is the part. A number that isn't listed isn't a part, and the packet is
dropped. The set of a person's tracked parts is written as `parts`, 16 bits, in which bit _n_ is part _n_. Bit 0
and the bits above 4 are zero.

| Part | Name         |
| ---- | ------------ |
| 1    | `head`       |
| 2    | `left_hand`  |
| 3    | `right_hand` |
| 4    | `hips`       |

The pose of a part is in the packet's frame: −Z is where a face looks, and where a hand points.

#### The payload of an avatar

Only the authority sends an `avatar`. One that a client sends is dropped, because it would be a position.

| Bytes | Field        | Type    | Meaning                                                              |
| ----- | ------------ | ------- | -------------------------------------------------------------------- |
| 62–67 | zero         | 6 bytes | senders write zero                                                   |
| 68–75 | `tick`       | u64     | the step of the island's people that this pose is of, 32 a second    |
| 76–79 | `zone`       | u32     | the island                                                           |
| 80–81 | `parts`      | u16     | the parts that this receiver is sent, or bit 15 alone: has left      |
| 82–83 | zero         | 2 bytes | senders write zero                                                   |
| 84–91 | `input_tick` | u64     | the newest tick that a [`MOVE`](commands.md#move) has told of, or 0  |
| 92–95 | `crossings`  | u32     | grows with each crossing and each return; compared by difference      |
| 96–97 | zero         | 2 bytes | senders write zero                                                   |

- `pos` is the root, and `vel` is the velocity code of [the step](moving.md#the-step) that reached it.
- An `avatar` whose `sub_index` isn't 0, or whose `parts` has a bit of no part, is dropped. The one exception is bit 15
  (`players.avatar_left_bit`) alone, which says that the person has left. With another bit beside it, it is dropped too.
- `tick` counts [the steps](moving.md#the-step) of the people of one island, and starts again with a new holder of it.
  It isn't the heartbeat's `tick`, and the two aren't compared: the heartbeat's can stand still while people walk.
- `crossings` grows when the person crosses, and when they come into the world again, also after the authority has
  begun again. Only which of two is the later means anything. It goes round after 2^32, so it is compared by the
  difference: `a` is later than `b` when `(a - b) mod 2^32` is over 0 and under 2^31. netphysd starts it from the time in
  32nds of a second. The vectors' section `orders` has the answers.
- Of two avatars of one person, the later is the one with the later `crossings`, then the one with the higher `tick`, and then
  the one with the higher `hlc`. Two islands may count their ticks apart, so `tick` alone doesn't say it.
- `rot` is zero. The root doesn't turn: which way a person faces is read from their head.
- A part that isn't in `parts` has lost tracking, was never tracked, or isn't sent to this receiver, because the person
  is too far away. The receiver doesn't draw it at its last place, and needs no timeout to know.
- A session is sent its own avatar too, in every tick, and not its own parts.
  `input_tick` may be ahead of `tick`. The difference is how early the client's words come, in ticks.

#### When an avatar is sent

A receiver steps everybody on by itself: at tick t + n, a person is where [the step](moving.md#the-step), taken n times
with the `vel` of their avatar of tick t, puts them. Nothing stops a person today, no wall and no cube. The authority
knows what each viewer was last told of each person, and whether it arrived. It sends an `avatar` when somebody departs
from what that viewer was told, and not because time has passed:

- Somebody departs when their velocity, `parts`, or island is another, or their root isn't where the steps put it. The
  viewer is told at once, however far away the person is.
- The connection says of each packet whether it arrived or was lost. After a loss the newest word is sent again, if
  without it the viewer may draw something wrong. One copy is on its way at a time.
- There are no keyframes and no repeats. A person who stands, or walks straight, costs nothing once the viewer has them.
- A viewer's own avatar is sent in every tick. The client judges its own steps by it, and counts the ticks.
- A tracked part follows the same rule, stepped by its own `vel` and `turning`, with 5 mm of room and about a degree. It
  is sent for the nearest 32 people in halo 0 (`players.parts_for_nearest`). Whoever has them keeps them down to the 40th
  place.
- A new viewer is told of everybody, the nearest first.

This is netphysd's rule. It's held by `people_mailbox_proof`, over a real connection that loses packets, and netphysd
itself hasn't run with it yet. Known limit: the recruited role still sends each person within halo 0 in every tick, and
nobody beyond it.

A client that drew a straight line between two avatars far apart in time would let somebody creep who stood for a second
and then set off. It fills the ticks between them with steps. See
[how others are drawn](moving.md#how-others-are-drawn).

#### When a person is gone

An `avatar` whose `parts` is bit 15 alone says that the person has left the world, with their last root and velocity 0.
It's the only sign of it. The authority sends it until the viewer has it. A client removes the person at once, and a later
`avatar` without the bit brings them back.

- Silence says that everybody goes on as was said. A client removes nobody because nothing came of them.
- Nobody says it when a person goes to another island, or to another holder.
- A viewer who has no avatar yet stands nowhere, and is sent nobody. So the client shows nobody. When they stand somewhere
  again, they're told of everybody anew.
- A person leaves when their session ends. A connection of which nothing comes ends after ten seconds at most
  (`players.session_idle_milliseconds`), at either end, and after about 6 s at an end that is sending. Then the client
  says so and connects again.
- `tick` isn't the heartbeat's. On the role the two are equal, and that's no sign of an older authority.
- Known limit: the recruited role doesn't send bit 15 yet.

#### The payload of a tracked part

| Bytes | Field  | Type     | Meaning                                  |
| ----- | ------ | -------- | ---------------------------------------- |
| 62–67 | zero   | 6 bytes  | senders write zero                       |
| 68–75 | `tick` | u64      | as in the `avatar`                       |
| 76–79 | `zone` | u32      | the island                               |
| 80–81 | zero   | 2 bytes  | senders write zero                       |
| 82–87 | `turning` | 3 × Int16 | the change of each code of `rot` in a tick, in eighths of a code |
| 88–97 | zero   | 10 bytes | senders write zero                       |

- `pos` is the part's place in the world, and `vel` its velocity in the world.
- A receiver turns the part on by `turning`, as it moves it on by `vel`. The twist goes round, and a swing stops at half a
  turn. The authority reads the rate from the client's last two packets of the part. A client sends none.
- A part has the root of its own tick in it. The avatar of that tick needn't come with it.

#### A tracked part from a client

| Bytes | Field         | Type    | Meaning                                                             |
| ----- | ------------- | ------- | ------------------------------------------------------------------- |
| 40–47 | `root_x`      | Int64   | the client's own root, along the world's X. It's in `hlc`'s place   |
| 62–67 | zero          | 6 bytes | senders write zero                                                  |
| 68–75 | `tick`        | u64     | the tick of the island's people that this pose is of, as in [`MOVE`](commands.md#move) |
| 76–79 | `zone`        | u32     | the island                                                          |
| 80    | `part_layout` | u8      | 1 (`players.part_layout`). A part with another number is dropped    |
| 81    | zero          | 1 byte  | senders write zero                                                  |
| 82–89 | `root_y`      | Int64   | the client's own root, along the world's Y                          |
| 90–97 | `root_z`      | Int64   | the client's own root, along the world's Z                          |

- `pos` is the part's place in the world, and `vel` its velocity in the world. `rot` is the part's turn, and is relayed
  as it came.
- The root is where the client has itself after its step of the same tick. It's a place in the world too, so one packet
  says how the part stands to the person and needs no other packet. It never moves the avatar: the authority alone says
  where a person is.
- The authority drops a part in which any other byte isn't zero, and one whose `tick` isn't later than that of the
  one that it steps now, or is outside the window.

What the authority does with it:

1. The part waits until the island reaches its tick. The one before it goes on meanwhile.
2. There it stands at its place, plus the authority's root less the client's root, all three of that tick. Once that tick
   has left [the window](moving.md#a-timeline-for-each-person), the part goes with the root.
3. From then on it's stepped in the world by its own `vel`, as a root is, and turned by `turning`, for up to 8 ticks
   (`players.move_held_ticks`). With nothing newer after that, it goes with the root and doesn't turn.
4. On each axis it's held within `players.part_reach_um` of the authority's root. An axis that had to be held moves as the
   root does.
5. A part stops in the tick in which its person stops because nothing more was told.

A client's part of the layout before this one had an offset in `pos` and 0 at byte 80, so it's dropped and not misread. An
authority of before this layout does misread the new one, so the authority is replaced first, or both together.

What isn't on the wire: which avatar a person wears, how tall they are, and any part beyond these four.

### Fields to come

> Decided, not yet built.

Each motion datagram carries its tick as a step count, so a client predicts against the island's clock and
knows which motion to discard after a failover. Today a STATE frame carries the island stamp, which is a clock
and not a step count. An `avatar` and a `tracked_part` carry the step count, in `tick`. Where it lies in a `prop`
isn't assigned yet, and no present byte moves. The last committed tick comes with the
heartbeat, not with each datagram. See [Motion and actions](tick.md#motion-and-actions).

### Golden tests

`EntityPacket/Codec.lean` names each offset once. The file `packet_golden*.csv` holds 64 known packets, and the
differentials in `VERIFY.md` keep the C codec, the Python codec, and the engine in agreement. The prediction
kernel dead-reckons in the decoder and doesn't change the wire: `Predict.lean` is a Makima interpolation over
acknowledged snapshots of `vel`, and `PredictRot.lean` is a spherical Makima with CORDIC over `rot`. It lets
the authority send fewer frames. The encoder, the decoder, and the emitters for C, Python, and JavaScript all
read the one file of offsets.

The three packets that a person needs, `avatar`, `tracked_part`, and `MOVE`, aren't in that repository yet. Their
known packets are `player_vectors.json` beside this page. One program makes them,
`gates/scripts/player_vectors.py`, and two others that share no code with it read them: a C++ one in
`gates/interfaces.sh` and the client's own.

The packet has four ports: the authority's, the reference game's, the client's, and the editor's. The Lean
specification stands over all of them, through its golden vectors.

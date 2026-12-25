# Moving

This page covers how a person moves through the world: the authority's movement, changing overlay, going to a
friend, and where a new player starts. Read [verbs](verbs.md) first, then [world](world.md).

> Partly built. The client sends `MOVE`, and both authorities take it, netphysd only with `NETPHYSD_PEOPLE=1`. The
> recruited role takes `LAYER`. `LAYER` and a jump to a friend are in no client.

## The authority moves you

- `MOVE` carries a direction, never a position. The authority integrates it under the tick, so a client can't
  teleport itself.
- The authority clamps each step to the world and to `V_MAX`, the full scale of the packet's velocity: 32
  meters a second. No client outruns the rules or passes through them.
- A position that a client sends is refused. That's the planted control of the task `players_on_tick` of
  [the plan](CORE.md#the-plan).

### The step

This is what the authority does 32 times a second with the direction that a person has in a tick, in whole numbers
only. Which direction that is, [the timeline](#a-timeline-for-each-person) says. A client does the same to show its own
person at once. Its known answers are in
`player_vectors.json`, under `steps` and `parts`.

The people of an island are stepped together, and `tick` in their packets counts those steps. Walking needs neither the
physics guest nor the database, so neither may hold it up:

- netphysd steps and sends people while a cube's commit is on its way. The physics step still holds them up for as long
  as it runs, 4 to 13 ms.
- On the role, a step of the people is an island tick. Known limit: the island stops at
  [the durability window](tick.md#the-durability-window), 8 ticks past the last committed one, and people stop with it.
  So a commit that takes longer than 250 ms holds everybody still.
- An authority that is late makes up 8 steps at most, at no more than twice the walking speed, and loses the rest.

1. The direction is that of this tick in the person's timeline. After ten seconds with no `MOVE` they leave the world,
   because their client may have vanished without a word. Their next `MOVE` brings them back to the same place. A person
   also leaves when their session ends.
2. If the direction is longer than full, it's shortened. With _n_ = x² + z², when _n_ is over 32767², each of the
   two is multiplied by 32767 and divided by the whole square root of _n_, rounded toward zero.
3. The velocity code of each axis is the direction times `players.move_speed_code_max` (4096, which is 4.0 m/s),
   divided by 32767, rounded half away from zero. The code of Y is 0.
4. The root moves on each axis by the code times 1,000,000, divided by 32767, rounded half away from zero. That's
   two physics substeps of 500,000 µm at full scale, and it's exactly what
   [dead reckoning](entity_packet.md#golden-tests) gives for a steady code. A position stops at the limits of an Int64.

- The `avatar` packet of tick _T_ has the root after the step of tick _T_, and the velocity code of that step.
- A person's place, for [who sees whom](presence.md), is their root. An avatar and its parts are sent to a viewer
  together or not at all.
- The root's height doesn't change by walking. There's no ground, no wall, and no gravity for a person yet.
- Walking about a real room moves the parts and not the root, up to `players.part_reach_um` on each axis.
- Turning with a controller turns the parts about the head. The client does that, and the authority sees only the
  parts' new places in the world.

### A timeline for each person

A [`MOVE`](commands.md#move) names the tick at which its direction takes effect, and says again what it said for the
ticks just before. So the authority knows what a person did in each tick, whenever the packet came, and a lost or late
datagram changes nothing that's told in time.

1. For each person the authority keeps a sure root, and one direction for each tick from 7 before now to 8 after it
   (`players.move_ticks_back` and `players.move_ticks_ahead`). The root at a tick is [the step](#the-step), taken from
   the sure root over these directions.
2. A tick is told once, and the first word stands. Nothing is taken outside the window. A new session starts with an
   empty timeline: what the old one told of ticks to come is forgotten, and the person stands.
3. A tick that nobody told of has the direction of the last told tick before it, for at most `players.move_held_ticks`
   (8) ticks, and then none.
4. A late word goes to its own tick, and the ticks after it are stepped again, for this person only.
5. A client runs ahead of the newest avatar it has, so that its words come in time. It knows how early they come from
   `input_tick` less `tick` in its own avatar, and changes the speed of its clock by at most 5 in 100. It aims at 99 in
   100 of its words being in time.
6. A tracked part waits for the island to reach its tick. See
   [the payload of a tracked part](entity_packet.md#the-payload-of-a-tracked-part).

What follows from it:

- Nobody gets farther than time allows. A tick has one direction, and a direction is at most full speed.
- A client can keep its words back for 8 ticks, 250 ms, see what others do, and then choose. It then stands up to 1.0 m
  from where everybody saw it, or 2.0 m if it had seemed to run the other way. So a rule that decides a contest by where
  a person is must use the tick 8 back, which is sure.
- There are no walls today. Fixed ones can be stepped again tick by tick, and a pile of cubes can't. So people will have
  to be stepped against the fixed world only.

> Decided, not yet built: on the recruited role the directions are committed by tick, and a holder that takes over
> replays them.

The idea of the inputs of each tick as the stream that must arrive, with state made again from them, is that of
[RFD66606-6009](https://github.com/V-Sekai-fire/garrison-sandbox-fire/blob/main/docs/issues/RFD66606-6009.md) of
`V-Sekai-fire/garrison-sandbox-fire`, which names the rollback of GGPO as its own source. There it's for a server and its
database, and here it's for a client and an authority.

### Crossing to another island

- Two islands may count their ticks apart. A person who crosses has a last tick on the island before, `tick_there`, and a
  first one here, and the client's `MOVE` says both.
- The islands of one netphysd count the ticks of people together, so there the first tick here is the one after
  `tick_there`. On the recruited role a client reads the other island's tick from that island's
  [heartbeat](commands.md#the-heartbeat).
- The person's whole timeline goes along and is renumbered: the sure root, the directions told, and those of ticks to
  come. With the right tick nobody stops at a border.
- The client may be wrong about the other island's tick by 4 at most. By as many ticks as it's wrong, the person stands
  or is set back, so a crossing gives nobody time. A timeline that is further off is refused.
- Decided, not yet built: after a refusal the authority begins a new timeline for the person. It starts at the tick the
  new island is in, at the newest root they had, not the last sure one. What they said before is gone, and the count of
  crossings still goes up. The client takes the tick and the root from its own next avatar, as after a new connection,
  and sets its clock by it. What it had walked meanwhile is corrected. No tick is made up for, so nobody gains time.
- Of two states of one person, the later is the one with more crossings. Only between equal ones is it the one with the
  higher tick. The holders tell each other the count, and a viewer isn't sent it.

Motion matching as a character controller exists as prior art, in a guest and as an engine module. See
[every guest](prior_art_guests.md#every-guest-in-one-table).

## Overlays

- `LAYER` moves you between the overlays that the world exposes where you are. The earlier text called them
  strata. The rules are on [overlays](overlays.md).
- An overlay locked by a role or by content refuses the change until the product opens it.

## Going to a friend

Teleport-to-friends brings a player to a companion's overlay and position in one jump that the authority
decides. It's the social shortcut across a large world, and one of the ways to reach
[the party](build_and_party.md#the-party).

## Where a new player starts

New players enter at start points that are spread out, not in one pile, so presence is distributed and doesn't
stack on one point of interest. The start points come from the `scene_place` rows. See
[The start state](world.md#the-start-state).

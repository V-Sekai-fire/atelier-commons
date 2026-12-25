# Moving

This page covers how a person moves through the world: the authority's movement, changing overlay, going to a
friend, and where a new player starts. Read [verbs](verbs.md) first, then [world](world.md).

> Partly built. The wire of `MOVE` is fixed, and the client sends it. No authority on `main` takes it, so there a
> participant is still the cubes it holds. `LAYER` and a jump to a friend are in no client.

## The authority moves you

- `MOVE` carries a direction, never a position. The authority integrates it under the tick, so a client can't
  teleport itself.
- The authority clamps each step to the world and to `V_MAX`, the full scale of the packet's velocity: 32
  meters a second. No client outruns the rules or passes through them.
- A position that a client sends is refused. That's the planted control of the task `players_on_tick` of
  [the plan](CORE.md#the-plan).

### The step

This is what the authority does with a person's newest [`MOVE`](commands.md#move) 32 times a second, in whole numbers
only. A client does the same to show its own person at once. Its known answers are in
`player_vectors.json`, under `steps` and `parts`.

The people of an island are stepped together, and `tick` in their packets counts those steps. Walking needs neither the
physics guest nor the database, so neither may hold it up:

- netphysd steps and sends people while a cube's commit is on its way. The physics step still holds them up for as long
  as it runs, 4 to 13 ms.
- On the role, a step of the people is an island tick. Known limit: the island stops at
  [the durability window](tick.md#the-durability-window), 8 ticks past the last committed one, and people stop with it.
  So a commit that takes longer than 250 ms holds everybody still.
- An authority that is late makes up 8 steps at most, at no more than twice the walking speed, and loses the rest.

1. If the newest `MOVE` was accepted more than `players.move_held_ticks` steps ago, the direction is
   zero, and the person stands still. After ten seconds with no `MOVE` they leave the world, because their client may
   have vanished without a word. Their next `MOVE` brings them back to the same place. A person also leaves when
   their session ends.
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

## A timeline for each person

> Decided, not yet built. It's written and proved in models on branches. See
> [timelines and mailboxes](where_the_work_stands.md#timelines-and-mailboxes).

- A `MOVE` names the tick in which its direction takes effect, and says again what it said for the seven ticks before.
  So a lost or late one changes nothing that is told in time.
- The authority keeps one direction for each tick and each person. A late word corrects its own tick, and the ticks
  after it are stepped again for that person only.
- The client runs a little ahead of the authority, so that 99 in 100 of its words come in time.
- For a person's own motion this takes the place of the rule that an accepted input takes effect
  [one tick later](tick.md#the-tick). Actions keep that rule.

### How people are told of

> Decided, not yet built.

- **No delays, no timers, no repeats.** A packet is never sent because time has passed. An event sends it: a person
  does something new, the connection reports a loss or an arrival, somebody comes, or somebody leaves.
- **A mailbox for each viewer and each thing.** It holds one state: not told, told, or known. When the viewer could
  work out for itself where a thing is, nothing is sent. When all is known, the line is quiet.
- **One copy on its way.** The same news isn't sent twice at once. It's sent again when the connection reports it
  lost, and what is out of date by then is replaced by what is new.
- A head or a hand is told again when what the viewer works out is more than 5 mm or 1 degree off.
- Whoever comes back, and whoever is seen from a new server, starts as not told.

Several copies at once were tried in the model and left out. One copy and a smooth curve do the same for less data.
Whether bad links get a second copy is [an open question](where_the_work_stands.md#bad-links).

### How others are drawn

> Decided, not yet built. Today the client draws others from a buffer that follows the jitter, and past the newest
> sample by dead reckoning.

- **Between two known places,** a thing goes along a smooth curve, a modified Akima curve ("makima"). It has no corners.
- **Past the newest news,** dead reckoning: it goes on as that news says, and not along the curve.
- **How far back** others are drawn follows the link: 3 ticks at least, and 8 at most. A word that comes late makes it
  more at once, and words in time make it less again, slowly.
- When a word comes late, nobody jumps. The difference runs out along a curve.
- Nobody is hidden because news is missing.

### How far back: the comparison

These are results of a model with 64 people, and not of a live server. One copy of a packet is on its way at a time. A
check is one viewer, one other person, and one tick. The table has how many of 100 checks were right.

| Lost, in 100 | In bursts of | Round trip | Always 3 ticks back | Follows the link | Ticks back, when it follows | Follows, and inputs a tick later |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | None | 20 ms | 99.953 | 99.953 | 3.0 | 99.997 |
| 1 | None | 80 ms | 99.760 | 99.965 | 5.5 | 99.963 |
| 1 | None | 200 ms | 99.467 | 99.773 | 7.0 | 99.876 |
| 5 | None | 80 ms | 99.238 | 99.928 | 6.5 | 99.897 |
| 5 | None | 200 ms | 97.809 | 99.180 | 7.8 | 99.330 |
| 1 | 100 ms | 80 ms | 99.265 | 99.858 | 6.8 | 99.900 |
| 1 | 100 ms | 200 ms | 98.892 | 99.550 | 7.4 | 99.731 |
| 5 | 100 ms | 200 ms | 96.901 | 98.823 | 7.9 | 98.892 |

"Follows the link" is what was decided. The last column lets every direction take effect a tick later (t+1) as well. It
gains little, loses in two rows, and makes everybody feel a tick slower, so it stays on paper. The goal is 99.9. The
model misses it at 200 ms, and at 80 ms with bursts.

## Prior art for movement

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

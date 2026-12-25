# Moving

This page covers how a person moves through the world: the authority's movement, changing overlay, going to a
friend, and where a new player starts. Read [verbs](verbs.md) first, then [world](world.md).

> Decided, not yet built. No player is on the tick today, so a participant is the cubes it holds. `MOVE` and
> `LAYER` are in no authority and no client, and neither is a jump to a friend.

## The authority moves you

- `MOVE` carries a direction, never a position. The authority integrates it under the tick, so a client can't
  teleport itself.
- The authority clamps each step to the world and to `V_MAX`, the full scale of the packet's velocity: 32
  meters a second. No client outruns the rules or passes through them.
- A position that a client sends is refused. That's the planted control of the task `players_on_tick` of
  [the plan](CORE.md#the-plan).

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
Bad links get no second copy either. A later turn is to help them: see [bad links](where_the_work_stands.md#bad-links).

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

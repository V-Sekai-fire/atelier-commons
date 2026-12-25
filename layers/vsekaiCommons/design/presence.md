# Presence

This page covers what every player sees: the halos and the visibility check. Read [world](world.md) first.

## What every player sees

Visibility is a set of concentric tile-halos: rings of Morton tiles around the viewer, graded by update rate
and by resolution. For the schedule, see `vis` in [`core.json`](core.json). A rate is a number of ticks, and
the tick is 32 a second. See [The rate](tick.md#the-rate).

| Halo  | Radius      | Sent                 | Updates a second | Representation                           |
| ----- | ----------- | -------------------- | ---------------- | ---------------------------------------- |
| 0     | ≤ 50 m      | every tick           | 32               | full fidelity, with heads and hands      |
| 1     | ≤ 200 m     | every 2nd tick       | 16               | aggregated to a bounded impostor budget  |
| 2     | ≤ 800 m     | every 8th tick       | 4                | coarser impostors                        |
| _n_   | ≤ 50 m · 4ⁿ | every 2 · 4ⁿ⁻¹ ticks | 64 / 4ⁿ          | bounded budget, coarsening outward       |
| outer | to ±61 AU   | on-change            |                  | static scenery                           |

- Halo 0 is the interactive bubble. Detail at the scale of a hair lives here. Each ring farther out reaches
  farther at a lower rate and a coarser resolution, to the edge of the frame.
- Halo 0 was 64 updates a second when the tick was 64. That isn't a whole number of ticks at 32, so halo 0 is
  now every tick, 32 a second. The outer halos keep their rates, each of which is a whole number of ticks.
- A player sees everyone in the island, however far away. Distance and load lower the detail and the rate, and nobody
  and nothing disappears for them. Whoever stands nowhere yet is sent nobody.
- Halo 0 is the vis-check: everyone within 50 meters, at the full rate and with their tracked parts. They stay in it to
  52 meters, and in halo 1 from 200 to 208 meters. The buffer prevents flicker. Peers on another overlay are
  included. See [overlays](overlays.md#the-rules).
- The host's answer must equal the reference oracle exactly. The gate plants misses that the check must catch.
- The check is judged at the authority's tick. A viewer an ocean away receives the same answer a quarter to a
  third of a second later. See [Seeing another person move](distance.md#seeing-another-person-move).
- An outer halo costs its budget, not its radius. The entity count of a shell grows with the cube of its
  radius, so the geometric IR aggregates each ring to a fixed representation count. A distant crowd becomes a
  handful of impostors, and a planet becomes one coarse body. See [the geometric IR](geometric_ir.md).
- The outermost rings reach the scale of a solar system, with periods longer than any session, so they read as
  static scenery.
- The worst case is [the party](build_and_party.md#the-party): a crowd packed into one halo 0, the densest
  this cost ever gets. The budget of each ring is sized for it, so distant onlookers see the party through the
  outer halos at their aggregated budget, not as one packet each.

### Everybody is shown

> Decided, not yet built. On `main` nothing beyond halo 0 is sent.

- Everybody and everything is shown, however far and however many. Nobody is hidden, dropped, or left out to save work.
- What falls with distance is the detail: fewer triangles, simpler motion, and news that comes more seldom. How wrong
  a far person may be before the viewer is told again grows with the distance.
- When a client can't keep up, it lowers the detail. It never takes people away.
- So the "nobody beyond 52 meters" of halo 0 is the border of full detail, and not of who is seen.
- Being seen comes before every other feature. See
  [the judge of who sees whom](where_the_work_stands.md#the-judge-of-who-sees-whom-and-its-film).

### What runs today

netphysd has three rings: halo 0, halo 1, and everything beyond in the last one, at 4 a second with no outer end. A
player stands at their root.

- The interval of a ring is that of cubes. A change of a person goes at once in every ring, and the ring says only who goes
  first. A person whose client can step them right isn't sent at all. See
  [when an avatar is sent](entity_packet.md#when-an-avatar-is-sent).
- A cube that moves is sent at the ring's rate. A cube at rest was sent where it came to rest, and is sent again after
  8 ticks, 16, and so on to 512, because a datagram may have been lost.
- When a link takes less than all of it, near goes before far, and people before cubes. What has waited longer than
  its share goes before that, so that everything comes more seldom and nothing stays away.
- Nothing is aggregated. Everybody in the island is a packet of their own, and the host looks at every pair of a viewer
  and a person. A very large crowd needs the budgets of the table and a grid of cells, and neither is built.
- The role doesn't have the rings yet.

### Prior art

- A splat add-on, an impostor guest, a remesh guest, and levels of detail for an avatar exist as prior art for
  the outer halos. None is in this tree. See
  [splats, impostors and level of detail](prior_art_engine.md#splats-impostors-and-level-of-detail).
- Lean models of interest management exist as prior art. See
  [the multiplayer fabric repositories](prior_art_servers.md#the-multiplayer-fabric-repositories).

- The rule "enter at 50 m, keep to 52 m" is written in five places. The visibility check stands for the
  contract. The copies in the reference game's tick lanes and view-scan kernel are the game's own.

## Why rings and not one radius

A single cutoff forces a choice between seeing your neighbors in detail and seeing the world at all. The rings
give both: full fidelity near, and reach at a bounded cost far. A falling rate alone can't pay for reach,
because a shell's entity count grows with the cube of its radius. Aggregating each ring to a fixed count does,
and that aggregation is the geometric IR evaluated again at the ring's resolution, not a new subsystem.

The vis-check is the correctness property of a social world, and the whole of the promise that nothing is
localized.

There's an argument for why the 2-meter band and dead reckoning make a quiet pair cost nothing. The band is
the certificate of a kinetic data structure: a pair that stays inside its band raises no event, so the cost for
each actor follows the events, not the population. It's a proof and a note, not running code. See
[the kinetic certificate](innovations_physics_and_scale.md#the-kinetic-certificate).

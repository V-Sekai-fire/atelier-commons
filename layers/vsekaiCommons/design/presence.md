# Presence

This page covers what every player sees: the halos and the visibility check. Read [world](world.md) first.

## What every player sees

Visibility is a set of concentric tile-halos: rings of Morton tiles around the viewer, graded by update rate
and by resolution. For the schedule, see `vis` in [`core.json`](core.json). A rate is a number of ticks, and
the tick is 32 a second. See [The rate](tick.md#the-rate).

| Halo  | Radius      | Sent                 | Updates a second | Representation                           |
| ----- | ----------- | -------------------- | ---------------- | ---------------------------------------- |
| 0     | ≤ 50 m      | every tick           | 32               | full per-entity fidelity (the vis-check) |
| 1     | ≤ 200 m     | every 2nd tick       | 16               | aggregated to a bounded impostor budget  |
| 2     | ≤ 800 m     | every 8th tick       | 4                | coarser impostors                        |
| _n_   | ≤ 50 m · 4ⁿ | every 2 · 4ⁿ⁻¹ ticks | 64 / 4ⁿ          | bounded budget, coarsening outward       |
| outer | to ±61 AU   | on-change            |                  | static scenery                           |

- Halo 0 was 64 updates a second when the tick was 64. That isn't a whole number of ticks at 32, so halo 0 is
  now every tick, 32 a second. The outer halos keep their rates, each of which is a whole number of ticks.
- Halo 0 is the vis-check. A player sees everyone within 50 meters at the full rate and nobody beyond 52
  meters. The 2-meter buffer prevents flicker. Peers on another overlay are included. See
  [overlays](overlays.md#the-rules).
- The host's answer must equal the reference oracle exactly. The gate plants misses that the check must catch.
- An outer halo costs its budget, not its radius. The entity count of a shell grows with the cube of its
  radius, so the geometric IR aggregates each ring to a fixed representation count.

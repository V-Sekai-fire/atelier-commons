# Presence

This page covers what every player sees: the halos and the visibility check. Read [world](world.md) first.

## What every player sees

Visibility is a set of concentric tile-halos: rings of Morton tiles around the viewer, graded by update rate
and by resolution. For the schedule, see `vis` in [`core.json`](core.json).

| Halo  | Radius      | Update rate | Representation                           |
| ----- | ----------- | ----------- | ---------------------------------------- |
| 0     | ≤ 50 m      | 64 Hz       | full per-entity fidelity (the vis-check) |
| 1     | ≤ 200 m     | 16 Hz       | aggregated to a bounded impostor budget  |
| 2     | ≤ 800 m     | 4 Hz        | coarser impostors                        |
| _n_   | ≤ 50 m · 4ⁿ | 64 / 4ⁿ Hz  | bounded budget, coarsening outward       |
| outer | to ±61 AU   | on-change   | static scenery                           |

- Halo 0 is the vis-check. A player sees everyone within 50 meters at the full rate and nobody beyond 52
  meters. The 2-meter buffer prevents flicker. Peers on an under-layer are included.
- The host's answer must equal the reference oracle exactly. The gate plants misses that the check must catch.
- An outer halo costs its budget, not its radius. The entity count of a shell grows with the cube of its
  radius, so the geometric IR aggregates each ring to a fixed representation count.

<!-- SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee -->
<!-- SPDX-License-Identifier: MIT -->
# Strand motion against a reference

What must hold before the shared solver (`src/physics/`) may move the hair, written before anything was measured:

- The closest camera is 0.14 m away with a 26 degree view. On a view 900 pixels tall a pixel is 0.072 mm there. In the normal view, about 0.45 m of the character fills the height, so a pixel is 0.5 mm.
- Position: every guide point is within one pixel of the reference in each view, at the worst point of the worst frame.
- Speed: the tip's largest speed is within 5% of the reference.
- Phase and settling: within one frame and two frames at 60 frames a second.
- Cost: a dense style, 480 guides, takes no longer to step than the present motion does.
- A bending or pull stiffness that is wrong by 20% must fail the position check.

`truth.mjs` is the reference. It must agree with the closed formulas for a cantilever and a pendulum, and halving its step must change nothing visible.

## Result, 2026-12-24

Nothing here moves the hair yet: the present motion in `dynamics.js` still ships unchanged. The shared solver, which moves one vertex at a time, is far too coarse for a strand. Moving a whole strand together (`runs.mjs`, a trial) is accurate enough for the normal view and far too slow.

Three strands of 24 points went through the three seconds of **Shake test** with equal pull, drag and load, nothing held but the root, and no contact. The table gives the distance from the reference at the worst point of the worst frame. A step is 1/120 s.

| Motion | Long, 320 mm | Short, 70 mm | Curled, 200 mm |
| --- | --- | --- | --- |
| Reference with its step doubled | 0.04 mm | 0.02 mm | 0.06 mm |
| Present motion | 16.5 mm | 48.1 mm | 47.4 mm |
| One vertex at a time, 10 sweeps | 13.1 mm | 71.7 mm | 91.5 mm |
| One vertex at a time, 160 sweeps, quarter steps | 0.22 mm | 1.70 mm | 0.31 mm |
| Whole strand, 2 sweeps, full steps | 2.05 mm | 1.47 mm | 3.39 mm |
| Whole strand, 2 sweeps, half steps | 0.82 mm | 0.40 mm | 1.16 mm |
| Whole strand, 1 sweep, quarter steps | 1.77 mm | 0.60 mm | 6.77 mm |
| Whole strand, 2 sweeps, quarter steps | 0.21 mm | 0.12 mm | 0.33 mm |
| Whole strand, 2 sweeps, eighth steps | 0.05 mm | 0.05 mm | 0.08 mm |

Four sweeps give what two do. Whole strands need a stiff spring for their length, 1e9 for a unit mass, which stretches them by less than 0.1%. With the solver's hard rows they were 2 to 85 mm off, because a hard row's penalty grows over many sweeps.

**The curl.** An earlier table had the curled strand 3.6 mm off even when solved whole. The bending term and the reference both turned the styled curve once a step, so the curve lagged by a step. Now they turn it in every sweep, with the force that belongs to that turn.

**Time**, for 480 strands in one process, taken in turns so that the load of the machine cancels:

| Motion | Against the present motion | A frame of two steps, at least |
| --- | --- | --- |
| Present motion | 1 | 8 ms |
| One vertex at a time, 10 sweeps | 43 | 407 ms |
| Whole strand, 2 sweeps, half steps | 22 | 185 ms |
| Whole strand, 2 sweeps, quarter steps | 42 | 405 ms |
| The last two as one flat loop | 5.5 and 11 | 50 and 103 ms |

The flat loop does the same arithmetic without terms, rows and calls, and moves a strand to within 0.014 mm of the trial. So about three quarters of the trial's time is overhead. The rest is still 3 to 6 times a frame of 16 ms.

**The present motion by measures that need no bending model.** In the shake, a single segment changes its length by up to 15% (long), 57% (short) and 18% (curled) with the root held over 40% of the strand, and a whole strand by up to 1.7%, 7.0% and 1.5%. It settles 0.18 to 0.21 s after the shake, the reference 0.14 to 0.25 s. On a round head, at most 0.4% of its points are below the skin, by at most 1.5 mm. With contact removed, 24% to 83% are.

Not measured: contact with the shared solver or the trial, wind, head turns, and a real character's styles.

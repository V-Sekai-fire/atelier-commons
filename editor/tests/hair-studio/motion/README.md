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

The shared solver does not pass, so the present motion in `dynamics.js` still ships unchanged. Three strands of 24 points went through the three seconds of **Shake test** with equal pull, drag and load. The table gives the distance from the reference at the worst point of the worst frame. A "step" is 1/120 s.

| Motion | Long, 320 mm | Short, 70 mm | Curled, 200 mm |
| --- | --- | --- | --- |
| Largest tip travel in the reference | 181.7 mm | 64.5 mm | 170.9 mm |
| Reference with its step doubled | 0.011 mm | 0.035 mm | 0.507 mm |
| Present motion | 16.5 mm | 48.1 mm | 47.4 mm |
| Shared solver, 10 sweeps a step | 13.1 mm | 71.8 mm | 97.2 mm |
| Shared solver, 160 sweeps a step | 2.7 mm | 62.9 mm | 15.9 mm |
| Shared solver, four steps in one, 160 sweeps each | 0.23 mm | 1.9 mm | 3.6 mm |
| Whole strand solved at once, one pass, four steps in one | 0.20 mm | 0.28 mm | 3.6 mm |

- **Sweeps.** The shared solver moves one vertex at a time. News of a bend travels a vertex or so in a sweep, and a strand is 22 free vertices long. Solving the 22 together reaches the same place in one pass.
- **Step.** Even a finished solve is 2 to 16 mm off at 1/120 s. The step has to be a quarter of that or less. The curled strand needs a smaller one still, and its reference is only good to half a millimetre.
- **The present motion** bends by distances over two and four points, not by angles, so part of its distance is a different material and not an error.
- **Cost.** On a loaded machine, 480 guides took 5 ms a step now (19 ms in one run of five), and 57 to 90 ms with four sweeps and 218 to 309 ms with ten in the shared solver. It had no contact to solve, and the present motion had none either.

Not in the comparison: contact with the head and body, wind, head turns, speed, phase and settling. Position alone already fails.

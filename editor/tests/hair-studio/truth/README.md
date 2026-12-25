<!-- SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee -->
<!-- SPDX-License-Identifier: MIT -->
# Ground truth for hair

## Mesh to strands

`locks.mjs` draws 94 closed tubes around centre lines given by a formula. The lines are the truth. `recovery()` measures how far every converted strand is from the nearest line, how much its direction differs there, and what share of the lines has a strand within 10 mm. The tubes are 11.5 mm by 4.2 mm in half width, so strands that fill a lock evenly sit some millimetres from its line.

Both solver versions converted the same mesh with the settings the editor uses. The first number is the median and the second is the 95th percentile.

| AnyHair revision | Grooming | Distance (mm) | Direction (degrees) | Lines covered |
| --- | --- | --- | --- | --- |
| `cd15edd8` (before) | Follow mesh | 5.54, 9.22 | 6.99, 58.9 | 99.1% |
| `3483fbb2` (1.4.0) | Follow mesh | 5.47, 9.26 | 6.97, 60.0 | 99.1% |
| `cd15edd8` (before) | Original flow | 5.60, 9.31 | 7.70, 61.7 | 99.1% |
| `3483fbb2` (1.4.0) | Original flow | 5.53, 9.36 | 7.75, 62.9 | 99.1% |

The two versions recover the locks equally well. About one sample in twenty points far from its lock in both, mostly at the roots and the closed ends. With 1.4.0 the strands are the same bytes with one worker and with eight.

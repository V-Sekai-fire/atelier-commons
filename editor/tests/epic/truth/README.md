<!-- SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee -->
<!-- SPDX-License-Identifier: MIT -->

# Recorded samples for the soft tissue

The soft-tissue solver is judged against `truth.txt`: the exact motion of ten
made-up scenes. It is never made again to pass a test. `read.mjs` refuses a
file whose SHA-256 has changed (`ae6c0ee6…`).

"Exact" means the exact answer of this model, not a real body. The file shows
whether the solver is right. It cannot show whether the model's shape,
stiffness or supports are.

The scenes, the motions and what a person can see are in
`../torso-scenes.mjs`. The torso is made up; no character data is in it.

## How it was made

`node tests/epic/truth/record.mjs <file>`, on Node.js v26.15.0. Two runs gave
the same bytes.

- It comes from `solve.mjs`: explicit steps of the exact forces, 6400 to a
  frame, with the walls held by projection. It shares no code with the solver
  under test.
- In the bounce and the softest bounce 400 steps already come within 0.003 mm
  of 1600. The violent scene is different: hard impacts magnify small
  differences. Below 3200 steps its answer wanders by up to 3.5 mm. From 3200
  to 12800 it stays within 0.31 mm, a tenth of what the solver is allowed there.
- Without the walls, the solver under test comes within 0.10 mm of the same
  motion when its own steps are made very short. The two solve one model.
- `equilibrium.mjs` finds a resting shape by Newton's method instead.

## What fails

`chest-violent` is 7.8 mm off, and 3.4 mm is allowed. Tissue that hardly
compresses rings in and out within a millisecond. The solver's steps are about
that long, so it damps the ringing instead of following it, and impacts on the
walls magnify the rest. With four times the chest's present drag the same scene
is 1.3 mm off. The limit stays, and the check fails until the solver is better.

## Why it was recorded again

An earlier recording belonged to another model. These changes made it wrong:

- The sculpt is the shape under gravity, so standing upright shows the sculpt
  itself. Before, gravity pulled it down a second time.
- Left and right meet at the middle of the body. Before, vertices pushed on
  each other, and a large chest had two resting shapes.
- Skin that stiffens as it stretches replaced a limit of 33 mm.
- Each piece of tissue keeps its own volume, within 1%. Before, one row held
  the volume of the whole cage.
- The drag of the chest was fitted to the published travel in a run.

## One piece, one owner

A piece is one cage. It needs the motion of its joint and its own state, and
nothing of another piece, so pieces can be solved in any order and anywhere.
The tests play four pieces together, alone, in any order and handed from owner
to owner, and compare the bits.

The same cut would serve recruited roles on a server: one role owns a piece and
its state goes with it. The flesh is only looks, and a shape that comes a frame
late is further off than the solver's own error, so each viewer's machine
solves what it shows as long as it can.

## Format

Plain text, in whole micrometres. For each scene: a line with its name and
number of frames, then a line for each frame at 60 Hz. A line holds x, y and z
of the 18 free vertices of each cage, relative to the rigid torso.

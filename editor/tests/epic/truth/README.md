<!-- SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee -->
<!-- SPDX-License-Identifier: MIT -->

# Recorded samples for the soft tissue

The soft-tissue solver is judged against these files. They are made once and
never made again to pass a test. `read.mjs` refuses a file whose SHA-256 has
changed.

| File | Holds | SHA-256 |
| --- | --- | --- |
| `truth.txt` | The converged motion of the eight `scenes` | `0023b03c…` |
| `later.txt` | The same for the two scenes in `later` | `ebb2ffa5…` |
| `before.txt` | The motion of the solver before AVBD, three scenes | `95804789…` |

"Truth" and "converged" mean the exact answer of this model, not a real body.
These files show whether the solver is right. They cannot show whether the
model's shape, stiffness or supports are.

The scenes, the motions and what a person can see are in
`../torso-scenes.mjs`. The torso is made up; no character data is in it.

## How they were made

`node tests/epic/truth/record.mjs`, at the commit that adds these files. Two
runs on Node.js v26.15.0 gave the same bytes.

- The truth comes from `solve.mjs`: explicit steps of the exact elastic,
  support and tether forces, 1600 to a frame, with volume and contacts held by
  projection. It shares no code with the solver under test. Between 800 and
  1600 steps the worst vertex moves by 0.012 mm in the softest bounce, 0.009 mm
  in the violent one and under 0.005 mm elsewhere.
- The solver under test, a different method, comes to the same motion as its own
  steps shrink. At 2880 steps a second it is 0.02 to 0.19 mm from the record in
  the six ordinary scenes and still closing in. In the softest bounce and the
  violent one, hard impacts magnify small differences: the record is confirmed
  there only to about 0.6 mm in the frames checked.
- `equilibrium.mjs` finds the resting shape by Newton's method instead. The two
  agree within 0.00001 mm.
- `before.txt` plays `soft-body.js` and `tissue.js` of commit `43dac2eb`. It
  says what the motion used to look like, not what is right.

## Corrections

- Before the first commit, both truth files were recorded a second time. In the
  first recording the softest hips came to rest in a crumpled shape: a few
  vertices start inside a limit, and pushing them out within one tiny step gave
  them a speed of metres a second. The shape held 0.74 J more energy than the one
  found with larger steps. `solve.mjs` now moves out of the limits before it
  starts, and `record.mjs` refuses a resting shape that depends on the size of
  the steps. The other nine scenes moved by less than 0.000001 mm.

## Format

Plain text, in whole micrometres. For each scene: a line with its name and number
of frames, a line with the settled shape, then a line for each frame at 60 Hz. A
line holds x, y and z of the 18 free vertices of each cage, relative to the rigid
torso.

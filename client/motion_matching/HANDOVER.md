# Handover: hips and legs from motion matching

Parked on 2026-12-24, on the branch `legs-from-motion-matching`. Not pushed, not merged. `README.md` has how it works.

## What has been run

This state, in the engine on Windows, headless, with the older `VRM_mire.vrm`, on a PC in use:

| test | result |
|---|---|
| `same_steps_test.gd` | pass: six viewers see the same 126 plants and lifts; the one whose clock is off is caught |
| `legs_test.gd` at 144, 90, 72 | pass: slide 0.0 mm, sole on the floor, mesh within 3.1 mm, knees, head and bones within limits |
| its controls planting, floor, swapped, stretch | each fails, as it must |
| `same_controller_test.gd` | pass, 6 of 6 cases; the shuffled control was not run again |
| `people_walk_test.gd`, eight people near | **fail**: 0.32 ms median, 1.01 ms at 95 in 100, limit 0.50 |
| the same, middle and far | pass: 0.42 and 0.34 ms at 95 in 100 |

What changed since ca76341d (figures from `legs_rate_test.cpp`, a plain avatar of 1.6 m, no engine):

- The standing clip runs by the world's moment, the same for all. Before, whoever came into view less than 0.6 s before a person began to walk saw the other
  foot go first.
- A hand that nobody tracks swings by the drawn feet, ahead with the other side's foot. No clip, and nothing kept from
  one frame to the next. It is off its way by at most 1.7 cm in a step; the limit is 2 cm.
- The clips' arms are out of the clip file again.
- A loop ends where its pose comes again. Before, one frame was played twice, a hop of 1 to 3 cm. The jump of 11 to 32 cm
  that was blamed on the seam of `jog` is not there, and came most likely from a
  clamp on the clip's hands as the person slowed; that is gone with them.
- The pelvis no longer comes down to a leg that is too short; the heel goes up instead. With a trunk that keeps its length,
  millimetres down threw the pelvis centimetres back and forth: 1.3 cm in a step at 95 in 100, now 0.2 cm.

`legs_rate_test` ends in **FAIL**, so the gate `client_legs` would fail. All its seven viewers hold every limit. The eighth, whose
clock is off on purpose, is caught, but has both feet up in 1.06 of 100 frames while standing or stopping, and the limit is 1.0.

## The easings stay

The rule against inertialization and cross-fades between clips was withdrawn by the project's owner on 25 December 2026. The
three easings stay as they are: a foot in the air goes to where the new clip has it in 0.22 s, the pelvis' place under the
neck settles with 0.07 s, and between matched and plain steps the pelvis is eased over 0.3 s. Blending between clips is
allowed where it gives a better result; nothing asks for it today.

How far each is off the way it had, within three steps after another clip begins (cm: median, 95 in 100, most; 218 changes):

| | a foot in the air | the pelvis |
|---|---|---|
| as it is | 1.3, 5.8, 10.5 | 0.1, 0.6, 1.4 |
| without the foot's 0.22 s | 1.3, 7.5, 42.3 | 0.1, 0.6, 1.4 |
| without the pelvis' 0.07 s | 1.2, 6.2, 10.5 | 0.1, 2.7, 5.8 |
| without the pelvis' 0.3 s | not measured | not measured |

Why the hands do not come from the clip (a hand off its way at a change of clip, with no lag):

| the matcher's choice | median | 95 in 100 | most | changes a minute |
|---|---|---|---|---|
| as it is | 11.4 cm | 29.0 cm | 34.6 cm | 61 |
| wrists count 1/8 of a foot | 10.7 cm | 26.7 cm | 34.1 cm | 57 |
| wrists count 1/4 of a foot | 10.2 cm | 27.3 cm | 34.1 cm | 56 |
| wrists count as much as a foot | 8.6 cm | 32.2 cm | 34.1 cm | 44 |

## Next steps

1. Look at the hands' swing on Mire. Nobody has seen it.
2. Measure the row that is missing above, and the cost on a quiet PC, with the levels near, middle and far.
3. When somebody begins to walk or steps aside the pelvis jumps by up to 2.7 cm in a step.
4. Run the whole gate `client_legs`, build from the repository's flake, and load the Linux library in an engine.
5. In a run an ankle goes up to 19 cm in one drawn frame. Find out whether that is a pop.
6. Test Mire's newer file and Maro. A film from the side, and the crouch from near by.
7. Bring it together with `people-on-the-tick` (90219034): `avatar.gd` and `peer_bodies.gd` conflict.

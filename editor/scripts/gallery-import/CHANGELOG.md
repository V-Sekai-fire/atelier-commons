<!-- SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee -->
<!-- SPDX-License-Identifier: MIT -->
# Gallery import: what was tried, and what it measured

The aim is an error nobody notices. Each bar below is written before the run that uses it. A bar that moves
afterwards is recorded as moved.

## The bars

| Lane | An entry is `ready` only when |
| --- | --- |
| Pose | every major joint (shoulders, elbows, wrists, hips, knees, ankles), in every picture that shows it, is within 2% of the figure's height of where the picture has it, after the fitted body is projected through that picture's camera; the worst joint decides, not the mean |
| Pose, by eye | beside its reference it reads as the same pose |

An entry that matches its reference can still look wrong on a person. So it must also pass these, and they come
first: where the reference and a believable person disagree, the person wins and the difference is recorded.

| Believable | Measured as |
| --- | --- |
| It is held up | at least one foot, knee, hip or hand touches the floor, nothing goes below it, and the centre of mass is over the touching points, unless the reference itself leans on something |
| It does not bend where people do not | elbows and knees fold one way; every other joint stays inside its range of motion |
| It does not pass through itself | no hand or arm enters the trunk, head or legs by more than the flesh would give |
| Hands and head are calm | fingers curl a little when the picture does not show them; the head is level unless the picture turns it |
| A face stays on one level of stylisation | no slider at its end stop; the same skin, eye and hair treatment as every other Atelier face; proportions nearer to neutral when the fit is unsure |
| Cloth is quiet | no spikes, no gap between cloth and body that a hem does not explain, no part floating free |

Where the reading is unsure the entry takes the calmer value, not the more detailed one. If it still looks half right,
it is `blank`.

2% is about 3 cm on a person, under half the width of a forearm. It is a choice made here, not a measured
threshold of perception. An entry over its bar is worked on again, and is `blank` until it passes.

## Pose, iteration 1: finding the figure

One picture is one trial. Poses numbered 10 to 19 of all four lines, 194 pictures, MediaPipe Pose (`pose.task`).

| Picture given to the model | A figure found |
| --- | --- |
| the line drawing | 6 |
| its depth map | 127 |
| skin-toned figure, shaded from the depth map, lines kept, read at 4 rotations | 189 |

Kept: the third. Not measured here: how right each reading is.

All 1,439 pictures: 1,349 read. Every one of the 288 poses is read in at least one of its five pictures.

## Pose, iteration 2: one figure from five unknown cameras

`fuse-views.mjs` finds the points and the cameras together. Mean disagreement between the pictures and the common
figure, 30 single-figure poses: 0.05 to 0.16 of the figure's radius. That is before the body is fitted, so it says nothing
about the bar yet. Six poses looked at beside their references: all recognisable, **none passes by eye**.

What is wrong, in the order it will be worked on:

1. the front camera is taken as level, and it is not: seated figures tilt and float;
2. heads tip up by a constant amount;
3. upper-body pictures show no legs, and the model invents them;
4. the readings scatter by 2 to 3% themselves. The drawings mark each joint with a circle, which can be measured.

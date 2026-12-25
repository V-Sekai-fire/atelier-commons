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

A pose may be moved away from its reading to a believable one, where a viewer would not notice the move
(operator, 2026-12-25). Such a pose is `fit: ground`, and the importer's report gives how far it was moved.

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

Measured on all 233 single-figure poses after levelling (up is the direction square to every camera's right-hand
axis), a neutral head taken from the median, and no invented legs:

| Line | Poses | Worst joint, median | Mean joint, median | Under the 2% bar |
| --- | --- | --- | --- | --- |
| full body, general | 73 | 13.6% | 3.4% | 0 |
| full body, 18+ | 80 | 11.7% | 3.3% | 0 |
| upper body | 80 | 4.6% | 2.1% | 4 |

This measure also counts the difference in proportions: the mannequin's limbs are longer than the Atelier body's.

## Pose, iteration 3: perspective

Six camera distances, 13 poses a line at most. Disagreement on the general full-body line fell from 0.103 to 0.091 of the
radius at a distance of 8 radii; the other two lines moved by less than 0.002. Kept at 8. It is not the main error.

## Pose, iterations 4 to 9

The bar for a joint is moved, and this is the record of it: the error is now measured on the fitted pose drawn with the
reference's own bone lengths, because the first measure mixed in the two bodies' proportions. A second bar is
added, the outline: how far the edge of a posed body lies from the edge of the drawn figure.

| Try | Sample | Result | Kept |
| --- | --- | --- | --- |
| 4. Move each landmark onto the joint circle drawn near it | 24 poses | worst joint 14.6% with, 13.7% without | no |
| 5. Rest the figure on the floor by the kind of pose (seat, knees, feet, back) | 24 poses | by eye most standing, kneeling, squatting and bending poses now read as the drawn pose; the joint error rises, as a deliberate move must | yes |
| 6. Start the fusion from every picture in turn; drop upside-down readings | 24 poses | worst joint before settling 13.7% to 7.2%; disagreement 0.103 to 0.073 | yes |
| 7. Pose the open Momentum Human Rig until its silhouette covers all pictures | 16 poses | outline misses by 0.94% of height on average | yes |
| 8. Prefer the pose that is easier to hold; try each solution with near and far exchanged | 16 poses | 3 of 16 changed, all to a lower effort and a smaller outline miss | yes |
| 9. Give each limb a natural turn, and limit the twist about its bone | 16 poses | twists over 110 degrees: 20 to 4 | yes |
| 10. Ask the depth map which joint is nearer | 16 poses | outline and joint error tie; one lying figure that floated now lies flat | yes |

The effort is a simple rule on segment weights and lever arms. It has not been checked against a muscle model yet.

All 233 single-figure poses, before hands: the outline misses by 0.92% (general full body) and 0.89% (18+ full body) of
height, median. The worst edge is under 4% on 93 of these 153.

## Hands

48 hands of 24 upper-body poses. Read as skin on skin: 8. With everything behind the hand painted as dark cloth, found
by the depth map: 20. Hands that are not read take the editor's relaxed curl; hands that carry weight lie flat.

## Clothing, iteration 1: the term table

2,824 outfits. 1,195 have their main pieces and can be worn, 36 of them with nothing missing or approximate. The rest are
blank. Seen on the body, 3 of 6 sampled outfits: two right, one with a sheer lace top for a plain blouse and a skirt in
the preset's own green. Both rules are corrected. What is missing, by how many outfits need it: socks 398, sandals 383, heels 320, cardigan 271, jacket 251, camisole
231, long coat 215, flat shoes 202, one-piece swimwear and bodysuits 197, hats 195, scarves 187, trousers 184. This is the
order in which parts are to be built.

Left out of the 18+ set: 19 characters whose card describes them as childlike, and 4 school swimsuits. The 19 outfits
are kept, without the person, and the 19 characters are in the general set, without the outfit. Four college team and club swimsuits of our own design take the places of the school ones. Nothing else is left out, and no name is shortened.

## Clothing, iteration 2: socks

The stocking garment in an opaque rib, with its top edge released, makes knee, over-knee and thigh lengths; looked at on
the body at five heights. No new geometry. Ankle socks are shorter than it can go, so plain "socks" are approximate.

## Poses that ship, iteration 11

Upper-body poses must also have every joint within 6% and stand upright: by eye the outline alone passed poses whose
arms were wrong. Ready: 50 of 98 general entries and 67 of 245 gated ones. Blank: 110 pair entries, not solved, and 116
single poses over a bar.

## Faces, iteration 1

The editor's own face fit on the front head of each sheet, about 15 a minute on five pages. Many sliders end at the
solver's limit in the same direction on different cards, which is the drawing style and not the person. The median over
all cards is taken out, the rest is kept at 0.6 of its strength and within 38 of 100. Likeness has not been judged yet.

## Labs (operator, 2026-12-25): anything with a noticeable error is greyed out and kept apart

The measures let visibly wrong work through, so they now only choose what is worth looking at. An entry is finished
when somebody has looked at it beside its reference and found nothing wrong. Finished entries and Labs entries are in
separate packs, and the build refuses a pack that mixes them.

| Looked at | Passed | Why the rest failed |
| --- | --- | --- |
| 117 poses that were inside every bar | 5 | hands that do not touch what they should, tiptoes, a lean, raised feet |
| 10 of the 38 outfits with every piece named | 0 | the words match and the cut does not; a jacket is poked through by the knit under it |
| 8 characters | 0 | no likeness to the card, and no hair |

The other 28 outfits use the same few garments and were not looked at. They are in Labs. The face job was stopped at 770
of 986 cards, since more of the same would not add likeness.

The attempts themselves, with the reason each one is in Labs, are in the private release `library-labs-2026-12-25`.

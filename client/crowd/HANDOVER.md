# The crowd, parked on 2026-12-24

Branch `crowd-in-the-sandbox`, not pushed. The older branch `crowd-in-the-client` has a wrong shade row: do not land it.
Nothing here has ever been drawn by a graphics card in the client. All that passed is headless.

`316ebd88` merges `90219034` of `people-on-the-tick`; `e6a03bc6` is the last commit without it.

## What ran

| Check | `16d71f96` | `e6a03bc6` | `316ebd88` |
| --- | --- | --- | --- |
| `crowd_people_test`, 2,000 people, 3 controls | pass | pass | pass |
| `peer_bodies_test`, 4 controls | pass | not run | pass |
| `people_far_test`, `every`, `for_ever` and the control `hidden` | pass | not run | **not run** |

The baked and outline tests passed with their controls for Mire (`mire_springs_2.vrm`, sha256 `1ee0cc23…`, 5.0 MB baked,
48,044 / 18,220 / 10,916 / 7,668 / 2,390 / 549 triangles). That was a bake by script, not the flake's.
It is a trial only: when she sits, the front of that file's skirt stands up and leaves her uncovered. Do not ship it.

## Timings

`peer_bodies.draw()` for 2,000 people, headless, idle priority, two processors. The computer was 65% busy just before the
first column's run and was not measured for the others.

| ms: median / 95% / most | `16d71f96` | `e6a03bc6` | `316ebd88` |
| --- | --- | --- | --- |
| nobody near | 9.44 / 12.00 / 12.98 | 0.45 / 0.66 / 1.56 | 0.28 / 0.67 / 1.97 |
| walkers from 6 m on | 10.53 / 13.53 / 18.58 | 1.85 / 3.47 / 4.93 | 1.67 / 3.56 / 5.52 |
| `player_feed.advance()`, median | 4.47 | 4.19 to 4.47 | 0.01 |

`16d71f96` was slow because everybody who arrived got a `Body`, four in a frame. Only those near or with a tracked head get
one now, one in a frame.

Open:

- The longest frame, with all 2,000 arriving at once, is 34 to 36 ms.
- A packet received costs 62 to 66 µs in `player_feed.gd`, outside `draw()`. Up to 94 came in one frame, which would be
  about 6 ms: calculated, not measured.
- With whole avatars near, `draw()` is over the 1.0 ms limit. How much of that is the crowd's and how much the avatars' is
  not separated.
- Many tracked heads in one tick are not timed.
- Graphics card time: nothing measured.

## Limits, written before measuring

At most 1.0 ms of the main thread and 2.0 ms of the graphics card for two eyes of 2064x2208 at 4x MSAA on an RTX 4090;
frames under 6.94 ms at 95%; nobody missing in any frame; a foot slides at most 20 mm a step; the carrying foot at most
10 mm over or in the floor; half of the outline moves at most 1 pixel at a level change; the same person's colour within
0.05. To be costed with 700 and 1,400 in sight of 2,000, and 1,000 for one eye against two, with one kind and with two.

## Not run at all

Every shader of the crowd, of `far_people.gd` and the dye in MToon on a card; foot slide and height; level changes;
near pictures; everybody in the picture; `crowd_same_person_test`; costs; the film; the replay check of `vis-film`;
`.#client-crowd-kinds` to its end.

## Next, in order

1. `people_far_test` on `316ebd88`: `--only=every`, `for_ever`, `hidden`. Without `--only` an older version passes with no case
   run, so look for the case line.
2. Wait for the new Mire, whose skirt takes 0.6 of the thighs' movement; it is not built yet and gets a new sha256. Run the
   baked and outline tests on it again.
3. Bring the branch into `client-together`, after avbd-in-godot and the legs. Give `nix/crowd_kinds.nix` its `avatars` from
   `mireSprings`, build `.#client-crowd-kinds` once and once with `--rebuild`, and lay the file in `crowd/` beside the client.
   No package does that yet; without the file people are drawn in the old way.
4. The new correction rule (at most 7.2 m/s, `person_drawing.gd` of people-mailbox) in `step_person()` of `crowd_step.glsl`, held
   to `player_vectors.json`.
5. On a free graphics card: feet, level changes, near pictures, everybody, then the costs. Two eyes are one `XRCamera3D` with
   `MobileVRInterface` and `tests/two_eyes.cfg` as `override.cfg`; never commit that file, never start OpenXR.
6. `crowd_same_person_test`. Only when it passes, `person_looks.gd` `tinted` goes to true. No height by player number.
7. The open timings above, the crowd's tests in `client_checks.sh`, `nearest()`, the README, the film.
8. Maro as the second kind when her VRM exists.

This file goes when the crowd lands.

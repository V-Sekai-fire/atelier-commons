# Does every step work? A test of Gall's law on the client

24 December 2026. Not a published page.

The rule this tree is built by: a system that works grows from a simpler system that worked, so every landing on
`main` should leave the whole thing startable from one command, with everything landed before it still working.
Until now each landing was checked only on its own head, by whoever made it. This is the claim tested: from
nothing, at every landing in order, and at every commit of the three largest landings. It expected to find
breaks, and found some.

## 1. The simplest whole thing, from nothing

**One command did not exist. It does now:** `client\desk\walking_skeleton.ps1`. Before it there were two commands
and three environment variables (`live_desk_start.sh` in WSL, then `client_checks.sh --live` with `GODOT`,
`GOLDEN`, `AVATAR`), or `headset_session.ps1`, whose flat mode is a control and not a session.

From a fresh clone of the head (sparse, with the machine's own line-end conversion on), with the desk stopped,
the one command started the cluster, the authority, the seeded zone and the bot, opened the project once, and ran
two scripted participants: the first saw the bot's cube move every second, grabbed a cube (acknowledged in 21 ms)
and carried it; the second saw the bot's cube and the first one's carried cube move. `WALKING_SKELETON_PASS`, 38
seconds.

What it needed that is not in the tree. Each is a finding: the simple system can be started only by someone who
has these.

| Needed | Where it comes from | In the tree? |
| --- | --- | --- |
| The engine the scripts choose | A custom build that exists only as a file on one desk (`Desktop\artemis-test\engine\transparency-capsules-2`) | No. No source is pinned for it. The release engine, which the scripts fall back to, is pinned in the flake |
| The desk's binaries | Store paths of 22 December, named in `~/.config/atelier-live-desk.env` | The file is outside the tree. Without it the flake builds them: of the six, `seed` and `netphysd` as `main` has them today are not built on this desk, so the authority `main` describes has not been run with this client |
| WSL with systemd user units and nix | The machine | No; the README says so |
| The first open of the project | `godot --headless --path . --import` | The README did not say it. Without it nothing that names a class of the VRM add-on loads, the client itself among them ("Could not find type VRMSpringBone") |
| Desk scripts bash will run | A clone inside WSL | A Windows checkout gave them CR LF line ends and bash refused them. `client/.gitattributes` now keeps them LF |
| The golden vectors of the wire | A directory fetched by hand, named in `GOLDEN` | No. The upstream tests are skipped without it; the one command does not need it |
| The default avatar, the two VRM 1.0 samples | `tools/fetch_mire_avatar.gd`, `tools/fetch_vrm1_samples.gd`, by commit and hash | The tools are; the files rightly are not. The one command does not need them |

Fixed at the head because of this: the one command, the line ends, and the first open (the one command does
it). Not fixed: the engine has no pinned source, and the desk runs binaries older than the tree.

## 2. Every landing, in order

At the last commit of each landing: a clean export, that commit's own `client_checks.sh --live` (for the first,
which had none, its play-through and upstream tests), on the engine that commit's scripts choose, against the
live desk as it is now, with Mire as the avatar where the commit takes one.

| # | Landing | Last commit | Engine | Check lines | Verdict today |
| --- | --- | --- | --- | --- | --- |
| 1 | The walking skeleton | `09288471` | release | play-through, upstream | pass |
| 2 | Pose sources and joint display | `776b1f5c` | release | 8 | **fail**: 2 of 8 |
| 3 | Pointing | `d450b87b` | release | 9 | pass |
| 4 | The script lasso removed | `78624ac1` | release | 9 | pass |
| 5 | The avatar, Mire, springs at load | `ef3f6f47` | custom | 11 | pass |
| 6 | Head hiding | `376f3d2d` | custom | 12 | pass |
| 7 | Dead reckoning | `b2b896f3` | custom | 14 | pass |
| 8 | Grab follows the hand, the buffer, place, party, Like, featuring | `52cdff19` | custom | 21 | pass |
| 9 | Fast prediction, rendered head, arm calibration, capsule page | `36be8fc8` | custom | 22 | pass |
| 10 | The capsule collider and the held cube | `dc166d97` | custom | 25 | pass |
| 11 | The rule for VRM | `0fb21289` | custom | 26 | pass |
| 12 | VRM 1.0 whole | `545acfab` | custom | 26 | pass |
| 13 | VRM 1.0 in the suite | `ef4aa0e7` | custom | 25 and one skip | pass |

Every landing started. Twelve of thirteen pass their own checks today.

**Landing 2 fails today**, on two lines, both mended by later landings:

- `person_session`, case "hand reaching far": it judged how far the authority carries a cube toward a far hand,
  which is not steady. Landing 3 (`8b2d82d1`) made that case recorded and not judged.
- `visibility_walk`: it waited a fixed 240 s for cubes that had not arrived and gave no verdict on the halo.
  Landing 5 (`84db970e`) made the walk wait for arrival and told a stall from a drop.

So landing 2 was not a step that works by today's desk; it worked on the day, on a faster authority.

**Is everything an earlier landing's check covered still covered, and passing?** By name, yes: no check line was
ever removed. One was renamed (`vrm_tapered_capsule` to `tapered_capsule`, landing 11, `673d9222`, when the
collider left the add-on). But names are not the whole of it. These changes made a check ask for less, or for
something else, and each is said here:

| Change | Commit | Why |
| --- | --- | --- |
| "Hand reaching far" recorded, no longer judged | `8b2d82d1` | The authority's pace toward a far hand is not steady; cause never found |
| The person and visibility sessions run with no avatar worn | `445253a5` | The first case was flaky while the avatar loaded. Since then no live check has a tracked person wearing an avatar, until the flat check's window run of this week |
| The arms check turns the carrying over of hands off | `53b4ca60` | It checks the solve; the carrying over has a check of its own, with no avatar in it |
| The drawing oracle turns the blended correction off | `45a6e312` | It is an oracle of the pose; the blend has its own check |
| A placement is "seen" within 0.02 m, was 0.01 m | `ca7c5722`, `dc166d97` | The cube settles onto the floor after it is recorded |
| The unheard placement's silence is 0.3 s, was 0.6 s, was 1.5 s | `dc166d97` and before | The authority ends a hold after one second and refuses the release. A defect of the authority; the check was shortened to stay inside it |
| The collider check asked for 30 mm outward, not out | `c7380e30` | Believed to be the file's colliders; that was wrong. Restored to "out", read from the springs' own state, in `d65b0127` |
| The avatar check watches a spring with no centre, and waits six seconds | `d434c78f`, `c7380e30` | A spring with a centre rightly stays still; a long spring settles slowly |
| The head check follows the file's first person marks | `c7380e30` | A file that marks a mesh for both views means it |
| The visibility walk waits out a stall across a step's end | `f6a3925a` | It read such a stall as a drop and failed one run in some |

And these were never in the gated suite, so no landing has been held to them: the smoothness measurement (it
fails honestly under load), the grab recovery measurement, the session through OpenXR (stand-in or headset), and
the rendered head check until landing 13 (now behind `RENDERED=1`). The VRM 1.0 checks of landing 13 run only
with `VRM1=` named; without it the suite passes with one line saying they were skipped.

## 3. Commits inside a landing

The fast checks, with no live desk, at every commit of the three largest landings: 40 commits, each on a clean
export, on the engine that commit chooses.

| Landing | Commits | Do not pass their own checks |
| --- | --- | --- |
| The avatar (5) | 14 | 2, with a caveat |
| The capsule collider and held cube (10) | 12 | 0 |
| The rule for VRM (11) | 14 | 2 |

**4 of 40.**

- `06ec3a63` and `2ebcab35`, two of the four reverts that took the extension out: the tapered collider's check
  no longer parsed and the avatar check failed, until `673d9222` put the collider back as the client's own. The
  withdrawal was cut as four reverts and a rebuild, and the tree was broken between them. The other two reverts
  pass, because nothing in the fast checks read or wrote the extension through a file.
- `db567947` and `c4a11608` (no sample avatar in the tree): the avatar check fails when given Mire, who at those
  commits had no springs yet. With what those commits had by default, no avatar, the check is skipped. So they
  fail only with a substitute they did not have; counted, and marked.
- From `7e339e7c` to `c4a11608` the avatar check cannot be run as it was at all: the sample model it used was
  taken out of every commit by a later ruling. Those commits pass today because the check has nothing to load.

The remedy is how commits are cut, not a rewrite: a withdrawal that needs a replacement lands as one commit, or
the replacement first.

## 4. What grew from what

| Ability now | The simpler working thing it grew from | First passed |
| --- | --- | --- |
| Seeing the authority's cubes, grabbing with a pointer | Brought in whole from the page's client | 1 |
| A person's body: three held cubes | A held cube | 1 (in OpenXR only); 2 with no OpenXR |
| Pose sources: file, generator, desktop | The one OpenXR source | 2 |
| Joint display | None: it arrived whole | 2 |
| Pointing with a hand | The pointer's pick under the mouse | 3 |
| Nearest-target cone pick | It came after the lasso it is simpler than | 4; the lasso was 3 |
| The avatar on the person | The three-cube body | 5 |
| Arms that reach the hands | The avatar with arms at rest | 5 |
| Springs on Mire | The avatar with none | 5 |
| The wearer's head hidden | The whole avatar | 6 |
| Others drawn smoothly | Poses as received, then a fixed buffer | 1; dead reckoning 7; the followed delay 8; the blend 9 |
| A grab that follows the hand, shown pending | A hold drawn at the hand | 8, from 1 |
| Placing | Letting go | 8, from 1 |
| The party's schedule and beacon | A local preview only. No authoritative party exists | 8 |
| The Like | A local count only. No authority keeps one | 8 |
| What the party features | None: the whole rule arrived at once, the simpler "top of the list" only as its control | 8 |
| The fast prediction path | The wide path | 9, from 7 |
| The rendered head check | The count of triangles | 9, from 6 |
| Arm calibration | None as a landing: the length from stature is its first step, inside it | 9 |
| Tapered colliders on the wearer | The add-on's capsule; then a file extension, since withdrawn | 10, 11 |
| A held cube in the avatar's hand | The carrying over of hands | 10, from 9 |
| VRM 1.0 taken in | VRM 0.x taken in | 11 and 12, from 5 |
| A flat person end to end | The desktop source; the play-through | This week, from 2 |
| One command from nothing | The desk script and the checks script | This week |

Arrived whole, with no simpler working predecessor: the joint display, featuring, arm calibration. Came in the
wrong order: the lasso before the cone pick. Designed on a page only, with nothing working on `main`: a peer's
avatar (a peer is three cubes), an authoritative party, an authoritative Like, a build command, prediction of
one's own walking.

## What to change in how work lands

1. **Run the one command, and the whole suite, on a clean export before a landing, on both engines, and say so
   or say it was not done.** Twice this week a landing went in without a whole-suite pass on its head.
2. **Run the earlier landings' checks too, not only the new ones.** They are in the suite, so this is the same
   run; the point is that a landing may not weaken an earlier check without a line that says so. The table
   above is that line for the past.
3. **Cut a withdrawal as one working step.** Four reverts and a rebuild left two commits broken.
4. **Give the engine a pinned source.** The whole client is checked on a file that exists on one desk.
5. **Build the desk from the tree at each landing, or say which binaries it ran.** The authority in `main` and
   the authority this client was checked against are not the same build.
6. **Put what a person does behind `--live` by default**: the flat check is there now; a tracked person wearing
   an avatar should be, and the VRM 1.0 and rendered checks should not need two extra variables to run.
7. **Land the simple thing first.** Where an ability arrived whole, its simpler form was only ever a control
   inside its check. Land that form as the step, and the rest as the next.

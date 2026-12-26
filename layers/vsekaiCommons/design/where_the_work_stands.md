# Where the work stands

This page covers the work that was begun in December 2026 and isn't on `main`: what each piece does for a
player, what is proved, what has never been run, what is known to be wrong, what was decided, and what comes
next. Read [the plan](CORE.md#the-plan) first.

It's written for somebody who takes the work up without having seen it. It was written on December 25, 2026,
from the handovers on the branches.

- **Nothing on this page is finished.** Each piece is parked on a branch of its own. No date is promised for any
  of it.
- **Proved** means that a check ran, passed, and had a planted fault that it caught. The text says when a
  control wasn't run, and when the check was a model, or had no window and no graphics card.
- A branch marked "handover" has a file that says more than this page. Each branch is at the end, under [the
  branches](#the-branches).
- The rules that were decided are on the pages they belong to. The questions that only the project's owner can
  answer are under [open questions](#open-questions-for-the-projects-owner).

## The pieces at a glance

| Piece | For a player | State |
| --- | --- | --- |
| [The build loop](#the-build-loop) | You make a thing, others see it, and build on it | It goes around on a live server. No second person has tried it |
| [People in the right place](#people-in-the-right-place) | You see people, and not three cubes | Checked without a window. One of its checks is red |
| [Timelines and mailboxes](#timelines-and-mailboxes) | People stand where they really are on a bad link too | Proved in models. No server has been built with it |
| [Carried cubes](#carried-cubes) | A cube stays in the hand of someone who walks | Its proof passes. No server has been built with it |
| [Faster cube physics](#faster-cube-physics) | Many cubes move at full speed | The translated guest differs from the interpreter |
| [The recruited role](#the-recruited-role) | The world goes on when a server dies | It links, and its basic run fails |
| [The crowd](#the-crowd) | Two thousand people in one place | Checked without a graphics card |
| [Legs](#legs) | People walk without sliding | Its checks pass, but for one limit of time and one of a control |
| [Live muscles](#live-muscles) | You can look at the muscles of a walk | The solver is gated. It hasn't been drawn in the engine |
| [Mire and Maro](#mire-and-maro) | Two characters to wear | Mire's new file must not ship. Maro isn't finished |
| [Hair shapes in the editor](#hair-shapes-in-the-editor) | Hair to start from, with no model of your own | Its tests pass. Nobody has checked it in a browser |
| [The judge of who sees whom, and its film](#the-judge-of-who-sees-whom-and-its-film) | Nobody is missing | It works on recordings. It waits for a quiet machine |
| [The map host and accounts](#the-map-host-and-accounts) | One map, and one account | Not landed. The map host waits for its repairs, and those for their gates |

## What to take up first

Decided on December 25, 2026: the work goes on at a few hours a week, on one branch at a time. The aim is a place
that people use. So what comes first is two people who see each other as people. A map and a sign-in give a
person nothing while there's nobody to see.

1. Land the first turn of [the build loop](build_and_party.md#the-build-loop), on the branch `build-loop`. This was put first
   later the same day, because the loop is what a person comes back for.
2. Bring a second person into the flat client, against the live desk, and let them go around the loop with nobody
   helping. Write down what that person did, asked for, and couldn't do. That list decides what follows step 3.
3. Bring people in the right place to green, judge it on a live server, and land it. See
   [its steps](#people-in-the-right-place). Then run the session through the stand-in headset, and bring the
   second person in again, to see bodies and not cubes.

Every other piece on this page is frozen. It keeps its branch and its handover, and it's taken up only when
step 3 needs it:

- The map host, its repairs, and accounts. The map host still must not land without its repairs.
- The timelines and mailboxes, the carried cubes, and the translated guest.
- The recruited role. Its basic run fails, the cause isn't known, and the answer on
  [taking an island over](#taking-an-island-over-early) makes it larger.
- The crowd, the legs, the live muscles, Mire and Maro, the hair shapes, and the film.

Work on the documents' tooling, the commands that run the procedures, and the gates stops too, but for what a
landing needs.

Once a week [the plan](CORE.md#the-plan) is rewritten, and two questions are asked of it: is this still what
matters most to a person in the world, and is there still a way to do it?

With more time, the frozen pieces come back in this order: the map host with its repairs, and accounts after
both ([the steps](#next-for-the-map-host-and-accounts)); netphysd built with the timelines and mailboxes, and
the client played against it; the repair of the translated guest, which the catch-up of cubes waits for; and
the cause of the failing basic run of the recruited role, which everything about the role waits for.

The client's pieces join in this order: people in the right place, Mire and her hair, legs, the crowd, live
muscles. They change the same three files, `avatar.gd`, `peer_bodies.gd`, and the client's `README.md`. An
attempt to join them is on `client-together-unfinished`. Two of its checks fail, and the cause of neither is
known: Mire's tail comes to rest 35 mm off, where 15 are allowed, and one lock of her hair doesn't swing.

## The build loop

**For a player.** You make a box, ball, pill, or ring with a size, a color, and a turn. Everyone sees it with your name. Another
person keeps it and builds a changed one from it. Both are there after the server restarts.

**How it works.** See [the build commands](commands.md#the-build-commands).

**Proved,** each with planted faults that were caught:

- `build_proof`: the bytes, the commit, the mailbox, the names, and a store that fails while it's read.
- Eleven levels of bots on a live netphysd, 8 of 8 on each: up to 32 people, 1,000 pieces, and 10 in 100 packets lost, with
  the server killed in the middle. The numbers are in `fdbserver/netphys/tools/BUILD_LOOP_CHANGELOG.md`.
- Two flat clients driven by the mouse, on film, through a restart. `client_checks.sh` passes.

- Seven more levels, 8 of 8 on each: a store that answers late or is silent for 3 seconds, a server killed just before or just after
  a commit, and somebody who connects during a build.

**Known to be wrong:** a store that is silent for more than 5 seconds crashes netphysd. `main` has the same fault, and it ends with the
move to FoundationDB's own runtime. See `fdbserver/netphys/bug-a-fdb-stall-uaf.md`.

**Never run:** a second person and a headset.

**Known limits:** cubes pass through pieces; anyone can give any name; a kept piece stays on one computer; the party
doesn't follow the building.

**Next, in order:**

1. Land it, when the owner says so, with the gates `clang-format`, `no_fnv`, `desk`, `documentation`, `layers`, `netphys-tools`,
   `netphysd-seal`, `clang-tidy`, `feed-gate`, `vis-gate`, `netphysd-flow`, `web_socket`, `web_transport_unreliable`, and
   `windows-cross`. The QUIC layer and netphysd's range read changed, so the last ones matter.
2. Let a second person go around with nobody helping, and write down what they did.

**Branch:** `build-loop`. It takes the hook that tells the fate of a datagram from `people-mailbox`, so the two join later.

## People in the right place

**For a player.** Other people are bodies with a head and hands, wherever they are. Someone who was away for a
moment sees every head and hand again at once.

**How it works.** The client says which way its person walks. netphysd steps the person and tells the others. A
viewer is told of a person when what the viewer would work out alone is wrong, and at least once a second.
Nobody is left out for being far away.

**Proved,** on Windows with no window, each with planted faults that were caught:

- `people_far`: nobody is missing at any distance, in four cases.
- `peer_bodies`, `peer_springs`, `people_in_sight`, `avatar`, `session_hello`, and `person_states`.
- `people_step`, for 0.6 minutes. The run of 10 minutes wasn't repeated on the last commit.
- `avatar_arms`, `avatar_head`, and `held_in_hand`, on an earlier commit only.

**Never run:** the pictures, and what they cost for two eyes. The gates `client`, `clang-format`,
`documentation`, `no_fnv`, `one_order`, and `interfaces` weren't run on the last commit.

**Known faults:**

- `people_session` is red. Its scripted server doesn't know the message that opens a session, and the clients
  sent 23 to 27 directions a second. At least 28 are asked for. The repair is on `people-timeline`.
- On an earlier build a viewer who fell silent and came back got heads and hands 10 to 21 ticks late, where 4
  are allowed. The repair is on `people-viewer-returns`, and hasn't been judged on a live server.

**Decided:** a live test comes before the landing, and `people_session` must be green before it.

**Next, in order:**

1. Bring in the repair of the scripted server, and run `people_session` on a quiet machine.
2. Draw the pictures, and look at them.
3. Run every test again, with the long `people_step`, and the gates.
4. Judge it on a live server, then land it.

**Branches:** `people-on-the-tick` (handover) and `people-viewer-returns`.

## Timelines and mailboxes

**For a player.** On a link that loses packets, other people are where they really are, and nobody jumps. While
nobody does anything new, nothing is sent.

**How it works.** The rules are on [moving](moving.md#a-timeline-for-each-person). A direction names the tick in
which it takes effect, so a late one corrects the past. For each viewer and each thing the server knows whether
the viewer has been told, and tells it again only when the connection reports a loss.

**Proved.** All of these are models or programs with a made-up clock. The gate `netphys-tools` wasn't run.

| Check | Result |
| --- | --- |
| `people_timeline_proof` | Pass, 6 controls caught |
| `people_mailbox_proof` | Pass, 4 controls caught |
| `people_on_tick_proof` | Pass, 21 controls caught |
| `people_delivery_proof`, over a real connection | Each case is right in one of two runs, 3 controls caught. No single run was right throughout, because of two mistakes in the test. They're repaired, and the whole wasn't run again |
| The known packets, read by a second program | 21 packets read, and 30 refused |
| The gates `interfaces` and `wire_contract`, on `parts-in-the-world` | Pass, all controls caught |

Over that connection, with 5 in 100 packets lost, everybody was known within 3 steps, and nothing more was sent
once all stood still. While the database took 200 ms for each commit, people were still told 32 times a second,
at most 42.6 ms apart.

**Never run:**

- netphysd was never linked or started with it. Its source was only checked by the compiler.
- No client has played against it. The client's sender, its request stream, and its clock have never been read
  by the engine.
- The answers "rests" and "taken", for a cube that was let go, from end to end.
- The version for the recruited role, on `people-in-the-role`. It hasn't been compiled.

**Known limits:**

- The goal is that 99.9 of 100 checks are right. The model misses it at a round trip of 200 ms with any loss,
  and at 80 ms when packets are lost in bursts. See [the comparison](moving.md#how-far-back-the-comparison).
- The client and the server change together. Neither speaks to an old one.
- A client that is gone is noticed after about 6 seconds. That's how the QUIC library gives up, and it stays.
- Three clocks are left: how many packets may pass before one is taken for lost, how long an answer is kept, and
  cubes at rest.
- The count that says which of two states is newer comes from the wall clock in netphysd. If the clock is set
  back during a restart, a new state can be taken for an old one. On the recruited role the count has to grow at
  a takeover, and doesn't.
- For a round trip above about 280 ms, how far ahead the client's clock runs isn't proved.

**Next, in order:**

1. Bring in the catch-up of cubes, which changes the same file. Build netphysd, and run the four proofs whole,
   `space_feed_proof`, and the gates `interfaces`, `wire_contract`, and `netphys-tools`.
2. Finish the client's sender, stream, and clock. Play both ends together, and judge who sees whom.
3. Finish `people-in-the-role`, and run it in the simulator twice for each of two seeds.
4. Let the packet of a held cube name the tick of the hand it follows. The place is agreed, bytes 84 to 91, and
   nobody writes it yet.

**Branches:** `people-timeline` (handover), `parts-in-the-world` for the pages and the known packets,
`people-mailbox` for the client, and `people-in-the-role`.

## Carried cubes

**For a player.** A cube that you carry stays in your hand while you walk.

**What's wrong today.** The physics guest lets a held cube go at most 1.25 times as fast as its hand, in the
guest's own time. netphysd steps the guest once a tick, by 1/64 second, and makes 30 to 40 ticks a second in
play. So the guest's time runs slow. A cube carried at 4 m/s went 2.3 m/s, and was about 100 m behind after a
minute.

**What the branch does.** A tick takes as many steps as have really passed, up to four. What's left of a step is
kept for the next tick. Steps over four are lost, and the log says so once a second. A standby server that isn't
of the same version and guest refuses the log and says so.

**Proved** by `tick_catch_up_proof`, with the real guest and a control beside each check. A cube is carried for
a minute. This is the farthest it was from the hand, with every fifth tick a quarter longer:

| A tick takes | At 4 m/s | At 6 m/s |
| --- | --- | --- |
| 15.6 ms | 0 mm | 0 mm |
| 26 ms | 26 mm | 39 mm |
| 31 ms | 46 mm | 69 mm |
| 45 ms | 41 mm | 62 mm |

It doesn't add up over the minute.

**Never run:** netphysd wasn't built or started with it.

**Known limit.** More steps cost more time. By arithmetic, with the present interpreter and a commit of 13 ms,
an island whose step takes 4 or 8 ms keeps up. One whose step takes 13 ms falls from 38 commits a second to 15.

**Decided:** it goes live only [together with the translated
guest](tick.md#carried-cubes-and-the-translated-guest), because of that last case. It may be merged and tested
before. An island's owner and its standbys are updated together, because an island has no standby while their
versions differ.

**Next:** build netphysd with it, and then wait for [faster cube physics](#faster-cube-physics).

**Branch:** `netphysd-steps-catch-up`.

## Faster cube physics

**For a player.** Many cubes can move at once, and none of them holds up the people.

There are two parts on one branch: the physics on the recruited role, and the physics guest translated to C++.

### The physics on the role

The role steps the guest that netphysd steps, a slice of 50,000 instructions at a time. People come before
cubes: a tick never waits for the world. A world in which everything sleeps isn't stepped.

**Proved:**

- `role_step_differential`: 200 ticks of 32 cubes are the same as netphysd's, bit for bit.
- `carried_cube_proof`: a cube carried for a minute at 4 and at 6 m/s, alone and among 64, is at most 6 mm from
  the hand.
- `island_machine_proof`: the 201st cube is refused, a world of 257 cubes is refused, and a late world catches
  up.

**Never run:** a server built with it, and the simulation `island_physics` with its five controls.

**Known faults and limits:**

- When a server takes over, a cube is up to 59 mm off after 8 ticks if somebody carries it through a pile, and
  up to 112 mm if it was just thrown. The limit is 25 mm. The new server doesn't have the solver's contacts.
  Both are listed as known failures.
- 32 cubes that are awake may not fit in a tick. On a busy machine a tick of them took 53 ms, and a tick has 31.
  That's a warning and not a measurement: it wasn't taken on a quiet machine.
- A person doesn't push a cube with their body.
- A cube more than 50 m away isn't sent. That's against [the rule](presence.md#everybody-is-shown).
- Waking a pile moves its cubes by up to 40 mm. netphysd does the same.
- At most 200 cubes can be placed, and 256 stepped.

### The translated guest

A program, `guest_translator`, writes the guest's functions as C++, so that the machine runs them itself and no
longer reads them one instruction at a time. **It isn't proved, and it may not go near a server.** It's off
unless it's named by hand. No gate runs it, and the flake doesn't build it.

- With the real guest, piles of 16 and 32 cubes and a play of 16 had the same state as the interpreter at every
  step.
- With random instructions it **fails**: 177 of 2,942 places differ from the interpreter, each begun 20 times.
  The 12 that the program printed all differ in the floating status. One is a single conversion from a float to
  an unsigned integer.
- The planted wrong operation is caught. The planted wrong count didn't end and was stopped. The planted missing
  bounds check hasn't run.

**Decided:** every kind of instruction is proved against the interpreter, traps and planted faults too, before a
server runs the translation. The interpreter stays as the judge. When the guest isn't the one that was
translated, the server interprets it and says so. To pass, 95 in 100 ticks of 64 awake cubes take 15 ms or less,
and 99 in 100 take 20 ms or less.

**Next, in order:**

1. Repair the floating status, and pass the test with random instructions.
2. Make the planted wrong count end, and run the planted missing bounds check.
3. Compare 32 and 64 cubes, and the output of two compilers.
4. Let the flake build the translation, and give it a gate.
5. Make the next guest, in one change: two held cubes don't push each other, the number of cubes follows the
   world, and a start world of any size fits. A new guest needs a new translation.
6. Measure on a quiet machine. Then netphysd gets it together with the catch-up.

**Branch:** `role-steps-physics`. Its last commit's message has the state of the translation, and its page
`authority.md` that of the role.

## The recruited role

**For a player.** When a server dies, another takes the island and the world goes on. People see each other
across the border of two islands.

**State: it links, and its basic run fails.** `role-meets-client-integration` joins the relay, sessions, people,
and several instances of the role. Its first simulation, `island_relay` with seed 1 and faults on, ends with "B
was not sent A's poses". The cause isn't known. The trace shows that the island was claimed, that three sessions
were up, and that A's grab was committed. **Nothing of the role lands before this run passes twice with one
`Unseed`,** and then the rest of the suite.

**Never run on it:** the simulation of people with its controls, the rest of the simulator's suite, the runs
with a real port, a server, and a client, and a clean build. 654 of its 1,041 compiled files came from other
builds. Results of older programs prove nothing about this one.

**Everybody across islands** is on `roles-rings`. Everybody and every cube is told of, and what's farther is
told more seldom. `sight_rings_proof` passes on 20 seeds with six controls. The rest has only been checked by
the compiler. While somebody crosses a border they may be drawn up to 0.15 m off when they go straight, and 0.25
m when they turn. The scores of earlier trial runs are withdrawn.

**Known faults:**

- The controller takes the first worker for the role without asking what it's meant for or how busy it is, and
  doesn't stop earlier instances.
- Session rows are never cleaned by age, and the sweep of requests sees only the first 500.
- A neighbor that is too large to be read in 2 seconds is never read.
- Telling 100 viewers of 1,000 things takes about 10 ms. That's an estimate.

**Decided:** the clean repair of FoundationDB's UDP socket is one line in `flow/Net2.cpp`, carried here. Two
commits to `flake.nix` that stop builds from sharing a compiler server can land by themselves.

**Next, in order:**

1. Find out why the basic run fails. Seed 32 of the run at a border fails in the same way.
2. Test the check of who sees whom with planted misses, and look into the ten situations that weren't judged.
3. Merge the timelines and mailboxes. 20 files conflict.
4. Compile, and run the simulation of people at a border with two seeds and nine controls.
5. Build a planned handover, then an earlier takeover. The takeover waits for [three
   answers](#open-questions-for-the-projects-owner).

**Branches:** `role-meets-client-integration` (its page `authority.md`) and `roles-rings` (handover, and the
page `taking_over_early.md`).

## The crowd

**For a player.** About 2,000 people can be in one place, and everybody is shown. People who are far away are
drawn with fewer triangles, and nobody is left out.

**Proved,** without a graphics card: `crowd_people_test` with 2,000 people and three controls, and
`peer_bodies_test`. An avatar is baked into six levels, from 48,044 triangles down to 549.

**Never run:** no graphics card has drawn the crowd in the client. `people_far_test` wasn't run after the last
merge.

**Measured** for 2,000 people, on the main thread. The limit was set before, at 1.0 ms:

| Case | Median | 95 in 100 | Longest |
| --- | --- | --- | --- |
| Nobody near | 0.28 ms | 0.67 ms | 1.97 ms |
| People who walk, from 6 m away | 1.67 ms | 3.56 ms | 5.52 ms |

- With people near, the limit is missed.
- When all 2,000 arrive at once, the longest frame is 34 to 36 ms. A frame at 144 a second has 6.9.
- Each packet that's received costs 62 to 66 µs beside that.

**Limits still to be measured:** 2.0 ms on the graphics card for two eyes, a foot that slides at most 20 mm, and
a change of level that moves an outline by at most one pixel.

**Next, in order:**

1. Run `people_far_test`.
2. Bake Mire again when her new file is there. The present bake is from [the file that must not
   ship](#mire-and-maro).
3. Join it with the rest of the client.
4. Let a person who was drawn in the wrong place walk back at 7.2 m/s at most, as the mailboxes ask.
5. Look at it on a graphics card, and measure what it costs.
6. Check that a person looks the same near and far. Then add Maro as the second kind of avatar.

**Branch:** `crowd-in-the-sandbox` (handover). The older `crowd-in-the-client` has a fault in its shading. Don't
land it.

## Legs

**For a player.** People walk with real steps. A foot that stands doesn't slide, and everybody sees the same
foot go first.

**How it works.** The steps come from recorded walks: the clip that fits what the person does is chosen, and
played by the world's clock. That's motion matching.

**Proved,** in the engine without a window:

- Six viewers see the same 126 steps. A viewer whose clock is wrong is caught.
- At 144, 90, and 72 frames a second a standing foot slides 0.0 mm, the sole stays on the floor, and the drawn
  foot is within 3.1 mm.

**Failing:**

- `people_walk_test` with eight people near takes 1.01 ms at 95 in 100. The limit is 0.50. Farther away, the
  same test passes with 0.42 and 0.34 ms.
- `legs_rate_test` ends red. Its seven viewers hold every limit. The eighth, whose clock is wrong on purpose,
  has both feet up in 1.06 of 100 frames, and the limit is 1.0. So the gate `client_legs` would fail.

**Never run:** the whole gate, a build from the flake, and the Linux library in an engine. Nobody has seen how
the hands swing on Mire.

**Known limits.** The pelvis jumps by up to 2.7 cm when somebody starts or steps aside. In a run, an ankle goes
up to 19 cm in one frame, and whether that's wrong isn't known.

**Decided:** [no blending between clips](client.md#how-people-move), and a hand that nobody tracks swings by the
feet. A hand taken from the clip jumped 11.4 cm at half of all changes of clip, and 34.6 cm at the worst. By the
feet, it's off by 1.7 cm at most.

**Next, in order:**

1. Look at the hands on Mire.
2. Measure the case that is missing in [the question about easing](#the-easing-of-foot-and-pelvis), and the cost
   on a quiet machine.
3. Repair the jump of the pelvis, and find out about the ankle.
4. Run the whole gate, and build from the flake.
5. Try the newer Mire, and Maro. Film it from the side.
6. Join it with people in the right place.

**Branch:** `legs-from-motion-matching` (handover).

## Live muscles

**For a player.** The key M shows a figure beside the person, with the 700 muscles of a human body and how hard
each works in this step. The muscles don't move the avatar.

**Proved** by the gate `live_muscles`, on an earlier commit of the legs. A step of the solver took 1.4 to 2.2 ms
on a busy machine, and has 10. Two numbers say how good it is: the torque that the muscles leave over, at most
10 in 100, and the help that the pelvis gets from nowhere, at most 30 in 100 of the body's weight.

| Clips | Result |
| --- | --- |
| Standing, walking, turning: 13 clips | Within both limits |
| Three clips of crouching | Within both limits |
| `walk_1` and `walk_stop_turn_1` | Just over, with 10.3 and 10.5 in 100 of the torque |
| `deep_crouch_walk` | Just over, with 31 in 100 of help. It was 19 before |
| `crouch_walk_left` | Not good enough: 64 in 100 of help |
| Six clips of running | Not good enough: 52 to 165 in 100 of help |

So for somebody who runs, the figure is a hint and no more.

**Never run:** the figure hasn't been drawn in the engine as it is now. What a frame costs, and how many bodies
fit, isn't measured. It adds 21.4 MB to the package.

**Next, in order:** move it onto the newest legs, run the gate again, build it and film ten seconds, and only
then change the solver's settings.

**Branch:** `live-muscles`. The handover is in the client's `README.md`.

## Mire and Maro

**For a player.** Two characters whose skirt, hair, ears, and tail move and stay out of the body.

> **Mire's newest file must not ship, and must not be filmed.** It's the one whose SHA-256 begins with `1ee0cc23`. When
> she sits, the front of her skirt stands up and leaves her uncovered. No number caught that; a picture did.

**Proved for Mire:** `tools/check_springs.mjs` passes with both controls, at 1.5 m/s, at 4 m/s, and with the
client's own walk. The deepest that hair or cloth went into the body, in millimeters:

| | 1.5 m/s | 4 m/s | The client's walk |
| --- | --- | --- | --- |
| Skirt | 0.0 | 3.6 | 12.3 |
| Bangs | 10.2 | 10.8 | 0.3 |
| Ears | 9.7 | 8.1 | 0.0 |

**Never run:** the client's engine hasn't loaded that file, and there's no film of her.

**Known weak places:** hands and forearms go through the hem, the back hair goes up to 18.7 mm into the body,
and an arm held straight up looks wrong. Hair that is moved by the solver hasn't been seen in a real headset,
and one inner lock passes another by up to 6 mm after jogging.

**Next for Mire, in order:**

1. Give the thighs a share of 0.6 in the skirt again. Being covered matters more than a hidden crease.
2. The crease at the hip is then 20.6 mm deep when she crouches. The limit stays at 15, and the check names it
   as a known failure in every run.
3. Give the check a pose in which she sits, so that it catches this by itself.
4. Look at a picture of her sitting before anything is filmed or baked.

**Maro** is begun and not finished. She's made from her author's published model, under Apache 2.0, and looks
whole in pictures. Her springs fail the check: the outer back hair goes 30 mm and more into the upper arms, the
side locks 27, and the tail 24 into the legs. What's left is the springs, a look at the shoulders, the license
notice, a build, and the shading beside the original. [Her horns and ears](#maros-horns-and-ears) are a question
to the owner.

**Branch:** `avbd-in-godot`. The handover is in the client's `README.md`.

## Hair shapes in the editor

**For a player.** In the web editor you can start from a short cut, a bob, long waves, or a beard, with no 3D
model of your own.

**Proved** by the editor's own tests, without a browser: all 22 of `seat.test.mjs` and `starter.test.mjs` pass.
Among them: hair stays off the eyes when the head bows and turns, long waves cover the neck from the side, a
beard leaves the lips free and goes with the jaw, and the hair fits a wider jaw.

**Never run on the last commit:** anything in a browser, and the gate `editor`. The hairline beside the face was
moved last, and may show more of the temple. Nobody has looked at it.

**Next, in order:**

1. Look at the three scalp shapes on nine heads.
2. Turn, nod, and bow the head in the editor.
3. Make, edit, save, open again, and export a style.
4. Run the gate `editor`, then land it.

**Branch:** `any-hair-shapes`.

## The judge of who sees whom, and its film

**For a player.** Nobody is missing. This is the check that says so, and it comes before every other feature.

**How it works.** People walk by a script against a running server, up to 900 m apart, and every packet is
recorded. The judge then works out what each viewer would draw at each tick. A check is one viewer, one other
person, and one tick. 999 in 1000 must be right, over all and for each viewer. Whoever comes, leaves, or comes
back is known within 4 ticks. It judges heads and hands too. A held cube must be within 0.25 m of its hand; 5 cm
is the goal.

**Proved:** its test on made-up recordings passes, and all 19 planted defects are caught.

**What it found** on an earlier build of people in the right place:

- With 10 people, all of 167,840 checks were right, and it still failed: heads and hands came back 10 to 21
  ticks late to a viewer who had been away.
- With 24 people there was no result, because the recorder stood still too often on a busy machine.
- Cubes that people carried were up to 676 m from the hand. That's what [the catch-up](#carried-cubes) is for.

**Never run:** the last judge against a live server, the planted servers, and the crowd of 64. It needs a
machine that does nothing else. People at the border of two islands aren't judged at all.

**The film** draws the recordings of real clients over a floor whose pattern a program can read, so the place of
each person in a picture can be checked. Whoever is drawn from news older than 8 ticks is red. Its scripts are
ready. No recording for it has been kept, and no film has been drawn. The first film uses the present Mire
twice, the second time in other colors. It says on its card that cubes weren't judged.

**Next, in order:**

1. Run the trial walk of 20 seconds, which only shows that each kind of line arrives.
2. Run the plain walks, the planted servers, the walk with pauses, and the crowd, on a quiet machine.
3. Record the film's walks, not at the same time.
4. Write the walks for two islands.

A second branch, `presence-gate`, holds a gate in which two real clients must see each other. Its live steps
haven't been run.

**Branches:** `vis-for-people` for the judge, and `vis-film` for the film.

## The map host and accounts

**For a player.** One map of the whole world, one account to sign in with, and an inventory that is yours.

> Not landed. `main` serves six actions of the stock map, and nobody can sign in. **The map host must not land
> without its repairs.** Without them a login's details could be read in the log.

| Part | What it has | Branch |
| --- | --- | --- |
| The map host | 58 actions of the stock map, a comparison with the stock procedures, typed arguments, and the repair of FoundationDB's UDP socket | `map-host-and-socket` |
| Its repairs | Eight repairs, A to H, on top of the map host | `map-host-repairs-try` |
| Accounts | Sessions, the sign-in of a device, two providers on one account, an inventory in rows, and which zone an object names | `accounts-on-map-host` |

### How far the map host is

Its suites passed in the simulator, each with planted controls. Its run of every gate was stopped on December 25, 2026,
before the end. `vis-gate` had failed on an overloaded machine and hasn't been run again, so whether the fault is the
machine's or the code's isn't known. Two differences from the stock map are open findings.

### How far the repairs are

All eight are written. They keep a login's details out of the log, and let the map answer every request within its
limits, also when an answer is long or an object has thousands of children. An object's row now has a number for its
layout.

| Check | Result |
| --- | --- |
| `spatial_fabric_codec_test` | 250 checks and 83 controls as they must be, on an earlier build |
| Suite `hub` | 35 checks pass on two seeds, twice each with the same `Unseed`. One control ran and is caught |
| Suite `guest` | Passed up to closing an object with 4,500 children, which is more than one transaction holds, and stopped there. Three controls are caught |
| Suite `guest` as it is now, with 1,200 children to close | Not compiled |
| The controls of repair E, and one of G | Not run |
| Suites `procedures`, `overlay`, `rules`, `web_socket`, `one_order`, and `web_transport_unreliable` | Not run |
| Every gate | Not run |

So nothing shows yet that the map still answers the recorded procedures to the byte.

**Known limit:** closing some thousands of objects at once, or a search that matches some hundreds, ends as an action
that failed.

### How far accounts are

One server was built from the branch, outside the gates. The branch stands on the first three repairs only.

| Suite | Result |
| --- | --- |
| `directory`, `providers`, `hub` | Pass on two seeds, twice each with one `Unseed` a seed, and all controls are caught |
| `account_guards` | Passes on two seeds, twice each. One of its seven controls ran, and is caught |
| `inventory` | One of 16 checks failed, by a mistake in the suite. It's corrected and hasn't run since |
| `accounts` | One of 77 checks failed, by a mistake in the suite. It's corrected and hasn't run since. Its controls didn't run |
| `accounts_hubs` | Stopped before a result. It passed on an earlier build |
| `web_socket`, `overlay` | Not run on this server. They passed on an earlier build |
| `rules`, `guest` | Not run whole |

**Never run:** the gates `accounts`, `directory`, `inventory`, and `spatial_fabric_model`, and a sign-in with a real
provider. Every flow was tested against a scripted one.

**Known limits:** no authority announces its zone yet, and no client asks for one. An inventory entry names its
content, and the bytes are stored nowhere yet.

### Next for the map host and accounts

1. Join the map host and its repairs. `map-host-repairs-try` already holds both. Rebase it on `main`.
2. Compile the workload, and run the eight suites with their controls. Then run every gate on that head, `vis-gate`
   among them, on a machine that isn't overloaded. Land both together.
3. Rebase accounts on that. Two files conflict, `map_dispatch.h` and `flake.nix`, and both sides are kept in each.
4. Build once, and run every suite of accounts with its controls, then the gates. Land it.
5. Give a host its providers' identifiers and secrets by file, and build the page at `/login`.

**Branches:** `map-host-and-socket`, `map-host-repairs-try` (its last commit's message is the handover), and
`accounts-on-map-host` (handover, under "Where it was parked").

## Open questions for the project's owner

Nobody else can answer these. The work around them can go on, except where it says so.

**The owner answered all four on December 25, 2026.** The questions below, and the pages that link to them, are
as they were asked and aren't rewritten yet. None of the answers starts work: the pieces they belong to are
[frozen](#what-to-take-up-first).

- Bad links: the delay before a direction takes effect is raised by some ticks. By how many isn't decided.
- Taking an island over: no gap in time at a takeover, after a crash too, by a standby that is already running.
  A server that the client is connected to tells it where to go. The page `taking_over_early.md` on
  `roles-rings` is to be rewritten for this.
- The easing of foot and pelvis: the rule against blending between clips is withdrawn.
- Maro gets her horns and ears with the tail.

### Bad links

On a link with a round trip of 200 ms, or with losses in bursts, fewer than 99.9 of 100 checks are right in the
model. See [the comparison](moving.md#how-far-back-the-comparison).

- **Accept it?** Then one copy of a packet is on its way at a time, as decided.
- **Or send a second copy** on such links? That costs more data for each viewer, and hides a single loss.

### Taking an island over early

When a server dies, its island stands still for an expected 3.5 to 4.5 seconds. That could be shorter. Three
questions come first:

1. May the cluster controller take an island from a server that may still be alive? The rows stay safe either
   way. The server might only have been cut off.
2. May people see up to 0.25 s that is then taken back?
3. Who tells the client where to go: the directory, or another server that it's connected to? Without that, the
   client waits for 3 seconds of silence, and an earlier takeover gains nothing for a player.

### The easing of foot and pelvis

The rule is no blending between clips. The legs don't blend clips, but they ease three things after a change.
Does the rule forbid these too? How far each is off its way within three steps after a change, in centimeters
(median, 95 in 100, most):

| | A foot in the air | The pelvis |
| --- | --- | --- |
| As it is | 1.3, 5.8, 10.5 | 0.1, 0.6, 1.4 |
| Without the 0.22 s in which a foot in the air finds its new way | 1.3, 7.5, 42.3 | 0.1, 0.6, 1.4 |
| Without the 0.07 s in which the pelvis settles under the neck | 1.2, 6.2, 10.5 | 0.1, 2.7, 5.8 |
| Without the 0.3 s between matched and plain steps | Not measured | Not measured |

### Maro's horns and ears

In her author's model the horns, the ears, and the tail are one part, a cow set. Only the tail is kept now. Does
she get the horns and the ears too?

## The branches

A commit is named so that a reader knows which state this page describes. A branch may have moved on.

| Branch | Commit | Handover |
| --- | --- | --- |
| `build-loop` | `0d77a785` | `fdbserver/netphys/tools/BUILD_LOOP_CHANGELOG.md` |
| `people-viewer-returns` | `003e7d4b` | |
| `people-on-the-tick` | `709bd130` | `client/PEOPLE_HANDOVER.md` |
| `people-timeline` | `fe69ec58` | `HANDOVER.md` |
| `parts-in-the-world` | `a06d2b1c` | |
| `people-mailbox` | `5ae0d396` | |
| `people-in-the-role` | `62964201` | |
| `netphysd-steps-catch-up` | `a2591634` | The commit's message |
| `role-steps-physics` | `f0076f81` | The commit's message |
| `role-meets-client-integration` | `42459bdd` | `authority.md` in this directory |
| `roles-rings` | `21809a1f` | `HANDOVER.md` |
| `crowd-in-the-sandbox` | `cb31a695` | `client/crowd/HANDOVER.md` |
| `legs-from-motion-matching` | `7def7a9e` | `client/motion_matching/HANDOVER.md` |
| `live-muscles` | `21f4eb96` | `client/README.md` |
| `avbd-in-godot` | `da379728` | `client/README.md` |
| `client-together-unfinished` | `70b7163f` | |
| `any-hair-shapes` | `db728643` | |
| `vis-for-people` | `2e8b15ae` | |
| `vis-film` | `ac51bf7a` | |
| `presence-gate` | `101f32cc` | |
| `map-host-and-socket` | `aeba1c70` | |
| `map-host-repairs-try` | `640dc35b` | The commit's message |
| `accounts-on-map-host` | `89cfc6d7` | `fdbserver/spatial_fabric/design/accounts.md` |

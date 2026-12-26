# Gate

This page covers how a step is judged. Read [CORE.md](CORE.md) first: every row of its plan names a gate and a
planted control.

## The gate

A change is done when it passes the gate, not when it compiles. Every change ships a planted control that must
fail in the same run, which catches a gate that always passes.

Two judges stand in for players and for correctness: a driver that plays the product, and the checks below.

## The play-through

> Partly built. A scripted play-through of the flat client runs against a live authority, with its controls.
> `client/tests/cube_sandbox/build_session.gd` drives two flat clients once around the build loop with the mouse, through a
> restart of the server. It isn't run by a gate.

- A computer-use driver really plays the product. It replays one change from end to end, which is to build it,
  see it, and save it. It drives the client's flat mode, because a driver wears no headset.
- The party's path is seeded and deterministic, so the driver can converge on the party and check that it
  stands where the seed says. That crowd is the one that drives the migration measurement.
- Every change ships with a planted control that does nothing and must not pass.

A driver of OpenXR with no person exists as prior art, and so does a catalogue made by this inventory's method
for licenses. See [interaction](prior_art_avatars.md#interaction) and
[records, lists and guides](prior_art_world.md#records-lists-and-guides-one-line-each).

## What the gate checks

- The vis-check differential runs the host's area of interest against a reference oracle: 50 meters to enter,
  52 to leave, peers on another overlay included. It's modelled on an exhaustive check that every player sees
  every player it must. Its planted misses must fail, so a checker that sees nothing is exposed. It also gates
  the motion basis: extrapolation of looped keyframes ships only if the vis-check passes bit-exactly.
- The determinism gate runs every simulator change twice for each seed, across seeds, with faults injected
  (`-b on`). The run must not fork, must print a bit-identical `Unseed`, and must emit no `SevError`, and the
  workload's own assertion must hold. This holds because every action of a guest goes through the simulator:
  its clock, its seeded random numbers, its memory, and its reads from FoundationDB. The interpreter has one
  hart and no cooperative scheduler, so it's deterministic to the bit.
- The nix development shell is the build gate. The scripts under `gates/` run format, tidy, and the netphys
  tools over the tree that isn't vendored.

| Check       | Pass condition                                                                    |
| ----------- | --------------------------------------------------------------------------------- |
| Determinism | Two same-seed runs print a bit-identical `Unseed`, with no fork                   |
| No error    | The run emits no `SevError` trace event                                           |
| Assertion   | The workload's own `expectReport` or `check()` holds                              |
| Vis-check   | The host's area of interest for halo 0 matches the oracle; a planted miss is caught |
| Control     | The planted no-op or `NO_RESUME` control fails in the same run                    |
| Migration   | Node A reports 64, and node B resumes to 128                                      |
| Presence    | Bots see exactly the oracle's peers every tick, on 8 of 8 seeds a level           |
| Late        | The eight situations of "stays right when late" hold; each planted defect fails   |
| Distance    | The relay's eight situations hold with a far participant; each planted defect fails |
| Build       | The nix development shell builds; format, tidy, and netphys pass                  |

## The presence gate

> Decided, not yet built. The visibility check runs on a live netphysd for cubes. No player is on the tick, so
> the levels below haven't run.

Presence is judged by frontier learning. A level is a family of situations with fixed attributes, and its eight
seeds are eight different situations, not repeats. Success is written before the run.

- For the relay, the eight are: both peers inside 50 meters; walking in across 50 meters; walking out past 52
  meters; moving back and forth inside the 2-meter band; crossing the edge of a Morton tile; a peer on another
  overlay; the party's crowd in one halo; and a jump to a friend.
- Each level also runs its planted defects: no 2-meter band, distance counted for each overlay, parts that never
  expire, a forged player id that is accepted, and no speed limit. A level counts only when every defect is
  found on 8 of 8.
- The levels run in order: the relay in simulation, then the relay on a real network with loss and reordering,
  and then the client in the headset. A person in the headset is the last check. That finding is its own lane
  and is never averaged into a rate.
- Each iteration is written down, and a change stays only when the frontier's success rises.

Three records of this method exist: the changelog at the root of this repository, the changelog of the
kernel guest, and the frontier script and notes of the physics guest. See
[frontier learning records](innovations_tooling.md#frontier-learning-records). The levels and seeds above aren't code yet: the
nearest code is the visibility gate with four bots.

## Running the gate

Build `fdbserver` with cmake and ninja in the nix development shell. Build the guest ELF for `rv64imac`. Run
the workload twice for each seed with `-b on`, across seeds. The planted control, which is a `-control.toml`
file or `NO_RESUME`, must fail in the same run.

The migration slice is accepted when node A reports 64, node B resumes and reaches 128, and the control
reaches 64 and fails. See [The migration path](world.md#the-migration-path). This is the party in miniature: a
crowd arrives at an island, takes it past its budget, and is handed to a fresh node, reduced to the one
measurement that a desk can run.

To run every gate of this repository, see [Follow-up](CORE.md#follow-up) in the plan.

The runner doesn't run everything that is built. In no gate today: the client's checks; the recruited role's
simulation workload and its control; the map host's listener on a real port; the physics guest's own frontier
checks; and the control of the migrating main-loop workload. So a row of the plan marked landed for the client
rests on checks that are run by hand. See [what is built and in no gate](innovations_tooling.md#what-is-built-and-in-no-gate).

The documents' tooling exists once, in `layers/vsekaiCommons/documentation/`. A rewrite of these pages as Quarto source on a
branch is superseded. There are two scans for threads: a step of the map host's gate, and the actor scan on a
branch, which is to stand for all server code.

## At distance

> Decided, not yet built. The client was measured by hand with its own delay switched on, and the routes are
> simulated for a desk. The level below hasn't run.

The level "at distance" is the relay's eight situations again, with one participant near the authority and one
an ocean away. It has four profiles of one-way delay, jitter, and loss: New York–Tokyo and London–Sydney, each
typical and bad. The delay is a harness delay under the transport, for each participant and in both
directions, because the simulator's own datagram delay is 0 to 2 ms and has no knob. See
[In the simulator](distance.md#in-the-simulator) for the profiles and the reasons.

- Success, written before the run: the visibility verdict is the same as with no delay; the pose error at the
  viewer is within the mover's speed times the delay and the buffer; no action is acknowledged before its
  commit; nothing times out that doesn't time out with no delay; and one seed gives one `Unseed`.
- Its planted defects: an interpolation buffer too small for the jitter, a request's wait below the round
  trip, an acknowledgment before the commit, and a delay applied in one direction only. A profile counts only
  when every defect is found in all eight situations.
- The levels run in the same order as the presence gate's: the simulator, then the client through a delayed
  link on one machine, and then real routes. See [How it's checked](distance.md#how-its-checked).

## Stays right when late

The level "stays right when late" is eight faults of the tick, run in the simulator with fault injection on: a
delayed commit, overload, a database stall, a kill in the middle of a span, two holders, an unknown commit
result, a commit that times out and lands late, and a kill between the parts of a split span. Its gates aren't
built yet. See [The situations the rules are checked against](tick.md#the-situations-the-rules-are-checked-against).

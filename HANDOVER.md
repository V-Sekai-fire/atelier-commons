# Handover: roles-rings

Parked on December 25, 2026. Based on the integration branch at `637134c2`. Not pushed. Delete this file when it lands.

## What is on the branch

Everybody and every cube is told to everybody across islands, the farther the more seldom (`sight_rings.h`,
`island_machine.h`, `island_relay.cpp`), a check for it (`island_sight_judge.h`, scenario `border` of
`island_players.cpp`, nine controls), the pages `authority.md` and `tick.md`, and the proposal `taking_over_early.md`.

## What was checked

| Part | State |
| --- | --- |
| `sight_rings_proof` | Run by hand, gcc 16: 20 seeds pass, six controls caught. Its gate step was not run |
| The five changed role and workload files | Syntax and types only (gcc 16, `-fsyntax-only`), at `b079534c` |
| Since then: the 15 and 25 cm limits, the case of a dead holder's cubes, control `silent_cubes_dropped` | Not compiled |
| The branch as a whole | Never linked, never run |

All earlier pilot results of `roles-together` are withdrawn: the shared compiler server could have read another tree.

## The limits at a crossing

A person who crosses may be drawn off the true line by at most 0.15 m if they walk straight across, and 0.25 m if they
turn in that same tick. The limits come from what we want, not from a run. Whatever is above them is a finding. The
check isn't to be changed to fit the code.

## What it needs from the integration build

The first build fails without any planted defect: `island_relay` seed 1 twice and `island_relay_boundary_near` seed 32
end with "B was not sent A's poses". Program sha256
`cea916f55bb7d6a7d8a09f384b6e5a1387e4ba983943c8accf44daa76daee5eb`, commit `8a9e8412`. The cause isn't known. Nothing
of this branch is in that program. Until it is green no result of this branch means anything.

A green visibility verdict on that build would cover ring 0 only: cubes across islands, people within one island.

## Still with the user

From `layers/vsekaiCommons/design/taking_over_early.md`, a proposal that is not decided:

1. May the cluster controller's word take an island from a holder that may still be alive?
2. May clients see up to 0.25 s that is then taken back?
3. Who tells the client where to go: the directory, or another holder that it is connected to?

## Next steps, in order

1. Find why the integration build fails, and build it again.
2. Judge it: visibility first with its planted misses (`nowhere_sees`, `nowhere_sees_across`), then the ten situations
   that were never judged, then the reviewer's cases with their controls. All are in `gates/scripts/island_relay_sim.sh`.
3. Merge `people-timeline` (`423481ef`: timelines and mailboxes) with this branch. A trial merge conflicts in 20 files.
   It replaces `people_intents.h`, the repeats and the keyframes, so build nothing more on those.
4. Compile and link. Run `island_players_border` on seeds 61 and 62, its nine controls, and `island_players`.
5. Let cubes at rest use the mailbox too, in place of `RESTING_AGAIN_*` in `sight_rings.h`.
6. Write the score into `authority.md`, and land.
7. After the user's answer: the planned handover first, then the early takeover together with a word to the client.

## Known and not fixed

- The controller takes the first worker with no check of class or load, and a new controller doesn't halt earlier
  instances that stand by.
- Session rows have no age. The sweep sees only the first 500 request rows.
- A neighbour too large to read in 2 s is never read.
- `hand_the_rest` looks up viewers times things on each tick: about 10 ms for 100 viewers and 1000 things, estimated.
- A granted player may grab the gid of a build, because `rebacApply` never reads the build's row. That is the
  operator's decision.

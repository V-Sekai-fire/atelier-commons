# Handover: people on the tick

24 December 2026. This page is for whoever lands this branch. Delete it when the branch has landed.

**To land:** the code of `90219034` on `people-on-the-tick`; the commit of this page adds nothing else. The live test uses
the older `ea080d5a`. It lands after the live test, and not before `people_session` has passed.

## Proved

Everything here ran headless on Windows, at low priority, with the planted faults of each test caught.

On the code of `90219034`, before it was committed:

- `people_far`: four cases in full. Nobody is missing at any distance.
- `peer_bodies`, `peer_springs`, `people_in_sight`, `avatar`, `session_hello`, `person_states`.
- `people_step`, for 0.6 minutes. Its 10 minutes were not run again.

On `a357c914`, seven commits earlier, and not since: `avatar_arms`, `avatar_head`, `held_in_hand`.

## Not proved

- `people_session` **is red.** The scripted relay did not know HELLO, and the clients sent 23 to 27 MOVE a second. The
  relay's repair is `4e2c62ac` on `people-timeline`; it isn't on this branch and has not run here. On a quiet machine it
  must read 28 or more.
- `desk/people_look.sh` has never run, so nobody has seen the pictures of the far body, the trunk, the label and two
  different avatars, and the cost in two eyes is not measured.
- No legs give a hand yet, so the blend to and from a walk's hand has not been seen.
- That the new `advance()` in `player_feed.gd` (`b2da45bf`) draws the same as `ea080d5a` to the last bit is expected. The
  film's replay check can show it once there is a tape. How much time it saves is not measured here.
- These gates have not run on this head: `client`, `clang-format`, `documentation`, `no_fnv`, `one_order`, `interfaces`.

## Next, in order

1. When the machine is quiet, bring in the relay's repair and run `people_session`.
2. Run `GODOT=<engine> client/desk/people_look.sh <directory>` and look at every picture.
3. Run the tests from `a357c914` again, `people_step` for 10 minutes, and the gates.
4. Land.

## Parked

`client-together` stands at `47c466f0`: no merge into it has passed. To be joined to it, in this order:

| Branch | Conflicts with this head | State |
| --- | --- | --- |
| this branch | none | `90219034` is three commits on from `47c466f0` |
| `avbd-in-godot`, `ca3918f3` | `client/README.md`, `cube_sandbox/avatar.gd` | resolved in `70b7163f` on `client-together-unfinished`, where two checks fail |
| `legs-from-motion-matching`, `ca76341d` | `cube_sandbox/avatar.gd`, `cube_sandbox/peer_bodies.gd` | its owner had not named a tested commit |
| `crowd-in-the-sandbox`, `316ebd88` | none | begins at `90219034`; ask its owner what passed |
| `live-muscles`, `39a9e1e1` | `cube_sandbox/avatar.gd`, `cube_sandbox/peer_bodies.gd` | was to move onto the legs first |

Conflicts were found by a dry run of each branch against this head alone. Joined one after another they may have more.

The two failures in `70b7163f`, with no known cause: `calm_springs`, where Mire's tail goes 35 mm from its place and 15 is
allowed; and `avatar` on the confirmed Mire, where `Hair.Middle.L.001` does not swing at all. The author's Mire passes.
Still to write there: the order in which the parts pose one bone (clip, feet, trunk and tracked parts, constraints, springs;
muscles only read).

`people-mailbox`, on `423481ef`, is the client for the new packets. It runs against no server, since the feed and the
session still use the old ones, and it lands only together with the authority's half and its pages.

- `df82dbc0`: the packets and the drawing agree with `player_vectors.json` in the engine. The client's half of the gate
  `wire_contract` has not run.
- `5ae0d396`: the request stream and the sender. The engine has never even parsed them.

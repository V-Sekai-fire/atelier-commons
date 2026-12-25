# Handover: people on the tick, with timelines and mailboxes

Branch `people-timeline`, parked on 2026-12-25 at the user's word. Nothing of it has landed. `netphysd` has not been built
or run from it, and no client has played against it. Client and authority change together: neither speaks to an old one.

## What it is

- A `MOVE` names the tick in which its direction takes effect, and carries the seven before it. A late word corrects the past
  (`fdbserver/netphys/people_timeline.h`).
- A viewer is told of a person when that person departs from what the viewer knows, and again when the connection says
  that the packet was lost. No keyframes, no repeats (`people_mailbox.h`, `people_viewers.h`).
- A viewer draws others 3 to 8 ticks behind, by how late their states come (`people_drawing.h`, the reference for the client).
- Requests go on a stream, and a released cube is said to `rest` (7) or to be `taken` (8).

## Proved, and by what

All on this desk, in models with a made-up clock, apart from the one line on commits below. The first four are steps of
`nix run .#gates -- netphys-tools`, but that gate has not run here: each proof was compiled and run alone.

| Program | Result |
| --- | --- |
| `people_timeline_proof` | PASS, 6 controls caught |
| `people_mailbox_proof` | PASS, 4 controls caught, "the word that somebody left goes once" among them |
| `people_delivery_proof` | each case right in one of two runs, 3 controls caught (below) |
| `people_on_tick_proof layers/vsekaiCommons/design/player_vectors.json` | PASS, 21 controls caught |
| `gates/scripts/player_vectors_reader.cpp` | 21 packets, 30 refused, 15 steps, 8 parts, 12 motions, 7 draws, 5 depths, 12 orders: PASS |
| `gates/scripts/command_vectors_reader.cpp` | 16 answers read; a decoder that refuses 7 and 8 fails |

- `people_delivery_proof`: the whole run ended FAIL because of two mistakes in the test itself (a value in the wrong field, and
  a control that no longer did harm). After the repair, the six cases of hosts were run alone (`people_delivery_proof hosts`)
  and were right. The stream, the silent client and the mailboxes had passed in the whole run. It wasn't run whole again.
- Over a real connection that loses 5 in 100, everybody is known within 3 steps, and nothing is sent of others once all stand.
- A client that is gone is closed after 6.0 to 6.2 s. That is picoquic's own giving up after ten probes. The idle time in the
  contract, 10 s, is the most. The user's coordinator decided to leave picoquic as it is.
- People while commits take 200 ms (real clock, loaded machine): 32 times a second, 42.6 ms apart at most in the run that
  counted. Earlier runs of it gave no result because of the load.

## Written, and never run

- `netphysd_main.cpp` with all of this: gcc 16 took it with `-fsyntax-only`. Not compiled to an object, not linked.
- The answers `rests` and `taken` end to end. Only their codec and the stream are proved.
- `space_feed_proof` with the new feed. The gates `interfaces`, `wire_contract`, `netphys-tools`.
- The client: codec and drawing pass the vectors (`people-mailbox`, df82dbc0, merged here). Its sender, stream, reconnecting
  and lead (`tick_lead.gd`) are not in this branch.
- `input_tick` of a held cube (bytes 84 to 91 of a prop): nobody writes it yet.
- `netphysd-steps-catch-up` (a2591634, proof passed, netphysd not built with it) is not in this branch. It also changes
  `netphysd_main.cpp`, so bring it in before the build of step 1.
- The recruited role: branch `people-in-the-role`, 62964201, a merge of `roles-rings` c6908850 and this branch at
  423481ef. It has **not been compiled**. See step 3.

## Known limits

The model (`people_mailbox_proof ways`), 64 people, one copy of a packet on its way at a time. Checks right, in 100,
all viewers together ("follows" is what was decided: 3 to 8 ticks behind, no t+1):

| lost | bursts | round trip | 3 ticks behind | follows | follows, ticks behind | t+1 and follows |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | no | 20 ms | 99.953 | 99.953 | 3.0 | 99.997 |
| 1 | no | 80 ms | 99.760 | 99.965 | 5.5 | 99.963 |
| 1 | no | 200 ms | 99.467 | 99.773 | 7.0 | 99.876 |
| 5 | no | 80 ms | 99.238 | 99.928 | 6.5 | 99.897 |
| 5 | no | 200 ms | 97.809 | 99.180 | 7.8 | 99.330 |
| 1 | 100 ms | 80 ms | 99.265 | 99.858 | 6.8 | 99.900 |
| 1 | 100 ms | 200 ms | 98.892 | 99.550 | 7.4 | 99.731 |
| 5 | 100 ms | 200 ms | 96.901 | 98.823 | 7.9 | 98.892 |

- **The goal of 99.9 is missed** at 200 ms with any loss, and with bursts at 80 ms. A pair's worst share is lower still.
- At 3 ticks behind, only packets up to 46 ms late are covered. Later ones were up to 24.5 cm off, in 6 of 178,176 checks.
- Drawn speed stayed under 7.2 m/s, also at 30 in 100 lost.
- The 500-person rows were not finished.
- The clocks that remain: patience by packets passed over, the lifetime of an answer, cubes at rest (`RESTING_AGAIN_*`).
- `people_intents.h` is not used by netphysd any more. The role still uses it between holders.
- `crossings` for netphysd comes from the wall clock. After a restart on a machine whose clock is behind by more than the time
  somebody was away, a viewer who keeps old states takes the new ones for older.

## Decisions

- The order of two avatars is `crossings`, then `tick`, then `hlc`. netphysd gives a new number at each coming into the
  world and each crossing: the time in 32nds of a second, or one more than that player's last, whichever is later. So it
  never goes back over leaving, returning or a restart, and needs no wait for the database. It goes round after 4.2 years
  and is compared by the difference, which is right for 2.1 years. The client must compare it so (vectors `orders`).
- On the role the number is the player's `visit` row. It does not grow at a take-over yet, and it has to, because the new
  holder goes on from the last committed tick, which is before the last shown one.
- t+1 and one more tick of lead stay on paper until the user says otherwise.
- The client aims for 99 of 100 words in time. The rule is `walk()` in `people_timeline_proof.cpp`.
- Past the newest state a thing goes on as that state says (`step_root`, the turning rate), not along the curve.

## Next, in this order

1. Build `netphysd` and `netphysd_planted` from this branch, and run the four proofs whole, `space_feed_proof`, and the gates
   `interfaces` and `wire_contract`.
2. Bring in the client's sender, stream and lead, change its order of avatars to the vectors `orders`, and play both ends
   together: the VIS test against the planted build, two ways, 200 ms commits, leaving, a replaced session.
3. Finish `people-in-the-role`. Merge this branch's later commits into it first. Then:
   - its `visit` must grow at a take-over;
   - `workloads/island_players.cpp` still sends the old `MOVE` and judges the old steps, so it doesn't compile;
   - `island_sight_judge.h` asks for things this rule does not do: that a person be told of again within 64 ticks though
     nothing changed. It also reads a person's tick as that of their own island, where the merge writes the viewer's. Its
     owner asks that the oracle not be bent to the code, so settle both with them;
   - then two seeds, each twice under BUGGIFY, with the same Unseed.

# The build loop: what was tried, and what it measured

One turn of [the game loop](../../../layers/vsekaiCommons/design/CORE.md#the-game-loop), played by bots on a live netphysd: A
builds, B sees it, B builds from it, A sees that, the server is killed and started, C arrives, and all see both.
`tools/build_loop.cpp` plays and judges it; `tools/build_loop_frontier.sh` runs the levels.

## The bars, written before the first run

A turn is a success when all of these hold:

| Bar | Value |
| --- | --- |
| Every viewer that is there has the exact piece, every field | within 125 ms (4 ticks at 32 a second) of the answer |
| A removal has reached every viewer | within 125 ms of its answer |
| The server is killed as soon as an answer arrives, and started again | every answered piece stands, none twice, none changed |
| Somebody who arrives later has every piece | within 1.5 s of being connected |
| A player without the grant | is refused, and nothing is shown |

A viewer in the 125 ms bar is another session on the same computer, so the network adds almost nothing.

A level is eight turns, each a different situation: the far bound of the island, two builds sent together, the same work
from two people, the same request sent twice, the near bound, the largest and smallest sizes, a removal after somebody
built from the piece, and a half turn. Regret is 1 when any of the eight succeeds, less the share that does.

A level counts only when each planted fault is caught on all eight.

## Iteration 1: how a viewer is told

Two players. **Repeat** tells every piece to everyone, in turn, once a second, and a client forgets a piece that it has not
heard of for 5 seconds. **Mailbox** keeps the newest word about each piece for each viewer, one copy on its way, sent again when
the connection reports a loss; it says so when a newcomer has been told of all.

| Level (people, pieces standing, packets lost in 100) | Repeat | Mailbox | A newcomer has everything, mailbox |
| --- | --- | --- | --- |
| 2, 0, 0 | 8 of 8 | 8 of 8 | 12 ms |
| 8, 0, 0 | 8 of 8 | 8 of 8 | 6 ms |
| 32, 0, 0 | 8 of 8 | 8 of 8 | 1 ms |
| 2, 64, 0 | 8 of 8 | 8 of 8 | 7 ms |
| 2, 1000, 0 | 0 of 8 | 2 of 8, then 8 of 8 after the repair below | 72 ms |
| 2, 0, 2 | 5 of 8 | 8 of 8 | 1 ms |
| 2, 0, 10 | 3 of 8 | 8 of 8 | 48 ms |
| 2, 1000, 10 | not run | 8 of 8, after the repair | 80 ms |
| 32, 1000, 2 | not run | 8 of 8, after the repair | 75 ms |
| 2, 0, 0, the store on the disk | 8 of 8 | 8 of 8 | 6 ms |
| 2, 0, 0, under a lease | not measured: the run gave the node no id | 8 of 8 | 5 ms |

The time is the worst of the eight turns, on one computer. No level is left with a regret above 0, so the next one has to be
harder: a real distance, or the restart at another moment.

In the hardest turn a viewer was told 116 ms after the answer, where 125 are allowed (32 people, 1,000 pieces, 2 in 100 lost).
An answer itself took up to 0.6 s with 10 in 100 lost, and up to 1.4 s for sixteen builds sent together: a request that is
lost waits for two beats of the island. No bar was set for that.

Kept: the mailbox. It wins on both levels with loss and loses on none. With the repeat a lost packet was made good up to
a second later, and a newcomer waited about 930 ms.

The bots of the two columns are not quite the same. Between them the bot learnt to say its name, to ask again on the island's
heartbeat instead of a timer, and to take several datagrams from one packet, and the judge got two more planted faults, ten in all.
Every fault was caught in every turn that succeeded.

What the levels found:

- **Pieces were lost at a restart.** `getRange` in `netphysd_main.cpp` took the first part of a range and ignored the flag that says
  that there is more, so a zone with many pieces came back with some of them missing. It now reads to the end. Every other
  range that netphysd reads had the same fault. `build_proof` cannot see it, because its store in memory answers in one part.
- **Two requests could have one number.** The client drew the number with a function that takes 32-bit bounds with a sign, and
  got -1, 0, or 1. The second build would have been answered with the first one's piece. Found by `build_test.gd`, by luck
  first; it now draws a thousand.

## Found by reading, after the levels

No level makes a read of the store fail, and the store of `build_proof` never failed one. Two faults hid behind that:

- **A piece that stands was said to be gone.** After a commit netphysd read the row again to tell everyone of it, and took a read
  that failed, or took more than 5 seconds, for a row that isn't there. The commit now hands on the piece that it wrote.
- **A zone that couldn't be read came up empty,** and a newcomer was told that this was all. The read is now tried again, and
  nobody is told anything of a zone until it has been read.

`build_proof` now fails each read of a build in turn, for a moment and for good. With either fault put back it fails. Iteration 2 has
a store that is late or silent.

The gate `web_transport_unreliable` found a third. The hook that tells the fate of a datagram was never set to nothing in a new
connection, so a program that doesn't use the hook called whatever was in memory. netphysd uses it, and so no level could see
that; the map host crashed at its first acknowledged datagram.

## Iteration 2: a store that is late, and the moment of the kill

The bars, written before the first run. Those of iteration 1 stand, and these are added:

| Bar | Value |
| --- | --- |
| The server is killed a second after the last answer, and not as it arrives | as before |
| The server is killed with a build on its way, before its commit | nobody was told of the piece, and the new server doesn't have it. Asked again, it's one piece |
| The server is killed between the commit and telling of it | nobody was told of the piece, and the new server has it. Asked again, it's the same piece, and there is one |
| Each answer of the store is 50 ms late, or 200 | as before, from the answer to the builder |
| Somebody connects while a build is on its way, with 1,000 pieces standing | they have that piece and every other one |
| The store says nothing for 7 seconds, with a build on its way; the server waits 5 | the request, asked again under its number, makes one piece, and everyone is told of it |

A kill that fell at another moment than the level names fails the turn. Which side of the commit it fell on is read from what the
new server holds.

`tools/late_store.py` stands between everyone and the store, and holds back what the store says. Requests pass at once. So a
commit is durable one lateness before the server hears of it, and that's the gap the kill is aimed at. A build asks the store
several things in turn, and each answer is late.

The judge has one more planted fault, eleven in all: a build that was asked again and made two.

Two people, nothing lost, and no pieces standing unless the row says so:

| Level | First run | After the repairs below |
| --- | --- | --- |
| Killed a second after the last answer | 8 of 8 | 8 of 8 |
| Somebody connects during a build, 1,000 pieces | 8 of 8 | 8 of 8 |
| The store 50 ms late | 6 of 8 | 8 of 8 |
| The store 200 ms late | 6 of 8 | 8 of 8 |
| Killed before the commit, the store 200 ms late | 6 of 8 | 8 of 8 |
| Killed between the commit and telling of it, the store 200 ms late | 0 of 8, by the test's own fault | 8 of 8 |
| The store silent for 7 seconds | not counted: the run was cut off | 0 of 8, by bug A below |
| The store silent for 3 seconds, a level that was added after the first run | not run | 8 of 8 |

What they found:

- **A viewer was told late when two requests came together.** netphysd answered the first, committed the second, and only then told
  anyone of the first: up to 1.0 s after its answer with the store 200 ms late. It now tells everyone after each commit.
- **The kill was timed by a guess, and always fell before the commit.** The test took the moment from the answer before. The proxy now
  says when the commit goes by.
- **A store that is silent for more than 5 seconds kills netphysd.** This is [bug A](../bug-a-fdb-stall-uaf.md), which is on `main`
  too: the server stops waiting, and the late answer wakes a task that was freed. It isn't repaired here, because the decision is to
  move netphysd onto FoundationDB's runtime. Until then this level fails.

An answer waits for the store about seven times, so it takes 1.4 s when the store is 200 ms late. No bar was set for that. netphysd serves nobody
else in that time.

The eleven levels of iteration 1 were run again on this server, by mailbox: 8 of 8 on each.

## What people see, in a lane of its own

Two flat clients, driven by the mouse alone, went once around on film (`client/tests/cube_sandbox/build_session.gd`): every step
passed. The first film was of a session that also passed, and had visible faults: the panel hung off the top of the screen, with its
buttons out of reach; pieces floated without shadows; the ghost stayed when the server was gone; a maker was a number. They
are repaired, and the test now asks whether a control can be reached before it presses it. The colours that looked too bright were
the test's own fault: the two people shared one 3D world, and so two suns.

Not judged yet: a second person, a headset, and any computer but this one.

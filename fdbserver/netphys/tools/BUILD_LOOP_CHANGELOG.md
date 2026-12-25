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

# Tick

This page covers the tick: its model, its stamps on the wire, what it costs, and what holds its capacity. Read
[world](world.md) first.

## The tick

The authority is a deterministic-lockstep peer built on a database. The model follows Terrano and Bettner,
"1500 Archers on a 28.8" (Game Developers Conference, 2001): peers exchange commands, and a command runs a
fixed number of turns after it's issued.

- The turn delay is one tick, written t+1. Inputs committed during tick _t_ take effect at tick _t+1_.
- A commit has one tick period to land, not one frame. At 20 ticks a second, the period is 50 ms and a commit
  takes about 13 ms. At 64 ticks a second, the period is 15.6 ms.
- By design, no commit blocks its own tick: tick _t+1_ steps while tick _t_ commits. netphysd doesn't do this
  yet. Each island waits on its commit. The task `commit_overlap` of the plan removes the wait.
- To calibrate, keep the 99th-percentile commit latency below one tick period as you add islands and
  FoundationDB roles. Beyond that load, the authority falls behind.

> Important: A tick that runs late is never made up. A recovery of the transaction system stalls the commits of
> every island together.

## Capacity and passing

A tick costs `step(owned) + AOI(owned × neighbors-in-halo-0) + halo-read + commit(changed owned)`, where AOI is
the area-of-interest pass. At a fixed density, the number of neighbors in the bubble is constant, so the cost
is linear in owned entities. It's also linear in cores when you add cores along with world. The outer halos add
only their bounded per-ring budget.

The cost stops being linear in three cases: when density rises, when the party pins one tile to one core, and
when the slowest core holds back the rest. To keep it linear, use tiles that are big relative to the halo
radius, bound the density of each tile, and keep the cost of each entity low.

On the wire, an entity is a fixed 100-byte packet, so the send cost is 100 bytes multiplied by the visible
entities and by the rate. A quiet entity sends nothing, the decoder dead-reckons so the authority sends fewer
frames, and a looped keyframe costs only its changes.

The only measurement is one desk run of the migration gate at commit `7605721`. This document claims no player
count, throughput, or cloud result.

## Ticks

- The world has one counter, which goes up by 1 every tick. The target is 64 Hz, a budget of 15.6 ms. The
  running rate is 20 Hz, and a physics island measures 30 to 40. See [The tick](#the-tick).
- A tick commits under the owner-key lease (op 32). It steps and writes the changed state, and the commit runs
  to completion before the next tick.
- A silent island ticks cheaply. When nothing is held, pending, or forced, the island renews its lease with a
  digest only, about once a second. Its heartbeat still goes out.
- Each tick is stamped with a hybrid logical clock: an unsigned 64-bit value with 48 bits of milliseconds and
  16 bits of counter (`Hlc.lean`, `IslandClock.lean`). A node that starts to host an island reads the island's
  last committed stamp and applies `Hlc.recv` before its first stamp, so no host stamps at or below a committed
  tick.
- A receiver keeps the newest tick for each `(zone, gid)` pair and drops a frame whose tick is strictly lower.
  The stamp is a clock, not a step count, so the difference between two stamps isn't a number of ticks.

> Important: A tick that runs late is never made up. There's no catch-up pass.

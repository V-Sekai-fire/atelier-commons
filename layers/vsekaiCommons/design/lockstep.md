# Lockstep

This page covers why a durable, distributed store can carry a real-time world: where a commit's latency comes
from, deterministic lockstep, FoundationDB as the turn log, and the risks. Read [tick](tick.md) first, which is
the contract. This page is the earlier note that the tick grew from.

> A note, written on 21 December 2026 against a tick whose commit had one tick to land. The tick redesign
> replaced parts of it. Each section says which, and what replaced it.

## Commit latency

> Stands.

Most apparent limits in FoundationDB are either a knob or an axis of scaling. The lifetime of a transaction is
a knob, `MAX_READ_TRANSACTION_LIFE_VERSIONS`. Write throughput is an axis of scaling: the cluster recruits more
commit proxies, GRV proxies, resolvers, transaction logs, and storage servers. Whoever runs the cluster sets the role counts
for a hardware profile, and ratekeeper and data distribution adjust to load as it runs.

One quantity is neither. A durable commit travels from the GRV proxy to a commit proxy, to the resolvers, to
the transaction logs for a sync to disk, and back as an acknowledgment. That path is a network round trip and a
durable write, so no configuration brings a single commit below a few milliseconds on a replicated cluster. If
the authority had to commit within the frame that produced an input, FoundationDB couldn't serve the loop. The
authority doesn't commit within that frame, and the reason is deterministic lockstep.

## Deterministic lockstep and t+1

> Partly replaced. The model stands, and so does the turn delay of one tick. What changed: only an action waits
> for a commit, motion doesn't, and the tick is 32 a second. See [The tick](tick.md#the-tick) and
> [Motion and actions](tick.md#motion-and-actions).

In deterministic lockstep, peers exchange commands, not state, and each command executes a fixed number of
turns after it's issued. That offset is the turn delay. Every peer holds all the commands for a turn before the
turn runs, so latency is absorbed by the schedule and isn't waited on. The model needs a deterministic
simulation: identical commands produce identical state on every peer. "1500 Archers on a 28.8" describes it;
the full reference is in `CITATION.cff`.

The authority applies a turn delay of one tick, written t+1: inputs committed during tick _t_ take effect at
tick _t+1_. The note drew three consequences:

- A commit has one tick to complete, not one frame. At 32 ticks a second that's 31.25 ms, and a commit of
  about 13 ms fits. The note counted this against a reference rate of 20, which no authority of this world ran
  at. See [No rate is 20](tick.md#no-rate-is-20).
- No commit blocks its own tick. Tick _t+1_ steps while the commit of tick _t_ completes. The gain comes from
  overlapping the commit of one tick with the step of the next, not from more CPU. Write-behind commits go
  further: the commit isn't on the tick's path at all. See [Write-behind commits](tick.md#write-behind-commits).
- Commit latency leaves the critical path. The note's requirement was a commit latency under one tick period.
  The requirement now is a commit latency well under the durability window.

## FoundationDB as the turn log

> Stands. The tick page adds the action log, which is the turn log in rows.

Lockstep diverges as soon as two peers disagree, so it needs a simulation that is identical to the bit. This
fork already enforces that as deterministic re-step, checked by a replay that must be bit-identical. Reads are
key-ordered, and every container that's iterated is a `std::vector`, so a range query returns the same bytes in
the same order on every node. Key-ordered reads are the read side of determinism, and the committed action is
the write side.

So FoundationDB serves as the shared, durable, consistent turn log that the deterministic simulation reads its
scheduled commands from. The authority is a lockstep peer built on a distributed database, and FoundationDB
gives that turn log its durability, its consistency, and its recovery from a crash.

## The calibration criterion

> Replaced by the calibration under [Capacity and passing](tick.md#capacity-and-passing): the step under one
> tick period, and the 99th-percentile commit latency well under the durability window.

The note measured a scaling sweep by commit latency against the tick budget, not by raw throughput:

> The 99th-percentile commit latency remains below one tick period as islands and FoundationDB roles are added.

The knee of the system was the load at which that latency reaches one tick period. Past it, the note said, a
tick's effect misses its slot, the authority falls behind, and a late tick isn't made up. Now a late island
slows its clock and says so, and no tick is skipped. See
[Fixed step, catch-up, and slower time](tick.md#fixed-step-catch-up-and-slower-time).

The procedure stands: size the structural roles (commit proxies, resolvers, and transaction logs) so that the
latency holds for the planned count of islands on the present hardware, lock that configuration, and calibrate
again when the machine changes. Ratekeeper and data distribution handle the variation of load under the locked
role counts.

## Consequences

> Stands, with the rate corrected.

- The real-time loop of each client (drawing, integrating physics, and feedback to input at 60 to 144 a
  second) runs in memory, with prediction and interpolation on the client over the authoritative tick.
  FoundationDB carries the authoritative, durable, consistent world, and the frame is carried elsewhere.
- The world grows by adding systems: more islands, each a deterministic turn log, partitioned so that the
  resolvers stay independent, over more FoundationDB roles.
- The note chose the tick rate so that one tick period exceeds the 99th-percentile commit latency. The rate is
  now 32, chosen for other reasons too. See [Why 32](tick.md#why-32).

## Risks and open questions

> Stands. The model is a design, not a measured result. Each risk is a thing to measure, not to assume.

- Recovery pauses. When the transaction system recovers, after a process fails, a leader changes, or the
  configuration changes, commits stall for the length of the recovery, which can be seconds. Every island stalls
  together, so a recovery is a hitch for the whole world and not a local one. The tick page now says what a
  person sees then, and that the deployment tolerates it by stopping time. See
  [A database stall](tick.md#a-database-stall). It isn't measured.
- The tail of commit latency. The budget holds only while commit latency stays inside it at the tail, not only
  at the median. Contention on shared keys, the movement of data, the work of storage servers, and throttling
  by ratekeeper all lengthen the tail. So the calibration has to bound a high percentile with margin, not the
  average.
- The volume of mutations in a tick. A dense island raises the size and the time of a commit toward the limits
  of a transaction. The size of an island is bounded, not only the count of islands, and a region that changes
  too much must be partitioned. The tick page now splits a span that nears a stated size. See
  [FoundationDB's limits](tick.md#foundationdbs-limits-and-how-the-tick-keeps-inside-them).
- Scale is unproven here. The measured evidence is one lightly loaded island. The claim of horizontal scaling
  rests on FoundationDB's general behavior and on the lockstep model, not on a curve measured from this system.
  A scaling sweep, which varies the role counts and the island counts and reads the cluster's status, is what
  turns the claim into evidence, and it must include behavior across a recovery.

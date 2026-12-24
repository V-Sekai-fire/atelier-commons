# Tick

This page covers the tick: its model, what it guarantees when it runs late, the FoundationDB limits it keeps
inside, its stamps on the wire, what it costs, and what each authority does today. Read [world](world.md)
first.

A late tick degrades the world in a stated order. It doesn't break it. A section marked "Decided, not yet
built" holds a decision, and [What each authority does today](#what-each-authority-does-today) says what runs.
Every number that this page takes from `tick` in [`core.json`](core.json) is a proposal to be calibrated.

## The tick

The authority is a deterministic-lockstep peer built on a database. The model follows "1500 Archers on a 28.8"
(Game Developers Conference, 2001; the full reference is in `CITATION.cff`): peers exchange commands, a command
runs a fixed number of turns after it's issued, and a peer that can't keep up makes the game slower, not wrong.

- The world advances by tick number, on a fixed step. No tick is skipped.
- The turn delay is one tick, written t+1. An input that the authority accepts during tick _t_ takes effect at
  tick _t+1_.
- The committed rows are the only truth. Anything a participant is told has happened is told after its commit,
  and its order is the commit order.
- No commit blocks a tick. An island steps while its commit is in flight, and a slow commit makes the next
  commit wider. See [Write-behind commits](#write-behind-commits).

What changed from the lockstep model: only an action waits for a commit. Motion takes effect on the next tick
without one, and its loss is bounded. So the turn delay of an action is one tick after its commit, not a fixed
number of ticks after it was sent.

## Motion and actions

> Decided, not yet built.

Every effect is one of two classes. [Verbs](verbs.md) says which verb is which.

| Class  | What it is                                                             | How it's applied                                                            | What it guarantees                                                         |
| ------ | ---------------------------------------------------------------------- | --------------------------------------------------------------------------- | -------------------------------------------------------------------------- |
| Motion | Poses, tracked parts, and held and physics bodies                      | Stepped, sent at once as unreliable datagrams, and committed afterwards     | Shown at once. A failover can lose it, within the durability window        |
| Action | Everything else: a build, an inventory or ownership change, a sign-in | Applied in a transaction that reads the rows it depends on and the lease    | Acknowledged only after its commit. Never lost once acknowledged           |

- Motion is a stream of the authority's current simulation. Each motion datagram carries its tick, and the
  heartbeat carries the last committed tick, so a client can tell shown from saved.
- An action reads the rows that another writer can change (rules, ownership, inventory, and what a script may
  reach) inside the transaction that commits its effect, never from memory. If another writer got there first,
  the transaction conflicts and runs again.
- Each committed action is appended to the island's action log under a versionstamped key, so the order of
  actions is the order of their commits. A committed action is an input to the next tick the island steps.

## Write-behind commits

> Decided, not yet built.

Motion is committed behind the simulation, not once for each tick.

- One commit is in flight at a time for each island. The ticks stepped while it's in flight form the next span.
- A span's commit writes only the latest value of each row that changed in the span, with the span's first
  tick, its last tick, and its sequence number. It also records how far into the action log the span's ticks
  had read.
- A slow commit makes the next span wider, not a queue longer. The cost of falling behind is bounded by the
  number of rows that changed, not by the number of ticks.
- An island sends at most `commits_per_second_max` (32) span commits a second, whatever its tick rate. A silent
  island sends one a second.

## The durability window

> Decided, not yet built.

The durability window is the most motion a failover can lose: `durability_window_ticks` (16 ticks, which is
250 ms at 64 ticks a second). It's a deliberate trade of a little motion for a tick that doesn't wait.

- The uncommitted ticks, counted from the last tick known committed and including the span in flight, never
  exceed the window.
- At the bound, the island stops advancing its simulation until a commit lands. It slows; it doesn't run ahead
  of what it could lose.
- Nothing but motion is in the window. An action isn't acknowledged before its commit, so no acknowledged
  action can be lost.

## Fixed step, catch-up, and slower time

> Decided, not yet built.

An island counts how many ticks it's behind real time.

- Behind by `catch_up_ticks` (4) or fewer: it runs the missing steps one after another and sends once, for the
  last of them.
- Behind by more: it doesn't run the missing steps at once. Its clock runs slower than real time. The island's
  time scale is its ticks each second divided by 64, so 1 is real time and 0 is stopped.
- The heartbeat carries the island's tick and its time scale. A client predicts against the island's clock,
  not its own. The packet's velocities are already in micrometers a tick, so a client advances them by island
  ticks.
- No tick is skipped, so physics and a script that counts ticks stay exact. An overloaded island feels slow,
  never wrong.

## The ladder

> Decided, not yet built.

An island under load degrades in this order. Each rung has a number in `tick.ladder` of
[`core.json`](core.json) and a gauge, and the heartbeat announces the rung in force. Load is the share of a
tick period spent stepping and sending, averaged over the last 64 ticks. An island climbs back in the reverse
order.

| Rung | What the island does                               | When                                                              |
| ---- | -------------------------------------------------- | ----------------------------------------------------------------- |
| 1    | Coalesces commits into wider spans                 | A commit is still in flight when the next tick ends               |
| 2    | Halves the send rate of the outer halos            | Load reaches `lower_outer_halos_at_load` (0.75)                   |
| 3    | Lets a quiet body sleep longer before it's checked | Load reaches `stretch_quiet_sleep_at_load` (0.85)                 |
| 4    | Slows time                                         | It's behind by more than `catch_up_ticks` (4)                     |
| 5    | Refuses a new action with the answer "busy"        | The time scale reaches `time_scale_floor` (0.25)                  |
| 6    | Stops accepting input                              | It's at the floor and still behind after `stop_input_after_ms` (2000) |

Halo 0 keeps its full rate on every rung but the last.

## A database stall

> Decided, not yet built.

A recovery of the transaction system, or an overloaded cluster, stalls the commits of every island together.
To a person in the world, a stall looks like this:

1. Inside the durability window, nothing changes. Motion continues from memory.
2. At the bound, time slows to a stop. Bodies hold their last positions, people stay in view where they were,
   and voice is still relayed. The heartbeat says the time scale is 0.
3. An action is held in a queue and shows as pending. The queue is bounded by `action_queue.count_max` (64) and
   `action_queue.age_max_ms` (2000). Past either bound, a new action is refused with "busy", and a held action
   that grows too old is refused too.
4. Nothing is acknowledged that isn't committed. When commits return, the held actions commit in the order
   they were queued, and time starts again.

## The lease under a stall

> Decided, not yet built.

One writer for each island is what makes memory safe, and only the lease gives that. The lease is renewed by
committing: every span commit and every action commit reads the lease row and fails if it has changed.

- The term is `lease.term_ms` (3000) and the margin is `lease.margin_ms` (750). Both are lengths of time, each
  measured on one clock: the run-loop clock of the process that does the measuring. No process compares a
  reading of its clock with a reading of another's.
- The holder counts from the moment it sent its last commit that succeeded. After the term less the margin
  (2250 ms) with no success, the island stops acting on its own: it sends nothing that claims authority, and
  it applies no action.
- A claimant counts from the moment it first read the lease row in its present state. It may claim only after
  a whole term in which the row didn't change. The margin covers the difference in rate between two clocks.
- The age bound of the action queue (2000 ms) is under the term less the margin, so every held action is
  answered before the island goes quiet.
- A claim is a commit too. While no commit can land, nobody can take the lease.
- When commits return, the holder's next commit reads the lease. If it still holds it, it goes on. If it
  doesn't, it throws its memory away, and the new holder's rows are the world.

The fence is the lease row's owner and epoch, never a clock. The clocks decide only how soon another node may
take over, and that a holder goes quiet before one does.

## Unknown commit results

> Decided, not yet built.

FoundationDB can answer a commit with "unknown": the transaction may or may not have committed. Each case is
retried safely.

- A span commit carries its island, its span, and a sequence number, one more than the last. The transaction
  first reads the island's last committed sequence. If the sequence is already there, the span is done and
  nothing is written. If it's anything but the one before, another writer has been there, and the holder is
  fenced.
- A span whose result is unknown is frozen. It's sent again byte for byte under the same sequence, and the
  ticks stepped meanwhile wait for the next span. A retry never widens a span.
- A commit that timed out is an unknown result, not a failure: it may still land later. The island doesn't act
  as if it failed. The span stays frozen and is sent again. The sequence read makes a late landing harmless,
  and the lease read makes it fail outright if the holder has changed.
- An action carries its own request identity, and its transaction first reads whether that identity has
  committed. An action is never applied twice.
- An action whose commit timed out isn't answered "busy" until it's settled. A second transaction reads the
  identity. If it's there, the action committed and is acknowledged. If it isn't, the transaction writes a
  refusal under the identity, which the late commit then conflicts with, and the answer is "busy". Until then
  the action shows as pending. An action that was never sent is refused at once.

## Restoring or moving an island

> Decided, not yet built.

An island is restorable from its rows at any committed tick. See [The world](world.md#the-world).

- A new holder takes the lease, reads the rows, and continues from the last committed tick. It reads no
  history of ticks.
- It feeds the actions that committed after the span's place in the action log into its first tick, so no
  acknowledged action is missing.
- Its heartbeat carries a higher epoch and the last committed tick. A client that sees the epoch rise discards
  the motion it was shown after that tick.
- Moving an island on purpose is the same path with nothing lost: the old holder commits its last span and
  then transfers the lease.

## The situations the rules are checked against

> Decided, not yet built.

These eight situations are the frontier level "stays right when late" of [the gate](gate.md). Each runs in the
simulator with fault injection on, and in each, one seed gives one `Unseed`, twice, across seeds. There's no
model of them in the tree yet, so the table is the list of interleavings considered. The rules of the
two-holder, unknown-result, frozen-span, and kill rows were explored as a small explicit-state model with each
defect planted, and so was the timeout of the seventh row: a timed-out span that lands after the next span
was sent leaves every invariant standing, and a timeout taken as a failure breaks one. The settling of a
timed-out action isn't in that model. The simulator gates are the check that counts.

| Situation                                                     | The rule that makes it safe                                                                  | What the gate observes                                                                  | Planted defect, which must fail                                   |
| ------------------------------------------------------------- | -------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------- | ----------------------------------------------------------------- |
| A commit delayed by many ticks                                | One commit in flight; the next span holds the latest value of each changed row               | No tick is skipped, and the next commit's size is bounded by the changed rows           | With coalescing off, the queue grows without bound                |
| Overload                                                      | Bounded catch-up, then slower time; no tick skipped                                          | Time slows by the stated scale, the heartbeat says so, and a tick-counting script is exact | With skip-ahead planted, the count is wrong                    |
| A database stall longer than the durability window            | The simulation stops at the bound; an action is acknowledged after its commit                | Motion stops at the bound, actions queue, and none is acknowledged before its commit    | An acknowledgement sent before the commit is caught               |
| The authority killed in the middle of a span                  | The window bounds the uncommitted ticks; the action log is read from the span's place in it  | The world equals the last commit, the motion lost is within the window, and no acknowledged action is missing | With the window unbounded, the loss exceeds the bound |
| Two holders: a second authority takes the lease during a stall | Every commit reads the lease row                                                             | The first holder's late commit fails on the lease read and changes nothing              | With the lease read removed, both write                           |
| An unknown commit result                                      | The transaction reads the last committed sequence first                                      | Nothing is applied twice                                                                | With the sequence check removed, a span is applied twice          |
| A commit that times out and lands late, after the next was sent| A timeout is an unknown result: the span is frozen and sent again byte for byte              | Every tick the holder believes saved is in the rows                                     | With the span widened on a retry, or a timeout taken as a failure, ticks believed saved are missing|
| A span split into parts, killed between two parts             | The parts land beside the rows, and only the last part moves the committed sequence          | The world equals the last whole span                                                    | With the parts written over the rows, the world mixes two ticks   |

## FoundationDB's limits and how the tick keeps inside them

The numbers are those of this fork's FoundationDB 8.0: its knobs, and the FoundationDB documentation's pages
on known limitations, transactions, and the architecture.

| Limit                                  | What FoundationDB says                                                                                                                                              |
| -------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| How long a transaction lives           | 5 seconds, counted in versions from its read version: 5,000,000 versions at 1,000,000 a second. After that a read or a commit fails with `transaction_too_old`       |
| How big a transaction is               | At most 10,000,000 bytes of affected data: the keys and values written, and the keys and ranges read. A design should stay under 1,000,000 bytes                     |
| How big a key or a value is            | A key is at most 10,000 bytes, and a value at most 100,000 bytes                                                                                                     |
| How commits are ordered                | Every commit of every island goes through one pipeline. It gives each commit a version, checks its reads for conflicts, and makes it durable in the logs             |
| A recovery of the transaction system   | No commit lands until it ends. That's typically a few hundred milliseconds and sometimes a few seconds. Versions jump ahead by about 90 seconds, so every open transaction fails with `transaction_too_old` and must start again |
| A commit with an unknown result        | `commit_unknown_result` (1021): the transaction committed or it didn't, and it's no longer in flight                                                                |
| A transaction's own timeout            | The `timeout` option, in whole milliseconds from 0 to 2,147,483,647; 0 means none, which is the default. It's counted from when the transaction is created or reset, and it runs on across the retries of a retry loop. A database handle can set a default for its transactions |
| A transaction that timed out           | `transaction_timed_out` (1031): the transaction is cancelled, and every use of it fails until it's reset. It isn't retried by the retry loop. A commit it cut off may already have landed, or may land later |
| A limit on retries                     | The `retry_limit` option, from -1 to 2,147,483,647; -1 means no limit, which is the default. Past the limit, the retry loop raises the last error                    |
| Conflicts                              | A transaction that read a key fails to commit, with `not_committed` (1020), if another transaction wrote that key after its read version                             |
| Versionstamps                          | 10 bytes, unique, and increasing with each committed transaction: 8 bytes of commit version, then 2 bytes of order inside the commit batch                           |

> Decided, not yet built.

The rules that follow:

- A span commit is split across transactions when its affected data nears `commit_split_bytes` (500,000), half
  of what FoundationDB advises. Each part reads the lease. The parts land beside the rows under the span's
  sequence, and only the last part moves the committed sequence, so a reader never sees half a span.
- A row is small. A thing bigger than a value, such as the geometry of a build, goes to the content store, and
  the row holds its digest.
- No transaction is held open across a simulation step. A commit begins when it's sent, reads the lease row
  and the committed sequence, writes, and commits. A retry is a new transaction.
- Nothing reads at a stale version to save a round trip where the result feeds a committed decision. There's no
  snapshot read and no reused read version on that path.
- The number of commits an island makes each second is bounded and doesn't depend on the tick rate. So adding
  an island spends a known share of the one pipeline: at most 32 span commits a second, and its actions.
- A recovery is a stall. A typical one is about as long as the durability window, so it can stop time for a
  moment on every island in play. A long one stops time for seconds, and one longer than the term less the
  margin makes every island go quiet until commits return.
- An unknown result is settled by the sequence read, not by FoundationDB's automatic idempotency, which its
  documentation calls experimental.
- The lease is fenced by an ordinary read of the lease row in every commit. The read puts the row in the
  transaction's conflict set, so a claim that lands first makes the commit fail.

### Each transaction sets its own timeout

> Decided, not yet built.

Five seconds is the ceiling, not the wait. A timeout can be any whole number of milliseconds up to it, and
every transaction the authority makes sets its timeout and its retry limit explicitly, to the bound its purpose
needs. No transaction runs on the default, which is no timeout and no limit. The values are in `tick.timeouts`
of [`core.json`](core.json). One timeout covers a transaction and its retries; sending a span again is a new
transaction with a new timeout.

| Transaction                         | Timeout                           | What bounds it                                                                                                     | Retry limit |
| ----------------------------------- | --------------------------------- | ------------------------------------------------------------------------------------------------------------------ | ----------- |
| A span commit                       | `span_commit_ms` (200)            | The durability window (250 ms) and the lease margin (750 ms). The window is the smaller, so it binds                | 2           |
| A lease claim or renewal of its own | `lease_renewal_ms` (500)          | The lease margin (750 ms)                                                                                          | 2           |
| An action                           | `action_ms` (2000), less its wait | The age bound of the action queue (2000 ms): a person waits a stated time, never five seconds of nothing           | 2           |
| Reads when an island is taken       | `restore_read_ms` (5000)          | The ceiling. Nothing waits on a frame. The claim comes first, so the read may take several transactions            | 5           |

- A span commit's timeout is under the lease margin, so a stalled commit is given up before the lease can pass
  to another holder. It's under the durability window too, so the island knows a commit has stalled, and has
  sent the span again, before it must stop advancing.
- A timeout that's too short does no harm to the rows, because a timed-out commit is treated exactly as an
  unknown result. See [Unknown commit results](#unknown-commit-results). It costs only a second send, so the
  calibration keeps each timeout well above the 99th-percentile commit latency.
- A recovery of the transaction system is longer than a span commit's timeout. Every span in flight then times
  out and is sent again, at most once every 200 ms for each island.

## Capacity and passing

A tick costs `step(owned) + AOI(owned × neighbors-in-halo-0) + halo-read`, where AOI is the area-of-interest
pass. By design, the commit isn't on the tick's path: a span costs `commit(changed owned)` once, however many
ticks it covers. At a fixed density, the number of neighbors in the bubble is constant, so the cost is linear
in owned entities. It's also linear in cores when you add cores along with world. The outer halos add only
their bounded per-ring budget.

The cost stops being linear in three cases: when density rises, when the party pins one tile to one core, and
when the slowest core holds back the rest. To keep it linear, use tiles that are big relative to the halo
radius, bound the density of each tile, and keep the cost of each entity low.

On the wire, an entity is a fixed 100-byte packet, so the send cost is 100 bytes multiplied by the visible
entities and by the rate. A quiet entity sends nothing, the decoder dead-reckons so the authority sends fewer
frames, and a looped keyframe costs only its changes.

To calibrate, keep the step under one tick period, and keep the 99th-percentile commit latency well under the
durability window, as you add islands and FoundationDB roles. Beyond the first, time slows. Beyond the second,
time stops at the bound. A commit takes about 13 ms on a desk, and a tick period is 50 ms at 20 ticks a second
and 15.6 ms at 64.

The only measurement is one desk run of the migration gate at commit `7605721`. This document claims no player
count, throughput, or cloud result, and no number for what the commit pipeline carries.

## Ticks

- The world has one counter, which goes up by 1 every tick. The target is 64 Hz, a budget of 15.6 ms. The
  running rate is 20 Hz, and a physics island measures 30 to 40. See [The tick](#the-tick).
- A span commits under the owner-key lease (op 32). The commit writes the changed state and moves the last
  committed tick to the span's last tick.
- A silent island ticks cheaply. When nothing is held, pending, or forced, the island renews its lease with a
  digest only, about once a second. Its heartbeat still goes out.
- Each tick is stamped with a hybrid logical clock: an unsigned 64-bit value with 48 bits of milliseconds and
  16 bits of counter (`Hlc.lean`, `IslandClock.lean`). A node that starts to host an island reads the island's
  last committed stamp and applies `Hlc.recv` before its first stamp, so no host stamps at or below a committed
  tick.
- A receiver keeps the newest tick for each `(zone, gid)` pair and drops a frame whose tick is strictly lower.
  The stamp is a clock, not a step count, so the difference between two stamps isn't a number of ticks. When
  time slows, the stamp keeps real time and the tick number keeps island time.

## What each authority does today

Three programs hold an island today. None of them writes behind, and none announces a time scale.

- netphysd, the program that runs the world today. Its islands tick one after another. Each tick steps and
  then waits on its own commit, and a tick's frames go out only after that commit. So nothing uncommitted is
  ever shown, and the commit's latency caps the rate. A tick that starts late isn't followed by an extra step:
  the next tick is due one period after the late one began, so the island runs slower than its target and says
  nothing about it. Each commit reads the lease row's owner and epoch, moves the last committed tick forward by
  exactly one, and renews the lease. That one-step move is also how an unknown result is settled, and after a
  conflict or a timeout the same bytes are sent again. No program sets a transaction's timeout or retry limit
  today, so a stalled commit is waited on with no stated bound. The lease's term is 3000 ms. A pass renews it every
  third of the term, and its expiry is written in the row as a time of day in milliseconds from the wall clock.
  An action such as a grab commits in its own transaction and is an input to the next tick. A silent island
  commits once a second.
- The simulation workload of the authority's owner loop. It keeps one tick's commit in flight while it steps
  the next tick, and waits for that commit before it sends another. That's an overlap of one tick with no
  coalescing, and it's the starting point for write-behind. It takes time from the run loop.
- The island-authority role, recruited by the cluster. It claims an island's lease and commits an empty fenced
  tick every 1/64 second, waiting on each. It takes time from the run loop, and its term is 3000 ms. The task
  `authority_on_role` of [the plan](CORE.md#the-plan) moves the tick to it, and the task `write_behind` builds
  this page on it. The program keeps its present behavior until its responsibilities have moved.

Because the program writes its expiry from the wall clock and the role from the run loop, the two must not
contend for one zone until the lease is measured as [The lease under a stall](#the-lease-under-a-stall) says.

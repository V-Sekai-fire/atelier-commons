# The authority as actors

This page covers what it means for the authority to be full actors, what is not an actor yet, and the order in
which the authority's work moves onto the recruited role. Read [CORE.md](CORE.md) first, then
[the tick](tick.md).

## Two authorities, side by side

Two programs can hold an island today:

- `netphysd` is a program of its own. It links the client library and nothing of the server, and a gate
  (`netphysd-seal`) keeps it so. It has its own event loop, a network thread, and blocking calls. It can't be
  turned into actors in place.
- The island authority is a role that the cluster controller recruits onto a worker, and recruits again when
  its process dies. It is coroutines on the one run loop. It is switched on by the knob
  `ISLAND_AUTHORITY_ENABLED`, which is off unless a test or an operator sets it.

The work moves from the first to the second one responsibility at a time. After each move the system runs end
to end, and `netphysd` keeps serving what hasn't moved.

The two never hold the same zone. See [the open point on the lease's clock](#open-point-the-leases-clock).

## What "full actor" means

Each rule is something a gate checks.

- Every piece of concurrency is a coroutine on the one run loop. The gate `actor_scan` fails on a thread, a
  thread pool, a mutex, a condition variable, an atomic, a private event loop (`epoll`, `poll`, `ppoll`,
  `select`, `WSAPoll`, `eventfd`), a blocking socket call, a sleep, a read of the system's clock, a read of the
  system's random source, and `fork`.
- Time comes from the run loop's `now()`, randomness from the deterministic generator, and sockets and timers
  from the network layer. So the same code runs under the simulator, where one seed gives one run.
- Each stateful part is a state machine with a mailbox. The machine reads no clock, touches no socket, and
  awaits nothing. It takes one event at a time and answers with the actions to carry out. A shell carries them
  out, and what a transaction or a socket gives back arrives as another event. The actor that runs a machine is
  `fdbserver/spatial_fabric/state_machine.h`, the same file the map host uses. There is one copy.
- Its state is in FoundationDB rows, so a role that is recruited again resumes. What it holds in memory is a
  cache of what it has itself committed, plus the motion it hasn't committed yet, and only while it holds the
  island's lease.
- It is recruited by the cluster controller, and recruited again when its process dies.
- No container is iterated in an order that depends on anything but the seed.

The scan doesn't yet check three things that also keep a program from being an actor: configuration read from
the environment, operating-system signals, and blocking file reads. `netphysd` has all three.

## What isn't an actor yet

The gate `actor_scan` reads `fdbserver/islandauthority/`, `packaging/netphys-flow/`, the files directly in
`fdbserver/netphys/`, the load client, the shared state machine, and the authority's workloads. It counts the
lines in each file that name one of the things above. A file with such lines is on a list with its count, in
`gates/scripts/actor_scan_exceptions.tsv`. The gate fails when a count rises or when a file that isn't on the
list has any. The counts go down only.

| File | Lines | What they are |
| --- | --- | --- |
| `fdbserver/netphys/netphysd_main.cpp` | 20 | The client library's network thread; the monotonic and wall clocks; raw UDP calls; a blocking TCP listener for discovery; signal flags; the system's random source |
| `fdbserver/netphys/NetphysDrive.h` | 18 | The private event loop, and the nested wait that blocks the whole node on one transaction |
| `fdbserver/netphys/tools/netphys_loadclient.cpp` | 17 | Raw sockets, one for each bot; a `ppoll` loop; a sleep; the clocks; `fork` for its self-test |
| `fdbserver/netphys/netphys_wtclient.cpp` | 10 | Raw sockets, sleeps, and the clocks |
| `fdbserver/netphys/NetphysHost.h` | 6 | The system's random source, a socket, a poll, and the timer resolution on Windows |
| `fdbserver/netphys/NetphysMetricsPost.h` | 6 | A detached thread for name lookup, an atomic flag, and blocking TCP calls |
| `packaging/netphys-flow/NetphysdFlow.cpp` | 2 | The wall clock and the system's random source, for the certificate |
| `packaging/netphys-flow/NetphysFlowEdgeProof.cpp` | 2 | The same two, in the edge's proof |

That is 81 lines in 8 files. The role's own directory has none.

Two findings from the audit that a scan of names can't count:

- In `netphysd`, a list is filled from the network thread and emptied on the loop's thread with no lock
  (`NetphysDrive.h`). This is a data race today. It goes away with the thread.
- One container is ordered by a memory address: the map in `NetphysIncoming.h` that finds the newest push for
  each session. Its result is written out by arrival order, so nothing depends on the address today.

## The moves

One responsibility moves at a time. Each move is proven in the simulator on a zone the role holds: two runs of
one seed print the same `Unseed`, and a planted control fails.

| Move | What goes to the role | State |
| --- | --- | --- |
| 0 | The lease, and a fenced commit for one zone | Landed |
| 1 | The edge, and the relay of held cubes with no guest: sessions come up on the role; GRAB, TAKE, and RELEASE ask the rules, are committed, and are then answered; a holder's motion is delivered at its tick and written behind | Passes its gate with three instances recruited. `roles_together` passes with it |
| `roles_together` | Several instances of the role at once, judged by the visibility check against the world's oracle. See [below](#several-instances-of-the-role-judged-by-the-visibility-check) | Built. No score counts at present: see [the score](#what-is-judged-and-the-score) |
| 2 | Interest: each session is sent what is near on every tick, and everything else more seldom | Built, within an island and across islands |
| 3 | The tick with the guest: the resident world, its step, and its digest | Ready after move 2 |
| 4 | Several zones, scene rows, hold lapse, and silent islands | Ready after move 3 |
| 5 | Discovery and certificates: the certificate hash and the owner of a zone served by the map listener; rotation as a timer in a machine; the node's endpoint row | Ready after move 1 |
| 6 | The gauges sent by a coroutine, which is also the outbound client that sign-in needs | Ready after move 1 |
| 7 | Ghosts, merge, and split | Ready after move 4 |
| Last | `netphysd` becomes a start-up of the same actors for a desk with no cluster controller, or is retired; its seal gate is rewritten or removed in the same commit | Ready after move 7 |

### Move 1

The role is written to the tick's rule that a late commit degrades and doesn't break. See
[the tick](tick.md). Its numbers are the ones [`core.json`](core.json) gives under `tick`.

- **Motion is delivered at its tick, not at its commit.** A push from the session that controls a cube moves
  the cube in the role's memory at once. Each tick the island advances, every viewer is handed every cube that
  somebody holds, at the position the island has for it at that tick. Nothing waits for a commit.
- **Motion is written behind.** One transaction is in flight for the island at a time. While a commit is in
  flight, later ticks gather, and the next commit writes only the newest pose of each cube that changed, with
  the first and last tick it covers and a sequence number. A commit starts at most once a tick.
- **Every commit is fenced.** The commit's transaction reads the island's lease and writes nothing if the owner
  or the epoch has changed. A role that is fenced throws its cache away and ends; the cluster controller
  recruits again, and the new role reads the rows.
- **Every commit is safe to send again.** The transaction first reads the last committed sequence number. If
  the number is already one past the role's own, an earlier send landed, and nothing is written twice.
- **Every transaction says how long it may take.** A span's commit gives up after 200 ms, which is inside the
  durability window and the lease's margin. An action gives up after 2 s, the age an action may reach in the
  queue. Taking an island and reading a cube back may use 5 s.
- **Running out of time is never read as failure.** A transaction that gave up may still land. A span that
  gave up is kept byte for byte and sent again with its sequence number, so a late landing is recognised and
  a changed holder is refused. An action that ended with nothing known is answered "pending", and the
  role forgets what it knew of that cube until two spans have committed after it. Each span writes the lease
  that the action read, so by then the action can't land any more, and the cube's row is read again.
- **What can be lost is bounded.** The island's tick never runs more than the durability window, 8 ticks
  (250 ms), ahead of the last committed tick. At the bound the tick waits: no tick is skipped, and the
  island's time runs slower than the clock until a commit lands. A push that comes meanwhile still moves the
  cube.
- **A role that can't commit goes quiet before its lease can run out.** After the lease's term less its
  margin with no commit, it sends nothing that claims authority until a commit lands or it is fenced.
- **Actions wait for their commit.** GRAB, TAKE, and RELEASE are answered only after their transaction
  commits, and that transaction also reads the lease.
- **A grab asks the rules.** The transaction that commits a GRAB or a TAKE first asks the relational
  evaluator whether the player may: `may_grab(player, cube)` and `member(player, zone)`, read in that
  transaction. A player who is granted nothing is refused, and nothing is committed.
- **Each cube that is delivered says which tick it is of, and how far the rows are behind it.** Its `hlc`
  field carries the island's tick in the high 48 bits. The first 8 bytes of its payload carry the last
  committed tick, little-endian. The island's heartbeat carries both ticks too. No state is delivered with
  tick 0, and no viewer is handed a tick after a later one. A client orders motion by the heartbeat's epoch and
  then by tick, and discards older motion when the epoch rises. The place of the committed tick in the cube's
  packet is this move's choice, until [the entity packet](entity_packet.md) fixes it.

What the role keeps in rows for a zone:

| Key | Value |
| --- | --- |
| The lease (tag 12) | Owner, epoch, and expiry, as `netphysd` writes them |
| The committed sequence (tag 13, slot 0) | The number of write-behind commits, advanced by one in each |
| The committed span (tag 13, slot 1) | The sequence number of the last commit, the first and last tick it covered, and the epoch of the holder that delivered the last one |
| A shown cube, the tuple (`shown`, zone, gid) | The cube as the island showed it at the last tick of the committed span: its controller, whether it is a build, and its pose. Written with a span and with nothing else, so together with the span they are one delivered state |
| An instance's feed, the tuple (`island_feed`, instance id) | Where the instance takes the states that its neighbours' holders send |
| A cube's pose (tag 10) | The newest pose committed for the cube, 36 bytes as `netphysd` writes them |
| A cube's holder, controller, and clock (tags 9, 4, 5) | As the authority's commit writes them |
| The grants | `member` and `may_grab` facts of the evaluator, as the seeding tool writes them |

What move 1 leaves out, and where it goes:

- A hold doesn't lapse when its session goes away. That is move 4.
- Time slows only by waiting at the durability bound. The bounded catch-up and the time scale in the heartbeat
  are the task `write_behind`.
- The role opens its edge only under the simulator. Its session certificate comes from a seed that is a
  constant in the test, and a real edge needs a certificate that isn't. That is move 5.
- A participant finds the role's address from the cluster's own record of its roles, which stands in for the
  directory. Every participant uses the same stand-in. That is move 5 too.
- An instance holds one zone of a list of two. See [several instances](#several-instances-of-the-role-judged-by-the-visibility-check).

### The gates of move 1

The gate is `island_relay`. Everything runs under the simulator with fault injection on. The participants are
driven by a script and speak the public wire through the wire's own codec. They read no row, and have no
message, field, or route that a person's client lacks.

**The visibility check.** What a participant sees is judged per viewer and per tick against an oracle, not by
counting what arrived. For every tick the island delivered and every viewer that was up, the viewer was handed
that tick exactly once and after every earlier tick, and what it was handed is exactly the oracle's set at the
island's positions for that tick: the cubes within the halo of where the viewer stands, and nothing for a viewer
that stands nowhere. Every pose a participant accepts must be one it was handed. The island's ticks have no gap.

The check judges what each viewer was handed, which is the role's answer. A datagram can still be lost on the
way, and a newer state replaces an older one that hasn't left yet, so a participant may accept fewer ticks
than it was handed. It never accepts one it wasn't handed.

The level is eight situations, each on a seed of its own, each run twice to one `Unseed`:

| Situation | What differs |
| --- | --- |
| Restart | The role's process is restarted mid-run and recruited again |
| Late joiner | A third participant joins four seconds in |
| Loss | A tenth of the datagrams that reach a participant are dropped |
| Burst | The holder pushes four poses a tick |
| Slow commit | Every commit is 100 ms late, inside the durability window |
| Slow time | Every commit is 400 ms late, past the window, so the island's time runs slower than the clock |
| Two holders | A second holder takes the lease while the role's commits are stalled |
| Unknown result | Three commits land and report an unknown result |

A ninth run, where three commits land and report that they ran out of time, is judged the same way and isn't
counted in the level.

A peer crossing the 50 m and 52 m lines and a tile boundary aren't situations of this move, because this move
has no interest. They belong to move 2.

Each planted miss must be found in all eight situations:

| Planted miss | What the check reports |
| --- | --- |
| One viewer is handed nothing for four ticks in every 32 | A viewer left out |
| A tick is handed to each viewer twice | A tick delivered twice |
| The tick before is handed after a tick | A stale tick |
| A cube that nobody holds is handed to each viewer | A wrong set |
| A tick is handed stamped with tick 0 | A state with tick 0 |
| A viewer that stands nowhere is handed every held cube | A cube handed to a viewer that stands nowhere |

The other gates, each with a control that is a test file of its own and must fail:

| Gate | Planted control |
| --- | --- |
| A's poses reach B | No tick is delivered: B is sent nothing |
| After the restart, B is sent poses by a role recruited anew | Recruitment is switched off: nothing resumes |
| An intruder pushes a position for the cube A holds. Nobody is ever handed it | A pushes without holding the cube: nobody is sent it. And the holder check is removed: the intruder's position is delivered |
| The intruder, who is granted nothing, asks to grab a cube that nobody holds. It is refused and no row is written | The rule check is skipped: the grab commits |
| The role has shown motion it hasn't committed when a second holder takes the lease. Its late commit changes no row, and the role ends | The lease read is removed from the commit: both write |
| A commit lands and its result is reported as unknown. The sequence advances once | The sequence check is removed: the span is applied twice |
| A commit lands and is reported as out of time. The same span is sent again and the sequence advances once | The timeout is taken as a failure: a second span is written |
| Every cube delivered is stamped at most the durability window past its committed tick | None of its own; it is checked in every run above |

**The score, on one instance of the role, on December 24, 2026.** It was run on a development build, not
through the gate runner.

| Level or check | Result |
| --- | --- |
| A viewer is handed what the oracle says it sees | 8 of 8 situations, each with one `Unseed` on both runs |
| The ninth run, commits reported out of time | Passes, with one `Unseed` on both runs |
| Planted miss: a viewer left out | Found in 8 of 8 |
| Planted miss: a tick twice | Found in 8 of 8 |
| Planted miss: a stale tick after a newer one | Found in 8 of 8 |
| Planted miss: a cube that nobody holds | Found in 8 of 8 |
| Planted miss: a state with tick 0 | Found in 8 of 8 |
| The eight planted controls | Each fails by the workload's own verdict |

Two things the first runs taught, both kept as rules of the test:

- A planted miss must be certain to show. The cube that nobody holds was first found in 3 of 8 situations,
  because a push that reached the island at its durability bound moved nothing, and the cube never had a pose.
  The participant now moves the cube until its own feed shows it moved.
- A reply names a cube and not the request it answers. A late reply to a first GRAB was taken as the answer to
  the RELEASE that followed, and the release was never sent. The participant now takes a reply only after the
  step's own request has gone. The wire couldn't tell the two apart; it now can: see
  [an answer repeats its request's identity](#an-answer-repeats-its-requests-identity).

This score was for one instance. [Several instances](#several-instances-of-the-role-judged-by-the-visibility-check)
are judged below.

## Two defects of the present program that the role doesn't repeat

Neither is fixed in `netphysd` by this work.

- **A held cube's packet carries no tick.** `netphysd` fills the `hlc` field of a cube's frame from the cube's
  authority clock (`frameOfCube` in `NetphysSnapshot.h`). That clock is a count of the commits made for the
  cube. It isn't the island's tick, so read as a tick stamp it is 0. A client can't order such frames by
  tick, and a per-tick oracle can't be built on them. The island's tick is in the heartbeat only.
- **Grants aren't enforced.** The authority's commit (`rebacApply` in `NetphysCore.h`) checks only whether
  another player holds the cube. The `may_grab` and `member` facts that the seeding tool writes are read by
  the evaluator in a workload and by nothing in `netphysd`. So a player who is granted nothing can grab any
  cube that nobody holds. The feed gate's control, "an ungranted player commits nothing", means what it says
  only if the cube it asks for is free; if a granted bot holds it, the refusal comes from the hold.

## A known defect carried over: a session is its source address

The role's edge is the shared session table, and it has this defect unchanged.

- A session is keyed by the peer's address and port (`NetphysFeed.cpp`, lines 73 to 92, and the table at
  `NetphysFeed.h` line 205; the same key in `NetphysCore.h` line 637).
- A new QUIC context is built for every address that hasn't been seen. QUIC matches a packet to a connection
  by connection ID, but with one connection in each context that never helps.
- So a client whose address changes, by a rebinding in a network address translator or a headset moving
  between access points, gets a fresh context that can't decrypt its packets. Its session is lost, even with
  one instance.
- The role's machine names a connection by a number of its own that is never used again. The visibility check names a
  viewer by its address.

What it becomes: one QUIC context for each socket, serving many connections; sessions keyed by connection ID;
the source address updated when a valid packet arrives from a new one. Its gate is a participant whose address
and port change mid-session and that keeps its session and misses no tick by the visibility check, with the
control that sessions keyed by address lose it. Nothing new in the role assumes that an address identifies a
client beyond what the shared table already does. The connection-ID format that routes between several edge
instances is a later step.

## Several instances of the role, judged by the visibility check

This is the task `roles_together`. It has two levels: several instances of the same role at once, each island
judged by its own oracle; and two islands whose participants stand near each other, judged by the world's oracle
across them.

### What is built

- **An instance takes any free zone.** The role has a short list of zones, two today. An instance asks for the
  lease of each in turn, starting from one chosen by its own id, and holds the first it gets. An instance that
  finds none stands by and asks again every half second, so a zone whose holder is gone is taken when its lease
  has passed. The zone isn't a field of the recruitment request.
- **The cluster controller recruits three instances,** each on a worker of its own: the one the server record
  names, and two more. It recruits again when one dies. A worker that registers with an instance is neither
  halted for not being the named one nor put in its place.
- **Each instance writes its endpoint row** when it starts, in the shape the present program writes. The
  directory's stand-in reads a zone's lease for its owner and that owner's endpoint row for the address.
- **A session is told which island it reached by the heartbeat's zone.** An address can pass from an instance
  that held one zone to an instance that holds another. A participant that hears a heartbeat for a zone it
  didn't ask for leaves and asks the directory again.
- **A request that names another zone is refused** with the wire's error answer. The role doesn't send the
  present wire's redirect yet.
- **Within an island, a viewer is handed the cubes it sees:** halo 0 from where it stands, in at 50 m and kept
  to 52 m. A viewer stands at the cube with the lowest gid that its player controls, so it doesn't move when
  another of its cubes does. A viewer whose player controls no cube, and isn't in the world, stands nowhere and is
  handed nothing ([what every player sees](presence.md#what-every-player-sees)).
- **Past halo 0, and for people, a viewer is told of everything that is anywhere,** more seldom the farther it is.
  See [below](#everybody-however-far).
- **Across islands, a viewer is handed the cubes it sees too.** The next part says how.

### Across an island's border

The rule is [what every player sees](presence.md#what-every-player-sees), and the schedule is
[t+1](lockstep.md#deterministic-lockstep-and-t1).

**Halo 0 is live, from its owner.** When a holder has stepped its tick t, it sends what it shows for t straight
to the holder of each island that is near, in one message. The message goes one way, is sent once, and is never
waited for. It carries the island, the lease's owner and epoch, the tick, the last committed tick, and the cubes
that are near: who controls each, whether it is a build, and its pose. It is state only. No session, request or
answer crosses.

**The outer rings come from the rows, and only say who is near.** An instance reads its neighbour's shown rows, its
span and its lease, in one transaction. A cube of its own that is within halo 1 (200 m) of a cube of the neighbour's
is near, and near cubes are sent. So the exchange is open long before a walking peer reaches 50 m. Nothing read from
the rows is handed to a viewer.

**How often is the ring's own rule.** Ring n reaches 50 m · 4ⁿ and is read every 2 · 4ⁿ⁻¹ ticks. At each tick an
instance works out the ring that the neighbour's nearest cube stands in, from where its own cubes are now and what it
last knew of the neighbour's. The next reading is due by the nearest ring since the last one, because a cube that was
near and is gone at the next tick, on either side, may have left something behind that only the rows have:

| Ring | Reaches | Read every | Readings a second |
| --- | --- | --- | --- |
| 1, and halo 0 inside it | 200 m | 2 ticks | 16 |
| 2 | 800 m | 8 ticks | 4 |
| 3 | 3.2 km | 32 ticks | 1 |
| 4 | 12.8 km | 128 ticks | 0.25 |
| 5, and all beyond, and an island with no cube | 51.2 km | 512 ticks | 0.06 |

The contract names no last ring. Ring 5 is this role's: past it an island is heard of when something of it jumps, and
the reading only stands behind that.

**Nobody walks through a ring unseen.** At the contract's top speed of 32 m/s two things close at 64 m/s, which is 2 m
a tick. In one period of ring n they close 4ⁿ m, and the ring is 37.5 · 4ⁿ m wide: 37.5 times as much, at every n. The
rows that are read can be 8 ticks old as well, which leaves 7.5 times at ring 1 and more at every other. The gate
asserts it from the values in [`core.json`](core.json) for sixteen rings, past the edge of the frame. It is the idea
of the kinetic certificate, which the 50 m and 52 m band has as `sees_band` in `lean/VisCheck.lean` and which the tick
lanes are built on (`guests/microcKernel/FLOW_LANES.md`): what can't have changed yet needn't be looked at.

**What no speed bounds is told at once.** A cube that is newly shown (a grab, a build), that moves further in a tick
than the top speed allows, or whose island has a new holder has jumped. Its holder sends it to every neighbour, however
far, for eight ticks. The neighbour then knows of it, and the ring is worked out again in the same tick. An instance
that hears of a newer lease reads the rows at once. A session that resumes elsewhere, or an entering, moves no cube:
a viewer stands at its cube, and sight crosses overlays.

If all eight messages are lost, the cube is seen after the next reading of the ring it was in: 1 s in ring 3, and at
the worst 16 s in ring 5. Until then a viewer beside it is handed nothing of it, and is told nothing. A loss that long
is a quarter of a second in which nothing passes between two servers.

**When a state is delivered.** What came since the receiver's timer last fired is applied when it fires next, in
the order of zone, epoch and tick and never of arrival, and is delivered in that tick. That is the t+1. Nothing
blocks:

- The two islands' ticks are never compared. A neighbour's tick is placed on the receiver's clock by when the
  message is there: the first tick of the receiver after it. Two islands' timers stand at any phase to each other,
  so a state that is on time is the neighbour's newest tick or the one before it: at most one tick behind. It is the
  rule of [the tick](tick.md), that what is accepted during tick t takes effect at t+1, with each island on its own
  clock.
- When the next state is late, the last one is held, for the durability window (8 ticks, 250 ms), and then the
  neighbour's cubes are dropped. They aren't frozen for ever. A held state keeps the stamp of the tick it is of and is
  never stamped as a newer one, so a client sees that nothing newer has come. The same goes for an island whose last
  near cube is let go or walks away: it sends nothing more, and its last state stands for up to the window.
- A holder whose tick waits at the durability bound, or whose database is slow, goes on sending the state it has.
  So its cubes stand still or move at its own pace, as [the tick](tick.md) says of a slow island, and are not
  dropped. The receiver extrapolates nothing. A quiet holder sends nothing, and its cubes are dropped.
- A cube on the wire carries its own island's number, and that island's tick and last committed tick.

**Whose state it is comes from the lease.** The receiver takes no state of an older epoch than the neighbour's
lease row has, and drops one it has when the row changes hands. A viewer's own island is unchanged by this.

**What it costs.** For each pair of islands, in each direction:

- One message a tick while anybody is within halo 1, of 45 bytes a near cube and a fixed part. None otherwise, but
  eight for each jump.
- The readings of the table above, each of two rows and the island's shown rows. The runs count them, below.
- One more row in a span for each cube that changed.

The proofs that a ghost follows an island and is adopted (`ghost_differential.cpp`, `ghost_replay_proof.cpp`,
`throw_across_proof.cpp`) replay an island's inputs through its guest. The role has no guest yet, so nothing of
them is used here. They are for move 7.

### Everybody, however far

Nothing is hidden for being far away. Distance only decides how often a viewer is told.

| Ring | In at, kept to | A moving cube, at most every | A person whose step changed is told of again after |
| --- | --- | --- | --- |
| 0 | 50 m, 52 m | tick | 1 tick |
| 1 | 200 m, 208 m | 2 ticks | 2 ticks |
| 2 | no outer end | 8 ticks | 8 ticks |

- **A cube at rest is known to everybody.** It is told of again after 8 ticks, then 16, and so on to 512, in case a
  datagram was lost.
- **A person is told of when a viewer would be wrong about them.** Each viewer steps everybody on as they last went, at
  t+1. The role keeps what it last sent to each viewer, takes the same steps, and sends when the truth is another. The
  first change goes at once in every ring, and again 1 and 3 ticks later. Everybody is told of once a second besides. A
  viewer's own person comes on every tick.
- **Leaving is said, and silence is not leaving.**
- The tracked parts of the 32 nearest people in ring 0 are sent, and whoever has them keeps them to the 40th.

The rule is `sight_rings.h` and `people_intents.h`, which `netphysd` uses too.

**Between islands.** Each holder tells the holder of every other island what it has: on each tick the cubes within 224 m
of anybody or anything of the other island, every 8th tick all its cubes, and a person by the rule above. The receiver
steps the other island's people on by itself.

**Who speaks for a person.** Each HELLO of somebody who comes to an island counts up a number in the row (`visit`,
player), in the transaction that greets them. The holder with the higher number speaks. The holder they come from speaks
until it hears the other tell of them, and drops them in that tick, so nobody is told of twice or missing for a tick.
The new holder starts them where the old one's last word, stepped on to now, has them.

**The clocks of two islands.** Each message carries the count of the sender's timer, and gives back the count that it
last heard and how long ago. So a holder knows the length of a round trip in its own ticks, and takes a message to be
half the shortest one old. That is right to within one tick and half of what the two ways differ by, which is an eighth
of a metre for somebody who walks.

**A holder that dies** says nothing, so its people aren't gone. For the others they walk on for 8 ticks, as long as a
MOVE is held, and then stand until the next holder speaks of them, or for 5 s.

### What is judged, and the score

The level is three scenarios, each on two seeds, each run twice to one `Unseed`. Each island's participants
stand a kilometre from the other island's, so no viewer is within the halo of another island's cube.

| Scenario | What it shows |
| --- | --- |
| Two zones | Two instances each hold a zone on different processes, and a third stands by. Each zone's participants are handed their own island's ticks. Each zone's rows hold only its own cube's poses, and no instance holds two zones. A participant that names zone 1 to zone 0's holder has nothing committed |
| Contend | Zone 0's holder can't commit. It goes quiet before its lease can pass, an instance that stood by takes the island, and the first holder's late commit is fenced. No tick is delivered by the first holder after the second has the island |
| Kill each | Zone 0's holder is restarted while zone 1 delivers, then zone 1's while zone 0 delivers, then both. Another instance takes each island and goes on from the last tick the rows have, at most the durability window behind the last tick delivered |

The score on December 24, 2026, on a development build and not through the gate runner: **6 of 6 runs**, each
with one `Unseed` on both runs. The planted control of the contend scenario, a holder that goes on delivering
without its lease, fails as it must. The move 1 level still stands at 8 of 8 with three instances recruited in
every run, its five planted misses are each found in 8 of 8, and its eight controls each fail.

The visibility check gained three assertions for this: no tick is delivered by an instance after the rows have
named another holder for longer than a state takes to arrive; a new holder's first tick is no later than one
past the old holder's last and no more than the durability window before it; and no participant accepts a
state from an instance that no longer holds the island.

What the runs taught:

- Restarting one holder's process can cost the other island its holder. A restart that takes the transaction
  system with it stalls every commit, the other island's lease passes, and a standby takes it. The island
  resumes from its rows under a new holder; no tick is skipped by tick stamp, but its participants wait out the
  silence.

**The level across islands.** Two islands, 10 m apart where the table doesn't say. The viewer is zone 0's mover and
the peer is zone 1's; each is the other's viewer too. Each situation runs twice to one `Unseed`, and has to show
that it was at the boundary it is about.

| Situation | What it shows |
| --- | --- |
| Inside | The participants are a kilometre apart. Neither sees the other, and the only messages are the eight ticks after a cube is first shown |
| Near | Each sees the other's cube |
| A peer approaches | From 230 m to 10 m: in through halo 1, and then across 50 m |
| A peer leaves | From 10 m to 100 m: kept to 52 m, and then let go |
| The viewer crosses | The viewer walks from 90 m away to the peer |
| Contend | The viewer's holder can't commit, and another instance takes the island |
| The peer's holder killed | Its cubes are held for the window, dropped, and come back from the new holder |
| The viewer's holder killed | The new holder opens the exchange again |
| Messages lost | A peer approaches from 100 m while the test drops a tenth of the messages, makes a fifth one to four ticks late, and lets nothing through for half a second in every four |
| The second ring | The participants are 500 m apart. Neither sees the other, and the rows are read at the second ring's rate |
| A jump | From a kilometre apart, in the third ring, both movers jump at one moment to places 40 m apart. Each viewer is without the other for 3 ticks at most |
| A jump, and its messages lost | The same, and nothing passes between the holders for half a second from the jump. Each viewer is without the other for 48 ticks at most: a period of the third ring, the window, and a reading and a message |

What the check asks, for each viewer and tick:

- **The positions.** A viewer stands at its own island's tick that is being delivered. A neighbour's cube is where
  the neighbour's own record has it at the tick that is stamped on it. In at 50 m and kept to 52 m are both judged
  on that pair, and "kept" on what the viewer saw in the delivery before. What it was handed is exactly that set.
- **The state is the newest that had come,** by epoch and tick, from the record of what arrived. If one had come
  within the window and none was handed, that is a miss, and so is one held for longer than the window. So a state
  more than one tick behind is always one whose successor hadn't come. Those are counted, and laid to the
  messages the test held back, to the simulated network, or to none having been sent.
- **What was sent.** Each tick's state was sent to the neighbour with exactly the cubes that are near by what the
  holder knew then, and those that jumped lately. Where there are neither, nothing was sent.
- **The rings.** By the islands' own records, each reading came within its ring's period of the one before, and no
  ring was read oftener than its period. The ring is worked out by the check, and what the reader took it for isn't
  asked. A reading may come up to 194 ms late, which is three ticks and 100 ms, for timers that fire late. So one
  missed reading shows in the second ring and beyond, and not in the first.
- **A viewer that stands nowhere is handed nothing.** How many viewer-ticks it was kept from something is counted, and
  a run with too few fails.
- **An island that stands still gets no exception.** The contract gives a ring's rate as a number of ticks
  ([what every player sees](presence.md#what-every-player-sees)) and had no sentence about an island whose tick waits
  at the durability bound. So one was added, and that is a change of the contract: the fifth point of
  [a database stall](tick.md#a-database-stall). The role goes on by its timer in a stand, so that it knows who is near
  when it moves again. The check asks that of it: the same ring, period and lateness, in the stand as outside it.
- **Halo 1's rows** are a state the neighbour delivered, at most the window behind it when the reading began.
- **No state is of an instance that had lost its island.**
- What was delivered is folded into the run's `Unseed`, so two runs of a seed that differ in it differ in that.

The first run of this level was made before anything was built for it, on a check that held a neighbour's cube
against its island's newest tick. **It passed 1 of 8**, the situation where nobody is near:

| Situation, seed | Cubes of the other island not handed | Ended by |
| --- | --- | --- |
| Inside, 31 | 0 | Pass |
| Near, 32 | 694 | The oracle across islands |
| A peer approaches, 33 | 1252 | The oracle across islands |
| A peer leaves, 34 | 52 | A fault of the role: an action answered as not done had landed. See [settling](#a-session-and-whose-a-request-is) |
| The viewer crosses, 35 | 1382 | The oracle across islands |
| Contend, 36 | Not reached | The simulated database stayed slower than a span commit's timeout for the whole run |
| The peer's holder killed, 37 | 1142 | The oracle across islands |
| The viewer's holder killed, 38 | 1182 | The oracle across islands |

**No score counts at present.** The earlier runs of what was built since were made on programs whose compiler server may
have read another tree's files, so they are withdrawn. The table above is what the first run recorded, and it is history. Showing everybody to everybody, as described above, has only been checked by the compiler. It
has not been linked or run.

What changed in the check, and where it asks for something else than in that first run:

- A neighbour's cube is held against the oracle at the tick stamped on it, and not at its island's newest tick,
  which no other process can have. How old a state may be is asked apart, by the rules above.
- The contend situation is judged on seed 40. Seed 36 stays, and is judged as the other run on a database slower
  than the timeout is: the island may stall for the whole run, and then must break no rule.
- A peer approaches from 230 m and not from 100 m, so that the exchange is seen to open.
- A state that came before an instance had the island isn't its to hand on. The check meant to except that and
  didn't at the instance's first tick. It now excepts what came before the instance took the island, and nothing
  that came after.
- The readings made while an island stands still used to be counted against the time between its ticks, where there
  are no ticks, and rightly timed readings counted as too many. They are now each held to the ring the neighbour
  stood in. That can be worked out, because the island's own cubes stay at its last tick, and a reading now
  records which of the neighbour's ticks it brought back. A stand is counted from a tick that is 8 past the last
  committed one to the next tick, and neither of the two is of it. Three planted defects are new: the first reading
  due in a stand left out, one due on the first tick after a stand left out, and the wrong ring's pace in a stand only.

- Ten situations had run twice each and were never judged, and their results weren't in any score. A loop of the gate
  used the name of the list that holds them. They are judged now, and the names are read-only.
- A second reading that comes while the first is under way, and a session that is being opened again when the run ends,
  no longer fail a run by themselves.

### What an independent review found

The role was read by somebody who hadn't written it. Each of these was real. Each has a situation that shows it, and a
planted control that puts the old behaviour back and fails.

| The defect | What the role does now | Situation |
| --- | --- | --- |
| The lease's age was a count of the timer's firings. A process that stops for four seconds counts one firing, so its holder went on on a lease that had passed | The time is in every event, from the one clock that also stamps the lease, and the age counts from when the renewal was built | `late_timer` |
| A new holder's lease age began when its rows had been read, not when it claimed | The claim's own time comes with the event | `late_restore` |
| The lease wasn't renewed while the rows were read back, so an island that takes longer than the term to read was taken from each instance in turn | The lease is claimed first, then renewed three times in each term while the rows are read | `long_restore` |
| A range was read once, up to a limit, so an island came back without the cubes behind it | A range is read page by page to its end, each page in a transaction of its own. The lease is held meanwhile, so nobody else writes them | `many_builds` |
| An error that no retry mends was kept where nobody looked, and the island stood still for as long as the process ran | The error ends the instance, which gives its lease back and is recruited again | `commit_fails` |
| A session was its address, so a new connection from an old address was taken for the one before | A connection has a number that is never given again | `comes_back` |
| A push for a cube that never was made a read and a record | It is dropped | `strays` |

The rows of a neighbour are still read in one transaction, since they have to be of one moment. A neighbour with more
rows than can be read in two seconds is never known. That is open.

### Two kinds of mail

What comes to an island is of one of two kinds. A newer place makes an older one worthless. An action is never made
worthless by another.

- **Sequenced mail** has one slot for each key. The newer replaces the older before the island acts on it, and an
  older one that comes late is dropped. So a slow island never has a backlog of motion: when it can go on, it goes on
  from the newest.
- **Ordered mail** is kept, in the order it came, bounded in count and in age. It is answered, and never replaced.

| Mail | Kind | Its key | As it should be today? |
| --- | --- | --- | --- |
| A push of a held cube | Sequenced | Connection and cube, by the tick the sender wrote | Yes, since the check of this section |
| The poses of the next span | Sequenced | Cube | Yes, until the span is sent. Rows that were sent are sent again as they were, because they may have landed |
| A neighbour's live state | Sequenced | Island, by the lease's epoch and the tick | Yes. What came between two ticks is put in order at the next one, and the newest is taken |
| A neighbour's rows | Sequenced | Island | Yes. One reading is under way at a time, and the next replaces it |
| A state to a viewer, the heartbeat, the party's point | Sequenced | Connection and cube, or connection and island | Yes, in the edge's outbox: the newer replaces one that hasn't left |
| GRAB, TAKE, RELEASE with an identity | Ordered | Connection and identity | Yes. One past a bound isn't answered: nothing is certain of it, and the client asks again |
| GRAB, TAKE, RELEASE without one | Ordered | Connection, action and cube | Yes. One past a bound is answered as a conflict |
| A build, a Like, an entering | Ordered | Connection and the thing itself | Yes. One past a bound is answered as a conflict |
| HELLO | Ordered | Connection | Yes. One past a bound is answered as a conflict, and one for another zone is sent on at once |
| BYE | Ordered | Connection | Yes. Its count wasn't bounded before this section, and any connection could fill the queue. One past a bound isn't answered, and the client says it again |
| The first read of a cube the island doesn't know | Ordered | Cube | Only for a cube whose last action has no known outcome. A push for a cube with no rows is dropped, and nothing is read or kept for it |

The bounds are those of [the tick](tick.md): `action_queue.count_max` (64), and `action_queue.age_max_ms` (2000), past
which an action isn't begun. Every run checks both. In `island_relay_queue_flooded` a viewer sends 200 BYEs in a
row for sessions that don't exist, and each bound has a planted control that takes it away.

**The order of pushes.** Pushes are datagrams, so one can come after a newer one. The packet already has what tells
them apart: the `tick` of [the prop's payload](entity_packet.md#heartbeat-and-prop-payload), which on a push is the
client's own. The island keeps the newest one it has taken for each cube of a connection, and drops a push that is
older.

- It counts from the start for a new connection, for another session on the same one, and at a new holder. The client's
  tick needs to grow only while its connection lives. Eight bytes don't wrap around.
- Two pushes with one tick are taken as they come. The client's last push before it lets go can have the tick of the
  one before, with the speed set to zero, and has to count.
- A sender without a tick writes 0 in every push. Once a push with a tick was taken, a later 0 is older.
- The client's tick isn't the island's, so it isn't sent on to viewers.

In `island_relay_pushes_reordered` a fifth of the pushes leave one to three ticks late, behind newer ones, and a tenth
leave twice, half of the second copies with no tick. The run fails if none came after a newer one. Its planted
control takes the check away, and what a viewer is then shown goes back along the cube's way.

### What isn't built

- **A jump told to those it concerns.** It goes to every neighbour. With two islands that is one message a tick for
  eight ticks; with many it grows with the number of islands. It should go to the islands near the place jumped to,
  found by position: by the Morton-keyed rows, and
  [placement by position](innovations_authority.md#placement-by-position).
- **A top speed on a pushed cube.** An island takes any place a push names. [Moving](moving.md) has the authority
  clamp each step to 32 m/s, and it isn't built. On seed 34 a cube went up to 8.32 m in one tick, in 17 ticks of the
  run. The rule for jumps then tells the neighbours, so nobody is shown less; but the speed is one nobody may have.
- **People in the tests who walk by the island's tick.** They walk by the wall clock. While an island stands still at
  its bound they walk on, and at its next tick they are metres further. A client is to predict against
  [the island's clock](tick.md#a-database-stall), so this is the next change to the tests.
- **A keep-buffer at halo 1.** A cube that stands at 200 m may start and stop the exchange. No viewer sees that.
- **The messages in more than one part.** A state of very many near cubes is one message.
- **The feed row of an instance that is gone** stays in the rows. There is one for every instance there ever was.
- **No cube changes island in these tests.** A person does, in
  [the border's run](#everybody-however-far). A cube belongs to the zone it was grabbed in and a player stands at its cube,
  so neither can go from one island to another, and no run asks whether a viewer that does so keeps a cube between 50 m
  and 52 m that it saw a tick before. What each viewer saw is kept by one instance for one connection, by zone and gid.
  Whoever lets a person or a cube change island has to take that along, and bring a situation in which one does so in
  the band, with a control that forgets it. The same holds for a new holder: its viewers start with nothing seen, so
  a cube in the band is let go when the holder changes.
- **An island has no place.** A cube belongs to the zone it was grabbed in, wherever it is. So a session can't
  cross from one island to another by moving, and "the boundary" is only where two islands' cubes come near.
- **The per-layer control** of the visibility check, which waits for cubes to have a layer.
- **Partitions.** The simulator's network delays and loses messages in these runs, and no run cuts a holder off
  from its neighbour on purpose.
- **A third kind of role.** When accounts land, a participant signs in on the map host and the island
  authority on another process accepts its session. The harness starts participants from a list and finds each
  instance through the directory's stand-in, so a sign-in step goes before a participant's first request. It is
  written here and not built.
- **The edge and the island as two roles.** They are one role. Splitting them, so that an edge can die without
  the island restarting, is more than half a day and isn't started.
- **More instances than three after a controller changes.** A controller that takes over doesn't know the
  instances the one before recruited. It recruits its own, and a worker that already hosts one answers with
  it; the others live on unwatched.

### The row proposed for the queue

| Task | What it is | Gate | Planted control, which must fail | State |
| --- | --- | --- | --- | --- |
| `roles_together` | Several instances of the island authority at once: two zones each with its own holder on different processes, instances contending for one zone, each holder killed in turn; then the visibility check against the world's oracle across islands | The same-role level of `island_relay` passes on every run with one `Unseed`; for every viewer and tick, what the instances together hand a viewer equals `sees` over every island's positions, in 12 of 12 situations | A holder that goes on delivering without its lease; the lease read removed from the commit; a state taken from an instance that lost its island; and the ten planted misses across islands above | Built |

## The game loop's authority half

This is on the role only, in the simulator. See [build and party](build_and_party.md) for what the loop is.

### One path to the rules

Every action that needs a permission asks the rules by one path, and the question is read in the transaction
that commits the action. The grants are rows that another writer changes, so they are never read from memory
or in a transaction of their own. An action that is refused commits nothing.

| Action | What it asks | State |
| --- | --- | --- |
| GRAB, TAKE | `may_grab(player, cube)` and `member(player, zone)` | Built |
| Build | `circle_owner(player, circle)` | Built |
| Like | Not decided here | Not built |
| Enter an overlay | Not decided here | Not built |

The fence is on the same path: the transaction reads the island's lease before it asks, and commits nothing
when the holder has changed.

### The build

A build in its thinnest form places one thing at a position. It is an action: it is decided and committed in
one transaction, answered after the commit, and in the island from the tick after.

**The command, proposed and not reserved.** A build is a `command` of type 2. The heartbeat is type 1, and no
other number is taken. Its run is 76 bytes, little-endian:

| Bytes of the run | Field | Type |
| --- | --- | --- |
| 0–3 | `zone` | u32 |
| 4–7 | `gid`, the id the placed thing gets | u32 |
| 8–11 | `player` | u32 |
| 12–15 | `circle` | u32 |
| 16–19 | `creator`, the creator name it credits | u32 |
| 20–51 | the content address of the work: the SHA-512/256 digest of its casync index | 32 bytes |
| 52–75 | position, micrometres | 3 × i64 |

Its `class_owner` is `0x80000000` and its `sub_index` is `0x004c0002`. The answer is the wire's present reply:
an outcome and the `gid`. The circle and the creator name are numbers that rows give meaning to. Neither is the
session or the account that sends the command. The player is still whatever the client writes, as it is for a
grab; see [who a session is](#open-point-who-a-session-is).

**What the transaction does.** It reads the lease. It reads the row of the place: the same build already there
is answered as committed, which is what makes an attempt that ran out of time safe to send again; anything
else there, or a cube somebody controls, is refused. It reads the work's row. Then it asks the rules, writes
the build's row, the work's row, and the pose, and commits.

**The two circle rules.**

- Only a circle's owner commits a build under it. The transaction asks `circle_owner(player, circle)`. A
  build may credit any creator name.
- One work, one circle. A work is its content address, which the content format fixes: the SHA-512/256 digest
  of the work's casync index. BLAKE3 is for what no format fixes. A work already committed under one circle is
  refused under another. This one is a row the transaction reads and compares, not yet a question to the evaluator,
  because the present evaluator answers from facts and the comparison is "no fact with another circle".
  **This is a divergence from the standing rule that permissions are asked of the rules.** It is a comparison
  in the host, not a rule. The evaluator proves a goal from facts and rules and has no negation, so it can
  prove that a work is under a circle and can't prove that it is under no other. Two ways would make it a
  rule: negation as failure in the evaluator, with the search's completeness as a condition, which it
  already reports; or a functional dependency on the `work` relation, one circle for each address, checked
  by the store when a fact is written. The second is the better fit, because it is a property of the data
  and not of one action. Neither exists.

**The rows.**

| Key | Value |
| --- | --- |
| The tuple `("build", zone, gid)` | The build's 76-byte run, then the island tick the holder was at, u64 |
| The tuple `("work", content address in hex)` | The circle, u32 |
| The cube's pose (tag 10) | Where it was placed |

A build is seen like a held cube, though nobody holds it: a viewer is handed it when it is within the halo.
An instance that takes the island reads its builds back from the rows.

**The gate** is the scenario `build` of `island_relay`, on two seeds, each run twice to one `Unseed`:

| Gate | Planted control |
| --- | --- |
| A's build under the circle it owns is committed and answered. It is in no tick before its commit and in every tick after, at the committed position, also under the instance that takes the island after a restart | The build is in the island from the event that asks for it |
| B asks to build under a circle it doesn't own. Nothing is committed and the thing is in no tick | The owner check is removed: it commits |
| A third participant asks to build the same work under its own circle. Nothing is committed | The work check is removed: it commits |

The score on December 24, 2026, on a development build and not through the gate runner: **2 of 2 runs**, each
with one `Unseed` on both runs, and each of the three controls fails by the workload's verdict. The move 1
level stands at 8 of 8 and the same-role level at 6 of 6 on the same build.

### The party

The party is a point that jumps on a seeded schedule. No build moves it.

**The schedule is one pure function on both sides,** in integers only, so that the authority and a client get
the same point bit for bit. Its statement is at the head of `client/cube_sandbox/party_schedule.gd`. The
authority's is `fdbserver/islandauthority/party_schedule.h`, a port of it. The one copy of the cases is
[`party_vectors.json`](party_vectors.json): 38 vectors, 16 of them reflected at the bound, and three outputs of
the generator. A second program wrote them from the statement, and both sides' tests read that file. The
authority's first schedule, with sixteen fixed directions and a start at the origin, is withdrawn.

- The party is at `(x, z)` on the ground plane, in micrometres.
- `draw(seed, k)` is the `k`-th output of `splitmix64` started at the seed, `k` from 0, with its lowest bit
  dropped.
- At period 0, `x` and `z` are each `-bound + draw % (2 × bound + 1)`, from draws 0 and 1.
- At period `n`, the point before moves `max_jump` along `(dx, dz)`, where `dx` is `draw(2n) % 65536 - 32768`
  and `dz` is `draw(2n + 1) % 65536 - 32768`, or `(1, 0)` when both are 0. Each component is
  `sign × (|d| × max_jump × 1024) ÷ isqrt((dx² + dz²) << 20)`, the divisions rounding down.
- Each axis is then reflected into the bound, as a ball is by two walls.
- The bound is the half side of the reachable region less the margin.

**The period is the island's tick divided by the period's length.** So the party is a function of the seed
and committed state. A holder that takes the island announces the period its tick is in, with at most the
durability window lost, and two instances would announce the same party for one island.

**The announcement.** Its layout is [the party's in `commands.md`](commands.md#the-party): a `command` of type 4. The
authority sends it to every session as it sends the heartbeat, at most once in a heartbeat's period; a newer one replaces
one that hasn't left. Its `sub_index` is `0x002c0004`. Its run is 44 bytes, little-endian:

| Bytes of the run | Field | Type |
| --- | --- | --- |
| 0–3 | `zone` | u32 |
| 4–11 | `seed` | u64 |
| 12–19 | `period` | u64 |
| 20–27 | `x`, micrometres | i64 |
| 28–35 | `z`, micrometres | i64 |
| 36–39 | `radius`, millimetres | u32 |
| 40–43 | ticks to the next move | u32 |

The authority's earlier proposal was type 3 with the radius in micrometres and the tick of the next move in
place of a count of ticks, and no seed. It is withdrawn: the client's fields fit, and they carry the seed.

**Two things are open for the contract.** Neither side should settle them alone.

- *The reachable region.* `event` in [`core.json`](core.json) gives `max_jump_m`, `radius_m`, and `margin_m`,
  and no size for the region that the jump is reflected into. Both sides take a square of 1000 m half side
  about the origin, which is the world the Morton codes cover, so the bound is 900 m. The vectors carry the
  bound as an input, so a change of the region changes a constant on each side and not the function.
- *The seed's reveal.* `event.seed` reads "revealed at session start", and the contract has no command that
  carries it. Both sides now carry it in the party's announcement. That is the choice proposed here, over a
  field in the heartbeat: the heartbeat's 36 bytes stay as they are, a session that joins late has the seed
  with the first announcement it hears, and the seed sits beside the only thing computed from it. What it
  costs is that the seed is said again several times a second.

**The rows.** The seed is the tuple `("party_seed")`, a u64 that an operator writes; an instance reads it when
it takes an island. An island's party is the tuple `("party", zone)`: period, `x`, `z`, and the seed they are
of. The holder writes it with the span in which the party moved. A holder that finds no row, or the row under
another seed, takes the point from its own seed for the period.

**One party for each island, and the documents say one for the world.** `event` says there is one party at a
time. The role keeps one for each island, because each island counts its own ticks, and two islands' ticks
don't agree. With one seed every island follows the same schedule, each at its own tick. A party for the world
needs a clock for the world, which nothing has yet.

**The role's period is the contract's:** 1920 ticks, a minute. The scenario shortens it to three seconds so that a
run sees several jumps.

**The gate** is the scenario `party` of `island_relay`, on two seeds, and a step that checks the vectors:

| Gate | Planted control |
| --- | --- |
| The generator's outputs and every vector's point are what the authority's function computes, and a vector is marked reflected exactly when the reflection moved it | A schedule without the reflection; a schedule that takes every later period as the first |
| Every announcement a participant hears carries the seed and is the schedule's point for its period, with the schedule's radius, and its next move is at the tick the period ends. No period is announced at two points | The party jumps by another period's draw |
| After the holder's process is restarted, the instance that takes the island announces the period the island's tick is in, and the party's row is the schedule's point for its period | A holder that takes the island counts the periods from zero |

A session doesn't receive each announcement exactly once: the announcement is repeated like the heartbeat, on
datagrams that can be lost, and a client keeps each period the first time it hears it. The check is that what
a participant keeps is each period once, in order, at the schedule's point.

The score on December 24, 2026, on a development build and not through the gate runner: the authority's
function agrees with all 38 vectors and the three generator outputs, and both planted schedules fail; the
scenario passes **2 of 2 runs**, each with one `Unseed` on both runs; and both controls fail by the workload's
verdict. The game loop's level is 4 of 4 with the build's two runs, and the other levels stand at 8 of 8 and 6
of 6 on the same build. The client's own test, repointed at the shared file, passes on the client's engine
build run headless: 38 vectors agree and its three controls are caught. The vectors are a test input only.
No code that ships reads them, so an exported client, which can't read outside its project, doesn't need
them.

### The Like

A Like is given to a committed build, once by each giver. There is nothing that takes one back and nothing
that gives one against: no such command exists, and the transaction only ever adds.

The command is [the Like of `commands.md`](commands.md#the-like): type `5`, a run of 20
bytes, little-endian: zone u32, gid u32, the build's commit counter u64, the giver's player u32. On the role a
build's commit counter is the island tick in its row. A Like that names 0 is for whatever build stands on the
cube; one that names another number than the row's is refused.

It is decided in its own transaction, fenced by the lease like any action:

- the build's row is read: with none, or with another commit counter, the Like is refused and nothing is
  written;
- the giver's row for this build is read: if it is there, the answer is that the Like is given, and nothing
  is written;
- otherwise the giver's row and the build's count are written together. The row is the tuple
  (`like`, zone, gid, giver) and holds the party's period at that moment; the count is (`likes`, zone, gid).

The giver is answered after the commit.

| Gate | Planted control |
| --- | --- |
| A Like for A's committed build is answered as given, and its row is in the rows when the answer comes | The giver is answered when the Like is asked, and the commit comes a second later: the row isn't there |
| The same giver gives again, twice, and a second giver gives once. All are answered as given. The count is 2, and there are two givers' rows | The giver's row isn't read: every asking is counted, and the count isn't the number of givers |
| A Like for a cube that is not a build, and a Like that names another commit counter, are refused, and nothing is counted for them | None |
| From the rows alone, in the shapes the rule reads, the rule features the build | None |

What isn't built, and what is open:

- A build's count isn't delivered to viewers. The giver is answered; nobody else is told.
- The giver is the player number the client writes, like every player number here until a session is more
  than an address.
- A Like's answer names the cube, like any answer. A command carries no identity of its own yet; a Like needs
  none to be safe, because its row is what makes it once.
- Nothing asks the rules whether this giver may give a Like: the contract doesn't say that anybody may not.
- A creator can give a Like to its own build. Nothing in the statement of the Like forbids it.

### What the party features

The rule is the client's, taken whole: `client/cube_sandbox/featuring.gd` states it, and
`fdbserver/islandauthority/featuring.h` is the same function in the role's language. Four slots a period;
Likes counted over 60 periods; a build sits out 4 periods after it is featured; one slot a circle in a
period; the first slot kept for work never featured; the rest drawn with weight 1 plus recent Likes; three
tiers taking turns, by a circle's Likes (under 10, under 100, more). Every number is provisional, and each
is a named constant.

The client's choices are matched and not contested: the draw's weight is 1 plus the recent Likes, and the
tiers are those bands.

The cases are one file that both sides read, `featured_vectors.json` beside this page. It had three
scenarios and 34 periods, written by a program that is neither side. It has a fourth now, **two creator names
in one circle**: six builds, four of them under one circle by two creator names, and one under another
circle by one of those names. This side wrote it. The client's own test, run headless on the client's engine
build, agrees with all 44 periods, so the two functions agree on it.

| Gate | Planted control |
| --- | --- |
| The function features, in each of the 44 periods, what the vectors say | Each rule taken away is caught: without the kept slot 23 periods differ, without the sit-out 39, without the one slot a circle 27, with one scale for all tiers 13, with Likes ignored 13 |
| One circle holds one slot in a period, whatever creator names are under it | The limit counted by creator name: in the new scenario the circle gets two slots, and 6 periods differ. The other scenarios give no creator names and don't tell the two apart |

The score on December 24, 2026, on a development build and not through the gate runner: with the Like in the
build scenario, the whole suite passes on one build, each level run twice to one `Unseed`: the move 1 level 8
of 8 with its four runs beside it, the same-role level 6 of 6, the game loop's level 4 of 4, the five planted
misses each found in 8 of 8, and each of the 21 controls failing by the workload's verdict.

The role doesn't select anything yet. The rows it writes are what the rule reads (a build's circle and
period, a Like's build and period), and the test selects from them once. Selecting each period, writing what
was featured, and announcing it with the party are not built.

### Entering an overlay

Entering is the verb that [overlays](overlays.md) calls `LAYER`: one act with one question, asked of the rules
on the one path every action uses. No wire had it, so the command is a proposal, with numbers that aren't
reserved: type `6`, a run of 16 bytes, little-endian: zone u32, player u32, overlay u32, identity u32.
Overlay 0 is the default overlay. The answer is the 9 bytes of an answer that repeats an identity: it names the
overlay where an answer names a cube, and repeats the entering's identity.

It is decided in one transaction, fenced by the lease like any action:

- The participant's row is read. It is the tuple (`on`, player) and holds the overlay and the island tick at
  which it was entered. With no row a participant is on the default overlay. A participant is on one overlay
  at a time, so the row is the participant's and not an island's.
- If the row already names the overlay, the answer is that it is entered, and nothing is written.
- Otherwise the rules are asked two things, in this transaction, from rows: `holds(player, overlay)`, and
  `exposed(overlay, zone)` for the island the participant is on. Nothing is asked for the default overlay,
  which is everywhere and which everyone holds. If either isn't proved the entering is refused and nothing is
  written.
- Then the row is written, and the participant is answered after the commit.

"Where the participant is" is the island it is on. The rules have no finer place than that yet.

| Gate | Planted control |
| --- | --- |
| A holds an overlay that is exposed in its island. It asks to enter, is answered, and its row names the overlay when the answer comes | None of its own: the row is read at the answer |
| A asks again for the overlay it is on. It is answered as entered, and its row is the same, tick and all | None |
| B holds nothing. It is refused, and has no row | The question whether the participant holds the overlay isn't asked: B enters, and the run fails |
| A holds a second overlay that is exposed only in another island. It is refused, and its row doesn't change | None |
| Zone 0's holder is restarted. The instance that takes the island finds A on its overlay, and A enters the default overlay | None |
| A's grant row for the overlay is removed. A, which was on that overlay a moment before, is refused. The answer A takes is the one that repeats this asking's identity, so no wait is needed for late answers to the earlier askings | None: this is the control "grant row removed" as a gate of its own |
| A builds while it is on the overlay. The build's row names the overlay, and B, on the default overlay, is handed the build | None |
| A participant that is granted nothing asks to grab a cube nobody holds: nothing is committed | In move 1's controls: the rule check is skipped and the grab commits |

The score on December 24, 2026, on a development build and not through the gate runner: the scenario passes
2 of 2 runs, each with one `Unseed` on both runs, and its control fails by the workload's verdict. With it
the whole suite passes on one build: the move 1 level 8 of 8 with its four runs beside it, the same-role level
6 of 6, the game loop's level 6 of 6, the five planted misses each found in 8 of 8, and each of the 22
controls failing.

What isn't built, and what is open:

- A build belongs to the overlay its maker is on when it is committed: the build's row carries the overlay,
  read from the maker's membership row in the build's own transaction. It changes nothing about who is handed
  the build. Sight is by distance and crosses overlays, so a participant on the default overlay is handed a
  build made on another, and the scenario asserts that.
- An overlay isn't a part of any key but the membership row's, and nothing yet refuses a build for the
  overlay it would land in.
- The player is the session's, and a session's player is the number its first `HELLO` wrote.
- A locked overlay is one that nobody is granted. Nothing here opens one.

### Not built

- The party doesn't feature anything yet: see above.
- A build is one thing at a position. It carries no shape and no behaviour.

## What a participant is told

The client's work on the game loop found five things at this seam. Each is taken here as it stands on the
role. Two more came out of the role's own runs: a cube let go with no committed place, and a release that the
rules refuse though nobody holds the cube.

### An answer repeats its request's identity

An answer named a cube and not a request. The late answer to a release sent twice was taken for a refusal of
the next grab of that cube, and in the role's own test the late answer to a grab was taken for the answer to
the release after it.

A request may now carry an identity of its sender's choosing: four bytes after the 13 bytes of the request as
the wire has it, most significant byte first like the request's own numbers, 17 bytes in all. Its answer
carries the same four bytes after the 5 bytes of the answer, 9 in all. A request sent again carries the
identity it had. A request with no identity is answered in 5 bytes, as before, so a client of before is not
disturbed. This is the starting proposal for the contract; the layout is in
`fdbserver/islandauthority/island_commands.h`.

An action that carried an identity leaves a row when it commits, written in its own transaction, under the
session that sent it. The same request sent again finds the row and is answered as committed, and is not
applied again. This is the rule of [the tick](tick.md), "an action carries its own request identity, and its
transaction first reads whether that identity has committed". Whose the row is, how long it lives, and the
refusal written when a commit runs out of time are in
[a session, and whose a request is](#a-session-and-whose-a-request-is).

| Gate | Planted control |
| --- | --- |
| The participant sends its grab once more a tick before its release, as a request sent again that comes late. It takes an answer only if the answer repeats the identity of the request it is waiting on. Every answer it took is, in the role's record of what it sent, the answer to that request | An answer doesn't repeat the identity, and span commits are slow so the release waits its turn: the late answer to the grab is taken for the release's, and the release is acknowledged while the rows still have the cube held |
| The intruder sends no identity, and is answered in 5 bytes | None |

- A build's answer and a Like's answer carry no identity yet. A build sent again finds its own row, and so
  does a Like, which serves. An entering's answer repeats the entering's identity.

### A cube that is let go has a committed place

A defect of the role, found by the planted miss for a cube nobody holds. A release committed in its own
transaction, and the pose the cube was shown at committed behind, in the next span. If the holder lost the
island between the two, the next holder had a cube that nobody held and no pose for it, or an older one: the
cube was not where every viewer had seen it let go, and a client that recorded the placement had recorded a
place the authority didn't have.

Of the two repairs, committing the pose with the release, or having the next holder put a cube with no
committed pose at its last committed place, the first is built. The second can't put the cube where it was
shown, only where it was last committed, which is what was wrong.

- A release is committed with the pose its cube has, in one transaction. An acknowledged release means the
  place is in the rows.
- From the moment the release's transaction starts, a push for that cube is dropped: the release names the
  place.
- A span that was sent and isn't known to have landed could land after the release and write an older pose
  over it. So a release waits for that span, and the span doesn't wait its turn behind the release. Under a
  slow database a release is therefore acknowledged later, by up to one span commit.

| Gate | Planted control |
| --- | --- |
| When a release is acknowledged, the cube's committed pose is read at once. It is there, and it is where the cube stands, let go, in the next tick the island has | The release commits without the pose, and span commits are slow: the committed pose is older than where the cube was let go, or isn't there |
| When a release is acknowledged, the rows don't have the cube under the one who let it go | The control of the gate before this one |

### A release of a cube that nobody holds

The rules alone refuse a release by anyone who doesn't hold the cube. So a release sent as a new request for a
cube that is already let go was refused, though what was asked for is so. The role now answers it as done,
and writes nothing. A release is refused only when another holds the cube.

That is the client's third finding as it will stand on the role. The hold has no term here yet: a hold
doesn't lapse when its session goes away, which is move 4. When the hold has a term, it is to be a named
value stated against the round trip, and a release that arrives after it is this case: the cube is let go, at
the last pose that was pushed while it was held, and the answer says so. It isn't unsafe: nothing is written,
and the place is the committed one. The one who let go must take the cube's place from the feed and not from
its own last push, as it must for any cube it doesn't hold.

| Gate | Planted control |
| --- | --- |
| After its release is acknowledged, the participant asks again, as a new request, to let the same cube go. It is answered that the cube is let go | The role answers as the rules alone do: the second release is refused |

### A session, and whose a request is

A connection used to be served whatever it asked: an instance sent its island to every connection, a request
was taken as whichever player it wrote, and a request's identity was kept under that player number for good.
Now a connection says who it is first, and is bound.

**The commands.** Proposals, with numbers that aren't reserved; the layouts are in
`fdbserver/islandauthority/island_commands.h`.

| Command | From | What it carries |
| --- | --- | --- |
| `HELLO`, `7` | A connection, before anything else | The zone it asks for, a player number, and a token: 0 for a new session |
| `WELCOME`, `8` | The holder of that zone | The zone, the session's player, and the session's token. A token of 0 says the session is ended |
| `REDIRECT`, `9` | An instance that doesn't hold that zone | The zone, the id of the instance in the zone's lease, and that instance's address, ports and certificate hash |
| `BYE`, `10` | A connection | Its token. The session ends and its rows are removed |

**What a session is bound to.** A row: the tuple (`session`, token) holds the player and the zone, and is
written by the `HELLO` that made the session, in a transaction fenced by the lease. The token is the secret,
and whoever holds it is the session: a later connection that says `HELLO` with it goes on with the same
session, at whichever instance holds the zone. A connection is bound to its session by its `HELLO`, for as long
as the connection lasts. The player in the row is the number the first `HELLO` wrote. Nothing signs it in, so
the player is bound to nothing yet: a session can't change its player or use another's, and anybody can
start a session as any player. That last part is sign-in's to close.

**What being bound does.**

- A connection that hasn't been welcomed is handed no tick and has nothing taken from it. There are no
  spectators any more.
- A request, a pushed pose, a build, a Like and an entering are each taken only when the player they write is
  the session's. One that writes another player is refused.
- A `HELLO` for a zone the instance doesn't hold is never served. The instance reads the zone's lease and the
  endpoint row of the instance it names, and answers with both.
- A holder that is quiet answers a `HELLO` "not now", and welcomes nobody until a commit of its has landed.
- A request that is already waiting in the island's lane isn't queued again when it is sent again: the one
  that waits will be answered. Before this a connection that asked faster than the lane ran filled the lane
  for everyone. With every commit a second late, a mover's next step waited two and a half minutes behind an
  intruder's repeated asking.
- The heartbeat still goes to every connection, welcomed or not: it is sent by the session table the role
  shares with the present program, which knows nothing of this.

**A request's identity is the session's.** Its row is the tuple (`request`, token, identity), and holds a
state and the time it was written.

- A session that starts again at identity 1 has no rows, so its first request is its own. That is the repair
  of the fault this page named before: the row used to be under the player number, for good.
- `BYE` removes the session's row and every row of its requests, in one transaction.
- A row older than 30 s (`REQUEST_IDENTITY_AGE_MILLISECONDS`) is as if it weren't there when it is read, and
  a holder with nothing else in its lane removes such rows, every 320 ticks, the first 500 rows at a time.
  Thirty seconds is longer than any request is sent again: an action is given 2 s.

**An action that runs out of time is settled.** This is the second half of the rule of
[the tick](tick.md). When an action that carried an identity ends with its outcome unknown, a second
transaction reads the request's row. If it says committed, the action landed and is answered so. If there is
no row, the transaction writes a refusal there. The commit that is still on its way read the row as absent,
so it conflicts with the refusal and writes nothing, and the answer "not done" is true. The participant asks
again as a new request, with a new identity: the old one is refused for good.

**"Not done" is said only when it is written.** The boundary situations found a hole in this. A grab was in its
transaction when its client sent it again. The holder was quiet, and answered the copy "not done" at once. The
grab landed, while its client, which takes that answer as settled, asked again under new identities. Four paths
gave such an answer. In each of them a request that carries an identity is now told nothing until its refusal is
a row, and this is how its client is answered in the end:

| Path | How the client is answered |
| --- | --- |
| The holder is quiet, or doesn't hold the island yet | The client sends the same identity again. When a commit lands the request goes into the queue, and it is carried out or its row says what became of it. If the lease passes, the next holder does the same: the row is the session's, not the holder's |
| The queue is full | The same, when there is room |
| The outcome is unknown, and so is the outcome of settling it | The same: the copy finds the row, or is carried out |
| The request's own transaction ended in a conflict, while a copy of it may wait in the queue | The conflict is settled like an unknown outcome: the refusal is written, and then "not done" is said |

A request without an identity is still answered at once in all of these, as before. Its client can't be told what
became of which request in any case.

Silence is held to a bound: while a connection is welcomed and a span of its island landed in the last second, a
request with an identity is answered within 9 s, or its session ends. That is an action ahead of it and its own,
each with its settling, and the client's longest wait. The longest wait seen over the suite is in the score below.

The test's client was also corrected. It asked again at once after every "not done", which made about 1100
requests in one run. It now waits as the client does (`client/cube_sandbox/round_trip.gd`): what answers take,
smoothed, with four deviations, from 100 ms to 1 s, doubled at each asking.

| Gate | Planted control |
| --- | --- |
| A participant that asks zone 0's holder for zone 1 is sent on: the redirect names the id in zone 1's lease and that instance's endpoint row, the participant goes there and is welcomed | The connection is welcomed and served where it asked: it is sent another zone's heartbeat as its own, and the run fails |
| In the middle of its script every mover ends its session, starts another, and starts its identities at 1 again. Its next grab is committed and in the rows when the answer comes. The session that ended has left no row | A request's row is under its player and not its session: the new session's first grab is answered as committed from the old session's row, and the rows don't have it |
| The intruder asks for a free cube under the mover's player number, which is granted. It is refused | A request is taken as the player it writes: the grab commits under the mover's number |
| A mover's first grab is held in its transaction for a second while its client sends it again, and the queue is full, or the holder is quiet. The copy is told nothing, and the grab is answered as committed. Two runs | The copy is answered "not done" with no refusal written, in both: the grab lands afterwards |
| Every request with an identity is answered within the bound above. Asked in every run | None of its own |
| The commit of a mover's first grab is held back, the action is settled, and the commit is then let go. A refusal is written, the mover is answered "not done", the late commit writes nothing, and the mover's next asking commits | The refusal isn't written: the mover is answered "not done" and the late commit lands |

The score on December 24, 2026, on a development build and not through the gate runner: the whole suite
passes on one build with all of this in it, each level run twice to one `Unseed`: the move 1 level 8 of 8 with
five runs beside it (the settling of a held commit is the fifth), the same-role level 6 of 6, the game loop's
level 6 of 6, the five planted misses each found in 8 of 8, and each of the 26 controls failing by the
workload's verdict and for its own reason.

What changed in the test that asks for something else than before:

- The participant that names zone 1 to zone 0's holder used to ask to grab and be answered with an error.
  It is now sent on and welcomed, and asks for nothing more. The check that it had no grab committed stays,
  and no longer says much.
- A participant that is answered "not done" asks again with a new identity. It used to send the same one.
- The two-holders scenario asked, before it judged anything, that B had been shown motion ahead of the rows
  when the lease was taken. It now asks that a span commit of the first holder was waiting then. On a slow
  database the rows are often as new as what was shown, and the scenario then judged nothing; what it is
  about is the commit that was waiting.
- Every participant says `HELLO` first, the one that sends no identities included.

What isn't built, and what is open:

- The token is drawn from the run loop's generator. It isn't a cryptographic one, and a token that can be
  guessed is a session that can be taken.
- A connection is still found by its source address in the session table, and two clients behind one address and port
  are still one. A new connection at an old address has a number of its own, and has to say `HELLO`.
- A session's row has no age. A session that never says `BYE` leaves its row; its requests' rows go by age.
- The sweep reads the first 500 rows. Old rows behind 500 that aren't old yet wait until those are.
- On a real network no instance publishes an endpoint row yet, so a redirect there would name the holder
  and no address.
- Only the refusal is injected. That a settled action is found committed is reached by any action whose
  answer is lost after it lands, and no test forces it.
- An age is counted on the holder's clock, like a lease. See [the lease's clock](#open-point-the-leases-clock).

### The client's other findings

- **Held-cube packets carry the tick.** They do on the role: a state is stamped with the island's tick and
  with the last committed tick, every run asserts that no state has tick 0, and the planted miss that sends
  tick 0 is found in 8 of 8 situations. See
  [the two defects](#two-defects-of-the-present-program-that-the-role-doesnt-repeat).
- **A repeated grab by the holder.** With the identity it had, it is the same request and is answered as
  committed without being applied again. As a new request it is applied again: the rules write the same rows
  and answer committed, and the hold goes on from where the cube is. Both are safe. The participant's script
  does the first in every run.
- **RESET ends a bot's hold, and the bot never grabs again.** The role has no reset: the wire it reads has
  grab, take, state, and release, and the present program's reset is an opcode above that wire. Nothing on
  the role ends a hold but a release. When a reset comes to the role it has to end holds in the rows, in a
  transaction, and the ticks after it have to show each cube as let go, so that a client or a bot that held
  one sees it and asks again. That a bot doesn't ask again is the client's to mend.

### The score with these in

The whole suite was run on one build with all of this section in it, on December 24, 2026, on a development
build and not through the gate runner, each run of a level twice to one `Unseed`: the move 1 level 8 of 8,
with the four runs beside it passing (commits reported out of time, the slow window, the slow window's stalled
seed, and the database made slower than the timeout); the same-role level 6 of 6; the game loop's level 4 of
4; each of the five planted misses found in 8 of 8; and each of the 19 controls failing by the workload's
verdict and for its own reason.

Two things changed in the test on the way, and neither is a change of the role:

- In the two-holders scenario the intruder asks for nothing while the second holder takes the lease. An
  action reads the lease too, and one that found the lease taken ended the first holder before its span
  commit, which is what the scenario judges, was tried. The control that removes the lease read from the span
  commit showed it: both holders wrote, and the run stopped on its own precondition first.
- That scenario's verdict on the late commit is now given before its precondition is asked.

## Where the role stands against the tick's numbers, and against distance

- **A velocity code is a displacement for each 1/64 s.** `netphys_motion_sample.h` says "per tick", and the tick
  it means is the present program's: `TICK_HZ` is 64 in `NetphysCore.h`, the authority steps once a tick, and
  the code is the position at one step less the position at the step before (`motionSample` in
  `NetphysSnapshot.h`), at a full scale of 0.5 m. So it is a displacement for each physics step. Nothing in
  the code knows a tick of 32 with two steps in it. With the tick at 32 and two steps of 1/64 s, a code
  stays a displacement for each step unless the contract says otherwise.
- **The role runs the contract's numbers.** It ticks 32 times a second, bounds the uncommitted span at 8
  ticks, starts at most one span commit a tick, gives a span's commit 200 ms, an action 2 s, and a restoring
  read 5 s, goes quiet after the lease's 3 s term less its 750 ms margin, and moves the party every 1920
  ticks. The numbers are in one header, `fdbserver/islandauthority/island_relay.h`, each marked with its
  place in [`core.json`](core.json), and a step of the gate compares them: a header with another durability
  window fails it. The retry limits that `core.json` gives beside the timeouts aren't implemented; see
  [the retry limits](#the-retry-limits-which-arent-implemented).
- **What moved with the numbers.** Every scenario ran again. One stopped passing and showed a fault in the
  role, not in a timing. With at most one span commit started a tick and the bound at 8 ticks, a database
  slowed by fault injection kept the island at the durability bound most of the time, at about a fifth of
  real time. (This page first put that down to commits running out of their 200 ms. No commit did: see
  [the timeouts](#the-timeouts-did-nothing-until-they-were-measured).) The role dropped every push that
  arrived at the bound, so a holder could never move its cube
  and the island went deaf. A push at the bound now moves the cube, and the tick that is delivered when a
  commit lands has the newest pose: the bound is on ticks not committed, not on pushes. On the same slow
  database the read of a cube that a new holder doesn't know yet waited behind a stream of requests for ever,
  because an action went before a read in the island's one lane; a read now goes first. And a holder's lease
  passes more often: three seconds with no commit landing is common under fault injection, so an island
  changes holder where it used to wait. The only test timing that changed is the party's shortened period,
  96 ticks in place of 192, which is still three seconds.
- **The quiet rule counts from when a commit was sent.** A commit renews the lease from the moment it is
  built. A commit that ran out of time, was sent again, and was found to have landed renewed the lease at its
  first send. The role first counted its quiet time from the news of the commit, so in one seed it went on
  delivering for most of a second after another instance held the island. The check found it as a new holder
  that started while the old one still delivered. The count now starts from the first send, and a quiet
  holder's tick stands still, as it does at the bound.
- **An authority can't leave its database.** See [distance](distance.md). A span's commit is about three round
  trips to the database: the lease read, the sequence read, and the commit. What the role does today when the
  database is far: each commit attempt runs out of its time and is sent again unchanged; the island's tick
  reaches the durability bound and waits there; after the lease's term less its margin with no commit the
  holder goes quiet; and when the lease passes, another instance may take the island and meets the same
  distance. Nothing is lost and nothing is shown twice, and nothing moves either. No timeout is changed for
  it.

### Every level on one build

Every level, the misses, and the controls were run again on one build, the one that bounds each transaction by
the clock, on December 24, 2026, on a development build and not through the gate runner: the move 1 level 8 of
8, the same-role level 6 of 6, the game loop's level 4 of 4, each run with one `Unseed` on both runs; each of
the five planted misses found in 8 of 8; and each of the 14 controls failing by the workload's verdict. The
scores earlier on this page were taken on earlier builds, before a transaction could run out of time. The
suite was run once more on a later build: see
[the next span waits for the bound](#the-next-span-waits-for-the-bound-after-a-slow-commit).

### The timeouts did nothing until they were measured

The role set FoundationDB's timeout option on each transaction. The transaction type the role uses doesn't act
on that option: it belongs to the layer above. So no transaction of the role was ever cut off, and what this
page said before, that a slow database made most span commits run out of time, was wrong. The first count
showed it: 0 of several thousand span commits timed out, except the ones a test injected.

Each transaction of the island now races the clock. One that runs out of its time is dropped with nothing
known of it: a span is sent again with the same rows, an action is answered as not known and its cube read
again, a read is started again. The scenario that reports a landed commit as out of time, and its control,
were already there and still pass and fail as they must.

Two test rules came with it. The judge of a planted miss looks again until the miss is found or a phase has
passed, because an island that waits at its durability bound shows a miss only when its tick next moves: the
cube nobody holds was found in 7 of 8 situations with a fixed wait of two seconds, and is found in 8 of 8.
And a span applied twice is the reason a run reports, whatever else it was waiting for when it happened.

### What the span commit's 200 ms costs, and what it buys

Each run counts, for each island while it is held: the span commits sent (one sent again is counted again),
those that ran out of time, the tick periods that passed, and the tick periods in which the island's tick
advanced. The time scale is the last over the one before. A tick period with no tick is one at the durability
bound or one in which the holder was quiet; the two aren't counted apart. Both zones of a run are added. The
200 ms columns are the levels' own runs. The other columns are comparison runs of the same scenario on the same
seed with only the span commit's timeout changed by a test option, at 500 ms and at 5 s, which is the most
FoundationDB allows. Each comparison run was run once, not twice to one `Unseed`, and every one passed. The
contract's number isn't changed.

| Scenario | Seed | 200 ms: timed out | no tick | time scale | 500 ms: timed out | no tick | time scale | 5 s: timed out | no tick | time scale |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `island_relay` | 1 | 79% | 88% | 0.12 | 51% | 86% | 0.14 | 3% | 83% | 0.17 |
| `island_relay_late_joiner` | 2 | 2% | 4% | 0.96 | 0% | 2% | 0.98 | 0% | 16% | 0.84 |
| `island_relay_loss` | 3 | 69% | 84% | 0.16 | 43% | 84% | 0.16 | 1% | 81% | 0.19 |
| `island_relay_burst` | 4 | 80% | 89% | 0.11 | 54% | 87% | 0.13 | 7% | 87% | 0.13 |
| `island_relay_slow_commit` | 5 | 13% | 41% | 0.59 | 4% | 34% | 0.66 | 0% | 36% | 0.64 |
| `island_relay_slow_time` | 6 | 19% | 80% | 0.20 | 50% | 92% | 0.08 | 2% | 90% | 0.10 |
| `island_relay_two_holders` | 7 | 6% | 27% | 0.73 | 1% | 20% | 0.80 | 0% | 19% | 0.81 |
| `island_relay_unknown_result` | 8 | 18% | 43% | 0.57 | 8% | 42% | 0.58 | 1% | 49% | 0.51 |
| `island_relay_timed_out` | 9 | 20% | 35% | 0.65 | 5% | 17% | 0.83 | 3% | 12% | 0.88 |
| `island_relay_two_zones` | 11 | 0% | 0% | 1.00 | 0% | 0% | 1.00 | 0% | 0% | 1.00 |
| `island_relay_contend` | 12 | 12% | 45% | 0.55 | 45% | 87% | 0.13 | 2% | 87% | 0.13 |
| `island_relay_kill_each` | 13 | 3% | 26% | 0.74 | 2% | 21% | 0.79 | 0% | 27% | 0.73 |
| `island_relay_two_zones` | 14 | 1% | 2% | 0.98 | 38% | 83% | 0.17 | 2% | 82% | 0.18 |
| `island_relay_kill_each` | 15 | 5% | 40% | 0.60 | 3% | 38% | 0.62 | 1% | 59% | 0.41 |
| `island_relay_contend` | 16 | 71% | 88% | 0.12 | 49% | 86% | 0.14 | 1% | 84% | 0.16 |
| `island_relay_build` | 21 | 70% | 83% | 0.17 | 39% | 83% | 0.17 | 1% | 77% | 0.23 |
| `island_relay_build` | 22 | 8% | 25% | 0.75 | 27% | 74% | 0.26 | 0% | 74% | 0.26 |
| `island_relay_party` | 23 | 5% | 21% | 0.79 | 2% | 20% | 0.80 | 0% | 28% | 0.72 |
| `island_relay_party` | 24 | 22% | 47% | 0.53 | 10% | 47% | 0.53 | 1% | 51% | 0.49 |
| All | | 29% | 65% | 0.35 | 17% | 72% | 0.28 | 1% | 72% | 0.28 |

How to read it:

- **A row isn't one database at three timeouts.** How slow the simulated database is comes from the seed and
  from the order of events, and a changed timeout changes that order. Seeds 6, 12, 14, and 22 met a faster
  database in the 200 ms run than in the comparison runs. Compare within the rows where most span commits
  were cut off at 200 ms and the island was slow at all three: seeds 1, 3, 4, 16, and 21.
- **The durability bound sets the time scale, and the timeout doesn't.** In those five rows the island runs
  at 0.11 to 0.17 of real time at 200 ms, 0.13 to 0.17 at 500 ms, and 0.13 to 0.23 at 5 s. At 5 s almost no
  commit runs out of time, and the island still has no tick in about four periods of five: a commit there
  takes about three quarters of a second in seed 1, and the island may be 8 ticks, a quarter of a second,
  ahead of it.
- **What 200 ms costs.** On a slow database between two thirds and four fifths of the span commits are cut
  off and sent again, where at 5 s a few in a hundred are. A commit that is cut off starts again from its two
  reads, so the work done is thrown away: over all runs the role sent 8938 span commits at 200 ms to advance
  12655 ticks, and 5478 at 5 s to advance 12735. In the five rows the time scale at 200 ms is lower than at
  5 s by a sixth to under a third, which is no more than a seed's own draw moves it in the other rows, so
  these runs don't show a cost in time scale. A database whose commit takes longer than 200 ms every time
  would never land one, and the island would stop until its lease passed; no seed here is that slow all the
  time.
- **What 200 ms buys.** Nothing these runs can show. The time is there so that an attempt that will never
  answer is given up before the durability window (250 ms) is used up. With one commit in flight for each
  island and the same rows sent again, giving up early doesn't let the tick go on: it waits at the bound
  either way. The case the timeout is for, a commit that is lost and never answered, isn't in these runs,
  where a slow commit does answer. Under the role as built, a timeout a little under the lease's margin would
  cost less and guard the same case. That is a finding for the contract, not a change here.

### How much of the standing still is the database, and how much the role

Over all the levels' runs the island has no tick in about two tick periods of three, whatever the timeout.
The same seeds were run again with two more counts: how long each span commit attempt took from its send to
its result, and where the time of the island's one lane of transactions went. The counts read the clock and
nothing else: each of the 19 runs at the contract's numbers gave the `Unseed` it gave in the level. The
durations below are from the runs at 5 s, where an attempt isn't cut off and so shows how long the database
takes.

**The database.** Over all 19 runs, 20% of span commit attempts took longer than the 250 ms window, 15% longer
than 500 ms, and 4% longer than a second. They aren't spread evenly. In ten runs the share over the window is
0% to 4% and the island runs at 0.41 to 1.00 of real time. In the other nine the simulator drew a slow
database: 47% to 82% of attempts took longer than the window, the mean attempt took 405 ms to 942 ms, and the
island runs at 0.10 to 0.26. A span commit that takes longer than the window stops the tick, whatever the role
does: the bound says so.

**The role.** Three things are the role's own, and each can be counted in the same nine runs.

- *A span covers the ticks up to the moment it is sent, and it is sent the moment the one before lands.* At
  that moment the tick has stood at the old bound since before, so the new span covers few ticks. In a steady
  state two commits in a row cover 8 ticks between them, 4 each. Measured: 3.3 to 4.8 ticks for each attempt,
  where the bound would allow 8.
- *A span commit takes turns with actions in one lane.* In the nine runs actions held the lane for 9% to 33%
  of the time, and a span commit waited behind them.
- *An attempt that is cut off starts again from its two reads.* In the runs that were slow at 200 ms an
  attempt covers about one tick. Many of them did land and are found landed by the reads of the next attempt, so the
  time scale suffers less than that suggests: see the table before.

The table puts numbers on it. `d` is the mean span commit attempt in tick periods. The model of the role as
it then was is 4 ticks for each commit, with the commit's share of the lane: it agrees with the measured time
scale within 0.05. The last column is computed and not measured. These runs were on the build before the rule
of the next section.

| Scenario | Seed | Over 250 ms | Mean attempt | `d` | Lane: span commits | Lane: actions | Time scale measured | Model, a span sent at once | Model, actions out of the lane, `4/d` |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `island_relay` | 1 | 68% | 607 ms | 19.4 | 87% | 12% | 0.17 | 0.18 | 0.21 |
| `island_relay_loss` | 3 | 64% | 566 ms | 18.1 | 87% | 11% | 0.19 | 0.19 | 0.22 |
| `island_relay_burst` | 4 | 82% | 942 ms | 30.1 | 98% | 10% | 0.13 | 0.13 | 0.13 |
| `island_relay_slow_time` | 6 | 80% | 798 ms | 25.5 | 65% | 9% | 0.10 | 0.10 | 0.16 |
| `island_relay_contend` | 12 | 82% | 773 ms | 24.7 | 67% | 33% | 0.13 | 0.11 | 0.16 |
| `island_relay_two_zones` | 14 | 63% | 491 ms | 15.7 | 66% | 32% | 0.18 | 0.17 | 0.25 |
| `island_relay_contend` | 16 | 76% | 633 ms | 20.3 | 71% | 27% | 0.16 | 0.14 | 0.20 |
| `island_relay_build` | 21 | 47% | 405 ms | 13.0 | 90% | 9% | 0.23 | 0.28 | 0.31 |
| `island_relay_build` | 22 | 61% | 432 ms | 13.8 | 88% | 10% | 0.26 | 0.25 | 0.29 |

The lane's shares are of the time the island was held as its heartbeat counts it, and in a run that changes
holder they can add to a little over the whole.

So, under these faults: with one span commit at a time, the most any role can reach is `8/(d+8)`, 0.21 to
0.38 in the nine runs, because after a commit lands the tick needs 8 periods to use what the commit allowed
and the next commit takes `d` more. The role reached 0.10 to 0.26. Of the time an island stood still in
those runs, a tenth to a fifth was the role's, and the rest the database and the bound.

### The next span waits for the bound after a slow commit

This is built. When the last span commit took longer than the durability window, from its first send to its
landing, the next span is sent when the tick reaches the bound and not at once, so it covers the whole window.
After a commit inside the window the span goes at once, as before: with a fast database nothing changes. No
number of the contract changes, and the tick never passes the bound.

It costs two things, both inside what the contract allows:

- A shown tick waits up to one window longer for its commit.
- The lease is renewed up to one window, 250 ms, later. The margin is 750 ms. A holder that would go quiet
  within a window doesn't wait.

Two checks run in every scenario, and one has a planted control:

| Check | Planted control |
| --- | --- |
| No tick period passes with the tick at the bound and nothing in the island's lane. Counted by the machine apart from the rule's own test | The wait goes on after the tick has reached the bound: the run fails |
| No tick is delivered on a lease with less than its margin left: the newest landed renewal under a delivered tick was sent at most the term less the margin before, 2250 ms, with 100 ms for a timer that fires late. The oldest seen in the levels' runs is 2219 ms | The holder goes quiet a margin late and every commit takes over two seconds: a tick is delivered on a renewal older than that, and the run fails. The control of the contend scenario, a holder that delivers without its lease, now fails by this check too |
| No tick is delivered further past the last committed tick than the window, by the island's own record of each tick and its committed tick | None of its own; it is checked in every run |

A tenth situation, `island_relay_slow_window`, makes every span commit 300 ms late, so that the rule is always
in force, and fails unless a span did wait. It passes on seed 11, where 37 spans waited. It was tried on
seeds 1 and 10 to 14 and passes on five of the six.

**The seed where it doesn't, kept as an expected outcome.** On seed 10 the simulator's own database is the
slowest these runs have met. From about 100 s into the run a commit takes about a second and a half: with a
span commit given 5 s, the island lands 125 commits in 185 s and runs at 0.11 of real time. The plain
scenario with no delay added fails there too, at 200 ms, at 500 ms, and at 5 s: B isn't sent A's poses inside
the time the test allows. At the contract's 200 ms almost no attempt gets as far as its commit, the holder is
quiet nearly all the time, and it answers every request "busy". That is the honest worst case, a
database slower than the timeout, and "B is sent A's poses" is the wrong thing to ask of it. Two situations
ask the right thing, each run twice to one `Unseed` like the others:

| Situation | What is asked |
| --- | --- |
| `island_relay_slow_window_stalled`, seed 10. The simulator's database, as it is | If B isn't sent A's poses in the time allowed, the run is judged as a stall: nothing was acknowledged that the rows don't have; no tick was delivered past the durability bound; no viewer was handed anything the oracle doesn't give it; and requests were refused. On this seed 650 requests are refused and no tick reaches a viewer. If on another build the seed's database is faster, the run is judged as a relay |
| `island_relay_database_slower_than_timeout`, seed 11. A database made slower than the timeout, and then let go | For 30 s every span commit takes 300 ms, counted inside its 200 ms, so none lands. The same four things are asked, and that no span landed. Then the delay is taken away: B is sent A's poses, and the run goes on to the end like any other. So the island is shown to go on when the database does |

On seed 10 the database doesn't recover inside the run, so the second situation is what shows the recovery.

**Measured.** The same seeds at 5 s, on one build, with the rule and with a test option that sends every span
at once. The model for the rule alone is 8 ticks for each commit and the 8 periods the tick needs to reach the
bound, `8/(d/c + 8)`, with `d` and the span commits' share of the lane `c` from the run that sends at once.

| Scenario | Seed | At once: over 250 ms | attempts | ticks an attempt | time scale | Model for the rule | With the rule: over 250 ms | attempts | ticks an attempt | time scale |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `island_relay` | 1 | 76% | 110 | 3.7 | 0.17 | 0.26 | 76% | 67 | 5.4 | 0.20 |
| `island_relay_loss` | 3 | 80% | 146 | 4.0 | 0.21 | 0.29 | 81% | 81 | 5.9 | 0.24 |
| `island_relay_burst` | 4 | 93% | 134 | 4.0 | 0.13 | 0.20 | 91% | 72 | 5.6 | 0.15 |
| `island_relay_slow_time` | 6 | 86% | 130 | 4.2 | 0.11 | 0.17 | 80% | 57 | 6.8 | 0.15 |
| `island_relay_contend` | 12 | 88% | 127 | 4.9 | 0.14 | 0.18 | 87% | 78 | 6.5 | 0.17 |
| `island_relay_two_zones` | 14 | 0% | 307 | 1.3 | 0.97 | none | 65% | 78 | 5.1 | 0.23 |
| `island_relay_contend` | 16 | 82% | 114 | 4.5 | 0.14 | 0.20 | 83% | 85 | 6.6 | 0.20 |
| `island_relay_build` | 21 | 1% | 605 | 1.2 | 0.74 | none | 0% | 508 | 1.2 | 0.62 |
| `island_relay_build` | 22 | 10% | 289 | 2.3 | 0.65 | none | 9% | 272 | 2.3 | 0.59 |

- Six rows met a slow database both ways: seeds 1, 3, 4, 6, 12, and 16. There the time scale rises from
  0.11–0.21 to 0.15–0.24, by a seventh to two fifths, and the database is asked for a quarter to a half
  fewer commits for more ticks.
- The measured gain is from a third of the model's to all of it. An attempt covers 5.4 to 6.8 ticks and not
  8: a span that reaches the bound while an action holds the lane waits for it, the first span after a fast
  commit goes at once, and a holder near its quiet time doesn't wait.
- Three rows aren't a comparison. Seed 14 met a slow database with the rule and a fast one without, and
  seeds 21 and 22, which were slow on the build before, met a fast one both ways on this build, where the
  rule is hardly in force (2 and 11 spans waited). The draw moves a row more than the rule does.
- At the contract's 200 ms, on the same build, the four seeds that are slow both ways run at 0.18, 0.20,
  0.16, and 0.19 with the rule and at 0.12, 0.17, 0.10, and 0.13 with every span sent at once (seeds 1, 3, 4,
  and 16).

The whole suite was run on this build on December 24, 2026, on a development build and not through the gate
runner, each level run twice to one `Unseed`: the move 1 level 8 of 8, and the two runs beside it (commits
reported out of time, and the slow window) pass; the same-role level 6 of 6; the game loop's level 4 of 4;
each of the five planted misses found in 8 of 8; and each of the 15 controls fails by the workload's verdict.
The cube nobody holds was first found in 6 of 8 on this build: a release can be committed while the pose that
was shown never is, and the next holder then has the cube with no pose. That was a defect of the role and
not only of the test: see [a cube that is let go](#a-cube-that-is-let-go-has-a-committed-place).

### Recorded for the contract, and not built

1. *Give actions and cube reads a lane of their own.* An action reads the lease and a span commit writes it,
   so an action that overlaps a landing commit is tried again; on a slow database a commit lands about twice a
   second or less, so that is rare. The machine's rule of one transaction in flight, and what it does after
   an action with no known outcome, are written for one lane and would have to be written again and proven
   again. By the model above it is worth up to a half again on the runs where actions hold a third of the
   lane, and nothing where they hold a tenth.
2. *Read the lease and the sequence at once.* A span commit is the lease read, then the sequence read, then
   the commit. Asking for both rows together takes one round trip out of three. What it gains under these
   faults isn't measured: the counts don't say which part of an attempt was slow.
3. *More than one span in flight.* Nothing in the role's control brings a slow database to real time. For
   that, more than one span has to be in flight, which the sequence check forbids by construction: a span is
   written only on the sequence the one before it left. Letting the next span be prepared and sent while one
   is in flight needs span rows that can land out of order and a rule for the gap one leaves.

### Would a shorter turn for an action help

This was tried and isn't built. The question was a stall on the boundary situation where the peer leaves, seed 34: an
island stood still for 1.47 s, with an action's timeout at 2 s. Traced, two actions held the lane for 0.07 s of it, 5%.
The rest was eight attempts of one span against a database that took that long.

Two changes were measured all the same, each alone and both together, on eleven seeds of the slower situations, one
run each:

- *A short turn.* An action holds the lane for 200 ms at a time. Then the span goes, and the action tries again by
  its identity until it is 2 s old.
- *The span first at the bound.* An island at its bound sends its span again before it begins an action. An action
  has its turn after each span that lands.

| | As it is | A short turn | The span first | Both |
| --- | --- | --- | --- | --- |
| Runs that passed | 11 of 11 | 10 of 11 | 11 of 11 | 9 of 11 |
| Longest stand still, seeds 1, 11, 12, 14, 17, in ticks | 227, 1047, 135, 80, 102 | 195, 1047, 186, 27, 56 | 142, 1128, 115, 28, 60 | 142, failed, failed, 28, 60 |
| Seconds the lane was an action's, zone 0, seeds 11, 12, 14 | 22.1, 13.6, 7.1 | 4.5, 15.3, 0.7 | 2.9, 5.5, 1.5 | Failed, failed, 0.6 |
| Longest wait for an answer | 2.0 s | 1.6 s | 1.6 s | 1.4 s |
| Actions applied twice | 0 | 0 | 0 | 0 |

- **The short turn isn't worth having.** Three of the 22 runs with it failed (the viewer was sent no poses), and none
  of the others did. On a database slower than 200 ms an action still commits, because a try that was cut off lands
  and the next one finds it by its identity; but every action then costs several tries.
- **The span first is the one to try next.** It takes the lane from actions where the database is slow. The longest
  wait for an answer over all seeds fell from 2.0 s to 1.6 s, though on seeds 1 and 17 it grew by 0.4 s. The longest
  stand is the database's in most seeds and doesn't move. One run a seed is too little to build it on: it needs more
  seeds, and a situation in which no span lands for a while.
- The seconds that the table before gives to actions leave out the transaction that settles an action whose result
  isn't known. So they are too low where the database is slow.

### The retry limits, which aren't implemented

`core.json` gives a retry limit beside each timeout: 2 for a span commit, 2 for a lease renewal, 2 for an
action, 5 for a restoring read. The role implements none. What each would change:

| Limit | Today | With the limit |
| --- | --- | --- |
| Span commit, 2 | The same rows are sent again until they are known to have landed or the holder is fenced. The holder goes quiet after the lease's term less its margin with no commit | After three attempts, 600 ms at the most, the role has to do something else. See below for what that may be |
| Lease renewal, 2 | There is no renewal of its own: every span commit renews the lease, and an island with nothing to commit commits an empty span | Nothing, unless the renewal becomes a transaction of its own |
| Action, 2 | One attempt bounded at 2 s. Inside it a conflict is tried again without a count. Out of time, the participant is answered that nothing is known, the cube is read again, and the participant asks again | A conflict is tried twice more and then answered as a conflict. Fewer transactions when many ask for one cube. The answer to an action that ran out of time doesn't change |
| Restoring read, 5 | Tried again without a count. The lease the holder claimed is renewed meanwhile | After 25 s the instance gives the island up and stands by |

**Can a limit make the role give up a span it mustn't?** Yes, if the limit is read as "drop the span and go
on". A span that ran out of time may still land. Suppose the holder dropped it and built another from the same
committed sequence, and the first then landed. The sequence is then one past where the second span starts.
The role reads that in one of two ways. For rows it has sent before, it means they landed. For rows it sends
for the first time, it means another holder wrote, and the holder stops. So as the role is built, the second
span would end the holder for no reason, and the ticks it covered would be lost with it. If the second span
were counted as sent before, its rows would be taken as committed and never written: ticks that viewers were
shown would be gone with no holder change to account for it. Neither is acceptable. While a holder holds, the
span it sent stays the span it sends.

A limit is safe only if reaching it means the holder stops holding: it goes quiet, sends nothing new, and
lets the lease pass, or stops at once. The next holder reads the rows, finds the span landed or not, and goes
on from there; what was shown and not committed is lost, at most the durability window, as at any holder
change. The role already does this by the lease's own numbers, 2.25 s after the last commit that landed. A
limit of 2 at 200 ms would do it after 600 ms, and on the slow seeds above, where most commits are cut off,
an island would lose its holder after any three cut-off commits in a row, which there is most of the time.
The contract should say what reaching the limit means. This page proposes: the limit counts attempts before
the holder goes quiet, never attempts before a span is dropped; and for a span commit it should be no tighter
than the lease's margin already is.

## The shortest path to the role being what the client talks to

Everything on this page about the role has run in the simulator and nowhere else. It is on a branch that isn't
merged, it has never exchanged a packet with the client, and the desk that people use runs the present
program. This section is the shortest honest path from there to a desk where the client's authority is the
role. Its first step has been run, on a branch that is held back: see
[what a real network showed](#the-first-step-run-what-a-real-network-showed). Nothing else is started.

What the client asks of its authority today, from its one-command start: a session at a URL on a UDP port, a
certificate hash it reads from a second address, a zone number it is given (7777 on the desk), a bot's cube
that moves, a cube it can grab and carry, and another participant's cube seen moving.

What the role lacks for that, in the order it has to come:

1. **A real port. Small.** The role's edge opens only under the simulator. Three things keep it there, and
   none is the edge itself: the UDP edge the role uses is the one the Flow build of the present program
   already runs on a real network. The three are a guard on the simulator; the session certificate, which
   comes from a constant in the test, where the Flow build takes a seed from a file; and the time and the
   random source the session library is given, which are the simulator's. The port number is derived from the
   process's address and has to become a setting.
2. **Something that says where the edge is and what its certificate is. Small.** The client reads the
   certificate hash from an address before it connects. The role publishes an endpoint row and nothing a
   client can read. A scripted client can be handed the hash; the client proper needs the address the present
   program serves, or the directory of move 5.
3. **A cluster started with the role recruited. Small.** The knob is off by default, and the desk's server
   binary is the one built on December 22, 2026, without the role. It needs the server built from this
   branch, the knob on, the grants seeded for the players (`member` and `may_grab` facts, which the seeding
   tool writes and the role, unlike the present program, enforces), and the party's seed row.
4. **Zones as data. Small.** The role takes a free zone of a list of two, zones 0 and 1. The desk's zone is
   7777. The list has to be read from rows or settings. The role and the present program must never be given
   the same zone: whether they read one clock for a lease's expiry is
   [still open](#open-point-the-leases-clock).
5. **Sessions. Medium.** A session is its source address, and the player is what the client writes. The
   client's packets would be taken as they are, but nothing binds a session to a zone or sends a client that
   asked the wrong instance on to the right one. That is the next piece of this branch, with the request
   identity moved under the session.
6. **The world the client expects. Large.** This is the real distance. The wire is the same: grab, take,
   state, release, the 5-byte answer, the heartbeat, through the same session table, so those work as they
   are. What isn't there is everything the present program does besides relaying:
   - A zone has no starting world. The present program places the scene's cubes at reset; on the role a cube
     has a pose only once somebody has pushed one.
   - Nothing simulates. A cube that is let go stays where it was let go; it doesn't fall, roll, or come to
     rest. The physics guest is move 3.
   - There is no reset.
   - A bot is a participant like any other, which is right, but the desk's bot was written against the
     present program and may use what the role lacks.
   - A viewer is handed held cubes and builds, and not cubes at rest that nobody holds.
7. **The client pointed at it, and the client's own checks run against it. Medium.** The client's start
   script, its two scripted participants, and its checks of drawing delay and resending were all measured
   against the present program. Each has to be run against the role, and the differences written down: the
   role stamps every state with the island's tick, which the present program doesn't, and answers a request
   that carries an identity in 9 bytes.

The first four are small and are what a first exchange needs. The fifth is already next. The sixth is where
the role stops being a relay and becomes an authority, and nothing short of move 3 closes it.

**The first step.** One scripted client grabs one cube through the role on a real port. Concretely:

- the edge opens outside the simulator when a setting says so, with a certificate seeded from a file as the
  Flow build of the present program seeds its own, and the certificate hash written to the trace and to a
  row;
- a one-process cluster is started from this branch's server with the knob on, and one player is granted in
  zone 0;
- the headless client that already drives the present program over real loopback UDP
  (`fdbserver/netphys/netphys_wtclient.cpp`) is pointed at the role's port and sends one grab for one cube;
- the gate is that the answer is "committed", that the cube's controller row names the player, that a state
  it then pushes comes back stamped with a tick that isn't 0, and, as its control, that a player who is
  granted nothing is refused.

That step is small: items 1 to 3 in their thinnest form, with zone 0 and no client proper. It would be the
first time the role's code has run on a real network, and it is likely to find things the simulator can't:
the session library's timers on a real clock, the peer naming for addresses that aren't IPv4, and whatever
the server process does about a UDP port when it runs as a real cluster's worker.

### The first step, run: what a real network showed

The first step was built and run on December 24, 2026: the role's edge opened on a real UDP port of a
one-process cluster, and the headless client grabbed a cube through it. With FoundationDB's UDP socket as it
is, the server corrupts its own memory on every datagram it receives, and the repair is in a file of
FoundationDB's. This branch holds the step and the repair together, and is held back until carrying that
file is decided. Everything below was measured, on a development build made from this branch.

What the step is, as built:

- The edge opens outside the simulator only when the server's environment names a port
  (`ISLAND_AUTHORITY_EDGE_PORT`) and a seed file (`ISLAND_AUTHORITY_EDGE_SEED_FILE`). With neither, nothing
  changes and no port is open. Nothing about a run under the simulator changes.
- The certificates come from the seed file, 32 bytes that are a secret and are never in the tree; the test
  makes its own from the system's random source in a scratch directory. The root and a client's certificate
  are written under a directory the environment names (`ISLAND_AUTHORITY_EDGE_CLIENT_DIRECTORY`), for a client
  to read.
- The gate is a script that starts the cluster on ports of its own in a scratch directory under the home
  directory, and stops and removes it whatever happens. It refuses the ports of a desk in use. It is
  `gates/scripts/island_edge_real.sh`.
- The headless client says `HELLO` before it asks for anything, as [a session](#a-session-and-whose-a-request-is)
  has to: the step was first built before the role had sessions, and the two are together now. Its bytes, and
  those of its answers, are in `fdbserver/netphys/session_wire.h`, which needs nothing of FoundationDB, so that a
  client and the role read one definition. The player that is granted nothing is welcomed, and refused when it
  grabs.

What the gate asks, and what it got once the socket was repaired in a private build, five runs of five:

| Gate | Result |
| --- | --- |
| The grab is answered "committed", and the answer repeats the request's identity | Yes: identity 487197452 sent and repeated |
| The controller row names the player | Yes: player 101 |
| A state the client pushes comes back stamped with a tick that isn't 0 | Yes: 12 or 13 states, tick 21 to 109 |
| Control: a player that is granted nothing is refused, and no controller row is written | Refused, no row |
| Control: with the settings left out, an island is held and no UDP port is open | Held, none open |

On that cluster the island runs at real time: 162 or 163 ticks and as many span commits in 5 s, where real
time is 160. The simulator's fault injection never showed that figure.

What the real network showed that the simulator didn't, each as it was found:

- **FoundationDB's UDP socket frees the sender's address before it is written.** On a real network a receive
  is handed to the operating system with a place to write the sender's address. The object that owns that
  place drops it when it is moved (`ReadPromise` in `flow/Net2.cpp`: its move constructor doesn't move the
  endpoint), so the address is written into freed memory, and read from it, on every datagram. The simulator
  has its own socket and never runs this. A memory checker reported it on the first datagram; without one the
  server died about a second after the first session came up, each time somewhere else: in the resolver's
  skip list, in the session library, in the database client. Most runs died. The repair is one line,
  moving the endpoint with the rest. With it, five runs of five pass and the memory checker reports
  nothing. **This is what the step needs that isn't the guard, the certificate, or the time and random
  sources:** the file is FoundationDB's, and this branch carries its own copy of it with that line. See
  [what landing the repair is](#what-landing-the-repair-is). The Flow build of the present program receives
  through the same socket and has the same fault.
- **The time for certificates.** Under the simulator the session library is given a fixed time, a constant.
  On a real network it is given the wall clock once, when the edge starts, as the present program does. A
  certificate's validity is judged against that moment for as long as the edge runs, so an edge that runs
  longer than its certificates (a day, as built) has to be started again or given the time again. The time
  the sessions' own timers run on is the run loop's, in both.
- **The random source.** Under the simulator the session library's pool is filled from the run's own
  generator. On a real network it is filled from the server's cryptographic generator, the one the server's
  own TLS draws from. The scan that keeps the role an actor forbids reading the system's random source
  directly, and this doesn't.
- **The guard.** One line kept the edge to the simulator. It now also asks for the port and the seed file.
- **One process, one instance, and it takes either zone.** The cluster controller recruits one instance on a
  cluster of one process, not three, and the instance takes zone 0 or zone 1 by its own id. So the edge of
  zone z listens on the port z after the one named, each zone's certificates are written apart, and the gate
  finds which zone came up. A desk needs to say which zone its instance holds: that is "zones as data".
- **The edge opens when the island is held.** Under the simulator it opens at once, at a port made from the
  process's own. On a real network one process may come to hold several islands, so the edge waits for the
  claim and takes the port of its zone.
- **The settings are the server's environment, not knobs.** A knob is the right place. Adding one rebuilds
  nearly all of the server, which this desk shares; the environment was used so that the step could be run,
  and it should become knobs when it lands.
- **Nothing else needed changing.** The session library's timers, the naming of an IPv4 peer, the one lane
  of transactions, and the request's identity all ran as they do under the simulator. No holder was fenced
  and no action ended with its outcome unknown.

### The second step: a desk whose authority is the role

`client/desk/role_desk_start.sh` starts a one-process cluster whose authority is the role, beside the desk whose
authority is netphysd, with units and ports of its own (FoundationDB on TCP 4695, sessions on UDP 7583, the
certificate hash on TCP 7584), and `client/desk/role_desk_stop.sh` stops it. What was built for it:

- **The zones are rows.** The row `("island_zone", zone)`, with the zone as ten digits, says that the zone is there to
  be held, and its value is the zone's place (`fdbserver/netphys/island_zones.h`). An instance reads the rows at each
  pass of its claim. With no such row the zones are 0 and 1, as before. The neighbours of an island are the zones
  its claim read, so a zone that is listed later is a neighbour from the next claim on.
- **The ports follow the place.** The edge of a zone listens on `ISLAND_AUTHORITY_EDGE_PORT` plus the zone's place, and
  its discovery on `ISLAND_AUTHORITY_DISCOVERY_PORT` plus the place. These are the server's environment and not knobs.
- **The certificate hash is served as the client reads it.** `GET /cert-hash` and `GET /owner?zone=N` answer in
  netphysd's bytes, from an actor on FoundationDB's own network (`island_discovery.cpp`), with a bound on how long
  and how many at once. The certificate's life on a real network is 13 days, since a browser refuses a pinned one of more than 14.
- **The endpoint row is written once the edge is open** on a real network, as `host:port:discovery port:hash`.

`gates/scripts/island_desk.sh` starts the desk on other ports and checks it: the served hash is the hash of the
certificate file, the owner of zone 7777 is there with that endpoint, and a granted player's grab is committed.
Its controls: a player that is granted nothing is refused, and with zone 7778 listed in its place nobody holds zone
7777 and a client that asks for it is not welcomed. It passed on December 24, 2026, on a development build with the
authority's sources at `-O1`. `gates/island_edge.sh` runs it and `island_edge_real.sh` on the flake's build, and that
run has not been made yet.

Not built: renewing the certificate while the server runs, a discovery over TLS, and an address other than the server's own.

### The third step: a starting world

- **An island starts in its scene.** When a zone has committed no span, the first holder's cubes are the zone's
  `scene_place` rows (`fdbserver/netphys/NetphysScene.h`, the rows netphysd starts a zone from), at rest, and the first
  span writes them as pose rows. A later holder goes on from the pose rows and reads no scene.
- **A cube at rest is shown.** Every cube with a pose is handed to a viewer that has it in halo 0, whether or not
  anyone holds it, and it is in the shown rows and in what a holder sends its neighbours. Before, only held cubes and
  builds were. The workload's oracle asks for it, and the planted miss `resting_cube`, which leaves cubes at rest out,
  takes the place of `unheld_cube`, which handed them out.
- **A cube's packet says its tick where `entity_packet.md` has it**: the island's tick is at byte 68, and the first
  eight bytes of the payload are the spin again. They held the last committed tick, which the heartbeat says too.

`gates/scripts/island_desk.sh` starts a scene of 16 cubes near each other and one 60 m away. A viewer whose player stands
in the world is handed those 16 where the scene has them, each tick, and not the one at 60 m, and so is one that holds a
cube. A viewer that stands nowhere is handed nothing. Its control is a desk that starts in a scene one micrometre higher,
which the comparison catches.

What it costs, and isn't solved: every cube in halo 0 is sent on every tick, at rest or not, 100 bytes each and 32 times a
second. A thousand cubes at rest are 25.6 Mbit/s to each viewer. `netphysd` sends a sleeping cube less often.

### The fourth step: the real client

The client of `client/` runs on the role with no build of its own. `client/desk/walking_skeleton.ps1 -Authority role`
starts the role's desk and runs two scripted participants with no window: the first sees the bot's cube move, grabs a cube
and carries it, and the second sees both cubes move. `gates/scripts/island_client.sh` does the same on ports of its own,
with two controls: with the first participant gone the second fails for the carried cube, and with the bot stopped the
first fails for the bot's cube. It passed on December 24, 2026, on a development build. An earlier run of it stopped at the first control,
where the engine printed no verdict in its 120 seconds on a machine that was fully loaded; the cause wasn't found.

What the client needed (`client/cube_sandbox/session_hello.gd`): it says `HELLO` every quarter of a second until it is
welcomed, or until a cube comes from an authority that asks for none, which is netphysd. It keeps its token over a lost
connection. On a redirect it connects to the holder that the endpoint row names. Once welcomed it reads the heartbeat's tick at 32 a second.

How the role differs from netphysd for this client, as far as it was seen:

| | netphysd | The role |
| --- | --- | --- |
| Before anything else | The feed starts at once | `HELLO`, and nothing before the welcome |
| Ticks | 64 a second | 32 a second |
| A carried cube | Physics moves it after the hand | It is where the last push put it: fed back 0.01 m to 0.12 m from the hand |
| A cube that is let go | It falls | It stays where it was let go, in the air |
| A holder that goes away | The hold lapses after a second | The cube stays its cube, and stands still, until it is asked for again |
| Cubes at rest | Sent seldom | Sent every tick |

The time from a grab to its answer was 39 ms to 63 ms. The two participants and the bot were on one machine, so this says
nothing about a network.

### The edge on a real network: who may reach it, its tokens and its certificates

- **Only this machine reaches it.** A `HELLO` names its player and proves nothing, so an edge on another address would
  let anyone be anybody. With the edge's settings given and an address that isn't loopback, the role fails when it starts,
  with an event of severity 40 (`IslandAuthority_EdgeNotLoopback`), and holds no island. This stands until
  [sign-in](identity.md) gives a `HELLO` something to prove itself by: its run is 16 of the 78 bytes, so there is room.
- **A session's token comes from the system's generator** (`RAND_bytes`). In the simulator it comes from the run's own, so
  that a run repeats. FoundationDB's generator outside the simulator is seeded too, and clients see what it draws.
- **Certificates are renewed half way through their 13 days**, and the hash and the endpoint row follow. A session that
  is up goes on with the certificate it began with. The client's private key is written for its owner alone to read.

`gates/scripts/island_edge_real.sh` starts the role on another address, in a network namespace of its own, and must find
it refused. `gates/scripts/check_session_token.sh` reads the source and has a planted token of the run's generator.
`gates/scripts/island_desk.sh` renews the certificates each second, and requires another hash, a session that goes on, and
a new one that is welcomed. Each of these checks first proves which program it runs against, by its SHA-256, start and
settings, and again at its end: when the program isn't the one named, or another one runs at the end, there's no result.

### Where a viewer stands

A viewer stands at its player's root when the player is in the world ([the step](moving.md#the-step)), else at the cube
with the lowest `gid` that the player holds, and else nowhere. A viewer that stands nowhere is handed nothing. A player
comes into the world with the first `MOVE`. The real client sends one each tick from its welcome on, with nobody tracked
too, so it sees the start world before it holds anything. New players enter at one of eight points about the first cube
of the island's scene, on the floor.

### The socket fault, as it could be reported to FoundationDB

This is written to be sent to the upstream project. It hasn't been sent anywhere.

**What is wrong.** On a real network, `UDPSocket::receiveFrom` in `flow/Net2.cpp` hands the operating system a
place to write the sender's address that it has already freed. Every datagram received through it writes
into freed memory and then reads the address back from it. It is in the 8.0.1 release.

**Where.** The class `ReadPromise` in `flow/Net2.cpp` carries the completion of a UDP read or write. It has a
member `std::shared_ptr<udp::endpoint> endpoint`, which owns the place the sender's address goes. Its move
constructor moves the promise and copies the two error fields, and leaves `endpoint` out:

    ReadPromise(ReadPromise&& other) : p(std::move(other.p)), errContext(other.errContext), errID(other.errID) {}

`receiveFrom` makes the endpoint, keeps a plain pointer to it, and moves the `ReadPromise` into
`async_receive_from` as its handler:

    ReadPromise p("N2_UDPReadFromError", id);
    p.getEndpoint() = std::make_shared<udp::endpoint>();
    auto endpoint = p.getEndpoint().get();
    auto res = p.getFuture();
    socket.async_receive_from(boost::asio::mutable_buffer(begin, end - begin), *endpoint, std::move(p));

The handler that was moved has no endpoint. The local `p` still owns it and frees it when `receiveFrom`
returns, which is before any datagram has come.

**What the operating system then does.** When a datagram arrives, `recvfrom` writes the sender's address, 16
or 28 bytes, into the freed block. The continuation in `receiveFrom` then reads the port and the address out
of the same freed block to fill in the caller's `NetworkAddress`. Whatever has been given that memory since
is overwritten. In a server process the damage shows up somewhere else a moment later: in three runs it was a
null node in the resolver's skip list, a bad address pointer in a QUIC library, and a bad pointer in the
client's read-version batcher.

**Why it hasn't been seen.** The simulator's network has its own UDP socket and never runs this code, and
little of FoundationDB itself receives UDP on a real network.

**How to reproduce it.** In any process on a real network (`Net2`): make a UDP socket with
`INetworkConnections::net()->createUDPSocket()`, bind it, and await
`socket->receiveFrom(begin, end, &sender)` in a loop while another program sends it datagrams. Under a memory
checker the first datagram gives an invalid write inside `recvfrom`, to an address inside a block freed by
`ReadPromise::~ReadPromise()` called from `UDPSocket::receiveFrom`, and then invalid reads in the
continuation. Without a memory checker the process fails later and somewhere else.

**The repair.** One line: move the endpoint with the rest.

    ReadPromise(ReadPromise&& other)
      : p(std::move(other.p)), errContext(other.errContext), errID(other.errID), endpoint(std::move(other.endpoint)) {}

With it the handler owns the endpoint until the read completes, and the continuation, which runs inside the
handler's call, reads it while it is still owned.

### What landing the repair is

It is one commit, and it is on this branch only.

- **The mechanism.** This repository is an overlay. `flake.nix` fetches FoundationDB's tree at the pinned
  release (`upstreamFdbSource`) and copies this repository's files over it (`mkFdbSource`: the fileset
  `fdbFileset` becomes `overlaySource`, laid over the fetched tree). A file here at a path that FoundationDB
  also has takes its place. `gates/scripts/upstream_overlay.tsv` lists every such path and says whether
  the file here differs from FoundationDB's, and the gate `upstream_overlay` fails when that list and the
  tree disagree. The list was made by comparing each path with the pinned tree: 27 files differ in content,
  this one among them, 2 differ only in their line ends, and 3 are the same byte for byte. `flake.nix` and
  `nix-dev.md` used to give a number, seventeen, which nothing checked and which wasn't right. So carrying the
  repair is adding `flow/Net2.cpp` here, as FoundationDB's file with the one line changed, and its line in
  the list.
- **What rebuilds.** `flow` is under everything. Of the flake's outputs that were evaluated with and without
  the file, the table says which change. Each that changes is a build from the start, with the flake's
  compiler: the server alone is about a thousand translation units in one derivation, and on this desk a
  cold build of it is hours. The binary cache holds none of them until they are built once and uploaded.

  | Output | With the repaired file |
  | --- | --- |
  | `libfdb_c`, `fdb-runtime`, `fdb-runtime-asan`, `fdbserver`, `fdbserver-lib` | Changes |
  | `netphysd`, `libnetphys`, `netphys-tools`, `netphysd-flow`, `netphysd-flow-sim`, `seed` | Changes |
  | `netphys-wtclient`, `netphys-loadclient`, `netphys-gate`, `spatial_fabric_tools` | Changes |
  | `libfdb_c-windows`, `fdbserver-windows`, `netphysd-windows` | Changes |
  | `avbd-guest`, `blake3_known_answers`, `documentation_site`, `atelier` | The same |

  Nineteen of the 23 outputs evaluated change, which is every one that is built from FoundationDB's tree.
- **The check that fails without it.** `gates/scripts/island_edge_real.sh memory` runs the server under a
  memory checker (Valgrind's memcheck, 3.27) with the edge open, has a client refused twice, and fails if
  the checker reports any error. It takes about two minutes on this desk: 100 s without the repair, where it
  fails on the invalid write at the first datagram, and 99 s with it, where it reports no error. It is the
  only place in the gates where the server receives a datagram on a real socket.

## Open point: the lease's clock

A lease's expiry is a time, and it is compared by whichever process wants the island next. So every process
that can hold one zone has to read the same clock.

What was read in the source:

- `netphysd` writes the expiry from the system's wall clock, in milliseconds.
- The role writes it from the run loop's `now()`. On a real cluster that is the monotonic clock plus an offset
  taken once, when the process starts, so that it equals the wall clock at that moment. After that it doesn't
  follow a correction to the wall clock.
- Under the simulator, `now()` is one simulated time shared by every process. So no simulation can show two
  holders that disagree about the time.

What follows:

- A role and a `netphysd` on one machine agree when the role starts and drift apart by every later correction
  to the wall clock. Two roles on two machines differ by the difference of their wall clocks at start. Neither
  difference is bounded by anything in the tree.
- Until the term and its margin are stated against one clock, a role and a `netphysd` are never given the same
  zone, and the role's safety rests on the fence, not on the expiry: a commit by a holder whose lease was
  taken changes nothing, whatever its clock says. The gate with two holders checks that.
- The expiry only decides how soon a dead holder's island may be taken. A clock that runs ahead takes it
  early, and the fence then stops the first holder at its next commit, inside the durability window.

## Open point: who a session is

A session is now a row with a token, and a request is its session's player's: see
[a session, and whose a request is](#a-session-and-whose-a-request-is). What follows is what was open before
that, and what of it still is: the player a session starts as is whatever its first `HELLO` writes.

In the present program the player's number is whatever the client writes. It is four bytes of a request and
the low 24 bits of `classOwner` in a push, and the authority takes it as given. RESET, in `netphysd`, is
committed with no check at all. This is so for bots and for people alike. On the role the number a request
writes has to be its session's, and the role doesn't serve RESET.

The task `accounts` fixes it: a session is signed in before it sends anything, the authority takes the player
from the session, and neither a bot nor a person sends a player number. See [identity](identity.md) and
[bots and players](bots_and_players.md).

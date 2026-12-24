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
| 1 | The edge, and the relay of held cubes with no guest: sessions come up on the role; GRAB, TAKE, and RELEASE ask the rules, are committed, and are then answered; a holder's motion is delivered at its tick and written behind | Passes its gate with three instances recruited. Not done until `roles_together` passes |
| `roles_together` | Several instances of the role at once, judged by the visibility check against the world's oracle. See [below](#several-instances-of-the-role-judged-by-the-visibility-check) | The same-role level is built and passes. The world's oracle at a boundary is not exercised yet |
| 2 | Interest: each session is sent only what is in its player's halo | Ready after `roles_together` |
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
  a changed holder is refused. An action that ended with nothing known is answered as a conflict, and the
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
| The committed span (tag 13, slot 1) | The sequence number of the last commit, and the first and last tick it covered |
| A cube's pose (tag 10) | The newest pose committed for the cube, 36 bytes as `netphysd` writes them |
| A cube's holder, controller, and clock (tags 9, 4, 5) | As the authority's commit writes them |
| The grants | `member` and `may_grab` facts of the evaluator, as the seeding tool writes them |

What move 1 leaves out, and where it goes:

- Interest is built within an island and not exercised at its lines: no run puts a cube near 50 m or 52 m of
  a viewer. That, and the halo across islands, are the rest of move 2 and of `roles_together`.
- A role that takes an island reads its cubes back from the rows, up to 1000 in one read, and delivers each
  held cube where the rows have it. A world with more cubes needs the read cut into pages, which comes with
  the guest's world in move 3.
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
island's positions for that tick. In this move the oracle's set is every cube that somebody holds. Every pose
a participant accepts must be one it was handed. The island's ticks have no gap.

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

The other gates, each with a control that is a test file of its own and must fail:

| Gate | Planted control |
| --- | --- |
| A's poses reach B | No tick is delivered: B is sent nothing |
| After the restart, B is sent poses by a role recruited anew | Recruitment is switched off: nothing resumes |
| B pushes a position for the cube A holds. Nobody is ever handed it | A pushes without holding the cube: nobody is sent it. And the holder check is removed: B's position is delivered |
| B, who is granted nothing, asks to grab a cube that nobody holds. It is refused and no row is written | The rule check is skipped: the grab commits |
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
  step's own request has gone. The wire can't tell the two apart; a request identity in the reply would.

This score was for one instance. [Several instances](#several-instances-of-the-role-judged-by-the-visibility-check)
are judged below, and until the world's oracle passes at a boundary, move 1 isn't done.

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
- The role's machine names a session by that same key, and the visibility check names a viewer by its address.

What it becomes: one QUIC context for each socket, serving many connections; sessions keyed by connection ID;
the source address updated when a valid packet arrives from a new one. Its gate is a participant whose address
and port change mid-session and that keeps its session and misses no tick by the visibility check, with the
control that sessions keyed by address lose it. Nothing new in the role assumes that an address identifies a
client beyond what the shared table already does. The connection-ID format that routes between several edge
instances is a later step.

## Several instances of the role, judged by the visibility check

This is the task `roles_together`. Its first part is built: several instances of the same role at once, each
island judged by its own oracle. Its second part isn't: the world's oracle across islands.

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
  another of its cubes does. A viewer whose player controls no cube is handed every held cube of the island.
  This is built and judged in every run, but no run yet puts a cube near the 50 m and 52 m lines.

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
- The simulator's own kills (`Attrition`) are switched off in every run. The runs restart processes
  themselves, at chosen moments. No run tolerates the simulator's kills yet, and none has been tried with
  them.

### What isn't built

- **The world's oracle at an island's boundary.** The check already computes what a viewer sees over every
  island's positions, and counts a cube of another island that the viewer sees and wasn't handed. No scenario
  puts two islands' participants within 50 m of each other yet. When one does, it will fail: an instance knows
  its own island's cubes only. That failing level is the frontier. Its eight situations: both viewers deep
  inside one island; viewer and peer on different islands 10 m apart; a peer walking toward the viewer across
  the boundary; a peer walking away past 52 m; the viewer moving toward the boundary; two instances contending
  for the viewer's island; the peer's instance killed; the viewer's instance killed.
- **An island has no place.** A cube belongs to the zone it was grabbed in, wherever it is. So a session can't
  cross from one island to another by moving, and "the boundary" is only where two islands' cubes come near.
- **The planted misses of the world's oracle:** a peer of another island inside 50 m left out, which is the
  present behaviour and needs no planting; a peer beyond 52 m kept, which the role can plant and no test file
  asks for yet; one peer delivered by two instances, which can't happen while no instance delivers another's
  cubes; interest computed for each island alone, which is again the present behaviour; and the per-layer
  control, which waits for cubes to have a layer.
- **The smallest step toward passing at a boundary.** Each instance already commits the newest pose of every
  cube that moved, in spans. A neighbour reads the poses near it from those rows in its own tick and hands them
  to its viewers. The cost is freshness: a cube of another island is seen where the rows have it, so it lags by
  the neighbour's uncommitted span, up to the durability window of 250 ms, plus one read. Sending motion from
  instance to instance removes the lag and is a second step. The ghost and merge code (`NetphysMerge.h`,
  `NetphysLease.h`) decides when two islands should become one and replays an island's operations on a standby;
  it doesn't feed one island's positions into another's feed.
- **The simulator's own kills and partitions left on** for some seeds.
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
| `roles_together` | Several instances of the island authority at once: two zones each with its own holder on different processes, instances contending for one zone, each holder killed in turn; then the visibility check against the world's oracle across islands | The same-role level of `island_relay` passes on every run with one `Unseed`; for every viewer and tick, what the instances together hand a viewer equals `sees` over every island's positions, in 8 of 8 situations | A holder that goes on delivering without its lease; the lease read removed from the commit; a peer beyond 52 m kept; a peer inside 50 m left out; interest computed for each island alone | Taken. The same-role level is built; the world's oracle is computed and no scenario exercises a boundary yet |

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

**The announcement, agreed between the two sides and proposed for the contract.** It is the layout the client
already reads (`client/cube_sandbox/provisional_commands.gd`), which the authority now sends. It is a `command`
of type `0x7F01`, from the top of the range, clear of the numbers the contract will assign. The authority sends
it to every session as it sends the heartbeat, at most once in a heartbeat's period; a newer one replaces one
that hasn't left. Its `sub_index` is `0x002c7f01`. Its run is 44 bytes, little-endian:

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

### Not built

- The Like; what the party features; entering an overlay. They come in that order, each on the one path to
  the rules.
- A build is one thing at a position. It carries no shape and no behaviour.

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
  window fails it. The retry limits that `core.json` gives beside the timeouts aren't implemented: a span
  is sent again until it is known to have landed or the holder is fenced.
- **What moved with the numbers.** Every scenario ran again. One stopped passing and showed a fault in the
  role, not in a timing. With a span's commit given 200 ms, a database slowed by fault injection made most
  commits run out of time, so the island spent most of its time at the durability bound, at about a fifth of
  real time. The role dropped every push that arrived at the bound, so a holder could never move its cube
  and the island went deaf. A push at the bound now moves the cube, and the tick that is delivered when a
  commit lands has the newest pose: the bound is on ticks not committed, not on pushes. On the same slow
  database the read of a cube that a new holder doesn't know yet waited behind a stream of requests for ever,
  because an action went before a read in the island's one lane; a read now goes first. And a holder's lease
  passes more often: three seconds with no commit landing inside 200 ms is common under fault injection, so
  an island changes holder where it used to wait. The only test timing
  that changed is the party's shortened period, 96 ticks in place of 192, which is still three seconds.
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

The player's number is whatever the client writes. It is four bytes of a request and the low 24 bits of
`classOwner` in a push, and the authority takes it as given. RESET, in `netphysd`, is committed with no check
at all. This is so for bots and for people alike, and it is so on the role, which doesn't serve RESET.

The task `accounts` fixes it: a session is signed in before it sends anything, the authority takes the player
from the session, and neither a bot nor a person sends a player number. See [identity](identity.md) and
[bots and players](bots_and_players.md).

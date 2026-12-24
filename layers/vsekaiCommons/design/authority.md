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
| 1 | The edge, and the relay of held cubes with no guest: sessions come up on the role; GRAB, TAKE, and RELEASE are committed and then answered; a holder's STATE is relayed at once and written behind | In progress |
| 2 | Interest: each session is sent only what is in its player's halo | Ready after move 1 |
| 3 | The tick with the guest: the resident world, its step, and its digest | Ready after move 2 |
| 4 | Several zones, scene rows, hold lapse, and silent islands | Ready after move 3 |
| 5 | Discovery and certificates: the certificate hash and the owner of a zone served by the map listener; rotation as a timer in a machine; the node's endpoint row | Ready after move 1 |
| 6 | The gauges sent by a coroutine, which is also the outbound client that sign-in needs | Ready after move 1 |
| 7 | Ghosts, merge, and split | Ready after move 4 |
| Last | `netphysd` becomes a start-up of the same actors for a desk with no cluster controller, or is retired; its seal gate is rewritten or removed in the same commit | Ready after move 7 |

### Move 1

The role is written to the tick's rule that a late commit degrades and doesn't break. See
[the tick](tick.md).

- **Motion is relayed at once.** A push from the session that controls a cube goes to the sessions the moment
  it arrives, stamped with the island's tick. It doesn't wait for a commit.
- **Motion is written behind.** One transaction is in flight for the island at a time. While a commit is in
  flight, later pushes gather, and the next commit writes only the newest pose of each cube that changed, with
  the first and last tick it covers and a sequence number.
- **Every commit is fenced.** The commit's transaction reads the island's lease and writes nothing if the owner
  or the epoch has changed. A role that is fenced throws its cache away and ends; the cluster controller
  recruits again, and the new role reads the rows.
- **Every commit is safe to send again.** The transaction first reads the last committed sequence number. If
  the number is already one past the role's own, an earlier send landed, and nothing is written twice.
- **What can be lost is bounded.** The island's tick never runs more than the durability window, 16 ticks
  (250 ms), ahead of the last committed tick. At the bound the tick stops and pushes aren't relayed until a
  commit lands.
- **A role that can't commit goes quiet before its lease can run out.** After two thirds of the lease's term
  with no commit, it sends nothing that claims authority until a commit lands or it is fenced.
- **Actions wait for their commit.** GRAB, TAKE, and RELEASE are answered only after their transaction
  commits, and that transaction also reads the lease.
- **Each relayed cube says how far the rows are behind it.** Its `hlc` field carries the island tick in the
  high 48 bits and a count within the tick in the low 16. The first 8 bytes of its payload carry the last
  committed tick, little-endian. The island's heartbeat carries both ticks too. A client orders motion by the
  heartbeat's epoch and then by `hlc`, and discards older motion when the epoch rises. The place of the
  committed tick in the cube's packet is this move's choice, until [the entity packet](entity_packet.md) fixes
  it.

What the role keeps in rows for a zone:

| Key | Value |
| --- | --- |
| The lease (tag 12) | Owner, epoch, and expiry, as `netphysd` writes them |
| The committed sequence (tag 13, slot 0) | The number of write-behind commits, advanced by one in each |
| The committed span (tag 13, slot 1) | The sequence number of the last commit, and the first and last tick it covered |
| A cube's pose (tag 10) | The newest pose committed for the cube, 36 bytes as `netphysd` writes them |
| A cube's holder, controller, and clock (tags 9, 4, 5) | As the authority's commit writes them |

What move 1 leaves out, and where it goes:

- Every session in the zone is sent every relayed cube. Interest is move 2.
- A cube's pose isn't sent to a session that joins late until the cube's next push. The periodic snapshot comes
  with the tick in move 3.
- A hold doesn't lapse when its session goes away. That is move 4.
- The role opens its edge only under the simulator. Its session certificate comes from a seed that is a
  constant in the test, and a real edge needs a certificate that isn't. That is move 5.
- A participant finds the role's address from the cluster's own record of its roles, which stands in for the
  directory. Every participant uses the same stand-in. That is move 5 too.
- The role holds one zone, zone 0.

### The gates of move 1

All run under the simulator with fault injection on, and each control is a test file of its own that must
fail.

| Gate | Planted control |
| --- | --- |
| Participant A grabs a cube and pushes its pose. Participant B receives the poses in order, each owned by A | The relay is switched off: B receives nothing |
| The role's process is restarted. The role is recruited again, and B receives poses from the new one | Recruitment is switched off: nothing resumes |
| B pushes a position for the cube A holds. Nobody is ever sent it | A pushes without holding the cube: B receives nothing. And the holder check is removed: B's position is relayed |
| A second holder takes the lease while the role's commits are stalled. The role's late commit changes no row | The lease read is removed from the commit: both write |
| A commit lands and its result is reported as unknown. The sequence advances once | The sequence check is removed: the span is applied twice |
| Every relayed cube's tick is at most the durability window past its committed tick | None of its own; it is checked in every run above |

The participants are driven by a script and speak the public wire through the wire's own codec. They have no
access to the database, and no message, field, or route that a person's client lacks.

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

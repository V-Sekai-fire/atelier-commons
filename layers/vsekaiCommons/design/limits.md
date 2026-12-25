# Limits

This page covers the limits the design sets on itself, and the limits of what runs today. Read
[verbs](verbs.md) first. More of what runs today is under "Current condition" in [the plan](CORE.md#the-plan).

## Rules

- The world is closed. An operation, class, verb, content kind, geometric operation, or basis that isn't listed
  isn't valid: it's dropped, rejected, or decoded to nothing. Numbering is append-only. There's no open
  extension range to fill, which is the inverse of a platform that hands you a range of codes to define.
- Nothing is localized. There's no shard, instance, or per-player copy of the world. The vis-check enforces it.
  So one authority serves people on every continent, and someone is always far from it. See
  [Where the authority runs](distance.md#where-the-authority-runs).
- The system is deterministic by construction. Every FoundationDB read is key-ordered, and every container
  that's iterated is a `std::vector`. One iteration over an `unordered_map` breaks `Unseed` and fails the gate.
- Engines and guests are archives on releases, pinned by hash. See [storage](storage.md#releases).
- Every guest is content-addressed and checked against its hash. A first-party guest is pinned by a release of
  its source repository. Player-authored logic is pinned by the digest of the blob in its `build` or `motion`
  artifact.
- No engine runs on the runtime host. The engine runs only as guest ELFs on GuestRV.
- Motion can be lost on a failover, and nothing else can. The loss is bounded by the durability window, 8
  ticks, which is 250 ms at 32 ticks a second. This is a deliberate trade: the tick doesn't wait on its commit,
  and what a participant is told has happened is always committed. See
  [The durability window](tick.md#the-durability-window).
- Nothing is sent or tried again because time has passed. State machines with mailboxes are moved by events, and the
  connection's report of a loss is one. Decided, not yet built everywhere: see
  [how people are told of](moving.md#how-people-are-told-of). FoundationDB's own timeouts, the lease, and the
  heartbeat stay.
- The wire has one frame, the world's. See [one frame](entity_packet.md#one-frame).
- Everybody is shown, with less detail the farther they are. See [the rule](presence.md#everybody-is-shown).
- A late tick is slower, never wrong. No tick is skipped. An island that can't keep up runs its clock slower
  and says so in its heartbeat. See
  [Fixed step, catch-up, and slower time](tick.md#fixed-step-catch-up-and-slower-time).
- The tick stays inside FoundationDB's limits by construction: a transaction of at most 5 seconds and
  10,000,000 bytes, a key of 10,000 bytes, a value of 100,000 bytes, and one commit pipeline shared by every
  island. Five seconds is the ceiling, not the wait: each transaction sets its own shorter timeout. See
  [FoundationDB's limits](tick.md#foundationdbs-limits-and-how-the-tick-keeps-inside-them).

## Current limits

These are limits of the programs that run today, not of the design. See
[What each authority does today](tick.md#what-each-authority-does-today).

- Every tick waits on its own commit, so the commit's latency caps the rate. An island in play measures 28
  to 38 ticks a second, unevenly, under load. The programs were written for 64 and don't hold it. The
  contract's tick is 32, and no program ticks at it yet. See [The rate](tick.md#the-rate).
- A tick that starts late isn't followed by an extra step, and the island doesn't announce that it's slow.
- Nothing uncommitted is shown, so the durability window is zero today, at the cost of the rate.
- During a database stall, an island stops: it sends no motion and holds no action.
- The lease's expiry is a time of day, written from the wall clock by one program and from the run loop by
  another, so the two must not contend for one zone.

## Standing constraints

- Commits, pushes, and attribution follow the `AGENTS.md` at the root of the repository.
- Work lands in the tree of this repository, never inside a vendored engine.
- A preflight check that fails under an agent's supervision stops for a person.
- Nothing the work needs is kept only outside the repository and its pinned releases.

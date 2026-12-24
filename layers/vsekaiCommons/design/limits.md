# Limits

This page covers the limits the design sets on itself. Read [verbs](verbs.md) first. The limits of what runs
today are under "Current condition" in [the plan](CORE.md#the-plan).

## Rules

- The world is closed. An operation, class, verb, content kind, geometric operation, or basis that isn't listed
  isn't valid. Numbering is append-only. There's no open extension range.
- Nothing is localized. There's no shard, instance, or per-player copy of the world. The vis-check enforces it.
- The system is deterministic by construction. Every FoundationDB read is key-ordered, and every container
  that's iterated is a `std::vector`. One iteration over an `unordered_map` breaks `Unseed` and fails the gate.
- Every guest is content-addressed and checked against its hash. A first-party guest is pinned by a release of
  its source repository. Player-authored logic is pinned by the digest of the blob in its `build` or `motion`
  artifact.
- No engine runs on the runtime host. The engine runs only as guest ELFs on GuestRV.

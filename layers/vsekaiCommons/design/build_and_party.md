# Build and party

This page covers SCULPT, the one committed action, and the party, the one mechanic the core schedules. Read
[verbs](verbs.md) first, then [the tick](tick.md).

## SCULPT: the committed action

SCULPT, which means build, is the one action the core fixes. The authority meshes the build—a CSG, SDF, or Slug
operation tree, or a `loop × keyframes × basis` expansion—and commits it to the one world under an owner-key
lease (op 32) in the same tick. From the commit, everyone sees the build and it's saved. Two nodes can't both
claim the same owner key.

SCULPT is deterministic. The gate checks that a change replays to a bit-identical `Unseed`, so there's no table
of weighted outcomes. If a product has a random pull, it isn't part of the core. See `sculpt` in
[`core.json`](core.json).

## The party

The party is the one mechanic the core schedules. It's a seeded point that pulls the crowd together and jumps
on a fixed cadence, so the hot island changes through a session. The authority announces it as a `command`,
not as a new primitive. It's the moving crowd that the halos and the migration path must survive. For its
schedule, see `event` in [`core.json`](core.json).

## The build loop, and the party that follows it

> Decided, not yet built.

- A build command commits one geometric term in its tick, and the build reaches every halo-0 feed in the
  same tick. A build is an action, so its tick is the tick after its commit, and it's acknowledged only after
  that commit. See [Motion and actions](tick.md#motion-and-actions).
- The party is a result of the build loop. Its next point is chosen from where building happened. With no
  building, it falls back to the seed.
- Everything a person places is a build: geometry, an entry pulled from the [inventory](inventory.md), and the
  nodes and wires of a script. See [logic](logic.md).

| Gate                                              | Planted control, which must fail               |
| ------------------------------------------------- | ---------------------------------------------- |
| The build is in every halo-0 feed in its tick     | With the commit dropped, a feed shows it       |
| The party's next point is where building happened | With building ignored, the point is the seed's |

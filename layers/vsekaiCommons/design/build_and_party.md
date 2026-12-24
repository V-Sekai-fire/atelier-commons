# Build and party

This page covers what a person does in the world: build something, have everyone nearby see it, and find other
people at the party, which goes where building happened. It also covers how the things people gather around
sustain the world. Read [The game loop](CORE.md#the-game-loop) first, then [verbs](verbs.md) and
[the tick](tick.md).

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

> Decided, not yet built. Today a person can grab a cube and move it, the move is committed, and the people
> near it see it. No authority and no client has a build command, a party announcer, or an inventory.

The build loop has four steps:

1. Make. A person places a piece with their hands, within reach in a headset or along a cursor ray at a desk.
   A piece is one term of the geometric IR. See [geometry codes](geometry_codes.md).
2. Commit. A build command commits the term to the one world, under the lease of the island it lands on. A
   build is an action, so it's applied in a transaction that reads the lease and the rows it depends on, and
   it's acknowledged only after that commit. See [Motion and actions](tick.md#motion-and-actions).
3. See. The committed build is an input to the next tick the island steps, and it reaches every halo-0 feed in
   that tick. The outer halos show it at their own rate. See [presence](presence.md#what-every-player-sees).
4. Keep and share. The build goes into the person's [inventory](inventory.md). It can be published as a
   [content artifact](content_format.md), which another person loads and builds on. A changed build sends only
   its changed chunks, so building on someone's work is cheap.

Everything a person places is a build: geometry, an entry pulled from the [inventory](inventory.md), and the
nodes and wires of a script. See [logic](logic.md).

The party is a result of the build loop:

- The schedule stays as `event` in [`core.json`](core.json) has it: one party at a time, a jump every
  `every_ticks` (1920 ticks, which is 60 seconds), by at most `max_jump_m`, kept `margin_m` inside the region.
- At each jump, the next point is chosen among the builds that were committed since the last jump. The party
  moves toward the chosen build, and stops at `max_jump_m` if the build is farther than that.
- If nobody built in the period, the party makes the seeded jump described under [The party](#the-party).
- The choice is a function of the committed rows and the seed, and of nothing else. So two runs of one seed
  with the same builds put the party in the same place, and the gate can replay it.
- The authority announces each jump as a `command`. Its number isn't reserved yet. See
  [Commands to come](commands.md#commands-to-come).

The rule that picks one build among several isn't fixed yet. Neither is whether Likes weigh it.

| Gate                                              | Planted control, which must fail               |
| ------------------------------------------------- | ---------------------------------------------- |
| The build is in every halo-0 feed in its tick     | With the commit dropped, a feed shows it       |
| The party's next point is where building happened | With building ignored, the point is the seed's |

The first slice is one build, committed and seen, and the party following it. It's the task `build_and_party`
of [the plan](CORE.md#the-plan).

## Popularity and sustainability

> Decided, not yet built. No Like, no feed, no curated release, and no payment exists. This is the design of
> the product on top of the core, and the core fixes none of it.

Sustainability comes with popularity. What people make is free to publish, what other people like is measured,
and money is spent on a thing only after people have shown that they want it.

- Coming in is free. The flat client needs no headset and no payment. What is paid for is the content that is
  released over time, not entry.
- The Like is the measure. A person gives a Like to a build, a space, or the party. It's give-only and
  positive-only: there's no dislike, it isn't currency, and it's never spent or traded. Likes are the
  product's state, not the core's.
- A creation climbs a ladder, and each step is earned by the demand that the step before it proved:

| Step            | What it is here                                                                         |
| --------------- | --------------------------------------------------------------------------------------- |
| Origination     | The build loop. Anyone publishes a build for nothing                                    |
| Demand          | The Likes that a build collects                                                         |
| Curated release | A well-liked build gets a production pass of higher fidelity and is sold in a release   |
| Adaptation      | Other people build on the published artifact                                            |
| Featured event  | The most-liked creations become the party, the event that everyone can reach            |
| Goods           | Physical figures and kits of popular avatars and builds                                 |

- A creation climbs only as far as its Likes carry it, so spending on production always follows proven demand.
- The releases are the lasting income. Origination stays free.

The party is also the heaviest load the design must carry: a crowd in one halo 0, on one island, which then
moves on. The halos and [the migration path](world.md#the-migration-path) exist to survive it: when a crowd
takes an island past its budget, the island is handed to another node, so one core doesn't carry the crowd for
the whole session. The cost stops being linear there, and no player count is claimed. See
[Capacity and passing](tick.md#capacity-and-passing).

This section restores the product document's "Positioning and sustainability", which left the tree when the
design was cut to two documents. Nothing in it is numbered or built, and the task `interfaces` reserves no
number for a Like yet.

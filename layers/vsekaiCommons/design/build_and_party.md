# Build and party

This page covers what a person does in the world: build something, have everyone nearby see it, share it, and
meet everyone else at the party. It covers SCULPT, the build loop, the party, the Like, the live feed, and the
density map. Read [The game loop](CORE.md#the-game-loop) first, then [verbs](verbs.md) and [the tick](tick.md).

SCULPT and the party's schedule are the core's. The rest of this page is the product on top of the core, not a
rule that the core imposes.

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

## The build loop

> Decided, not yet built. Today a person can grab a cube and move it, the move is committed, and the people
> near it see it. No authority and no client has a build command or an inventory.

```
SCULPT → COMMIT to the one world → SEEN by everyone → SAVE AND SHARE
```

1. Sculpt. A person places and shapes a term of the geometric IR with their hands: an operation tree, or a
   `loop × keyframes × basis` expansion. See [geometry codes](geometry_codes.md).
   - A piece is placed within arm's reach in a headset, or along a cursor ray in the flat client. The authority
     clamps where a piece may land.
   - The operation tree is integer and quantized, so one build bakes to the same bits on every node.
   - A build can carry behavior as well as shape. Behavior is the `logic` basis of the same primitive, written
     in any of the four forms of [the logic language](logic.md). It's part of SCULPT, not a seventh verb.
2. Commit. A build command commits the term to the one world, under the lease of the island it lands on. A
   build is an action: it's applied in a transaction that reads the lease and the rows it depends on, and it's
   acknowledged only after that commit. Shape and behavior become durable only through this commit. See
   [Motion and actions](tick.md#motion-and-actions).
3. Seen. The committed build is an input to the next tick the island steps, and from that tick it's in every
   halo-0 feed. Distant viewers see it through the outer halos, at each ring's rate and resolution. Behavior
   is seen the same way: the state it commits rides the same vis-check. See
   [presence](presence.md#what-every-player-sees).
4. Save and share. The build goes into the person's [inventory](inventory.md). A committed build is published
   as a [content artifact](content_format.md). A changed build sends only its changed chunks, and another
   person loads it and builds on it. Saving is publishing the artifact, so there's no separate export.

The older text said that a build commits and is seen in the same tick. Since the tick was redesigned, a build
is seen from the tick after its commit. `sculpt.confirm` in [`core.json`](core.json) still has the older word.

Everything a person places is a build: geometry, an entry pulled from the [inventory](inventory.md), and the
nodes and wires of a script. See [logic](logic.md).

### Who made a build

> Decided. Nothing is built.

A build carries its circle and its creator name: the pen-name it's published under, and the name of the one who
made it. That's what other people see on it, never an account or a sign-in. See
[Creators: the circle and the creator name](identity.md#creators-the-circle-and-the-creator-name).

This loop is the free bottom of the content lifecycle: anyone publishes a build for nothing. Save and share
hands other people an artifact that they can adapt and build on cheaply. The Like is how a creation earns the
next, bigger production, up to the party. See [sustainability](sustainability.md).

| Gate                                          | Planted control, which must fail         |
| --------------------------------------------- | ---------------------------------------- |
| The build is in every halo-0 feed in its tick | With the commit dropped, a feed shows it |

## The party as an event

> Decided, not yet built. No authority announces a party, and no client shows one.

The party turns being together into an event. It's the moving crowd that breaks any fixed split of the world
into islands: one island must hold a dense crowd and then hand it on. Without the party, capacity is an
abstraction. With it, the design has something to fail against.

- There's one party at a time, and everyone can reach it. It's in the default overlay, which everyone holds, so a
  person in a headset or at a desk can get there. See [overlays](overlays.md#the-directory-and-islands). The live feed points the way.
- It moves on a seeded schedule. A seed revealed at the start of the session drives `splitmix64`. Every
  `every_ticks` (1920 ticks, which is 60 seconds), the point jumps `max_jump_m` from the last, reflected into
  the reachable region, at radius `radius_m`. See `event` in [`core.json`](core.json). Because the schedule
  is fixed and seeded, a bot converges on the party and checks the path, a replay stays bit-identical, and no
  build can tune where the crowd will be.
- It's announced as a command, not as a new message. The party's position, its radius, and the tick of its next
  move ride a `command`, as the heartbeat does. The command's number isn't reserved yet. See
  [Commands to come](commands.md#commands-to-come).
- The crowd migrates with it. When the crowd takes an island past its budget,
  [the migration path](world.md#the-migration-path) hands the island to another node. So the hot island changes
  through the session, and one core doesn't carry the crowd for all of it.
- The product decides what the party is: a concert, a premiere, or a build jam. Smaller parties for one overlay
  may also appear.
- It's the top of the content lifecycle. The product's earlier design said: "The most-Liked, demand-validated
  creations graduate from a personal build into the featured, scheduled, world-wide event everyone converges
  on." This is how the party is a result of the build loop. The leader can't always be the one promoted, so
  the rule for what is featured is [below](#what-the-party-features). See [sustainability](sustainability.md).

### What the party features

> Proposed, not decided. Every number here is provisional, and none is in `core.json`.

A ladder that only promotes the current leader stops measuring what is wanted and measures only what is
already known. So the party doesn't feature a strict top of the list:

- The selection is a deterministic function of the committed rows and the seed, and of nothing else. A replay
  of one seed over the same rows features the same builds.
- A period is the time between two jumps, which is `event.every_ticks`. Each period has a fixed number of
  featured slots: 4.
- Likes are counted over a recent window, not over a lifetime: the last 60 periods, which is one hour.
- A build that was featured sits out for the next 4 periods.
- One owner holds at most 1 slot in a period, so one owner can't hold every slot.
- At least 1 slot in each period goes to work that was never featured, so that new work can be seen and earn
  its Likes. It's drawn by the seed among the builds committed in the window.
- The other slots are drawn by the seed with weight by recent Likes. A build with more recent Likes is more
  likely to be featured, and it's never certain.

Featuring is also stratified by tier, to be equitable to people at different tiers. Comparing a first build
with an established creator's on one scale only ever promotes the established one.

- Each creator falls in a tier, read from the committed rows. Provisionally, a tier is a band of the Likes
  that the creator has received so far, and there are 3 bands. What a tier is hasn't been settled.
- The featured slots are shared across the tiers. Every tier that has eligible work is featured within a
  bounded number of periods: 2.
- No tier takes more than its share while another tier has work waiting. A share that a tier can't fill goes
  to the tiers that can.
- Within a tier, the seeded draw is weighted by recent Likes among that tier's creators only.

It's open whether "owner" and "creator" in these rules count the circle or the creator name. The suggestion is
that the limit of one slot counts the circle, so that one group can't fill the slots under several names, and
that the tier is the circle's.

| Gate                                                              | Planted control, which must fail                    |
| ----------------------------------------------------------------- | --------------------------------------------------- |
| One seed over the same rows features the same builds              | A draw that reads a clock or an unordered container |
| Every period features at least one build never featured before    | With the reserved slot removed, a period has none   |
| No owner holds two slots, and no build returns inside its sit-out | With either rule removed, the leader repeats        |
| Every tier with eligible work is featured within its bound        | With one scale for all, the lowest tier waits       |

### A proposal: the party moves toward building

> Proposed, not decided. This rule isn't in the product's earlier design, and it changes the schedule above.

At each jump, the next point is chosen among the builds that were committed since the last jump. The party
moves toward the chosen build, by at most `max_jump_m`, and makes the seeded jump if nobody built. The choice
is a function of the committed rows and the seed only, so a replay still agrees. Under this rule a build does
tune where the crowd goes, which the seeded schedule was meant to prevent. Its gate would be that the party's
next point is where building happened, with the control that the point is the seed's when building is ignored.

## The Like, the live feed, and the density map

> Decided, not yet built. None of the three exists, and no command number is reserved for any of them.

- The Like. A person gives a Like to a build, a space, or the party. It's give-only and positive-only: there's
  never a dislike, it isn't currency, and it's never spent or traded. Likes accumulate as the product's state
  over the content face, not as core state. Giving one rides a `command`, so it adds no primitive. Likes are
  the demand signal: a creation climbs the ladder of [sustainability](sustainability.md) only as far as its
  Likes carry it.
- The live feed. One feed for the whole world carries builds committed, spaces opened, and party alerts. So
  creation is a social event, and the crowd knows where the party is. It's a broadcast of the product over the
  content face, not core state.
- The density map. The authority sends the party's position with a coarse map of where players are, so the
  client can show where the crowds are. The feed and the density map also show where the Likes are landing.

# Build and party

This page covers what a person does in the world: build something, have everyone nearby see it, share it, and
meet everyone else at the party. It covers SCULPT, the build loop, the party's schedule, and the Like. The
party as an event is on [party](party.md). Read [The game loop](CORE.md#the-game-loop) first, then [verbs](verbs.md) and [the tick](tick.md).

SCULPT and the party's schedule are the core's. The rest of this page is the product on top of the core, not a
rule that the core imposes.

## SCULPT: the committed action

Every world has actions whose outcome only the authority decides. SCULPT, which means build, is the one the
core fixes, and the central one of the six verbs. The authority meshes the build—a CSG, SDF, or Slug operation
tree, or a `loop × keyframes × basis` expansion—and commits it to the one world under an owner-key lease
(op 32). From the commit, the build is saved, and from the tick after it, everyone sees it. The commit is the
authority's decision, and the lease guards it, so two nodes can't both claim the same owner key. What a build
looks like is the product's. That it's committed, shared, and durable is the core's.

This section used to say that the commit and the sight of it happen "in the same tick". The tick redesign
changed that: a build is an action, acknowledged after its commit and seen from the next tick. See
[Motion and actions](tick.md#motion-and-actions).

SCULPT is deterministic, unlike a random roll for loot. The gate checks that a change replays to a
bit-identical `Unseed`, not that a distribution of outcomes holds, so there's no table of weighted outcomes. If
a product has a random pull, for a cosmetic or in a marketplace, it's a mechanic of the product and isn't part
of the core. See `sculpt` in
[`core.json`](core.json).

## The party

The party is the one mechanic the core schedules. It's a seeded point that pulls the crowd together and jumps
on a fixed cadence, so the hot island changes through a session. The authority announces it as a `command`,
not as a new primitive. It's the moving crowd that the halos and the migration path must survive. For its
schedule, see `event` in [`core.json`](core.json). The product decides what it means: a concert, a premiere,
or a build jam. Crowding it is what makes the problem hard, and the seeded path is what lets a bot converge on
it and the gate stay deterministic. What it is as an event, and what it features, are on [party](party.md).

## Why build here

Beyond raw capacity, the reason to build here is that you build in one shared, persistent world that isn't
split into copies, with your hands. The target for feel is physical interaction and presence of high fidelity,
in the VR mode. The core exists to make that cheap to compose and hard to fake: a built thing really is in the
one world, and really is seen by everyone. The look that carries it is on [client](client.md).

## The build loop

> The first turn is built, in the flat client and netphysd: a person makes one primitive with a size, a color, and a
> turn; everyone in the space sees it; another person keeps it, and builds a changed one from it; and both stand
> after the server is killed and started again, each with its maker's name. Two scripted people went around, on film.
> No second person has done it yet. The rest of this section is decided and not built: operation trees, shaping with the hands,
> behavior, content, and the outer halos. See [the build commands](commands.md#the-build-commands).

```
SCULPT → COMMIT to the one world → SEEN by everyone → SAVE AND SHARE
```

1. Sculpt. A person places and shapes a term of the geometric IR with their hands: an operation tree, or a
   `loop × keyframes × basis` expansion. See [geometry codes](geometry_codes.md).
   - A piece is placed within arm's reach in a headset, or along a cursor ray in the flat client. The authority
     refuses a piece that's out of range.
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
   as [content](content_format.md): its editable source and the baked result that others load both go to
   object storage. A changed build sends only its
   changed chunks, and another person loads it and builds on it. Saving is publishing, so there's no separate
   export.

Everything a person places is a build: geometry, an entry pulled from the [inventory](inventory.md), and the
nodes and wires of a script. See [logic](logic.md).

### Who made a build

> Decided. Nothing is built.

A build carries its circle and its creator name: the pen-name it's published under, and the name of the one who
made it. That's what other people see on it, never an account or a sign-in. Only the circle's owner publishes under the
circle, and the same content is published under one circle only. A collaboration picks one circle and credits
each contributor's creator name. See
[Creators: the circle and the creator name](identity.md#creators-the-circle-and-the-creator-name).

This loop is the free bottom of the content lifecycle: anyone publishes a build for nothing. Save and share
hands other people an artifact that they can adapt and build on cheaply. The Like is how a creation earns the
next, bigger production, up to [the party](party.md). See [sustainability](sustainability.md).

| Gate                                          | Planted control, which must fail         |
| --------------------------------------------- | ---------------------------------------- |
| The build is in every halo-0 feed in its tick | With the commit dropped, a feed shows it |

Whether a person may place a build is asked of the one rules question. See
[Who may do it](verbs.md#who-may-do-it). A zone's start state is already placed by an operation, PLACE, from a
row, and it's gated. A build command can use it. See [scene placement rows](innovations_authority.md#scene-placement-rows).

## The Like

> Decided, not yet built. No authority on `main` keeps a Like, and no command number is reserved for it. The
> client counts Likes for itself, as a preview.

A person gives a Like to a build, a space, or the party. It's give-only and positive-only: there's never a
dislike, it isn't currency, and it's never spent or traded. Likes accumulate as the product's state over the
content face, not as core state. Giving one rides a `command`, so it adds no primitive. Likes are the demand
signal: a creation climbs the ladder of [sustainability](sustainability.md) only as far as its Likes carry it.
The [live feed](social.md#the-live-feed) and the [density map](social.md#the-density-map) show where the Likes
are landing.

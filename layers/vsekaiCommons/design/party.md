# Party

This page covers the party as an event: what it is for, how it moves, what it features, and two proposals that
aren't decided. Read [build and party](build_and_party.md) first, for the build loop and the party's schedule in
the core. This is the product on top of the core, not a rule that the core imposes.

## The party as an event

> Decided, not yet built. No authority on `main` announces a party. The client draws one from the seed, as a
> preview of its own.

The party turns being together into an event. It's the moving crowd that breaks any fixed split of the world
into islands: one island must hold a dense crowd and then hand it on. Without the party, capacity is an
abstraction. With it, the design has something to fail against.

- There's one party at a time, and everyone can reach it. It's in the default overlay, which everyone holds, so a
  person in a headset or at a desk can get there. See [overlays](overlays.md#the-directory-and-islands). Going to a friend and the live feed point the way. See
  [moving](moving.md#going-to-a-friend) and [social](social.md#the-live-feed).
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

## What the party features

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

"Owner" and "creator" in these rules mean the circle. A circle has one owner and a work has one circle, so the
limit of one slot in a period counts the circle, and one group can't fill the slots under several names. The
tier is the circle's too. The numbers stay provisional. See
[Creators: the circle and the creator name](identity.md#creators-the-circle-and-the-creator-name).

| Gate                                                              | Planted control, which must fail                    |
| ----------------------------------------------------------------- | --------------------------------------------------- |
| One seed over the same rows features the same builds              | A draw that reads a clock or an unordered container |
| Every period features at least one build never featured before    | With the reserved slot removed, a period has none   |
| No owner holds two slots, and no build returns inside its sit-out | With either rule removed, the leader repeats        |
| Every tier with eligible work is featured within its bound        | With one scale for all, the lowest tier waits       |

## A proposal: the party moves toward building

> Proposed, not decided. This rule isn't in the product's earlier design, and it changes the schedule above.

At each jump, the next point is chosen among the builds that were committed since the last jump. The party
moves toward the chosen build, by at most `max_jump_m`, and makes the seeded jump if nobody built. The choice
is a function of the committed rows and the seed only, so a replay still agrees. Under this rule a build does
tune where the crowd goes, which the seeded schedule was meant to prevent. Its gate would be that the party's
next point is where building happened, with the control that the point is the seed's when building is ignored.

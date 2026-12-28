# Party

This page covers the party as an event: what it is for, how a person joins it, and how it picks its place. Read
[build and party](build_and_party.md) first, for the build loop and the load test's schedule in the core. This is the product on top of the core, not a rule that the core imposes.

## The party as an event

> Decided, not yet built. No authority on `main` announces a party. The client draws one from the seed, as a
> preview of its own.

The party turns being together into an event. It's the moving crowd that breaks any fixed split of the world
into islands: one island must hold a dense crowd and then hand it on. Without the party, capacity is an
abstraction. With it, the design has something to fail against.

- There's one party at a time, and everyone can reach it. It's in the default overlay, which everyone holds, so a
  person in a headset or at a desk can get there. See [overlays](overlays.md#the-directory-and-islands). Going to a friend and the live feed point the way. See
  [moving](moving.md#going-to-a-friend) and [social](social.md#the-live-feed).
- It goes where people have been lately. See [where the party goes](#where-the-party-goes).
- Joining is a choice. Everyone gets an invitation that says where the party is and how many people are there, and
  whoever accepts is taken to it in one jump. Nobody is moved who didn't ask.
- When the party moves on, the place it was at stays as it is, and so do the people in it.
- A load test uses a seeded schedule in its place, so that bots find the party without anybody building. Every
  `every_ticks` (1920 ticks, which is 60 seconds), a point jumps `max_jump_m` from the last. That minute is a setting for
  bots, not how often a person's party moves. See [the party](build_and_party.md#the-party).
- It's announced as a command, not as a new message. The party's position, its radius, and the tick of its next
  move ride a `command`, as the heartbeat does. The command's number isn't reserved yet. See
  [Commands to come](commands.md#commands-to-come).
- The crowd migrates with it. When the crowd takes an island past its budget,
  [the migration path](world.md#the-migration-path) hands the island to another node. So the hot island changes
  through the session, and one core doesn't carry the crowd for all of it.
- The product decides what the party is: a concert, a premiere, or a build jam. Smaller parties for one overlay
  may also appear.
- It's a result of the build loop: the people who come to a build bring the party there. See
  [sustainability](sustainability.md).

## Where the party goes

> Decided. The rule is written for the authority and for the client, and both agree with one file of cases,
> [`featured_vectors.json`](featured_vectors.json). Nothing runs it yet: no authority records who comes to a build, and
> the party that is announced is the load test's point. Every number here is provisional, and none is in `core.json`.

The party goes to the build where people have been lately. How much a build has been used lately is its heat:

- A visit is a person who comes to a build and stays a little. A use is a person who takes a copy of it, builds on it, or
  carries it elsewhere. A use counts as 3 visits.
- Each person counts once for a build, by the visit or the use that is worth most now. Coming back again and again adds
  nothing.
- What a person did is worth half after an hour, a quarter after two, and so on. So an old success fades by itself.
- The circle that made the build isn't counted. Nor is anybody who came by the party's invitation: the party would hold
  itself in place.

The place is reviewed once a minute:

1. The party stays at least 15 minutes.
2. After that it moves when another build has more heat than the one it's at.
3. Every fourth move goes to new work: a build of the last day that never had the party, drawn by the seed, whether or
   not anybody has been there. New work has to be seen before people can come to it.
4. A build that had the party waits 4 hours, and one circle never has it twice in a row.
5. When nobody has been anywhere, the party is at the seeded point.

The choice is a function of the committed rows and the seed, in integers, and equal heat goes to the lower key. So a
replay picks the same places.

Heat is never shown, and neither is a ranking, a total, or who came. A number that people can see is a number they work
for. What a maker sees is people in the place they made.

People can still try to draw the party with accounts that nobody is behind. Counting each person once makes that cost one
account for each visit, and doesn't prevent it. What an account costs is on [identity](identity.md).

| Gate                                                                      | Planted control, which must fail                         |
| ------------------------------------------------------------------------- | -------------------------------------------------------- |
| The authority's function and the client's pick the place that the cases say | Each of the rules below, taken away                    |
| A crowd that the party brought doesn't keep it                            | Invited visitors count                                   |
| A circle can't bring the party to its own build                           | The maker's circle counts                                |
| One person coming back all day is one person                              | One person counts many times                             |
| A build that was busy yesterday gives way to one that is busy now         | Nothing fades                                            |
| The party stays 15 minutes, and doesn't return for 4 hours                | No shortest stay; no wait                                |
| One circle doesn't have the party twice in a row                          | A circle may follow itself                               |
| New work gets every fourth move                                           | No move for new work                                     |

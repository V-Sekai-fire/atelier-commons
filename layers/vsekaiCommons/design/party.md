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

> Decided. The rule is written three times, for the authority, for the client and as the reference, and all three agree
> with one file of cases, [`featured_vectors.json`](featured_vectors.json). Nothing runs it yet: no authority records who
> stays at a build, and the party that is announced is the load test's point. Every number is a first guess. The numbers
> stand in one table at the head of that file.

The party goes where people have been lately. There are no cut-offs: nothing is forbidden, and nothing is certain. Each
build has a score, and the party is drawn by lot, with better chances for a higher score.

| What moves the score                               | How                                                                                                 |
| -------------------------------------------------- | --------------------------------------------------------------------------------------------------- |
| People spend time at the build, or use it          | Raises it. A longer stay adds more, and each further minute adds less. Standing idle adds little     |
| Time passes                                        | A stay is worth half after an hour, a quarter after two, and so on                                   |
| The same person comes again                        | Each return adds half of what the one before added                                                  |
| The maker's own circle, or people the party brought | Add an eighth of what others add                                                                    |
| Few people have ever been there                    | Raises it, less with every person who comes, and less as the build ages                              |
| The party has been there, or with that circle      | Lowers it, more the longer it stayed. This wears off, by half in four hours                          |

Once a minute there's one draw for whether the party moves, and one for where:

- The chance to move grows with how much better the best other build looks. Right after the party has arrived it's small,
  so that people can get there.
- Where it goes is drawn among all the other builds by their scores. With no activity at all, new and little-known builds
  have the best chances.
- With no build in the world, the party is at the seeded point.

So a lively place keeps the party for a while, a dull one loses it soon, and no place keeps it for good. The draw takes the
seed and the committed rows, in integers, so a replay picks the same places.

Heat is never shown, and neither is a ranking, a total, or who came. The party isn't promised to anybody as a prize. What a
maker sees is people in the place they made.

One made-up day after another was played with 24 builds and 40 people. On average the party stopped for 17 minutes. The
three builds that people liked best had it for 22% of the day, where equal shares would be 13%, and 9 of 10 new builds had it
within the day. One person who came back all day raised a build's share from 4% to 9%. With every return counted in full, that
would have been 36%.

| Gate                                                              | Planted control, which must fail                                        |
| ----------------------------------------------------------------- | ----------------------------------------------------------------------- |
| The authority's function and the client's give the cases' hostings | Each of nine parts of the rule, taken away                              |
| Over made-up days the party moves on, and nobody keeps it         | The best score always wins; no small chance after arriving              |
| Coming back all day gains little                                  | Every return counts in full                                             |

### What this rests on

- **Showing what others chose makes success more unequal and harder to predict.** That was measured with 14,341 people in a
  music market ([Salganik, Dodds and Watts 2006](https://doi.org/10.1126/science.1121066)). So no heat and no ranking is shown.
  The party itself is a visible sign, which is why the people it brings add little.
- **An early push that is given at random lasts, and a bigger push adds little more**
  ([van de Rijt and others 2014](https://doi.org/10.1073/pnas.1316836111)). So new work gets better chances, and not a fixed
  share.
- **Attention to something new fades on a time scale of its own**
  ([Wu and Huberman 2007](https://doi.org/10.1073/pnas.0704916104)). So stays fade. That study is of news stories. It doesn't
  give the hour used here, which is a guess.
- **Rewards that are expected for doing a task weaken the interest in it, and praise doesn't**, over 128 experiments
  ([Deci, Koestner and Ryan 1999](https://doi.org/10.1037/0033-2909.125.6.627)). So the party isn't offered as a prize.

### What it can't do

- People can still try to draw the party with accounts that nobody is behind. Each one counts as a person. What an account
  costs is on [identity](identity.md).
- In a world of thousands of builds, the many that nobody visits would together win most draws. The numbers were tried with
  24 builds, and have to be set again with real people.

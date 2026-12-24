# Distance

This page covers what the contract owes two people who are an ocean apart from each other and from the
authority: the delay of each route, what a person tolerates, what each participant experiences at the
contract's present numbers, what must change, and how it's checked. Read [tick](tick.md) first, then
[presence](presence.md) and [voice](voice.md).

> A decided requirement. Nothing is measured at distance: every measurement of this work so far was taken with
> the client, the authority, and the database on one desk. The route figures are other people's measurements,
> each cited. The budgets are arithmetic from those figures and from [`core.json`](core.json). The proposals are
> proposals, and none of them has changed `core.json`. Two things have been added since: the routes are
> simulated on one machine under the real network stack, and a provider's backbone between six cities was
> measured for half an hour. Both are in [Simulating the routes on a desk](#simulating-the-routes-on-a-desk).
> Neither is a person using the system across an ocean.

## The requirement

The system must work for two pairs of people: one in New York with one in Tokyo, and one in London with one in
Sydney. Presence comes first, and presence means that the experience isn't a barrier. So every promise these
pages make must hold, or say plainly how it degrades, when the participants are far from each other, and when
at least one of them is far from the authority.

Three rules follow. They're already in the pages, and distance is what tests them:

- A person's own head, hands, and body never wait on the network.
- What a person is told has happened is committed. Until then, it shows as pending.
- A far participant is slower to hear from, never wrong.

## The routes

A round trip is the time for a packet to go and come back. A one-way delay is taken as half of it. Each figure
is marked: M is a measurement someone published, C is a provider's claim or a service-level bound, A is
arithmetic on this page, and S is an assumption chosen for the budget.

| Figure                                                            | New York–Tokyo            | London–Sydney             | Kind | Source   |
| ----------------------------------------------------------------- | ------------------------- | ------------------------- | ---- | -------- |
| Great-circle distance                                             | 10,873 km                 | 16,989 km                 | M    | [1], [2] |
| Floor: that distance in fibre at 204,218 km/s (index 1.468)       | 53 ms one way, 106 ms round trip | 83 ms one way, 166 ms round trip | A | [3] |
| Public internet, city to city, latest run of 30 pings             | 174 ms                    | 268 ms                    | M    | [4], [5] |
| The same, best and worst run average in two weeks                 | 169 to 178 ms             | 256 to 309 ms             | M    | [4], [5] |
| The same, worst single ping                                       | 191 ms                    | Not given                 | M    | [4]      |
| The same, deviation inside one run, usual and worst               | 0.3 and 5.3 ms            | 0.1 and 3.4 ms            | M    | [4], [5] |
| One cloud provider's backbone, median of a month, region to region | 162 ms (from Virginia)    | 261 ms                    | M    | [6]      |
| Another cloud provider's regions                                  | 148 to 150 ms (from Virginia) | 265 to 266 ms         | M    | [7]      |
| A carrier's service-level bound                                   | 160 ms (Los Angeles–Tokyo only) | 405 ms (Australia–United Kingdom) | C | [8] |
| Measured round trip over the floor                                | 1.6 times                 | 1.6 times                 | A    |          |

- The measurements are between data centers. A person at home adds an access link at their own end. One
  regulator's figure for fixed lines, quoted second-hand, is about 13 ms of idle round trip [10]. One study of
  large wireless networks found a 90th percentile of about 20 ms and a 99th of about 250 ms on the wireless hop
  alone [11].
- No source gives a 95th or 99th percentile for either route. The "bad" figures below are the worst observed
  runs, not percentiles. That gap is one reason for [a real long-haul test](#a-real-long-haul-test).
- Loss on a carrier's backbone was measured at up to 0.03 percent across the Pacific, against a bound of 1
  percent [8], [9]. No source gave loss for a home link.
- Neither route can go below its floor. London–Sydney can't be under 166 ms for a round trip on any network,
  and today's routes are at 1.6 times the floor.

### The legs

The authority is in one place, so what matters is each participant's round trip to it. These are the legs the
budget uses, from the same public measurements [4], [5], [7], [12]. "Typical" is the latest run, and "bad" is
the worst run average in two weeks.

| Leg                       | Typical | Bad    | Used for                                  |
| ------------------------- | ------- | ------ | ----------------------------------------- |
| Inside one region         | 2 ms    | 2 ms   | A participant near the authority [7]      |
| New York–Los Angeles      | 67 ms   | 98 ms  | New York–Tokyo, authority midway          |
| Los Angeles–Tokyo         | 100 ms  | 147 ms | New York–Tokyo, authority midway          |
| New York–Frankfurt        | 86 ms   | 90 ms  | New York–Tokyo, authority far from both   |
| Frankfurt–Tokyo           | 237 ms  | 251 ms | New York–Tokyo, authority far from both   |
| London–Singapore          | 163 ms  | 173 ms | London–Sydney, authority midway           |
| Singapore–Sydney          | 92 ms   | 92 ms  | London–Sydney, authority midway           |
| New York–London           | 70 ms   | 78 ms  | London–Sydney, authority far from both    |
| New York–Sydney           | 205 ms  | 214 ms | London–Sydney, authority far from both    |
| Los Angeles–London        | 125 ms  | 132 ms | One home region for all four cities       |
| Los Angeles–Sydney        | 160 ms  | 160 ms | One home region for all four cities       |

The Los Angeles–Tokyo runs alternate between about 100 ms and about 147 ms, so its bad figure is a second route
and not noise. The bad figure for New York–Sydney is the highest single ping, because the page's highest run
average disagreed with it.

### The two conditions the budget uses

These are test profiles, chosen here (S). They aren't measurements of anyone's home.

| Condition | City-to-city round trip | Access, added to each participant's round trip | Jitter | Loss        |
| --------- | ----------------------- | ---------------------------------------------- | ------ | ----------- |
| Typical   | The typical leg         | 15 ms: a fixed line at about 13 ms [10], rounded up | 5 ms   | 0.1 percent |
| Bad       | The bad leg             | 50 ms: a fixed line at 30 ms [10] and a wireless hop at its 90th percentile, 20 ms [11] | 30 ms | 2 percent |

The jitter and loss of the bad condition are where a standard reference on snapshot interpolation starts to
design: 2 to 5 percent loss, and one or two frames of jitter [13]. A wireless hop's 99th percentile, 250 ms, is
worse than the bad condition, and one packet in a hundred can meet it.

### What moves a route's figure

- The submarine route. London–Sydney eastbound through Singapore is 163 ms and 92 ms, which is 255 ms.
  Westbound through Los Angeles it's 125 ms and 160 ms, which is 285 ms (A, from [5], [12]). The direct
  measurement, 268 ms, sits between them. A cable fault moves traffic from one to the other.
- A private backbone. On these two routes the cloud providers' own figures are within about 25 ms of the
  public internet's: 148 to 162 ms against 174 ms, with a different endpoint, and 261 to 266 ms against 268 ms
  (M, [4] to [7]). A backbone buys steadiness more than it buys milliseconds here.
- An edge near each participant that carries the traffic onto a private network. Two providers claim up to 49
  percent less latency to the first byte and up to 58 percent less jitter [14], and 35 percent less latency
  for web requests [15]. Both are claims (C), both are about web traffic, and neither is a round-trip figure
  for datagrams.
- Low-orbit satellite access. One measurement study found at least 30 to 40 ms for the hop through the
  satellite, and an uplink delay of 52 ms against 27 ms on the ground, changing every 15 seconds [16]. For these
  two routes it's a worse access link, not a shorter path.
- Nothing moves the floor.

## What a person can tolerate

| What                                             | Threshold                                                                                   | Kind of source                    | Source |
| ------------------------------ | ---------------------------------------------------------------------- | -------------------------- | ------------ |
| The head's own view                              | 20 ms or less from motion to light, and 1 to 20 ms as the target                             | Practitioners' talk and article   | [17], [18] |
| Your own body                                    | Motor performance suffers above 75 ms. The sense that the body is yours declines above 125 ms and fails above 300 ms | Peer-reviewed measurement | [19] |
| Your own action                                  | About 100 ms is the limit for a response that feels immediate                                | Practitioner's article            | [20]   |
| Conversation                                     | Under 150 ms from mouth to ear is transparent. About 225 ms is still satisfactory for a long inter-regional call. Don't exceed 400 ms | Standard (ITU-T G.114) | [21] |
| Two people doing one task by hand                | At 200 ms with jitter, a hard cooperative task degrades and an easy one doesn't              | Peer-reviewed measurement         | [22]   |
| Seeing other people in social VR                 | Five platforms measured 100 to 240 ms end to end, against a target of 150 ms. Walking and talking suffer only above 300 ms | Peer-reviewed measurement | [23] |
| Fast games                                       | 100 ms for a first-person view, 500 ms for a third-person avatar, 1000 ms for a view from above | Peer-reviewed review            | [24]   |
| Playing music in time                            | Under 25 ms                                                                                 | Peer-reviewed                     | [25]   |

- The head's view is the device's work. It reprojects the last drawn frame to the newest head pose before
  every refresh [26]. Nothing on the network is on that path, and nothing may be put on it.
- Playing in time is below the floor of both routes (53 and 83 ms one way). No design gives it to these two
  pairs of people, and the contract doesn't claim it.
- This page takes 300 ms as the pass line for seeing another person and 150 ms as the target, 400 ms as the
  pass line for voice and 225 ms as the target, 125 ms for a person's own body, and 100 ms for the first
  feedback of a person's own action.

## The hops

Every number in `core.json` is on one hop. Distance stretches only two of them.

| Hop                              | What crosses it                                             | What distance does to it                                   |
| -------------------------------- | ----------------------------------------------------------- | ---------------------------------------------------------- |
| Sensor to display, in the device | The head's view, the hands, the person's own body           | Nothing, as long as none of them waits on the next hop      |
| Client to authority              | Inputs and tracked poses up, motion and answers down, voice | The whole of the route's delay                             |
| Authority to database            | Span commits, action commits, the lease                     | Nothing, if the authority is beside its database           |
| Database region to region        | Replication, and a failover                                 | It decides where the authority can be                      |

The numbers of `tick.timeouts`, `tick.lease`, `tick.durability_window_ms`, and `tick.action_queue` are all on
the hop from the authority to the database. None of them is a wait between a client and the authority. A
`tick.timeouts.span_commit_ms` of 200 is about one long round trip, but no client's packet is inside it.

## The budget

The arithmetic uses these values, each by its key in [`core.json`](core.json):

- The tick period, `world.tick_budget_ms`: 31.25 ms.
- The interpolation buffer, `tick.interpolation_buffer_ticks`: 3 ticks, which is 93.75 ms.
- A client's sends, `tick.client_send_every_ticks`: every tick. A pose waits half a tick on average before it's
  sent, 15.6 ms.
- The turn delay of [the tick](tick.md#the-tick): an input takes effect on the next tick, up to 31.25 ms.
- A commit: about 13 ms, measured on a desk. See [Capacity and passing](tick.md#capacity-and-passing).
- A voice frame: 20 ms, with 6.5 ms of look-ahead in the codec, 26.5 ms together [27], [28]. A jitter buffer
  for voice: 40 ms in the typical condition and 80 ms in the bad one (S). One open implementation starts at
  80 ms and follows the 95th percentile of the delay it sees [29].

A is the person in New York or in London, and B is the person in Tokyo or in Sydney. `rt(A)` and `rt(B)` are
their round trips to the authority, access included, and `one_way` is half of a round trip.

| Experience                                       | Arithmetic                                                                 |
| ------------------------------------------------ | -------------------------------------------------------------------------- |
| (a) Seeing the other person move                 | `one_way(A) + one_way(B)` + 15.6 (send wait) + 31.25 (turn delay) + 93.75 (buffer) |
| (b) Hearing them, relayed by the island's authority | 26.5 (frame and look-ahead) + `one_way(A) + one_way(B)` + the jitter buffer |
| (c) Your own body, if the client waited for the authority | `rt` + 31.25 (turn delay). It must not wait: see below              |
| (d) A grab or a placement acknowledged, and (f) a Like, entering an overlay, each step of a sign-in | `rt` + 13 (commit) |
| (e) B takes an object from A's hand              | B's view of A is (a) old; B's take is acknowledged (d) later; A learns of it `one_way(B)` + 13 + `one_way(A)` after B acts |

### What each participant experiences

All figures are milliseconds. "Near A" puts the authority in A's city.

New York (A) and Tokyo (B):

| Authority              | Condition | `rt(A)` | `rt(B)` | (a) See | (b) Hear | (c) Own body, unpredicted, A and B | (d), (f) Acknowledged, A and B | (e) B's take: stale view + acknowledgment |
| ---------------------- | --------- | ------- | ------- | ------- | -------- | ---------------------------------- | ------------------------------ | ------------------------------------------ |
| Near A (New York)      | Typical   | 17      | 189     | 244     | 170      | 48 and 220                         | 30 and 202                     | 244 + 202 = 446                            |
| Midway (Los Angeles)   | Typical   | 82      | 115     | 239     | 165      | 113 and 146                        | 95 and 128                     | 239 + 128 = 367                            |
| Far from both (Frankfurt) | Typical | 101    | 252     | 317     | 243      | 132 and 283                        | 114 and 265                    | 317 + 265 = 582                            |
| Near A (New York)      | Bad       | 52      | 241     | 287     | 253      | 83 and 272                         | 65 and 254                     | 287 + 254 = 541                            |
| Midway (Los Angeles)   | Bad       | 148     | 197     | 313     | 279      | 179 and 228                        | 161 and 210                    | 313 + 210 = 523                            |
| Far from both (Frankfurt) | Bad    | 140     | 301     | 361     | 327      | 171 and 332                        | 153 and 314                    | 361 + 314 = 675                            |

London (A) and Sydney (B):

| Authority              | Condition | `rt(A)` | `rt(B)` | (a) See | (b) Hear | (c) Own body, unpredicted, A and B | (d), (f) Acknowledged, A and B | (e) B's take: stale view + acknowledgment |
| ---------------------- | --------- | ------- | ------- | ------- | -------- | ---------------------------------- | ------------------------------ | ------------------------------------------ |
| Near A (London)        | Typical   | 17      | 283     | 291     | 217      | 48 and 314                         | 30 and 296                     | 291 + 296 = 587                            |
| Midway (Singapore)     | Typical   | 178     | 107     | 283     | 209      | 209 and 138                        | 191 and 120                    | 283 + 120 = 403                            |
| Far from both (New York) | Typical | 85      | 220     | 293     | 219      | 116 and 251                        | 98 and 233                     | 293 + 233 = 526                            |
| Near A (London)        | Bad       | 52      | 359     | 346     | 312      | 83 and 390                         | 65 and 372                     | 346 + 372 = 718                            |
| Midway (Singapore)     | Bad       | 223     | 142     | 323     | 289      | 254 and 173                        | 236 and 155                    | 323 + 155 = 478                            |
| Far from both (New York) | Bad     | 128     | 264     | 337     | 303      | 159 and 295                        | 141 and 277                    | 337 + 277 = 614                            |

One row worked through, London and Sydney with the authority in London, typical: `rt(A)` is 2 + 15 = 17 and
`rt(B)` is 268 + 15 = 283, so the one-way delays are 8.5 and 141.5. Seeing is 8.5 + 141.5 + 15.6 + 31.25 +
93.75 = 291. Hearing is 26.5 + 150 + 40 = 217. B's acknowledgment is 283 + 13 = 296.

What the tables show:

- Where the authority stands barely changes what two people see and hear of each other, as long as it's on the
  path between them: 239 to 244 ms on one route, 283 to 291 ms on the other. The fixed part, 140.6 ms of send
  wait, turn delay, and buffer, is as large as an ocean. An authority off the path adds its detour to both.
- Where the authority stands decides who waits for their own actions. Near A, A waits 30 to 65 ms and B waits
  202 to 372 ms. Midway, both wait 95 to 236 ms. Nobody is at home, and nobody is at the far end.

### Whether each passes

| Experience                              | Line                              | New York–Tokyo, typical         | New York–Tokyo, bad            | London–Sydney, typical           | London–Sydney, bad             |
| --------------------------------------- | --------------------------------- | ------------------------------- | ------------------------------ | -------------------------------- | ------------------------------ |
| (a) Seeing another person               | 300 to pass, 150 as the target    | Passes on the path (239 to 244); fails off it (317). Misses the target | Passes near A (287); fails otherwise (313, 361) | Passes, with 7 to 17 ms to spare (283 to 293). Misses the target | Fails (323 to 346) |
| (b) Hearing                             | 400 to pass, 225 as the target    | Passes, and meets the target on the path (165, 170) | Passes; misses the target (253 to 327) | Passes, and meets the target (209 to 219) | Passes; misses the target (289 to 312) |
| (c) Your own head and hands             | Local                             | Passes: they're local           | Passes                         | Passes                           | Passes                         |
| (c) Your own body, when you walk        | 125                               | Fails for the far person if the client waits (146 to 283) | Fails (171 to 332) | Fails (138 to 314)       | Fails (159 to 390)             |
| (d) A grab or a placement               | 100 to feel immediate, 500 as pending | Not immediate for anyone far (114 to 265). Passes as pending | Passes as pending (153 to 314) | Passes as pending (120 to 296) | Passes as pending (141 to 372) |
| (e) Handing an object across            | 200                               | Fails as a catch (367 to 582)   | Fails (523 to 675)             | Fails (403 to 587)               | Fails (478 to 718)             |
| (f) A Like, an overlay, a sign-in step  | `tick.action_queue.age_max_ms`, 2000 | Passes as pending             | Passes                         | Passes                           | Passes                         |

### Seeing another person move

The other person is drawn where they were (a) ago: a quarter of a second on one route and three tenths on the
other. [What 32 costs](tick.md#what-32-costs) says a tenth of a second. That's the buffer alone, and it's the
whole delay only when everyone is in one room.

- At a walk of 1.4 m/s, a person 291 ms late is drawn 0.4 m behind where they are. At a run of 5 m/s, 1.5 m.
- A wave, a nod, and a turn of the head read correctly at these delays, each a little late. That's what the
  300 ms line protects.
- The bad condition has 30 ms of jitter. A buffer of three ticks covers one lost packet and 31.25 ms of
  lateness, so it's at its edge, and a wireless hop's 99th percentile empties it. See
  [the buffer](#proposal-1-the-interpolation-buffer-follows-the-measured-jitter).

### Hearing

Voice passes its line everywhere, because it doesn't wait for a tick, a buffer of poses, or a commit. It misses
150 ms on every placement of both routes, and London–Sydney can't meet it on any network: its floor is 83 ms
one way before a frame is even encoded.

- Voice arrives before the picture: 170 ms against 244 ms, and 217 ms against 291 ms. A person hears a word
  about 74 ms before they see the mouth or the hand that goes with it. Nothing in the contract says whether the
  two should be aligned.
- When the authority is off the path, voice relayed through it pays the detour: 243 ms through Frankfurt
  against 165 to 170 ms on the path. See [voice by the nearest path](#proposal-5-voice-takes-the-shortest-path).

### Your own hand and body

Your head and hands are drawn from the device's own tracking, in the frame they're read. The client does this
today: its page says that your own head, hands, and carried cube are drawn where they are, with no delay. The
contract says it for the head and hands. See [The rate](tick.md#the-rate).

The contract doesn't say it for your body when you walk. `MOVE` carries a direction, and the authority
integrates it. See [moving](moving.md#the-authority-moves-you). If the client draws your own position only
from the authority's answer, the far person's view lags their own thumb by 220 to 390 ms, and in a headset the
world slides after they've stopped. That fails the 125 ms line everywhere but beside the authority. So the
client must move you at once, by the same rule the authority uses, and correct itself when the authority
answers. See [dead reckoning](#dead-reckoning).

### Grabbing and placing

A grab is an action: it's acknowledged after its commit, `rt` + 13 ms after the hand closes. For the far
person that's 202 to 372 ms. It's under the 500 ms that an avatar's action tolerates, and over the 100 ms that
feels immediate.

- What the person must see at once, in the frame the hand closes: the object marked as pending, in their hand.
  Not nothing, and not a committed grab.
- What the person must not be told: that they hold it. Another person may have taken it first. The authority's
  answer settles it, and a refusal puts the object back where the authority has it.
- Today's client sends GRAB until the authority commits it and pushes poses only after that. On one desk the
  wait is a frame or two. At distance it's a third of a second in which the object doesn't follow the hand.
- Whether a pending object follows the hand before its commit is an open choice. See
  [the held object](#proposal-3-a-held-object-is-drawn-in-the-hand-that-holds-it).

### Handing an object across the ocean

It doesn't work as a catch, on either route, in any placement: the receiver reaches for a hand that was
somewhere else a quarter of a second ago, and learns a third of a second later whether they got the object.
The total is 367 to 718 ms against a line of 200 ms.

It works as a deliberate exchange: A holds the object still, B takes it, and both see the result as pending
until it commits. A thrown object is drawn (a) late to the receiver, 1.2 to 1.7 m behind at 5 m/s, and a take
in flight is decided by where the authority has it, not by where the receiver sees it. No proposal here makes
a catch work. The pages should say so: see [the list for `core.json`](#what-would-touch-the-core-numbers).

### A Like, entering an overlay, and signing in

Each is one action, or a few in a row, and each shows as pending for `rt` + 13 ms: at most 372 ms. A sign-in
and a first connection take several round trips before the first action: the certificate hash, the transport's
handshake, and the session. At 359 ms a round trip, five of them are 1.8 seconds. That's fine if the client
shows progress and fails if it shows nothing.

### A failover and a database stall

Distance adds one round trip to each of these, and changes none of the rules.

| Event                                         | What the contract says                                                                    | What distance adds for the far person                                   |
| --------------------------------------------- | ----------------------------------------------------------------------------------------- | ----------------------------------------------------------------------- |
| A stall inside `tick.durability_window_ms` (250) | Nothing changes                                                                        | Nothing                                                                 |
| A longer stall                                | Time slows to a stop, and actions queue for up to `tick.action_queue.age_max_ms` (2000)    | The stop is seen a one-way delay late, and "busy" up to 2000 + 359 ms after the action |
| The authority's role is lost                  | The holder goes quiet after `tick.lease.term_ms` less `tick.lease.margin_ms` (2250). A claimant waits a whole term (3000), then reads the rows, each read under `tick.timeouts.restore_read_ms` (5000) | A new session: about three round trips, up to 1.1 seconds, on top of three seconds |
| Motion lost in that failover                  | At most `tick.durability_window_ticks` (8 ticks, 250 ms)                                   | Nothing: the loss is counted in the island's ticks                      |
| The database fails over to its other region   | A stall of a few seconds, by the database's own documentation                              | Every authority must move with it. See [the database's regions](#the-databases-regions) |

## Dead reckoning

The tree already has one dead reckoning, specified once and ported to match it bit for bit. Distance needs it
in one more place, the client, and needs nothing new.

### What it is

- The model. A body's position at a later step is its position at a sample plus the sum of its velocity over
  the steps between. The velocity between two samples is a cubic through them whose end slopes are
  modified-Akima tangents of the velocity's last changes, the method the engine calls Makima. The displacement
  over `lag` steps is the closed-form sum of that cubic at each step, and it's capped at full scale times
  `lag`.
- The inputs. Four velocity codes for each axis: at two steps before the sample, one step before, the sample,
  and the step predicted. When no later sample is in hand, the last code stands in for it, and the kernel
  extrapolates.
- The arithmetic. Integers only: 128-bit products, a fixed scale of 65,536 for the tangents, truncating
  division inside, and one rounding at the end, half away from zero. There's no floating point, so every end
  computes the same micrometer.
- The unit. A step is the physics substep of 1/64 second, the unit of the packet's velocity
  (`packet.v_max_um_per_tick`: 500,000 µm a substep at code 32,767). An island tick is two steps
  (`world.physics_substeps_per_tick`), so a client that predicts one tick ahead uses a `lag` of 2.
- What the wire carries for it. Nothing new. The entity packet already has the position in micrometers, three
  velocity codes, and three rotation codes, and a prop's payload has its angular velocity. A held cube's
  packet carries its hand's velocity codes, so a viewer can dead-reckon it.
- The specification is `EntityPacket/Predict.lean` of `V-Sekai-fire/contract-entity-packet` (MIT license). It
  emits 512 vectors, which are in the tree at `fdbserver/netphys/tools/predict_golden.csv`. Rotation has its
  own specification there, `PredictRot.lean`. No port of the rotation is in this tree.

### Where it runs, and where it doesn't

| Place                                   | What it does                                                                                              | File                                              |
| --------------------------------------- | --------------------------------------------------------------------------------------------------------- | ------------------------------------------------- |
| The shared kernel                       | The integer predictor, as one C header that the guest, the authority, and the gates include               | `fdbserver/netphys/netphys_motion_sample.h`       |
| The physics guest                       | Dead-reckons a holder's hand between that holder's pushes, for at most 64 steps, which is one second      | `fdbserver/netphys/netphys_hand_track.h`          |
| The authority                           | Takes a push as the hand's sample of its tick, and writes each frame's velocity codes from the motion      | `fdbserver/netphys/NetphysHold.h`, `NetphysSnapshot.h` |
| The gate                                | Every vector equals the specification's; a planted floor division in the last step must miss some          | `fdbserver/netphys/tools/predict_differential.cpp` |
| The earlier web page of the cube sandbox | Drew other participants with it, and pushed a hand only when the model would miss                          | Outside this tree                                 |
| The client                              | Doesn't run it. Poses are drawn as received, through a buffer of 125 ms on a straight line                 | `client/cube_sandbox/cube_feed.gd`                |

So the far end of every route, the client, is the one place without it.

### Its error

The specification states no error bound, and no proof of one is in the tree. This is arithmetic (A):

- Against a body whose acceleration the samples didn't show, the error after a time `t` is at most
  `a × t² / 2`, for the largest unseen acceleration `a`. This is the term that matters.
- The velocity code rounds to half of 15.26 µm a step, so rounding adds at most 0.49 mm for each second
  predicted. It doesn't matter here.
- The cap bounds a bad sample: no prediction moves a body faster than full scale, 32 m/s.

The accelerations are assumptions (S): 3 m/s² for a person who starts to walk, and 10 m/s² for a hand.

| Time since the last sample                                   | A walk, 3 m/s² | A hand, 10 m/s² |
| ------------------------------------------------------------ | -------------- | --------------- |
| One tick, 31.25 ms                                           | 1.5 mm         | 4.9 mm          |
| Halo 1's interval, `vis.halo1_every_ticks` (2 ticks, 62.5 ms) | 5.9 mm         | 20 mm           |
| The buffer, 93.75 ms                                         | 13 mm          | 44 mm           |
| New York–Tokyo one way, 94.5 ms                              | 13 mm          | 45 mm           |
| London–Sydney one way, 141.5 ms                              | 30 mm          | 100 mm          |
| London–Sydney one way, bad, 179.5 ms                         | 48 mm          | 161 mm          |
| Halo 2's interval, 8 ticks, 250 ms                           | 94 mm          | 313 mm          |
| Halo 3's interval, 32 ticks, 1 second                        | 1.5 m          | 5 m             |

- Between two samples, with the later one in hand, the error is the cubic's fit, not this table.
- Drawing another person's hand ahead by a whole ocean, to cancel the delay, would put it 45 to 161 mm wrong
  whenever the hand changes speed. That's worse than drawing it late. So other people are drawn behind, through
  the buffer, and dead reckoning fills only the gaps.
- The outer halos are where it earns its place at any distance. Halo 2 is beyond 200 m, where 94 mm is 0.03
  degrees to the viewer, and halo 3 is beyond 800 m, where 1.5 m is 0.1 degrees.

### How it works with the interpolation buffer

The two are one curve, used on either side of the newest sample.

1. When a later sample is in hand, the client interpolates. The drawn point is behind the newest sample by the
   buffer, and it lies on the kernel's curve between the two samples around it. Today's client uses a straight
   line there.
2. When the buffer runs dry, because a packet is late or lost, the client dead-reckons. It goes on from the
   last sample along the same curve, with the last velocity code standing in for the missing one.
3. It stops at a horizon. The guest's is 64 steps, one second, after which the hand stands still. The client
   takes the same horizon.
4. When the late sample arrives, the difference between where the client drew the body and where the sample
   puts it is the correction. The client spreads it over the next buffer length and doesn't jump. A correction
   larger than the cap could explain is a new position, and it's taken at once.

Dead reckoning covers delay and loss between samples. It never covers an authority that has stopped. The
heartbeat's time scale says when time has slowed or stopped, and the client then stops too. Hiding a recovery
by dead reckoning was replaced by the rule that time stops at the bound, and that rule stands. See
[A database stall](tick.md#a-database-stall) and the plan's [follow-up](CORE.md#follow-up).

### Your own body and what you hold

For yourself, the client isn't guessing: it knows its own inputs.

- The client keeps what the guest keeps for a hand: the last position the authority confirmed, and the
  velocity codes of each step since. It draws you at that position plus the kernel's displacement over those
  steps. With a `lag` of one step, the kernel's displacement is exactly the code's, so replaying your own steps
  is exact.
- The authority's echo is a sample of you at an island tick. Reconciling is: find the step that the echo is
  for, replace the confirmed position, and replay the steps after it. If the authority moved you as you asked,
  nothing changes on screen. If it clamped you, at a wall or at full speed, the difference is the correction of
  step 4 above.
- A held object is welded to the hand by the guest, so the holder's client draws it in the hand, and the echo
  is reconciled the same way. For the holder, the echo is never drawn over the hand: it's `rt` old.
- This needs the echo's tick. A held cube's packets carry tick 0 today, so no client can reconcile yet. That's
  a known defect of [the plan](CORE.md#the-plan), and it blocks this.

## Proposals

Each is a proposal with its open choice. None is applied.

### Proposal 1: the interpolation buffer follows the measured jitter

Today `tick.interpolation_buffer_ticks` is a fixed 3. The proposal: it becomes the floor, and a client's
buffer is the floor or one tick plus a high percentile of the lateness it measures, whichever is larger, up to
a stated ceiling. The client grows it at once and shrinks it slowly. Two open networking libraries do this
from the standard deviation of arrival times and from the 97th percentile of jitter [30], [31].

- Open: which percentile (proposed: the 97th, over the last 10 seconds), and the ceiling (proposed: 8 ticks,
  250 ms, past which the client says the link is poor).
- Cost: a larger buffer is more of (a). At the bad condition, 30 ms of jitter makes the buffer 4 ticks, and
  London–Sydney goes from 346 to 377 ms.

### Proposal 2: the client runs the dead reckoning that the tree already has

Port the kernel of `netphys_motion_sample.h` into the client, bit for bit, and use it as
[above](#how-it-works-with-the-interpolation-buffer). No new scheme.

- Open: whether the client's port is script or a native extension. Either must give every vector.
- Open: the correction's length (proposed: one buffer length).

### Proposal 3: a held object is drawn in the hand that holds it

The holder's client draws the object in its hand and reconciles on the authority's echo.

- Open: whether the object follows the hand from the moment the hand closes, shown as pending, or only from
  the commit. Following at once feels right and must be undone on a refusal. Waiting is honest and feels
  broken at a third of a second. Proposed: it follows at once, drawn as pending, and nobody else sees it move
  until the commit.
- Not proposed: any acknowledgment before the commit. The authority's answer is unchanged.

### Proposal 4: your own body is moved at once and reconciled

The client applies its own `MOVE` by the authority's rule and reconciles as
[above](#your-own-body-and-what-you-hold). The contract says so beside the rule that the head and hands are
never delayed.

- Open: the tolerance under which a difference is ignored (proposed: the dead reckoning's rounding, a few
  micrometers, so that agreement is exact or it's a correction).

### Proposal 5: voice takes the shortest path

Voice is decided as an actor on the role that owns the datagram sessions. Where that role is the island's
authority and the authority is off the path between two people, voice pays the detour: 243 ms against 165 to
170 ms from New York to Tokyo.

- Proposed: the speech actor runs on the edge role nearest each speaker, and edges forward to each other. Who
  hears whom is still decided from halo 0, which the edge reads from the island.
- Open: whether an edge exists apart from the authority at all. With one home region there's one edge, and
  this proposal changes nothing until there are more.
- Open: whether sight and sound are aligned. Voice leads the picture by about 74 ms.

### Proposal 6: every timeout names its hop

No number changes. Each of `tick.timeouts`, `tick.lease`, and `tick.action_queue` says that it's measured at
the authority, on the hop to the database. Two numbers are added, because nothing states them:

- The largest round trip between an authority and its database that the timeouts allow. A span commit is
  three round trips: a read version, the lease and sequence reads, and the commit. Under
  `tick.timeouts.span_commit_ms` (200) with the 13 ms a commit costs on a desk, and half the timeout kept for
  the tail, that's a round trip of about 30 ms. Open: the number, after it's measured.
- How long a client waits before it sends a request again. The simulator's participant waits 0.5 seconds, a
  constant. At 372 ms that's close, and in a stall it's exceeded. A request carries its identity, so a second
  send is harmless, but the wait should follow the measured round trip. Proposed: the transport's smoothed
  round trip plus `tick.action_queue.age_max_ms`.

### Proposal 7: clock and stamps

A far client must place what it receives on the island's clock, and place what it sends on it too.

- Every motion datagram carries its tick as a step count. This is already decided and not built. See
  [Fields to come](entity_packet.md#fields-to-come).
- Proposed: the heartbeat also carries the newest client tick the authority has integrated for that session.
  With it, a client knows how many of its own steps are unanswered, which is the `lag` its reconciliation
  replays, and it knows its round trip in ticks without a clock comparison.
- Proposed: a client times its sends so that an input arrives just before the tick it's for. It leads the
  island's clock by its one-way delay and a margin. Open: the margin (proposed: the same percentile of jitter
  as the buffer's).
- No clock is compared across machines. The island's tick and the client's own tick are counts.

### Proposal 8: a stated outer bound

The contract names the largest round trip between a client and an authority at which it still promises
presence. Beyond it, the client says the link is too far for presence, and the person can still watch.
Proposed: 400 ms, the round trip of the bad London–Sydney condition with room. A carrier's bound for that
route is 405 ms [8].

## Where the authority runs

Two pulls work against each other, and the contract has to say which wins.

- An island's authority should be near its participants, because every one of their actions waits a round trip
  to it.
- An island's authority must be beside its database, because every commit is three round trips to it, and
  `tick.timeouts.span_commit_ms` (200) and `tick.durability_window_ms` (250) leave room for a round trip of
  about 30 ms. An authority in Tokyo with its database in Virginia would spend 3 × 150 ms on each span commit.
  Every span would time out, and the island would stop at the bound.

The second pull wins. An authority runs where the database's active region is. The floor analysis in
`guests/microcKernel/CORE_FLOOR.md` reached the same place from the tick's side: the authoritative tick is one
region, and everything farther is dead-reckoned.

So the choices are about the database's region, and about what the far person gets instead of a near
authority:

| Choice                                  | What it gives                                                                                 | What it costs                                                                 |
| --------------------------------------- | --------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------- |
| One fixed home region                   | The simplest thing that works. Of the legs measured, the west coast of North America is at most 160 ms from each of the four cities: 67, 100, 125, and 160 | Nobody anywhere is at home. Everyone's actions are pending for 95 to 188 ms   |
| A home region that follows the crowd    | The most people near the authority at each hour                                                | A failover of the database's region each time, which is a stall of seconds for everyone. FoundationDB has two regions, not one for each continent |
| An authority for each island, placed by lease migration | The contract already moves an island by its lease. See [Restoring or moving an island](tick.md#restoring-or-moving-an-island) | It moves an island between authorities in one region. It can't move it away from the database |
| A database for each region              | An island's authority near its people                                                          | More than one database is more than one world. It ends "nothing is localized". Not proposed |

The party is the worst case for distance, as it is for load. It's one place that the whole world converges
on, so it's one island, with one authority, in one region, and half the world is far from it whatever is
chosen. So the budget that must pass at the party is the far person's: the bad London–Sydney row. An
arrangement that works only when participants are near the authority doesn't work at the party.

## The database's regions

What this fork's FoundationDB 8.0 supports is in its own documentation. The files are in the upstream tree at
the release the fork pins, not in this repository.

- One region is the default: every role in one place. A commit then typically takes 1.5 to 2.5 ms, and under
  3 ms on average at moderate load (`documentation/sphinx/source/performance.rst`). On a desk it measured 12 to
  14 ms.
- A region configuration has at most two regions, and one of them is active: it holds the transaction system.
  A commit is made durable in the active region and in a nearby satellite's logs, and copied to the other
  region afterwards, so a commit doesn't pay the long link
  (`documentation/sphinx/source/configuration.rst`, "Configuring regions"). `design/feature-status.md` lists
  this as supported in production.
- The other region is slower to write from. The same page says that a read version asked for in the other
  region still needs the active one, that write latencies are asymmetric, and that clients should be routed to
  the active region.
- When the active region fails, clients see a latency spike of a few seconds, by that page. A few seconds is
  longer than `tick.lease.term_ms` less `tick.lease.margin_ms` (2250), so every island goes quiet, and every
  authority must start again in the other region.
- The mode that spreads a quorum over three data centers ties commit latency to the latency between them, and
  can't be combined with regions (`configuration.rst`, "three_datacenter mode").

What it means here: two regions buy survival of a region's loss, not nearness. All authorities run in the
active region. The second region, if there is one, is where they run after a failover, and where the far half
of the world becomes the near half for as long as it lasts.

## What would touch the core numbers

Nothing here has changed the file. These are the changes the proposals would make, for a decision:

| Proposal | Key                                              | Change                                                                             |
| -------- | ------------------------------------------------ | ---------------------------------------------------------------------------------- |
| 1        | `tick.interpolation_buffer_ticks`                | Becomes the floor. Its comment says so                                              |
| 1        | `tick.interpolation_buffer_max_ticks` (new)      | The ceiling. Proposed: 8                                                            |
| 1        | `tick.interpolation_jitter_percentile` (new)     | Proposed: 97                                                                        |
| 2        | `tick.dead_reckoning_horizon_steps` (new)        | 64, the value that `netphys_hand_track.h` holds as a constant today                 |
| 4        | `tick` comment                                   | A person's own body is moved at once and reconciled, as the head and hands are      |
| 6        | `tick.timeouts`, `tick.lease`, `tick.action_queue` comments | Each says it's measured at the authority, on the hop to the database     |
| 6        | `tick.authority_database_round_trip_max_ms` (new) | Proposed: 30, to be measured                                                       |
| 6        | `tick.client_resend_floor_ms` (new)              | The wait before a request is sent again, added to the measured round trip           |
| 8        | `distance.round_trip_max_ms` (new)               | Proposed: 400                                                                       |
| 8        | `distance` (new block)                           | The pass lines this page uses: 300 and 150 for sight, 400 and 225 for voice, 125 for a person's own body, 100 for first feedback |

These touch the pages and not the file:

- [tick](tick.md#what-32-costs): "about a tenth of a second late" is true in one room. At distance it's (a).
- `sculpt.confirm` is "same-tick". That's the authority's tick. The person who built sees it `rt` + 13 ms
  later.
- A catch across an ocean isn't promised.
- The step count in each motion datagram, and the client tick in the heartbeat, are wire fields. They belong
  to the task `interfaces` and to [the entity packet](entity_packet.md#fields-to-come).

## How it's checked

"Works at distance" is the task `distance` of [the plan](CORE.md#the-plan) and a level of
[the gate](gate.md#at-distance). The simulated routes of the second part are built, and checked against their
own profiles. No check of what the system does at distance has run.

### In the simulator

The relay's suite is `gates/scripts/island_relay_sim.sh`, with the workload
`fdbserver/workloads/island_relay.cpp`. They're on the branch of the task `authority_on_role` and not on
`main` yet. What they inject today:

- Loss, by the workload's option `loss`: a share of the datagrams that reach a participant are dropped as they
  arrive. Nothing is dropped on the way up.
- A late commit, by the option `commit_delay_seconds`. That's the hop from the authority to the database.
- No delay between a participant and the authority. The simulator's datagram socket delivers each datagram
  after a uniform 0 to 2 ms and drops five in a million (`UDPSimSocket::send` in `fdbrpc/sim2.cpp`). No knob
  governs that. The knobs `MIN_NETWORK_LATENCY`, `FAST_NETWORK_LATENCY`, `SLOW_NETWORK_LATENCY`, and
  `MAX_CLOGGING_LATENCY` shape the connections between the cluster's own processes. Raising them would stretch
  the hop to the database, which is the wrong hop.

So the delay is a harness delay, in the workload, for each participant:

- Three options beside `loss`, each for one participant: `one_way_delay_seconds`, `jitter_seconds`, and `loss`
  made to apply in both directions.
- A datagram going up is held for the delay, plus a jitter drawn from the simulator's seeded random source,
  between the transport's `fz_quic_prepare` and the socket's `sendTo`. A datagram coming down is held the same
  way between `receiveFrom` and the transport. The delay is under the transport, so its own timers see it.
- The workload's own waits are checked against the round trip: 3 seconds to connect, 3 seconds of silence, and
  0.5 seconds before a request is sent again.
- For the hop to the database, the existing `commit_delay_seconds`, set to three round trips of a region
  apart.

The level is the relay's eight situations, each run again with participant A near (8.5 ms one way, typical)
and participant B far, in four profiles:

| Profile                 | B's one-way delay | Jitter | Loss        |
| ----------------------- | ----------------- | ------ | ----------- |
| New York–Tokyo, typical | 94.5 ms           | 5 ms   | 0.1 percent |
| New York–Tokyo, bad     | 120.5 ms          | 30 ms  | 2 percent   |
| London–Sydney, typical  | 141.5 ms          | 5 ms   | 0.1 percent |
| London–Sydney, bad      | 179.5 ms          | 30 ms  | 2 percent   |

Pass, written before any run:

- The visibility check's verdict is unchanged: each viewer is handed what the oracle says it sees, tick for
  tick. Delay may not change what's handed, only when it's accepted.
- The pose error at the viewer is bounded: the drawn position is within the mover's speed times (a), plus the
  dead reckoning's bound for the gaps.
- No action is acknowledged before its commit, at any delay.
- Nothing times out that shouldn't: no session is dropped for silence, and no request is refused, where the
  near-only run of the same situation has none.
- One seed gives one `Unseed`, twice.

Planted controls, each of which must fail:

- An interpolation buffer too small for the jitter (one tick, in a bad profile) shows outlier frames.
- A request's wait set below the round trip fails "nothing times out that shouldn't".
- An acknowledgment sent before the commit is caught, as it is today.
- The delay applied to one direction only makes (a) come out short, and the bound's lower side catches it.

### Simulating the routes on a desk

Two ways make a link late on one machine. Both are kept, because each does what the other can't.

| What                 | Inside the client                                   | In the Linux kernel                                   |
| -------------------- | --------------------------------------------------- | ----------------------------------------------------- |
| What it is           | Three options of the client's transport wrapper: `--net-delay-ms`, `--net-jitter-ms`, `--net-loss-percent` | `client/desk/long_haul/long_haul.sh`: a network namespace for each site, and a profile of what lies between them |
| Rights               | None                                                | Root, on Linux                                        |
| Where it runs        | Wherever the client runs                            | A Linux machine, or the Linux environment of a Windows one |
| What meets the delay | What the client draws                               | The real network stack: the transport's handshake, acknowledgments, loss recovery, and pacing; voice; the bots; the authority's hop to its database |
| Shape                | One delay, jitter, and loss for a client            | A delay, jitter, loss in runs, and a rate for each directed pair of sites |

The delay inside the client is above the transport, so the transport never sees it. It's the right tool for
the client's drawing check, and for a machine where nobody has root. The rest of this section is the second
way. It replaces the commands this page gave earlier, which delayed one port on one interface and were never
run.

#### The sites

A site is a network namespace. Each site has one link to a router namespace, and the router applies a profile
to each directed pair of sites: from the first participant to the authority is one pair, and from the
authority back is another. A profile's sites are the two participants' cities, the authority, and the
database. A process started in a site uses the kernel's own sockets and its own port numbers, so a program
runs there unchanged.

```
client/desk/long_haul/long_haul.sh up london_sydney.bad near --engine departure
client/desk/long_haul/long_haul.sh status
client/desk/long_haul/long_haul.sh exec sydney -- ping -c 3 "$(client/desk/long_haul/long_haul.sh address authority)"
client/desk/long_haul/long_haul.sh start authority my_server -- /path/to/server
client/desk/long_haul/long_haul.sh set sydney authority delay_ms 250
client/desk/long_haul/long_haul.sh measure 60 trace.txt
client/desk/long_haul/long_haul.sh report trace.txt
client/desk/long_haul/long_haul.sh down
```

- `up` needs root through `sudo` without a prompt, as do the commands after it. Everything it makes has a
  name that starts with `lh_`: the namespaces, the links inside them, the units that `start` runs, and two
  directories under `/run`. It makes no link and no queue in the default namespace, and it refuses to start
  while anything with that prefix exists.
- `down` removes exactly those, and stops what `start` began. It leaves the kernel modules loaded, which is
  the one thing it doesn't undo.
- `set` changes one directed pair while a session runs: the authority moves, or a route goes bad. A pair set
  from 57.5 ms to 120 ms in the middle of a stream of 1,200 packets delivered the new delay within two
  seconds, and lost one packet, which is the profile's own loss.
- The script is beside the scripts that start an authority on one machine, and not among the gates: a gate
  runs without root.

#### The profiles

A profile is a text file in `client/desk/long_haul/profiles/`, one for each route and condition, with the
three placements of [the budget](#what-each-participant-experiences) inside it: `near`, `midway`, and `far`.
Each line is one directed pair.

| Key                   | Meaning                                            | Where the figure is from                              |
| --------------------- | -------------------------------------------------- | ----------------------------------------------------- |
| `delay_ms`            | One-way delay                                      | Half of `rt` in the budget's tables                   |
| `jitter_ms`           | Standard deviation of the one-way delay            | The condition's jitter, divided by 3.29 (S)           |
| `correlation_percent` | How alike one packet's delay is to the next        | 25 (S). This page gives none                          |
| `loss_percent`        | Loss in one direction                              | The condition's loss                                  |
| `burst_packets`       | How many packets are lost in a row, on average     | 2 typical, 4 bad (S). This page gives none            |
| `rate_mbit`           | The access link's rate                             | 20 up and 100 down typical, 5 and 20 bad (S)          |
| `series`              | A file of one-way delays to replay against the clock | A recorded trace, or `generated` from the figures   |

- This page gives one jitter figure for a condition, and no distribution. The profiles take the delay as
  normal about the page's delay, and the figure as the spread from the 5th to the 95th percentile. So the 95th
  percentile of a pair is its delay plus half of the jitter figure.
- Loss comes in runs, by a chain of two states: a good one that loses nothing and a bad one that loses
  everything. The chance of leaving the bad state is one over `burst_packets`, and the chance of entering it
  is set so that the share lost is `loss_percent`.
- The database is 1 ms from the authority each way, which is the 2 ms round trip of "inside one region".
- The two participants' own pair is in each profile too, for a path that doesn't pass the authority.
- Reordering and duplication are keys of the first engine (`reorder_percent`, `duplicate_percent`). No
  profile sets them, because this page has no figure for either. Set by hand to 10 and 5 percent, they gave
  37 duplicates in 805 packets, and packets out of order.

#### Two engines, and what the second adds

The first engine is the kernel's network emulator, `netem`, one for each directed pair, under a `prio` queue
that sorts packets by their source site. It needs nothing compiled.

The second engine is one traffic-control BPF program at the router, with the `fq` queue under it. For each
packet the program looks up the directed pair in one map, and sets the packet's earliest departure time [33].
The queue holds the packet until then. The kernel accepted the program, and the queue kept to the times inside
a namespace: a pair asked for 120 ms delivered a median of 120.05 ms.

What the second engine does better, each measured here:

- Jitter that doesn't depend on how packets are bunched. `netem` draws a delay for each packet, so two packets
  sent close together can get very different delays [32]. Then either they change places, or, when the pair
  has a rate, the second waits for the first. With no rate, at 50 packets a second and 9 ms of deviation, 29
  percent of packets arrived out of order. With a rate, packets sent in a bunch all take the longest delay
  drawn among them. The check's own sender once followed a clock that was being stepped, and sent about 170
  packets at once twice a minute. Under it, in the bad profiles, the 95th percentile of `netem` came out up
  to 24 ms over the profile, and its median 1 to 4 ms over. The BPF program takes a pair's delay from the
  clock, on a line between two samples of a series, so packets sent together get the same delay. Under the
  same sender its 95th percentile was at most 11 ms over, and its median within 2.5 ms. The real
  system showed the same: the authority sends several datagrams in a tick, and in the bad profiles the median
  from the authority to a bot came out 5.4 to 6.6 ms over under `netem`, and from 0.2 under to 1.6 over under
  the BPF program. With a steady stream both engines met every profile.
- A recorded delay series. The map holds a series for each pair, and the program replays it against the
  clock. `netem` has no such thing: its delay is a distribution. The loader reads a file of one-way delays,
  one a line. Traces of real routes are in `profiles/measured/`, described [below](#measured-backbone-routes).
  A minute of each, replayed, arrived within 0.2 ms of the trace's own median for that pair, except where the
  trace itself wanders.
- One map for the whole matrix. A change is one write to the map, where `netem` takes one command for each
  pair.

What it doesn't do better, said plainly:

- Loss in runs. `netem` has the same chain of two states built in, and it measured as asked. The BPF program
  has its own only because `netem` can't sit under the same queue.
- Reordering and duplication on purpose. Only `netem` has them. They weren't added to the BPF program.
- A rate. Both have one. The BPF program's is for a pair, not for a site's whole link.
- It needs a compiler for BPF and the `bpftool` program. `netem` needs neither.

#### Measuring what the network did

`measure` and `report` are the part that makes either engine trustworthy. A `bpftrace` program stamps every
UDP datagram as a site queues it, before any shaping, and again as the far site receives it. Both stamps are
from one clock, because both sites are in one kernel, so the difference is the one-way delay itself. Two
machines can't measure that without comparing clocks. A datagram is recognized by its last 16 bytes, which for
an encrypted transport are its authentication tag, so the real system's datagrams are measured as they are.

For each directed pair the report prints the count sent and received, the loss, the number of runs of loss and
their mean length, the share that arrived out of order, the duplicates, and the minimum, median, 95th
percentile, and maximum of the delay, beside what the profile asked.

#### What was achieved

`client/desk/long_haul/long_haul_check.sh` brings a profile up, sends test datagrams along every directed
pair at 50 a second for a minute, measures them, and compares. Its lines were fixed before any run:

- The median is within 1 ms plus 2 percent of the profile's delay.
- The 95th percentile is within 3 ms plus 5 percent of the delay plus 1.645 deviations.
- Loss of 1 percent or more is between 0.4 and 1.8 times what was asked. A minute holds about fifteen runs of
  loss, so the rate is rough. The length of the runs is checked where at least 100 were seen: a mean within
  20 percent of what was asked.
- A run in which a pair without jitter arrives more than 2 ms late is repeated, because the machine stalled.

Both engines met the delay lines in every placement of every profile. Across the 144 pairs with jitter, the
median was within 1.8 ms of the profile and the 95th percentile within 2.2 ms. Of the 24 runs, 21 passed
whole. Each of the other three had one pair whose loss in that run was over the line: 3.8 to 4.7 percent
where 2 was asked. Those runs were 45 seconds and not the minute the lines were written for, and each held
ten to fourteen runs of loss. Pooled over every run, the loss was what the profiles ask: 2.01 percent in runs
of 4.1 where 2 percent in runs of 4 is asked, and 0.12 percent in runs of 2.2 where 0.1 percent in runs of 2
is asked. No run was repeated for a stalled machine.

The far participant's pair to the authority, in each profile with the authority near the first participant.
Delays are one way, from the participant to the authority, in milliseconds:

| Profile                 | Asked: median, 95th | `netem`: median, 95th | BPF program: median, 95th |
| ----------------------- | ------------------- | --------------------- | ------------------------- |
| New York–Tokyo, typical | 94.5, 97.0          | 94.72, 97.20          | 94.61, 97.13              |
| New York–Tokyo, bad     | 120.5, 135.5        | 120.97, 135.61        | 121.25, 136.07            |
| London–Sydney, typical  | 141.5, 144.0        | 141.64, 144.22        | 141.58, 144.05            |
| London–Sydney, bad      | 179.5, 194.5        | 179.97, 194.49        | 179.20, 194.27            |

Each control must fail, and each did, in both engines:

| Claim                                       | Planted control                                     | Result                                   |
| ------------------------------------------- | --------------------------------------------------- | ---------------------------------------- |
| The delay is the profile's                  | The delay taken out of a route profile              | Failed: a median of 0.1 ms where 41 to 102 ms was asked                        |
| Loss comes in runs                          | Loss made to fall on each packet by itself          | Failed: runs of 1.1 where 5 was asked. The honest runs gave 4.9 and 5.4                        |
| Each direction has its own delay            | Both directions of a 120 and 30 ms pair given 75 ms | Failed: 75.1 ms both ways. The honest runs gave 120.1 and 30.1                    |
| `up` refuses a leftover                     | A namespace with the prefix, planted before `up`    | Refused, and the namespace named         |
| `down` leaves the machine as it was         | A namespace planted during a run                    | The comparison before and after named it |
| Nothing else on the machine is disturbed    | None: three services of another session ran beside it | Active before and after                |

#### The real system inside it

What's already built ran inside the sites, unchanged, with ports and a cluster directory of its own: a
one-process FoundationDB cluster in the database site, the authority in the authority site, and one bot, the
load client, in each participant's city. The authority reached its database across the 1 ms pair, and each
bot reached the authority across its own pair. The delays are those of the bots' own datagrams, one way, from
the bot to the authority.

| Profile, placement, engine              | Bot      | Asked: median, 95th (ms) | Achieved (ms)  | Handshake |
| --------------------------------------- | -------- | ------------------------ | -------------- | --------- |
| London–Sydney typical, near, departure  | London   | 8.5, 11.0                | 8.59, 11.14    | 47 ms     |
|                                         | Sydney   | 141.5, 144.0             | 141.66, 144.10 | 629 ms    |
| New York–Tokyo typical, midway, departure | New York | 41.0, 43.5             | 41.08, 43.57   | 174 ms    |
|                                         | Tokyo    | 57.5, 60.0               | 57.51, 60.09   | 268 ms    |
| London–Sydney bad, near, departure      | London   | 26.0, 41.0               | 25.75, 41.09   | 101 ms    |
|                                         | Sydney   | 179.5, 194.5             | 179.72, 194.21 | 791 ms    |
| London–Sydney bad, near, netem          | London   | 26.0, 41.0               | 27.79, 42.51   | 104 ms    |
|                                         | Sydney   | 179.5, 194.5             | 180.37, 195.44 | 732 ms    |
| New York–Tokyo bad, far, departure      | New York | 70.0, 85.0               | 69.98, 85.13   | 344 ms    |
|                                         | Tokyo    | 150.5, 165.5             | 150.29, 165.31 | 605 ms    |
| New York–Tokyo bad, far, netem          | New York | 70.0, 85.0               | 71.77, 86.71   | 292 ms    |
|                                         | Tokyo    | 150.5, 165.5             | 152.11, 166.63 | 662 ms    |

- In every run both bots signed in, each grabbed its cube, and the grab committed. No request timed out and
  no session connected again, at 30 states a second up and 31 to 36 feed datagrams a second down.
- A handshake took 1.9 to 2.8 round trips. The bots read the certificate from a file, so this is less than a
  person's first connection, which fetches it first.
- The load client's own verdict on what each bot was shown was "fail" in these runs, with two bots in two
  processes, and "pass" with one bot. It wasn't looked into: the tool may expect one process to hold every
  bot.
- The load client dials the loopback address only. `long_haul.sh loopback london authority 7583` rewrites
  that one port, inside the bot's site, to the authority's site.
- What didn't run inside: the client, which is a Windows program; voice, which the bots don't send; and more
  than one authority. The hop to the database is TCP, which `measure` doesn't read: test datagrams along that
  pair arrived in 1.1 ms.

The commands, for whoever runs an authority or a client against it. `FDB_SERVER`, `FDB_CLI`, `SEED`,
`NETPHYSD`, `LOADCLIENT`, and `GUEST_ELF` are the paths that `client/desk/live_desk_start.sh` uses, and `$work`
is an empty directory with `data`, `logs`, and `certs` in it:

```
lh=client/desk/long_haul/long_haul.sh
$lh up london_sydney.typical near --engine departure
echo "lh:lh@$($lh address database):4700" > $work/fdb.cluster
$lh start database fdb -- $FDB_SERVER -p "$($lh address database):4700" -C $work/fdb.cluster -d $work/data -L $work/logs
$lh exec database -- $FDB_CLI -C $work/fdb.cluster --exec 'configure new single ssd' --timeout 60
$lh exec authority -- env SEED_ZONES=7777 SEED_PLAYERS=101,102 $SEED $work/fdb.cluster $GUEST_ELF
head -c 32 /dev/urandom | base64 -w0 > $work/certs/ca-seed.b64
$lh start authority netphysd -- env NETPHYSD_CLUSTER_FILE=$work/fdb.cluster NETPHYSD_ZONE=7777 NETPHYSD_MTLS=0 \
    NETPHYSD_GUEST_SHA=$(sha256sum $GUEST_ELF | cut -d' ' -f1) NETPHYSD_CERT_DIR=$work/certs \
    NETPHYSD_CA_SEED_FILE=$work/certs/ca-seed.b64 NETPHYSD_PORT=7583 NETPHYSD_HASH_PORT=7584 $NETPHYSD
echo "101 0.0 1.2 -0.2 0" > $work/roster_a
echo "102 0.6 1.2 -0.2 0" > $work/roster_b
$lh loopback london authority 7583
$lh loopback sydney authority 7583
$lh measure 50 $work/trace.txt &
$lh start london bot_a -- $LOADCLIENT run --cert-dir $work/certs --port 7583 --zone 7777 --roster $work/roster_a \
    --travel-speed 1 --hertz 30 --warmup 2 --seconds 40
$lh start sydney bot_b -- $LOADCLIENT run --cert-dir $work/certs --port 7583 --zone 7777 --roster $work/roster_b \
    --travel-speed 1 --hertz 30 --warmup 2 --seconds 40 --first-gid 2
wait
$lh report $work/trace.txt
$lh down
```

#### What it models, and what it doesn't

- It models delay, jitter, loss in runs, reordering, duplication, and a rate, for each directed pair of sites,
  under the real network stack of every program in a site.
- It doesn't model a route that changes by itself. `set` changes a pair by hand, and a series can hold a
  recorded change.
- It doesn't model congestion from other people's traffic, beyond what a profile's figures encode.
- It doesn't model the access network of a far city. The access link is an assumption: a delay, a jitter, a
  loss, and a rate.
- It doesn't model a network that blocks or throttles datagrams, or an address that changes under a session.
- Every site is on one machine, so one machine's processor is shared by all of them, and a stall of that
  machine is a stall of every site at once. The check counts such runs.
- A Windows program isn't inside a site. A client on Windows reaches an authority in the Linux environment
  through an interface that also carries that environment's own loopback traffic: a counter on it rose by the
  2,000 datagrams sent from Windows, on top of the traffic of the services already running. So nothing was
  attached to it. The method, not run: one more link from the default namespace to the router, an address
  translation of the session's port alone to the authority's site, and a pair in the profile for it.

#### Measured backbone routes

The loader needed a real series, and the routes needed a second reference beside the public-internet figures
of [the routes](#the-routes). So a provider's backbone was measured on December 24, 2026: temporary machines
on the deployment platform, in the regions nearest the cities, sent each other datagrams over the platform's
private network for 30 minutes, at the wire's own cadence. One stream was 32 datagrams a second of 100 bytes,
and the other was 50 a second of 80 bytes. Each datagram was echoed, with its number and both times in it.

- The platform has no region in New York and none in Australia. Ashburn, Virginia, about 330 km from New
  York, stands for it. Nothing stands for Sydney, whose nearest region is Singapore, 6,300 km away. So London
  and Sydney wasn't measured, only London's own legs.
- This is the backbone between a provider's data centers, which is what a deployment there would see between
  an edge and an authority. It isn't a home connection in any of these cities.

All figures are milliseconds (M, measured here). The public figure is the typical and bad leg of
[the legs](#the-legs), whose end cities differ where the row says so.

| Pair                  | Round trip here: median, 99th | Public figure of this page            | One-way deviation | Lost              |
| --------------------- | ----------------------------- | ------------------------------------- | ----------------- | ----------------- |
| Virginia–Tokyo        | 164.3, 165.7                  | 174 to 191, from New York             | 0.2               | None              |
| Virginia–San Jose     | 81.0, 83.1                    | 67 to 98, New York–Los Angeles        | 0.3               | None              |
| San Jose–Tokyo        | 106.7, 109.1                  | 100 to 147, from Los Angeles          | 0.3 and 1.4       | 1 of 57,600       |
| Virginia–Frankfurt    | 84.6, 86.1                    | 86 to 90, from New York               | 0.2 to 0.3        | None              |
| Frankfurt–Tokyo       | 249.7, 251.1                  | 237 to 251                            | 0.3               | None              |
| London–Singapore      | 161.6, 163.3                  | 163 to 173                            | 0.3 to 0.4        | 2 of 57,600       |
| London–Virginia       | 91.2, 92.7                    | 70 to 78, London–New York             | 0.2               | None              |

How the measured routes differ from the profiles built from this page:

- The delay is about the same. A backbone's round trip is within 13 ms of the public internet's typical
  figure wherever the end cities match.
- The jitter is far smaller: a deviation of 0.2 to 0.4 ms one way, against 1.5 ms in the typical profile and
  9.1 ms in the bad one. The 99th percentile of a round trip is within 2.5 ms of its median, and the largest
  seen was 33 ms over. So the profiles' jitter is all access link, which is what they assume.
- The loss is far smaller: 3 datagrams of 627,200 at 32 a second, each by itself, against 0.1 and 2 percent.
  The longest run of loss in either stream was two.
- No datagram arrived out of order.
- One pair has structure that a mean and a spread don't hold: from Tokyo to San Jose the delay wanders by a
  few milliseconds over seconds. That's what a replayed series is for.

What the measurement doesn't show:

- Each direction's share of a round trip. Two machines' clocks differ, so the smallest delay is taken to be
  the same in both directions, and a route that's longer one way wouldn't show.
- A day. It's half an hour, at night in the Americas. A run of 24 hours would add the daily swing, the rare
  runs of loss, and a route change.
- The Virginia machine fell behind for five and a half minutes of the run, on a shared processor with four peers. The
  rows with Virginia in them use the first 18 minutes only.

The series are in `client/desk/long_haul/profiles/measured/`, one file for each direction of each pair, with
the two programs that took and reduced them and a page that says how. Two profiles replay them:
`measured.new_york_tokyo`, with all three placements, and `measured.london_legs`, with London's leg to
Singapore and to Virginia. They're named apart from the profiles built from this page, and both sets are
kept. The machines were six of the smallest shared size for 42 minutes, which at the platform's published
price is about two US cents, by arithmetic and not by a bill. They're destroyed.

### What the delayed link is for

The client's two pose sources, scripted and desktop, run against a live authority through the delayed link,
in each of the four profiles. What's measured:

- The smoothness figure the client reports: the frames whose drawn step is above 3 times the median, of 1800
  frames in 30 seconds. On one desk it was 7 of 1800 with smoothing and 503 of 1800 without.
- The pending time of a placement: from the frame the hand closes to the frame the answer is drawn. The client
  doesn't report this yet. It should be `rt` + the commit, within a frame and a tick.
- The round trip the transport itself reports, which must equal twice the delay set. That's the check that the
  delay is on, and `report` now gives the same answer from under the transport.

Pass: no outlier frame in a typical profile with the buffer of proposal 1, and the pending time within 50 ms of
`rt` + 13. Planted controls: with the buffer fixed at one tick, a bad profile must show outlier frames; with
the delay removed, the transport's round trip must fall and the check must say the link isn't delayed. These
haven't run: the client is a Windows program, and it isn't inside a site yet.

### A real long-haul test

What only a real route shows:

- The real distribution of lateness: bursts, reordering, and the loss that comes in runs. The profiles above
  are a mean and a spread.
- Routes that differ in each direction, and a route that changes while a session is open.
- Whether datagrams get through at all: a network that blocks or throttles UDP, and an address that changes
  under a session. Sessions are keyed by source address today, which is a known defect, and a long path
  through a carrier's address translation is where it bites.
- The last hop in a home: a wireless link, and a headset on it.
- What two people feel when they hand each other something. That's a look by hand, and it's never averaged
  into a rate.

The cheapest honest test: three rented machines for an hour. One is in the home region, with a one-process
cluster and the authority. One is in each far city of a route, running the same scripted participant that the
delayed-link check runs, on the public wire, with no path of its own. They report what that check reports: the
transport's round trip, the smoothness figure, the pending time, and the loss seen. Run it once for each
route. Its numbers replace the S and the "bad" of this page.

The [measured backbone routes](#measured-backbone-routes) are the first half of this test: machines in the
far cities, and datagrams at the wire's cadence, without the system and without a home's last hop. The
platform used has no machine near Sydney, so the London and Sydney route needs another one.

## References

Read on December 24, 2026. A figure that a reference's page shows changes as its measurements go on.

1. "Distance from New York to Tokyo",
   timeanddate.com: the great-circle distance.
2. "Distance from London to Sydney",
   timeanddate.com: the great-circle distance.
3. "The Speed of Light Never Changes, Except When It Does" (resources.telegeography.com),
   TeleGeography, 2017: the index of fibre, about 1.467. The 204,218 km/s is this page's arithmetic at 1.468.
4. "Ping time between New York and Tokyo" (wondernetwork.com), WonderNetwork:
   runs of 30 pings, December 10 to 24, 2026.
5. "Ping time between London and Sydney" (wondernetwork.com), WonderNetwork: the
   same.
6. "Azure network round-trip latency statistics" (learn.microsoft.com),
   Microsoft: monthly median between regions, the 30 days to July 30, 2026.
7. "AWS Latency Monitoring" (cloudping.co), CloudPing: region to region and inside a region. The
   page doesn't state its percentile or its window.
8. "Global Latency and Packet Delivery SLA" (verizon.com),
   Verizon: the service-level bounds.
9. "IP Latency Statistics" (verizon.com), Verizon: monthly backbone
   latency, delivery, and jitter, December 2025 to November 2026.
10. "Working latency: the next QoE frontier" (blog.apnic.net),
    APNIC Blog, 2021: a regulator's fixed-line idle latency, quoted, and "most below 30 ms".
11. "Characterizing and Improving WiFi Latency in Large-Scale Operational Networks" (microsoft.com),
    MobiSys 2016: the wireless hop's 90th and 99th percentiles, in large networks and not in homes.
12. The same service as 4, for the legs:
    New York–Los Angeles,
    Los Angeles–Tokyo,
    New York–Frankfurt,
    Frankfurt–Tokyo,
    London–Singapore,
    Singapore–Sydney,
    New York–London,
    New York–Sydney,
    London–Los Angeles,
    Los Angeles–Sydney.
13. "Snapshot Interpolation" (gafferongames.com), Gaffer On Games, 2014:
    the delay that works at 2 to 5 percent loss.
14. "AWS Global Accelerator FAQs" (aws.amazon.com), Amazon Web Services: a
    provider's claim, "up to".
15. "Introducing Argo" (blog.cloudflare.com), Cloudflare, 2017: a provider's claim, for web
    requests.
16. "A Multifaceted Look at Starlink Performance" (arxiv.org), 2024: the satellite
    hop's delay.
17. "Why Virtual Reality Is Hard" (media.steampowered.com), Game
    Developers Conference, 2013: "somewhere between 1 and 20 ms".
18. "Latency Mitigation Strategies" (danluu.com), a mirror of the article: below
    about 20 ms a delay is generally imperceptible.
19. "The Impact of Latency on Perceptual Judgments and Motor Performance in Closed-loop Interaction in
    Virtual Reality" (cg.cs.tu-dortmund.de),
    VRST 2016: 75, 125, and 300 ms.
20. "Response Times: The 3 Important Limits" (nngroup.com),
    Nielsen Norman Group, 1993: 0.1 second.
21. "ITU-T Recommendation G.114, One-way transmission time" (itu.int),
    2003: 150 ms, about 225 ms, and 400 ms.
22. "Effects of Network Characteristics on Human Performance in a Collaborative Virtual Environment" (evl.uic.edu),
    IEEE Virtual Reality 1999: 10 and 200 ms, with and without jitter.
23. "Are We Ready for Metaverse? A Measurement Study of Social Virtual Reality Platforms" (par.nsf.gov),
    Internet Measurement Conference 2022: the platforms' end-to-end latency, and 300 ms.
24. "Latency and Player Actions in Online Games" (ftp.cs.wpi.edu), a
    technical report of the 2006 article in Communications of the ACM: 100, 500, and 1000 ms.
25. "arXiv 1808.09405" (arxiv.org), 2018, on networked music performance: under 25 ms.
26. "Asynchronous Timewarp Examined" (developers.meta.com),
    2015: a frame reprojected to the newest head pose before every refresh.
27. "RFC 6716, Definition of the Opus Audio Codec" (rfc-editor.org), 2012: frames of
    2.5 to 60 ms, and 20 ms as the usual choice.
28. "Opus (audio format)" (en.wikipedia.org), Wikipedia: 26.5 ms of
    algorithmic delay by default. A secondary source: the figure wasn't found in the RFC's text.
29. "NetEq's delay manager" (webrtc.googlesource.com),
    the WebRTC source: a start delay of 80 ms and a quantile of 0.95.
30. "Snapshot interpolation settings" (raw.githubusercontent.com),
    the Mirror source: a buffer adjusted by the standard deviation of delivery times.
31. "Time synchronization" (doc.photonengine.com),
    the Photon Fusion manual: an interpolation delay from the 97th percentile of jitter.
32. "tc-netem(8)" (man7.org), the Linux manual pages, from the iproute2 package: a delay drawn for each
    packet from a distribution, a loss model of two states, reordering, duplication, and a rate.
33. "tc-fq(8)" and "bpf-helpers(7)" (man7.org), the Linux manual pages: a packet's departure time, set by a
    program and kept by the queue.

Not confirmed, and so not used as a figure: a percentile of either route's round trip; a regulator's own report
of home latency; a threshold for passing an object between two people in VR; and the delay bands of the
E-model beside G.114.

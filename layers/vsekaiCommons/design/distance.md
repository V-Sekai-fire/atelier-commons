# Distance

This page covers what the contract owes two people who are an ocean apart from each other and from the
authority: the delay of each route, what a person tolerates, what each participant experiences at the
contract's present numbers, what must change, and how it's checked. Read [tick](tick.md) first, then
[presence](presence.md) and [voice](voice.md).

> A decided requirement. Nothing is measured at distance: every measurement of this work so far was taken with
> the client, the authority, and the database on one desk. The route figures are other people's measurements,
> each cited. The budgets are arithmetic from those figures and from [`core.json`](core.json). The proposals are
> proposals, and none of them has changed `core.json`.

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
| ------------------------------------------------ | ------------------------------------------------------------------------------------------- | --------------------------------- | ------ |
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
  [the buffer](#1-the-interpolation-buffer-follows-the-measured-jitter).

### Hearing

Voice passes its line everywhere, because it doesn't wait for a tick, a buffer of poses, or a commit. It misses
150 ms on every placement of both routes, and London–Sydney can't meet it on any network: its floor is 83 ms
one way before a frame is even encoded.

- Voice arrives before the picture: 170 ms against 244 ms, and 217 ms against 291 ms. A person hears a word
  about 74 ms before they see the mouth or the hand that goes with it. Nothing in the contract says whether the
  two should be aligned.
- When the authority is off the path, voice relayed through it pays the detour: 243 ms through Frankfurt
  against 165 to 170 ms on the path. See [voice by the nearest path](#5-voice-takes-the-shortest-path).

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
  [the held object](#3-a-held-object-is-drawn-in-the-hand-that-holds-it).

### Handing an object across the ocean

It doesn't work as a catch, on either route, in any placement: the receiver reaches for a hand that was
somewhere else a quarter of a second ago, and learns a third of a second later whether they got the object.
The total is 367 to 718 ms against a line of 200 ms.

It works as a deliberate exchange: A holds the object still, B takes it, and both see the result as pending
until it commits. A thrown object is drawn (a) late to the receiver, 1.2 to 1.7 m behind at 5 m/s, and a take
in flight is decided by where the authority has it, not by where the receiver sees it. No proposal here makes
a catch work. The pages should say so: see [the list for `core.json`](#what-would-touch-corejson).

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

### 1. The interpolation buffer follows the measured jitter

Today `tick.interpolation_buffer_ticks` is a fixed 3. The proposal: it becomes the floor, and a client's
buffer is the floor or one tick plus a high percentile of the lateness it measures, whichever is larger, up to
a stated ceiling. The client grows it at once and shrinks it slowly. Two open networking libraries do this
from the standard deviation of arrival times and from the 97th percentile of jitter [30], [31].

- Open: which percentile (proposed: the 97th, over the last 10 seconds), and the ceiling (proposed: 8 ticks,
  250 ms, past which the client says the link is poor).
- Cost: a larger buffer is more of (a). At the bad condition, 30 ms of jitter makes the buffer 4 ticks, and
  London–Sydney goes from 346 to 377 ms.

### 2. The client runs the dead reckoning that the tree already has

Port the kernel of `netphys_motion_sample.h` into the client, bit for bit, and use it as
[above](#how-it-works-with-the-interpolation-buffer). No new scheme.

- Open: whether the client's port is script or a native extension. Either must give every vector.
- Open: the correction's length (proposed: one buffer length).

### 3. A held object is drawn in the hand that holds it

The holder's client draws the object in its hand and reconciles on the authority's echo.

- Open: whether the object follows the hand from the moment the hand closes, shown as pending, or only from
  the commit. Following at once feels right and must be undone on a refusal. Waiting is honest and feels
  broken at a third of a second. Proposed: it follows at once, drawn as pending, and nobody else sees it move
  until the commit.
- Not proposed: any acknowledgment before the commit. The authority's answer is unchanged.

### 4. Your own body is moved at once and reconciled

The client applies its own `MOVE` by the authority's rule and reconciles as
[above](#your-own-body-and-what-you-hold). The contract says so beside the rule that the head and hands are
never delayed.

- Open: the tolerance under which a difference is ignored (proposed: the dead reckoning's rounding, a few
  micrometers, so that agreement is exact or it's a correction).

### 5. Voice takes the shortest path

Voice is decided as an actor on the role that owns the datagram sessions. Where that role is the island's
authority and the authority is off the path between two people, voice pays the detour: 243 ms against 165 to
170 ms from New York to Tokyo.

- Proposed: the speech actor runs on the edge role nearest each speaker, and edges forward to each other. Who
  hears whom is still decided from halo 0, which the edge reads from the island.
- Open: whether an edge exists apart from the authority at all. With one home region there's one edge, and
  this proposal changes nothing until there are more.
- Open: whether sight and sound are aligned. Voice leads the picture by about 74 ms.

### 6. Every timeout names its hop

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

### 7. Clock and stamps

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

### 8. A stated outer bound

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

## What would touch `core.json`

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
[the gate](gate.md#at-distance). None of these checks has run.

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

### On a desk through a delayed link

The client's two pose sources, scripted and desktop, run against a live authority on the same machine, through
a link that is made late. Two ways were considered.

- A delay inside the client's transport wrapper. It needs no rights and is deterministic, but it sits above
  the transport, so the transport's handshake, acknowledgments, and loss recovery never see the delay.
- The Linux kernel's network emulator, `netem`, on the interface that carries the authority's datagrams. It
  sits under the transport at both ends. It needs root inside the Linux environment that hosts the authority,
  and nothing elevated on Windows.

The second is recommended as the gate, because it tests what a far client meets. The first kind of check
already exists without a server: the client's drawing check plays packets at scripted times, and it gains the
four profiles as arrival schedules.

The commands, for London–Sydney typical, with the authority's session on UDP port 7483. They haven't been run.
The first step of the task is to confirm which interface carries the port: with mirrored networking it's
expected to be `loopback0` and not `lo`.

```
sudo modprobe -a sch_netem sch_prio sch_ingress cls_u32 act_mirred ifb
DEV=loopback0
sudo tcpdump -c 4 -ni "$DEV" udp port 7483          # the client's datagrams are on this interface
# down: authority to client
sudo tc qdisc add dev "$DEV" root handle 1: prio bands 4
sudo tc qdisc add dev "$DEV" parent 1:4 handle 40: netem delay 141.5ms 5ms distribution normal loss 0.1%
sudo tc filter add dev "$DEV" parent 1: protocol ip u32 match ip protocol 17 0xff match ip sport 7483 0xffff flowid 1:4
# up: client to authority, through an intermediate device
sudo ip link add ifb_distance type ifb
sudo ip link set ifb_distance up
sudo tc qdisc add dev "$DEV" handle ffff: ingress
sudo tc filter add dev "$DEV" parent ffff: protocol ip u32 match ip protocol 17 0xff match ip dport 7483 0xffff action mirred egress redirect dev ifb_distance
sudo tc qdisc add dev ifb_distance root netem delay 141.5ms 5ms distribution normal loss 0.1%
# afterwards
sudo tc qdisc del dev "$DEV" root
sudo tc qdisc del dev "$DEV" ingress
sudo ip link del ifb_distance
```

- Only datagrams of port 7483 are delayed. The authority's connection to its database is untouched, which is
  the right hop to leave alone.
- It runs against a live desk started for it, never one that another check is using.
- The fourth band of the `prio` queue is one that no traffic reaches by default, so nothing else is delayed.

What's measured, in each of the four profiles:

- The smoothness figure the client reports: the frames whose drawn step is above 3 times the median, of 1800
  frames in 30 seconds. On one desk it was 7 of 1800 with smoothing and 503 of 1800 without.
- The pending time of a placement: from the frame the hand closes to the frame the answer is drawn. The client
  doesn't report this yet. It should be `rt` + the commit, within a frame and a tick.
- The round trip the transport itself reports, which must equal twice the delay set. That's the check that the
  delay is on.

Pass: no outlier frame in a typical profile with the buffer of proposal 1, and the pending time within 50 ms of
`rt` + 13. Planted controls: with the buffer fixed at one tick, a bad profile must show outlier frames; with
the delay removed, the transport's round trip must fall and the check must say the link isn't delayed.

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

## References

Read on December 24, 2026. A figure that a reference's page shows changes as its measurements go on.

1. [Distance from New York to Tokyo](https://www.timeanddate.com/worldclock/distanceresult.html?p1=179&p2=248),
   timeanddate.com: the great-circle distance.
2. [Distance from London to Sydney](https://www.timeanddate.com/worldclock/distanceresult.html?p1=136&p2=240),
   timeanddate.com: the great-circle distance.
3. [The Speed of Light Never Changes, Except When It Does](https://resources.telegeography.com/the-speed-of-light-never-changes-except-when-it-does),
   TeleGeography, 2017: the index of fibre, about 1.467. The 204,218 km/s is this page's arithmetic at 1.468.
4. [Ping time between New York and Tokyo](https://wondernetwork.com/pings/New%20York/Tokyo), WonderNetwork:
   runs of 30 pings, December 10 to 24, 2026.
5. [Ping time between London and Sydney](https://wondernetwork.com/pings/London/Sydney), WonderNetwork: the
   same.
6. [Azure network round-trip latency statistics](https://learn.microsoft.com/azure/networking/azure-network-latency),
   Microsoft: monthly median between regions, the 30 days to July 30, 2026.
7. [AWS Latency Monitoring](https://www.cloudping.co/), CloudPing: region to region and inside a region. The
   page doesn't state its percentile or its window.
8. [Global Latency and Packet Delivery SLA](https://www.verizon.com/business/terms/global_latency_sla/),
   Verizon: the service-level bounds.
9. [IP Latency Statistics](https://www.verizon.com/business/terms/latency/), Verizon: monthly backbone
   latency, delivery, and jitter, December 2025 to November 2026.
10. [Working latency: the next QoE frontier](https://blog.apnic.net/2021/12/02/working-latency-the-next-qoe-frontier/),
    APNIC Blog, 2021: a regulator's fixed-line idle latency, quoted, and "most below 30 ms".
11. [Characterizing and Improving WiFi Latency in Large-Scale Operational Networks](https://www.microsoft.com/en-us/research/publication/characterizing-and-improving-wifi-latency-in-large-scale-operational-networks/),
    MobiSys 2016: the wireless hop's 90th and 99th percentiles, in large networks and not in homes.
12. The same service as 4, for the legs:
    [New York–Los Angeles](https://wondernetwork.com/pings/New%20York/Los%20Angeles),
    [Los Angeles–Tokyo](https://wondernetwork.com/pings/Los%20Angeles/Tokyo),
    [New York–Frankfurt](https://wondernetwork.com/pings/New%20York/Frankfurt),
    [Frankfurt–Tokyo](https://wondernetwork.com/pings/Frankfurt/Tokyo),
    [London–Singapore](https://wondernetwork.com/pings/London/Singapore),
    [Singapore–Sydney](https://wondernetwork.com/pings/Singapore/Sydney),
    [New York–London](https://wondernetwork.com/pings/New%20York/London),
    [New York–Sydney](https://wondernetwork.com/pings/New%20York/Sydney),
    [London–Los Angeles](https://wondernetwork.com/pings/London/Los%20Angeles),
    [Los Angeles–Sydney](https://wondernetwork.com/pings/Los%20Angeles/Sydney).
13. [Snapshot Interpolation](https://gafferongames.com/post/snapshot_interpolation/), Gaffer On Games, 2014:
    the delay that works at 2 to 5 percent loss.
14. [AWS Global Accelerator FAQs](https://aws.amazon.com/global-accelerator/faqs), Amazon Web Services: a
    provider's claim, "up to".
15. [Introducing Argo](https://blog.cloudflare.com/argo/), Cloudflare, 2017: a provider's claim, for web
    requests.
16. [A Multifaceted Look at Starlink Performance](https://arxiv.org/html/2310.09242), 2024: the satellite
    hop's delay.
17. [Why Virtual Reality Is Hard](https://media.steampowered.com/apps/valve/2013/MAbrashGDC2013.pdf), Game
    Developers Conference, 2013: "somewhere between 1 and 20 ms".
18. [Latency Mitigation Strategies](https://danluu.com/latency-mitigation/), a mirror of the article: below
    about 20 ms a delay is generally imperceptible.
19. [The Impact of Latency on Perceptual Judgments and Motor Performance in Closed-loop Interaction in Virtual Reality](https://cg.cs.tu-dortmund.de/publications/2016-latency.pdf),
    VRST 2016: 75, 125, and 300 ms.
20. [Response Times: The 3 Important Limits](https://www.nngroup.com/articles/response-times-3-important-limits/),
    Nielsen Norman Group, 1993: 0.1 second.
21. [ITU-T Recommendation G.114, One-way transmission time](https://www.itu.int/rec/dologin_pub.asp?lang=e&id=T-REC-G.114-200305-I!!PDF-E&type=items),
    2003: 150 ms, about 225 ms, and 400 ms.
22. [Effects of Network Characteristics on Human Performance in a Collaborative Virtual Environment](https://www.evl.uic.edu/documents/effects.pdf),
    IEEE Virtual Reality 1999: 10 and 200 ms, with and without jitter.
23. [Are We Ready for Metaverse? A Measurement Study of Social Virtual Reality Platforms](https://par.nsf.gov/servlets/purl/10438722),
    Internet Measurement Conference 2022: the platforms' end-to-end latency, and 300 ms.
24. [Latency and Player Actions in Online Games](https://ftp.cs.wpi.edu/pub/techreports/pdf/06-13.pdf), a
    technical report of the 2006 article in Communications of the ACM: 100, 500, and 1000 ms.
25. [arXiv 1808.09405](https://arxiv.org/abs/1808.09405), 2018, on networked music performance: under 25 ms.
26. [Asynchronous Timewarp Examined](https://developers.meta.com/vr/blog/asynchronous-timewarp-examined/),
    2015: a frame reprojected to the newest head pose before every refresh.
27. [RFC 6716, Definition of the Opus Audio Codec](https://www.rfc-editor.org/rfc/rfc6716), 2012: frames of
    2.5 to 60 ms, and 20 ms as the usual choice.
28. [Opus (audio format)](https://en.wikipedia.org/wiki/Opus_(audio_format)), Wikipedia: 26.5 ms of
    algorithmic delay by default. A secondary source: the figure wasn't found in the RFC's text.
29. [NetEq's delay manager](https://webrtc.googlesource.com/src/+/refs/heads/main/modules/audio_coding/neteq/delay_manager.cc),
    the WebRTC source: a start delay of 80 ms and a quantile of 0.95.
30. [Snapshot interpolation settings](https://raw.githubusercontent.com/MirrorNetworking/Mirror/master/Assets/Mirror/Core/SnapshotInterpolation/SnapshotInterpolationSettings.cs),
    the Mirror source: a buffer adjusted by the standard deviation of delivery times.
31. [Time synchronization](https://doc.photonengine.com/fusion/v2/manual/advanced/time-synchronization),
    the Photon Fusion manual: an interpolation delay from the 97th percentile of jitter.

Not confirmed, and so not used as a figure: a percentile of either route's round trip; a regulator's own report
of home latency; a threshold for passing an object between two people in VR; and the delay bands of the
E-model beside G.114.

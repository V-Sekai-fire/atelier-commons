# The V-Sekai Commons core (v1)

V-Sekai Commons is a social VR play-space. People build in one shared, persistent world, share what they make,
and are present in it together, in a headset or at a desk, each as themselves. Two pillars carry it: building
in the world, and being there with other people. Getting in and being seen must never be the hard part.

You make something with your hands, and everyone near you sees it once it's committed. Saving it is publishing
it, which costs nothing, and other people build on it. People give a Like to what they want more of. What is
liked earns bigger productions, and at the top it's featured at the party: the one event, moving through the
world, that everyone can reach and everyone converges on. New work gets a place there too, and creators are compared
with their peers, so that a first build can be seen and earn its Likes.

Sustainability comes with popularity. You pay for the content that is released over time, not for the door, and
production is spent only on what Likes have shown that people want. See [sustainability](sustainability.md).

The theme, the art, the avatars, and what people build are yours. A small core underneath is fixed, so that it
can be checked: one shared 3D world, players who see each other, and one committed action that the authority
decides. The design minimizes primitives and maximizes use cases, so no feature adds a subsystem. The set is
closed. Anything that isn't listed is invalid, and numbers are append-only and never reused. For byte layouts,
see [PROTOCOL.md](PROTOCOL.md). For the numbers, see [`core.json`](core.json).

Read on in this order: the game loop, then the plan on one sheet, then one line for each page of the contract.

## The game loop

> Decided, not yet built. Today a person can grab a cube and move it, the move is committed, and the people
> near it see it. No authority has a build command, a party announcer, a Like, a feed, or an inventory. The
> client shows the party and the Like as previews of its own. The loop is the product on top of the core, not a
> rule that the core imposes.

Two loops make the game. A person goes around the first one, and the party is at the top of it. The authority
runs the second one every tick.

The build loop, for a person:

```
SCULPT → COMMIT to the one world → SEEN by everyone → SAVE AND SHARE
```

1. Sculpt. Place and shape a piece with your hands. A piece is a term of the geometric IR, and it can carry
   behavior as well as shape. See [geometry codes](geometry_codes.md) and [logic](logic.md).
2. Commit. The authority commits the piece to the one world under its lease. A build is an action, so it's
   acknowledged only after its commit. See [Motion and actions](tick.md#motion-and-actions).
3. Seen. From the tick after the commit, the build is in halo 0 of every nearby viewer. The outer halos show
   it at their own rate. See [presence](presence.md).
4. Save and share. The build goes into your [inventory](inventory.md). Publishing it as a content artifact is
   saving it, and it costs nothing. Another person loads it and builds on it.

What the loop leads to:

- The Like. A person gives a Like to a build, a space, or the party. It's give-only and positive-only, and it
  isn't currency. Likes are the measure of what is wanted.
- The party. One party at a time pulls everyone into one place, and every 1920 ticks, which is 60 seconds, it
  moves on. Where it stands comes from a seed, so no build can tune where the crowd will be. What it features
  comes from the loop: builds graduate from a personal build into the event that everyone converges on, drawn
  by their recent Likes, with a place kept for work that was never featured. The leader isn't always the one
  promoted. See [What the party features](party.md#what-the-party-features). The authority announces
  the party as a command.
- The next production. A creation climbs only as far as its Likes carry it. See
  [sustainability](sustainability.md).

The authority's loop, for each island, 32 times a second:

1. Integrate the inputs that were accepted during the tick before.
2. Step the physics guest, in two substeps of 1/64 second.
3. Relay motion at once to the viewers in halo 0, without waiting for a commit.
4. Write behind: commit the motion afterwards, and apply each action in its own transaction.

The detail of the first loop is in [build and party](build_and_party.md). The second loop is [the tick](tick.md),
and [What each authority does today](tick.md#what-each-authority-does-today) says how far the present program
is from it. The first slice of the build loop is the task `build_and_party` of [the plan](#the-plan).

## The plan

Before proposing to build something, read [the inventory](innovations.md).

The plan fits on one sheet. Rewrite it when a task lands; don't add to it. It was checked against
`main` on December 25, 2026.

Funding for this work ends on December 25, 2026. What isn't reached by then stays in the table below with its
gate and its control.

**To take the work up, read [where the work stands](where_the_work_stands.md).** It says of each piece that isn't on
`main` what is proved, what has never been run, what is wrong, and what comes next, and it lists the questions that
wait for the project's owner. All of that work is parked on branches. "Being built" in the table means the same:
begun, not finished, and with no date.

### Background

Atelier is a place where people build in one shared, persistent world and are present in it together. It has
three parts:

- The authority is netphysd on this FoundationDB fork. It holds the world and decides it.
- The client is a native Godot export with a flat mode and an OpenXR mode. The Steam Frame is its first
  headset. Its project is `client/`, brought in from `V-Sekai-fire/hidama-cube-sandbox`.
- The web editor and its companion, in `editor/`, author characters today. Authoring in the client replaces
  them. There's no web client.

### Current condition

- An island in play ticks 28 to 38 times a second under load, and unevenly. The contract's tick is 32 a second, with
  physics in two substeps of 1/64 second; 64 isn't the target and nothing runs at 20. See
  [The rate](tick.md#the-rate). That is netphysd, the authority that people use. The recruited role runs the
  contract's tick, its write-behind, and its transaction timeouts, tested in the simulator, and steps no physics yet.
  It's off unless `ISLAND_AUTHORITY_ENABLED` is set.
- The wire carries props and commands: the classes `CLASS_PROP` and `CLASS_COMMAND`, and the operations GRAB, TAKE,
  STATE, and RELEASE. People are on the tick beside them: both authorities take `MOVE` and tracked parts, step each
  person's root, and send `avatar` and `tracked_part`. netphysd sends everybody in the island to everybody, when a
  viewer's own steps would be wrong and once a second. It does so only with `NETPHYSD_PEOPLE=1`, which the client's
  live desk sets. Without it, a participant is the cubes it holds. The role sends everybody too, across islands, the
  farther the more seldom.
- Without people on the tick, netphysd sends each session only the cubes in its player's halo 0. With them, it sends
  every cube, the farther the more seldom. The feed gate and the visibility gate run on a live
  netphysd and pass on `main`.
- The client is in `client/`. It runs flat against a live authority with a bot, and in OpenXR through a
  stand-in runtime, with head and hands as three held cubes. A person in a real headset hasn't been tried.
- Pointing is a plain cone pick, with a seam for the engine's C++ lasso. A pose-source layer lets every client
  check run with no OpenXR, and a joint display shows bone roll and rotation.
- Other participants are drawn through a buffer that follows the measured jitter, and past their newest sample
  by the contract's own dead reckoning. The jumps that remain come from the uneven tick and from held-cube
  packets that carry tick 0.
- A person can place a cube, and sees a party beacon, Likes, and what is featured. The last three are local previews:
  the role keeps a party and Likes, and the client doesn't read them from it yet.
- The client's checks that need no server have a gate, `gates/client.sh`. `gates/island_edge.sh` runs the client
  against the recruited role. The checks against netphysd are run by hand, on a desk.
- The client's engine is one build, published on a release of `V-Sekai-fire/godot-4-8-stable` and pinned here by
  hash, and it can be built again from pinned commits. It has the transport, OpenXR, glTF, speech, the C++
  lasso, order-independent transparency, and tapered capsule shapes. It's a Windows editor build only. Spatial
  audio isn't in it, and the client uses none of its speech.
- The documents have their tooling, a style guide, and a gate, and the contract pages build as a book as they
  are. The combined bundle is published, and the web editor's launcher links to it.
- There's no voice, no account on `main`, no inventory, and no script made in the world. One script is gated
  in three of the four forms, and nothing lowers a glTF interactivity graph to a guest.

Known defects:

- netphysd never reads the grants, so a player granted nothing can grab a free cube. The role refuses them.
- netphysd's held-cube packets carry tick 0.
- netphysd keys a session by its source address, so a client whose address changes is lost. The role doesn't.
- Nothing proves who a session's player is: it's the one that its `HELLO` names. So the role's edge opens on this
  machine alone.
- The certificate's root has the same short life as its leaf, and rotation is off by default.
- Order-independent transparency shows tile-sized blocks on dense hair cards. A fix is in work on the engine's
  branch.

### Goal

A person in a headset is in the world with a bot. This comes first, and nothing is allowed to delay it. Then,
in the order of what that person gains next:

1. A body: a VRM avatar with spring bones and capsule colliders on the head and hands.
2. Voice, placed at the speaker's head.
3. Pointing that selects the intended target, in the world and on flat panels.
4. Building, and the party, which goes where building happened.
5. An inventory for things and for logic.
6. Scripts made by hand in 3D, in the logic language's four forms: GuestRV, gdrel, glTF interactivity, and
   shrubbery.
7. Accounts, with two providers (GitHub and VRoid Hub) on one account, kept in the map host.
8. The map as the directory of worlds, and a front door: landing page and documentation, user portal, staff
   portal.
9. Interop: glTF at the 2.1 draft, pinned at `KhronosGroup/glTF` branch `draft-2.1`, commit
   `8f63bfc62dd12d242f7c77944191725e4086785f`; VRChat avatars in and content out; scripts that reach outside.

The second participant is a bot, then a second person in the flat client, then a second headset.

### Triage, December 24

What a person can do today, flat or through the stand-in: see a bot, wear an avatar, and grab, carry, and place
a cube that a second participant sees. Most of the rest of this design isn't on `main`: part of it is being
built, and part isn't started. The table below says which.

What separates that from the goal, in order:

1. The recruited role steps no physics, so a cube that's let go stays where it is. `role_physics` is being built, and is
   the large part. Until it lands, netphysd stays the authority that people use.
2. Everybody is sent to everybody, and only scripted viewers have looked. The client draws a far person as a whole
   avatar. No second person has tried it.
3. No person has been in a real headset. That needs a person.
4. Nobody can sign in. Accounts are being built, against scripted providers only.
5. Nobody can build a shape. No program here reads, evaluates, or bakes the [geometric IR](geometric_ir.md), so
   a piece is a cube.
6. Nobody hears anybody. There's no speech actor and no spatial audio.

The order to land in: `map_merge` together with its repairs, then `accounts`, and people on netphysd beside them.
`authority_on_role` waits: the branch that joins the role with the client links, and its basic run fails. See
[what to take up first](where_the_work_stands.md#what-to-take-up-first).

### Analysis

Four causes hold the gap open:

- The server knew cubes and not people, so presence had nothing to relay. Both authorities know people now.
- In netphysd each tick waits on its own FoundationDB commit, so the commit's latency caps the rate, and a late tick is
  slow without saying so. People no longer wait for it: they're stepped while a commit is on its way.
- A person in a real headset hasn't tried the client, so what only a person would notice isn't known.
- The authority that people use is a program of its own, not actors on a recruited role. The role exists now, and new
  work joins it.

### Countermeasures and plan

These methods are decided:

- Every step is functional. A task adds one small thing to a system that already runs end to end, and a session
  check runs everything that has landed after each landing. A landing that breaks an earlier ability is
  reverted. A study or an interface page is never the only thing a task delivers.
- Work is stolen. The table is one queue. Any free worker takes any ready task, and a blocked task goes back
  with what it waits for.
- The frontier decides what stays. Success is written before the run, as numbers a script can check, over
  eight different situations for each ability. A change stays only if a level's success rises and none falls.
  What a person sees in the headset is recorded beside the rates and never averaged into them. One level is
  "stays right when late": its eight situations are faults of the tick. See [gate](gate.md).
- Bots and players use one interface: one wire, one sign-in, and no message, field, route, or branch for one
  kind only. See [bots and players](bots_and_players.md).
- Server work is full actors on recruited roles: coroutines on the one run loop, state machines with
  mailboxes in the manner of `fdbserver/spatial_fabric/state_machine.h`, state in FoundationDB rows, and no thread, lock, private loop, or wall-clock read.
- No FNV hashing. Every hash this work adds or touches is BLAKE3. A format that fixes another digest by its
  own specification keeps it.
- Documentation goes to `main` as the work goes. A task's page is on `main` before its code starts.
- The first session runs on the authority as it is, with the body as three held cubes. Sign-in is gated
  against a scripted provider. The server owns sound positions and traced reverb, and the client does the last
  head-tracked step. The authority stays on a desk beside the headset.

The table is the queue. A state is one of landed, being built, ready, not started, or cut.

- "Landed" is on `main`. The cell says so when only a simulator or a check by hand has tested it.
- "Being built" isn't on `main`. It's begun and parked on a branch, with no date. Nothing in such a row can be relied on
  yet. [Where the work stands](where_the_work_stands.md) has the detail.
- "Not started" means that there's no code for it. The cell names what must come first.
- "Ready after" names what must land first. A cut task keeps its row.

| Task | What it is | Gate | Planted control, which must fail | State |
| --- | --- | --- | --- | --- |
| Step 1 | Land the feed and visibility gates | The granted client sees its feed, and its GRAB commits | An ungranted player commits nothing | Landed: the gate passes on the present program. Its control doesn't test what it names, because the authority never reads the grants: it needs a free cube, and today the ungranted player can grab one. See the known defects under [Current condition](#current-condition) |
| Step 2 | Give each session its own halo 0 | On a live netphysd, every bot sees exactly the players within 50 m | With interest off, every viewer sees too much | Landed |
| `plan` | This sheet on `main` | Every task is a row with a gate, a control, and a state | A row with an empty cell is reported | Landed |
| `split` | The two documents divided into one-subject pages | Every old line is in exactly one page, and every link resolves | A planted dangling link is reported | Landed |
| `tick_page` | The tick redesigned on its page: a late tick degrades and doesn't break | Every link resolves, `core.json` parses, and the commit and lease rules hold in a small model | A planted dangling link is reported; each rule removed from the model breaks it | Landed as contract, and the recruited role behaves this way in the simulator, but for the retry limits and the physics. netphysd doesn't |
| `study_engine`, `study_guests`, `study_uro`, `study_logic`, `study_rest`, `actor_audit` | Reading the prior art and the four authority files. Not counted as progress | The first task that uses a finding works | That task's own control | Being built |
| `stand_ins` | A scripted head and hands for OpenXR, a scripted second client, a scripted sign-in provider | The session check runs with no person present | With the script stopped, the check reports no participant | Landed: a stand-in OpenXR runtime and a scripted second client. The scripted provider isn't on `main` |
| `live_desk` | A cluster, the authority, a seeded zone, and a bot on one desk | The feed gate passes against it | An ungranted player commits nothing | Landed |
| `client_flat` | The client in `client/`, on the engine build it already works with, flat | The play-through connects, grabs, and sees the bot's cube move | With the relay stopped, the client says so | Landed |
| `map_merge` | The map host's integration and typed arguments, merged | Its suites and its contract gate pass on the merged head | Each suite's planted control | Being built. 58 actions of the stock map, the stock transcription and comparison, typed arguments, and the repair to FoundationDB's UDP socket. `main` serves six actions. Not landed, and it must not land without its eight repairs, which are written and haven't been through the gates. Its own run of every gate was stopped before the end. See [the map host and accounts](where_the_work_stands.md#the-map-host-and-accounts) |
| `headset_bot` | The client in OpenXR with a bot; head and hands as three held cubes; driven by the scripted stand-in and recorded | The recording shows the bot, and the bot's feed holds the three cubes | With the bot stopped, the check reports no peer | Landed through the stand-in runtime. A person in a real headset hasn't been tried |
| `engine_build` | One engine build with speech, spatial audio, and the lasso | The flat play-through passes on it | With the relay stopped, the client says so | Landed: published on a release of `V-Sekai-fire/godot-4-8-stable` and pinned here by hash. Windows only. Spatial audio isn't in it |
| `vrm_local` | A VRM on the player, with spring bones and capsule colliders, that follows head and hands | Head and hand bones are within the stated distance of the scripted poses | With tracking unbound, the check fails | Landed. A VRM 0.x or 1.0 file is taken into a scene and nothing is written back to VRM. Sized to the person, arms solved, springs, colliders on the head and arms, and the wearer's own head hidden. `gates/client.sh` runs its checks, and says that they were skipped on a desk with no avatar file. See [the avatar and its arms](innovations_client_and_editor.md#the-avatar-and-its-arms) |
| `tapered_capsule_collider` | Avatar colliders as tapered capsules, carried by a glTF extension that is being designed | A file with the extension validates and reads back the same shapes, and a spring bone stops at the collider | With the collider removed, the bone passes through | Cut as a file extension: only standard VRM is read, and none is written. The client makes capsule colliders on the wearer at load, in the scene only. The collider can taper, and today each has one radius |
| `no_fnv` | A scan that fails on FNV, against an allowlist that only shrinks; BLAKE3 in the tree, checked against the reference known answers | The scan finds no FNV name or constant beyond the allowlist, and the header gives every known answer | A planted FNV use is caught; one changed bit in an expected digest is accepted | Landed: the gate and BLAKE3. 87 lines of FNV in 26 files remain. See [hashing](hashing.md) |
| `actor_scan` | The thread scan extended to `fdbserver/netphys/` and the load client | The scan reports only what the audit lists | A planted thread is caught | Landed, with a gate (`gates/actor_scan.sh`). netphysd's files are on its list of exceptions, which may only shrink |
| `interfaces` | Numbers reserved once, and each seam fixed in its page. Not counted as progress | Every reserved number is in `core.json` and in one page | A number reserved twice is reported | Landed, with known answers and a gate (`gates/interfaces.sh`): a person on the tick, the party, the Like, an overlay, sessions, and the answers "busy" and "pending". Speech, the inventory, and the build have no number yet but for the command type kept for the build |
| `pointing` | The lasso, and a 3D hit mapped to a 2D point on a panel; a nearest-target pick if the build is late | A pointer aimed a few degrees off selects the intended target; a panel hit gives the expected point | With the lasso off, a near-miss selects the wrong target; a flipped axis | Landed as a plain cone pick, with a seam for the engine's C++ lasso, whose three cases pass on the custom engine |
| `authority_on_role` | The tick, leases, interest, and relay as actors on the recruited island-authority role, one responsibility at a time | The feed and visibility gates pass on the role; one seed gives one `Unseed` with faults on; a killed role is recruited again | With recruitment off, sessions don't resume | Being built. On `main` the role holds a lease and commits empty ticks, and no gate runs its test. The relay, the contract's tick numbers, enforced timeouts, grants, and sessions were tested in the simulator only, one by one. Joined, the program links and its basic run fails. The cause isn't known. See [the recruited role](where_the_work_stands.md#the-recruited-role) |
| `roles_together` | Several instances of the same role at once: two zones on different processes, two instances contending for one zone, each killed in turn | The visibility check equals the world's oracle across islands, and one seed gives one `Unseed` | A planted miss in each situation | Being built, in the simulator only. Everybody across islands is written and not linked, and no earlier score counts. Mandatory before `authority_on_role` counts as landed. See [several instances of the role](innovations_authority.md#several-instances-of-the-role) and [one order across hubs](innovations_map_host.md#one-order-across-hubs) |
| `role_physics` | The scene, the physics guest, reset, and cubes at rest on the recruited role | A zone starts from its `scene_place` rows, a cube that's let go falls and comes to rest, and one seed gives one `Unseed` | With the guest's step left out, the cube stays in the air | Being built. The role's steps equal netphysd's bit for bit. No server has been built with it. Two takeovers, of a carried and of a thrown cube, miss their limit. Until it lands, netphysd stays the authority that people use. See [faster cube physics](where_the_work_stands.md#faster-cube-physics) |
| `bots_as_actors` | The load bots as participants on the public wire, as actors | Committed state and every feed are the same whether inputs come from a client or a script | A bot-only field, a bot-only route, and a branch on kind are each caught | Not started; after `actor_audit` |
| `players_on_tick` | `avatar`, `tracked_part`, and MOVE in the authority and the client | The vis-check equals the oracle, and one seed gives one `Unseed` | A position sent by a client; a planted miss | Being built, not landed. On netphysd it's checked without a window, and one check is red. The timelines and mailboxes that come after it are proved in models only. On the role it isn't compiled. See [people in the right place](where_the_work_stands.md#people-in-the-right-place) and [timelines and mailboxes](where_the_work_stands.md#timelines-and-mailboxes). The access check it must ask exists; see [Who may do it](verbs.md#who-may-do-it) |
| `smoothness` | Other participants drawn through an interpolation buffer of three ticks, on a tick that is even at 32 a second | The drawn positions are within the stated distance of the oracle's | With the buffer off, the check fails | The client's side is landed, checked by hand: a buffer that follows the jitter from a floor of three ticks, and dead reckoning that matches every golden vector. The authority's side goes with `authority_on_role`. See [motion samples](innovations_authority.md#motion-samples-and-the-position-predictor) |
| `speech_actor` | The speech actor on a recruited role, hosting the voice guest and forwarding within halo 0 | A speaker's frames reach exactly the listeners the oracle names; a killed role is recruited again | With interest off, a far listener hears; with recruitment off, voice stays down | Not started. `main` holds only a name for the role; after `interfaces`, `study_guests` |
| `four_forms` | One script in GuestRV, gdrel, glTF interactivity, and shrubbery | The script answers the same questions in each form | A swapped edge in the graph; a dropped rule in gdrel; a changed instruction in the guest | Three forms are landed and gated: gdrel, glTF interactivity, and shrubbery. The GuestRV form, the one that runs on the authority, isn't started. See [logic](logic.md) |
| `accounts` | Accounts, sessions, the device grant, and the VRoid Hub flow as machines in the map host, against a scripted provider | No valid token, no commit; a device code expires; two providers end on one account | A forged token; a stopped clock; a second account is made | Being built, not landed: sessions, map login by session token, the device grant, and the flows of both providers. Tested in the simulator only, against scripted providers. Two suites were corrected and haven't run since, and none of its gates has run. It comes after the map host's repairs. See [the map host and accounts](where_the_work_stands.md#the-map-host-and-accounts) |
| `wire_contract_gate` | The AsyncAPI document held to the code in both directions | Every class, command, and operation number is in both | A dropped class; a widened field; a misspelt operation | Being built. The method exists: the map host's gate already holds its own wire document to its code in both directions. See [the wire as an AsyncAPI document](innovations_map_host.md#the-wire-as-an-asyncapi-document) |
| `documents_rewrite` | The pages in Quarto, with figures, checks, and a style guide | Every page renders as web, EPUB, and PDF, and the name scan is clean | A planted person's name is reported | Landed as tooling, a style guide, and a gate (`gates/documentation.sh`). The contract pages are built as a book as they are |
| `body_on_tick` | The VRM body seen by the bot and by a second participant | Each peer's feed holds the avatar and its parts within the stated distance of the oracle | A planted miss | Being built: bodies at every distance, legs, and hair, each on a branch of its own and checked without a window. Joined, two checks fail. Mire's newest file must not ship; after `players_on_tick`, `vrm_local`. See [legs](where_the_work_stands.md#legs) and [Mire and Maro](where_the_work_stands.md#mire-and-maro) |
| `voice_heard` | A participant hears another, placed at the speaker's head | The frame is heard by the oracle's listeners within the stated delay | With interest off, a far listener hears | Not started; after `speech_actor`, `engine_build`, `players_on_tick` |
| `build_and_party` | A build committed in its tick; the party follows the building | The build is in every halo-0 feed in its tick; the party's next point is where building happened | With the commit dropped, no feed shows the build | The authority's half is landed on the role, tested in the simulator only: a build committed and seen in its tick, the party's schedule, and the Like. There a build is a cube at a place, with no shape. What the party features is a tested function that nothing announces. The client's half is local previews: it doesn't ask the role for any of this yet |
| `shape_ir` | A shape as its operations: a program that evaluates a term of the [geometric IR](geometric_ir.md), meshes it, and bakes it to glTF | One term gives the same mesh, bit for bit, on two machines, and the file validates | A changed parameter gives the same bytes | Not started. The codes are fixed on a page and no program reads them. A build with a shape, the outer halos, and `build` content wait for it |
| `meshing_pen` | The tool in the hand that places and shapes a term | A piece shaped by the scripted hand is the term that was asked for | With the pen's tracking unbound, a piece still appears | Not started; after `shape_ir`, `build_and_party` |
| `outer_halos` | Halo 1 and beyond: a far crowd as a bounded number of impostors | Each ring is sent at its own rate and inside its budget, and halo 0 doesn't change | With aggregation off, a crowd exceeds the budget | Being built for people and cubes: beyond halo 0 each is sent by itself at the rate of its ring, so nobody disappears with distance. On `main` nothing beyond halo 0 is sent. A client that draws 2,000 people is checked without a graphics card, and misses its limit of time when some are near. See [the crowd](where_the_work_stands.md#the-crowd). The bounded number of impostors for a very large crowd isn't started; after `shape_ir` |
| `content_store` | Content published to object storage and fetched by the client with a plain GET, checked against its address | An object that was published is fetched, checked, and drawn | An object with one flipped byte is drawn | Not started, neither the publishing nor the fetch. It needs a bucket, which its owner must make. See [storage](storage.md#what-it-would-take) |
| `the_look` | The cel shader with global illumination, in tiers for each platform. See [client](client.md#the-look) | Its colors pass the checker, and each tier holds its frame time | A color outside the palette passes | Not started. Avatars are drawn with MToon |
| `overlay_and_friend` | Changing overlay with `LAYER`, and going to a friend. See [moving](moving.md) | A refused change moves nobody, and a jump ends beside the friend | With the rule removed, a locked overlay lets a person in | Entering an overlay is landed on the role, tested in the simulator only. No client asks for it. Going to a friend isn't started |
| `social_layer` | Nameplates, local chat, emotes, the live feed, and the density map. See [social](social.md) | Each reaches exactly the people it's for | With interest off, a far person gets a nameplate | Not started; after `players_on_tick`, `accounts` |
| `train` | The verb `TRAIN`: a role or a skill that advances | An advance is committed once, and content gates it | With the gate removed, anybody advances | Not started; after `accounts` |
| `second_person_flat` | A second person in the flat client | Each of two clients sees the other move | With the relay stopped, the client says so | Two flat clients hand a cube over and see each other as bodies, with no person at either. No second person has tried it |
| `directory` | Zones as map objects; the client reads the map and joins the zone it names | The client joins the zone the map names | A map object that names no zone is refused | Being built; after `accounts`, `map_merge` |
| `front_door` | Landing page and documentation, user portal, staff portal; the certificate hash, rotated inside 14 days | The listener serves the hash of the certificate in use, which is under 14 days old | A certificate past 14 days fails the check | The documentation is landed. The user portal, the staff portal, and the check of the certificate's age aren't started; after `accounts`, `map_merge` |
| `outside_port` | Scripts reach outside through outbox and inbox rows and one granted port | An outbox row leaves through the granted port, once | Without the grant, nothing leaves | Not started; after `four_forms` |
| `inventory_store` | A person's inventory as rows on their account: things and logic | An entry is there after a restart; nobody takes from another's inventory | With the rule removed, they can | Being built; after `accounts`, `interfaces` |
| `reverb_actor` | Traced reverb as a recruited actor, traced again when a build commits | The description is a function of the committed geometry and the seed | A build the tracer ignores | Not started; after `voice_heard`, `build_and_party` |
| `script_in_3d` | Create and wire a script by hand; it runs | Three nodes and two wires on a cube: the committed effect equals the reference walk | A wire between ports of different types is accepted | Not started; after `build_and_party`, `four_forms` |
| `inventory_in_hand` | The inventory on the wrist: pull a thing or a script out, put one back | A pulled entry is in every halo-0 feed in its tick and still in the inventory | A tampered content address is drawn; an entry whose terms forbid giving is given | Not started; after `inventory_store`, `build_and_party` |
| `world_import` | One glTF scene with its script in as a world, and out again | The file validates against the pinned schemas and round-trips | A file that breaks a schema is accepted | Not started; after `build_and_party`, `four_forms` |
| `vrchat_in` | A VRChat-style avatar or package brought in and worn | It arrives as an inventory entry and is seen by a peer | A tampered package is accepted | Not started; after `body_on_tick`, `study_guests` |
| `sign_in_real` | One real sign-in with both providers on one account | The authority accepts the session | A forged token | Not started; after `accounts`, `front_door` |
| `deploy` | The front door on the public deployment | The editor's files are byte-identical; one command rolls back | A changed editor file passes the dry check | Landed for the documents, which are deployed beside the editor with a command that rolls back. The portals aren't started |
| `vrchat_out` | One avatar or prop out in a form that uploads. Nothing is uploaded by this work | The exported file passes the target's own checks | An entry whose terms forbid export is exported | Not started; after `world_import`, `study_guests` |
| `second_headset` | Two people in headsets | A look by hand, recorded | None: it isn't a gate and isn't averaged into a rate | Not started; after `second_person_flat`, a second device |
| `publish_documents` | The style guide and these pages published with the front door | The name scan is clean on what is published | A planted person's name is reported | Landed. The style guide and these pages are published, and the gate scans what is published |
| `write_behind` | Motion written behind in coalesced spans, one commit in flight for each island and every commit fenced by the lease; actions acknowledged after their commit; bounded catch-up, then slower time | In the simulator with faults on, the eight situations of "stays right when late" hold, no transaction outlives its stated timeout, and one seed gives one `Unseed` | Each situation's planted defect: coalescing off, skip-ahead, an early acknowledgment, an unbounded window, no lease read, no sequence check, a widened retry, a timeout taken as a failure, parts written over the rows | Landed on the role, tested in the simulator only: spans written behind and fenced by the lease. The guest's step isn't in it, and the retry limits aren't enforced. netphysd still waits for each commit |
| `distance` | The contract holds when participants are an ocean apart: New York with Tokyo, and London with Sydney. The relay's situations run again with a far participant, the client's checks run through a delayed link, and one test runs on real routes | In the simulator, with each route's typical and bad delay, jitter, and loss between a participant and the authority: the visibility verdict is unchanged, the pose error is within speed times the delay and the buffer, no action is acknowledged before its commit, nothing times out that shouldn't, and one seed gives one `Unseed`. On a delayed link: no outlier frame of 1800 at a typical delay, and a placement is pending for the round trip and the commit | An interpolation buffer too small for the jitter shows outlier frames; a wait set below the round trip times out; with the delay removed, the check says the link isn't delayed | The budget and the harness are landed, and half an hour was measured between six cities. Neither New York nor Sydney was measured. The delay between a participant and the authority isn't in the simulator yet, and nobody has used the client across an ocean |
| `presence_gate` | Pass the full presence gate | Bots see the oracle's peers every tick, on 8 of 8 seeds a level | Each planted defect is found on 8 of 8 | Being built: a judge of recordings, whose 19 planted defects are all caught. It hasn't given a verdict on the last build; after `players_on_tick`. See [the judge](where_the_work_stands.md#the-judge-of-who-sees-whom-and-its-film) |
| `character_publish` | Author and publish a character | The artifact round-trips by digest | A tampered chunk fails its verification | Not started; after `inventory_store`, `content_store` |
| `character_wear` | Wear the character in the world | Its player sees it in the headset, and so does a peer | An artifact that fails to verify isn't drawn | Not started; after `character_publish`, `body_on_tick` |
| `handover` | This table true to the end state | Every row's state matches what is on `main` | A row marked landed with no commit is reported | Being built: this table was checked against `main` on December 25, 2026. Its gate isn't written |

If time runs out, the cut is from the bottom of the table upward.

### Follow-up

A task is done when its gate passes and its control fails in the same run, not when it compiles. To run every
gate and print the table for a pull request, run `nix run .#gates`. A pull request that touches `editor/` also
needs the `editor` gate. A headset can't be driven by a gate, so the session itself is a look, by hand or by
the scripted stand-in, and what nobody could judge is written down as not judged.

What isn't landed is in the table, with its gate and its control. Read the states as they stand: a test in the
simulator isn't a person using the thing, and a task that's being built isn't on `main`.

A session in a real headset needs only the headset awake. It hasn't been run.

These items come from the earlier burn-down of the Commons layer. They aren't rows of the table, and none was
checked as closed, so they're carried as open:

- The reference game under `layers/vsekaiCommons/game/` has no client-facing QUIC port: a demultiplexer of
  server connections, with reliable and unreliable datagram lanes.
- A player's authority doesn't yet move between copies as its key crosses a range boundary while its session
  stays pinned. The codec of the simulation row landed; the atomic move of the Morton key under the owner lease,
  and the input queue, didn't.
- The cause of the wall at about 1,000 commits a second isn't measured. What remains is a harness pinned to
  cores, ruling out the bot's limit on open files and FoundationDB's ratekeeper, and then the player ramp.
- There are two files named `core.json`: the reference game's, at 20 ticks a second, and this contract's. Code
  reads each as "the contract". One should say that it's a game's numbers.
- A change to a persisted schema should ship a migration in the relational logic language. The first exercise
  is a version byte on the entity row, which has none.

Two items of that burn-down were replaced. The client project exists and meets the authority (`client_flat`).
Hiding a recovery by dead reckoning in the client was replaced by the tick page's rule that time stops at the
bound. See [A database stall](tick.md#a-database-stall).

## Pages

Each page has one subject, and says at its top what it covers and what to read first. A page marked "Decided,
not yet built" holds decisions, not a description of what runs.

- [verbs](verbs.md): the closed set the core is made of, and the six verbs.
- [where the work stands](where_the_work_stands.md): what is parked on branches, piece by piece, and the open questions.
- [world](world.md): the one world, how it starts, its overlays, and the migration path.
- [overlays](overlays.md): the one definition of an overlay, for the world's strata and for a map laid over
  another.
- [moving](moving.md): the authority's movement, overlays, going to a friend, and where a player starts.
- [presence](presence.md): what every player sees, the halos, and the visibility check.
- [social](social.md): seeing everyone nearby, nameplates, local talk, roles, the live feed, and the density map.
- [tick](tick.md): the tick, what it guarantees when it's late, the FoundationDB limits, its stamps, and its
  capacity.
- [distance](distance.md): what two people an ocean apart experience at the contract's numbers, what must
  change, and how it's checked.
- [lockstep](lockstep.md): why a durable store can carry a real-time world, and the risks of the tick model.
- [build and party](build_and_party.md): SCULPT, the build loop, the party's schedule, and the Like.
- [party](party.md): the party as an event, what it features, and two proposals.
- [the geometric IR](geometric_ir.md): a shape as its operations, the factored primitive, and baking to glTF.
- [sustainability](sustainability.md): what is free, what is paid for, and the ladder a creation climbs.
- [logic](logic.md): the logic language in its four forms, and scripts made in 3D.
- [avatars and props](avatars_and_props.md): a participant's body, and the things in the world.
- [client](client.md): the native Godot client, flat first with a VR mode, its look, and what exists today.
- [atelier](atelier.md): the character atelier, its three parts, and the wire between the editor and its companion.
- [inventory](inventory.md): a person's things and logic.
- [voice](voice.md): speech and spatial audio as recruited actors.
- [identity](identity.md): accounts, providers, sessions, and a creator's circle and creator name.
- [directory](directory.md): the map as the directory of worlds, and zones.
- [front door](front_door.md): the landing site, the portals, and the certificates.
- [interop](interop.md): glTF, VRChat in and out, and files.
- [outside](outside.md): scripts that reach outside.
- [bots and players](bots_and_players.md): the one interface that both use.
- [the authority as actors](authority.md): what a full actor is, what isn't one yet, and the moves onto the
  recruited role.
- [gate](gate.md): how a step is judged.
- [hashing](hashing.md): BLAKE3, the digests other formats fix, and the FNV that is left.
- [limits](limits.md): the limits the design sets on itself, and the limits of what runs today.
- [notes on the design](design_notes.md): notes that explain a choice and bind nothing.
- [changelog](changelog.md): what changed in these pages, and when.
- [prior art](prior_art.md): what the organisations' other public repositories already hold, by area, with
  a list of every one.
- [inventory of experiments and innovations](innovations.md): what exists in this repository, where it is, its
  state, and how it is proven. Its pages are listed at its top.
- [PROTOCOL.md](PROTOCOL.md): the front page of the wire, with its own pages.

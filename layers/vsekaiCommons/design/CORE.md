# The V-Sekai Commons core (v1)

Build anything in one shared world. You make it from this core, because the core is what the gate can judge.

The theme, the art, the avatars, and what people build are yours. A small layer underneath is fixed: one shared
3D world, players who see each other, and one committed action that the authority decides. The set is closed.
Anything that isn't listed is invalid, and numbers are append-only and never reused. For byte layouts, see
[PROTOCOL.md](PROTOCOL.md). For the numbers, see [`core.json`](core.json).

This document gives the plan on one sheet, and then one line for each page of the contract.

## The plan

The plan fits on one sheet. Rewrite it when a task lands; don't add to it. It's current as of December 24, 2026.

Funding for this work ends on December 25, 2026. What isn't reached by then stays in the table below with its
gate and its control, so the table is the handover.

### Background

Atelier is a place where people build in one shared, persistent world and are present in it together. It has
three parts:

- The authority is netphysd on this FoundationDB fork. It holds the world and decides it.
- The client is a native Godot export with a flat mode and an OpenXR mode. The Steam Frame is its first
  headset. Its project will be `client/`, brought in from `V-Sekai-fire/hidama-cube-sandbox`.
- The web editor and its companion, in `editor/`, author characters today. Authoring in the client replaces
  them. There's no web client.

### Current condition

- An island in play ticks 30 to 40 times a second. The target is 64.
- The wire carries props and commands only: the classes `CLASS_PROP` and `CLASS_COMMAND`, and the operations
  GRAB, TAKE, STATE, and RELEASE. No player is on the tick, so a bot stands where its one cube is.
- Each session receives only the cubes in its player's halo 0. The feed gate and the visibility gate run on a
  live netphysd and pass on `main`.
- A native client speaks the wire in its own repository and passes headless tests. It has no OpenXR code, and
  there's no `client/` project in this tree.
- There's no voice, no account, no inventory, and no script made in the world. Nothing lowers a glTF
  interactivity graph to a guest.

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

### Analysis

Four causes hold the gap open:

- The server knows cubes, not people, so presence has nothing to relay.
- Each tick waits on its own FoundationDB commit, so the commit's latency caps the rate, and a late tick is
  slow without saying so.
- The client isn't in the tree and has no headset mode, so nothing a person in a headset does reaches the tick.
- The authority is a program of its own, not actors on a recruited role, so new work has no role to join.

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
  mailboxes, state in FoundationDB rows, and no thread, lock, private loop, or wall-clock read.
- No FNV hashing. Every hash this work adds or touches is BLAKE3. A format that fixes another digest by its
  own specification keeps it.
- Documentation goes to `main` as the work goes. A task's page is on `main` before its code starts.
- The first session runs on the authority as it is, with the body as three held cubes. Sign-in is gated
  against a scripted provider. The server owns sound positions and traced reverb, and the client does the last
  head-tracked step. The authority stays on a desk beside the headset.

The table is the queue. A state is one of ready, taken, landed, or cut. "Ready after" names what must land
first. A cut task keeps its row.

| Task | What it is | Gate | Planted control, which must fail | State |
| --- | --- | --- | --- | --- |
| Step 1 | Land the feed and visibility gates | The granted client sees its feed, and its GRAB commits | An ungranted player commits nothing | Landed |
| Step 2 | Give each session its own halo 0 | On a live netphysd, every bot sees exactly the players within 50 m | With interest off, every viewer sees too much | Landed |
| `plan` | This sheet on `main` | Every task is a row with a gate, a control, and a state | A row with an empty cell is reported | Landed |
| `split` | The two documents divided into one-subject pages | Every old line is in exactly one page, and every link resolves | A planted dangling link is reported | Landed |
| `tick_page` | The tick redesigned on its page: a late tick degrades and doesn't break | Every link resolves, `core.json` parses, and the commit and lease rules hold in a small model | A planted dangling link is reported; each rule removed from the model breaks it | Landed |
| `study_engine`, `study_guests`, `study_uro`, `study_logic`, `study_rest`, `actor_audit` | Reading the prior art and the four authority files. Not counted as progress | The first task that uses a finding works | That task's own control | Taken |
| `stand_ins` | A scripted head and hands for OpenXR, a scripted second client, a scripted sign-in provider | The session check runs with no person present | With the script stopped, the check reports no participant | Taken |
| `live_desk` | A cluster, the authority, a seeded zone, and a bot on one desk | The feed gate passes against it | An ungranted player commits nothing | Taken |
| `client_flat` | The client in `client/`, on the engine build it already works with, flat | The play-through connects, grabs, and sees the bot's cube move | With the relay stopped, the client says so | Taken |
| `map_merge` | The map host's integration and typed arguments, merged | Its suites and its contract gate pass on the merged head | Each suite's planted control | Taken |
| `headset_bot` | The client in OpenXR with a bot; head and hands as three held cubes; driven by the scripted stand-in and recorded | The recording shows the bot, and the bot's feed holds the three cubes | With the bot stopped, the check reports no peer | Taken |
| `engine_build` | One engine build with speech, spatial audio, and the lasso | The flat play-through passes on it | With the relay stopped, the client says so | Ready after `study_engine` |
| `vrm_local` | A VRM on the player, with spring bones and capsule colliders, that follows head and hands | Head and hand bones are within the stated distance of the scripted poses | With tracking unbound, the check fails | Ready after `client_flat` |
| `no_fnv` | A scan that fails on FNV, against an allowlist that only shrinks; BLAKE3 in the tree, checked against the reference known answers | The scan finds no FNV name or constant beyond the allowlist, and the header gives every known answer | A planted FNV use is caught; one changed bit in an expected digest is accepted | Landed: the gate and BLAKE3. 87 lines of FNV in 26 files remain. See [hashing](hashing.md) |
| `actor_scan` | The thread scan extended to `fdbserver/netphys/` and the load client | The scan reports only what the audit lists | A planted thread is caught | Ready after `actor_audit` |
| `interfaces` | Numbers reserved once, and each seam fixed in its page. Not counted as progress | Every reserved number is in `core.json` and in one page | A number reserved twice is reported | Ready after `split` |
| `pointing` | The lasso, and a 3D hit mapped to a 2D point on a panel; a nearest-target pick if the build is late | A pointer aimed a few degrees off selects the intended target; a panel hit gives the expected point | With the lasso off, a near-miss selects the wrong target; a flipped axis | Ready after `engine_build` or `client_flat` |
| `authority_on_role` | The tick, leases, interest, and relay as actors on the recruited island-authority role, one responsibility at a time | The feed and visibility gates pass on the role; one seed gives one `Unseed` with faults on; a killed role is recruited again | With recruitment off, sessions don't resume | Ready after `interfaces`, `actor_audit` |
| `bots_as_actors` | The load bots as participants on the public wire, as actors | Committed state and every feed are the same whether inputs come from a client or a script | A bot-only field, a bot-only route, and a branch on kind are each caught | Ready after `actor_audit` |
| `players_on_tick` | `avatar`, `tracked_part`, and MOVE in the authority and the client | The vis-check equals the oracle, and one seed gives one `Unseed` | A position sent by a client; a planted miss | Ready after `interfaces`, `authority_on_role` |
| `speech_actor` | The speech actor on a recruited role, hosting the voice guest and forwarding within halo 0 | A speaker's frames reach exactly the listeners the oracle names; a killed role is recruited again | With interest off, a far listener hears; with recruitment off, voice stays down | Ready after `interfaces`, `study_guests` |
| `four_forms` | One script in GuestRV, gdrel, glTF interactivity, and shrubbery | The script answers the same questions in each form | A swapped edge in the graph; a dropped rule in gdrel; a changed instruction in the guest | Taken. Landed: one script gated in three forms (gdrel, glTF interactivity, shrubbery). The GuestRV form is not built. See [logic](logic.md) |
| `accounts` | Accounts, sessions, the device grant, and the VRoid Hub flow as machines in the map host, against a scripted provider | No valid token, no commit; a device code expires; two providers end on one account | A forged token; a stopped clock; a second account is made | Ready after `interfaces`, `study_uro`, `map_merge` |
| `wire_contract_gate` | The AsyncAPI document held to the code in both directions | Every class, command, and operation number is in both | A dropped class; a widened field; a misspelt operation | Ready after `interfaces` |
| `documents_rewrite` | The pages in Quarto, with figures, checks, and a style guide | Every page renders as web, EPUB, and PDF, and the name scan is clean | A planted person's name is reported | Taken |
| `body_on_tick` | The VRM body seen by the bot and by a second participant | Each peer's feed holds the avatar and its parts within the stated distance of the oracle | A planted miss | Ready after `players_on_tick`, `vrm_local` |
| `voice_heard` | A participant hears another, placed at the speaker's head | The frame is heard by the oracle's listeners within the stated delay | With interest off, a far listener hears | Ready after `speech_actor`, `engine_build`, `players_on_tick` |
| `build_and_party` | A build committed in its tick; the party follows the building | The build is in every halo-0 feed in its tick; the party's next point is where building happened | With the commit dropped, no feed shows the build | Ready after `players_on_tick` |
| `second_person_flat` | A second person in the flat client | Each of two clients sees the other move | With the relay stopped, the client says so | Ready after `players_on_tick` |
| `directory` | Zones as map objects; the client reads the map and joins the zone it names | The client joins the zone the map names | A map object that names no zone is refused | Ready after `accounts`, `map_merge`, `client_flat` |
| `front_door` | Landing page and documentation, user portal, staff portal; the certificate hash, rotated inside 14 days | The listener serves the hash of the certificate in use, which is under 14 days old | A certificate past 14 days fails the check | Ready after `accounts`, `map_merge` |
| `outside_port` | Scripts reach outside through outbox and inbox rows and one granted port | An outbox row leaves through the granted port, once | Without the grant, nothing leaves | Ready after `four_forms` |
| `inventory_store` | A person's inventory as rows on their account: things and logic | An entry is there after a restart; nobody takes from another's inventory | With the rule removed, they can | Ready after `accounts`, `interfaces` |
| `reverb_actor` | Traced reverb as a recruited actor, traced again when a build commits | The description is a function of the committed geometry and the seed | A build the tracer ignores | Ready after `voice_heard`, `build_and_party` |
| `script_in_3d` | Create and wire a script by hand; it runs | Three nodes and two wires on a cube: the committed effect equals the reference walk | A wire between ports of different types is accepted | Ready after `build_and_party`, `four_forms`, `pointing` |
| `inventory_in_hand` | The inventory on the wrist: pull a thing or a script out, put one back | A pulled entry is in every halo-0 feed in its tick and still in the inventory | A tampered content address is drawn; an entry whose terms forbid giving is given | Ready after `inventory_store`, `build_and_party`, `pointing` |
| `world_import` | One glTF scene with its script in as a world, and out again | The file validates against the pinned schemas and round-trips | A file that breaks a schema is accepted | Ready after `build_and_party`, `four_forms` |
| `vrchat_in` | A VRChat-style avatar or package brought in and worn | It arrives as an inventory entry and is seen by a peer | A tampered package is accepted | Ready after `body_on_tick`, `study_guests` |
| `sign_in_real` | One real sign-in with both providers on one account | The authority accepts the session | A forged token | Ready after `accounts`, `front_door`, `stand_ins` |
| `deploy` | The front door on the public deployment | The editor's files are byte-identical; one command rolls back | A changed editor file passes the dry check | Ready after `front_door`, `stand_ins` |
| `vrchat_out` | One avatar or prop out in a form that uploads. Nothing is uploaded by this work | The exported file passes the target's own checks | An entry whose terms forbid export is exported | Ready after `world_import`, `study_guests` |
| `second_headset` | Two people in headsets | A look by hand, recorded | None: it isn't a gate and isn't averaged into a rate | Ready after `second_person_flat`, a second device |
| `publish_documents` | The style guide and these pages published with the front door | The name scan is clean on what is published | A planted person's name is reported | Ready after `documents_rewrite`, `deploy` |
| `write_behind` | Motion written behind in coalesced spans, one commit in flight for each island and every commit fenced by the lease; actions acknowledged after their commit; bounded catch-up, then slower time | In the simulator with faults on, the eight situations of "stays right when late" hold, no transaction outlives its stated timeout, and one seed gives one `Unseed` | Each situation's planted defect: coalescing off, skip-ahead, an early acknowledgment, an unbounded window, no lease read, no sequence check, a widened retry, a timeout taken as a failure, parts written over the rows | Ready after `authority_on_role` |
| `presence_gate` | Pass the full presence gate | Bots see the oracle's peers every tick, on 8 of 8 seeds a level | Each planted defect is found on 8 of 8 | Ready after `players_on_tick` |
| `character_publish` | Author and publish a character | The artifact round-trips by digest | A tampered chunk fails its verification | Ready after `inventory_store` |
| `character_wear` | Wear the character in the world | Its player sees it in the headset, and so does a peer | An artifact that fails to verify isn't drawn | Ready after `character_publish`, `body_on_tick` |
| `handover` | This table true to the end state | Every row's state matches what is on `main` | A row marked landed with no commit is reported | Ready after everything that ran |

If time runs out, the cut is from the bottom of the table upward.

### Follow-up

A task is done when its gate passes and its control fails in the same run, not when it compiles. To run every
gate and print the table for a pull request, run `nix run .#gates`. A pull request that touches `editor/` also
needs the `editor` gate. A headset can't be driven by a gate, so the session itself is a look, by hand or by
the scripted stand-in, and what nobody could judge is written down as not judged.

## Pages

Each page has one subject, and says at its top what it covers and what to read first. A page marked "Decided,
not yet built" holds decisions, not a description of what runs.

- [verbs](verbs.md): the closed set the core is made of, and the six verbs.
- [world](world.md): the one world, strata and layers, and the migration path.
- [presence](presence.md): what every player sees, the halos, and the visibility check.
- [tick](tick.md): the tick, what it guarantees when it's late, the FoundationDB limits, its stamps, and its
  capacity.
- [build and party](build_and_party.md): SCULPT, the build loop, and the party that follows building.
- [logic](logic.md): the logic language in its four forms, and scripts made in 3D.
- [avatars and props](avatars_and_props.md): a participant's body, and the things in the world.
- [inventory](inventory.md): a person's things and logic.
- [voice](voice.md): speech and spatial audio as recruited actors.
- [identity](identity.md): accounts, providers, and sessions.
- [directory](directory.md): the map as the directory of worlds, and zones.
- [front door](front_door.md): the landing site, the portals, and the certificates.
- [interop](interop.md): glTF, VRChat in and out, and files.
- [outside](outside.md): scripts that reach outside.
- [bots and players](bots_and_players.md): the one interface that both use.
- [gate](gate.md): how a step is judged.
- [hashing](hashing.md): BLAKE3, the digests other formats fix, and the FNV that is left.
- [limits](limits.md): the limits the design sets on itself, and the limits of what runs today.
- [notes on the design](design_notes.md): notes that explain a choice and bind nothing.
- [PROTOCOL.md](PROTOCOL.md): the front page of the wire, with its own pages.

# Decide CORE.md and reach a headset session by 25 December 2026

## Context

You asked for the minimal critical path, on FoundationDB actors, to: you in XR on the Steam Frame, in a
multiplayer world with worlds, avatars and props, logic as visual script, I/O, presence first, glTF and VRChat
interop, and sign-in through at least one identity provider. Work is funded to 25 December 2026 and not after.
Today is the 23rd, so about a day and a half of agent work remains.

Your decisions so far:

- Done means a **headset session first**, streamed from this PC, even if hand-run and ungated.
- Second participant in order: **bot, then a second person flat, then a second headset**.
- First session: a **VRM avatar with spring bones and capsule colliders on head and hands**, interacting with
  the **cube sandbox**, with **world and logic import**, and **logic you can interact with in 3D**. **Voice**
  works, built from our prior art (voice as FoundationDB actors, and the engine's `dev/speech` branch).
- Transport: **WebTransport unreliable datagrams**, with an **HTTP/1.1 landing site** that serves the
  certificate hash, certificates rotated inside the **14-day** limit, and the three faces the SOC 2 description
  names: **landing page and documentation, user portal, staff portal**.
- Game loop: **the party as a result of the build loop**.
- Visual script: **the logic language in its four forms: GuestRV, gdrel, glTF interactivity and kanren (which
  means the shrubbery form)**,
  and scripts must be **creatable in 3D**.
- The **map host is on the path** as the world directory.
- VRChat: **avatars in, content out**. I/O: **scripts reach outside, files in and out, body and devices**.
- Identity: **GitHub and booth.pm (through pixiv / VRoid Hub) on one account**.
- Paused work (map-host integration, typed arguments, documentation and publication): **finish in parallel**.
- What gives way last: you left it to me. My order: being there together (with voice), then building together,
  then sign-in, then interop.

## What the survey found

- **A client already speaks the wire.** `V-Sekai-fire/hidama-cube-sandbox` (MIT, pushed 20 December): native
  Windows Godot client, WebTransport over picoquic, headless tests. It has no OpenXR code yet.
- **The authority already relays held cubes per session** (`fdbserver/netphys/NetphysInterest.h`), and bots
  exist (`tools/netphys_loadclient.cpp --roster`). The wire has props and commands only
  (`NetphysWire.h`); no avatar, tracked part or MOVE.
- **Sign-in prior art:** `V-Sekai-fire/contract-zone-backend` (Elixir, MIT): GitHub, Discord and Google by
  authorisation code, several providers on one account, and a **device grant** that suits a headset.
- **VRoid Hub sign-in prior art** (the pull request you pointed to, `V-Sekai/uro` #122, open and unmerged since
  August 2025, 408 lines): a VRoid Hub strategy (`lib/uro/oauth/vroid.ex`: `hub.vroid.com`, authorisation
  code, `X-Api-Version: 11`, scope `default`, account read from `/api/account`), a small patch to the OAuth
  library so that header is sent, and a native-app flow (`/api/v1/login/native/:provider`) where the app opens
  a browser and receives the access token on a `127.0.0.1` port, so the client can then ask VRoid Hub for the
  person's avatars. Its own warnings: the token is exposed to anything listening on that local port; VRoid
  gives no e-mail, so a placeholder is used; other providers are barred from that flow until checked.
- **Avatars:** `V-Sekai-fire/godot-vrm`, the organisation's own fork, as you corrected (not `V-Sekai/godot-vrm`):
  spring bones, colliders. MToon shaders. **VRChat in:**
  `V-Sekai/unidot_importer`, `V-Sekai-fire/udon2godot`. **VRChat out:** avatar converters only, through Unity.
- **Visual script:** nothing lowers `KHR_interactivity` yet. The logic language, `RelEngine.h`,
  `FlowRVKanren.h` and the map guest's rule call exist and are gated.
- **I/O:** an outbound HTTPS post under a grant exists (`NetphysMetricsPost.h`); casync is in `contrib/fz`.
- **glTF 2.1:** you gave the source: the `draft-2.1` branch of `KhronosGroup/glTF`. Read on 23 December: its
  head is commit `8f63bfc62dd12d242f7c77944191725e4086785f` (8 December 2026), 50 commits ahead of the main
  branch, adding `specification/2.1/` with the specification text, an object model document and a full set of
  schemas. From the file list and commit subjects only (I have not read the specification text yet), the
  draft adds or changes: external assets with an expected scene graph, file entries and file aliases, a third
  binary container version, unique ids as a subject of their own, a node bounding volume, animatable node
  visibility, promotion of existing extensions into the core, gaps allowed in indexed attribute semantics,
  refined accessor bounds, and the deprecation of multiple scenes. It is a draft and still moving.
  **Pinned for this work at that commit.** Interop means: files we write validate against that commit's
  schemas, and files we read are accepted when they do. The pin is recorded in `interop.md` with its date, and
  moving it is a deliberate step.
  What it likely means for the path, to be confirmed by reading the text inside the first step that uses it:
  external assets are the natural form for a world that refers to props, avatars and scripts by content
  address rather than embedding them, which is how the inventory and the map already think; unique ids give
  nodes a stable name for scripts and wires to point at; the object model is what interactivity graphs address
  when they read or set a property; node visibility and bounding volumes serve interest and the halos. The
  interactivity graphs themselves are an extension, not part of the 2.1 core as far as the file list shows:
  which revision of that extension to pin is read from the same repository in the same step.
- **Not yet read:** private repositories of `V-Sekai-fire`; the engine's `dev/speech` branch; the voice-as-actors
  prior art; the SOC 2 description.

## Honest scope

Only two things are safely inside the time: the client in the tree running flat, and you in the headset with a
bot. Everything else gets the thinnest slice that proves the path, in the order above, and what isn't reached
is written into CORE.md as a step with its gate, not dropped silently. A headset can't be driven by a gate, so
the session itself is a look, by hand.

## Documentation goes to `main` as the work goes, not at the end

As you require. The repository's rule already allows it: commit and push straight to `main`, no pull request
needed.

- **First push, before any code:** the decided plan. `layers/vsekaiCommons/design/CORE.md`'s "The plan"
  rewritten from this file (goal, steps, gates, controls, states true as of that hour), with the decisions you
  made today, pushed to `main` at once. No person's name and no internal infrastructure name in it.
- **Then with every step, in the same push or before it:** what the step changes in the contract goes into
  CORE.md, PROTOCOL.md, `core.json` and the AsyncAPI document when the step starts (what is being built and
  how it will be gated), and its state line is updated when it lands or is cut. A step whose document isn't on
  `main` isn't started.
- **Documentation commits are separate from code commits** and touch only documentation, so they can go to
  `main` immediately without waiting for a build. Code follows by its own route: direct to `main` when its
  gate passes, or a branch while it doesn't.
- **Each track's subagent writes its own section and hands me the commit;** I push to `main` so two tracks
  never push over each other, rebasing on `main` each time. Pushes use the desk's GitHub App token, never
  printed.
- **What is true goes in, including what failed:** a step that was tried and didn't work is recorded with
  what was seen, so the document on `main` is the handover for whoever continues after the 25th.
- **Format now, format later:** these go to `main` as the Markdown the tree has today. The Quarto rewrite
  (Track D) is on a branch based on an older `main`; it is rebased over these changes when it lands, not the
  other way round, so documentation never waits on it.
- **Gates for documentation-only pushes:** none are required by the tree for these paths; one known side
  effect is that `.#tidepool-fire` takes this directory as source, so its derivation changes until that
  source set is narrowed (in Track D).

## CORE.md and PROTOCOL.md are divided: one subject, one page

As you directed. Two large documents become a set of small ones in `layers/vsekaiCommons/design/`, each short
enough to read in one sitting and owned by one track, which also stops parallel tracks colliding in one file.

- **`CORE.md` stays, and becomes the front page:** the plan on one sheet, then a one-line entry per page.
  Nothing else. `AGENTS.md` says CORE "opens with the plan on one sheet"; that stays true.
- **`PROTOCOL.md` stays as the front page of the wire:** conventions that hold everywhere (byte order, units,
  numbering rules) and a one-line entry per wire page.
- **Contract pages** (snake case names): `world.md` (the one world, strata and layers), `presence.md` (what
  every player sees, halos, the visibility check), `tick.md` (the tick, cost, capacity), `verbs.md` (the six
  verbs), `build_and_party.md` (the build loop, SCULPT, the party that follows it), `logic.md` (the logic
  language in its four forms, and creating scripts in 3D), `avatars_and_props.md`, `inventory.md` (a person's things and logic), `voice.md` (speech and
  spatial audio as recruited actors), `identity.md` (accounts, providers, sessions), `directory.md` (the map as
  world directory, zones), `front_door.md` (landing site, portals, certificates), `interop.md` (glTF, VRChat in
  and out, files), `outside.md` (scripts reaching outside), `gate.md` (how a step is judged), `limits.md`
  (design limits and current limits), `design_notes.md`.
- **Wire pages:** `transport.md` (WebTransport datagrams and streams, the WebSocket fallback),
  `entity_packet.md`, `commands.md`, `guest_calls.md` (the guest call interface), `content_format.md`,
  `geometry_codes.md`, plus `asyncapi.yaml` as the machine-read form of all of them.
- **Rules for the split:** one subject per page; a page opens by saying what it covers and what to read
  first; a term is defined on one page and linked from the others; a number lives in `core.json` or the code
  and one page states it; no page restates another. A page that passes about 150 lines is split again.
- **Nothing is lost and nothing dangles:** the first split is a move, not a rewrite: every section of the two
  documents goes to exactly one page, checked by a table of old heading to new page in the commit message and
  by a script that confirms every old line is present in some new page. Every reference to a heading of
  `CORE.md` or `PROTOCOL.md` from `AGENTS.md`, `core.json`, `CITATION.cff`, other notes and code comments is
  listed; references in Markdown and JSON are updated in the same commit; references in C++ comments are left
  pointing at `CORE.md`/`PROTOCOL.md`, which still exist and link onward, so no source file changes and
  nothing rebuilds for the split. A link check with a planted dangling link runs before the push.
- **Order:** the split is the second push to `main`, right after the plan itself, so that every later step
  writes into its own small page. New subjects from today's decisions (voice, identity, directory, front door,
  logic in four forms) start as new pages rather than growing an old one.
- **The same is done for `fdbserver/spatial_fabric/design/`** only where the directory work adds to it; its
  stock notes are already one subject per file.
- **The Quarto rewrite** follows this layout when it is rebased: one `.qmd` per page, which is also the
  natural chapter list for the website, EPUB and PDF.

## How the work is scheduled: eager work stealing, sized by Amdahl's law

As you require. The time left is fixed, so what limits the result is the part of the work that can't run in
parallel. The schedule is built to make that part as small as possible and to keep every worker busy.

- **One queue of ready tasks.** The steps below are cut into tasks small enough to finish in about an hour,
  each with what it needs before it can start, its own page of documentation, and the files it owns. A task is
  ready when its needs are met. The queue is kept in the plan table of `CORE.md` on `main` (state: ready,
  taken, landed, cut), so it is also the public record.
- **Eager stealing.** A subagent that finishes, or is blocked for more than a few minutes on a build, a
  credential or a person, reports and immediately takes the next ready task, from any track, rather than
  waiting for its own track. I start new subagents as soon as tasks are ready and never hold one idle to keep
  tracks tidy. Blocked work is put back in the queue with what it is waiting for.
- **Shrinking the serial part (Amdahl):** the things only one worker can do at a time are named and kept
  short:
  - *Pushing to `main`:* only I push, in small documentation and code commits, rebased each time; workers hand
    me commits. Dividing the documents into pages (above) is what keeps these from conflicting.
  - *Shared files:* `NetphysWire.h`, `core.json`, `flake.nix` and `asyncapi.yaml` are each owned by one task
    at a time; numbers (classes, commands, guest calls) are reserved up front in one early commit, so parallel
    tasks never fight over the next free number.
  - *Interfaces first:* each seam between tracks (the packet classes, the session token, the audio
    description, the map-object-to-zone reference, the graph storage format) is fixed in its page and the
    AsyncAPI document before the code on either side, so both sides are written at the same time against the
    page, with a scripted stand-in for the other side.
  - *Builds:* the long engine build and the cold fdbserver build are started first and exactly once each;
    everything that can be tested without them (Lean models, client scripts, documents, simulator suites on an
    existing build) is ordered ahead of what can't.
  - *You:* anything that needs your hands or your accounts (the headset, a second person, an application
    registration, a 1Password approval, a paid change on Fly) is collected and asked for in one batch as
    early as it is known, never discovered at the end of a chain.
- **Each worker is isolated:** its own worktree and its own WSL clone and build directory, never the gate
  runner's clone (the mistake of this afternoon), so stealing a task never disturbs another worker's run.
- **The limit is the machine, not the number of agents.** This desk has 8 cores and was at twice its capacity
  today. Compiling tasks are capped so that builds don't starve each other (two heavy builds at once, four
  jobs each); reading, modelling and document tasks are not capped. If the queue has more ready build tasks
  than the machine holds, the ones on the path to the headset session go first.
- **Priority when stealing:** the session path first (client, headset, body, voice), then building and logic,
  then sign-in and the front door, then interop, then the paused work, with documentation for a task always
  ahead of its code.
- **What I report:** at each landing, the queue's state in one table: landed, running, ready, blocked and on
  what. You redirect by changing the order; I don't stop to ask between tasks.

## Running without you

As you asked, the plan is changed so that nothing waits for you. Approving this plan is the last thing it
needs from you. The rule from then on: **never block on the operator.** Where a task would have needed you, it
takes the default written here, records in `CORE.md` on `main` that it did, and goes on. You can overrule any
default afterwards; none of them is hard to reverse, except where marked.

**What replaces your hands**

- *The headset session.* The task `headset_bot` no longer needs you to wear the headset. The client runs in
  OpenXR on this desk under the PC's VR runtime, and a scripted head and pair of hands drive it: first through
  the organisation's own tool for driving OpenXR applications without a person (`interactor-xr-pilot`), and if
  that doesn't fit the runtime here, through the runtime's null or simulated device with poses played from a
  file. The session is recorded from the mirror view to the desktop (`Desktop\artemis-test`, as before) with
  the bot visible. If the Steam Frame is on and linked when the task runs, the same build shows in it; if it
  isn't, nothing fails. What an agent can't judge (comfort, whether presence is felt) is written down as not
  judged, and the one command that starts the whole session is left ready for when you put the headset on.
- *The second person.* A second flat client on this desk driven by scripted input stands in for the person.
  The second headset stays unreached unless a second device shows up in the runtime; it is recorded as such.
- *Applications and secrets.* Reading your 1Password item raises a prompt on your screen, so it is taken off
  the path. Sign-in is built and gated against a scripted provider in the simulator, and the service reads its
  client ids and secrets from the desk's secret store. If they are already there, or appear there at any time,
  the real sign-in task runs by itself; if not, `sign_in_real` is recorded as "built and gated, not exercised
  against the real provider: credentials not present". I will try the 1Password read once, without waiting: if
  no approval comes within a minute, the task moves on.

**What this plan's approval authorises, so I don't ask again**

- Pushing documentation and gated code straight to `main`, and pushing branches, with the desk's GitHub App
  token.
- Bringing the client and the named prior art into the tree with their licences, pinned in the one flake.
- Running a cluster, the authority, bots and clients on this desk; starting the PC's VR runtime; launching
  and driving the client and saving recordings to the desktop.
- Deploying the front door to the existing Fly app with the deploy-only token from the secret store, and
  setting that app to the two-core size you named, once the bundle's dry check passes. This is the one paid
  and public change: it ships the editor byte-identical plus the new pages, and the previous release is kept
  so it can be rolled back with one command, which I write into the page.
- Publishing the style guide and the design documents with it, with no person's name and no internal
  infrastructure name, under the scan that enforces that.
- Finishing the paused work and merging it when its gates pass.

**What stays off-limits without you**, so each is designed out rather than hit: anything needing the secret
store's root token or a 1Password approval beyond the one non-blocking try; creating new accounts,
applications or paid resources other than the size change above; revoking or issuing certificates beyond the
listener's own rotation under the right this desk already has; uploading anything to VRChat or any third
party; deleting branches, releases or data. Tasks that would need these stop at "ready to run by hand", with
the command written down.

**Defaults taken for decisions that were open**

| Decision | Default taken |
| --- | --- |
| glTF 2.1 draft | Pinned at `KhronosGroup/glTF` `draft-2.1`, commit `8f63bfc` of 8 December 2026; its schemas fetched at that commit as a fixed input of the one flake and used by the import and export checks. Where an importer we reuse only reads 2.0, the file is written as 2.1 and a 2.0 fallback is produced beside it, stated as such |
| Engine for the first session | The engine build the client already works with; the custom build replaces it when it passes the same play-through |
| Body before players are on the tick | Three held cubes, marked temporary |
| Spatial audio split | Server owns positions and traced reverb; the client does the final head-tracked step |
| Search row numbering, argument typing | As you already decided (from 0; by JSON type) |
| The SQL-to-Lean generator | Committed with a drift check and a pinned fetch of the stock source |
| Service transcription's attribution | Names the service repository it was written from |
| Source files with no copyright line | The nearest governing licence file is shown, stated as such; no C++ file is edited for it |
| Source paths in published pages | Text with path and line, not links into a private tree |
| Lottie player | Vendored locally with its licence, no content network |
| ThorVG | Its own derivation in the one flake |
| Authors of cited works | Kept: a citation is an attribution and passes through |
| PDF page | A4 with the design system's frame; revisited only if the margin check fails |
| Two-core size can't hold a cluster and the roles | Landing pages served statically from Fly; roles stay on this desk; numbers recorded |
| A task fails twice | Its thinnest slice is cut to a recorded finding, the worker steals the next task |
| Machine overloaded | Builds on the session path first; documentation and models continue; nothing waits idle |

**How I stop.** Not for questions. I stop when the queue is empty, when the model's allowance ends, or at the
end of 25 December, whichever is first, and before stopping I push the `handover` state to `main`: what
landed, what is running and where, what was cut and why, and the commands left ready for you.

## Every step is functional

As you require, by Gall's law (a complex system that works grows from a simple system that works) and the
agile manifesto (working software is the measure of progress). This changes how every task above and below is
cut, and it overrides the dependency table wherever the two disagree.

- **Start from the simplest whole thing that works, and never leave it.** The walking skeleton is: a cluster,
  the authority as it runs today, a bot, and the client seeing the bot move. That is the first thing built
  (`live_desk`, `client_flat`), and from then on the system always runs end to end.
- **A step is something a person or the stand-in can use when it lands,** not a layer, a study, an interface
  document or a half-converted part. Each task ends with the whole system started from one command and one
  more thing visibly working in it than before. If a task can't be cut to end that way, it is cut smaller
  until it can.
- **The session check runs after every landing.** One script starts the system and runs the scripted
  participant through everything that has landed so far (connect, see the bot, then each added ability in
  turn) and records it. A landing that breaks an earlier ability is reverted, not patched forward. The check
  is the same in the simulator where it can be, so it can gate.
- **No big-bang replacements.** Anything that replaces a working part runs beside it and takes over one piece
  at a time, with the old piece removed only after the new one has passed the same check:
  - *The authority as actors:* not one conversion. The recruited role takes over one responsibility per step
    behind the same wire (first relaying a session's cubes, then interest, then the tick with the guest, then
    leases), and after each the session check passes against it. The old program keeps serving whatever has
    not moved.
  - *Uro into the map host:* one flow per step, each usable when it lands: a session with a fixed test
    account, then GitHub by device grant, then VRoid Hub, then several providers on one account, then the
    zone registry, then listings.
  - *The engine:* the client keeps working on the engine it has; speech, spatial audio and the lasso each
    come in as their own step on top, each proven by the session check before the next.
  - *The documents:* divided by moving sections, with every page readable and every link resolving after each
    commit; the Quarto form replaces a page only when that page renders in all three formats.
- **Studies and interface pages are not steps.** Reading prior art and fixing a seam's numbers happen inside
  the first functional step that needs them, just before it, and are judged by that step working. The
  `study_*` and `interfaces` rows in the table are therefore not counted as progress, are kept as small as the
  next step needs, and none of them may be the only thing a worker delivers. Numbers are still reserved once,
  early, so parallel steps don't collide.
- **Thin and whole before wide.** Each ability first lands in its simplest form through the whole path
  (client, wire, authority, storage, and back to the other participant), then is widened: a body as held
  cubes before a VRM, a VRM seen only by you before one on the tick, voice forwarded before voice
  spatialised, direct sound before traced reverb, one node and one wire before a palette, a fixed starter
  inventory before a kept one, a test account before a provider.
- **Order by what a person in the headset gains next,** which is also what presence asks for: see someone;
  have a body; hear them; point and grab reliably; build something they see; gather where building happens;
  pull a thing from an inventory; make a script by hand and watch it run; keep what you made; be yourself
  (sign in); arrive through a front door; bring things in and take them out.
- **`main` always works.** Because every landing passes the session check, `main` can be started by the one
  command at any hour, which is what the handover relies on: whenever the work stops, what is on `main` is a
  working system plus a list of the next steps, not a set of parts.
- **What is reported** at each landing is what the stand-in can now do that it couldn't before, with the
  recording, not what was written.

## Three methods together: work stealing, Gall's law, frontier learning

As you require, all three, each doing a different job:

- **Gall's law decides what a step is:** the next small thing added to a system that already works.
- **Work stealing decides who does it and when:** any free worker takes any ready step.
- **Frontier learning decides whether it stays, and what is worth doing next:** a change is kept only if
  measured success rises, and the next step is the one where the system is failing most.

Frontier learning here follows the organisation's own rules for it:

- **Levels are abilities of the session; problems are seeds.** One level per thing a person does, in the
  order of "Every step is functional": see the other participant; have a body they see; hear them; point at
  and grab the intended thing; build something they see in the same tick; the party goes where building
  happened; pull an entry from the inventory; wire a script by hand and it gives the reference answers; keep
  something across a restart; sign in and act as yourself; enter by the directory; bring a file in and take it
  out unchanged. A problem is one scripted run of that ability under one seed, and the eight seeds are chosen
  to be eight different situations (two people on one tile and on two, across a zone boundary, a crowd at the
  party's point, a late joiner, packet loss on the datagrams, a role killed mid-action, a slow commit), not
  eight repeats.
- **Success is written before the run,** in the level's page on `main`, as numbers a script can check: the
  peer's pose is within a stated distance of the oracle within a stated number of ticks; the frame is heard
  by exactly the listeners the oracle names within a stated delay; the build is in every halo-0 feed in its
  tick; the intended target is selected; the answers equal the reference. Changing a threshold afterwards is
  reported as such.
- **Every level carries planted defects that must be found 8 of 8** (the controls already listed with each
  task: interest off, a client-sent position, a swapped edge, a forged token, a stale inverse and so on). A
  level whose defects aren't all found isn't calibrated, and results on it don't count.
- **A change stays only when frontier success rises.** A landing that raises no level's success out of 8,
  or lowers one, is taken back out, however much code it is. A partial result (say 5 of 8) is the frontier,
  not a pass: it is where the next worker goes.
- **Regret orders the queue.** For each level, regret is whether it has ever fully passed, less its current
  successes out of 8. Among the steps that are ready by dependency, workers steal the one that attacks the
  level with the highest regret, with presence levels breaking ties. So the dependency table says what *can*
  be done next and the frontier says what *should* be.
- **The real session is its own lane.** What the stand-in or you see in the actual headset is recorded
  beside the rates and never averaged into them.
- **Pinned and sealed.** Each round runs from a worktree at a commit, in the simulator where the level allows
  (one seed, one `Unseed`), with inputs frozen, so two workers' rounds can't disturb each other. This is the
  same isolation work stealing needs.
- **The record is a changelog on `main`,** one entry per round: the commit, the level table (successes out of
  8 per level, defects found), what was kept or dropped and why, and what the agent chose on its own. It is
  the handover: whoever continues reads the frontier and knows where to work.

How the three fit in one cycle: a worker steals the ready step with the highest regret; cuts it, by Gall's
law, to the smallest addition that leaves the system working; states the level and its success before
building; builds; runs the round; the change is kept if the frontier rose and the session check still passes,
dropped if not; the table and changelog are pushed to `main`; the worker steals again.

Cost, said plainly: eight seeds across several levels after every landing is machine time this desk is short
of. Rounds run in the simulator on an existing build wherever possible, only the levels a change can affect
are re-run at landing, and the full table is run at each wave's end. A level that can only be exercised with
the real client is run with fewer seeds and marked as such, not passed off as calibrated.

## Bots and players use one interface, and can't be told apart

As you require. There is one way into the world, and a bot uses exactly what a person's client uses. Nothing
on the authority, the wire or the front door knows or can find out which it is talking to.

- **One wire.** A bot opens the same WebTransport session, sends the same datagrams and streams, the same
  classes, commands and verbs, at the same rates and limits, and receives the same feed for its halo. There
  is no bot channel, no bot message, no bot flag, no field that only one kind fills in, and no shortcut that
  writes rows or calls the authority from inside. The AsyncAPI document has one participant; the gate fails if
  a message, field or route exists that only bots or only people use.
- **One way of being someone.** A bot signs in through the same routes and gets the same kind of session and
  account as a person, holds an inventory, owns what it builds, and is bound by the same rules in the logic
  language. Accounts used by bots are ordinary accounts; if operators need to know which accounts are
  automated, that is a fact kept in the staff portal about the account, never something the world or other
  participants' clients are told, and never something that changes what the authority does.
- **One body.** A bot has a head and hands on the tick like anyone, an avatar, a voice stream if it speaks,
  and is seen, heard, grabbed from and built beside exactly as a person is. The stand-in that drives the
  headset path, the scripted second client and the load bots are the same thing at different sizes: a
  participant whose inputs come from a script.
- **One code path on the authority.** No branch anywhere tests for a bot. A scan in the gate fails on such a
  test or on a bot-only entry point, with a planted control.
- **What changes in the plan:**
  - `bots_as_actors` becomes: the load client rebuilt as participants that speak the public wire through the
    same codec the client uses, driven by scripts, as Flow actors so they run in the simulator and on a real
    cluster. Its present roster shortcut and any direct access it has go away. Until that lands, today's bot
    is used for the first session and the page says so.
  - The scripted provider used to gate sign-in stands in for the provider, not for the participant: bots go
    through the flow like people. For load, accounts are made ahead through the same public routes.
  - Every frontier level is exercised through this one interface, so what the levels measure is what a
    person gets. A level can't pass by a path a person doesn't have.
  - The client and the bot share the protocol code: one implementation of the packet layouts, driven from the
    AsyncAPI document, used by both, so they can't drift apart.
- **Gates:** the authority's committed state and every other participant's feed are identical whether a given
  participant's inputs came from the client or from a script replaying the same inputs (one seed, one
  `Unseed`, both ways); a planted bot-only field, a planted bot-only route and a planted branch on kind are
  each caught; an observer given two recorded sessions, one driven by a person's inputs and one by a script
  with the same inputs, finds no difference on the wire beyond timing noise within the stated bounds.
- **Limit, said plainly:** "indistinguishable" is about the interface and what the system does, which I can
  build and gate. Whether a person watching a bot's behaviour can tell it isn't human is about how the bot
  acts, and is not something this plan claims.

## Another session owns the sandbox I/O

You told me on 24 December that another agent is working on the sandbox I/O. It is the peer session on this
desk named `scene-exporter-0-2-0`; its recent commits on `main` are the scene exporter work (up to `df04bbe`).
I have acknowledged it and told it what my workers touch.

- **Corrected by that session's own reply (24 December):** its scope is scene export only: the program
  `scene-bake` in `V-Sekai-fire/interactor-scene-bake-guest` (a call list in, a Godot `.scn` out, and back;
  released 0.3.0, the editor pins 0.2.0). It has no instruction to build the rest and asked that this be
  settled with the operator. So, unless the operator rules otherwise: the granted port for scripts, glTF,
  avatar, prop and world import and export, and body and devices are THIS plan's own tasks again
  (`outside_port`, `world_import`, `vrchat_in`, `vrchat_out`, the client's device work) and are not waiting on
  anyone. Scene export is consumed as that released program, its unreleased profiles are not depended on, and
  a `.scn` from someone else is treated as unsafe to open because it can carry scripts. The lines below are
  kept only for the collision rules; read "sandbox I/O" in them as "scene export".
- **Sandbox I/O is that session's.** My workers do not build a second one. The plan's I/O tasks change from
  "build" to "consume and join up":
  - `outside_port` (scripts reaching outside) waits for, and then uses, the interface that session provides;
    my part is only the rule that grants the port and the gate that nothing leaves without a grant.
  - File import and export (`world_import`, `vrchat_in`, `vrchat_out`, the inventory's "bring a file in")
    use its scene export and import path; my part is turning what arrives into inventory entries and
    committed builds.
  - Body and devices (tracking, hands, voice, haptics) stay with my workers in the client, unless that
    session says it covers them.
- **Until it answers** with its repository, branch, directories and interface, those tasks are not started;
  workers steal other ready steps instead. Nothing on the path to the headset session depends on them.
- **No collisions on `main`.** Only I push from my side, fast-forward only, rebasing onto whatever that
  session has pushed; I never push over it. If it works in `editor/`, `guests/`, `client/` or `flake.nix`, my
  workers treat those paths as its own and coordinate before touching them; the walking-skeleton worker is
  told this for `client/` and `flake.nix`.
- **In the documents,** the I/O page (`outside.md`, and the file parts of `interop.md`) says the interface is
  owned by that work and describes only what is agreed, not a design of mine.

## The tick, redesigned: a late tick degrades, it does not break

Raised by you on 24 December against `layers/vsekaiCommons/design/tick.md`: a late tick must not break the
system, and FoundationDB's strict serializability puts limits on what the tick may ask of it. The page today
says a late tick "is never made up", makes every tick wait on its own commit, and names no FoundationDB limit.

Your decisions: motion may be lost on a failover, bounded, and nothing else may; when behind, catch up a
little and then slow time; during a database stall keep moving and hold actions; and for state in memory,
"do whatever strict linearizability says".

**What strict serializability says, applied here**

- The committed rows are the only truth. Anything a participant is told *happened* (a build, an inventory
  change, an ownership change, a sign-in, a script's committed effect) is told only after its commit, and its
  order is the commit order (versionstamps), as in the map host's event log.
- One writer per island is what makes memory safe, and only the lease gives that. So the authority may keep an
  island's state in memory **only as a cache of what it has itself committed plus the motion it has not yet
  committed**, and only while every commit transaction reads the lease key and fails if it changed. A lost
  lease means the cache is thrown away and reloaded from the rows; it is never trusted again.
- Any decision that depends on rows another writer can change (rules, ownership, inventory, what a script may
  reach) is read **inside the transaction that commits its effect**, never from the cache, so it conflicts and
  retries if the other writer got there first.
- Motion is explicitly outside that guarantee, by your decision: it is a stream of the authority's current
  simulation, each datagram stamped with its tick and with the last tick known committed, so a client can
  tell shown from saved.

**The design**

1. *Two classes of effect.* **Motion** (poses, tracked parts, held and physics bodies): stepped, sent at once
   as unreliable datagrams, written behind. **Actions** (everything else): applied in a transaction,
   acknowledged after commit. The verbs page says which verb is which; SCULPT and its kin are actions.
2. *Write-behind, coalesced.* Commits are no longer one per tick. One commit is in flight at a time per
   island; while it is, later ticks accumulate, and the next commit writes only the latest value of each
   changed row for the whole span, with the span's first and last tick. A slow commit makes the next one
   wider, not the queue longer, so the cost of falling behind is bounded by the number of changed rows, not
   by the number of ticks.
3. *A bound on what can be lost.* The uncommitted span may never exceed a stated number of ticks (the
   durability window; proposed 250 ms, set in `core.json`). At the bound the island stops advancing its
   simulation until a commit lands: it slows, it does not run ahead of what it could lose.
4. *Fixed step, bounded catch-up, then slower time.* The simulation advances by tick number on a fixed step.
   Behind by up to a stated few ticks: extra steps are run without extra sends. Behind by more: the island's
   clock runs slower than real time and the heartbeat carries the island's time scale and its tick, so clients
   predict against the island's clock, not their own. No tick is skipped, so physics and tick-counting scripts
   stay exact; an overloaded island feels slow, never wrong. The line "a late tick is never made up" is
   removed.
5. *A ladder of degrading, in order, each step announced:* coalesce commits; lower the send rate of outer
   halos; stretch the sleep of quiet bodies; slow time; refuse new actions with a "busy" answer; and only
   last, stop accepting input. Each rung has a number in `core.json` and a gauge.
6. *A database stall* (a recovery of the transaction system, an overloaded cluster). Motion continues from
   memory inside the durability window, then time slows to a stop at the bound, with presence (positions
   held, voice) still relayed. Actions queue, bounded in count and age, and show as pending; past the bound
   they are refused. Nothing is acknowledged that is not committed.
7. *The lease under a stall.* The lease is renewed by committing. If commits stall for longer than the
   lease's term less a margin, the island stops acting on its own (no sends that claim authority, no
   actions) before the term can run out for anyone else, and on return it commits with the lease read: if it
   still holds it, it goes on; if not, it discards its cache and the new holder's rows are the world. The
   term and margin are stated against one clock (the open point from the audit on the time base is settled
   as part of this).
8. *Unknown commit results.* A commit whose outcome is unknown is retried safely because each write-behind
   commit carries its island, its span and a sequence number, and the transaction first reads the last
   committed sequence: already there means done. Actions carry their own request identity the same way (as
   the accounts work already does).
9. *Recovery and migration without re-reading every tick.* An island can be restarted or moved at any
   committed tick: the new holder reads the rows and continues from the last committed tick, and clients are
   told the tick they must discard motion after. "Re-step is stateless" is restated as "an island is
   restorable from its rows at any committed tick", which a gate proves by killing it.

**FoundationDB's limits, named in the page and kept by construction**

To be confirmed against this fork's own documentation and knobs when the page is written, not from memory:
a transaction lives about five seconds from its read version; a transaction is capped in size (ten megabytes,
with far smaller advised); keys and values are capped (ten kilobytes and a hundred kilobytes); commits are
ordered through one pipeline whose latency and throughput are shared by every island; a recovery pauses all
commits for a time; a commit can return "unknown". Consequences written as rules: a write-behind commit is
split across transactions when its changed rows near the size limit, each split still fenced by the lease; no
transaction is held open across a simulation step; nothing reads at a stale version to save a round trip
where the result feeds a committed decision; the number of commits per second an island makes is bounded and
independent of the tick rate, so adding islands spends a known share of the commit pipeline.

**What changes in the tree**

- `layers/vsekaiCommons/design/tick.md` rewritten to this, `world.md` ("re-step is stateless"), `verbs.md`
  (motion or action per verb), `limits.md`, `commands.md` and `entity_packet.md` (the heartbeat's time scale
  and committed tick), `core.json` (durability window, catch-up bound, ladder numbers, lease margin). Pushed
  to `main` first, as documentation, before code.
- The authority work already in the plan is built to this from the start: `authority_on_role` writes behind
  and fences each commit; `packaging/netphys-flow/sim/NetphysFlow.cpp` already keeps a commit in flight while
  the next tick steps and is the starting point. The old program is not changed for it; the page says which
  authority behaves which way.
- The task `commit_overlap` in the queue becomes `write_behind` with this definition.

**Gates, in the simulator, with fault injection on**

- A commit delayed by many ticks: no tick is skipped, the span coalesces, the next commit's size is bounded by
  changed rows (control: coalescing off, the queue grows without bound).
- Overload: time slows by the stated scale and the heartbeat says so; a tick-counting script counts exactly
  (control: skip-ahead planted, the count is wrong).
- A database stall longer than the durability window: motion stops at the bound, actions queue and none is
  acknowledged before its commit (control: an acknowledgement sent before commit is caught).
- Kill the authority mid-span: after restart the world equals the last commit, the motion lost is within the
  window, and no acknowledged action is missing (control: window set to unbounded, loss exceeds the bound).
- Two holders: a second authority takes the lease during a stall; the first one's late commit fails on the
  lease read and changes nothing (control: the lease read removed from the commit, both write).
- Unknown commit result injected: nothing is applied twice (control: the sequence check removed).
- One seed gives one `Unseed`, twice, across seeds.

Frontier levels gain one: "stays right when late", with the eight situations being these faults.

**Said plainly:** this is a change to the core contract and to the longest chain of the plan. In the time
left, what can land is the pages on `main`, the model of the commit and lease rules small enough to check
(a Lean or simulator model of write-behind with fencing and its controls), and the first relay move written
this way. The old program keeps its present behaviour until its responsibilities have moved.

## Dependency order

As you asked: the tasks sorted by what each needs. This order governs; the tracks further down only describe
each task. A task is ready the moment everything in its "needs" column has landed, and any free worker takes
it. Tasks in one wave need nothing from each other and run at the same time.

| Wave | Task | What it is | Needs |
| --- | --- | --- | --- |
| 0 | `plan` | The decided plan pushed to `main` in `CORE.md` | nothing |
| 0 | `study_engine` | Read `dev/speech`, `dev/spatial-audio`, the C++ lasso and the interaction system; do they merge onto the engine pin | nothing |
| 0 | `study_guests` | Read the voice guest, the common guest contract, every `*-guest` repository; find the Unidot export-import guest; list every FNV use | nothing |
| 0 | `study_uro` | Read Uro's routes, flows and tests, and pull request 122, as the specification to port | nothing |
| 0 | `study_logic` | The four forms in the logic-language repository: which conversions exist | nothing |
| 0 | `study_rest` | Private repositories, the SOC 2 description, any pin of the glTF 2.1 draft | nothing |
| 0 | `stand_ins` | What replaces you: the scripted head and hands for OpenXR, the scripted second client, the scripted sign-in provider, and one non-blocking try at the stored credentials | nothing |
| 0 | `live_desk` | Cluster, netphysd, a seeded zone and a bot running on this desk | nothing |
| 0 | `client_flat` | The cube sandbox client brought in as `client/` on the engine build it already works with; flat play-through | nothing (`live_desk` for the play-through) |
| 0 | `map_merge` | Map host integration and typed arguments finished, gated, merged | nothing |
| 1 | `split` | `CORE.md` and `PROTOCOL.md` divided into pages | `plan` |
| 1 | **`headset_bot`** | **The client in OpenXR with a bot, head and hands as held cubes, driven by the scripted stand-in and recorded; shown in the Steam Frame if it is linked** | `client_flat`, `live_desk`, `stand_ins` |
| 1 | `engine_build` | One custom engine build with speech, spatial audio and the lasso | `study_engine` |
| 1 | `vrm_local` | A VRM with spring bones and capsule colliders on you, following head and hands, seen by you | `client_flat` |
| 1 | `no_fnv` | The check that fails on FNV; BLAKE3 in the common guest contract | `study_guests` |
| 2 | `interfaces` | Numbers reserved and every seam fixed in its page and the AsyncAPI document: packet classes, commands, guest calls, session token, audio description, map-object-to-zone reference, graph storage | `split` |
| 2 | `pointing` | The lasso and 3D-to-2D pointing in the client (plain nearest-target pick if the build is late) | `engine_build` or `client_flat` |
| 3 | `players_on_tick` | `avatar`, `tracked_part`, MOVE in the authority and client; replaces the held-cube body | `interfaces` |
| 3 | `speech_actor` | The speech actor on a recruited role, hosting the voice guest, forwarding within halo 0 | `interfaces`, `study_guests` |
| 3 | `four_forms` | One script through GuestRV, gdrel, glTF interactivity and shrubbery with equal answers | `interfaces`, `study_logic` |
| 3 | `accounts` | Uro's accounts, sessions, device grant and VRoid flow as machines in the map host, against a scripted provider | `interfaces`, `study_uro`, `map_merge` |
| 3 | `wire_contract_gate` | The AsyncAPI document held to the code in both directions | `interfaces` |
| 3 | `documents_rewrite` | The Quarto rewrite rebased onto the pages; figures, checks, style guide, packages | `split` |
| 4 | `body_on_tick` | The VRM body seen by the bot and by a second participant | `players_on_tick`, `vrm_local` |
| 4 | `voice_heard` | You hear the second participant, placed at their head | `speech_actor`, `engine_build`, `players_on_tick` |
| 4 | `build_and_party` | A build committed in its tick and seen in halo 0; the party follows the building | `players_on_tick` |
| 4 | `second_person_flat` | A second person in the flat client | `players_on_tick` |
| 4 | `directory` | Zones as map objects; the client reads the map and joins the zone it names | `accounts`, `map_merge`, `client_flat` |
| 4 | `front_door` | Landing page and documentation, user portal, staff portal, certificate hash and 14-day rotation on the listener | `accounts`, `map_merge` |
| 4 | `outside_port` | Scripts reach outside through rows and one granted port | `four_forms` |
| 5 | `reverb_actor` | Traced reverb as a recruited actor, recomputed when a build commits | `voice_heard`, `build_and_party` |
| 5 | `script_in_3d` | Create and wire a script with your hands; it runs | `build_and_party`, `four_forms`, `pointing` |
| 4 | `inventory_store` | A person's inventory as rows on their account: things (props, avatars, worlds, imported files) and logic (scripts, rule cards, node graphs), each a name, a kind, a picture and a content address | `accounts`, `interfaces` |
| 5 | `inventory_in_hand` | The inventory in the headset: open it on your wrist, pull a thing or a script out into the world, put one back to keep it | `inventory_store`, `build_and_party`, `pointing` |
| 5 | `world_import` | One glTF scene with its script imported as a world; export of the same | `build_and_party`, `four_forms` |
| 5 | `vrchat_in` | A VRChat-style avatar or package brought in and worn | `body_on_tick`, `study_guests` |
| 5 | `sign_in_real` | One real sign-in with GitHub and VRoid Hub on one account, accepted by the authority | `accounts`, `front_door`, `ask_you` |
| 5 | `deploy` | The front door on the existing Fly app at the two-core size | `front_door`, `ask_you`, measured capacity |
| 6 | `vrchat_out` | One avatar or prop out in a form that uploads | `world_import`, `study_guests` |
| 6 | `second_headset` | Two people in headsets | `second_person_flat`, a second device |
| 6 | `publish_documents` | Style guide and design documents published with the front door | `documents_rewrite`, `deploy` |
| last | `handover` | The plan table on `main` true to the end state; what was not reached, with what was seen | everything that ran |

What the order shows:

- **The first headset session is two tasks deep** (`client_flat` and `live_desk`, then `headset_bot`) and
  needs none of the rest. It is started first and nothing is allowed to delay it.
- **The longest chain** is `plan`, `split`, `interfaces`, `players_on_tick`, `build_and_party`,
  `script_in_3d`: six deep. `interfaces` is the narrow point everything else waits behind, so it gets the
  first free worker after `split` and is kept small: fix numbers and shapes, not prose.
- **Ten tasks are ready at once in wave 0.** With two heavy builds at a time on this desk, the builds are
  `client_flat` and `map_merge` first, then `engine_build`; the five studies and the documents need no build.
- **Nothing waits on you.** `headset_bot` runs on the scripted stand-in, `deploy` runs under this plan's
  approval, and `sign_in_real` runs only if the credentials are in the secret store and is otherwise recorded
  as not exercised. In the table, read "`ask_you`" as "`stand_ins`", "a second device" as "a second device if
  one is present", and "you" as "the stand-in".
- **If time runs out,** the cut is from the bottom of the table upward; each cut task stays in `CORE.md` as
  not started, with its gate and what it needs.

## Steps

Work runs as parallel subagents, each in its own worktree and its own WSL clone (never the gate runner's
clone). Each reports with what it ran and what it didn't.

**Track A: the session (critical path, starts first)**

1. **Read what wasn't read** (one read-only subagent, with the desk's read-only GitHub token, as you asked for
   the organisations to be inventoried): private `V-Sekai-fire` repositories; `godot-4-8-stable` `dev/speech` and `dev/spatial-audio`;
   `V-Sekai/interaction_system` and the C++ lasso on `entities-godot` `archived/lasso`;
   `interactor-voice-guest`, `contract-guest-common-guest` and every `*-guest` repository;
   the voice-as-actors prior art; any VRoid Hub or booth sign-in code by content search; the SOC 2 description;
   the glTF 2.1 draft reference if any repository pins one. Its findings correct the steps below.
2. **Client in the tree.** Bring the cube sandbox client in as `client/` (pinned in the one flake), built with
   the engine line that already works with the wire. Flat play-through against a live netphysd: connect, grab,
   see a bot's cube move. Control: relay stopped, the client says so.
3. **Headset with a bot.** OpenXR on; head and two hands pushed at tick rate. First as three held cubes (no
   server change), so a session exists early. Hand-run list written down: cluster, netphysd, zone seed, bot,
   PC VR runtime, client.
4. **VRM body.** Load one VRM from a local file with `godot-vrm`: spring bones on, capsule colliders on head
   and hands, bound to the tracked poses. The bot and the second person see it as a body.
5. **Voice.** From `dev/speech` and the prior art found in step 1: Opus frames as unreliable datagrams, relayed
   by an actor on the authority to the sessions in halo 0. Thinnest slice: you hear the second participant.
   **Spatial audio**, from the prior art you named: the engine's `dev/spatial-audio` branch (six degrees of
   freedom, ambisonics, traced reverb). Each voice is placed at its speaker's head and heard from yours, so
   turning or walking changes what you hear; the room's reverb comes from tracing the world's geometry. I have
   not read that branch yet (step 1 does, with `dev/speech`): what it provides as engine nodes, what it needs
   from the scene, its cost per voice, and whether the two branches merge cleanly. Thinnest slice: the direct
   path, positioned and head-tracked; traced reverb in the cube sandbox next. Consequence: the client needs an
   engine built from the pin with both branches, a long Windows build that starts first thing in step 2, with
   the stock engine build as the fallback so the session doesn't wait on it.
   **Both are FoundationDB actors on recruited roles**, as you require, not client-only features and not a
   side service:
   - *Speech actor.* A Flow coroutine actor with a mailbox (the same state-machine pattern as
     `fdbserver/spatial_fabric/state_machine.h`): takes each session's voice frames as unreliable datagrams,
     decides who hears whom from halo 0, and forwards. It holds no audio on disk; membership and mutes are
     committed rows, so a restarted actor comes back identical.
   - *Spatial audio actor.* A Flow actor that owns what must be the same for everyone and follows the committed
     world: per zone, the traced reverb of the built geometry (recomputed when a build commits) and each
     source's position on the tick, published to listeners as an ambisonic description. The last step, turning
     that into what your two ears hear as your head moves, stays in the client: it has to follow head tracking
     within a frame, which no round trip to a server can do. If you want the server to render more than this
     (a full ambisonic mix per listener), say so; it costs processor per listener and adds latency to voice.
   - *Recruitment.* Both are recruited by the cluster controller onto a role, the way
     `fdbserver/islandauthority/IslandAuthority.cpp` is and the reserved `Edge`, `WebOrigin` and `Identity`
     roles are named: speech on `Edge` (it already owns the datagram sessions), spatial audio beside the island
     authority that holds the zone's lease. No thread pools; long traces are cut into steps that yield.
   - *Gates.* In the simulator: a speaker's frames reach exactly the listeners the oracle names and no one
     outside halo 0 (control: interest off, a far listener hears); killing the role's process re-recruits it
     and voice resumes (control: recruitment off, it does not); the reverb description is a function of the
     committed geometry and the seed (one seed, one `Unseed`; control: a build that the tracer ignores).
   - *Prior art to build from, as you named it:* `V-Sekai-fire/interactor-voice-guest` (MIT, Opus encode and
     decode as a RISC-V guest) is the codec and the voice logic, run as a guest hosted by the speech actor, in
     keeping with "minimal host, logic in the guest". Step 1 reads it in full: its guest calls, frame format,
     what host module it expects, and how it meets `dev/speech`.
   Thinnest slice for the 25th: the speech actor forwarding within halo 0 with positions, recruited on a role,
   and the client spatialising the direct path. Traced reverb as an actor follows if time allows.
6. **Players on the tick.** `avatar`, `tracked_part`, MOVE in `NetphysWire.h` and netphysd, replacing the
   held-cube body. Gate: vis-check equals the oracle, one seed one `Unseed`. Controls: a client-sent position,
   a planted miss.
7. **Second person flat**, then **second headset**, as milestones on the same build.

**Track B: building, logic, worlds**

8. **Build and the party.** A build command that commits one geometric term in its tick and reaches every
   halo-0 feed; the party's next point chosen from where building happened, falling back to the seed.
9. **One logic language in its four forms.** Corrected by you: these are not two systems meeting at a
   lowering. The logic language is one thing with four forms, and a script can be held in any of them:
   - **GuestRV**: the form that runs, an `rv64imac` guest on the authority.
   - **gdrel**: the form you read and write as text, with its mapping to and from GDScript for debugging.
   - **glTF interactivity**: the form that travels in a glTF file and is drawn as nodes and wires.
   - **kanren, meaning shrubbery** (your correction): the fourth form is the shrubbery form, the grouped
     token tree the language's meaning is defined from (`std/shrubbery.gdrel`, `gdrel_to_json --shrubbery`),
     which the relational kernel reads. Where this plan says "kanren" or "relational form" for a form of a
     script, it means the shrubbery; the kernel that searches it is the machinery, not a fifth form.
   What exists per conversion, to be confirmed by step 1 in the logic-language repository at the flake's pin
   and its tags: gdrel to the relational kernel and back to GDScript (`gdrel_to_json --gd`, `vkrc`,
   `vkr_native`; gated here in `gates/spatial_fabric_model.sh`); a guest turned into relational rules
   (`fdbserver/workloads/FlowRVKanren.h`); the relational engine on the authority (`RelEngine.h`); the glTF
   form, which that repository carried as its interactivity-relations extension and later set aside under a
   tag. Missing as far as I know: the glTF form to GuestRV, and the round trip out of 3D edits.
   The step: fix the four forms and the conversions between them as a table in CORE.md (each arrow: exists,
   to build, or not offered), with one meaning, so that converting a script around the square returns the
   same answers. Gate: one script taken through all four forms answers the same questions in each (the
   existing questions-and-answers style), with planted controls: a swapped edge in the glTF form, a dropped
   rule in gdrel, a changed instruction in the guest. In 3D you create and edit the glTF form; the authority
   keeps the other three in step with it. Thinnest slice for the 25th: one script shown in all four forms
   with equal answers, and the 3D editor of the next paragraph writing the glTF form.
    **Creating logic in 3D, not only running it.** In the headset you make a script with your hands: take a
    node from a palette, place it in the world, pull a wire from one node's port to another's, attach the
    graph to a prop, and it runs. This is building, so it uses the same loop as step 8:
    - A graph is world content. Each node and each wire is a committed object, placed and connected by the
      same build action as geometry, so the second participant sees the graph appear and can wire it with
      you, and it survives a restart. It is stored as the `KHR_interactivity` graph it is, which makes export
      and import the same data.
    - On each committed change the authority lowers the graph to the guest (step 9's lowering) and swaps it in
      on the next tick. A graph that doesn't type-check or doesn't lower is shown as broken on the node, and
      the last good version keeps running.
    - Rules in the logic language are created the same way: a rule is a row of slots you fill from the
      palette (who, may do what, to what), shown as a card in the world. Its existing mapping to and from
      GDScript is what lets a card be read as text and debugged.
    - Reuse: the editor patterns in `interactor-taskweft-function-block-diagram` and the interactivity
      authoring tool for the node set and port typing; the logic language's diagrams for how a rule is drawn;
      the client's grab for placing and wiring.
    - Presence comes first here too: the palette is on your wrist, a wire is one grab and release, nothing
      needs a keyboard, and a mistake is undone by pulling the wire off.
    - Gate, in the simulator with a scripted hand: place three nodes and two wires, attach to a cube, press
      it, and the committed effect equals the reference walk of that graph; controls: a wire between ports of
      different types is refused; a graph edited by one session is seen changed by the other.
    - Thinnest slice for the 25th: a palette of about six nodes (on press, on tick, set a property, move,
      play a sound, send to an outside port), wires, attach, run. Editing a rule card with one fixed shape.
    **How the hand finds the target: the interaction system and the lasso, with the C++ lasso first.** The
    prior art you named for bringing 3D pointing and 2D surfaces into line:
    - `V-Sekai/interaction_system`: the interaction layer (what can be pointed at, hovered, pressed, and how a
      pointer in the world drives a flat surface such as a panel or menu).
    - The lasso in C++, on the `archived/lasso` branch of `V-Sekai-fire/entities-godot`: the selection that
      pulls the pointer to the intended target among nearby points of interest, so aiming does not have to be
      exact. Where the two overlap, the C++ lasso takes priority, as you said: it is the implementation used,
      and the interaction system is fitted around it rather than the reverse.
    I have not read either yet. Step 1 studies both: what the lasso takes in and gives out (points, weights,
    the ray or hand pose, the chosen target), whether it is an engine module or an extension, what engine
    version it was written for and what porting it to the pinned engine needs, its licence, and how the
    interaction system maps a 3D hit onto 2D coordinates of a surface.
    What it is for here, all of it presence: grabbing a cube without fumbling; picking a node's port and
    landing a wire on the right port in the 3D script editor; pressing a rule card's slot; and using flat
    surfaces in the headset (the wrist palette, the sign-in code panel, the user portal shown in-world) with
    the same pointer. One way of pointing everywhere.
    Consequences: the lasso joins `dev/speech` and `dev/spatial-audio` in the one custom engine build of step
    2, so it must be confirmed to merge before that build starts; if it does not port in time, the fallback
    is a plain nearest-target pick in the client with the same inputs and outputs, replaced by the lasso when
    it builds. Gate, without a headset: a scripted pointer aimed a few degrees off each of several close
    targets selects the intended one every time (control: with the lasso off, a planted near-miss selects the
    wrong target); a 3D hit on a panel gives the expected 2D point at its corners and centre (control: a
    flipped axis).
    **An inventory for things and for logic**, added by you for usability. Without it every prop and script
    has to be found or imported again each time, which is exactly the kind of barrier that breaks presence.
    - *What it holds.* Things: props, avatars, worlds, and files you brought in. Logic: scripts in the logic
      language (kept in the glTF interactivity form, convertible to the other three), rule cards, and pieces
      of graphs you want to reuse. One entry is a name, a kind, a small picture, an owner, and a content
      address; the content itself is in the content store once, however many people hold it.
    - *Where it lives.* Rows on the person's account in the map host, as actors like the rest of the account
      work, so it follows you across worlds and sessions and survives restarts. It takes over what Uro's
      avatar, map and prop listings did. Avatars from VRoid Hub and anything imported (glTF, a VRChat-style
      package) arrive as inventory entries, which makes the inventory the one place "in" lands.
    - *How you use it, in the headset.* It opens from your wrist beside the node palette. Pull an entry out
      and it becomes a build in the world (the same committed action as any build, so others see it at once).
      Grab something in the world and drop it on your wrist to keep it: a prop, or a whole wired script with
      its nodes. Drop a script onto a prop to attach it. Hand an entry to another person to give them a copy,
      where its terms allow. Wearing an avatar is pulling it onto yourself. The same pointing (the lasso) is
      used throughout, and nothing needs a keyboard.
    - *Rules, in the logic language:* who may take, copy, give or delete an entry is asked of the rules, like
      every other permission, and an entry carries the terms it came with (a bought avatar that may not be
      redistributed can be worn but not given or exported).
    - *Flat and portal:* the same inventory is a list in the flat client and in the user portal, where
      uploading a file adds an entry.
    - *Gates, in the simulator with a scripted hand:* an entry pulled out appears in every halo-0 feed in its
      tick and is still in the inventory; a thing dropped on the wrist is in the inventory after a restart; a
      script pulled out runs with the same answers as before it was stored; a person can't take from another's
      inventory (control: the rule removed, they can); an entry whose terms forbid giving is refused (control:
      terms ignored, it is given); a tampered content address is not drawn.
    - *Thinnest slice for the 25th:* before accounts exist, a fixed starter inventory per session (a few
      props, one avatar, two example scripts) shown on the wrist and pulled out into the world. Keeping
      things and ownership arrive with `accounts`.
10. **World and logic import; the map as directory.** Import one glTF scene with its graph as a world; the
    client reads the map (session, login, root, children, an object's resource reference) and joins the zone
    it names. Needs the map-host integration and typed arguments merged (Track D).
11. **Scripts reach outside.** Outbox and inbox rows drained by one host actor under a grant; no new guest call.

**Track C: front door**

Deployment target, as you allowed: the existing Fly app at `anime-atelier.fly.dev`, on a two-core machine.
One deployment carries the whole front door: the landing page and documentation, the user portal, the staff
portal, the editor (unchanged, its files byte-identical), the style guide and design documents from Track D,
and the account service behind the same address. One command deploys it (`nix run .#atelier-deploy`, extended);
nothing deploys on a push; the deploy token comes from the secret store as it does today. Moving the app to the
two-core size is a paid change on your account: I do it only as part of that deploy command when you run or
approve the first deploy.

The authority stays off Fly for the 25th: for the first sessions netphysd and its cluster run on this desk
beside the PC that streams to the headset, which is also the lowest latency. Whether two cores can also hold an
authority (a FoundationDB process, netphysd and its UDP port for WebTransport) is measured, not assumed, and
written into CORE.md as a step with its numbers.

12. **Landing site and certificates.** HTTP/1.1 site that serves the certificate hash for WebTransport, with
    rotation inside 14 days checked by a gate; landing page and documentation, user portal, staff portal as the
    SOC 2 description names them, thinnest first (static landing and docs; portals as sign-in plus one page).
    The landing site may also speak WebSocket, as you allowed. Used for: the map host's Socket.IO session (the
    world directory already runs over WebSocket on this kind of listener, `fdbserver/spatial_fabric/
    map_listener.h`), live updates in the portals, and a reliable fallback carrier for a client whose network
    blocks UDP, so the person still gets in. Presence, tracked poses and voice stay on WebTransport unreliable
    datagrams; over the WebSocket fallback they would arrive late and in order, which hurts presence, so the
    client says plainly when it is on the fallback. The WebSocket routes go into the AsyncAPI document with
    their own binding.
13. **One system, not two: Uro's job moves into the map host.** As you directed, there is no separate Elixir
    account service beside the Metaversal-style map host. What Uro (`contract-zone-backend`, the Godot
    backend) does is migrated into `fdbserver/spatial_fabric/` as FoundationDB actors written the way that
    code already is: Elixir-flavoured, each stateful part a `gen_statem`-style machine with a mailbox
    (`state_machine.h`), supervised and restarted, state in FoundationDB rows, strictly ordered by commit.
    Uro's Elixir source is the specification to port from, not a thing to run.
    - *Mapping, read from Uro's routes:* accounts, sessions and several providers on one account become rows
      and a session machine; the device grant, the authorisation-code flow and the native-app flow each become
      a machine (waiting for the browser, exchanging the code, done, expired), with the outbound calls to the
      provider made through the existing TLS client path (`upstream_origin.h`); the zone registry (`/shards`)
      becomes map objects that name an authority zone, which is the missing link from the map to a zone; the
      avatar, map and prop listings become map objects whose resource reference is a content address; uploads
      go to the content store; admin routes become the staff portal's actions. Passkeys and identity proofs
      are listed and ported after sign-in works.
    - *Faces:* served by the same listener that already serves files and Socket.IO over HTTP/1.1 with
      WebSocket: the landing page and documentation, the user portal and the staff portal, and the sign-in
      routes at the callback paths you registered.
    - *Model first where it is cheap:* each flow's states and refusals written as a small Lean model with
      gold steps, as the stock procedures were, so the port is checked against what Uro does; Uro's own tests
      are read for expected behaviour.
    - *Gates, in the simulator:* a session without a valid token commits nothing (control: a forged token);
      a device code expires (control: clock stopped); two providers end on one account (control: a second
      account is created); killing the role re-recruits it and a half-finished sign-in resumes or fails
      cleanly, never doubles. The provider is played by a scripted actor in the simulator; a real sign-in is
      done once by hand.
    - *Thinnest slice for the 25th:* GitHub by device grant (the headset shows a code) and VRoid Hub by the
      native-app flow, sessions, and the zone registry as map objects. The rest of Uro's surface is a table in
      CORE.md: ported, planned, or dropped with the reason.
    - *Consequence for deployment:* the front door on Fly is then an fdbserver with its recruited roles and a
      FoundationDB process on a volume, not a static site plus Phoenix. Whether the two-core size holds that is
      the first thing measured; if it doesn't, the landing pages are served statically and the roles run on
      this desk for the 25th, and CORE.md records the numbers.
    VRoid Hub as the second provider on the same account, taken from `V-Sekai/uro` #122 as the specification:
    its endpoints, header, scope and account mapping. Two changes to its design, for its own stated warnings: the client receives a one-time code on the
    local port and exchanges it with the service, so the VRoid access token never crosses localhost in a URL;
    and the placeholder e-mail is replaced by an account with no e-mail. The client then lists and downloads
    the person's VRoid Hub avatar for step 4, which joins sign-in, booth.pm-side identity and "avatars in".
    Needs a VRoid Hub application registered by you (client id and secret), kept in the secret store.
    Credentials: you gave a 1Password item link for the application you registered (item
    `<item id withheld>` in vault `<vault id withheld>`, account `<account withheld>`). I have not
    opened it. On execution: one job, one 1Password approval, reads the item's field names first to learn which
    provider it is, then copies the client id and client secret into the desk's secret store under this desk's
    own path, and never prints either. The service and the deploy read them from the secret store from then on,
    so 1Password is asked once. If the item holds only one provider's credentials, the other provider's step
    waits for its own item.
    You reported on 23 December that the callback is verified on the provider's side. Still to prove on ours:
    one complete sign-in through the deployed service, ending with a session the authority accepts.
    Callback URLs given to you for the two applications, from the service's routes:
    `https://anime-atelier.fly.dev/api/v1/login/github/callback` and
    `https://anime-atelier.fly.dev/api/v1/login/native/vroid/callback`. First task of this step: read the code
    that builds `redirect_uri` and make it send exactly these; check `/api/v1/…` does not collide with the
    editor's routes in the combined deployment; confirm the local port for a desk test application.
14. **VRChat in and out.** You said the Unidot exporter-importer exists as a guest among the organisation's
    `*-guest` repositories; the survey found only `V-Sekai/unidot_importer` (import) and avatar converters that
    need Unity, because it read public listings by name. Step 1 lists every `V-Sekai-fire` repository matching
    `guest` (with the read-only token, private ones included), finds the Unidot export-import guest, and reads
    what it converts each way. If it exports as well as imports, "content out to VRChat" uses it and the
    by-hand Unity route is dropped. In: one VRChat-style avatar or package. Out: one avatar or prop in a form
    that uploads. Scripts: `V-Sekai-fire/udon2godot` for UdonSharp in; out is a written step unless the guest
    covers it.

**Rule for all tracks: no FNV.** FNV hashing is blocklisted. Every hash this work adds or touches is BLAKE3:
content digests, keys derived by hashing, identifiers, table lookups, test fingerprints. The common guest
contract, `V-Sekai-fire/contract-guest-common-guest`, must use BLAKE3: step 1 reads it and every guest and host
file on the path for FNV (and other ad-hoc hashes), and lists each use; replacing them in that repository and
in anything brought into this tree is part of bringing it in, with a check in the gate that fails on an FNV
constant or function name (control: a planted FNV use must be caught). Where an existing format already fixes
another digest by specification (casync's SHA-512/256, the WebTransport certificate hash's SHA-256, Git), it
stays and is listed as fixed by that format, not as a choice. I will find where BLAKE3 already lives in the
organisation's code and reuse that implementation.

**Track D: paused work, in parallel**

15. Map-host integration (four planned commits), typed arguments (run its suites), then gates on the merged
    head and pull request #21 updated.
16. Documentation rewrite: figures, checks, style guide, flake packages and gate, the combined Fly bundle.
    Not deployed until you say.

17. **The contract as AsyncAPI 3.1, used as a tool.** `layers/vsekaiCommons/design/` gains
    `asyncapi.yaml`, one AsyncAPI 3.1 document for the core wire, written beside the code as each step adds to
    it, and treated as something that does work, not as a description:
    - *What it holds.* The WebTransport session (channels per direction; unreliable datagrams and streams marked
      in an `x-webtransport` binding, since AsyncAPI has none for it); the entity packet and every class with
      its byte layout in an `x-wire` extension (fields in order, kind, size), so a codec can be driven from the
      document alone; the commands and the six verbs with their numbers; the new `avatar`, `tracked_part`, MOVE,
      build and party messages; voice frames and the spatial audio description; the HTTP/1.1 landing routes
      including the certificate hash; the sign-in routes the client calls.
    - *How it is used.* (1) A gate holds it to the code in both directions: every class, command and operation
      number in `NetphysWire.h` and `core.json` is in the document and the reverse, each example fits its
      schema, each message fits exactly one of its channel's messages, with planted controls (a dropped class,
      a widened field, a misspelt operation). (2) The simulator and the bots encode and decode from the `x-wire`
      layouts for the golden packets, so a layout change that isn't in the document fails. (3) The Quarto
      PROTOCOL pages compute their tables from it at render time, with path and line, so the prose can't drift.
      (4) The client's packet code is checked against the same layouts in its headless tests.
    - *Precedent.* `fdbserver/spatial_fabric/design/asyncapi.yaml` and
      `gates/scripts/spatial_fabric_contract.sh` already do this for the map host; the same method and the
      same rules (no third-party product names in prose, short plain summaries, only what is true now).
    - *Validation without the vendor's command-line tool.* That tool reports usage data to its maker and its
      off switch did not work here, so it is not run. The document is checked by our own gate step against the
      3.1 specification's rules (required fields, fixed-field tables, references, one-and-only-one message
      match); a schema validator pinned in the one flake does the JSON Schema part, offline.

**Last: CORE.md.** Rewrite "The plan" on one sheet from the survey's draft, with states true at the end, no
person's name and no internal infrastructure name, steps not reached marked as not started with their gates.

## Needs you

- **Credentials:** as you told me, the GitHub OAuth application is done (its callback verified by you, its
  credentials in the 1Password item you linked), and VRoid Hub is as the Uro pull request sets it up: the same
  application settings and the same configuration names (`OAUTH2_VROID_CLIENT_ID`,
  `OAUTH2_VROID_CLIENT_SECRET`, API version header, scope `default`, the native callback path). So neither
  application is waiting to be created. What remains is only getting the two secrets from where they are into
  the desk's secret store, by the one non-blocking try described under "Running without you". A VRChat
  account with upload rights is still yours, and nothing is uploaded there by me.
- **Hands:** putting the headset on for the session; a second person for the flat milestone.
- **The glTF 2.1 draft:** the commit or document to pin, or the plan says "glTF 2.0 plus named extensions,
  2.1 when pinned".
- **Open decisions from paused work:** commit the SQL-to-Lean generator or mark the Lean hand-maintained;
  the eight documentation decisions (source attributions, vendoring the Lottie player, cited authors' names).

## Files

- `layers/vsekaiCommons/design/CORE.md`, `PROTOCOL.md`, `core.json` (plan, new classes and commands).
- `fdbserver/netphys/NetphysWire.h`, `netphysd_main.cpp`, `NetphysInterest.h`, `tools/netphys_loadclient.cpp`,
  each brought to **full FoundationDB actors**, as you require (see "The authority as full actors" below).

## The authority as full actors

You named four files and said to ensure they are full FoundationDB actors. I have not audited them yet, and
what I know suggests they are not all there: the authority is a program of its own (`netphysd`), the load
client uses the operating system's timers directly, and a recruited role for the island authority exists
(`fdbserver/islandauthority/IslandAuthority.cpp`) but only at its first level, without the guest.

"Full actor" is held to mean, checkably:

- Every piece of concurrency is a Flow coroutine on the one run loop. No threads, thread pools, mutexes,
  condition variables or atomics used for coordination; no private event loop; no blocking system call, sleep
  or wall-clock read. Time comes from Flow, randomness from the deterministic generator, sockets and timers
  from the network layer, so the same code runs in the simulator.
- Each stateful part is a state machine with a mailbox, in the Elixir manner already used in
  `fdbserver/spatial_fabric/state_machine.h`: states, events, actions, supervised and restartable, with its
  state in FoundationDB rows so a restart resumes rather than forgets.
- It is recruited onto a role by the cluster controller, not started as a separate program, and re-recruited
  when its process dies.
- No iteration order that depends on anything but the seed, so one seed gives one `Unseed`.

Tasks, placed in the dependency order:

| Wave | Task | What it is | Needs |
| --- | --- | --- | --- |
| 0 | `actor_audit` | Read the four files and what they include; list every thread, lock, private loop, blocking call, operating-system timer and clock read, and every container iterated in an order the seed doesn't fix, with file and line; say what each becomes | nothing |
| 1 | `actor_scan` | The gate's thread scan (today it covers `fdbserver/spatial_fabric/`) extended to `fdbserver/netphys/` and the load client, failing on those constructs, with a planted control | `actor_audit` |
| 3 | `authority_on_role` | The authority's tick, leases, interest and relay as actors on the recruited island-authority role, with the guest; the separate program becomes a thin start-up of the same actors for as long as the live desk needs it | `interfaces`, `actor_audit` |
| 3 | `bots_as_actors` | The load client's bots as Flow actors: a workload in the simulator and the same actors on a real cluster, replacing the operating-system timers | `actor_audit` |

Consequences for the rest of the plan:

- **New authority code is written as actors from the start.** `players_on_tick`, `speech_actor`,
  `build_and_party` and the reverb actor are written against the role and its mailboxes, not added to the old
  program and converted later. So `players_on_tick` now needs `authority_on_role` as well as `interfaces`.
- **The first session does not wait for this.** `headset_bot` uses the authority as it runs today. When
  `authority_on_role` passes the same feed and visibility gates in the simulator and on the live desk, the
  session moves onto it; the page records which authority each recording was made against.
- **The wire header is data, not behaviour**, so `NetphysWire.h` has nothing to convert; its part is that the
  new classes and commands are added once, by the `interfaces` task, and held by the AsyncAPI gate.
- **Gates:** the existing feed and visibility gates must pass on the role; one seed gives one `Unseed` across
  two runs with fault injection on; killing the role's process re-recruits it and sessions resume (control:
  recruitment off, they don't); the thread scan passes (control: a planted thread is caught).
- **Honest size:** this is a large conversion on the longest chain. If it can't be finished in the time, what
  lands is the audit, the scan, and the new work written as actors beside the old program, with the remaining
  conversions listed by file and line in `CORE.md`. I will not call the authority "full actors" until the scan
  is clean and the gates pass on the role.
- New `client/` (from the cube sandbox client), with its flake pin.
- `fdbserver/spatial_fabric/` (integration, typed arguments, listener as the directory).
- `flake.nix`, `gates/` (new gates only where cheap), `AGENTS.md`.
- Avoid edits to `NetphysCore.h`: it rebuilds far more than netphysd.

## Verification

- Flat play-through and its control (step 2); the bot seen from the client (step 3).
- The session: you in the Steam Frame see the bot and your own VRM body, and hear the second participant.
  Recorded as done by hand, with a screen capture saved to the desktop.
- Per step, its gate and planted control in the repository's style, run with `nix run .#gates -- <names>` on a
  clone nothing else touches; the table goes in the pull request.
- Anything not run or not reached is stated in CORE.md's plan table and in the final report.

## Said plainly

- This is more than a day and a half holds. Expect the session with a bot and a body; voice, building and
  sign-in as first slices if things go well; interop and portals mostly as decided steps.
- I haven't verified that the Steam Frame takes a PC stream through the runtime on this desk, that the client's
  engine build has OpenXR, or what the glTF 2.1 draft contains.
- Running four tracks in parallel will load this machine heavily again; builds will be slow.

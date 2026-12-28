# Inventory: removed, reversed and parked

This page lists what was taken out of this repository, what was decided and then reversed, and what lives only on a
branch that isn't for merging. It is one page of [the inventory](innovations.md), which says how an entry is laid out
and what each state means. Read it before proposing something that sounds new: it may have been tried.

State of this page: written on December 24, 2026 from the history of `main` up to commit `ef3f6f4` and from the
branches present. History before the import commit [`56469ef`] (December 18, 2026) isn't in the repository, so anything
removed earlier can't be listed here. No workload, guest tree or whole layer of the fork was deleted after the import.

## Documents

### The earlier design documents

- **What it is:** Six documents beside the core: the product document (two pillars, six verbs, the build loop, the
  party, the Like, the density map, the live feed, the halos, the presence gate, the sustainability ladder), the
  atelier, the geometry extension, lockstep, a burn-down, and a changelog.
- **Where:** commit `7487182`, in [`layers/vsekaiCommons/design/`][] (earlier version): `PRD.md`, `ATELIER.md`, `GEOMETRY.md`,
  `LOCKSTEP.md`, `BURNDOWN.md`, [`CHANGELOG.md`] (earlier version).
- **State:** [removed][states] on December 21, 2026 by commit `afc5974`, which slimmed the design to two documents. Restored as
  one-subject pages on December 23, 2026.
- **Evidence:** The product document became [the game loop](CORE.md#the-game-loop), [build and
  party](build_and_party.md), [party](party.md), [sustainability](sustainability.md), [social](social.md),
  [moving](moving.md), [presence](presence.md) and [gate](gate.md). The others became [atelier](atelier.md),
  [geometric IR](geometric_ir.md) with [geometry codes](geometry_codes.md), [lockstep](lockstep.md) and
  [changelog](changelog.md).
- **Used by:** every page named above.
- **Easy to forget because:** for two days the game loop, the party, the Like and the ladder were in no page, and work
  was planned from the two documents that remained.
- **Related:** [ideas of the earlier documents that no page
  carries](#ideas-of-the-earlier-documents-that-no-page-carries).

### Ideas of the earlier documents that no page carries

- **What it is:** What a search of today's pages doesn't find: the two product archetypes (broad reach against
  distinctive craft); a recorder of telemetry and of a dot map, and the picture taken from it; the party likened to a
  feeding frenzy or a boss; a welcome gate in which the welcome's identifier comes from a row, with a control for a
  lost connection; "prediction off, freeze visible" as a control; a named reference for the body stage; and a pass to
  reconcile the document with the database project's design template.
- **Where:** commit `7487182`: `layers/vsekaiCommons/design/PRD.md` and `BURNDOWN.md`.
- **State:** [removed][states]. Nothing records a decision against any of them.
- **Evidence:** Checked by a search of the pages at `ef3f6f4`.
- **Used by:** nothing.
- **Easy to forget because:** they were dropped in the slimming and weren't among the lines the restoring commits
  brought back.
- **Related:** [the earlier design documents](#the-earlier-design-documents).

### The burn-down and its generator

- **What it is:** A list of tasks for making [`layers/`] (earlier version) one layer, and a script that charted open items for each commit
  from history.
- **Where:** commit `7487182`: `layers/vsekaiCommons/design/BURNDOWN.md`; the script was removed by commit [`f42fed0`].
- **State:** [removed][states]. Five open items are carried at the end of [the plan](CORE.md#follow-up); two were replaced.
- **Evidence:** "The cause of the ~1,000 commits/s wall is not measured", as the burn-down recorded.
- **Used by:** [the plan](CORE.md#follow-up).
- **Easy to forget because:** the five items aren't rows of the plan's table.
- **Related:** [the commit wall](innovations_physics_and_scale.md#the-commit-wall).

### The two documents as Quarto source

- **What it is:** An earlier rewrite of the core and the protocol as Quarto source in the database project's
  documentation style, with numbers and listings read from source.
- **Where:** branch `vsekai-commons-design-fdb-style`, commit `fd6685b` (draft pull request 45).
- **State:** [parked][states]. Its tooling went on, extended, to `layers/vsekaiCommons/documentation/`; its prose is kept as a record and
  isn't merged.
- **Evidence:** 42 files changed on the branch.
- **Used by:** nothing.
- **Easy to forget because:** Not applicable.
- **Related:** [the documentation standard](innovations_tooling.md#the-documentation-standard).

### The notes branch

- **What it is:** An orphan branch that holds the approved plan, a brief for workers, studies, two models and helper
  scripts. The studies: the guests elsewhere in the organisation; the logic language's conversions (of twelve between
  the forms, few exist); the earlier account backend (one of its server-side state checks is vacuous); the rest of the
  organisation's prior art (no voice code runs as actors anywhere); an audit of every thread, clock and private loop
  in the authority; trial merges of the engine's speech, audio and transport branches (no source file conflicts;
  nothing compiled); and QUIC load balancing.
- **Where:** branch `handover/desk-notes`, commit `5e57fb3`: `studies/`, `models/tick_model.js`,
  `models/quic_lb_vectors.py`, `scripts/`.
- **State:** [parked][states]. The branch says it isn't for merging and has no common history with `main`.
- **Evidence:** The conclusions reached [logic](logic.md), [identity](identity.md), [front door](front_door.md) and
  [voice](voice.md); the studies themselves are nowhere on `main`.
- **Used by:** the tasks [`study_engine`][plan], [`study_guests`][plan], [`study_uro`][plan], [`study_logic`][plan], [`study_rest`][plan] and [`actor_audit`][plan].
- **Easy to forget because:** a study named as a task in the plan can't be found from `main`.
- **Related:** [the tick redesign](innovations_authority.md#the-tick-redesign), [the study of QUIC load
  balancing](innovations_transport_and_hashing.md#the-study-of-quic-load-balancing).

## Decisions that were reversed

### The web editor as the headset client

- **What it is:** A decision that the browser editor enters VR and no native application is needed, and with it the
  retirement of a standalone OpenXR project.
- **Where:** commits `fc28584` and `badc734` (December 20, 2026).
- **State:** [decided not built][states]. Reversed on December 21, 2026 by commit `8a35992`: the client is a native Godot
  export.
- **Evidence:** A study of the standalone project found no OpenXR setup, no export preset, no scene and no script.
- **Used by:** [client](client.md) and [changelog](changelog.md).
- **Easy to forget because:** Not applicable.
- **Related:** [the native client](innovations_client_and_editor.md#the-native-client).

### The companion as a datacenter of the database

- **What it is:** A proposal that each person's companion be a datacenter of the cluster, proposed, retired, revived
  and retired again.
- **Where:** commits `19fba69`, `0aae916`, `d2158a0` and `97e2963`.
- **State:** [decided not built][states]. The companion is a client.
- **Evidence:** "the per-player-datacenter federation question is retired", as the last commit records.
- **Used by:** [atelier](atelier.md).
- **Easy to forget because:** it was proposed twice already.
- **Related:** [the companion service](innovations_client_and_editor.md#the-companion-service).

### Rates of 64 and 20, and the late tick never made up

- **What it is:** The earlier target of 64 ticks a second, the reference game's 20, and the rule that a late tick is
  never made up.
- **Where:** replaced by commits `553b3b3` (the tick is 32 a second) and `de02bed` (catch up a little, then slow
  time).
- **State:** [removed][states] from the contract. The programs still behave the old way, as
  [tick](tick.md#what-each-authority-does-today) records.
- **Evidence:** The hold lease, the role and the fork's notes are all written for a period of 1/64 second.
- **Used by:** [tick](tick.md#no-rate-is-20).
- **Easy to forget because:** constants in the code still say 64.
- **Related:** [the hold lease](innovations_authority.md#the-hold-lease).

### The game loop taken out and put back

- **What it is:** The section on the game loop was added to the core in commit `6625464`, reverted in `77348c0`, and
  returned in `411ac80` and `0fa2dbd`.
- **Where:** [the game loop](CORE.md#the-game-loop).
- **State:** [model or proof only][states]. It is decided and not built.
- **Evidence:** No authority and no client has a build command, a party announcer, a Like, a feed or an inventory.
- **Used by:** the task [`build_and_party`][plan].
- **Easy to forget because:** it has been absent from the front page twice.
- **Related:** [the earlier design documents](#the-earlier-design-documents).

### The Like

- **What it is:** A command by which a person gave a build, a space or the party a mark of approval. It could only be given.
  The marks a build got decided what the party featured and how far a creation climbed.
- **Where:** the command had type 5, and the island authority kept a row for each giver and a count for each build.
- **State:** [removed][states] on December 27, 2026, from the pages, the command, the authority and the client.
- **Evidence:** It was called no currency, and it was one: a number to collect, which decided what everybody saw. That
  rewards collecting it. It told a maker nothing that people standing in the place don't tell better.
- **Used by:** nothing. [Where the party goes](party.md#where-the-party-goes) takes its place, by visits and uses that fade
  and aren't shown. The number 5 isn't given out again.
- **Easy to forget because:** most worlds of this kind have one, so it will be proposed again.
- **Related:** [the game loop taken out and put back](#the-game-loop-taken-out-and-put-back).

## Code and tooling taken out

### Hosted checks

- **What it is:** Eleven hosted workflows that checked each push, the editor's three workflows, ten cache steps that
  never wrote an entry, and the first shell runner of the gates.
- **Where:** removed by commits `a2ae189`, `db894b2`, [`5b56400`] and `3b49437` (December 18 to 21, 2026).
- **State:** [removed][states]. Hosted runners are no longer paid for, and jobs had stopped starting.
- **Evidence:** One gate had already been made manual because it cost one to two hours of runner time for each run.
- **Used by:** nothing. The scripts under `gates/` replace them.
- **Easy to forget because:** nested workflow files remain in vendored trees and don't run here.
- **Related:** [the gate runner](innovations_tooling.md#the-gate-runner).

### The editor's paid services

- **What it is:** Image and mesh generation through paid online services, the store of their keys with its settings
  pages, a setting for how much the face moves, and the first lip-sync model.
- **Where:** removed in `editor/` by commits `8937ea5`, `36dae8e`, `0a66cd4`, `8e7766e` and `d6847ef` (December 22 and
  23, 2026).
- **State:** [removed][states]. Local models replace them, except the image-to-mesh step, which has no replacement.
- **Evidence:** The local lip relief is untested on real charts: on a stand-in image the model redrew a mouth instead
  of keeping the chart's layout, as the commit records. A check that a failed key save rolls back preferences was lost
  with the key store.
- **Used by:** [atelier](atelier.md).
- **Easy to forget because:** Not applicable.
- **Related:** [the local models](innovations_client_and_editor.md#the-local-models).

### The script port of the lasso

- **What it is:** A port of the lasso's score, hysteresis and locking to GDScript in the client.
- **Where:** added by commit `8b2d82d` and removed by commit `78624ac` (December 23, 2026).
- **State:** [removed][states]. The lasso is the engine's C++ one; the client keeps a cone pick and a seam.
- **Evidence:** See the commit.
- **Used by:** the task [`pointing`][plan].
- **Easy to forget because:** rewriting the lasso in script is the obvious next step and is ruled out.
- **Related:** [pointing](innovations_client_and_editor.md#pointing-and-the-seam-for-the-engines-lasso).

### Upstream layers and names that no longer exist

- **What it is:** The upstream database's sample layers (bulk load, compressed column, containers, publish and
  subscribe, task bucket) were dropped when the checkout became an overlay. The names `tidecaller` and `fdblayer`
  survive only in stale comments.
- **Where:** commit [`56469ef`].
- **State:** [removed][states]. They are upstream's and are still in the fetched source; they were never the fork's work.
- **Evidence:** [`layers/`] (earlier version) holds `documentation/` and `vsekaiCommons/` only.
- **Used by:** nothing.
- **Easy to forget because:** the fork's notes for agents still list them as layer libraries of this tree.
- **Related:** [the checkout as an overlay](innovations_tooling.md#the-checkout-as-an-overlay).

## Branches

Branches whose work is all on `main`, by a comparison with `origin/main` at `ef3f6f4`: `docs-plan-main`,
`tick-redesign`, `tick-rate`, `strata-as-overlays`, `plan-triage`, `game-loop-intro`, `documentation-standard`,
`client-walking-skeleton`, `quic-web-transport-path`, `relational-engine-incomplete-search`,
`dev/leave-paid-services`, `dev/vis-gate-loadclient`, `dev/vis-gate-live`, `work/halo-0` and
`worktree-spatial-fabric`. A local branch named `main` may be far behind `origin/main`, and a comparison against it
makes merged branches look unmerged.

Branches with work that isn't on `main`, each with its entry:

| Branch | Commit | What it holds | Entry |
| --- | --- | --- | --- |
| `spatial-fabric-version-003` and the ten branches it contains | `a5c81b1` | The 58 actions, the Lean models, the transcription, typed arguments | [the map host](innovations_map_host.md#the-58-stock-actions) |
| `overlay-unified-map-host` | `6e55bff` | One commit of pointers on top of the branch above | [one definition of an overlay](innovations_map_host.md#one-definition-of-an-overlay) |
| `spatial-fabric-accounts` | `8e5e8c6` | Accounts and the device grant | [accounts](innovations_map_host.md#accounts-and-the-device-grant) |
| `authority-on-role` | `6e11885` | The relay level, several instances, the actor scan | [the relay level](innovations_authority.md#the-relay-level-of-the-role) |
| `no-fnv-and-four-forms` | `8f1abb2` | Two FNV sites moved to BLAKE3 | [the scan for FNV](innovations_transport_and_hashing.md#the-scan-for-fnv) |
| `client-next` (local) | `ce00e54` | The client's hiding of the wearer's head | [hiding the head](innovations_client_and_editor.md#hiding-the-wearers-own-head) |
| `client-engine-pin` (local) | `1f5b1ae` | The custom engine build pinned by digest | [the engine pins](innovations_client_and_editor.md#the-engine-pins) |
| `vsekai-commons-design-fdb-style` | `fd6685b` | The two documents as Quarto source | [above](#the-two-documents-as-quarto-source) |
| `handover/desk-notes` | `5e57fb3` | The plan, studies, models and scripts | [above](#the-notes-branch) |

[`56469ef`]: https://github.com/V-Sekai-fire/datasource-commons/commit/56469efc036196a98f62051cb1a3f2821f621568
[`5b56400`]: https://github.com/V-Sekai-fire/datasource-commons/commit/5b564002f3dec12cc82f7793dd031e1d3b2e235d
[`CHANGELOG.md`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/CHANGELOG.md
[`f42fed0`]: https://github.com/V-Sekai-fire/datasource-commons/commit/f42fed0b7eed44664753b1ba07288c42befd4127
[`layers/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers
[`layers/vsekaiCommons/design/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/design
[plan]: CORE.md#countermeasures-and-plan
[states]: innovations.md#how-to-read-an-entry

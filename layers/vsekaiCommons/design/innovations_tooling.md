# Inventory: gates, builds and documentation tooling

This page lists what exists in this repository for judging and building the work: the gate runner and every gate with
what it proves, the records of frontier learning, the build outputs, and the tooling of these documents. It is one
page of [the inventory](innovations.md), which says how an entry is laid out and what each state means.

State of this page: written on December 24, 2026 from the tree at commit `ef3f6f4` and the branches named. Nothing was
run for it, so a gate's result isn't given here: this page says what each gate proves when it passes.

## Every gate

Each gate is one script under `gates/`. The 30 on `main`:

| Gate | What it proves | Planted controls, which must fail |
| --- | --- | --- |
| `clang-format` | The tree is formatted | None |
| `clang-tidy` | The files a change touches pass the static checks | None |
| `documentation` | Three sets of documents build as web, EPUB and PDF and pass seven checks; a second build gives the same bytes; a change to a page rebuilds no program | 28 faults planted in a copy of the sample set, 5 for the bundle, the old server, and a header change that must rebuild |
| `editor` | The editor's outputs evaluate, its hooks, licences, audit, public tests, web build and package pass | In the companion's own tests |
| `editor-sources` | Each pinned download still answers with the pinned size | None |
| `fdb-runtime` | The exported runtime links and reads; the store's tuple codec packs as the database's does | None in the script |
| `fdb-runtime-asan` | The same runtime under the address sanitizer | A read of freed memory must be stopped |
| `fdb-sidecar` | A one-process database starts and reports available | None |
| `fdbserver-lib` | A simulation program built apart from the tree passes under the simulator | A planted symbol in a separate symbol check |
| `feed-gate` | A granted player's grabs commit and its cubes are fed back by a live authority | An ungranted player commits nothing |
| `four_forms` | One script's committed forms are what the tools write and give the same answers | An edited graph, a missing line, swapped wires, three invalid graphs |
| `guestrv` | Seven interpreter workloads give one `Unseed` on two runs of two seeds, with no severity-40 event | None in the script |
| `layers` | Every directory under [`layers/`] (earlier version) puts its state in the database | A planted directory that doesn't |
| `morton-regen` | The committed C of the spatial codes is what Lean prints | None |
| `netphys-tools` | In 48 steps: the key inventory, the vendor-name scan, and the proofs and differentials of the authority and its interpreter | In each tool; two planted builds of the access check must exit non-zero |
| `netphysd-flow` | The authority on the database's runtime serves with no cluster; its edge keeps no stale state | None in the script |
| `netphysd-flow-asan` | No lease call resumes a freed frame | A planted resume |
| `netphysd-flow-sim` | The owner loop claims an island and commits fenced ticks under the simulator | None |
| `netphysd-seal` | A change to the fork's sources rebuilds neither the client library nor the runtime; the authority links and starts | A byte appended to a runtime source must move all three; no node id must fail |
| `no_fnv` | No FNV beyond a shrinking allowlist; BLAKE3 gives the reference's answers | Nine planted uses; one changed digest bit |
| `one_order` | Two hubs give one order of answers and events | No watch; unordered answers |
| `reverse_proxy_overlay` | An upper map answers what it holds and passes the rest down | No upstream; upstream first; a dropped relay; everything forwarded; index base of one |
| `spatial_fabric` | The map host has no thread; its document matches its code; its codecs, rules and guest pass | A planted thread; a deleted action; a wrong root certificate; no type rule; no write rule |
| `spatial_fabric_model` | The committed rule rows, gold answers and GDScript are what Lean prints | A changed header; three planted programs |
| `tick-lanes` | The Lean models build and the lane kernels don't depend on lane order | Two kernels with a race |
| `tidepool` | The reference game builds and two codecs round-trip | A negative coordinate; a wrong version; a corrupted field |
| `vis-gate` | On a live authority, each of four bots sees exactly the players within 50 m | A misplaced bot gets no verdict; feeding everyone everything is caught |
| `web_socket` | A session over a WebSocket reaches the guest | Unmasked frames; a wrong accept value; a dropped event |
| `web_transport_unreliable` | The same session over QUIC datagrams with loss | A dead network; no fragments; no recovery; no replay; a wrong path |
| `windows-cross` | The Windows programs build, export and import correctly, pass the runtime's tests, and a cluster keeps its data after a kill | A missing export; a foreign library import; a key never written |

Four more gates exist only on branches: `procedures` (both map branches), `accounts` (branch
`spatial-fabric-accounts`), and [`island_relay`][gates] and `actor_scan` (branch `authority-on-role`). Their entries are in
[the map host](innovations_map_host.md) and [the authority](innovations_authority.md).

## Judging

### The gate runner

- **What it is:** One command that runs every gate, keeps going after a failure, runs the gates with long cold builds
  last, and prints a table to paste in a pull request. A new script under `gates/` is in the run as soon as it exists.
  A gate passes only with exit status 0 and its own pass line.
- **Where:** `gates/run.py`, `gates/lib.sh`, [`flake.nix`] (earlier version) (the app `gates`).
- **State:** [built and gated][states], in the sense that it is the gate. It has no test of its own.
- **Evidence:** It replaced an earlier shell runner (commit `3b49437`) and eleven hosted workflows (commit `a2ae189`).
- **Used by:** [the plan](CORE.md#follow-up) and [gate](gate.md#running-the-gate).
- **Easy to forget because:** no hosted service checks a push, so a row marked "landed" was checked only if somebody
  ran this.
- **Related:** [what isn't in any gate](#what-is-built-and-in-no-gate).

### The publication boundary of the binary cache

- **What it is:** Built programs are uploaded to a public binary cache only by the gate runner, only after every gate
  passed, only for a fixed list of outputs, and never for an output that refers to a source tree, because the cache is
  public and the repository isn't.
- **Where:** `gates/run.py` (the `--push` option and its source pattern), [`flake.nix`] (earlier version) (`lib.publishedOutputs`).
- **State:** [built and ungated][states]. The refusal is code in the runner with no planted control.
- **Evidence:** The published list has thirteen outputs.
- **Used by:** nothing in the contract.
- **Easy to forget because:** the general upload commands of the cache's own tool would publish the source.
- **Related:** [the gate runner](#the-gate-runner).

### Frontier learning records

- **What it is:** Records of iterative work in one shape: what was tried, the success written before the run, the
  result, what was kept, and what wasn't measured.
- **Where:** [`CHANGELOG.md`] (earlier version) at the root (the authority: halo 0 for each session, three passes on the access check, the
  recruited role); `guests/microcKernel/CHANGELOG.md` (the vector instructions, eight iterations);
  [`guests/avbd/frontier.sh`] and the pages under [`guests/avbd/spike/`].
- **State:** [experiment with a recorded result][states], as each record gives it.
- **Evidence:** The root record includes a section on fixes to the grader itself.
- **Used by:** [gate](gate.md) and [the plan](CORE.md#countermeasures-and-plan).
- **Easy to forget because:** there are two files named [`CHANGELOG.md`] (earlier version) at the root and in the design directory's
  history, and a third in a guest; only one of them is this record.
- **Related:** [the vector-instruction ladder](innovations_interpreter_and_logic.md#the-vector-instruction-ladder).

### The layers rule

- **What it is:** A check that every directory directly under [`layers/`] (earlier version) has a file that touches the database, so that
  "layer" has one meaning.
- **Where:** `gates/layers.sh`, `gates/scripts/check_layers_are_fdb.py`.
- **State:** [built and gated][states]. Gate [`layers`][gates]; planted control: a planted directory that doesn't touch the database must
  be named.
- **Evidence:** the gate named the documents' tooling while it was a directory of its own under [`layers/`] (earlier version). The
  tooling is now `layers/vsekaiCommons/documentation/`, inside the layer that uses it, and the gate passes.
- **Used by:** [design notes](design_notes.md#the-layers-rule).
- **Easy to forget because:** Not applicable.
- **Related:** [the documentation standard](#the-documentation-standard).

### What is built and in no gate

- **What it is:** A list, so that "built" isn't read as "checked": the client's checks against a live server or a headset; the recruited role's
  simulation workload and its control; the layer's simulation driver; the two-node routing run; the conflict probe;
  the map host's listener on a real port; the physics guest's own frontier and translation checks; the Lean
  interpreter's proofs; the reference game's two-copy, relay and load scripts and its packet test; the control of the
  migrating main-loop workload.
- **Where:** each is in its own entry on the other pages.
- **State:** [built and ungated][states].
- **Evidence:** No script under `gates/` names any of them.
- **Used by:** the task [`handover`][plan].
- **Easy to forget because:** each has a pass rule and often a planted control, so it reads as gated.
- **Related:** [the gate runner](#the-gate-runner).

## Builds

### The checkout as an overlay

- **What it is:** The repository carries only the fork's own files. The upstream database source is fetched by the
  flake at a pinned tag and the fork's files are laid over it at build time. Filesets keep a change to notes, gates,
  the editor or the documents from rebuilding a program.
- **Where:** [`flake.nix`] (earlier version) (`upstreamFdbSource`, `fdbFileset`, `mkFdbSource`), [`nix-dev.md`] (earlier version).
- **State:** [built and gated][states]. Gates [`netphysd-seal`][gates] and [`documentation`][gates] each check that a change of one kind rebuilds
  nothing of another.
- **Evidence:** The import that made the tree an overlay is commit [`56469ef`]; history before it isn't in the
  repository.
- **Used by:** [design notes](design_notes.md).
- **Easy to forget because:** the fork's notes for agents still say the flake has no server output; it has
  `.#fdbserver`, and the gates build it.
- **Related:** [the seal](innovations_authority.md#the-seal).

### The runtime and the server as libraries

- **What it is:** The database's run loop, coroutines and client exported as a package that a program outside the tree
  links, and the server exported as a library so a simulation workload can be built apart from it. Each has a probe.
- **Where:** [`packaging/fdb-runtime/`] (earlier version), [`packaging/fdbserver-lib/`].
- **State:** [built and gated][states]. Gates [`fdb-runtime`][gates], [`fdb-runtime-asan`][gates] and [`fdbserver-lib`][gates].
- **Evidence:** Not applicable.
- **Used by:** the tasks [`authority_on_role`][plan] and [`speech_actor`][plan]: a new role or program starts from these.
- **Easy to forget because:** they are under [`packaging/`] (earlier version).
- **Related:** [the program on the database's own
  runtime](innovations_authority.md#the-program-on-the-databases-own-runtime).

### The Windows build

- **What it is:** The server, its command line, the authority and the seeder cross-built for Windows, with scripts
  that install them as services.
- **Where:** [`packaging/windows/`] (earlier version), [`cmake/llvm-mingw.cmake`] (earlier version), `gates/windows-cross.sh`.
- **State:** [built and gated][states]. Gate [`windows-cross`][gates], which runs the programs under a compatibility layer.
- **Evidence:** Not applicable.
- **Used by:** [the plan](CORE.md#countermeasures-and-plan): the authority stays on a machine beside the headset.
- **Easy to forget because:** Not applicable.
- **Related:** [the drive loop](innovations_authority.md#the-drive-loop).

### Hosting recipes

- **What it is:** A recipe for a single-node database on a small hosted machine, a recipe for a one-machine bench of
  the authority, and a recipe that builds the flake in a container.
- **Where:** `packaging/fly/sjc-leader-min/`, [`packaging/fly/vsekai-commons-bench/`], [`packaging/nix-docker/`].
- **State:** [parked][states]. The first one's page says "Parked 2026-12-20"; none is in a gate.
- **Evidence:** A one-line cluster file at the root, [`netphys-flow-proof.cluster`], looks like a proof's scratch file
  committed by accident.
- **Used by:** the task [`deploy`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [the editor's deployment](innovations_client_and_editor.md#the-editors-deployment).

### The flake's outputs

- **What it is:** The names a build is asked for. Programs: `libfdb_c`, `fdbserver`, `fdbcli`, [`fdb-runtime`][gates],
  [`fdb-runtime-asan`][gates], [`fdbserver-lib`][gates], `libnetphys`, `netphysd`, [`netphys-tools`][gates], `netphys-gate`, [`netphysd-flow`][gates],
  [`netphysd-flow-asan`][gates], [`netphysd-flow-sim`][gates], [`seed`] (earlier version), `netphys-wtclient`, `netphys-loadclient`, `spatial_fabric_tools`,
  `avbd-guest`, `tidepool-fire`, `atelier`. Probes: `fdb-runtime-probe`, `fdb-runtime-asan-probe`,
  `fdbserver-lib-probe`, `store-tuple-fdbclient-match`, `blake3_known_answers`. Sources and tools:
  `godot-engine-source`, `client-engine-windows`, `logic_language_tools`, `logic_language_diagrams`,
  `khronos_interactivity_schema`, `json_schema_validator`, `thorvg_tools`, `onnx-to-stablehlo`. Documents:
  `documentation_sample`, `documentation_guide`, `documentation_commons`, `documentation_site`. Windows:
  `libfdb_c-windows`, `fdb-windows`, `fdbserver-windows`, `netphysd-windows`. Apps: `gates`, `atelier-deploy`.
- **Where:** [`flake.nix`] (earlier version).
- **State:** [built and gated][states], each through the gate that builds it.
- **Evidence:** Not applicable.
- **Used by:** every task.
- **Easy to forget because:** the file is 1853 lines, and several outputs exist only so a gate has something to build.
- **Related:** [the checkout as an overlay](#the-checkout-as-an-overlay).

## Documents

### The documentation standard

- **What it is:** A Quarto extension in which a page takes its numbers, listings, equations and figures from source
  files, with path, line and attribution, and builds as a website, an EPUB and a PDF.
- **Where:** `layers/vsekaiCommons/documentation/standard/` (`lua/`, `render.sh`, `theme/`, `typst/`, `settings.json`).
- **State:** [built and gated][states]. Gate [`documentation`][gates].
- **Evidence:** It supersedes an earlier attempt on branch `vsekai-commons-design-fdb-style` (commit `fd6685b`), which
  rewrote the two documents as Quarto source.
- **Used by:** the tasks [`documents_rewrite`][plan] and [`publish_documents`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [the style guide and the sample set](#the-style-guide-and-the-sample-set).

### The glossary

- **What it is:** An index of the contract and of this inventory as cards: one term on one card, in one sentence, with
  how it works, why, where its code is, the page that has the full text, and one related published work found by its
  DOI. A card has a code of four levels, a figure that loops, a state, and a face that says how rare the like is among
  games.
- **Where:** `layers/vsekaiCommons/documentation/glossary/` (`terms.json`, `CITATION.cff`), the card shortcodes in
  `layers/vsekaiCommons/documentation/standard/lua/glossary.lua`, the player in
  `layers/vsekaiCommons/documentation/standard/js/card_player.js`, and the checks `gates/scripts/check_glossary.py` and
  `gates/scripts/glossary_references.py`.
- **State:** [built and gated][states]. Gate [`documentation`][gates]; planted controls: a path, a heading, a gate and a
  card that are not there, a card with no figure, a loop that jumps, a DOI that was never checked, and a player that
  moves for a reader who asked for less motion.
- **Evidence:** It was written on December 25, 2026 from the pages of this directory. Four faces are foil by the
  author's judgement: nothing in the tree compares a part with other games, so a person decides each face above common.
- **Used by:** nothing yet.
- **Easy to forget because:** a card is a copy of what a page says, so a change to a page can leave its card behind; the
  check sees a path or a heading that is gone, and not a sentence that is no longer true.
- **Related:** [the documentation standard](#the-documentation-standard), [the vector figure
  renderer](#the-vector-figure-renderer).

### The vector figure renderer

- **What it is:** Figures drawn from a description as straight paths with stroke lettering, written both as SVG and as
  an animation file, and played in the page by a vendored vector renderer.
- **Where:** `layers/vsekaiCommons/documentation/standard/lua/figure.lua`, `figure_lib.lua` in the same directory,
  `layers/vsekaiCommons/documentation/standard/js/figure_player.js`, `layers/vsekaiCommons/documentation/standard/vendor/thorvg/`.
- **State:** [built and gated][states]. Gate [`documentation`][gates]; planted controls: overlapping labels, an SVG outside the allowed
  subset, and a malformed animation file.
- **Evidence:** Exploded views in isometric projection are listed as not solved.
- **Used by:** the task [`documents_rewrite`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [the documentation standard](#the-documentation-standard).

### The page checks

- **What it is:** Seven checks of a built set: the PDF (margins, a stranded line at a page break), the website, the
  EPUB, the figures, the names, that two builds are the same, and the links.
- **Where:** `gates/scripts/documentation_check.py`, `gates/scripts/documentation_checks.sh`,
  `gates/scripts/documentation_controls.py`.
- **State:** [built and gated][states]. Gate [`documentation`][gates]; planted controls include a 300-character token, a table path that
  can't break, and a stranded paragraph line.
- **Evidence:** The guide says the stranded-line check can miss a break where both pages hold footnotes or tables.
- **Used by:** the task [`documents_rewrite`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [the published-name scan](#the-published-name-scan).

### The published-name scan

- **What it is:** A list of what a published page may and may not name: repositories of the organisation that answered
  as public on a stated date, and names no page may carry.
- **Where:** `gates/scripts/documentation_names.txt`, the `names` check of `gates/scripts/documentation_check.py`.
- **State:** [built and gated][states]. Gate [`documentation`][gates]; planted controls: a private repository, a machine name, an
  address, and an unlisted repository.
- **Evidence:** For the contract pages the check is advisory: the gate reports and doesn't fail.
- **Used by:** the tasks [`documents_rewrite`][plan] and [`publish_documents`][plan].
- **Easy to forget because:** the list of repositories that may be named is in the tree, so nobody has to ask.
- **Related:** [the scan for hosting names](innovations_authority.md#the-scan-for-hosting-names).

### The style guide and the sample set

- **What it is:** A guide of seven pages on how to write a page, cite a source and draw a figure, and a sample set of
  documents in which the gate plants its faults.
- **Where:** `layers/vsekaiCommons/documentation/guide/`, `layers/vsekaiCommons/documentation/sample/`.
- **State:** [built and gated][states]. Gate [`documentation`][gates].
- **Evidence:** Not applicable.
- **Used by:** the tasks [`documents_rewrite`][plan] and [`publish_documents`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [the documentation standard](#the-documentation-standard).

### The contract pages as a book

- **What it is:** A script that turns these Markdown pages into a Quarto book and writes its configuration at build
  time, with the sources and licences on a page of their own.
- **Where:** `layers/vsekaiCommons/design/prepare.sh`, `sources.json`, `sources_and_licences.qmd` and `adoption.json`
  in the same directory.
- **State:** [built and gated][states], with findings that are advisory: the gate reports them and doesn't fail. `adoption.json`
  sets every page to "report".
- **Evidence:** Not applicable.
- **Used by:** the task [`documents_rewrite`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [the page checks](#the-page-checks).

### The documents' site bundle

- **What it is:** The built documents packed with a front page for the site that the editor's deployment serves.
- **Where:** `layers/vsekaiCommons/documentation/site/index.html`, `gates/scripts/documentation_bundle.sh`,
  `gates/scripts/documentation_server.mjs`.
- **State:** [built and gated][states]. Gate [`documentation`][gates]; planted controls: five on the bundle, and the old server.
- **Evidence:** It hasn't been deployed.
- **Used by:** [front door](front_door.md#deployment); the tasks [`deploy`][plan] and [`publish_documents`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [the editor's deployment](innovations_client_and_editor.md#the-editors-deployment).

### The numbers file and the citation file

- **What it is:** `core.json` holds the numbers the pages fix, such as the tick's rate. `CITATION.cff` holds the
  citation, the list of pages and where each idea came from.
- **Where:** [`layers/vsekaiCommons/design/core.json`] (earlier version), [`layers/vsekaiCommons/design/CITATION.cff`] (earlier version).
- **State:** [built and ungated][states]. The link and table checks of the plan are kept outside the tree.
- **Evidence:** A second file named `core.json`, the reference game's, is at
  [`layers/vsekaiCommons/game/data/core.json`], and code reads each as "the contract".
- **Used by:** every page; the task [`interfaces`][plan].
- **Easy to forget because:** the checks that keep the plan's table and the pages' links honest are scripts on the
  orphan branch `handover/desk-notes` and aren't in a gate.
- **Related:** [the tick redesign](innovations_authority.md#the-tick-redesign).

[`56469ef`]: https://github.com/V-Sekai-fire/datasource-commons/commit/56469efc036196a98f62051cb1a3f2821f621568
[`CHANGELOG.md`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/CHANGELOG.md
[`cmake/llvm-mingw.cmake`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/cmake/llvm-mingw.cmake
[`flake.nix`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/flake.nix
[`guests/avbd/frontier.sh`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/frontier.sh
[`guests/avbd/spike/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/avbd/spike
[`layers/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers
[`layers/vsekaiCommons/design/CITATION.cff`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/design/CITATION.cff
[`layers/vsekaiCommons/design/core.json`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/design/core.json
[`layers/vsekaiCommons/game/data/core.json`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/layers/vsekaiCommons/game/data/core.json
[`netphys-flow-proof.cluster`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/netphys-flow-proof.cluster
[`nix-dev.md`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/nix-dev.md
[`packaging/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/packaging
[`packaging/fdb-runtime/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/packaging/fdb-runtime
[`packaging/fdbserver-lib/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/packaging/fdbserver-lib
[`packaging/fly/vsekai-commons-bench/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/packaging/fly/vsekai-commons-bench
[`packaging/nix-docker/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/packaging/nix-docker
[`packaging/windows/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/packaging/windows
[`seed`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/seed.cpp
[gates]: innovations_tooling.md#every-gate
[plan]: CORE.md#countermeasures-and-plan
[states]: innovations.md#how-to-read-an-entry

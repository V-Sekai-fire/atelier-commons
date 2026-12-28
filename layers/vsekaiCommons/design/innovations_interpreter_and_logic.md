# Inventory: the interpreter and the logic language

This page lists what exists in this repository for running guest programs and for the logic language: the RISC-V
interpreters, the guest programs that test them, the relational engine, and the forms of a script. It is one page of
[the inventory](innovations.md), which says how an entry is laid out and what each state means.

State of this page: written on December 24, 2026 from the tree at commit `ef3f6f4`. Nothing was run for it. A result
is quoted from the file that records it, and is marked "as recorded".

## The interpreters

### The FlowRV interpreter

- **What it is:** An interpreter of the `rv64imac` machine with scalar floating point, a flat memory arena, and guest
  calls against the surrounding transaction. It runs in slices, so a guest stays loaded between ticks.
- **Where:** [`fdbserver/netphys/FlowRV.h`] (earlier version) (the layer's copy); [`fdbserver/workloads/FlowRVStore.cpp`] (the interpreter
  as a simulation workload); [`fdbserver/netphys/tools/FlowRVReference.h`] (a reference copy for the differential).
- **State:** [built and gated][states]. Gates [`guestrv`][gates] (seven workloads, two seeds, two runs each, one `Unseed`, no severity-40
  event) and [`netphys-tools`][gates] ([`flowrv_differential`]).
- **Evidence:** See the next entry.
- **Used by:** [guest calls](guest_calls.md) and [logic](logic.md); every task that runs a guest.
- **Easy to forget because:** there are three copies of the step function, and a note elsewhere says the interpreter
  is "to be deleted" in favour of the one written in MicroC. It is still what runs.
- **Related:** [the differential](#the-interpreter-differential), [the interpreter written once in
  Lean](#the-interpreter-written-once-in-lean).

### The interpreter differential

- **What it is:** The layer's interpreter run against the reference copy: on 20,000 random floating-point programs
  with flag and rounding-mode access, on the resident physics guest through a scripted session, and with a count of
  calls into the host's floating-point environment.
- **Where:** [`fdbserver/netphys/tools/flowrv_differential.cpp`].
- **State:** [built and gated][states]. Gate [`netphys-tools`][gates], four steps; planted control: a loss of the accrued flags must be
  caught. The conversion cases are checked against the RISC-V specification's own table, because a differential can't
  see a rounding mode both copies get wrong.
- **Evidence:** The bound is at most 1 host floating-point call for each 1000 guest instructions.
- **Used by:** [tick](tick.md): one seed, one result.
- **Easy to forget because:** Not applicable.
- **Related:** [the FlowRV interpreter](#the-flowrv-interpreter).

### Deterministic floating point in the interpreter

- **What it is:** The rule that makes guest arithmetic the same on every run: operations in the default rounding mode
  make no call into the host's environment, other modes switch around the operation behind compiler barriers, and the
  host's sticky flags are folded into the guest's status lazily.
- **Where:** the header comments of [`fdbserver/workloads/FlowRVStore.cpp`] and [`fdbserver/netphys/FlowRV.h`] (earlier version);
  [`fdbserver/workloads/FlowRVStoreFloat.toml`]; [`fdbserver/workloads/guests/float_smoke_guest.c`].
- **State:** [built and gated][states]. Gate [`guestrv`][gates] (workload [`FlowRVStoreFloat`], which checks each result's bit pattern
  against a real implementation's).
- **Evidence:** Arithmetic in the round-to-nearest-away mode still rounds to nearest-even, as the header records;
  compilers emit that mode only for conversions.
- **Used by:** [geometric IR](geometric_ir.md#determinism) and [tick](tick.md).
- **Easy to forget because:** it is written only in source comments.
- **Related:** [exact numbers on graphics cards](innovations_physics_and_scale.md#the-accelerator-design).

### The interpreter written once in Lean

- **What it is:** A RISC-V interpreter written once in MicroC inside Lean and printed both to C and to a shading
  language, so the same step runs on a processor and on a graphics card. It is judged against the RISC-V formal model
  and the reference simulator.
- **Where:** `guests/microcKernel/lean/GuestRV.lean`, `guests/microcKernel/lean/GuestRVEmit.lean`,
  `guests/microcKernel/guestrv_proof.sh`, `guests/microcKernel/ACCELERATOR.md`.
- **State:** [experiment with a recorded result][states]. No gate runs it: `gates/guestrv.sh` tests the FlowRV workloads, not
  this.
- **Evidence:** As recorded on December 19, 2026: 512 machines and 21,778 instructions with 0 differences, and 256
  machines and 685,320 instructions matching FlowRV. On a graphics card it is 72 to 102 times slower than the same
  kernel printed directly. The multiply, atomic, compressed and floating-point extensions aren't implemented.
- **Used by:** nothing yet. [logic](logic.md) calls the running form GuestRV.
- **Easy to forget because:** "GuestRV" names two things: this interpreter, and the gate of the other one.
- **Related:** [the vector-instruction ladder](#the-vector-instruction-ladder), [the accelerator
  design](innovations_physics_and_scale.md#the-accelerator-design).

### The vector-instruction ladder

- **What it is:** Vector instructions added to the Lean interpreter by frontier learning: levels of 8 seeds and 128
  machines, success written before each run, and one planted defect for each level that must be caught 8 of 8.
- **Where:** `guests/microcKernel/CHANGELOG.md`, `guests/microcKernel/guestrv_frontier.sh`.
- **State:** [experiment with a recorded result][states]: after eight iterations, all ten levels 8 of 8 and all defects 8 of 8,
  as recorded on December 19, 2026.
- **Evidence:** The record keeps what went wrong: uncalibrated levels, a gap in the judge, and one real defect in
  stores past the end of the window. It also records a decision to follow the formal model "bug for bug", and that a
  second reading by a local language model made three claims that were all wrong.
- **Used by:** [gate](gate.md), as a worked example of the method.
- **Easy to forget because:** it is the fullest record of frontier learning in the tree and sits in a guest's own
  changelog.
- **Related:** [frontier learning records](innovations_tooling.md#frontier-learning-records).

### The guest as relational rules

- **What it is:** The resident physics guest's instructions expressed as microKanren-style rules and run by a small
  relational evaluator, to show the guest and the logic kernel can be one machine. The result is bit-identical to
  FlowRV for each tick.
- **Where:** [`fdbserver/netphys/FlowRVKanren.h`], [`fdbserver/netphys/tools/flowrv_kanren_differential.cpp`].
- **State:** [built and gated][states]. Gate [`netphys-tools`][gates]: `flowrv_kanren_differential gate` over 300 ticks; planted control:
  a swapped branch and an addition turned into a subtraction in the rules must diverge.
- **Evidence:** Self-modifying code isn't supported, as the header records.
- **Used by:** [logic](logic.md) and [geometric IR](geometric_ir.md#two-irs-joined-at-the-logic-basis).
- **Easy to forget because:** one line of the logic page names it, under conversions, and it is a header among the
  authority's sources. It bears on whether the guest form and the relational kernel can agree.
- **Related:** [the relational engine](#the-relational-engine).

### Lean programs as guests

- **What it is:** A way to build a Lean 4 program into one static `riscv64` guest: the project is compiled to C and
  linked with a patched Lean runtime that has no event loop and no TLS library.
- **Where:** [`guests/lean/`] ([`cmake/`] (earlier version), `patches/runtime-guest.patch`, `examples/hello/`).
- **State:** [built and ungated][states]. Its own test has a control that must fail; no gate of this repository runs it.
- **Evidence:** It links only the core library, as its page records.
- **Used by:** the physics guest; [logic](logic.md#what-the-guest-form-lacks).
- **Easy to forget because:** it is a vendored tree with its own licence and page.
- **Related:** [the physics guest](innovations_physics_and_scale.md#the-physics-guest).

## Guest programs and the calls they make

### The guest call interface

- **What it is:** The calls a guest makes to its host: stage a byte write, read a byte value, commit under a guard,
  start a query and take its next answer, report and exit.
- **Where:** [`fdbserver/workloads/flowrvstore_guest.h`]; [guest calls](guest_calls.md).
- **State:** [built and gated][states]. Gate [`guestrv`][gates].
- **Evidence:** Not applicable.
- **Used by:** [guest calls](guest_calls.md); the task [`four_forms`][plan].
- **Easy to forget because:** Not applicable.
- **Related:** [the guarded commit](#the-guarded-commit).

### The guarded commit

- **What it is:** A guest's commit carries a key, a writer and a mode: claim (the holder is nobody or the writer),
  keep (the holder is the writer) or release. The host answers committed, denied or conflict. It is an owner lease in
  one guest call.
- **Where:** [`doGuardedCommit`] (earlier version) in [`fdbserver/netphys/NetphysCore.h`] (earlier version) and in [`fdbserver/workloads/FlowRVStore.cpp`].
- **State:** [built and gated][states]. Gate [`guestrv`][gates], through the workloads below.
- **Evidence:** Not applicable.
- **Used by:** [guest calls](guest_calls.md).
- **Easy to forget because:** the island lease is a second, separate lease mechanism in the same layer.
- **Related:** [island leases](innovations_authority.md#island-leases-and-fencing).

### The engine's main loop as a migrating guest

- **What it is:** The fixed-timestep main loop of the engine as a guest. One interpreter claims a lease, advances 64
  frames and commits the tick and accumulator each frame; a fresh interpreter resumes from the committed rows and
  reaches 128.
- **Where:** [`fdbserver/workloads/FlowRVStoreGodotMainLoop.toml`],
  [`fdbserver/workloads/FlowRVStoreGodotMainLoop-control.toml`], [`fdbserver/workloads/guests/godot_mainloop_guest.c`].
- **State:** [built and gated][states]. Gate [`guestrv`][gates] runs the migration. The planted control (a second node that ignores the
  rows and reports 64) has its own definition, but the gate's list doesn't name it, so the control isn't run.
- **Evidence:** "node A reports 64, a fresh node B resumes and reaches 128", as recorded in the earlier product
  document.
- **Used by:** [tick](tick.md#restoring-or-moving-an-island); the task [`roles_together`][plan].
- **Easy to forget because:** live migration of a guest through committed rows was shown once and is filed as a test
  definition.
- **Related:** [ghosts and failover](innovations_authority.md#ghosts-and-failover).

### The small test guests

- **What it is:** Guests that each test one thing: byte writes, floating point, a stored rule that derives a content
  type, the query interface, a guest loaded from content-addressed rows, and the access check.
- **Where:** [`fdbserver/workloads/guests/`]; the definitions [`FlowRVStoreByteSmoke.toml`], [`FlowRVStoreFloat.toml`],
  [`FlowRVStoreCtype.toml`], [`FlowRVStoreQuery.toml`], [`FlowRVStoreElf.toml`] and [`FlowRVStoreRebac.toml`] in
  [`fdbserver/workloads/`] (earlier version).
- **State:** [built and gated][states]. Gate [`guestrv`][gates].
- **Evidence:** Not applicable.
- **Used by:** [guest calls](guest_calls.md).
- **Easy to forget because:** Not applicable.
- **Related:** [grants as rules](innovations_authority.md#grants-as-rules-in-the-relational-engine).

### The authority written as a guest

- **What it is:** An early trial that put the authority's own decision in a guest: it passes when no fork occurs, at
  least one conflict is seen and at least one commit lands.
- **Where:** [`fdbserver/workloads/FlowRVStore-netphys.toml`], [`fdbserver/workloads/guests/netphys_authority_guest.c`],
  [`fdbserver/workloads/guests/netphys_authority_core.h`], [`fdbserver/workloads/guests/netphys_guest_mock_test.c`].
- **State:** [parked][states]. The gate's list doesn't name it; the authority's decision moved to the host as `rebacApply`.
- **Evidence:** None recorded.
- **Used by:** nothing yet.
- **Easy to forget because:** Not applicable.
- **Related:** [relationship-based access control](innovations_authority.md#relationship-based-access-control).

### Guests stored by content address

- **What it is:** A guest's file is rows keyed by name, digest and chunk index, folded back in key order by a stored
  rule, so the program a node runs is data that the cluster holds.
- **Where:** [`loadGuestElf`] (earlier version) in [`fdbserver/netphys/NetphysCore.h`] (earlier version); the `asset` keyspace in
  [`fdbserver/netphys/RelEngine.h`] (earlier version); [`fdbserver/netphys/Sha256.h`]; [`fdbserver/workloads/FlowRVStoreElf.toml`].
- **State:** [built and gated][states]. Gate [`guestrv`][gates] (workload `FlowRVStoreElf`); the live path is exercised by [`feed-gate`][gates].
- **Evidence:** The digest is SHA-256, written out in the tree.
- **Used by:** [content format](content_format.md); the task [`character_publish`][plan].
- **Easy to forget because:** the content artifact format names a different chunker and digest, so there are two
  content-addressing schemes here.
- **Related:** [the chunker and index](innovations_transport_and_hashing.md#the-chunker-and-index).

## The relational engine and the forms of a script

### The relational engine

- **What it is:** Rules and facts as rows. A query is resolved on the host by a depth-bounded search with fuel; every
  read is in key order, so the answer is the same on every run. Facts carry a reverse index so a relation can be
  walked from either side.
- **Where:** [`fdbserver/netphys/RelEngine.h`] (earlier version) (the layer's copy, over the transaction seam);
  [`fdbserver/workloads/RelEngine.h`] and [`fdbserver/workloads/RelEngine.cpp`] (the workload's copy).
- **State:** [built and gated][states]. Gates [`guestrv`][gates] (the query, content-type and access workloads) and [`spatial_fabric`][gates] (the
  map's rules).
- **Evidence:** Since commit `0a185a0`, `queryComplete` says whether a search ran to its end; before it, a search that
  stopped at its fuel looked like "no answer". The comparisons less-than, less-or-equal and not-equal were added as
  builtins with it.
- **Used by:** [logic](logic.md) and [verbs](verbs.md); the tasks [`four_forms`][plan], [`map_merge`][plan] and [`inventory_store`][plan].
- **Easy to forget because:** two copies exist, and the map host, the scene rows and the metrics grant all read the
  layer's copy, so a change made in the workload's copy changes none of them.
- **Related:** [the guest as relational rules](#the-guest-as-relational-rules), [the map's rules in
  Lean](innovations_map_host.md#the-rules-of-the-map-in-lean).

### One script in its forms

- **What it is:** One script, a cube that toggles, held as gdrel text, as GDScript text, as a glTF interactivity graph
  and as a shrubbery tree, with six questions that every running form must answer alike.
- **Where:** `layers/vsekaiCommons/logic/toggle.gdrel`, `toggle.gd`, `toggle.gltf`, `toggle.shrubbery` and
  `questions.txt` in the same directory; `gates/four_forms.sh`.
- **State:** [built and gated][states]. Gate [`four_forms`][gates]: the committed forms are what the pinned tools write, the running
  forms give the same answers, and the graph is valid against the Khronos schemas. Planted controls: a graph edited by
  hand, a script with its toggle line missing, swapped select wires, and three invalid graphs.
- **Evidence:** Three forms are gated. The guest form of the example isn't built, and no tool reads a shrubbery tree
  back into a program, as [logic](logic.md#what-has-landed) records.
- **Used by:** [logic](logic.md); the tasks [`four_forms`][plan] and [`script_in_3d`][plan].
- **Easy to forget because:** the directory is named `logic` and holds four small files; the tools are fetched by the
  flake (`.#logic_language_tools`, `.#logic_language_diagrams`) from [`V-Sekai-fire/hidama-logic-language`] and aren't
  in the tree.
- **Related:** [the GDScript reading of the map's rules](innovations_map_host.md#the-gdscript-reading-of-the-rules).

### The whole engine as a guest

- **What it is:** A proposal to run the engine itself inside the interpreter.
- **Where:** [design notes](design_notes.md#scope); the engine source is fetched at `.#godot-engine-source`, pinned in
  [`flake.nix`] (earlier version) and described in [`guests/README.md`] (earlier version).
- **State:** [decided not built][states]. The design notes put it out of scope. The vendored engine tree of 14,438 files was
  replaced by a fetch, and [`guests/README.md`] (earlier version) records that the recipe no longer reproduces that tree.
- **Evidence:** See above.
- **Used by:** nothing.
- **Easy to forget because:** the pin is still in the flake, so the idea looks alive.
- **Related:** [the engine pins](innovations_client_and_editor.md#the-engine-pins).

[`cmake/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/cmake
[`doGuardedCommit`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysCore.h#L400
[`fdbserver/netphys/FlowRV.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/FlowRV.h
[`fdbserver/netphys/FlowRVKanren.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/FlowRVKanren.h
[`fdbserver/netphys/NetphysCore.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysCore.h
[`fdbserver/netphys/RelEngine.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/RelEngine.h
[`fdbserver/netphys/Sha256.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/Sha256.h
[`fdbserver/netphys/tools/flowrv_differential.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/flowrv_differential.cpp
[`fdbserver/netphys/tools/flowrv_kanren_differential.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/flowrv_kanren_differential.cpp
[`fdbserver/netphys/tools/FlowRVReference.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/FlowRVReference.h
[`fdbserver/workloads/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads
[`fdbserver/workloads/FlowRVStore-netphys.toml`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/FlowRVStore-netphys.toml
[`fdbserver/workloads/FlowRVStore.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/FlowRVStore.cpp
[`fdbserver/workloads/flowrvstore_guest.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/flowrvstore_guest.h
[`fdbserver/workloads/FlowRVStoreElf.toml`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/FlowRVStoreElf.toml
[`fdbserver/workloads/FlowRVStoreFloat.toml`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/FlowRVStoreFloat.toml
[`fdbserver/workloads/FlowRVStoreGodotMainLoop-control.toml`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/FlowRVStoreGodotMainLoop-control.toml
[`fdbserver/workloads/FlowRVStoreGodotMainLoop.toml`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/FlowRVStoreGodotMainLoop.toml
[`fdbserver/workloads/guests/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/guests
[`fdbserver/workloads/guests/float_smoke_guest.c`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/guests/float_smoke_guest.c
[`fdbserver/workloads/guests/godot_mainloop_guest.c`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/guests/godot_mainloop_guest.c
[`fdbserver/workloads/guests/netphys_authority_core.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/guests/netphys_authority_core.h
[`fdbserver/workloads/guests/netphys_authority_guest.c`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/guests/netphys_authority_guest.c
[`fdbserver/workloads/guests/netphys_guest_mock_test.c`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/guests/netphys_guest_mock_test.c
[`fdbserver/workloads/RelEngine.cpp`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/RelEngine.cpp
[`fdbserver/workloads/RelEngine.h`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/RelEngine.h
[`flake.nix`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/flake.nix
[`flowrv_differential`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/tools/flowrv_differential.cpp
[`FlowRVStoreByteSmoke.toml`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/FlowRVStoreByteSmoke.toml
[`FlowRVStoreCtype.toml`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/FlowRVStoreCtype.toml
[`FlowRVStoreElf.toml`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/FlowRVStoreElf.toml
[`FlowRVStoreFloat.toml`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/FlowRVStoreFloat.toml
[`FlowRVStoreFloat`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/FlowRVStoreFloat.toml#L7
[`FlowRVStoreQuery.toml`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/FlowRVStoreQuery.toml
[`FlowRVStoreRebac.toml`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/workloads/FlowRVStoreRebac.toml
[`guests/lean/`]: https://github.com/V-Sekai-fire/datasource-commons/tree/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/lean
[`guests/README.md`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/guests/README.md
[`loadGuestElf`]: https://github.com/V-Sekai-fire/datasource-commons/blob/80647fbf7c9b8402b6f74e88bd03b4a83fa6d514/fdbserver/netphys/NetphysCore.h#L465
[`V-Sekai-fire/hidama-logic-language`]: https://github.com/V-Sekai-fire/hidama-logic-language
[gates]: innovations_tooling.md#every-gate
[plan]: CORE.md#countermeasures-and-plan
[states]: innovations.md#how-to-read-an-entry

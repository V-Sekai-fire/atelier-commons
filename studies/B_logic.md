# B. The logic language's four forms (condensed from the sub-study's report)

Read-only; nothing built or run. HLL = `V-Sekai-fire/hidama-logic-language` at `e54717f71784169fad272a09ed5a27f752d31e90`
(= its `main` head; pinned at `flake.nix:589-593` on `spatial-fabric-version-003`). The proposal texts in section 4
are hand-derived from the grammar and have not been compiled.

## 0. Pins and revisions

| Item | Finding |
|---|---|
| Flake builds | only `gdrel_to_json`, `vkrc`, `vkr_native` (`flake.nix:598-614`); not `vkr_guest.elf`, `vkr_flowrv`, `gdrel_diagrams`, `gltf_to_gdrel.py` |
| Tags | one: `archive/gltf-interactivity-relations` (2026-12-11) on `0ce6ab2`, not an ancestor of main. It archived the OLD operation vocabulary and its C++ codec (`.gltfarchive/codec/vsirel.cpp`: `flow/choose`, `math/unify`, `variable/fresh`, `type/pair`, `relation/call`), not glTF as a carrier |
| glTF form at the pin | alive: `gdrel_to_json` writes `extensions.KHR_interactivity` plus draft vendor extension `VSEKAI_interactivity_relations` (`event/apply`, `flow/case`, `type/match`, `match/fresh`, `type/tuple`) |
| Khronos revision | the merged-specification shape of `extensions/2.0/Khronos/KHR_interactivity` (root `graph`/`graphs`; `types, variables, events, declarations, nodes`; nodes with `declaration`, `values`, `flows`, `configuration`). HLL names no commit. Evidence cannot tell `2ec839a` (PR #2293) from `8f63bfc` (`draft-2.1` head, where the extension is in the tree): unpinned within that range |
| File named in the brief | `fdbserver/workloads/FlowRVKanren.h` exists on neither ref; it is `fdbserver/netphys/FlowRVKanren.h` |

## 1. What each form is

| Form | What it is |
|---|---|
| gdrel | two text surfaces over one P-tree: shrubbery surface (`*.gdrel`: `relation`, `solve`, `any`, `given`, `=~`, `on start:`, `on tick:`, `on select n:`, `var`, `:=`, `pointer type "/path" := e`) and GDScript surface (`func`, `any([...])`, `given(func(v): ...)`, `type_match`, `_ready`/`_process`/`_on_select_N`). `relations/compiler/gdrel.cpp` (`Reader :213`, `Translator :564`, `GdReader :1419`, `to_gd :2774`); words from `relations/std/interactivity.gdrel`; mapping in `relations/spike/gdscript-surface/MAPPING.md` |
| shrubbery ("kanren") | the grouped token tree `(multi (group …) (block …) (alts …) (parens …) (op …))`; printed by `shrubbery_sexp` (`gdrel.cpp:340`); also defined in gdrel itself, `relations/std/shrubbery.gdrel` (728 lines) |
| glTF interactivity | glTF 2.0 JSON with `KHR_interactivity` + the vendor extension; written by `gdrel_to_json` (`gdrel.cpp:1374`), read by `vkrc` and `relations/tools/gltf_to_gdrel.py` |
| GuestRV | `vkrc <asset.gltf> <guest.elf> <out.elf>` writes goal bytecode into the `.vkrprog` section of a fixed runtime ELF (`vkrc.cpp:1230-1264`); runtime `relations/runtime/vkr_runtime.cpp` + KanrenSlang kernel. Built **rv64gc / lp64d**, not rv64imac (`relations/tests/build.sh:17-18`) |

`gdrel_to_json` modes (`gdrel.cpp:2838-2907`): plain (gdrel → JSON), `--bake`, `--gd` (GDScript surface → JSON), `--to-gd`,
`--shrubbery`, `--tokens`, `--sexp` (re-prints only).

Two unrelated kernels share the name: the KanrenSlang kernel (`relations/`, runs vkr bytecode) and `RelEngine`
(`fdbserver/netphys/RelEngine.h`, 522 lines; its own binary rule rows `("rule", head, id)` and facts `("edb", rel, a0, a1)`,
top-down SLD, bounded). No tool converts gdrel, shrubbery or graph JSON to RelEngine rows; the only bridge is this
tree's Lean model, which prints both.

`FlowRVKanren.h`: translates an RV64 guest ELF into one rule per basic block (`translateElf :208-294`), each body literal
`rv(word, pc)` carrying the raw instruction word that FlowRV's own step executes (`:441`). Only control flow becomes
rule structure. Gate: `flowrv_kanren_differential` (300 ticks bit-identical; controls `swapBranchTargets`, `addAsSub`),
`gates/netphys-tools.sh:185-190`. It is not a conversion to shrubbery or gdrel.

## 2. The twelve arrows (G GuestRV, D gdrel, I glTF, S shrubbery)

| Arrow | State | Where / how run | Tested |
|---|---|---|---|
| D→S | exists upstream | `gdrel_to_json --shrubbery in.gdrel out.sexp` | HLL `ci.yml:41-48,88-97`; not gated here |
| S→D | missing | `--sexp` only re-prints | no |
| D→I | **exists, gated here** (`--gd` path) | `gdrel_to_json [--gd] in out.json` | `gates/scripts/spatial_fabric_logic.sh:19` from `gates/spatial_fabric_model.sh:80-87` |
| I→D | partial, upstream | `python3 tools/gltf_to_gdrel.py model.gltf out.gdrel`; plain KHR operations only | HLL `pages.yml:59-61`; not in the flake |
| I→S, S→I | missing as file tools | only by composition / in memory | no |
| I→G | partial, upstream | `vkrc asset.json vkr_guest.elf out.elf`; no `event/onSelect`, no `pointer/set`; an unsupported flow operation silently ends the flow (`vkrc.cpp:891`); rv64gc | `run_tests.sh` only; not here |
| D→G | by composition | D→I then I→G | as I→G |
| S→G, G→I, G→D | missing | | |
| G→S | not in the sense meant | `FlowRVKanren.h` gives RelEngine-style block rules, gated here | |

## 3. What this tree runs

Lean (`fdbserver/spatial_fabric/lean/LogicLanguage.lean`, `MapRules.lean`) → `lake exe spatial_fabric_emit` prints
`map_rules_gen.h` (RelEngine rows served to the guest), `rules_gold.txt` and `gdscript/` (`map_rules.gd`, `world.gd`,
`deep.gd`, `questions.txt`, `planted_{0,1,2}.gd`). `guest/map_guest.c` is hand-written rv64imac C that asks the rules by
ECALL `CALL_QUERY = 5`; it is not generated from a script. `spatial_fabric_logic.sh`: for each question,
`gdrel_to_json --gd` → `vkrc` → `vkr_native`, answers must equal the model's; each planted program must NOT give the
expected answers (planted_1: swapped operands of `math_lt`; planted_2: `msf_may_write` rules dropped; planted_0:
`msf_type_violation` altered, exact defect not confirmed). The glTF form is a transient `program.json`; shrubbery is
never produced; no guest is made from a script.

## 4. Proposal: one script round the square

Script: glTF node 0 is a cube with `KHR_node_selectability`; a press toggles `lit` and sets material 0's base colour.

gdrel:

```
on start:
  var lit = false

on select 0:
  lit := not(lit)
  pointer float4 "/materials/0/pbrMetallicRoughness/baseColorFactor" := select(lit, float4(1.0, 0.8, 0.2, 1.0), float4(0.2, 0.2, 0.2, 1.0))
```

(`pointer float4` is unverified; only `float3` is attested.) glTF graph: declarations `variable/get`, `math/not`,
`math/select`, `event/onStart`, `event/onSelect` (extension `KHR_node_selectability`, `nodeIndex` 0), `variable/set`,
`pointer/set`; flow onSelect → variable/set → pointer/set. Guest: either extend `vkrc`/runtime (onSelect entry,
pointer/set effect, rv64imac build with soft-float), or a small freestanding rv64imac C guest in the manner of
`map_guest.c` (press reads the `lit` fact, writes its complement and the property row).

Questions that must agree in all forms: after start `lit=false`; press 0 → `lit=true`, `(1, 0.8, 0.2, 1)`;
press 0,0 → `lit=false`, `(0.2, 0.2, 0.2, 1)`; press 0,0,0 → as press 0; press 1 → nothing written; press 1,0 → as press 0.

Arrows to build, smallest set: (1) D→S gate step (exists); (2) S→I, a `--from-shrubbery` mode feeding the existing
translator, bytes equal to D→I; (3) I→D, bring `gltf_to_gdrel.py` into the flake; (4) I→G, the real work; (5) G against
D by behaviour (a runner feeding presses to the guest on FlowRV). G→I, G→D, G→S need not be built.

Controls: glTF swapped edge (exchange `a` and `b` of the select) → press 0 gives the dark colour; gdrel dropped rule
(delete `lit := not(lit)`) → press 0,0 equals press 0; guest changed instruction (a `-DPLANT_…` build storing `lit`
unchanged, as `flake.nix:763-768` does) → third press differs from first.

## 5. The smallest functional step this makes possible, its success check and planted control

Commit `toggle.gd` beside `fdbserver/spatial_fabric/gdscript/`; a gate step, with the tools the flake already builds,
compares `gdrel_to_json --gd` output with a committed `toggle.gltf.json` byte for byte (D→I) and passes the
`--shrubbery` tree through `--sexp` unchanged (D→S), and checks the graph has exactly one `event/onSelect` with
`nodeIndex` 0, one `variable/set`, one `pointer/set` fed by the `math/select`. Control: `toggle_planted.gd` with the
`lit := not(lit)` line dropped must fail both checks. It cannot yet run the press: `vkr_native` has no select entry, so
the next step is adding `gdrel_diagrams` (the only existing interpreter of select plus pointer) to the flake's tools.

# Handover from the desk, 24 December 2026

This branch is not for merging. It parks what existed only on one desk so the work can go on from another machine.
It holds the approved plan, the brief every worker was given, the read-only studies, two small models and a few
scripts. The code itself is on `main` and on the branches of the draft pull requests listed below.

## Where the work is

- `main`: the decided plan and the contract as one-subject pages (`layers/vsekaiCommons/design/`), the tick
  redesign and transaction timeouts, BLAKE3 and the no-FNV gate, the logic script in three of its four forms,
  the client (`client/`) with pose sources that need no OpenXR, the joint display, pointing by a plain cone pick
  with a seam for the engine's C++ lasso, and the documentation tooling with its gate.
- Draft pull requests: #21 the map host (58 actions, checked against a real MySQL, the stock transcription,
  typed arguments); #40 accounts in the map host, stacked on #21; #41 the first FNV sites replaced; #43 the
  authority on the recruited role; #44 the VRM body in the client; #45 an earlier prose rewrite kept as a record.
  #42 (documentation tooling) is now on `main`.
- The engine: `V-Sekai-fire/godot-4-8-stable`, branches `engine/transport-speech-lasso-first` (built and checked
  as a Windows editor) and `engine/transport-speech-lasso-transparency` (building when this was written).
- Issues #22 to #38 hold the triaged bugs.

## What existed only on the desk and is NOT in this branch

- Work in progress that workers had not committed: the VRM arms and capsule colliders (client), the relay on the
  recruited role and its several-instances visibility test (authority), the second engine build and its checks.
- Built engine binaries (a Windows editor), to be published as a registry package.
- The scratch MySQL replay harness and its transcripts. By the operator's rule MySQL stays outside the tree, so
  they are not here; `fdbserver/spatial_fabric/design/stock/measured.md` on #21 records what was measured.
- Sign-in credentials, held in the desk's secret store and not in any repository.

## Rules the operator set, in force for whoever continues

Every step is functional (a working system after each landing). Presence claims are proven by the visibility
check against an oracle, per viewer per tick, with planted misses, on 8 of 8 seeds. Several instances of the
same role must be tested together, judged by that check. Server code is FoundationDB actors on recruited roles.
Bots and players use one interface. No FNV; BLAKE3. The GDScript lasso is forbidden; the C++ lasso only. A
FoundationDB transaction's timeout is chosen, up to five seconds. Documentation goes to `main` as the work goes;
published pages name no person and no internal infrastructure, and attribution passes through from its source.
Tests must not need OpenXR. MySQL is never in the tree, the flake or a gate. Funding ends on 25 December 2026.

# Critical path only — scope reduction

## Goal

Reduce the work to the single critical path — SCULPT → COMMIT → SEEN →
SAVE AND SHARE — and leave everything else untouched until this path
is done.

## Current context / assumptions

- Workspace: `/home/ernest.lee/atelier-commons` (git HEAD `6781f7d5`).
- The critical path is one build commit end-to-end:
  1. SCULPT: a build command arrives as a class-128 packet, type 2.
  2. COMMIT: `netphys::buildApply` commits `("build", zone, gid)` and
     `("work", addr)` rows in one fenced transaction.
  3. SEEN: only on `OUT_COMMITTED`, a `WORLD_PLACE` op is queued for the
     next tick and published through the existing halo-0 feed.
  4. SAVE AND SHARE: the two rows above are the durable save; publishing
     is the `work` row under its circle. No inventory UI, no S3.
- Everything else is out of scope until this path is green: ternary,
  portrait guesser, voice, party, Like, accounts, S3 publishing,
  inventory wrist UI, image-to-3d, body/gpu-skin/garment stages.
- Uncommitted changes already exist on this path and must be kept:
  `fdbserver/netphys/NetphysWire.{h,cpp}`, `netphysd_main.cpp`,
  `NetphysBuild.h`, `tools/build_differential.cpp`,
  `layers/vsekaiCommons/design/commands.md`, `core.json`,
  `fdbserver/netphys/CMakeLists.txt`. Do not revert or commit them in
  this task.

## Architecture / proposed approach

The critical path is the seven files above plus their design pages.
Nothing else is touched. The work stops at a committed, visible,
durable build; every other stage of the larger pipeline waits.

## Step-by-step tasks

### 1. Confirm the scope is the seven files

```bash
git -C /home/ernest.lee/atelier-commons status --short
```

Expected output: only the seven paths listed under Current context,
nothing else. Any additional modified or untracked path is out of
scope — leave it alone.

### 2. Verify the build gate compiles

```bash
export PATH=/nix/var/nix/profiles/default/bin:$PATH
cd /home/ernest.lee/atelier-commons
nix build .#netphysd --no-link
```

Expected: exit code 0 and a built `netphysd` derivation. If a
dependency fails, record which derivation failed and stop — do not
fix unrelated dependencies in this task.

### 3. Run the build gate

```bash
nix build .#build_differential --no-link
```

Expected: the `build_differential` binary builds and exits 0 with
all doctest cases passing. If the attribute does not exist, build
the netphysd target and run its differential from the build tree
instead, and record which path worked.

### 4. Stop there

Do not start any other stage. Report the build result and the gate
result, and nothing else.

## Tests / validation

- Scope check: step 1 output lists only the seven critical-path
  paths.
- Build: step 2 exits 0.
- Gate: step 3 exits 0 with all cases passing.

## Risks, tradeoffs, and open questions

- The nix build may fail on a dependency unrelated to this path
  (the full FDB tree is fetched by the flake). A dependency failure
  is reported as-is; fixing it is a separate task.
- The gate target name is unverified — step 3 falls back to running
  the differential from the build tree if the attribute is absent.

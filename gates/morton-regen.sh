#!/usr/bin/env bash
# morton-regen -- the committed Morton C is what the Lean specs generate
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "Regenerate the Morton C from the Lean specs" <<'STEP'
nix develop --print-build-logs .#morton-lean --command bash -euo pipefail -c '
  cd layers/vsekaiCommons/morton/lean
  lake build
  lake env lean --run Export.lean ..
'
STEP

step "The committed C matches the spec (fail on drift)" <<'STEP'
if ! git diff --exit-code -- \
  layers/vsekaiCommons/morton/morton2d_gen.c layers/vsekaiCommons/morton/morton2d_gen.h \
  layers/vsekaiCommons/morton/scan_run_gen.c layers/vsekaiCommons/morton/scan_run_gen.h \
  layers/vsekaiCommons/morton/row_gen.c layers/vsekaiCommons/morton/row_gen.h; then
  echo "FAIL: layers/vsekaiCommons/morton generated C is out of sync with the Lean spec. Run, in layers/vsekaiCommons/morton/lean: lake build && lake env lean --run Export.lean .." >&2
  exit 1
fi
STEP

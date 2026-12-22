#!/usr/bin/env bash
# tick-lanes -- the tick model builds, its map phases are order-independent and its race controls are refused
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "Build the model and run the race-check gate" <<'STEP'
nix develop --print-build-logs .#morton-lean --command bash -euo pipefail -c '
  cd guests/microcKernel/lean
  lake build TickLanes VisCheck TickLanesEmit microc_kernel_emit
  # tick_lanes_emit exits non-zero if a map phase is not order-independent or a control is accepted.
  lake exe tick_lanes_emit "$WORK/tick-lanes-out"
'
echo "race-check gate passed: map phases order-independent, controls refused"
STEP

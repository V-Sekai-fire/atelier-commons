#!/usr/bin/env bash
# tidepool -- the game layer builds and its row codec tests pass
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "Build the game layer against .#fdb-runtime (.#tidepool-fire)" <<'STEP'
nix build --print-build-logs '.#tidepool-fire' -o result-tidepool
STEP

step "decode_xy_test" <<'STEP'
result-tidepool/bin/decode_xy_test | tee "$WORK/decode_xy.log"
grep -F 'DECODE_XY_PASS' "$WORK/decode_xy.log"
STEP

step "sim_row_test" <<'STEP'
result-tidepool/bin/sim_row_test | tee "$WORK/sim_row.log"
grep -F 'SIM_ROW_RZ3_PASS' "$WORK/sim_row.log"
STEP

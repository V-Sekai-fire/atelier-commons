#!/usr/bin/env bash
# spatial_fabric_model -- the logic language's Lean model holds its hand-worked answers, and the committed rule rows and gold answers are what it prints
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# The emitter checks the model against answers worked by hand before it prints anything, and checks that each
# planted defect in the model changes an answer. It prints PASS only when both hold.
step "Build the model and print from it" <<'STEP'
mkdir -p "$WORK/out"
out="$WORK/out"
nix develop --print-build-logs .#morton-lean --command bash -euo pipefail -c "
  cd fdbserver/spatial_fabric/lean
  lake build spatial_fabric_emit
  lake exe spatial_fabric_emit '$out'
" | tee "$WORK/model.log"
grep -F 'SPATIAL_FABRIC_MODEL_PASS' "$WORK/model.log"
grep -E '[1-9][0-9]* hand-worked answers hold, [1-9][0-9]* planted controls caught' "$WORK/model.log"
STEP

step "The committed rule rows and gold answers are what the model prints (fail on drift)" <<'STEP'
status=0
cmp "$WORK/out/map_rules_gen.h" fdbserver/spatial_fabric/map_rules_gen.h || status=1
cmp "$WORK/out/rules_gold.txt" fdbserver/spatial_fabric/corpus/rules_gold.txt || status=1
if [ "$status" != 0 ]; then
	echo "FAIL: the committed files are not what the model prints. Run, in fdbserver/spatial_fabric/lean: lake exe spatial_fabric_emit out, and copy out/map_rules_gen.h and out/rules_gold.txt into place." >&2
	exit 1
fi
STEP

# The comparison must be able to fail: one byte changed in a copy of the printed header is a difference.
step "Control: a changed copy of the printed rows is seen as drift" <<'STEP'
sed '0,/msf_/s//msg_/' "$WORK/out/map_rules_gen.h" > "$WORK/changed.h"
if cmp -s "$WORK/changed.h" fdbserver/spatial_fabric/map_rules_gen.h; then
	echo "control: a changed header compared equal"
	exit 1
fi
STEP

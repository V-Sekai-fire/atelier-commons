#!/usr/bin/env bash
# runner -- the gate runner marks a run during which the checkout changed and does not pass it, and passes one that stayed
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "An unchanged checkout passes, and the planted edit of a tracked file is seen" <<'STEP'
python3 gates/run.py --self-test | tee "$WORK/self_test.log"
grep -E '^an unchanged checkout passes: ok$' "$WORK/self_test.log"
grep -E '^control: .*: caught$' "$WORK/self_test.log"
test "$(tail -n 1 "$WORK/self_test.log")" = PASS
STEP

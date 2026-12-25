#!/usr/bin/env bash
# desk -- every command of `nix run .#desk` passes its offline checks, its results are the engine's Error members, and broken checks are caught
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "Build the program (.#desk)" <<'STEP'
nix run .#desk -- list | tee "$WORK/list.log"
grep -E '^self-test ' "$WORK/list.log"
test "$(tail -n 1 "$WORK/list.log")" = OK
STEP

step -t 300 "The offline checks, and each planted fault is caught" <<'STEP'
nix run .#desk -- self-test --mutate | tee "$WORK/self_test.log"
grep -E '^[1-9][0-9]* checks, 0 failed$' "$WORK/self_test.log"
grep -E '^control: .*: caught$' "$WORK/self_test.log"
test "$(tail -n 1 "$WORK/self_test.log")" = OK
STEP

# ERR_METHOD_NOT_FOUND is the engine's 37: the number and the name have to be the same member.
step "Control: a command that is not there ends with its member's own number and name" <<'STEP'
status=0
nix run .#desk -- nothing > "$WORK/nothing.log" || status=$?
test "$status" = 37
tail -n 1 "$WORK/nothing.log" | grep '^ERR_METHOD_NOT_FOUND: '
STEP

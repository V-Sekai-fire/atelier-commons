#!/usr/bin/env bash
# netphysd-flow-asan -- no lease call resumes a freed frame, with a planted resume that must be caught
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "Build the bug-A twin against .#fdb-runtime-asan (.#netphysd-flow-asan)" <<'STEP'
nix build --print-build-logs '.#netphysd-flow-asan' -o result-netphysd-flow-asan
STEP

step "Under AddressSanitizer no lease call resumes a freed frame when it stalls, is given up or fails late" <<'STEP'
mkdir -p "$WORK/proof" && cd "$WORK/proof"
timeout 120 "$ROOT/result-netphysd-flow-asan/bin/netphys_flow_proof" "$WORK/proof" \
  2> proof-asan.log | tee proof.log || { cat proof-asan.log; exit 1; }
grep -Fx 'RESULT: OK' proof.log
STEP

step "The planted resume into a freed frame is caught" <<'STEP'
cd "$WORK/proof"
# The control is CTask's shape: a waiter freed while its callback is still registered, then a late
# failure of the future it waited on. If AddressSanitizer does not stop it, the twin above proves nothing.
if timeout 120 "$ROOT/result-netphysd-flow-asan/bin/netphys_flow_proof" --planted \
    "$WORK/proof" 2> planted-asan.log; then
  cat planted-asan.log; echo "the planted resume into a freed frame was not caught"; exit 1
fi
grep -m1 'ERROR: AddressSanitizer: heap-use-after-free' planted-asan.log
STEP

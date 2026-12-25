#!/usr/bin/env bash
# fdb-runtime-asan -- the same runtime under AddressSanitizer, with a planted read of freed memory
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "Build the probe against .#fdb-runtime-asan (.#fdb-runtime-asan-probe)" <<'STEP'
nix build --print-build-logs '.#fdb-runtime-asan-probe' -o result-asan-probe
STEP

step "Under AddressSanitizer the probe runs Net2 and a NativeAPI read" <<'STEP'
timeout 60 result-asan-probe/bin/fdb_runtime_probe "$WORK"
STEP

step "AddressSanitizer stops a read of freed FastAlloc memory" <<'STEP'
# The planted control: if this read is not caught, the ASan gates built on this runtime catch nothing.
if timeout 60 result-asan-probe/bin/fdb_runtime_probe --touch-freed-memory 2> "$WORK/asan.log"; then
  cat "$WORK/asan.log"; echo "the probe exited normally after reading freed memory"; exit 1
fi
grep -m1 'ERROR: AddressSanitizer: heap-use-after-free' "$WORK/asan.log"
STEP

step "A UDP read keeps the sender's address until the datagram arrives" <<'STEP'
timeout 60 result-asan-probe/bin/fdb_runtime_probe --receive-datagram
STEP

#!/usr/bin/env bash
# fdb-runtime -- the exported Flow runtime links and reads, and the store tuple codec matches fdbclient
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "Build the probe against .#fdb-runtime (.#fdb-runtime-probe)" <<'STEP'
nix build --print-build-logs '.#fdb-runtime-probe' -o result-probe
STEP

step "The probe runs Net2 and a NativeAPI read" <<'STEP'
timeout 60 result-probe/bin/fdb_runtime_probe "$WORK"
STEP

step "Build the store tuple match against .#fdb-runtime (.#store-tuple-fdbclient-match)" <<'STEP'
nix build --print-build-logs '.#store-tuple-fdbclient-match' -o result-tuple-match
STEP

step "The store tuple codec packs as fdbclient's Tuple does" <<'STEP'
result-tuple-match/bin/store_tuple_fdbclient_match
STEP

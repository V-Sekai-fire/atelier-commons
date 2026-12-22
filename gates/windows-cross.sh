#!/usr/bin/env bash
# windows-cross -- the Windows programs cross-build with llvm-mingw, and a cluster of them keeps its data under Wine
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "Build the llvm-mingw toolchain and cross deps" <<'STEP'
nix build --print-build-logs \
  '.#llvm-mingw' '.#zlib-windows' '.#lz4-windows' '.#boost-windows' '.#openssl-windows' \
  -o result-deps
STEP

step "Build fdb_c.dll (.#libfdb_c-windows) and the Linux client to compare it with" <<'STEP'
nix build --print-build-logs '.#libfdb_c-windows' -o result-libfdb_c-windows
nix build --print-build-logs '.#libfdb_c' -o result-libfdb_c
STEP

step "Build fdbserver.exe, fdbcli.exe, netphysd.exe and seed.exe (.#fdb-windows)" <<'STEP'
nix build --print-build-logs '.#fdb-windows' -o result-fdb-windows
nix build --print-build-logs '.#wine' -o result-wine
STEP

step "fdb_c.dll exports what libfdb_c.so exports; each program loads only Windows' own DLLs and fdb_c.dll" <<'STEP'
bash gates/scripts/check_windows_binaries.sh "$(nix path-info '.#llvm-mingw')" \
  result-libfdb_c-windows/lib/fdb_c.dll result-libfdb_c/lib/libfdb_c.so result-fdb-windows
STEP

step -t 300 "flow's platform tests and netphysd's event loop pass on Windows" <<'STEP'
export WINEPREFIX="$WORK/wine" WINEDEBUG=-all
wine="$ROOT/result-wine/bin/wine"
cd "$WORK"
for prefix in /flow/Platform /flow/network /flow/FastAlloc /flow/FlatBuffers; do
  "$wine" "$ROOT/result-fdb-windows/libexec/flow_test.exe" -f "$prefix" > flow_test.log 2>&1 || {
    grep -aE '^FAIL|Assertion|Test failed' flow_test.log; exit 1; }
  grep -aE '[1-9][0-9]* tests passed; 0 tests failed' flow_test.log
done
"$wine" "$ROOT/result-fdb-windows/libexec/drive_spin_proof.exe"
STEP

step -t 600 "A cluster of fdbserver.exe takes writes and still has them after a kill" <<'STEP'
bash gates/scripts/windows_cluster_smoke.sh "$ROOT/result-wine/bin/wine" "$ROOT/result-fdb-windows/bin" "$WORK/cluster"
STEP

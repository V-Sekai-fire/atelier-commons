#!/usr/bin/env bash
# windows-cross -- the llvm-mingw toolchain and cross dependencies build; the FDB outputs are tried, not required
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# --- Blocking: the toolchain and every cross dependency build and are Windows COFF ------------
step "Build the llvm-mingw toolchain and cross deps" <<'STEP'
nix build --impure --print-build-logs \
  '.#llvm-mingw' '.#zlib-windows' '.#lz4-windows' '.#boost-windows' '.#openssl-windows' \
  -o result-deps
STEP

step "Verify a cross dep is Windows COFF" <<'STEP'
ar="$(nix path-info --impure '.#lz4-windows')/lib/liblz4.a"
tc="$(nix path-info --impure '.#llvm-mingw')"
member="$("$tc"/bin/llvm-ar t "$ar" | grep -m1 '\.obj$')"; "$tc"/bin/llvm-ar p "$ar" "$member" > "$WORK/lz4.obj"
file "$WORK/lz4.obj" | grep -q 'COFF' || { echo 'cross dep is not COFF'; exit 1; }
STEP

# --- Non-blocking: the FDB outputs (blocked on flow's MSVC requirement) -----------------------
step -n "Build fdb_c.dll (.#libfdb_c-windows) (flow MSVC blocker)" <<'STEP'
nix build --impure --print-build-logs '.#libfdb_c-windows' -o result-libfdb_c
file "$(find ./result-libfdb_c -name 'fdb_c.dll' | head -1)" | grep -q 'PE32+'
STEP

step -n "Build fdbserver.exe (.#fdbserver-windows) (flow MSVC blocker)" <<'STEP'
nix build --impure --print-build-logs '.#fdbserver-windows' -o result-fdbserver
file "$(find ./result-fdbserver -name 'fdbserver.exe' | head -1)" | grep -q 'PE32+'
STEP

step -n "Build netphysd.exe (.#netphysd-windows) (flow MSVC + POSIX seam-B)" <<'STEP'
nix build --impure --print-build-logs '.#netphysd-windows' -o result-netphysd
file "$(find ./result-netphysd -name 'netphysd.exe' | head -1)" | grep -q 'PE32+'
STEP

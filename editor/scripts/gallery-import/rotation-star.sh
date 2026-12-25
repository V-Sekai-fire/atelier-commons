#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
# SPDX-License-Identifier: MIT
# Compile the C rotation solver of sinew-mocap/solve to WebAssembly, unchanged.
#   rotation-star.sh <solve checkout> <output.wasm>
# Needs clang with the wasm32 target and wasm-ld. The output stays outside the repository.
set -euo pipefail
source="$1/core/rotation-star/c"
stub="$(mktemp -d)"
trap 'rm -rf "$stub"' EXIT
# The solver needs six functions of the C library. The host supplies the last three.
cat >"$stub/math.h" <<'H'
#pragma once
#define sqrt __builtin_sqrt
#define fabs __builtin_fabs
static inline double fmax(double a, double b) { return a > b ? a : b; }
static inline double fmin(double a, double b) { return a < b ? a : b; }
double sin(double); double cos(double); double atan2(double, double);
H
cat >"$stub/string.h" <<'H'
#pragma once
#define memcpy __builtin_memcpy
H
cat >"$stub/memory.c" <<'H'
void *memcpy(void *to, const void *from, unsigned long n)
{ char *a = to; const char *b = from; while (n--) *a++ = *b++; return to; }
void *memset(void *to, int v, unsigned long n)
{ char *a = to; while (n--) *a++ = (char)v; return to; }
H
exports=()
for name in rs_cov rs_kabsch rs_star_kabsch rs_swing_twist rs_swing_twist_any rs_align; do exports+=("-Wl,--export=$name"); done
clang --target=wasm32 -O2 -std=c11 -ffp-contract=off -ffreestanding -fno-builtin-memcpy -fno-builtin-memset \
	-nostdlib -isystem "$stub" -Wl,--no-entry -Wl,--allow-undefined -Wl,--export=__heap_base \
	"${exports[@]}" -o "$2" "$source/rotation_star.c" "$stub/memory.c"

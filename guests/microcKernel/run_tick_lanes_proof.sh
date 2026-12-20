#!/usr/bin/env bash
# The tick-lanes gate (layers/vsekaiCommons/game/server/world.cpp modeled in guests/microcKernel/lean/
# TickLanes.lean): one MicroC source per tick phase, evalKernel's gold in Lean, and the work-item-loop C print
# run natively and as an rv64imac ELF. Every path must match the gold bit for bit, the planted printer defect
# (| printed as &) must change zorder_ghost's output, and the semantic controls (cross_node_race, flat_scan_race) must be refused
# inside the Lean semantics. Prints TICK_LANES_PASS or TICK_LANES_FAIL.
#
#   run_tick_lanes_proof.sh <out-dir>
#
# Tools: lake (dev shell), gcc, clang with the riscv64 target and lld, QEMU_RISCV64 (qemu-user). If SLANGC is set,
# each emitted Slang shader is also compiled to SPIR-V and validated (compile check only; no GPU execution).
set -euo pipefail
out=${1:?out dir}
here=$(cd "$(dirname "$0")" && pwd)
: "${QEMU_RISCV64:?set QEMU_RISCV64}"
fail() { echo "TICK_LANES_FAIL ($1)"; exit 1; }

mkdir -p "$out"
(cd "$here/lean" && lake build tick_lanes_emit >/dev/null)
# The emitter writes the prints and the gold, and exits non-zero if evalKernel accepts any planted control.
"$here/lean/.lake/build/bin/tick_lanes_emit" "$out" > "$out/emit.txt" || fail "evalKernel accepted a control"
cp "$here/host/common.h" "$here/host/tick_lanes_main.c" "$out/"
cd "$out"

gcc -O2 -Wno-parentheses-equality -o tick_lanes_native tick_lanes_main.c
clang --target=riscv64 -march=rv64imac -mabi=lp64 -O2 -ffreestanding -nostdlib -nostartfiles -static \
	-fuse-ld=lld -DFREESTANDING -Wno-parentheses-equality -o tick_lanes_rv64imac.elf tick_lanes_main.c

./tick_lanes_native > path-native.txt
"$QEMU_RISCV64" ./tick_lanes_rv64imac.elf > path-rv64imac.txt

goldGhost=$(awk '$1=="zorder_ghost" && $2=="code" {print $3}' tick_lanes_gold.txt)
for path in path-native.txt path-rv64imac.txt; do
	# The gold kernels: every buffer must match evalKernel's hash, bit for bit.
	grep -v '^zorder_ghost_mutated ' "$path" > "$path.gold"
	diff -q tick_lanes_gold.txt "$path.gold" > /dev/null || { diff tick_lanes_gold.txt "$path.gold"; fail "$path differs from evalKernel"; }
	echo "match $path"
	# The planted defect must change ghost_place's output on this path, or the comparison cannot see a defect.
	mutated=$(awk '$1=="zorder_ghost_mutated" && $2=="code" {print $3}' "$path")
	[ -n "$mutated" ] || fail "$path printed no mutated line"
	[ "$mutated" != "$goldGhost" ] || fail "the mutated print matched the gold on $path, so the comparison is blind"
	echo "refused the mutated print on $path (zorder_ghost code differs)"
done

# The semantic control, refused inside the Lean semantics (emit.txt lists each refusal).
grep '^refused' emit.txt || fail "no control was refused: the race check proves nothing"

if [ -n "${SLANGC:-}" ]; then
	for shader in *.slang; do
		"$SLANGC" "$shader" -target spirv -entry main -stage compute -o "${shader%.slang}.spv"
		spirv-val --target-env vulkan1.3 "${shader%.slang}.spv" || fail "${shader%.slang}.spv is not valid SPIR-V"
		echo "valid SPIR-V $shader"
	done
fi

echo "TICK_LANES_PASS"

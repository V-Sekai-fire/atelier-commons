#!/usr/bin/env bash
# guestrv -- every FlowRVStore workload, two runs a seed, with a bit-identical Unseed (a cold build is long)
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
use_scratch_tree

step "Build .#fdbserver" <<'STEP'
start=$(date +%s)
nix build --print-build-logs '.#fdbserver' -o result-fdbserver
echo "fdbserver build or download: $(( $(date +%s) - start )) s"
STEP

step "Build the FlowRVStore guest ELFs (rv64imac, dev shell)" <<'STEP'
guests=fdbserver/workloads/guests
for guest in byte_smoke query_ctype query_smoke rebac_check; do
  nix develop . --command clang --target=riscv64 -march=rv64imac -mabi=lp64 -nostdlib -nostartfiles \
    -static -fuse-ld=lld -O2 "$guests/${guest}_guest.c" -o "$guests/${guest}_guest.elf"
done
ls -l "$guests"/*.elf
STEP

step "FlowRVStore workloads, two runs per seed" <<'STEP'
fail=0
for test in FlowRVStoreFloat FlowRVStoreByteSmoke FlowRVStoreCtype FlowRVStoreQuery FlowRVStoreRebac \
            FlowRVStoreElf FlowRVStoreGodotMainLoop; do
  for seed in 1 2; do
    for run in a b; do
      dir="$WORK/sim/$test-$seed-$run"
      mkdir -p "$dir" && cp fdbserver/workloads/guests/*.elf "$dir/"
      ( cd "$dir" && "$ROOT/result-fdbserver/bin/fdbserver" -r simulation \
          -f "$ROOT/fdbserver/workloads/$test.toml" -s "$seed" -b on > out.log 2>&1 ) \
        || { echo "FAIL: $test seed $seed run $run exited non-zero"; tail -20 "$dir/out.log"; fail=1; }
      grep -o 'Unseed[^0-9]*[0-9]*' "$dir/out.log" | tail -1 > "$dir/unseed"
      if grep -lq 'Severity="40"' "$dir"/trace*.xml 2>/dev/null; then
        echo "FAIL: $test seed $seed run $run logged Severity 40"; fail=1
      fi
    done
    if [ -s "$WORK/sim/$test-$seed-a/unseed" ] && cmp -s "$WORK/sim/$test-$seed-a/unseed" "$WORK/sim/$test-$seed-b/unseed"; then
      echo "$test seed $seed: $(cat "$WORK/sim/$test-$seed-a/unseed") on both runs"
    else
      echo "FAIL: $test seed $seed: Unseed missing or different between the two runs"; fail=1
    fi
  done
done
exit $fail
STEP

#!/usr/bin/env bash
# netphysd-flow-sim -- the owner loop claims its island and commits fenced ticks under the simulator
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "Build the owner loop's simulation twin (.#netphysd-flow-sim)" <<'STEP'
nix build --print-build-logs '.#netphysd-flow-sim' -o result-netphysd-flow-sim
STEP

step "The owner loop claims the island and commits fenced ticks under the simulator" <<'STEP'
twin="$ROOT/result-netphysd-flow-sim"
mkdir -p "$WORK/simulation" && cd "$WORK/simulation"
timeout 900 "$twin/bin/netphys_flow_sim" -r simulation -s 1 -b off \
  -f "$twin/share/netphys-flow/NetphysFlow.toml" | tee simulation.log
grep -F '1 tests passed; 0 tests failed.' simulation.log
STEP

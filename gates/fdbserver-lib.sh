#!/usr/bin/env bash
# fdbserver-lib -- a simulation program built apart from the tree passes under the simulator (a cold build is long)
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "Build the simulation probe against .#fdbserver-lib (.#fdbserver-lib-probe)" <<'STEP'
nix build --print-build-logs '.#fdbserver-lib-probe' -o result-sim-probe
STEP

step "The probe's own workload passes under the simulator" <<'STEP'
probe="$ROOT/result-sim-probe"
mkdir -p "$WORK/simulation" && cd "$WORK/simulation"
timeout 900 "$probe/bin/fdbserver_lib_probe" -r simulation -s 1 -b off \
  -f "$probe/share/fdbserver-lib-probe/FdbServerLibProbe.toml" | tee simulation.log
grep -F '1 tests passed; 0 tests failed.' simulation.log
STEP

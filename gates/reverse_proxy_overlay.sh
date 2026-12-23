#!/usr/bin/env bash
# reverse_proxy_overlay -- one map laid over another as its upstream origin, two real hubs in one simulated cluster, with planted controls (a cold build is long)
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "Build the guest and the stock files (.#spatial_fabric_tools)" <<'STEP'
nix build --print-build-logs '.#spatial_fabric_tools' -o result-spatial-fabric
STEP

step "Build the simulation server (.#fdbserver)" <<'STEP'
nix build --print-build-logs '.#fdbserver' -o result-fdbserver
STEP

step -a "Suite overlay: two runs a seed with one Unseed, then its planted controls" <<'STEP'
bash gates/scripts/spatial_fabric_sim.sh overlay
STEP

#!/usr/bin/env bash
# island_physics -- the recruited island authority steps the physics guest in the simulator: three situations with one Unseed on two runs, and five planted controls (a cold build is long)
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "Build the simulation server and the physics guest (.#fdbserver, .#avbd-guest)" <<'STEP'
nix build --print-build-logs '.#fdbserver' -o result-fdbserver
nix build --print-build-logs '.#avbd-guest' -o result-guest
STEP

step "Three situations on two seeds each, two runs a seed, and five planted controls" <<'STEP'
GUEST=result-guest/share/cube.elf bash gates/scripts/island_physics_sim.sh
STEP

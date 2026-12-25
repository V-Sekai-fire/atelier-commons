#!/usr/bin/env bash
# accounts -- signing in at the map host: sessions over HTTP, the Socket.IO login with a session's token, the device grant, and two scripted providers on one account, with planted controls (a cold build is long)
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "Build the guest and the stock files (.#spatial_fabric_tools)" <<'STEP'
nix build --print-build-logs '.#spatial_fabric_tools' -o result-spatial-fabric
STEP

step "Build the simulation server (.#fdbserver)" <<'STEP'
nix build --print-build-logs '.#fdbserver' -o result-fdbserver
STEP

step -a "Suite accounts: two runs a seed with one Unseed, then its planted controls" <<'STEP'
bash gates/scripts/spatial_fabric_sim.sh accounts
STEP

step -a "Suite accounts_hubs: three hubs on three processes, with clogging and machines stopped; then its planted controls" <<'STEP'
bash gates/scripts/spatial_fabric_sim.sh accounts_hubs
STEP

step -a "Suite providers: two scripted identity providers and one account; then its planted controls" <<'STEP'
bash gates/scripts/spatial_fabric_sim.sh providers
STEP

step -a "Suite account_guards: what an account is kept from; then its planted controls" <<'STEP'
bash gates/scripts/spatial_fabric_sim.sh account_guards
STEP

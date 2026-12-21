#!/usr/bin/env bash
# netphysd-flow -- netphysd_flow serves WebTransport with no cluster, and its edge holds no stale state
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "Build the server against .#fdb-runtime (.#netphysd-flow)" <<'STEP'
nix build --print-build-logs '.#netphysd-flow' -o result-netphysd-flow
STEP

step "netphysd_flow serves WebTransport with no cluster and no CA seed file, then stops" <<'STEP'
state="$WORK/netphysd-flow"
mkdir -p "$state" && cd "$state"
smoke="$ROOT/gates/scripts/netphysd_flow_smoke.py"
# No NETPHYSD_CA_SEED_FILE: the CA seeds itself from the OS, and this run keeps that path tested.
NETPHYSD_RUN_SECONDS=5 NETPHYSD_PORT=7443 NETPHYSD_BIND=127.0.0.1 NETPHYSD_TRACE_DIR="$state" \
  NETPHYSD_CLUSTER_FILE="$state/absent.cluster" \
  timeout 60 "$ROOT/result-netphysd-flow/bin/netphysd_flow" &
server=$!
poked=0; python3 "$smoke" poke 127.0.0.1 7443 7444 || poked=$?
exited=0; wait "$server" || exited=$?
echo "netphysd_flow exit status: $exited"
# It logs as FoundationDB's programs do, to JSON trace files, so the check reads its events there.
python3 "$smoke" check "$state"
if [ "$poked" -ne 0 ] || [ "$exited" -ne 0 ]; then exit 1; fi
STEP

step "The edge holds no stale state behind a full socket (netphys_flow_edge_proof)" <<'STEP'
state="$WORK/netphys-flow-edge"
mkdir -p "$state" && cd "$state"
timeout 60 "$ROOT/result-netphysd-flow/bin/netphys_flow_edge_proof"
STEP

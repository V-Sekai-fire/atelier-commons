#!/usr/bin/env bash
# feed-gate -- a live netphysd commits a granted player's grabs and feeds its cubes back; an ungranted one gets none, and a restart frees what was held
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step -t 300 "run_feed_gate.sh, with the ungranted player as its control and a restart" <<'STEP'
NETPHYSD_UDP_PORT=7473 NETPHYSD_HASH_PORT_=7474 fdbserver/netphys/run_feed_gate.sh "$WORK/feed-gate"
STEP

#!/usr/bin/env bash
# check_session_token.sh [FILE] -- a session's token on a real network is not drawn from the run's own generator, whose
# output clients see and whose seed is in the trace. It is read from the source: draw_token() takes RAND_bytes outside
# the simulator, and nothing else makes a token.
set -euo pipefail
file="${1:-fdbserver/islandauthority/island_relay.cpp}"
drawing="$(sed -n '/^uint64_t draw_token() {/,/^}/p' "$file")"
grep -q 'if (g_network->isSimulated())' <<< "$drawing" || { echo "$file: draw_token does not tell the simulator apart"; exit 1; }
[ "$(grep -c 'deterministicRandom' <<< "$drawing")" = 1 ] || { echo "$file: draw_token draws from the run's generator elsewhere"; exit 1; }
grep -A1 'isSimulated' <<< "$drawing" | grep -q 'deterministicRandom' || { echo "$file: the run's generator is not under the simulator's branch"; exit 1; }
grep -q 'RAND_bytes' <<< "$drawing" || { echo "$file: draw_token does not take RAND_bytes"; exit 1; }
greeting="$(sed -n '/^Future<Event> greet_in_transaction(/,/^}/p' "$file")"
grep -q 'draw_token()' <<< "$greeting" || { echo "$file: a greeting does not take its token from draw_token"; exit 1; }
if grep -q 'deterministicRandom' <<< "$greeting"; then
	echo "$file: a greeting draws from the run's generator"
	exit 1
fi
echo "a session's token comes from the cryptographic generator on a real network"

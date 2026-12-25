#!/usr/bin/env bash
# island_edge_real.sh -- one scripted client grabs one cube through the recruited island authority on a real UDP
# port. A one-process cluster is started in a scratch directory under the home directory, with the role's knob on
# and the edge's settings in the server's environment, and is stopped and removed at the end, whatever happens.
#
#   the gate      the grab is answered COMMITTED and the answer repeats the request's identity; the controller row
#                 names the player; a state the client pushes comes back stamped with a tick that is not 0
#   control 1     a player that is granted nothing is refused, and no controller row is written for it
#   control 2     with the edge's settings left out, the island is held and no UDP port is open
#   control 3     on an address that isn't loopback the edge is refused: the role fails when it starts and holds no island.
#                 It runs in a network namespace of its own, so that no address of this machine is opened
#
# It needs three programs built from this tree, named in the environment: FDBSERVER (the server), FDBCLI (the
# database's command line) and WTCLIENT (netphys_wtclient). It makes its own certificate seed, 32 random bytes in
# the scratch directory: no certificate or key is in the tree. ISLAND_EDGE_FDB_PORT (TCP, default 4871) and
# ISLAND_EDGE_PORT (UDP, default 24871, and the port after it) are its own; it refuses the ports of a live desk.
# ISLAND_EDGE_KEEP, when set, keeps the scratch directory and says where it is.
#
#   island_edge_real.sh memory    the server under a memory checker, named in VALGRIND, with the edge open: a client
#                                 that is granted nothing is refused, and the checker reports no error. The server
#                                 receives datagrams on a real socket here and nowhere else in the gates, so this
#                                 is the check that FoundationDB's UDP socket does not write a sender's address
#                                 into freed memory. It takes about two minutes.
set -euo pipefail

: "${FDBSERVER:?name the server binary in FDBSERVER}"
: "${FDBCLI:?name the command line binary in FDBCLI}"
: "${WTCLIENT:?name netphys_wtclient in WTCLIENT}"
root="${ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
fdb_port="${ISLAND_EDGE_FDB_PORT:-4871}"
edge_port="${ISLAND_EDGE_PORT:-24871}"
player=101
stranger=202
identity=487197452

for taken in 4595 7483 7484; do
	if [ "$fdb_port" = "$taken" ] || [ "$edge_port" = "$taken" ] || [ "$((edge_port + 1))" = "$taken" ]; then
		echo "FAIL: port $taken is a live desk's"
		exit 1
	fi
done

scratch="$(mktemp -d "$HOME/island-edge.XXXXXX")"
server_pid=""
stop_server() {
	if [ -n "$server_pid" ]; then
		kill "$server_pid" 2> /dev/null || true
		wait "$server_pid" 2> /dev/null || true
		server_pid=""
	fi
}
cleanup() {
	stop_server
	if [ -n "${ISLAND_EDGE_KEEP:-}" ]; then
		echo "kept: $scratch"
	else
		rm -rf "$scratch"
	fi
}
trap cleanup EXIT

fail() {
	echo "FAIL: $*"
	for log in "$scratch"/*/server.out; do
		[ -f "$log" ] && tail -5 "$log"
	done
	grep -h 'Severity="40"\|IslandAuthority_EdgeStopped' "$scratch"/*/logs/*.xml 2> /dev/null | tail -5 | cut -c1-400 || true
	exit 1
}

# True when a UDP socket can be bound to the port, which is when nothing holds it.
port_is_free() {
	python3 -c 'import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
try:
    s.bind(("127.0.0.1", int(sys.argv[1])))
except OSError:
    sys.exit(1)' "$1"
}

traced() {
	grep -qs "Type=\"$2\"" "$scratch/$1"/logs/*.xml
}

cli() {
	local cluster="$1"
	shift
	"$FDBCLI" -C "$scratch/$cluster/fdb.cluster" --timeout "$cli_seconds" --exec "$*"
}

# start NAME [edge]: a one-process cluster with the role's knob on, and the edge's settings when asked for.
start() {
	local name="$1" dir="$scratch/$1"
	mkdir -p "$dir/data" "$dir/logs" "$dir/client"
	echo "island:edge${name}@127.0.0.1:$fdb_port" > "$dir/fdb.cluster"
	head -c 32 /dev/urandom > "$dir/seed"
	local settings=()
	if [ "${2:-}" = edge ]; then
		settings=("ISLAND_AUTHORITY_EDGE_PORT=$edge_port" "ISLAND_AUTHORITY_EDGE_SEED_FILE=$dir/seed"
			"ISLAND_AUTHORITY_EDGE_CLIENT_DIRECTORY=$dir/client")
	fi
	env -u ISLAND_AUTHORITY_EDGE_PORT -u ISLAND_AUTHORITY_EDGE_SEED_FILE -u ISLAND_AUTHORITY_EDGE_CLIENT_DIRECTORY \
		"${settings[@]}" "${checker[@]}" "$FDBSERVER" -p "127.0.0.1:$fdb_port" -C "$dir/fdb.cluster" -d "$dir/data" -L "$dir/logs" \
		--knob_island_authority_enabled=true > "$dir/server.out" 2>&1 &
	server_pid=$!
	local tries=0
	until cli "$name" "configure new single memory" > "$dir/configure.out" 2>&1; do
		tries=$((tries + 1))
		kill -0 "$server_pid" 2> /dev/null || fail "the server of $name stopped"
		[ "$tries" -lt "$((30 * patience))" ] || fail "the cluster of $name was not configured"
		sleep 1
	done
	tries=0
	until traced "$name" IslandAuthority_Claimed; do
		tries=$((tries + 1))
		[ "$tries" -lt "$((120 * patience))" ] || fail "no island was held in $name"
		sleep 1
	done
}

${CXX:-c++} -std=c++20 -I"$root" "$root/gates/scripts/island_rows.cpp" -o "$scratch/island_rows"

# Under a memory checker the server is many times slower, and so is everything that waits for it.
checker=()
patience=1
cli_seconds=20
if [ "${1:-}" = memory ]; then
	: "${VALGRIND:?name the memory checker in VALGRIND}"
	checker=("$VALGRIND" "--soname-synonyms=somalloc=*jemalloc*" --error-limit=no --num-callers=16
		"--log-file=$scratch/memory.log")
	patience=20
	cli_seconds=240
	start with edge
	zone=""
	tries=0
	while [ -z "$zone" ]; do
		for candidate in 0 1; do
			[ -s "$scratch/with/client/zone-$candidate/root.pem" ] && ! port_is_free "$((edge_port + candidate))" &&
				zone="$candidate"
		done
		tries=$((tries + 1))
		[ -n "$zone" ] || [ "$tries" -lt 600 ] || fail "no edge opened under the memory checker"
		[ -n "$zone" ] || sleep 1
	done
	# The client gives a handshake two seconds, which a server this slow does not always meet: it asks again.
	refused=0
	for asking in 1 2 3 4 5 6 7 8 9 10; do
		status=0
		"$WTCLIENT" "$scratch/with/client/zone-$zone" "$((edge_port + zone))" "$zone" server.fdb.fabric.internal \
			island "$stranger" 3 > "$scratch/stranger.out" 2>&1 || status=$?
		[ "$status" = 3 ] && refused=$((refused + 1))
		[ "$refused" -ge 2 ] && break
		sleep 3
	done
	[ "$refused" -ge 2 ] || fail "under the memory checker no client was answered twice"
	sleep 10
	stop_server
	grep "ERROR SUMMARY" "$scratch/memory.log" | tail -1
	grep -q "ERROR SUMMARY: 0 errors" "$scratch/memory.log" || {
		grep -m 3 -A 6 "Invalid" "$scratch/memory.log" | cut -c1-200 || true
		fail "the memory checker reported errors in the server"
	}
	echo "PASS island_edge_real memory"
	exit 0
fi

port_is_free "$edge_port" || fail "UDP port $edge_port is in use before the run"

# The gate.
start with edge
# One process has one instance of the role, and which of the two zones it takes is by its id. The edge of zone z
# is on the port z after the first.
zone=""
tries=0
while [ -z "$zone" ]; do
	for candidate in 0 1; do
		if [ -s "$scratch/with/client/zone-$candidate/root.pem" ] && ! port_is_free "$((edge_port + candidate))"; then
			zone="$candidate"
		fi
	done
	tries=$((tries + 1))
	[ -n "$zone" ] || [ "$tries" -lt 60 ] || fail "no edge opened on UDP port $edge_port or the one after it"
	[ -n "$zone" ] || sleep 1
done
. "$root/gates/scripts/running_program.sh"
program_is "the server" "$server_pid" "$FDBSERVER"
zone_port="$((edge_port + zone))"
echo "the edge of zone $zone is open on UDP port $zone_port"
cli with "writemode on; $("$scratch/island_rows" grant "$zone" "$player" | paste -sd ';')" > /dev/null

status=0
"$WTCLIENT" "$scratch/with/client/zone-$zone" "$zone_port" "$zone" server.fdb.fabric.internal island "$player" 1 \
	> "$scratch/granted.out" 2>&1 || status=$?
cat "$scratch/granted.out"
[ "$status" = 0 ] || fail "the granted player's client ended with $status"
grep -q -- "-> COMMITTED, identity $identity\$" "$scratch/granted.out" ||
	fail "the grab was not answered COMMITTED with its identity"
value="$(cli with "get $("$scratch/island_rows" controller "$zone" 1)" | sed -n "s/.* is \`\(.*\)'\$/\1/p")"
holder="$("$scratch/island_rows" number "$value")"
echo "the controller row of cube 1 names player $holder"
[ "$holder" = "$player" ] || fail "the controller row does not name player $player"

# Control 1: a player that is granted nothing.
status=0
"$WTCLIENT" "$scratch/with/client/zone-$zone" "$zone_port" "$zone" server.fdb.fabric.internal island "$stranger" 3 \
	> "$scratch/stranger.out" 2>&1 || status=$?
cat "$scratch/stranger.out"
[ "$status" = 3 ] || fail "control: a player that is granted nothing was not refused (the client ended with $status)"
cli with "get $("$scratch/island_rows" controller "$zone" 3)" | grep -q 'not found' ||
	fail "control: a controller row was written for a player that is granted nothing"
echo "control: a player that is granted nothing is refused, and no row is written"
# How fast the island runs on this cluster: its committed span, read twice. Said, and not judged.
span_now() {
	local value
	value="$(cli with "get $("$scratch/island_rows" span "$zone")" | sed -n "s/.* is \`\(.*\)'\$/\1/p")"
	echo "$("$scratch/island_rows" number "$value" 0) $("$scratch/island_rows" number "$value" 2)"
}
read -r sequence_before tick_before <<< "$(span_now)"
sleep 5
read -r sequence_after tick_after <<< "$(span_now)"
echo "in 5 s the island committed $((sequence_after - sequence_before)) spans and $((tick_after - tick_before)) ticks; real time is 160 ticks"
# What the role's own trace says of the run on a real network.
for event in IslandAuthority_Claimed IslandAuthority_EdgeServing IslandAuthority_EdgeStopped IslandAuthority_Fenced \
	IslandAuthority_ActionUnknown; do
	echo "trace: $(cat "$scratch"/with/logs/*.xml | grep -c "Type=\"$event\"") $event"
done
echo "trace: $(cat "$scratch"/with/logs/*.xml | grep -c 'Severity="40"') events of severity 40"
program_still "the server"
stop_server

# Control 2: the same cluster's like with the edge's settings left out.
start without
sleep 3
traced without IslandAuthority_EdgeServing && fail "control: an edge was served with the setting off"
port_is_free "$edge_port" || fail "control: UDP port $edge_port is open with the setting off"
port_is_free "$((edge_port + 1))" || fail "control: UDP port $((edge_port + 1)) is open with the setting off"
echo "control: with the setting off an island is held and no UDP port is open"
stop_server

# Control 3. A HELLO names its player and proves nothing, so the edge may be reached from this machine alone.
other="$scratch/other_address"
mkdir -p "$other/data" "$other/logs"
echo "island:edgeother@10.66.0.1:$fdb_port" > "$other/fdb.cluster"
head -c 32 /dev/urandom > "$other/seed"
export FDBSERVER FDBCLI other fdb_port edge_port
unshare --user --map-root-user --net bash -c '
	ip link set lo up && ip address add 10.66.0.1/32 dev lo
	ISLAND_AUTHORITY_EDGE_PORT=$edge_port ISLAND_AUTHORITY_EDGE_SEED_FILE=$other/seed \
		"$FDBSERVER" -p "10.66.0.1:$fdb_port" -C "$other/fdb.cluster" -d "$other/data" -L "$other/logs" \
		--knob_island_authority_enabled=true > "$other/server.out" 2>&1 &
	server=$!
	for attempt in $(seq 30); do
		"$FDBCLI" -C "$other/fdb.cluster" --timeout 5 --exec "configure new single memory" > /dev/null 2>&1 && break
		sleep 1
	done
	for attempt in $(seq 60); do
		grep -qs IslandAuthority_EdgeNotLoopback "$other"/logs/*.xml && break
		sleep 1
	done
	sleep 3
	kill $server
	wait $server
' || true
traced other_address IslandAuthority_EdgeNotLoopback || fail "control: the edge was not refused on an address that is not loopback"
for open in IslandAuthority_Claimed IslandAuthority_EdgeServing; do
	traced other_address "$open" && fail "control: $open on an address that is not loopback"
done
echo "control: on an address that is not loopback the role does not start, and says so"
echo "PASS island_edge_real"

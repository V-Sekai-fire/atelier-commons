#!/usr/bin/env bash
# build_loop_frontier.sh -- run levels of the build loop (BUILD_LOOP_CHANGELOG.md). A level is eight turns of
# build_loop, each in a world of its own: a one-process cluster in memory, a seeded zone, and netphysd, which is killed
# with SIGKILL and started again in the middle of the turn. It touches no other cluster or port of the desk.
#
#   build_loop_frontier.sh PEOPLE PIECES LOSS [name=value for netphysd...]
#
# Binaries: FDB_SERVER, FDB_CLI, SEED, NETPHYSD, BUILD_LOOP, GUEST_ELF. JOBS (4) turns run at once. DISK=1 keeps the
# cluster on the disk. KILL (answered) is when the server dies: answered, idle, asked or committed. LATE=MS makes each
# answer of the store that much later, and ARRIVAL=during has somebody connect while a build is on its way. SILENT=MS
# has the store say nothing for that long, with a build on its way. Prints one line a turn, then the level's successes
# and regret.
set -uo pipefail
: "${FDB_SERVER:?}" "${FDB_CLI:?}" "${SEED:?}" "${NETPHYSD:?}" "${BUILD_LOOP:?}" "${GUEST_ELF:?}"
export FDB_SERVER FDB_CLI SEED NETPHYSD BUILD_LOOP GUEST_ELF

if [ "${1:-}" = serve ]; then # serve DIR PORT: kill the netphysd of this world and start it again
	world="$2" port="$3"
	if [ -f "$world/netphysd.pid" ]; then
		kill -9 "$(cat "$world/netphysd.pid")" 2>/dev/null
		while kill -0 "$(cat "$world/netphysd.pid")" 2>/dev/null; do sleep 0.02; done
	fi
	cat "$world/netphysd.out" >> "$world/netphysd.before" 2> /dev/null # what the killed one said
	: > "$world/netphysd.out"
	# shellcheck disable=SC2046
	env NETPHYSD_CLUSTER_FILE="$world/fdb.cluster" NETPHYSD_GUEST_SHA="$(sha256sum "$GUEST_ELF" | cut -d' ' -f1)" \
		NETPHYSD_ZONE=7801 NETPHYSD_MTLS=0 NETPHYSD_CERT_DIR="$world/certs" \
		NETPHYSD_CA_SEED_FILE="$world/certs/ca-seed.b64" NETPHYSD_PORT="$port" NETPHYSD_HASH_PORT="$((port + 1))" \
		$(cat "$world/extra") setsid "$NETPHYSD" < /dev/null >> "$world/netphysd.out" 2>&1 &
	echo $! > "$world/netphysd.pid"
	for _ in $(seq 400); do
		grep -Fqs 'serving WebTransport' "$world/netphysd.out" && exit 0
		sleep 0.05
	done
	exit 1
fi

if [ "${1:-}" = turn ]; then # turn SITUATION PEOPLE PIECES LOSS [name=value...]
	situation="$2" people="$3" pieces="$4" loss="$5"
	shift 5
	world="$ROOT/$situation" port=$((7600 + situation * 10)) store=$((4700 + situation))
	mkdir -p "$world/data" "$world/logs" "$world/certs"
	echo "$*" > "$world/extra"
	echo "loop:world@127.0.0.1:$store" > "$world/fdb.cluster"
	listen=()
	if [ -n "${LATE:-}${SILENT:-}" ]; then # everyone reaches the store through late_store.py, which is quick until it is told
		listen=(-l "127.0.0.1:$((store + 100))")
		python3 "$(dirname "$0")/late_store.py" "$store" "$((store + 100))" "$world/late" < /dev/null > "$world/late.out" 2>&1 &
		late=$!
	fi
	"$FDB_SERVER" -p "127.0.0.1:$store" "${listen[@]}" -C "$world/fdb.cluster" -d "$world/data" -L "$world/logs" \
		< /dev/null > "$world/fdb.out" 2>&1 &
	cluster=$!
	trap 'kill -9 $cluster ${late:-} $(cat "$world/netphysd.pid" 2>/dev/null) 2>/dev/null' EXIT
	timeout 60 "$FDB_CLI" -C "$world/fdb.cluster" --exec 'configure new single ssd' --timeout 50 > "$world/configure.out" 2>&1
	SEED_ZONES=7801 SEED_PLAYERS=201,202 SEED_BUILDERS=201,202,203 "$SEED" "$world/fdb.cluster" "$GUEST_ELF" \
		> "$world/seed.out" 2>&1
	(umask 077 && head -c 32 /dev/urandom | base64 -w0 > "$world/certs/ca-seed.b64")
	bash "$0" serve "$world" "$port" || { echo "{\"situation\": $situation, \"success\": false, \"wrong\": [\"no server\"]}"; exit 0; }
	[ -z "${LATE:-}" ] || echo "late $LATE" > "$world/late"
	timeout 100 "$BUILD_LOOP" --cert-dir "$world/certs" --port "$port" --zone 7801 --situation "$situation" \
		--people "$people" --pieces "$pieces" --loss "$loss" --kill "${KILL:-answered}" --store-late "${LATE:-0}" \
		--arrival "${ARRIVAL:-after}" --orders "$world/late" --silent "${SILENT:-0}" --restart "bash '$0' serve '$world' $port" ||
		[ $? -ne 124 ] || echo "{\"situation\": $situation, \"success\": false, \"wrong\": [\"did not end\"]}"
	exit 0
fi

people="$1" pieces="$2" loss="$3"
shift 3
base=/dev/shm
[ -n "${DISK:-}" ] && base="${TMPDIR:-/var/tmp}"
ROOT="$(mktemp -d "$base/build-loop.XXXXXX")"
export ROOT
seq 0 7 | xargs -P "${JOBS:-4}" -I{} bash "$0" turn {} "$people" "$pieces" "$loss" "$@" | sort | tee "$ROOT/table"
won="$(grep -c '"success": true' "$ROOT/table")"
echo "LEVEL people=$people pieces=$pieces loss=$loss disk=${DISK:-0} kill=${KILL:-answered} late=${LATE:-0} silent=${SILENT:-0} arrival=${ARRIVAL:-after} $* : $won of 8, regret $(awk -v w="$won" 'BEGIN { print (w >= 1 ? 1 : 0) - w / 8 }')"
if [ "$won" = 8 ] || [ -z "${KEEP:-}" ]; then rm -rf "$ROOT"; else echo "kept: $ROOT"; fi

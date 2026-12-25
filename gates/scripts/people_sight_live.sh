#!/usr/bin/env bash
# people_sight_live.sh -- people who walk on a running netphysd, and a judge of whether everybody is shown to everybody.
#
#   people_sight_live.sh trial | cases | short | pauses | crowd | crowd_far | planted NAME:VERDICT... | quiet NAME:VERDICT... |
#                        no_result | again NAME
#
#   trial      twenty seconds, only to see that each kind of line that the judge lives on comes; quiet begins with it
#   cases      one centre and people about it at every distance to 900 m, and the judge's controls on that recording
#   short      fifteen people for a minute, in which each planted defect shows
#   pauses     the short walks, and each third client stands still for 60 ms every two seconds, as a headset on a radio link
#   crowd      $SIGHT_PEOPLE people (64) who walk within 50 m of one another
#   crowd_far  the same between 60 and 150 m from one who stands
#   planted    the short walks on NETPHYSD_PLANTED with NETPHYSD_PLANT=NAME; the judge must catch each by VERDICT, or let it pass
#              when VERDICT is pass, as with packets that are lost and repeated. When it is measured, nothing counts
#   quiet      cases, short, planted, pauses and crowd one after another, for a computer that does nothing else; it ends
#              at the first that fails among cases and short
#   again      the controls of the judge on the recording NAME that is in WORK already; no server is started
#   no_result  a stopped server, another build, and a server that starts again meanwhile: no verdict on any of them
#
# It starts a database and each server itself, on ports of its own, and stops them. The build under test is the file
# NETPHYSD; which program answers on the port is asked of the kernel before the walks and after them.
# NETPHYSD, NETPHYSD_PLANTED, OLD_NETPHYSD (for no_result), PEOPLE_RECORDER, FDBSERVER, FDBCLI, SEED and GUEST_ELF name
# the programs, and WORK a directory. $SIGHT_PORT and $SIGHT_FDB_PORT are its ports. $SIGHT_SERVER_CPUS and
# $SIGHT_RECORDER_CPUS, and $SIGHT_JUDGE_CPUS for quiet, are lists of processors for taskset, apart
# from each other, so that neither slows the other down.
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
port="${SIGHT_PORT:-7883}"
fdb_port="${SIGHT_FDB_PORT:-4897}"
state="${WORK:?name a directory in WORK}/people_sight"
cluster="$state/fdb.cluster"
every="0-$(($(nproc) - 1))"
server_cpus="${SIGHT_SERVER_CPUS:-$every}" recorder_cpus="${SIGHT_RECORDER_CPUS:-$every}"
judge_cpus="${SIGHT_JUDGE_CPUS:-$every}"
database_pid="" server_pid="" data=""

stop_server() {
	if [ -n "$server_pid" ]; then
		kill "$server_pid" 2> /dev/null || true
		wait "$server_pid" 2> /dev/null || true
		server_pid=""
	fi
}
cleanup() {
	stop_server
	if [ -n "$database_pid" ]; then
		kill "$database_pid" 2> /dev/null || true
		wait "$database_pid" 2> /dev/null || true
	fi
	if [ -n "$data" ]; then rm -rf "$data"; fi
}
trap cleanup EXIT

start_database() {
	rm -rf "$state"
	mkdir -p "$state/logs"
	data="$(mktemp -d "${SIGHT_DATA:-/dev/shm}/people_sight.XXXXXX")" # in memory: this is no test of a disk
	mkdir -m 700 "$state/certs"
	echo "sight:gate@127.0.0.1:$fdb_port" > "$cluster"
	taskset -c "$server_cpus" "$FDBSERVER" -p "127.0.0.1:$fdb_port" -C "$cluster" -d "$data" -L "$state/logs" > "$state/fdbserver.out" 2>&1 &
	database_pid=$!
	timeout 120 "$FDBCLI" -C "$cluster" --timeout 100 --exec 'configure new single memory'
	SEED_ZONES="${SIGHT_ZONES:-7777}" SEED_PLAYERS="$(seq -s , 301 350),$(seq -s , 401 464)" "$SEED" "$cluster" "$GUEST_ELF"
	(umask 077 && head -c 32 /dev/urandom | base64 -w0 > "$state/certs/ca-seed.b64")
}

# start_server PROGRAM [NAME=VALUE...]: up when this returns
start_server() {
	local program="$1"
	shift
	env NETPHYSD_CLUSTER_FILE="$cluster" NETPHYSD_GUEST_SHA="$(sha256sum "$GUEST_ELF" | cut -d' ' -f1)" \
		NETPHYSD_ZONE=7777 NETPHYSD_MTLS=0 NETPHYSD_PEOPLE=1 NETPHYSD_PORT="$port" NETPHYSD_HASH_PORT="$((port + 1))" \
		NETPHYSD_CERT_DIR="$state/certs" NETPHYSD_CA_SEED_FILE="$state/certs/ca-seed.b64" "$@" \
		taskset -c "$server_cpus" "$program" > "$state/server.out" 2>&1 &
	server_pid=$!
	for _ in $(seq 120); do
		if grep -Fqs 'serving WebTransport' "$state/server.out"; then return 0; fi
		kill -0 "$server_pid" 2> /dev/null || break
		sleep 0.5
	done
	echo "the server did not start:"
	tail -5 "$state/server.out"
	return 1
}

# walk NAME WALKS...: the walks on the server that is up, as $state/NAME.*
walk() {
	local name="$1"
	shift
	python3 "$scripts/people_sight_script.py" "$@" > "$state/$name.script"
	python3 "$scripts/running_server.py" "$port" > "$state/$name.before"
	timeout 900 taskset -c "$recorder_cpus" "$PEOPLE_RECORDER" --cert-dir "$state/certs" --port "$port" --script "$state/$name.script" --out "$data/$name" ||
		echo "the recorder ended with $?"
	python3 "$scripts/running_server.py" "$port" > "$state/$name.after"
	cp "$state/server.out" "$state/$name.server"
	mv "$data/$name.packets" "$data/$name.events" "$state/" # it writes to memory, for a disk can make it wait
}

# judge NAME PROGRAM ARGUMENTS...
judge() {
	local name="$1" program="$2"
	shift 2
	taskset -c "$judge_cpus" python3 "$scripts/judge_people_sight.py" "$state/$name" --server-before "$state/$name.before" \
		--server-after "$state/$name.after" --server-log "$state/$name.server" --program "$program" --setting NETPHYSD_PEOPLE=1 "$@"
}

# In quiet each verdict goes to $state/NAME.verdict, and is made while the next walks are walked already.
behind="" judges=()
# live NAME PROGRAM WALKS... -- JUDGE...: a server of its own, the walks on it, and the verdict
live() {
	local name="$1" program="$2" walks=() status=0
	shift 2
	while [ "$1" != -- ]; do
		walks+=("$1")
		shift
	done
	shift
	echo "== $name, $(date +%T)"
	start_server "$program" ${plant:+"NETPHYSD_PLANT=$plant"} || return 1
	walk "$name" "${walks[@]}"
	stop_server
	if [ -n "$behind" ]; then
		(judge "$name" "$program" "$@" > "$state/$name.verdict" 2>&1) &
		judges+=("$name:$!")
		return
	fi
	judge "$name" "$program" "$@" || status=$?
	return "$status"
}
# verdicts: wait for those that are being made, print them, and fail if one of them did. Exit status 4 says that people
# passed and only held cubes did not: that is told at the end, and stops nothing.
cubes_failed=""
verdicts() {
	local each status one=0
	for each in "${judges[@]}"; do
		status=0
		wait "${each#*:}" || status=$?
		echo "== the verdict on ${each%%:*}, exit status $status"
		cat "$state/${each%%:*}.verdict"
		if [ "$status" = 4 ]; then cubes_failed=yes; elif [ "$status" != 0 ]; then one=1; fi
	done
	judges=()
	return "$one"
}
trial() { live trial "$NETPHYSD" trial -- --lines; }
cases() { live cases "$NETPHYSD" cases -- --returns --clock --ring 0 --ring 1 --ring 2 "$@"; }
short() { live short "$NETPHYSD" short -- --returns --clock --ring 0 --ring 1; }
pauses() { live pauses "$NETPHYSD" short --pauses -- --clock --ring 0 --ring 1; }
crowd() { live crowd "$NETPHYSD" crowd --people "${SIGHT_PEOPLE:-64}" --seconds 30 -- --clock --ring 0; }
crowd_far() {
	live crowd_far "$NETPHYSD" crowd --people "${SIGHT_PEOPLE:-64}" --seconds 30 --least 60 --most 150 -- --clock --ring 1
}
planted() {
	local each plant loss status=0
	for each in "${@:?name the defects, each as NAME:VERDICT}"; do
		plant="${each%%:*}" loss=""
		if [[ "$plant" == *loss_* ]]; then loss=--loss; fi
		live "planted_${plant//,/_and_}" "$NETPHYSD_PLANTED" short -- --setting "NETPHYSD_PLANT=$plant" --expect "${each#*:}" ${loss:+"$loss"} || status=1
	done
	return "$status"
}

part="${1:-cases}"
failed=0
if [ "$part" = again ]; then
	judge "${2:?which recording}" "$NETPHYSD" --controls
	exit
fi
start_database
case "$part" in
cases) cases --controls || failed=$? ;;
trial | short | pauses | crowd | crowd_far) "$part" || failed=$? ;;
planted)
	shift
	planted "$@" || failed=$?
	;;
quiet)
	shift
	if ! trial; then
		echo "the first walk did not bring what the judge needs, so nothing else was run"
		exit 1
	fi
	behind=yes
	cases && short || failed=1
	if verdicts && [ "$failed" = 0 ]; then
		for next in "planted $*" pauses crowd; do
			$next || failed=1
		done
		verdicts || failed=1
	else
		failed=1
		echo "the plain run did not pass, so nothing else was run"
	fi
	if [ -n "$cubes_failed" ]; then
		echo "held cubes failed"
		if [ "$failed" = 0 ]; then failed=4; fi
	fi
	echo "== the end, $(date +%T)"
	;;
no_result)
	# expect_none NAME: the judge must answer NO RESULT, which is exit status 3 and neither pass nor fail
	expect_none() {
		local status=0
		judge "$1" "$NETPHYSD" > "$state/$1.verdict" 2>&1 || status=$?
		cat "$state/$1.verdict"
		if [ "$status" != 3 ] || ! grep -q '^NO RESULT' "$state/$1.verdict" || grep -q '^VIS:' "$state/$1.verdict"; then
			echo "FAIL: control $1: the judge gave a verdict (exit $status)"
			failed=1
		fi
	}
	start_server "$NETPHYSD"
	walk good crowd --people 2 --seconds 5
	{ judge good "$NETPHYSD" || true; } | grep 'the server on port' || { echo "FAIL: the judge does not know the build under test"; failed=1; }
	for name in stopped restarted; do
		for kind in packets events server; do cp "$state/good.$kind" "$state/$name.$kind"; done
	done
	cp "$state/good.before" "$state/restarted.before"
	stop_server
	python3 "$scripts/running_server.py" "$port" > "$state/stopped.before"
	cp "$state/stopped.before" "$state/stopped.after"
	expect_none stopped
	start_server "$NETPHYSD"
	python3 "$scripts/running_server.py" "$port" > "$state/restarted.after"
	expect_none restarted
	stop_server
	start_server "$OLD_NETPHYSD"
	walk old crowd --people 2 --seconds 5
	expect_none old
	;;
*)
	echo "no such part: $part"
	failed=2
	;;
esac
exit "$failed"

#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
# The tapes of the film, on servers and databases of its own, with the client's engine on Windows beside this Linux.
#
#   record_tapes.sh prepare    both databases, before the machine is kept quiet
#   record_tapes.sh window     the tapes walks and crowd on the new server, then old on the old one; all is stopped after.
#                              When the walkers stood still too often with a crowd of 32, that tape is kept as
#                              crowd_of_32 and crowd is recorded once more with 12. real_clients.txt says how many came
#   record_tapes.sh rehearse   prepare and record old alone
#   record_tapes.sh trial      prepare and record crowd with 12, and one person near and far, on the new server, into
#                              OUT_trial; and two whole clients see each other there (presence_client.gd)
# What rehearse and trial record is marked by a file TRIAL, and make_film.ps1 makes no film of it.
#   record_tapes.sh stop       whatever of it still runs
#
# SETTINGS (default ~/vis-film/tapes.env) names: NEW_PROGRAM NEW_COMMIT NEW_SHA256 OLD_PROGRAM OLD_COMMIT OLD_SHA256
# (OLD_LIBRARIES and NEW_LIBRARIES when libfdb_c lies beside them), NEW_CLIENT and OLD_CLIENT (the client/ directories),
# ENGINE, OUT, RUNNING_SERVER (running_server.py), FDBSERVER FDBCLI SEED GUEST_ELF, and SERVER_CPUS for taskset.
# A tape is no result when the server on the port is not the one that is named, before or after, or lost more than one
# step in a hundred, or when the walkers stood still for over 40 ms more than five times,
# or when a datagram held several entity packets, which the tape would lose. NAME.record says which.
set -euo pipefail
# shellcheck disable=SC1090
. "${SETTINGS:-$HOME/vis-film/tapes.env}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
state="${STATE:-$HOME/vis-film/tapes}"
declare -A port=([new]=7983 [old]=8083) fdb_port=([new]=5197 [old]=5297)

unit() { # NAME COMMAND...
	local name="$1"
	shift
	systemctl --user reset-failed "$name.service" 2> /dev/null || true
	systemd-run --user --quiet --collect --unit="$name" --property=CPUWeight=2000 \
		--property=StandardOutput="append:$state/$name.out" --property=StandardError="append:$state/$name.out" "$@"
}

database() { # new|old
	local which="$1" data cluster
	if systemctl --user is-active --quiet "vis-film-$which-fdb.service"; then return; fi
	rm -rf "${state:?}/$which"
	mkdir -p "$state/$which/logs"
	mkdir -m 700 "$state/$which/certs"
	data="$(mktemp -d "/dev/shm/vis_film_$which.XXXXXX")"
	echo "$data" > "$state/$which/data"
	cluster="$state/$which/fdb.cluster"
	echo "film:tape@127.0.0.1:${fdb_port[$which]}" > "$cluster"
	unit "vis-film-$which-fdb" "$FDBSERVER" -p "127.0.0.1:${fdb_port[$which]}" -C "$cluster" -d "$data" -L "$state/$which/logs"
	timeout 120 "$FDBCLI" -C "$cluster" --timeout 100 --exec 'configure new single memory'
	SEED_ZONES=7777 SEED_PLAYERS="$(seq -s , 201 207),$(seq -s , 401 432)" "$SEED" "$cluster" "$GUEST_ELF"
	(umask 077 && head -c 32 /dev/urandom | base64 -w0 > "$state/$which/certs/ca-seed.b64")
}

serve() { # new|old
	local which="$1" program libraries
	if [ "$which" = new ]; then
		program="$NEW_PROGRAM" libraries="${NEW_LIBRARIES:-}"
	else
		program="$OLD_PROGRAM" libraries="${OLD_LIBRARIES:-}"
	fi
	: > "$state/vis-film-$which-netphysd.out"
	unit "vis-film-$which-netphysd" --setenv=LD_LIBRARY_PATH="$libraries" \
		--setenv=NETPHYSD_CLUSTER_FILE="$state/$which/fdb.cluster" \
		--setenv=NETPHYSD_GUEST_SHA="$(sha256sum "$GUEST_ELF" | cut -d' ' -f1)" \
		--setenv=NETPHYSD_ZONE=7777 --setenv=NETPHYSD_MTLS=0 --setenv=NETPHYSD_PEOPLE=1 \
		--setenv=NETPHYSD_PORT="${port[$which]}" --setenv=NETPHYSD_HASH_PORT="$((port[$which] + 1))" \
		--setenv=NETPHYSD_CERT_DIR="$state/$which/certs" --setenv=NETPHYSD_CA_SEED_FILE="$state/$which/certs/ca-seed.b64" \
		taskset -c "${SERVER_CPUS:-0-$(($(nproc) - 1))}" "$program"
	for _ in $(seq 120); do
		if grep -Fqs 'serving WebTransport' "$state/vis-film-$which-netphysd.out"; then return; fi
		systemctl --user is-active --quiet "vis-film-$which-netphysd.service" || break
		sleep 0.5
	done
	tail -5 "$state/vis-film-$which-netphysd.out"
	echo "NO RESULT: the $which server does not serve"
	return 1
}

# What a tape was made by, so that it can be drawn again, by the same client or by a later one that replay_check.gd passes.
made_by() { # NAME CLIENT COMMIT SHA256
	local at changed
	at="$(wslpath -m "$2")"
	changed="$(git.exe -C "$at" status --porcelain --untracked-files=no -- cube_sandbox | tr -d "\r" | grep -c '\.gd$' || true)"
	{
		echo "server commit $3 sha256 $4"
		echo "client commit $(git.exe -C "$at" rev-parse HEAD | tr -d "\r"), $changed scripts of cube_sandbox changed since"
		sha256sum "$ENGINE"
		(cd "$OUT" && sha256sum "$1".packets "$1".events "$1".live "$1".moves "$1".server "$1".before "$1".after)
	} > "$OUT/$1.made_by"
}

tape() { # NAME new|old WALKS WATCHED [HOW_MANY_OF_THEM]
	local name="$1" which="$2" walks="$3" watched="$4" first="${5:-0}"
	local client commit sha256 log lines hash status=0
	if [ "$which" = new ]; then
		client="$NEW_CLIENT" commit="$NEW_COMMIT" sha256="$NEW_SHA256"
	else
		client="$OLD_CLIENT" commit="$OLD_COMMIT" sha256="$OLD_SHA256"
	fi
	# Both clients record with the same recorder.
	if [ ! "$client/tests/presence_film" -ef "$here" ]; then
		mkdir -p "$client/tests/presence_film"
		cp "$here"/*.gd "$here"/*.txt "$client/tests/presence_film/"
	fi
	log="$state/vis-film-$which-netphysd.out"
	lines="$(wc -l < "$log")"
	hash="$(curl -s -m 5 "http://127.0.0.1:$((port[$which] + 1))/cert-hash" | sed 's/.*"hash":"\([^"]*\)".*/\1/')"
	cat /proc/loadavg > "$OUT/$name.load"
	python3 "$RUNNING_SERVER" "${port[$which]}" > "$OUT/$name.before"
	"$ENGINE" --headless --path "$(wslpath -m "$client")" --script res://tests/presence_film/tape_walkers.gd -- \
		--gw="https://127.0.0.1:${port[$which]}/zone" --cert="$hash" --zone=7777 \
		--walks="res://tests/presence_film/$walks" --out="$(wslpath -m "$OUT")/$name" --watch="$watched" --first="$first" \
		> "$OUT/$name.walkers" 2>&1 < /dev/null || status=$?
	python3 "$RUNNING_SERVER" "${port[$which]}" > "$OUT/$name.after"
	cat /proc/loadavg >> "$OUT/$name.load"
	tail -n "+$((lines + 1))" "$log" > "$OUT/$name.server"
	python3 - "$OUT/$name" "$commit" "$sha256" "$status" "$(git.exe -C "$(wslpath -m "$client")" rev-parse --short=8 HEAD 2> /dev/null | tr -d "\r" || echo unknown)" << 'P' | tee "$OUT/$name.record"
import json, re, sys
prefix, commit, sha256, status, client = sys.argv[1:]
before, after = (json.load(open(f"{prefix}.{when}")) for when in ("before", "after"))
steps = [tuple(map(int, found)) for found in re.findall(r"people .*?steps=(\d+) lost=(\d+)", open(prefix + ".server").read())]
made, lost = sum(step[0] for step in steps), sum(step[1] for step in steps)
events = [line.split() for line in open(prefix + ".events")]
kinds = [event for event in events if event[3] == "datagrams"]
other = {}
for event in kinds:
    for word in event[5:]:
        size, count = map(int, word.split("="))
        other[size] = other.get(size, 0) + count
still = [int(event[4]) for event in events if event[3] == "stall" and int(event[4]) > 40000]
print(f"server commit {commit} sha256 {before.get('program')} process {before.get('process')} started {before.get('started')}")
print(f"client {client}; steps of people {made} made, {lost} lost; the walkers stood still over 40 ms {len(still)} times, {max(still, default=0) // 1000} ms at most")
print(f"datagrams {sum(int(event[4]) for event in kinds)}, not of 100 bytes: {other or 'none'}")
wrong = [what for what, bad in (
    ("the server is another build", before.get("program") != sha256),
    ("the server changed during the tape", any(before.get(key) != after.get(key) for key in ("program", "process", "started"))),
    ("the walks did not end", status != "0" or events[-1][3] != "finished"),
    ("the server counted no steps", made == 0),
    ("the server lost more than one step in a hundred", lost * 100 > made + lost),
    ("the datagrams were not counted", not kinds),
    ("datagrams held several entity packets", any(size > 100 for size in other)),
    ("the walkers stood still too often", len(still) > 5)) if bad]
print("TAPE NO RESULT: " + "; ".join(wrong) if wrong else "TAPE GOOD")
P
	made_by "$name" "$client" "$commit" "$sha256"
}

# Real clients are the sessions that came up; nobody else is in the crowd.
crowd() {
	local file
	tape crowd new presence_crowd.txt 401
	if grep -Fq 'the walkers stood still too often' "$OUT/crowd.record" && ! grep -Fq 'the server is another build' "$OUT/crowd.record"; then
		for file in "$OUT"/crowd.*; do mv "$file" "$OUT/crowd_of_32.${file##*.}"; done
		tape crowd new presence_crowd.txt 401 12
	fi
	awk '$4 == "up" { print $3 }' "$OUT/crowd.events" | sort -u | wc -l > "$OUT/real_clients.txt"
}

# Two clients as they are played, HELLO and all, against the server that is up.
whole_clients() {
	local player other hash pids=() status=0
	hash="$(curl -s -m 5 "http://127.0.0.1:$((port[new] + 1))/cert-hash" | sed 's/.*"hash":"\([^"]*\)".*/\1/')"
	for player in 201 203; do
		other=$((404 - player))
		"$ENGINE" --headless --path "$(wslpath -m "$NEW_CLIENT")" --script res://tests/cube_sandbox/presence_client.gd -- \
			--gw="https://127.0.0.1:${port[new]}/zone" --cert="$hash" --zone=7777 --player="$player" --body=1,2,3 \
			--poses=generator:walk_about --watch-person="$other" --stay=3 > "$OUT/whole_client_$player.log" 2>&1 < /dev/null &
		pids+=($!)
	done
	for player in "${pids[@]}"; do wait "$player" || status=$?; done
	grep -h PRESENCE_CLIENT "$OUT"/whole_client_*.log || true
	echo "whole clients: the last failure's exit status is $status, 0 is none"
}

stop() { # new|old, server|all
	local which="$1" name
	for name in netphysd fdb; do
		if [ "$name" = fdb ] && [ "$2" = server ]; then continue; fi
		systemctl --user stop "vis-film-$which-$name.service" 2> /dev/null || true
	done
	if [ "$2" = all ] && [ -f "$state/$which/data" ]; then
		data="$(cat "$state/$which/data")"
		case "$data" in /dev/shm/vis_film_*) rm -rf "$data" ;; esac
		rm -f "$state/$which/data"
	fi
}

if [ "${1:-}" = trial ]; then OUT="${OUT%/}_trial"; fi
mkdir -p "$state" "$OUT"
case "${1:-}" in
prepare)
	database new
	database old
	;;
window)
	if [ -e "$OUT/TRIAL" ]; then
		echo "$OUT holds a trial: name another folder in OUT"
		exit 1
	fi
	trap 'stop new all; stop old all' EXIT
	date
	serve new
	tape walks new presence_walks.txt 201,202,203
	crowd
	echo "Server commit $NEW_COMMIT, sha256 ${NEW_SHA256:0:8}" > "$OUT/server.txt"
	stop new all
	serve old
	tape old old presence_walks_old.txt 201,202
	date
	;;
rehearse)
	touch "$OUT/TRIAL"
	trap 'stop old all' EXIT
	database old
	serve old
	tape old old presence_walks_old.txt 201,202
	;;
trial)
	touch "$OUT/TRIAL"
	trap 'stop new all' EXIT
	database new
	serve new
	tape crowd new presence_crowd.txt 401 12
	tape still new presence_still.txt 201,203
	whole_clients
	awk '$4 == "up" { print $3 }' "$OUT/crowd.events" | sort -u | wc -l > "$OUT/real_clients.txt"
	echo "Trial, server commit $NEW_COMMIT" > "$OUT/server.txt"
	;;
stop)
	stop new all
	stop old all
	;;
*)
	sed -n '4,10p' "$0"
	exit 2
	;;
esac

#!/usr/bin/env bash
# island_client.sh -- the real client (client/), with no window, against the desk whose authority is the recruited role
# (client/desk/role_desk_start.sh), started on ports and units of its own and removed at the end.
#
#   the gate   a first participant connects through the discovery, must see the bot's cube move in every second, grabs a
#              cube and carries it; a second one must see the bot's cube and the first one's carried cube move
#   control 1  with the first participant gone, the same second one must fail, and for the carried cube alone
#   people     two more participants, tracked and walking about, must each see the other as a body whose root, head and
#              hands move in every second (tests/cube_sandbox/presence_client.gd)
#   control 3  one whose other closes three seconds after it was first seen must fail, for the seconds without them
#   sent on    a participant that asks a second desk, whose role holds another zone, is sent to the holder that this desk's
#              rows name, and plays there. A cluster has one role now, so the holder is the first desk's
#   control 4  before those rows are written, the same participant must fail
#   control 2  with the bot stopped, the same first one must fail, and for the bot's cube alone
#
# ENGINE names the Windows editor's console program (.#client-engine-windows), which runs here through WSL.
# FDB_SERVER, FDB_CLI, SEED, LOADCLIENT and GUEST_ELF name the desk's programs. ISLAND_CLIENT_PORT (UDP, default 24891,
# and TCP on the port after it) and ISLAND_CLIENT_FDB_PORT (default 4891) are its own.
set -euo pipefail
: "${ENGINE:?name the engine in ENGINE}"
root="${ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
port="${ISLAND_CLIENT_PORT:-24891}"
scratch="$(mktemp -d "$HOME/island-client.XXXXXX")"
export ROLE_DESK_NAME="island-client-$port" ROLE_DESK_PORT="$port" ROLE_DESK_FDB_PORT="${ISLAND_CLIENT_FDB_PORT:-4891}"
export ROLE_DESK_STATE="$scratch/desk" ROLE_DESK_ENVIRONMENT=/dev/null
cleanup() {
	"$root/client/desk/role_desk_stop.sh" > /dev/null 2>&1 || true
	ROLE_DESK_NAME="$ROLE_DESK_NAME-other" "$root/client/desk/role_desk_stop.sh" > /dev/null 2>&1 || true
	rm -rf "$scratch"
}
trap cleanup EXIT
fail() {
	echo "FAIL: $*"
	exit 1
}

"$root/client/desk/role_desk_start.sh" > "$scratch/start.out" 2>&1 || {
	cat "$scratch/start.out"
	fail "the desk did not start"
}
cp -r "$root/client" "$scratch/project"
# The store keeps the engine as plain files, which Windows runs and WSL does not start.
mkdir "$scratch/engine"
cp -L "$(dirname "$ENGINE")"/*editor*.exe "$scratch/engine/"
chmod u+x "$scratch/engine"/*.exe
engine="$scratch/engine/$(basename "$ENGINE")"
project="$(wslpath -w "$scratch/project")"
timeout 300 "$engine" --headless --path "$project" --import > "$scratch/import.out" 2>&1 < /dev/null || true

. "$root/gates/scripts/running_program.sh"
desk_pid() {
	systemctl --user show -p MainPID --value "$ROLE_DESK_NAME-$1.service"
}
program_is "the desk's server" "$(desk_pid fdb)" "$FDB_SERVER"
program_is "the bot" "$(desk_pid bot)" "$LOADCLIENT"
echo "the client's engine: sha256 $(sha256sum < "$engine" | cut -d' ' -f1); its project: $(cd "$root" && git rev-parse HEAD 2> /dev/null || echo unknown)$(cd "$root" && git diff --quiet HEAD -- client 2> /dev/null || echo ", client/ changed since")"

at_port="$port"
participant() { # a name, then its arguments; its verdict in the file of that name
	local name="$1"
	shift
	timeout 120 "$engine" --headless --path "$project" --script res://tests/cube_sandbox/play_through.gd -- \
		--gw="https://127.0.0.1:$at_port/zone" --disc="http://127.0.0.1:$((at_port + 1))/cert-hash" --zone=7777 "$@" \
		> "$scratch/$name.out" 2>&1 < /dev/null || true
	grep -ao 'PLAY_THROUGH_.*' "$scratch/$name.out" | tr -d '\r' | tail -1 > "$scratch/$name" || true
	echo "$name: $(cat "$scratch/$name")"
	[ -s "$scratch/$name" ] || tail -20 "$scratch/$name.out"
}
participant first --player=201 --watch=101:1 --watch-seconds=25 &
sleep 10
participant second --player=202 --grab=0 --watch=101:1,201:1 --watch-seconds=8
wait
for name in first second; do
	grep -q '^PLAY_THROUGH_PASS' "$scratch/$name" || {
		tail -20 "$scratch/$name.out"
		program_still "the desk's server"
		program_still "the bot"
		fail "the $name participant"
	}
done

person() { # a name, then its arguments; its verdict in the file of that name
	local name="$1"
	shift
	timeout 120 "$engine" --headless --path "$project" --script res://tests/cube_sandbox/presence_client.gd -- \
		--gw="https://127.0.0.1:$port/zone" --disc="http://127.0.0.1:$((port + 1))/cert-hash" --zone=7777 \
		--body=1,2,3 --poses=generator:walk_about "$@" > "$scratch/$name.out" 2>&1 < /dev/null || true
	grep -ao 'PRESENCE_CLIENT_.*' "$scratch/$name.out" | tr -d '\r' | tail -1 > "$scratch/$name" || true
	echo "$name: $(cat "$scratch/$name")"
	[ -s "$scratch/$name" ] || tail -20 "$scratch/$name.out"
}
person walker --player=201 --watch-person=202 --seconds=10 &
person watcher --player=202 --watch-person=201 --seconds=8
wait
for name in walker watcher; do
	grep -q '^PRESENCE_CLIENT_PASS' "$scratch/$name" || {
		tail -20 "$scratch/$name.out"
		program_still "the desk's server"
		fail "the $name does not see the other person"
	}
done
person leaver --player=203 --watch-person=204 --stop-after=3 &
person left --player=204 --watch-person=203 --seconds=8
wait
grep -q '^PRESENCE_CLIENT_FAIL second [0-9]*: the body was missing' "$scratch/left" ||
	fail "control: with the other closed, they were still seen, or something else failed"
echo "control: a person whose other has closed fails for the seconds without them"

participant alone --player=202 --grab=0 --watch=101:1,201:1 --watch-seconds=4
grep -q '^PLAY_THROUGH_FAIL player 201: 0 cubes moved' "$scratch/alone" ||
	fail "control: with the first participant gone, its cube was still seen to move, or something else failed"
echo "control: with the first participant gone, the second fails for the carried cube"

at_port="$((port + 4))"
ROLE_DESK_NAME="$ROLE_DESK_NAME-other" ROLE_DESK_PORT="$at_port" ROLE_DESK_FDB_PORT="$((ROLE_DESK_FDB_PORT + 1))" \
	ROLE_DESK_STATE="$scratch/other" ROLE_DESK_LISTED_ZONE=7778 ROLE_DESK_BOT=0 \
	"$root/client/desk/role_desk_start.sh" > "$scratch/start.out" 2>&1 || {
	cat "$scratch/start.out"
	fail "the second desk did not start"
}
participant astray --player=203 --watch=101:1 --watch-seconds=4
grep -q '^PLAY_THROUGH_FAIL' "$scratch/astray" ||
	fail "control: at a desk that does not hold the zone and names no holder, the participant did not fail"
echo "control: at a desk that does not hold the zone and names no holder, a participant fails"
owner="$(python3 -c 'import json, sys, urllib.request
answer = json.load(urllib.request.urlopen(sys.argv[1], timeout=10))
print(answer["owner"], answer["endpoint"])' "http://127.0.0.1:$((port + 1))/owner?zone=7777")"
# shellcheck disable=SC2086
"$FDB_CLI" -C "$scratch/other/fdb.cluster" --timeout 20 \
	--exec "writemode on; $("$scratch/other/island_rows" elsewhere 7777 $owner | paste -sd ';')" > /dev/null
participant sent_on --player=203 --watch=101:1 --watch-seconds=4
grep -q "^PLAY_THROUGH_PASS" "$scratch/sent_on" || {
	tail -20 "$scratch/sent_on.out"
	fail "a participant that asked the wrong desk was not sent to the holder"
}
ROLE_DESK_NAME="$ROLE_DESK_NAME-other" "$root/client/desk/role_desk_stop.sh" > /dev/null
at_port="$port"

program_still "the bot"
"$root/client/desk/role_desk_stop.sh" bot > /dev/null
sleep 2
participant quiet --player=203 --watch=101:1 --watch-seconds=4
grep -q '^PLAY_THROUGH_FAIL player 101: 0 cubes moved' "$scratch/quiet" ||
	fail "control: with the bot stopped, its cube was still seen to move, or something else failed"
echo "control: with the bot stopped, the first fails for the bot's cube"
program_still "the desk's server"
echo "PASS island_client"

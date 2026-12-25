#!/usr/bin/env bash
# island_desk.sh -- the desk whose authority is the recruited role (client/desk/role_desk_start.sh), started on ports
# and units of its own, asked what a client asks of it, and stopped and removed at the end, whatever happens.
#
#   the gate      the discovery serves the hash of the certificate that the edge shows, in the bytes the client reads,
#                 and says who holds zone 7777 and where; a granted player's grab in zone 7777 is committed
#   the world     a viewer whose player stands in the world is handed every cube of the scene within 50 m, at rest where
#                 the scene has it, each tick, and not the one at 60 m; so is one that holds a cube and does not stand
#                 anywhere else. One that does neither stands nowhere, and is handed nothing
#   the hash      certificates that are renewed each second are served as they change, and a session that is up when
#                 they do goes on; on the desk that renews none in its time the hash stays
#   control 1     with another zone listed, nobody holds zone 7777 and a client that asks for it is not welcomed
#   control 2     a player that is granted nothing is refused
#
# FDB_SERVER, FDB_CLI, SEED, LOADCLIENT, GUEST_ELF and WTCLIENT name the programs. ISLAND_DESK_PORT (UDP, default 24881,
# and TCP on the port after it) and ISLAND_DESK_FDB_PORT (default 4881) are its own.
set -euo pipefail
: "${WTCLIENT:?name netphys_wtclient in WTCLIENT}"
root="${ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
port="${ISLAND_DESK_PORT:-24881}"
scratch="$(mktemp -d "$HOME/island-desk.XXXXXX")"
export ROLE_DESK_NAME="island-desk-$port" ROLE_DESK_PORT="$port" ROLE_DESK_FDB_PORT="${ISLAND_DESK_FDB_PORT:-4881}"
export ROLE_DESK_STATE="$scratch/desk" ROLE_DESK_ENVIRONMENT=/dev/null ROLE_DESK_BOT=0
cleanup() {
	"$root/client/desk/role_desk_stop.sh" > /dev/null 2>&1 || true
	rm -rf "$scratch"
}
trap cleanup EXIT
fail() {
	echo "FAIL: $*"
	grep -h 'Severity="40"\|IslandAuthority_EdgeStopped' "$scratch"/desk/logs/*.xml 2> /dev/null | tail -5 | cut -c1-400 || true
	exit 1
}
. "$root/gates/scripts/running_program.sh"
desk_pid() {
	systemctl --user show -p MainPID --value "$ROLE_DESK_NAME-$1.service"
}
ask() {
	python3 -c 'import sys, urllib.request
print(urllib.request.urlopen(sys.argv[1], timeout=10).read().decode())' "http://127.0.0.1:$((port + 1))$1"
}
field() {
	python3 -c 'import json, sys
value = json.loads(sys.argv[1])
for name in sys.argv[2:]:
    value = value[int(name) if name.isdigit() else name]
print(value)' "$@"
}

# Sixteen cubes at rest beside each other, and one 60 m away.
scene() { # height
	for gid in $(seq 1 16); do
		echo "0 $gid $((gid * 400000)) $1 0 1 0 0 0"
	done
	echo "0 17 60400000 $1 0 1 0 0 0"
}
scene 100000 > "$scratch/scene"
scene 100001 > "$scratch/other"
ROLE_DESK_SCENE="$scratch/scene" "$root/client/desk/role_desk_start.sh" > "$scratch/start.out" 2>&1 || {
	cat "$scratch/start.out"
	fail "the desk did not start"
}
tail -5 "$scratch/start.out"
program_is "the desk's server" "$(desk_pid fdb)" "$FDB_SERVER"
shown="$(openssl x509 -in "$scratch/desk/client/zone-7777/server-cert.pem" -outform der | openssl dgst -sha256 -binary |
	base64 -w0 | tr '+/' '-_' | tr -d '=')"
answer="$(ask /cert-hash)"
echo "cert-hash: $answer"
[ "$(field "$answer" serverCertificateHashes 0 algorithm)" = sha-256 ] || fail "the discovery names no sha-256"
[ "$(field "$answer" serverCertificateHashes 0 value)" = "$shown" ] || fail "the discovery serves another hash than the edge's certificate has"
owner="$(ask '/owner?zone=7777')"
echo "owner: $owner"
[ "$(field "$owner" owner)" != 0 ] || fail "nobody holds zone 7777"
[ "$(field "$owner" endpoint)" = "127.0.0.1:$port:$((port + 1)):$shown" ] || fail "the holder's endpoint row is not the edge's"

look() { # look or stand, player, and the cube it holds; what it was handed into the file seen
	"$WTCLIENT" "$scratch/desk/client/zone-7777" "$port" 7777 server.fdb.fabric.internal "$@" > "$scratch/look.out" 2>&1 || {
		cat "$scratch/look.out"
		fail "a viewer was handed a state with no tick, or was not welcomed"
	}
	grep '^seen ' "$scratch/look.out" > "$scratch/seen" || true
}
same_places() { # the scene, and how many of its cubes are to be seen
	head -n "$2" "$1" | cut -d' ' -f2-5 | cmp -s - <(cut -d' ' -f2-5 "$scratch/seen")
}
# The 16 within 50 m on every tick, but for a lost datagram. The one at 60 m rests, so it is told of again only within
# 8, 16, 32 ticks and so on: more than once, and not on every tick.
often_enough() {
	awk '($2 <= 16 && $6 < 0.9 * $7) || $7 < 40 || ($2 == 17 && ($6 < 2 || $6 > 0.5 * $7)) { exit 1 }' "$scratch/seen"
}
look look 201
[ ! -s "$scratch/seen" ] || {
	cat "$scratch/seen"
	fail "a viewer that stands nowhere was handed a cube"
}
echo "a viewer that stands nowhere is handed nothing"
look stand 201
head -3 "$scratch/seen"
same_places "$scratch/scene" 17 || {
	cat "$scratch/seen"
	fail "a viewer that stands in the world was not handed all 17 cubes where they rest, the one at 60 m too"
}
often_enough || {
	cat "$scratch/seen"
	fail "a cube at rest was not handed as often as its distance asks for"
}
same_places "$scratch/other" 17 && fail "control: another scene compared equal"
[ "$(field "$(ask /cert-hash)" hash)" = "$shown" ] || fail "the hash changed on a desk that renews no certificate now"
echo "one that stands is handed the 16 cubes near it on every tick, and the one 60 m away less often; control: a scene 1 um higher compares unequal"
look look 202 1
same_places "$scratch/scene" 17 || {
	cat "$scratch/seen"
	fail "a viewer at cube 1 was not handed all 17 cubes, the one at 60 m too"
}
echo "a viewer that holds cube 1 is handed the 16 cubes near it, and the one 60 m away"

grab() { # player, cube
	status=0
	"$WTCLIENT" "$scratch/desk/client/$1" "$port" 7777 server.fdb.fabric.internal island "$2" "$3" > "$scratch/client.out" 2>&1 ||
		status=$?
	cat "$scratch/client.out"
}
grab zone-7777 201 2
[ "$status" = 0 ] || fail "the granted player's client ended with $status"
grep -q -- '-> COMMITTED' "$scratch/client.out" || fail "the grab was not committed"
grab zone-7777 999 3
[ "$status" = 3 ] || fail "control: a player that is granted nothing was not refused"
echo "control: a player that is granted nothing is refused"
program_still "the desk's server"
"$root/client/desk/role_desk_stop.sh" > /dev/null

ROLE_DESK_RENEW_SECONDS=1 ROLE_DESK_SCENE="$scratch/other" "$root/client/desk/role_desk_start.sh" > "$scratch/start.out" 2>&1 || fail "the desk with another scene did not start"
program_is "the second desk's server" "$(desk_pid fdb)" "$FDB_SERVER"
look stand 201
same_places "$scratch/scene" 17 && fail "control: a desk with another scene passed for this one"
[ "$(wc -l < "$scratch/seen")" = 17 ] || fail "control: the desk with another scene shows other cubes than 17"
echo "control: a desk that started in another scene is caught"
often_enough || fail "a session did not go on while the certificates were renewed"
before="$(field "$(ask /cert-hash)" hash)"
sleep 3
after="$(field "$(ask /cert-hash)" hash)"
[ "$before" != "$after" ] || fail "the certificates were not renewed"
case "$(field "$(ask '/owner?zone=7777')" endpoint)" in
"127.0.0.1:$port:$((port + 1)):$before" | *:) fail "the endpoint row kept the old hash" ;;
esac
look stand 202
[ -s "$scratch/seen" ] || fail "a new session is handed nothing after the certificates were renewed"
echo "renewed certificates are served, and a session goes on over them"
program_still "the second desk's server"
"$root/client/desk/role_desk_stop.sh" > /dev/null

ROLE_DESK_LISTED_ZONE=7778 "$root/client/desk/role_desk_start.sh" > "$scratch/start.out" 2>&1 || {
	cat "$scratch/start.out"
	fail "the control's desk did not start"
}
program_is "the third desk's server" "$(desk_pid fdb)" "$FDB_SERVER"
[ "$(field "$(ask '/owner?zone=7777')" owner)" = 0 ] || fail "control: zone 7777 is held though it is not listed"
grab zone-7778 201 2
[ "$status" = 1 ] || fail "control: a client was welcomed to zone 7777 though it is not listed (it ended with $status)"
echo "control: with zone 7778 listed in its place nobody holds zone 7777, and a client that asks for it is not welcomed"
program_still "the third desk's server"
echo "PASS island_desk"

#!/usr/bin/env bash
# island_desk.sh -- the desk whose authority is the recruited role (client/desk/role_desk_start.sh), started on ports
# and units of its own, asked what a client asks of it, and stopped and removed at the end, whatever happens.
#
#   the gate      the discovery serves the hash of the certificate that the edge shows, in the bytes the client reads,
#                 and says who holds zone 7777 and where; a granted player's grab in zone 7777 is committed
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

"$root/client/desk/role_desk_start.sh" > "$scratch/start.out" 2>&1 || {
	cat "$scratch/start.out"
	fail "the desk did not start"
}
tail -5 "$scratch/start.out"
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
"$root/client/desk/role_desk_stop.sh" > /dev/null

ROLE_DESK_LISTED_ZONE=7778 "$root/client/desk/role_desk_start.sh" > "$scratch/start.out" 2>&1 || {
	cat "$scratch/start.out"
	fail "the control's desk did not start"
}
[ "$(field "$(ask '/owner?zone=7777')" owner)" = 0 ] || fail "control: zone 7777 is held though it is not listed"
grab zone-7778 201 2
[ "$status" = 1 ] || fail "control: a client was welcomed to zone 7777 though it is not listed (it ended with $status)"
echo "control: with zone 7778 listed in its place nobody holds zone 7777, and a client that asks for it is not welcomed"
echo "PASS island_desk"

#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# role_desk_start.sh -- the desk whose authority is the role that FoundationDB's server recruits
# (fdbserver/islandauthority), on ports and units of its own beside live_desk_start.sh, whose authority is netphysd:
# a one-process cluster, a listed zone, a start world of 16 cubes at rest, the grants of the players, the party's
# seed, and one bot (netphys_loadclient --hello) that carries cube 1 to its place and keeps it moving.
#
#   client/desk/role_desk_start.sh            start (a fresh cluster every time), return when the desk is up
#   client/desk/role_desk_stop.sh             stop the units
#
# Binaries come from the flake, as for the live desk. Name any of FDB_SERVER, FDB_CLI, SEED, LOADCLIENT, GUEST_ELF
# to use a path instead, in the environment or in the file ROLE_DESK_ENVIRONMENT (default
# ~/.config/atelier-role-desk.env). ROLE_DESK_BOT=0 starts no bot.
# ROLE_DESK_PHYSICS=1 names GUEST_ELF as the island's physics guest; without it a cube is where its holder's last push
# put it.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repository="$(cd "$here/../.." && pwd)"
environment_file="${ROLE_DESK_ENVIRONMENT:-$HOME/.config/atelier-role-desk.env}"
if [ -f "$environment_file" ]; then
	# shellcheck disable=SC1090
	. "$environment_file"
fi

name="${ROLE_DESK_NAME:-atelier-role-desk}"
state="${ROLE_DESK_STATE:-$HOME/.local/state/$name}"
fdb_port="${ROLE_DESK_FDB_PORT:-4695}"
port="${ROLE_DESK_PORT:-7583}" # UDP: WebTransport. The certificate hash is on TCP port + 1.
zone="${ROLE_DESK_ZONE:-7777}"
# The zone that is listed for the role. Another one than the desk's is a check's control.
listed_zone="${ROLE_DESK_LISTED_ZONE:-$zone}"
players="${ROLE_DESK_PLAYERS:-101,201,202,203,204}"
roster="${ROLE_DESK_ROSTER:-101 0.0 1.2 -0.2 0}"
party_seed="${ROLE_DESK_PARTY_SEED:-7}"
bot="${ROLE_DESK_BOT:-1}"
bot_seconds="${ROLE_DESK_BOT_SECONDS:-3600}" # the bot runs this long, then starts again
cpu_weight="${ROLE_DESK_CPU_WEIGHT:-2000}"
physics="${ROLE_DESK_PHYSICS:-0}"

for taken in 4595 7483 7484; do
	for wanted in "$fdb_port" "$port" "$((port + 1))"; do
		[ "$wanted" != "$taken" ] || { echo "role desk: port $taken is the live desk's" >&2; exit 2; }
	done
done

flake_output() {
	nix build --extra-experimental-features 'nix-command flakes' --no-link --print-out-paths "$repository#$1"
}
FDB_SERVER="${FDB_SERVER:-$(flake_output fdbserver)/bin/fdbserver}"
FDB_CLI="${FDB_CLI:-$(flake_output fdbcli)/bin/fdbcli}"
SEED="${SEED:-$(flake_output seed)/bin/seed}"
LOADCLIENT="${LOADCLIENT:-$(flake_output netphys-loadclient)/bin/netphys_loadclient}"
GUEST_ELF="${GUEST_ELF:-$(flake_output avbd-guest)/share/cube.elf}"
for binary in "$FDB_SERVER" "$FDB_CLI" "$SEED" "$LOADCLIENT"; do
	[ -x "$binary" ] || { echo "role desk: not executable: $binary" >&2; exit 2; }
done
[ -f "$GUEST_ELF" ] || { echo "role desk: no guest: $GUEST_ELF" >&2; exit 2; }

for unit in "$name-fdb" "$name-bot"; do
	if systemctl --user is-active --quiet "$unit.service"; then
		echo "role desk: $unit is running; run role_desk_stop.sh first" >&2
		exit 1
	fi
	systemctl --user reset-failed "$unit.service" 2> /dev/null || true
done

rm -rf "$state"
mkdir -p "$state/data" "$state/logs"
mkdir -m 700 "$state/client"
cluster="$state/fdb.cluster"
echo "role:desk@127.0.0.1:$fdb_port" > "$cluster"
(umask 077 && head -c 32 /dev/urandom > "$state/seed")
"${CXX:-c++}" -std=c++20 -I"$repository" "$repository/gates/scripts/island_rows.cpp" -o "$state/island_rows"

run_unit() { # name, then the command
	local unit="$1"
	shift
	systemd-run --user --quiet --collect --unit="$unit" \
		--property=CPUWeight="$cpu_weight" \
		--property=StandardOutput="append:$state/$unit.out" --property=StandardError="append:$state/$unit.out" "$@"
}
cli() {
	timeout 90 "$FDB_CLI" -C "$cluster" --timeout 60 --exec "$*"
}
server=("$FDB_SERVER" -p "127.0.0.1:$fdb_port" -C "$cluster" -d "$state/data" -L "$state/logs")

# The rows are written before the role is there: an instance that finds no zone listed takes zone 0 or 1 and keeps it.
run_unit "$name-fdb" "${server[@]}"
cli 'configure new single ssd'
# The start world: four rows of four cubes of 18 cm, at rest on the floor, as netphysd's own start has them.
if [ -n "${ROLE_DESK_SCENE:-}" ]; then
	cp "$ROLE_DESK_SCENE" "$state/scene" # a line for each cube: 0, gid, x, y, z in micrometres, and the turn w x y z
else
	for gid in $(seq 1 16); do
		echo "0 $gid $((((gid - 1) % 4) * 350000 - 525000)) 100000 $((525000 - ((gid - 1) / 4) * 350000)) 1 0 0 0"
	done > "$state/scene"
fi
SEED_ZONES="$zone" SEED_PLAYERS="$players" SEED_SCENE="$state/scene" "$SEED" "$cluster" "$GUEST_ELF"
guest_row=""
[ "$physics" = 0 ] || guest_row="; $("$state/island_rows" guest "$(sha256sum "$GUEST_ELF" | cut -d' ' -f1)")"
cli "writemode on; $("$state/island_rows" zone "$listed_zone" 0); $("$state/island_rows" party_seed "$party_seed")$guest_row"
systemctl --user stop "$name-fdb.service"

run_unit "$name-fdb" --property=Restart=on-failure \
	--setenv=ISLAND_AUTHORITY_EDGE_PORT="$port" --setenv=ISLAND_AUTHORITY_DISCOVERY_PORT="$((port + 1))" \
	--setenv=ISLAND_AUTHORITY_EDGE_SEED_FILE="$state/seed" \
	--setenv=ISLAND_AUTHORITY_EDGE_CLIENT_DIRECTORY="$state/client" \
	--setenv=ISLAND_AUTHORITY_EDGE_RENEW_SECONDS="${ROLE_DESK_RENEW_SECONDS:-}" \
	"${server[@]}" --knob_island_authority_enabled=true
for attempt in $(seq 240); do
	grep -qs 'IslandAuthority_DiscoveryServing' "$state"/logs/*.xml && break
	if [ "$attempt" -eq 240 ] || ! systemctl --user is-active --quiet "$name-fdb.service"; then
		echo "role desk: the role is not serving" >&2
		tail -20 "$state/$name-fdb.out" >&2
		exit 1
	fi
	sleep 0.5
done

if [ "$bot" != 0 ]; then
	printf '%s\n' "$roster" > "$state/roster"
	run_unit "$name-bot" --property=Restart=always --property=RestartSec=1 \
		"$LOADCLIENT" run --hello --cert-dir "$state/client/zone-$listed_zone" --port "$port" --zone "$zone" \
		--roster "$state/roster" --travel-speed 1 --hertz 30 --warmup 2 --seconds "$bot_seconds"
	sleep 3
	systemctl --user is-active --quiet "$name-bot.service" || {
		echo "role desk: the bot is not running" >&2
		tail -20 "$state/$name-bot.out" >&2
		exit 1
	}
fi

cat > "$state/desk.txt" << EOF
session=https://127.0.0.1:$port/zone
discovery=http://127.0.0.1:$((port + 1))/cert-hash
zone=$zone
players=$players
bot=$([ "$bot" != 0 ] && echo "$roster" || echo none)
EOF
echo "role desk: up"
cat "$state/desk.txt"

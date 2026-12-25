#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# live_desk_start.sh -- an authority with a bot, on one Linux desk: a one-process FoundationDB cluster, a seeded
# zone of 16 cubes, netphysd serving WebTransport, and one bot (netphys_loadclient --roster) that carries cube 1
# to its place and keeps it moving. Each process is a systemd user unit named atelier-live-desk-*, so
# live_desk_stop.sh stops exactly what this started and nothing else.
#
#   client/desk/live_desk_start.sh            start (a fresh cluster every time), return when the bot is up
#   client/desk/live_desk_stop.sh             stop the units
#
# Binaries come from the flake (nix build .#fdbserver and so on, a long build when the store has none). Name
# any of FDB_SERVER, FDB_CLI, SEED, NETPHYSD, LOADCLIENT, GUEST_ELF to use a path instead, in the environment
# or in the file LIVE_DESK_ENVIRONMENT (default ~/.config/atelier-live-desk.env).
#
# LIVE_DESK_UNITS names the units, for a second desk beside the first; it needs its own LIVE_DESK_STATE, LIVE_DESK_PORT
# and LIVE_DESK_FDB_PORT too. LIVE_DESK_PEOPLE=0 has netphysd serve cubes alone, and no people.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repository="$(cd "$here/../.." && pwd)"
environment_file="${LIVE_DESK_ENVIRONMENT:-$HOME/.config/atelier-live-desk.env}"
if [ -f "$environment_file" ]; then
	# shellcheck disable=SC1090
	. "$environment_file"
fi

state="${LIVE_DESK_STATE:-$HOME/.local/state/atelier-live-desk}"
fdb_port="${LIVE_DESK_FDB_PORT:-4595}"
port="${LIVE_DESK_PORT:-7483}" # UDP: WebTransport. The certificate hash is on TCP port + 1.
zone="${LIVE_DESK_ZONE:-7777}"
zones="${LIVE_DESK_ZONES:-$zone}" # every zone the authority holds, by commas; the bot is in the one above
# Who may grab: the bot is 101; 201 to 204 are for clients (client/README.md says which is which).
players="${LIVE_DESK_PLAYERS:-101,201,202,203,204}"
# The bot's place, "player x y z layer" in metres: above the cubes, in front of a person in a headset.
roster="${LIVE_DESK_ROSTER:-101 0.0 1.2 -0.2 0}"
bot_seconds="${LIVE_DESK_BOT_SECONDS:-3600}" # the bot runs this long, then starts again
# The desk is the session: under a build it must get the processor first. A user unit may raise its weight; a
# negative nice value needs a privilege this script does not ask for.
cpu_weight="${LIVE_DESK_CPU_WEIGHT:-2000}"
desk_units="${LIVE_DESK_UNITS:-atelier-live-desk}"

flake_output() {
	nix build --extra-experimental-features 'nix-command flakes' --no-link --print-out-paths "$repository#$1"
}
FDB_SERVER="${FDB_SERVER:-$(flake_output fdbserver)/bin/fdbserver}"
FDB_CLI="${FDB_CLI:-$(flake_output fdbcli)/bin/fdbcli}"
SEED="${SEED:-$(flake_output seed)/bin/seed}"
NETPHYSD="${NETPHYSD:-$(flake_output netphysd)/bin/netphysd}"
LOADCLIENT="${LOADCLIENT:-$(flake_output netphys-loadclient)/bin/netphys_loadclient}"
GUEST_ELF="${GUEST_ELF:-$(flake_output avbd-guest)/share/cube.elf}"
for binary in "$FDB_SERVER" "$FDB_CLI" "$SEED" "$NETPHYSD" "$LOADCLIENT"; do
	[ -x "$binary" ] || { echo "live desk: not executable: $binary" >&2; exit 2; }
done
[ -f "$GUEST_ELF" ] || { echo "live desk: no guest: $GUEST_ELF" >&2; exit 2; }

units=("$desk_units-fdb" "$desk_units-netphysd" "$desk_units-bot")
for unit in "${units[@]}"; do
	if systemctl --user is-active --quiet "$unit.service"; then
		echo "live desk: $unit is running; run live_desk_stop.sh first" >&2
		exit 1
	fi
	systemctl --user reset-failed "$unit.service" 2>/dev/null || true
done

rm -rf "$state"
mkdir -p "$state/data" "$state/logs"
mkdir -m 700 "$state/certs"
cluster="$state/fdb.cluster"
echo "live:desk@127.0.0.1:$fdb_port" > "$cluster"

run_unit() { # name, then the command
	local name="$1"
	shift
	systemd-run --user --quiet --collect --unit="$name" \
		--property=CPUWeight="$cpu_weight" \
		--property=StandardOutput="append:$state/$name.out" --property=StandardError="append:$state/$name.out" "$@"
}

run_unit "$desk_units-fdb" \
	"$FDB_SERVER" -p "127.0.0.1:$fdb_port" -C "$cluster" -d "$state/data" -L "$state/logs"
timeout 90 "$FDB_CLI" -C "$cluster" --exec 'configure new single ssd' --timeout 60
SEED_ZONES="$zones" SEED_PLAYERS="$players" "$SEED" "$cluster" "$GUEST_ELF"

(umask 077 && head -c 32 /dev/urandom | base64 -w0 > "$state/certs/ca-seed.b64")
run_unit "$desk_units-netphysd" \
	--setenv=NETPHYSD_CLUSTER_FILE="$cluster" \
	--setenv=NETPHYSD_GUEST_SHA="$(sha256sum "$GUEST_ELF" | cut -d' ' -f1)" \
	--setenv=NETPHYSD_ZONE="$zone" --setenv=NETPHYSD_ZONES="$zones" --setenv=NETPHYSD_MTLS=0 --setenv=NETPHYSD_PEOPLE="${LIVE_DESK_PEOPLE:-1}" \
	--setenv=NETPHYSD_PLANT="${NETPHYSD_PLANT:-}" \
	--setenv=NETPHYSD_CERT_DIR="$state/certs" --setenv=NETPHYSD_CA_SEED_FILE="$state/certs/ca-seed.b64" \
	--setenv=NETPHYSD_PORT="$port" --setenv=NETPHYSD_HASH_PORT="$((port + 1))" \
	"$NETPHYSD"
for attempt in $(seq 60); do
	grep -Fqs 'serving WebTransport' "$state/$desk_units-netphysd.out" && break
	if [ "$attempt" -eq 60 ] || ! systemctl --user is-active --quiet "$desk_units-netphysd.service"; then
		echo "live desk: netphysd is not serving" >&2
		tail -20 "$state/$desk_units-netphysd.out" >&2
		exit 1
	fi
	sleep 0.5
done
# Which program serves, before any client comes. live_desk_run.sh holds a test to it.
authority="$(systemctl --user show -p MainPID --value "$desk_units-netphysd.service")"
echo "live desk: authority $(readlink "/proc/$authority/exe") sha256 $(sha256sum < "/proc/$authority/exe" | cut -d' ' -f1)"

printf '%s\n' "$roster" > "$state/roster"
run_unit "$desk_units-bot" --property=Restart=always --property=RestartSec=1 \
	"$LOADCLIENT" run --cert-dir "$state/certs" --port "$port" --zone "$zone" --roster "$state/roster" \
	--travel-speed 1 --hertz 30 --warmup 2 --seconds "$bot_seconds"
sleep 3
systemctl --user is-active --quiet "$desk_units-bot.service" || {
	echo "live desk: the bot is not running" >&2
	tail -20 "$state/$desk_units-bot.out" >&2
	exit 1
}

cat > "$state/desk.txt" <<EOF
session=https://127.0.0.1:$port/zone
discovery=http://127.0.0.1:$((port + 1))/cert-hash
zone=$zone
players=$players
bot=$roster
EOF
echo "live desk: up"
cat "$state/desk.txt"

#!/usr/bin/env bash
# island_presence.sh -- people come before cubes, on the desk whose authority is the recruited role. One player walks and
# carries a cube through a pile of 32, another watches, and netphys_wtclient's "relay" measures what the watcher is sent
# of the walker. The desk runs without physics and with it, in turn, twice each.
#
#   rate          the walker's state comes at 31 or more a second, in every run. The island's tick is 32 a second
#   delay         physics adds at most 5 ms to the median time from a MOVE to the first state that has it
#   the cubes     with physics the walker's cube moves others; without it none moves. So the runs are what they say
#   a newcomer    a player who joins when the pile has come to rest, and one who joins 5 s later, are handed all 32 cubes at the
#                 same places. The next holder is asked too: the server is stopped and started, and a third player joins
#   control 1     a record with half the states is refused, and one that is 6 ms later than without physics
#   control 2     a run without physics that is judged as one with physics is refused
#   control 3     what a newcomer would have if only changed cubes were sent, and a pile with one cube 1 mm away, are refused.
#                 The simulation plants the defect itself (island_physics_control_sleeping_unsent.toml)
#
# The limits were written before the first run. Physics that takes longer than a tick makes the cubes slower, and that is
# printed: the places a second at which the carried cube was shown.
#
# FDB_SERVER, FDB_CLI, SEED, LOADCLIENT, GUEST_ELF and WTCLIENT name the programs. ISLAND_PRESENCE_PORT (UDP, default
# 24891, and TCP on the port after it) and ISLAND_PRESENCE_FDB_PORT (default 4891) are its own.
set -euo pipefail
: "${WTCLIENT:?name netphys_wtclient in WTCLIENT}"
RATE_AT_LEAST=31
DELAY_ADDED_AT_MOST=5000 # microseconds
SECONDS_EACH=20
root="${ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
port="${ISLAND_PRESENCE_PORT:-24891}"
scratch="$(mktemp -d "$HOME/island-presence.XXXXXX")"
export ROLE_DESK_NAME="island-presence-$port" ROLE_DESK_PORT="$port" ROLE_DESK_FDB_PORT="${ISLAND_PRESENCE_FDB_PORT:-4891}"
export ROLE_DESK_STATE="$scratch/desk" ROLE_DESK_ENVIRONMENT=/dev/null ROLE_DESK_BOT=0 ROLE_DESK_SCENE="$scratch/scene"
cleanup() {
	"$root/client/desk/role_desk_stop.sh" > /dev/null 2>&1 || true
	rm -rf "$scratch"
}
trap cleanup EXIT
fail() {
	echo "FAIL: $*"
	exit 1
}
. "$root/gates/scripts/running_program.sh"

for gid in $(seq 1 32); do
	place=$((gid - 1))
	# The guest's cubes are 0.2 m wide: two layers of 16, at rest from the start.
	echo "0 $gid $(((place % 4) * 210000 - 315000)) $((100000 + place / 16 * 200000)) $((place / 4 % 4 * 210000 - 315000)) 1 0 0 0"
done > "$scratch/scene"

# relay STATES SECONDS MEDIAN P95 LONGEST GAP HELD OTHERS
judge_rate() { awk -v least="$RATE_AT_LEAST" '{ exit !($2 / $3 >= least) }' <<< "$1"; }
judge_delay() { # without physics, with it
	awk -v most="$DELAY_ADDED_AT_MOST" 'NR == 1 { without = $4 } NR == 2 { exit !($4 <= without + most) }' <<< "$1"$'\n'"$2"
}
judge_physics() { awk '{ exit !($8 > 0 && $9 > 0) }' <<< "$1"; }

newcomer() { # player, and the file for the places of the cubes it is handed
	"$WTCLIENT" "$scratch/desk/client/zone-7777" "$port" 7777 server.fdb.fabric.internal stand "$1" > "$scratch/look.out" 2>&1 || return 1
	{ grep '^seen ' "$scratch/look.out" || true; } | cut -d' ' -f2-5 > "$2"
}
judge_newcomer() { # places, and those they must be
	[ "$(wc -l < "$1")" = 32 ] && cmp -s "$1" "$2"
}
newcomers() {
	settled=0
	for attempt in $(seq 20); do
		newcomer 203 "$scratch/first" || fail "a newcomer was not welcomed"
		sleep 5
		newcomer 204 "$scratch/second" || fail "a newcomer was not welcomed"
		judge_newcomer "$scratch/second" "$scratch/first" && settled=1 && break
	done
	[ "$settled" = 1 ] || {
		diff "$scratch/first" "$scratch/second" | head -5
		fail "two newcomers were not handed the same 32 cubes at rest"
	}
	echo "two newcomers, 5 s apart, are handed all 32 cubes at rest at the same places (look $attempt)"
	systemctl --user restart "$ROLE_DESK_NAME-fdb.service"
	welcomed=0 # no one is until the lease of the holder before has passed and the rows are read
	for attempt in $(seq 60); do
		newcomer 201 "$scratch/third" && welcomed=1 && break
		sleep 1
	done
	[ "$welcomed" = 1 ] || fail "nobody was welcomed after the server was started again"
	judge_newcomer "$scratch/third" "$scratch/first" || {
		diff "$scratch/first" "$scratch/third" | head -5
		fail "the next holder does not hand a newcomer the pile where it slept"
	}
	echo "the next holder hands a newcomer the same 32 cubes at the same places"
	: > "$scratch/changed"
	judge_newcomer "$scratch/changed" "$scratch/first" && fail "control: only the cubes that changed passed for all"
	awk 'NR == 5 { $2 += 1000 } { print }' "$scratch/first" > "$scratch/moved"
	judge_newcomer "$scratch/moved" "$scratch/first" && fail "control: a cube 1 mm away passed"
	echo "controls: only the cubes that changed, and a cube 1 mm away, are each refused"
}

run() { # 0 or 1: with physics
	ROLE_DESK_PHYSICS="$1" "$root/client/desk/role_desk_start.sh" > "$scratch/start.out" 2>&1 || {
		cat "$scratch/start.out"
		fail "the desk did not start"
	}
	if [ "$1" = 1 ] && [ "$round" = 1 ]; then
		newcomers # before the program is named: it starts the server again
	fi
	program_is "the desk's server" "$(systemctl --user show -p MainPID --value "$ROLE_DESK_NAME-fdb.service")" "$FDB_SERVER"
	"$WTCLIENT" "$scratch/desk/client/zone-7777" "$port" 7777 server.fdb.fabric.internal relay 201 1 202 "$SECONDS_EACH" \
		> "$scratch/relay.out" 2>&1 || {
		cat "$scratch/relay.out"
		fail "the walker or the watcher got no answer"
	}
	program_still "the desk's server"
	if grep -h 'Severity="40"\|IslandAuthority_GuestRefused' "$scratch"/desk/logs/*.xml | cut -c1-400 | grep .; then
		fail "the server logged an error"
	fi
	"$root/client/desk/role_desk_stop.sh" > /dev/null
	line="$(grep '^relay ' "$scratch/relay.out")"
	awk -v physics="$1" '{ printf "physics %d: %.1f states of the walker a second; delay median %.1f ms, 95th %.1f ms, longest %.1f ms; longest gap %.1f ms; the carried cube at %.1f places a second, the others at %d places\n",
		physics, $2 / $3, $4 / 1000, $5 / 1000, $6 / 1000, $7 / 1000, $8 / $3, $9 }' <<< "$line"
	judge_rate "$line" || fail "the walker's state came less than $RATE_AT_LEAST times a second"
}

echo "load average: $(cut -d' ' -f1-3 /proc/loadavg)"
for round in 1 2; do
	run 0
	without="$line"
	judge_physics "$without" && fail "a cube that nobody carries moved on a desk without physics"
	run 1
	with="$line"
	judge_physics "$with" || fail "the walker's cube moved no other on a desk with physics"
	judge_delay "$without" "$with" || fail "physics adds more than $DELAY_ADDED_AT_MOST microseconds to the median delay (round $round)"
done

judge_rate "$(awk '{ $2 = $2 / 2; print }' <<< "$with")" && fail "control: half the states passed"
judge_delay "$without" "$(awk '{ $4 += 6000; print }' <<< "$without")" && fail "control: a delay of 6 ms more passed"
judge_physics "$without" && fail "control: a desk without physics passed for one with it"
echo "controls: half the states, 6 ms more delay, and a desk without physics are each refused"
echo "PASS island_presence"

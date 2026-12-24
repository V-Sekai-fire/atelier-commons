#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# long_haul_check.sh -- does long_haul.sh's network do what its profile asks, and can this check tell? It
# brings a profile up, sends test datagrams along every directed pair, measures them in the kernel, and
# compares what arrived with what was asked. Each claim has a planted control that must fail. The test
# datagrams go 50 a second, the cadence of a voice frame: netem draws its jitter for each packet, so a faster
# stream on one path queues behind itself and the delay it meets is no longer the profile's.
#
#   long_haul_check.sh controls            the controls and their honest counterparts (about six minutes)
#   long_haul_check.sh routes [engine]     every route profile in every placement (about a minute each)
#   long_haul_check.sh one <profile> <placement> <engine> [each_second]
#
# The lines, fixed before any run. For each directed pair of a profile:
#   median   within 1 ms + 2 percent of the profile's one-way delay
#   p95      within 3 ms + 5 percent of the delay plus 1.645 standard deviations of its jitter
#   loss     where the profile asks 1 percent or more: between 0.4 and 1.8 times that (a minute at 50 a second
#            holds about fifteen runs of loss, so the rate itself is rough); and where at least 100 runs were
#            seen, which is the burst check's 10 percent loss at 125 a second, a mean run within 20 percent of
#            burst_packets. Where the profile asks less than 1 percent, under 1 percent: a minute cannot
#            count one loss in a thousand
#   sent     at least nine tenths of the test datagrams were seen leaving
# A run in which a pair without jitter arrives more than 2 ms late at its p95 is repeated, twice at most: the
# machine stalled, and the run says nothing about the profile. The count of such runs is printed.
# And for the desk: the namespaces, links and queues are the same after down as before up, and the units named
# in LONG_HAUL_LIVE_UNITS are active, and the ports in LONG_HAUL_LIVE_TCP_PORTS answer, before and after.
#
# Controls, each of which must fail its line: the delay taken out of a route profile (median); loss made to
# fall on each packet by itself (burst length); both directions of an asymmetric pair given one delay (median,
# by direction); a namespace of this script's prefix planted before up (up must refuse); a namespace planted
# during a run (the before-and-after comparison must name it).
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
long_haul="$here/long_haul.sh"
work="${LONG_HAUL_WORK:-$HOME/.cache/long_haul_check}"
seconds="${LONG_HAUL_SECONDS:-60}"
live_units="${LONG_HAUL_LIVE_UNITS-atelier-live-desk-fdb atelier-live-desk-netphysd atelier-live-desk-bot}"
live_ports="${LONG_HAUL_LIVE_TCP_PORTS-4595 7484}"
mkdir -p "$work"
results=()
failures=0
late_runs=0

record() { # verdict, name
	results+=("$1 $2")
	echo "== $1 $2"
}
expect_pass() { if [ "$1" -eq 0 ]; then record PASS "$2"; else record FAIL "$2"; failures=$((failures + 1)); fi; }
expect_fail() { # a control: it is right when the check under it fails
	if [ "$1" -ne 0 ]; then record "PASS (the control failed, as it must)" "$2"; else
		record "FAIL (the control passed)" "$2"
		failures=$((failures + 1))
	fi
}

trap 'bash "$long_haul" down > /dev/null 2>&1' EXIT

live_units_active() {
	local unit bad=0
	for unit in $live_units; do
		systemctl --user is-active --quiet "$unit.service" || { echo "not active: $unit"; bad=1; }
	done
	local port
	for port in $live_ports; do
		(exec 7<> "/dev/tcp/127.0.0.1/$port") 2> /dev/null || { echo "no answer on port $port"; bad=1; }
	done
	return "$bad"
}

# Brings a profile up, optionally spoils it, measures, and judges the rows against what the profile asked
# before it was spoiled. Arguments: name, profile, placement, engine, datagrams a second, then the spoiling
# function or "".
measure_once() {
	local name="$1" profile="$2" placement="$3" engine="$4" each_second="$5" spoil="$6"
	local expected="$work/$name.expected" trace="$work/$name.trace" rows="$work/$name.rows"
	# shellcheck disable=SC2086
	bash "$long_haul" up "$profile" $placement --engine "$engine" || return 2
	cp /run/lh_state/links "$expected"
	[ -z "$spoil" ] || "$spoil" > /dev/null
	bash "$long_haul" measure "$((seconds + 8))" "$trace" &
	local attempt
	for attempt in $(seq 100); do
		grep -qs '^ready' "$trace" && break
		sleep 0.2
	done
	local from to rest
	while read -r from to rest; do
		bash "$long_haul" probe "$from" "$to" "$((seconds * each_second))" "$each_second" 100 &
	done < "$expected"
	wait
	bash "$long_haul" report "$trace"
	bash "$long_haul" report "$trace" --rows > "$rows"
	bash "$long_haul" down > /dev/null || return 2
	gawk -v wanted="$(((seconds - 2) * each_second))" '
		function miss(text) { printf "   miss %-22s %s\n", pair, text; bad = 1 }
		FNR == NR {
			pair = $1 ">" $2; pairs[pair] = 1
			for (i = 3; i < NF; i += 2) asked[pair, $i] = $(i + 1)
			next
		}
		/^WARNING/ { print "   " $0; next }
		{
			pair = $1; seen[pair] = 1
			if (!(pair in pairs)) next
			delay = asked[pair, "delay_ms"] + 0; high = delay + 1.645 * asked[pair, "jitter_ms"]
			loss = asked[pair, "loss_percent"] + 0; burst = asked[pair, "burst_packets"] + 0
			if ($2 < 0.9 * wanted) miss("only " $2 " of " wanted " datagrams were seen leaving in time to be counted")
			if ($10 < delay - 1 - 0.02 * delay || $10 > delay + 1 + 0.02 * delay) miss("median " $10 " ms, asked " delay)
			if ($11 < high - 3 - 0.05 * high || $11 > high + 3 + 0.05 * high) miss(sprintf("p95 %s ms, asked %.2f", $11, high))
			if (loss >= 1) {
				if ($4 < 0.4 * loss || $4 > 1.8 * loss) miss("loss " $4 " percent, asked " loss)
				if (burst > 1 && $5 >= 100 && ($6 < burst * 0.8 || $6 > burst * 1.2)) miss("mean run of losses " $6 ", asked " burst)
			} else if ($4 >= 1) miss("loss " $4 " percent, asked " loss)
		}
		END {
			for (pair in pairs) if (!(pair in seen)) miss("no datagram was measured")
			exit bad
		}' "$expected" "$rows"
}

# A pair without jitter should arrive on its delay to a tenth of a millisecond. When its p95 is more than 2 ms
# late, the machine itself stalled during the run, and the run says nothing about the profile: it is repeated,
# twice at most, for a control as for an honest run.
measure_and_judge() {
	local attempt status
	for attempt in 1 2 3; do
		measure_once "$@"
		status=$?
		gawk 'FNR == NR { if (!($0 ~ / jitter_ms [0-9.]*[1-9]/)) steady[$1 ">" $2] = 1; next }
			($1 in steady) && $11 - $9 > 2 { late = 1 } END { exit !late }' "$work/$1.expected" "$work/$1.rows" || return "$status"
		echo "   the machine itself was late in this run (a pair without jitter arrived more than 2 ms late at p95)"
		late_runs=$((late_runs + 1))
	done
	return "$status"
}

spoil_delay() {
	local from to rest
	while read -r from to rest; do
		bash "$long_haul" set "$from" "$to" delay_ms 0 jitter_ms 0
	done < /run/lh_state/links
}
spoil_burst() { bash "$long_haul" set alpha beta burst_packets 1; }
spoil_asymmetry() {
	bash "$long_haul" set alpha beta delay_ms 75
	bash "$long_haul" set beta alpha delay_ms 75
}

controls() {
	local engine status
	live_units_active
	expect_pass "$?" "the live units are active and their ports answer, before"
	bash "$long_haul" snapshot > "$work/before.snapshot"

	for engine in netem departure; do
		measure_and_judge "route_$engine" new_york_tokyo.typical midway "$engine" 50 ""
		expect_pass "$?" "$engine: New York-Tokyo typical, midway, meets its profile"
		measure_and_judge "no_delay_$engine" new_york_tokyo.typical midway "$engine" 50 spoil_delay
		expect_fail "$?" "$engine: control, the delay removed"
		measure_and_judge "burst_$engine" check_burst "" "$engine" 125 ""
		expect_pass "$?" "$engine: loss comes in runs of the asked length"
		measure_and_judge "independent_$engine" check_burst "" "$engine" 125 spoil_burst
		expect_fail "$?" "$engine: control, loss on each packet by itself"
		measure_and_judge "asymmetric_$engine" check_asymmetric "" "$engine" 50 ""
		expect_pass "$?" "$engine: each direction of a pair has its own delay"
		measure_and_judge "symmetric_$engine" check_asymmetric "" "$engine" 50 spoil_asymmetry
		expect_fail "$?" "$engine: control, one delay for both directions"
	done

	bash "$long_haul" snapshot > "$work/after.snapshot"
	diff "$work/before.snapshot" "$work/after.snapshot"
	expect_pass "$?" "after down, the namespaces, links and queues are as before up"

	sudo -n ip netns add lh_planted
	bash "$long_haul" up check_asymmetric 2> "$work/refusal.txt"
	status=$?
	cat "$work/refusal.txt"
	if [ "$status" -ne 0 ] && grep -q 'namespace lh_planted' "$work/refusal.txt"; then status=1; else status=0; fi
	sudo -n ip netns delete lh_planted
	expect_fail "$status" "control, up with a leftover namespace of its own prefix"

	bash "$long_haul" up check_asymmetric > /dev/null
	sudo -n ip netns add planted_by_long_haul_check
	bash "$long_haul" down > /dev/null
	bash "$long_haul" snapshot > "$work/planted.snapshot"
	diff "$work/before.snapshot" "$work/planted.snapshot"
	status=$?
	sudo -n ip netns delete planted_by_long_haul_check
	expect_fail "$((status == 0 ? 0 : 1))" "control, a namespace planted during the run is in the comparison"
	bash "$long_haul" snapshot > "$work/after.snapshot"
	diff "$work/before.snapshot" "$work/after.snapshot"
	expect_pass "$?" "with the planted namespace removed, the comparison is empty again"

	live_units_active
	expect_pass "$?" "the live units are active and their ports answer, after"
}

routes() {
	local engines="${1:-netem departure}" engine profile placement
	for engine in $engines; do
		for profile in new_york_tokyo.typical new_york_tokyo.bad london_sydney.typical london_sydney.bad; do
			for placement in near midway far; do
				measure_and_judge "${profile}_${placement}_$engine" "$profile" "$placement" "$engine" 50 ""
				expect_pass "$?" "$engine: $profile $placement"
			done
		done
	done
}

case "${1:-}" in
controls) controls ;;
routes) routes "${2:-}" ;;
one)
	measure_and_judge "one" "$2" "${3:-}" "${4:-netem}" "${5:-50}" ""
	expect_pass "$?" "$4: $2 ${3:-}"
	;;
*)
	sed -n '2,/^set -uo/p' "${BASH_SOURCE[0]}" | sed '$d; s/^# \{0,1\}//'
	exit 2
	;;
esac
echo
printf '%s\n' "${results[@]}"
echo "runs repeated because the machine itself was late: $late_runs"
[ "$failures" -eq 0 ] || { echo "long haul check: $failures wrong"; exit 1; }
echo "long haul check: all as expected"

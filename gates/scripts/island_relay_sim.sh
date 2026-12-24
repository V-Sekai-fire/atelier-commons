#!/usr/bin/env bash
# island_relay_sim.sh [pass] [controls] [misses] -- the island authority's relay under the simulator, fault injection on.
#
# pass      Thirteen situations, each on a seed of its own, each run twice. A run passes when the tester counts it passed, with
#           the workload's PASS line and no Severity 40 event; a situation passes when both runs pass and end
#           on one Unseed. The first eight are the level "a viewer is handed what the oracle says it sees".
# roles     Several instances of the role at once: two zones each with its own holder, a holder that cannot commit
#           and an instance that takes its island, and each holder's process restarted in turn. Three scenarios,
#           each on two seeds, each run twice to one Unseed.
# game      The build: committed under its circle's owner, seen from a tick after its commit, kept by the next holder.
# controls  Each planted control file runs once and must end in the workload's own FAIL line, with its reason.
# misses    Each planted miss of the visibility check runs in each of the eight situations and must be found there.
#
# $ROOT and $WORK are the gate's. $FDBSERVER names another server binary, for a run outside the gates, and $JOBS
# how many simulations run at once (2).
set -euo pipefail
parts="${*:-pass roles game controls misses}"
server="${FDBSERVER:-$ROOT/result-fdbserver/bin/fdbserver}"
tests="$ROOT/fdbserver/workloads"
runs="$WORK/island_relay"
mkdir -p "$runs"
situations="island_relay:1 island_relay_late_joiner:2 island_relay_loss:3 island_relay_burst:4 island_relay_slow_commit:5 island_relay_slow_time:6 island_relay_two_holders:7 island_relay_unknown_result:8"
# Runs that are judged the same way and are not of the level: the same-role situations are a level of their own.
more="island_relay_timed_out:9 island_relay_slow_window:11 island_relay_slow_window_stalled:10 island_relay_database_slower_than_timeout:11 island_relay_settle:17 island_relay_busy:18 island_relay_quiet:19"
same_role="island_relay_two_zones:11 island_relay_contend:12 island_relay_kill_each:13 island_relay_two_zones:14 island_relay_kill_each:15 island_relay_contend:16"
# The game loop's authority half: a build that is committed and then seen.
game="island_relay_build:21 island_relay_build:22 island_relay_party:23 island_relay_party:24 island_relay_overlay:25 island_relay_overlay:26"
misses="viewer_left_out tick_twice stale_after_newer unheld_cube tick_zero"
fail=0

# One simulation in a directory of its own: <name> <test file> <seed>. Its exit status is kept in the directory.
run_one() {
	mkdir -p "$runs/$1"
	status=0
	(cd "$runs/$1" && timeout "${RUN_SECONDS:-3000}" "$server" -r simulation -f "$2" -s "$3" -b on > out.log 2>&1) || status=$?
	echo "$status" > "$runs/$1/status"
	grep -o 'Unseed[^0-9]*[0-9]*' "$runs/$1/out.log" | tail -1 > "$runs/$1/unseed" || true
	rm -rf "$runs/$1/simfdb"
}
export -f run_one
export runs server

list="$runs/list"
: > "$list"
case " $parts " in *" pass "*)
	for entry in $situations $more; do
		for run in a b; do
			echo "${entry%%:*}-$run $tests/${entry%%:*}.toml ${entry##*:}" >> "$list"
		done
	done ;;
esac
case " $parts " in *" game "*)
	for entry in $game; do
		for run in a b; do
			echo "${entry%%:*}-${entry##*:}-$run $tests/${entry%%:*}.toml ${entry##*:}" >> "$list"
		done
	done ;;
esac
case " $parts " in *" roles "*)
	for entry in $same_role; do
		for run in a b; do
			echo "${entry%%:*}-${entry##*:}-$run $tests/${entry%%:*}.toml ${entry##*:}" >> "$list"
		done
	done ;;
esac
case " $parts " in *" controls "*)
	for control in "$tests"/island_relay*_control_*.toml; do
		echo "$(basename "$control" .toml) $control 1" >> "$list"
	done ;;
esac
case " $parts " in *" misses "*)
	for entry in $situations; do
		for miss in $misses; do
			planted="$runs/${entry%%:*}_miss_$miss.toml"
			{ cat "$tests/${entry%%:*}.toml"; echo "    plant_miss = '$miss'"; } > "$planted"
			echo "${entry%%:*}_miss_$miss $planted ${entry##*:}" >> "$list"
		done
	done ;;
esac
xargs -P "${JOBS:-2}" -L 1 bash -c 'run_one "$0" "$1" "$2"' < "$list"

# <name>: the workload's PASS line, the tester's count of one test passed and none failed, and no Severity 40.
# The server exits 0 on a failed test too, so its status alone says nothing.
passed() {
	[ "$(cat "$runs/$1/status")" = 0 ] && grep -qE '^island_relay [a-z_]+: PASS' "$runs/$1/out.log" &&
		grep -qF '1 tests passed; 0 tests failed.' "$runs/$1/out.log" &&
		! grep -lq 'Severity="40"' "$runs/$1"/trace*.xml 2>/dev/null
}
# <name> <reason>: the workload's own FAIL line with that reason, the tester's count of one test failed, and no crash
failed_by() {
	grep -qE "^island_relay [a-z_]+: FAIL: .*$2" "$runs/$1/out.log" &&
		grep -qF '0 tests passed; 1 tests failed.' "$runs/$1/out.log" &&
		! grep -lq 'Severity="40"' "$runs/$1"/trace*.xml 2>/dev/null
}

case " $parts " in *" pass "*)
	level=0
	for entry in $situations $more; do
		name="${entry%%:*}"
		good=1
		for run in a b; do
			if ! passed "$name-$run"; then
				echo "FAIL: $name seed ${entry##*:} run $run"
				grep -E '^island_relay ' "$runs/$name-$run/out.log" | cut -c1-240 || true
				tail -3 "$runs/$name-$run/out.log" | cut -c1-240
				good=0
			fi
		done
		if [ -s "$runs/$name-a/unseed" ] && cmp -s "$runs/$name-a/unseed" "$runs/$name-b/unseed"; then
			echo "$name seed ${entry##*:}: $(cat "$runs/$name-a/unseed") on both runs"
		else
			echo "FAIL: $name seed ${entry##*:}: Unseed missing or different between the two runs"
			good=0
		fi
		grep -E '^island_relay [a-z_]+: (vis|PASS|shown|measure|lane|bound|answers|stall|sessions|waits)' "$runs/$name-a/out.log" | cut -c1-240 || true
		case " $more " in
		*" $entry "*) ;;
		*) [ "$good" = 1 ] && level=$((level + 1)) ;;
		esac
		[ "$good" = 1 ] || fail=1
	done
	echo "LEVEL a viewer is handed what the oracle says it sees: $level of 8 situations"
	[ "$level" = 8 ] || fail=1 ;;
esac

# A level of scenarios on seeds of their own, each run twice: <the level's name> <the runs, as name:seed>.
judge_level() {
	local level=0 count=0 entry name good run
	for entry in $2; do
		name="${entry%%:*}-${entry##*:}"
		good=1
		count=$((count + 1))
		for run in a b; do
			if ! passed "$name-$run"; then
				echo "FAIL: ${entry%%:*} seed ${entry##*:} run $run"
				grep -E '^island_relay ' "$runs/$name-$run/out.log" | cut -c1-240 || true
				tail -3 "$runs/$name-$run/out.log" | cut -c1-240
				good=0
			fi
		done
		if [ -s "$runs/$name-a/unseed" ] && cmp -s "$runs/$name-a/unseed" "$runs/$name-b/unseed"; then
			echo "${entry%%:*} seed ${entry##*:}: $(cat "$runs/$name-a/unseed") on both runs"
		else
			echo "FAIL: ${entry%%:*} seed ${entry##*:}: Unseed missing or different between the two runs"
			good=0
		fi
		grep -E '^island_relay [a-z_]+: (vis|PASS|kill_each|party|measure|lane|bound|likes|overlay|sessions)' "$runs/$name-a/out.log" | cut -c1-260 || true
		level=$((level + good))
		[ "$good" = 1 ] || fail=1
	done
	echo "LEVEL $1: $level of $count runs"
}
case " $parts " in *" roles "*)
	judge_level "several instances of the role, each island judged by its own oracle" "$same_role" ;;
esac
case " $parts " in *" game "*)
	judge_level "the game loop's authority half" "$game" ;;
esac

reason_of() {
	case "$1" in
	*relay_off) echo "B was not sent A's poses" ;;
	*recruitment_off) echo "B was sent nothing by an instance that took the island after the restart" ;;
	*unheld_position) echo "B was not sent A's poses" ;;
	*span_held_past_bound) echo "kept back after the tick had reached" ;;
	*refusal_not_written) echo "answered as not done landed afterwards" ;;
	*conflict_unsettled) echo "answered as not done landed afterwards" ;;
	*identity_not_scoped) echo "answered as committed that the rows do not have" ;;
	*written_player_accepted) echo "not its session" ;;
	*wrong_zone_served) echo "asked for another zone was welcomed and served" ;;
	*quiet_late) echo "less than its margin left" ;;
	*release_without_pose) echo "no committed pose where it was shown" ;;
	*replies_unidentified) echo "acknowledged before it was committed" ;;
	*free_release_refused) echo "nobody holds was refused" ;;
	*holder_unchecked) echo "the visibility check|was relayed|does not own" ;;
	*grant_check_skipped) echo "granted nothing|has a holder" ;;
	*lease_read_removed) echo "late commit changed rows|after another had taken its island" ;;
	*sequence_check_removed) echo "applied twice" ;;
	*timeout_is_failure) echo "applied twice" ;;
	*relay_without_lease) echo "no longer held the island|after another had taken its island|less than its margin left" ;;
	*build_before_commit) echo "before its commit|never acknowledged" ;;
	*like_counted_twice) echo "a Like was counted twice" ;;
	*overlay_control_grant_unchecked) echo "entered an overlay it does not hold" ;;
	*like_before_commit) echo "a Like was acknowledged before it was committed" ;;
	*circle_owner_unchecked) echo "does not own the circle" ;;
	*work_circle_unchecked) echo "under one circle was committed under another" ;;
	*party_off_schedule) echo "where the seeded schedule does not put it" ;;
	*party_restarts) echo "the count restarted|went back|announced at two points" ;;
	*) echo "no reason is listed for this control" ;;
	esac
}
case " $parts " in *" controls "*)
	for control in "$tests"/island_relay*_control_*.toml; do
		name="$(basename "$control" .toml)"
		if failed_by "$name" "($(reason_of "$name"))"; then
			echo "control $name failed as it must: $(grep -E '^island_relay [a-z_]+: FAIL' "$runs/$name/out.log" | head -1 | cut -c1-200)"
		else
			echo "FAIL: planted control $name did not fail by the workload's verdict (exit $(cat "$runs/$name/status"))"
			grep -E '^island_relay ' "$runs/$name/out.log" | cut -c1-240 || true
			tail -3 "$runs/$name/out.log" | cut -c1-240
			fail=1
		fi
	done ;;
esac

case " $parts " in *" misses "*)
	for miss in $misses; do
		caught=0
		for entry in $situations; do
			name="${entry%%:*}_miss_$miss"
			if failed_by "$name" "the visibility check found the planted miss"; then
				caught=$((caught + 1))
			else
				echo "FAIL: the planted miss $miss was not found in ${entry%%:*} (exit $(cat "$runs/$name/status"))"
				grep -E '^island_relay ' "$runs/$name/out.log" | cut -c1-240 || true
				tail -2 "$runs/$name/out.log" | cut -c1-240
				fail=1
			fi
		done
		echo "MISS $miss: found in $caught of 8 situations"
	done ;;
esac
exit "$fail"

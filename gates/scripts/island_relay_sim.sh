#!/usr/bin/env bash
# island_relay_sim.sh [pass] [roles] [game] [boundary] [kills] [controls] [misses] [across] [people] -- the island authority's relay under the simulator, fault injection on.
#
# pass      Eighteen situations, each on a seed of its own, each run twice. A run passes when the tester counts it passed, with
#           the workload's PASS line and no Severity 40 event; a situation passes when both runs pass and end
#           on one Unseed. The first eight are the level "a viewer is handed what the oracle says it sees".
# roles     Several instances of the role at once: two zones each with its own holder, a holder that cannot commit
#           and an instance that takes its island, and each holder's process restarted in turn. Three scenarios,
#           each on two seeds, each run twice to one Unseed.
# game      The build: committed under its circle's owner, seen from a tick after its commit, kept by the next holder.
# controls  Each planted control file runs once and must end in the workload's own FAIL line, with its reason.
# misses    Each planted miss of the visibility check runs in each of the eight situations and must be found there.
# boundary  Two islands whose participants stand near each other: twelve situations, each on a seed of its own, each run
#           twice to one Unseed. What a viewer is handed of the other island equals the oracle's answer at the tick
#           that state is of, and the state is no older than it may be.
# across    Each planted miss across islands runs in each situation where it can show, and must be found there.
# kills     The simulator's own kills are let in: the same-role scenarios and four boundary situations.
# people    People on the tick: in one island, and in two whose holders differ, where everybody is shown to everybody
#           however far they are and one goes over the border. Each twice to one Unseed, and each planted control once.
#
# A planted run says how often its defect changed what the role did, counted where the defect acts. It has three
# outcomes. Caught: it failed for its reason, and the defect took effect. NOT caught although it took effect: that fails.
# No effect: by the count and never by the run's verdict alone, the run says nothing, and the next seed of a list that is
# fixed below is run. When no seed of the list gives the defect an effect, that fails too.
#
# $ROOT and $WORK are the gate's. $FDBSERVER names another server binary, for a run outside the gates, and $JOBS
# how many simulations run at once (2). A run that ended before with the same program, test file, seed and flags is
# taken from the store and marked as reused: simulation_store.sh has the rules, and what $SIMULATION_STORE says.
set -euo pipefail
parts="${*:-pass roles game boundary kills controls misses across people}"
server="${FDBSERVER:-$ROOT/result-fdbserver/bin/fdbserver}"
tests="$ROOT/fdbserver/workloads"
runs="$WORK/island_relay"
mkdir -p "$runs"
. "$ROOT/gates/scripts/simulation_store.sh"
store_open "$ROOT/gates/scripts/island_relay_sim.sh" "$ROOT/gates/scripts/simulation_store.sh"
situations="island_relay:1 island_relay_late_joiner:2 island_relay_loss:3 island_relay_burst:4 island_relay_slow_commit:5 island_relay_slow_time:6 island_relay_two_holders:7 island_relay_unknown_result:8"
# Runs that are judged the same way and are not of the level: the same-role situations are a level of their own.
more="island_relay_pushes_reordered:3 island_relay_queue_flooded:3 island_relay_timed_out:9 island_relay_slow_window:11 island_relay_slow_window_stalled:10 island_relay_database_slower_than_timeout:11 island_relay_settle:17 island_relay_busy:18 island_relay_quiet:19 island_relay_comes_back:20 island_relay_late_timer:27 island_relay_late_restore:28 island_relay_long_restore:29 island_relay_many_builds:30 island_relay_strays:57 island_relay_commit_fails:58 island_relay_boundary_contend_slow_database:36"
same_role="island_relay_two_zones:11 island_relay_contend:12 island_relay_kill_each:13 island_relay_two_zones:14 island_relay_kill_each:15 island_relay_contend:16"
# The game loop's authority half: a build that is committed and then seen.
game="island_relay_build:21 island_relay_build:22 island_relay_party:23 island_relay_party:24 island_relay_overlay:25 island_relay_overlay:26"
misses="viewer_left_out tick_twice stale_after_newer resting_cube tick_zero nowhere_sees"
b=island_relay_boundary
boundary="${b}_inside:31 ${b}_near:32 ${b}_peer_approaches:33 ${b}_peer_leaves:34 ${b}_viewer_crosses:35 ${b}_contend:40 ${b}_peer_killed:37 ${b}_viewer_killed:38 ${b}_feed_lost:39 ${b}_ring_two:47 ${b}_jump:48 ${b}_jump_lost:49"
people="island_players:1 island_players_border:61 island_players_border:62"
kills="island_relay_two_zones_kills:41 island_relay_contend_kills:42 island_relay_kill_each_kills:43 ${b}_near_kills:44 ${b}_peer_approaches_kills:45 ${b}_peer_killed_kills:46"
# What is run is what is judged: a loop that takes one of these names for its own ends the gate.
readonly situations more same_role game boundary kills people
# Each miss, and the situations where it can show: a peer that is never near can't be left out, one that is always
# near can't be kept too long, and only one that goes out is ever in the band between 50 m and 52 m.
near="near peer_approaches peer_leaves viewer_crosses contend peer_killed viewer_killed feed_lost"
across_misses() {
	case "$1" in
	across_left_out | across_twice | across_two_ticks_late | across_own_tick | across_from_rows | nowhere_sees_across) echo "$near" ;;
	across_beyond_kept) echo "peer_approaches peer_leaves viewer_crosses feed_lost" ;;
	across_band_dropped) echo "peer_leaves" ;;
	across_feed_late) echo "peer_approaches peer_leaves viewer_crosses feed_lost" ;;
	across_arrival_order | across_held_on) echo "feed_lost" ;;
	esac
}
every_across_miss="across_left_out across_beyond_kept across_band_dropped across_twice across_two_ticks_late across_own_tick across_from_rows across_feed_late across_arrival_order across_held_on nowhere_sees_across"
# The seeds a planted run is tried on: its own, and then each of these more.
seeds_more="100 200 300 400"
fail=0

# One simulation in a directory of its own: <name> <test file> <seed>. Its exit status is kept in the directory.
run_one() {
	mkdir -p "$runs/$1"
	status=0
	(cd "$runs/$1" && timeout "${RUN_SECONDS:-3000}" "$server" -r simulation -f "$2" -s "$3" -b on > out.log 2>&1) || status=$?
	echo "$status" > "$runs/$1/status"
	grep -o 'Unseed[^0-9]*[0-9]*' "$runs/$1/out.log" | tail -1 > "$runs/$1/unseed" || true
	{ cat "$runs/$1"/trace*.xml 2>/dev/null || true; } | { grep -c 'Severity="40"' || true; } > "$runs/$1/severity_40"
	rm -rf "$runs/$1/simfdb"
}
export -f run_one
export runs server

list="$runs/list"
: > "$list"
case " $parts " in *" pass "*)
	for entry in $situations $more; do
		for run in a b; do
			echo "${entry%%:*}-$run '$tests/${entry%%:*}.toml' ${entry##*:}" >> "$list"
		done
	done ;;
esac
case " $parts " in *" game "*)
	for entry in $game; do
		for run in a b; do
			echo "${entry%%:*}-${entry##*:}-$run '$tests/${entry%%:*}.toml' ${entry##*:}" >> "$list"
		done
	done ;;
esac
case " $parts " in *" roles "*)
	for entry in $same_role; do
		for run in a b; do
			echo "${entry%%:*}-${entry##*:}-$run '$tests/${entry%%:*}.toml' ${entry##*:}" >> "$list"
		done
	done ;;
esac
case " $parts " in *" boundary "*)
	for entry in $boundary; do
		for run in a b; do
			echo "${entry%%:*}-${entry##*:}-$run '$tests/${entry%%:*}.toml' ${entry##*:}" >> "$list"
		done
	done ;;
esac
case " $parts " in *" boundary "*)
	echo "arrival_order-39 '$tests/${b}_feed_lost_control_arrival_order.toml' 39" >> "$list" ;;
esac
case " $parts " in *" kills "*)
	for entry in $kills; do
		for run in a b; do
			echo "${entry%%:*}-${entry##*:}-$run '$tests/${entry%%:*}.toml' ${entry##*:}" >> "$list"
		done
	done ;;
esac
case " $parts " in *" people "*)
	for entry in $people; do
		for run in a b; do
			echo "${entry%%:*}-${entry##*:}-$run '$tests/${entry%%:*}.toml' ${entry##*:}" >> "$list"
		done
	done
	for control in "$tests"/island_players*_control_*.toml; do
		echo "$(basename "$control" .toml) '$control' 1" >> "$list"
	done ;;
esac
case " $parts " in *" across "*)
	for miss in $every_across_miss; do
		for situation in $(across_misses "$miss"); do
			for entry in $boundary; do
				[ "${entry%%:*}" = "${b}_$situation" ] || continue
				planted="$runs/${entry%%:*}_miss_$miss.toml"
				{ cat "$tests/${entry%%:*}.toml"; echo "    plant_miss = '$miss'"; } > "$planted"
				# The peer passes the band once, in 0.4 s. So for this miss it stops in the band, at 51 m, where it stays
				# seen; and the same run without the defect must pass.
				if [ "$miss" = across_band_dropped ]; then
					sed -i "s/walk_to_metres = 100.0/walk_to_metres = 51.0/; s/wants_across = 'leaves'/wants_across = 'sees'/" "$planted"
					grep -v plant_miss "$planted" > "$runs/band_twin.toml"
					echo "band_twin '$runs/band_twin.toml' ${entry##*:}" >> "$list"
				fi
				echo "${entry%%:*}_miss_$miss '$planted' ${entry##*:}" >> "$list"
			done
		done
	done ;;
esac
case " $parts " in *" controls "*)
	for control in "$tests"/island_relay*_control_*.toml; do
		echo "$(basename "$control" .toml) '$control' 1" >> "$list"
	done ;;
esac
case " $parts " in *" misses "*)
	for entry in $situations; do
		for miss in $misses; do
			planted="$runs/${entry%%:*}_miss_$miss.toml"
			{ cat "$tests/${entry%%:*}.toml"; echo "    plant_miss = '$miss'"; } > "$planted"
			echo "${entry%%:*}_miss_$miss '$planted' ${entry##*:}" >> "$list"
		done
	done ;;
esac
simulate() {
	store_plan "$1"
	if [ -s "$runs/to_run" ]; then
		xargs -P "${JOBS:-2}" -L 1 bash -c 'run_one "$0" "$1" "$2"' < "$runs/to_run"
	fi
	store_close || fail=1
}
simulate "$list"

# <run>: whether every defect the run plants changed what the role did, by the run's own count
took_effect() {
	grep -q ': effect: the planted ' "$runs/$1/out.log" &&
		! grep -q ': effect: the planted .* changed what the role did 0 times' "$runs/$1/out.log"
}
# <run>: whether it ended well and its count says that a defect it plants never acted
no_effect() {
	[ "$(cat "$runs/$1/status")" = 0 ] && grep -qF '1 tests passed; 0 tests failed.' "$runs/$1/out.log" &&
		grep -q ': effect: the planted .* changed what the role did 0 times' "$runs/$1/out.log"
}
# The planted runs whose defect had no effect, on the next seed of the list. $runs/last has the run each name ends on.
: > "$runs/last"
cp "$list" "$runs/round"
for further in $seeds_more; do
	: > "$runs/next_round"
	while IFS=$'\t' read -r name file seed; do
		if no_effect "$name"; then
			next="$(($(awk -F "'" -v name="${name%%@*} " '$1 == name { print $3 }' "$list") + further))"
			echo "no effect: ${name%%@*} on seed $seed, so it is run on seed $next"
			echo "${name%%@*}@$next $file $next" >> "$runs/next_round"
			echo "${name%%@*} ${name%%@*}@$next" >> "$runs/last"
		fi
	done < <(quoted_lines "$runs/round")
	[ -s "$runs/next_round" ] || break
	STORE_DRAWS=no simulate "$runs/next_round"
	cp "$runs/next_round" "$runs/round"
done
last_run() {
	local last
	last="$(sed -n "s/^$1 //p" "$runs/last" | tail -1)"
	echo "${last:-$1}"
}

# <name>: the workload's PASS line, the tester's count of one test passed and none failed, and no Severity 40.
# The server exits 0 on a failed test too, so its status alone says nothing.
passed() {
	[ "$(cat "$runs/$1/status")" = 0 ] && grep -qE '^island_(relay [a-z_]+|players): PASS' "$runs/$1/out.log" &&
		grep -qF '1 tests passed; 0 tests failed.' "$runs/$1/out.log" &&
		[ "$(cat "$runs/$1/severity_40")" = 0 ]
}
# <name> <reason>: the workload's own FAIL line with that reason, the tester's count of one test failed, and no crash
failed_by() {
	grep -qE "^island_(relay [a-z_]+|players): FAIL: .*$2" "$runs/$1/out.log" &&
		grep -qF '0 tests passed; 1 tests failed.' "$runs/$1/out.log" &&
		[ "$(cat "$runs/$1/severity_40")" = 0 ]
}

# <name> <reason>: the outcome of a planted run, on the last seed it was tried on. Fails unless it was caught.
judge_planted() {
	local run
	run="$(last_run "$1")"
	if failed_by "$run" "$2" && took_effect "$run"; then
		return 0
	fi
	if no_effect "$run"; then
		echo "FAIL: $1: the defect had no effect on any seed of its list, the last $run"
	elif failed_by "$run" "$2"; then
		echo "FAIL: $1: it failed, and its defect had no effect ($run): something else made it fail"
	elif took_effect "$run"; then
		echo "FAIL: $1: NOT caught although it took effect ($run)"
	else
		echo "FAIL: $1: it neither was caught nor says what its defect did ($run, exit $(cat "$runs/$run/status"))"
	fi
	grep -E '^island_(relay|players)' "$runs/$run/out.log" | cut -c1-240 || true
	tail -2 "$runs/$run/out.log" | cut -c1-240
	fail=1
	return 1
}

case " $parts " in *" pass "*)
	level=0
	for entry in $situations $more; do
		name="${entry%%:*}"
		good=1
		for run in a b; do
			if ! passed "$name-$run"; then
				echo "FAIL: $name seed ${entry##*:} run $run"
				grep -E '^island_(relay|players)' "$runs/$name-$run/out.log" | cut -c1-240 || true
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
				grep -E '^island_(relay|players)' "$runs/$name-$run/out.log" | cut -c1-240 || true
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
		grep -E '^island_relay [a-z_]+: (vis|across|feed|behind|ring|jump|waits|PASS|kill_each|party|measure|lane|bound|likes|overlay|sessions)|^island_players: border' "$runs/$name-a/out.log" | cut -c1-430 || true
		level=$((level + good))
		[ "$good" = 1 ] || fail=1
	done
	echo "LEVEL $1: $level of $count runs"
}
case " $parts " in *" roles "*)
	judge_level "several instances of the role, each island judged by its own oracle" "$same_role" ;;
esac
case " $parts " in *" boundary "*)
	judge_level "a viewer is handed what the world's oracle says it sees, across islands" "$boundary"
	# The run's Unseed has what was delivered in it: messages applied in the order they arrive end it on another.
	if ! judge_planted arrival_order-39 "is not what the oracle says it sees" ||
		cmp -s "$runs/arrival_order-39/unseed" "$runs/${b}_feed_lost-39-a/unseed"; then
		echo "FAIL: messages applied in arrival order did not change what was delivered"
		fail=1
	else
		echo "in arrival order: $(cat "$runs/arrival_order-39/unseed"), and in the fixed order $(cat "$runs/${b}_feed_lost-39-a/unseed")"
	fi ;;
esac
case " $parts " in *" kills "*)
	judge_level "the same with the simulator's own kills" "$kills" ;;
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
	*comes_back_control_by_address) echo "taken for the one before it at its address" ;;
	*wrong_zone_served) echo "asked for another zone was welcomed and served" ;;
	island_players_border_control_*) echo "not every viewer was told of everybody|not everybody was shown to everybody|the cube of a holder that died was gone" ;;
	island_players_control_avatar_beyond_halo) echo "not handed exactly the people in its halo 0" ;;
	island_players_control_part_without_sub_index) echo "was not sent every part" ;;
	island_players_control_places_not_restored) echo "did not come back where they stood" ;;
	island_players_control_stale_move_taken) echo "MOVE older than 8 ticks" ;;
	island_players_control_written_player_accepted) echo "not of their own connection|part came that|velocity is not their MOVE" ;;
	*control_lease_in_ticks) echo "no longer held the island|after another had taken its island|less than its margin left" ;;
	*long_restore_control_unrenewed) echo "taken from an instance that was reading it back|sent nothing by an instance that took the island|B was not sent A's poses" ;;
	*many_builds_control_first_page) echo "fewer cubes than its rows have" ;;
	*strays_control_read) echo "has no rows had them read|B was not sent A's poses|sent nothing by an instance" ;;
	*commit_fails_control_unheard) echo "went on after a commit of its had failed for good" ;;
	*quiet_late) echo "less than its margin left" ;;
	*release_without_pose) echo "no committed pose where it was shown" ;;
	*replies_unidentified) echo "acknowledged before it was committed" ;;
	*free_release_refused) echo "nobody holds was refused" ;;
	*arrival_order) echo "what a viewer was handed of another island is not what the oracle says it sees" ;;
	*jump_control_untold) echo "jumped near a viewer was not handed to it in time" ;;
	*ring_two_control_* | *control_ring_forgotten) echo "were not read at the pace of the ring it stands in" ;;
	*deposed_accepted) echo "of an instance that had lost its island" ;;
	*deposed_sends) echo "no longer held the island|after another had taken its island|less than its margin left" ;;
	*byes_unbounded) echo "more actions waited at once than the queue may hold" ;;
	*action_age_unbounded) echo "began after it had waited longer than an action may" ;;
	*push_order_unchecked) echo "poses out of the order A pushed them" ;;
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
		if judge_planted "$name" "($(reason_of "$name"))"; then
			run="$(last_run "$name")"
			echo "control $name failed as it must: $(grep -E '^island_relay [a-z_]+: FAIL' "$runs/$run/out.log" | head -1 | cut -c1-200)"
			sed -n 's/^.*: effect: /	/p' "$runs/$run/out.log"
		fi
	done ;;
esac

case " $parts " in *" misses "*)
	for miss in $misses; do
		caught=0
		for entry in $situations; do
			name="${entry%%:*}_miss_$miss"
			if judge_planted "$name" "the visibility check found the planted miss"; then
				caught=$((caught + 1))
			fi
		done
		echo "MISS $miss: found in $caught of 8 situations"
	done ;;
esac
case " $parts " in *" people "*)
	judge_level "everybody is shown to everybody" "$people"
	for control in "$tests"/island_players*_control_*.toml; do
		name="$(basename "$control" .toml)"
		if judge_planted "$name" "($(reason_of "$name"))"; then
			echo "control $name failed as it must: $(grep -E '^island_players: FAIL' "$runs/$(last_run "$name")/out.log" | head -1 | cut -c1-200)"
		fi
	done ;;
esac
case " $parts " in *" across "*)
	for miss in $every_across_miss; do
		caught=0
		count=0
		for situation in $(across_misses "$miss"); do
			name="${b}_${situation}_miss_$miss"
			count=$((count + 1))
			if judge_planted "$name" "the visibility check found the planted miss"; then
				caught=$((caught + 1))
			fi
		done
		echo "MISS $miss: found in $caught of the $count situations where it can show"
	done
	if passed band_twin && ! grep -q ' 0 in the band' "$runs/band_twin/out.log"; then
		echo "the peer stops in the band and no defect is planted: it passes, with $(grep -oE '[0-9]+ in the band' "$runs/band_twin/out.log")"
	else
		echo "FAIL: the peer stops in the band, no defect is planted, and the run did not pass in the band"
		grep -E '^island_(relay|players)' "$runs/band_twin/out.log" | cut -c1-240 || true
		fail=1
	fi ;;
esac
exit "$fail"

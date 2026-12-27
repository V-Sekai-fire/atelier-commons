#!/usr/bin/env bash
# island_physics_sim.sh -- the island authority's physics under the simulator, fault injection on.
#
# Three situations, each on two seeds, each run twice: both runs must pass and end on one Unseed. Then six planted
# defects, each of which must take effect and fail the run by the workload's own reason. $GUEST is the physics guest,
# $ROOT and $WORK are the gate's, $FDBSERVER names another server binary, and $JOBS how many simulations run at once.
set -euo pipefail
server="${FDBSERVER:-$ROOT/result-fdbserver/bin/fdbserver}"
guest="$(realpath "$GUEST")"
tests="$ROOT/fdbserver/workloads"
runs="$WORK/island_physics"
mkdir -p "$runs"
fail=0

run_one() {
	mkdir -p "$runs/$1"
	ln -sf "$guest" "$runs/$1/cube.elf"
	status=0
	(cd "$runs/$1" && timeout "${RUN_SECONDS:-3000}" "$server" -r simulation -f "$tests/$2.toml" -s "$3" -b on > out.log 2>&1) || status=$?
	echo "$status" > "$runs/$1/status"
	grep -o 'Unseed[^0-9]*[0-9]*' "$runs/$1/out.log" | tail -1 > "$runs/$1/unseed" || true
	{ cat "$runs/$1"/trace*.xml 2>/dev/null || true; } | { grep -c 'Severity="40"' || true; } > "$runs/$1/severity_40"
	rm -rf "$runs/$1/simfdb"
}
export -f run_one
export runs server guest tests

situations="island_physics:51 island_physics:52 island_physics_resting:53 island_physics_resting:54 island_physics_late:55 island_physics_late:56"
controls="input_changed:51:the_world_is_not_the_one_its_commands_make step_left_out:51:the_world_is_not_the_one_its_commands_make wrong_guest:51:no_holder_stepped_the_island resting_stepped:53:moved_an_island_that_nobody_had_touched tick_waits:55:ticks_waited_for_its_world sleeping_unsent:53:newcomer_to_a_sleeping_island"
{
	for entry in $situations; do
		for run in a b; do
			echo "${entry%%:*}-${entry##*:}-$run ${entry%%:*} ${entry##*:}"
		done
	done
	for entry in $controls; do
		IFS=: read -r name seed _ <<< "$entry"
		echo "$name island_physics_control_$name $seed"
	done
} > "$runs/list"
xargs -P "${JOBS:-2}" -L 1 bash -c 'run_one "$@"' _ < "$runs/list"

for entry in $situations; do
	name="${entry%%:*}-${entry##*:}"
	for run in a b; do
		out="$runs/$name-$run"
		if ! grep -qE '^island_physics [a-z]+: PASS' "$out/out.log" ||
			! grep -qF '1 tests passed; 0 tests failed.' "$out/out.log" || [ "$(cat "$out/severity_40")" != 0 ]; then
			echo "FAIL: $name run $run (exit $(cat "$out/status"), $(cat "$out/severity_40") events of severity 40)"
			tail -3 "$out/out.log" | cut -c1-240
			fail=1
		fi
	done
	if [ -s "$runs/$name-a/unseed" ] && cmp -s "$runs/$name-a/unseed" "$runs/$name-b/unseed"; then
		echo "$name: $(cat "$runs/$name-a/unseed") on both runs"
	else
		echo "FAIL: $name: Unseed missing or different between the two runs"
		fail=1
	fi
	{ grep -E '^island_physics ' "$runs/$name-a/out.log" || true; } | cut -c1-240
done
for entry in $controls; do
	IFS=: read -r name _ reason <<< "$entry"
	out="$runs/$name/out.log"
	if grep -qE "^island_physics [a-z]+: FAIL: .*${reason//_/ }" "$out" &&
		grep -qE '^island_physics [a-z]+: effect: .* [1-9][0-9]* times' "$out"; then
		echo "control $name: caught: $(grep -E ': FAIL: ' "$out" | head -1 | cut -c1-200)"
	else
		echo "FAIL: control $name was not caught by its reason, or took no effect"
		{ grep -E '^island_physics ' "$out" || true; } | cut -c1-240
		fail=1
	fi
done
exit "$fail"

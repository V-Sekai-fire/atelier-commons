#!/usr/bin/env bash
# simulation_store_test.sh -- the store of simulation results, against a program that stands in for the server and ends
# at once. $ROOT and $WORK are the gate's.
#
# It asks that every run is simulated on an empty store and, the next time, only the drawn ones; that another program
# or another test file is simulated; that a changed checking script reads the logs again; that a run that timed out,
# was killed or never ended is not kept; and that a wrong stored result is caught, the control of the store itself.
set -euo pipefail
work="$WORK/store_test"
rm -rf "$work"
mkdir -p "$work/tree/gates" "$work/tree/fdbserver/workloads" "$work/tree/contrib"
cp -r "$ROOT/gates/scripts" "$work/tree/gates/"
cp "$ROOT"/fdbserver/workloads/island_relay*.toml "$work/tree/fdbserver/workloads/"
cp -r "$ROOT/contrib/blake3" "$work/tree/contrib/"
sim="$work/tree/gates/scripts/island_relay_sim.sh"
export SIMULATION_STORE="$work/store" FDBSERVER="$work/server" COUNT="$work/count"
cat > "$FDBSERVER" <<'SERVER'
#!/usr/bin/env bash
# called as: -r simulation -f <test file> -s <seed> -b on
echo "$4 $6" >> "$COUNT"
case "${ENDS:-well}" in
late) sleep 5 ;;
killed) kill -9 $$ ;;
halfway) echo "island_relay two_zones: PASS: as far as it got"; exit 0 ;;
esac
if grep -q plant_ "$4"; then
	# The defect acts from seed $ACTS_FROM on, and is caught unless $BLIND is set.
	times=$(($6 >= ${ACTS_FROM:-1} ? 3 : 0))
	echo "island_relay two_zones: effect: the planted defect changed what the role did $times times"
	if [ "$times" = 0 ] || [ -n "${BLIND:-}" ]; then
		echo "island_relay two_zones: PASS: seed $6"
		echo "1 tests passed; 0 tests failed."
	else
		echo "island_relay two_zones: FAIL: planted, granted nothing, seed $6"
		echo "0 tests passed; 1 tests failed."
	fi
else
	echo "island_relay two_zones: PASS: seed $6"
	echo "1 tests passed; 0 tests failed."
fi
echo "Unseed: $6$6"
SERVER
chmod +x "$FDBSERVER"

# <what> <simulations wanted> <text wanted in the output> [<parts>]: runs the suite's script and counts the simulations.
# The stand-in's planted runs don't fail for the reasons the suite asks, so its exit status says nothing here.
asks() {
	: > "$COUNT"
	ROOT="$work/tree" WORK="$(mktemp -d "$work/run.XXXXXX")" JOBS=8 bash "$sim" ${4:-roles controls} > "$work/out" 2>&1 || true
	local simulated
	simulated="$(wc -l < "$COUNT")"
	if [ "$simulated" != "$2" ] || ! grep -qE "$3" "$work/out"; then
		echo "FAIL: $1: $simulated simulated and not $2, or no \"$3\""
		grep -E 'RESULTS|store|line [0-9]+' "$work/out" | cut -c1-240 || tail -5 "$work/out"
		exit 1
	fi
	echo "ok: $1 ($simulated simulated)"
}
controls="$(ls "$work"/tree/fdbserver/workloads/island_relay*_control_*.toml | wc -l)"
all=$((12 + controls))

ENDS=killed asks "killed runs" "$all" "0 reused"
ENDS=halfway asks "runs that stopped halfway" "$all" "0 reused"
RUN_SECONDS=1 ENDS=late asks "runs that timed out, none of the above kept" 12 "0 reused" roles
asks "an empty store: nothing of those was kept" "$all" "$all simulated, 0 reused"
asks "the same again: one level run and one control are simulated" 2 "2 simulated, $((all - 2)) reused"
[ "$(grep -c "held against .*: the same" "$work/out")" = 2 ]

echo "# another version of the check" >> "$sim"
asks "a changed check reads the logs again" 2 "0 reused, $((all - 2)) read again"
sed -i 's/^# island_relay/# The island_relay/' "$work/tree/fdbserver/workloads/island_relay_contend.toml"
asks "a changed test file is simulated" 6 "$((all - 6)) reused"
cp "$FDBSERVER" "$work/server_before"
echo "# another program" >> "$FDBSERVER"
asks "another program is simulated" "$all" "$all simulated, 0 reused"
cp "$work/server_before" "$FDBSERVER"

# Wrong results on purpose. All of one kind are made wrong, so whichever run is drawn meets one.
sed -i 's/PASS: seed/PASS: another seed/; s/FAIL: planted/FAIL: another/' "$SIMULATION_STORE"/runs/*/out.log
asks "a wrong log in the store" 2 "FAIL: the store has another result for" "roles controls"
[ "$(grep -c "FAIL: the store has another result for" "$work/out")" = 2 ]
rm -rf "$SIMULATION_STORE"
asks "the store filled anew" 12 "12 simulated" roles
sed -i 's/^unseed .*/unseed Unseed: 1/' "$SIMULATION_STORE"/values/*
asks "a wrong value in the store" 1 "FAIL: the store's value of" roles
if ROOT="$work/tree" WORK="$(mktemp -d "$work/run.XXXXXX")" bash "$sim" roles > /dev/null 2>&1; then
	echo "FAIL: the suite passed on a store with wrong values"
	exit 1
fi
# A planted run's outcomes, by one control whose reason the stand-in gives.
control=island_relay_control_grant_check_skipped
SIMULATION_STORE=off asks "a defect that acts and is caught" "$controls" "control $control failed as it must" controls
SIMULATION_STORE=off BLIND=1 asks "one that acts and is not caught" "$controls" "FAIL: $control: NOT caught although it took effect" controls
SIMULATION_STORE=off ACTS_FROM=150 asks "one that acts on the third seed" "$((3 * controls))" "control $control failed as it must" controls
SIMULATION_STORE=off ACTS_FROM=9000 asks "one that never acts" "$((5 * controls))" "FAIL: $control: the defect had no effect on any seed" controls
if grep -q "control $control failed as it must" "$work/out"; then
	echo "FAIL: a defect that never acted was taken as caught"
	exit 1
fi
SIMULATION_STORE=off asks "no store" 12 "LEVEL several instances of the role.*: 6 of 6 runs" roles
echo "PASS simulation_store_test"

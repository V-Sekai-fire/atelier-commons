#!/usr/bin/env bash
# spatial_fabric_sim.sh <suite> -- one suite of the spatial fabric gate workload under the simulator.
#
# The suite's own test file runs on seeds 1 and 2, twice each, every run in a directory of its own with the
# guest ELF, the stock fabric and the model's gold files beside it. A run fails if the server exits non-zero, does not print the
# gate's PASS line, or logs a Severity 40 event; a seed fails if its two runs do not end on the same Unseed.
#
# Then each of the suite's planted control files runs once. A control must end in the gate's own FAIL
# line and a non-zero exit: a control that passes means the suite cannot see the defect, and a control that
# dies some other way proves nothing. Nor does one that could not read the guest its test file names.
#
# $ROOT and $WORK are the gate's. $FDBSERVER names another server binary, for a run outside the gates.
set -euo pipefail
suite="$1"
server="${FDBSERVER:-$ROOT/result-fdbserver/bin/fdbserver}"
share="${SPATIAL_FABRIC_SHARE:-$ROOT/result-spatial-fabric/share/spatial_fabric}"
tests="$ROOT/fdbserver/workloads"
fail=0

run_one() { # <test file> <seed> <directory>
	mkdir -p "$3"
	cp "$share"/guest/*.elf "$share/stock/artemis.msf.json" "$share/corpus/rules_gold.txt" \
		"$share/corpus/procedures_gold.txt" "$3/"
	(cd "$3" && "$server" -r simulation -f "$1" -s "$2" -b on > out.log 2>&1)
}

test_file="$tests/spatial_fabric_$suite.toml"
for seed in 1 2; do
	for run in a b; do
		directory="$WORK/sim/$suite-$seed-$run"
		if ! run_one "$test_file" "$seed" "$directory"; then
			echo "FAIL: $suite seed $seed run $run exited non-zero"
			grep -E '^FAIL|^CONTROL|^spatial_fabric_gate [a-z_ ]+:|^        (got|expected|stock scene|web_transport)' "$directory/out.log" | head -40 | cut -c1-300 || true
			tail -5 "$directory/out.log"
			fail=1
		fi
		if ! grep -qF 'SPATIAL_FABRIC_GATE_PASS' "$directory/out.log"; then
			echo "FAIL: $suite seed $seed run $run did not print the gate's PASS line"
			fail=1
		fi
		if grep -lq 'Severity="40"' "$directory"/trace*.xml 2>/dev/null; then
			echo "FAIL: $suite seed $seed run $run logged Severity 40"
			fail=1
		fi
		grep -o 'Unseed[^0-9]*[0-9]*' "$directory/out.log" | tail -1 > "$directory/unseed" || true
	done
	grep -E '^spatial_fabric_gate [a-z_ ]+:|^        (stock scene|web_transport)' "$WORK/sim/$suite-$seed-a/out.log" || true
	if [ -s "$WORK/sim/$suite-$seed-a/unseed" ] && cmp -s "$WORK/sim/$suite-$seed-a/unseed" "$WORK/sim/$suite-$seed-b/unseed"; then
		echo "$suite seed $seed: $(cat "$WORK/sim/$suite-$seed-a/unseed") on both runs"
	else
		echo "FAIL: $suite seed $seed: Unseed missing or different between the two runs"
		fail=1
	fi
done

controls=0
for control in "$tests/spatial_fabric_${suite}_control_"*.toml; do
	[ -e "$control" ] || continue
	controls=$((controls + 1))
	name="$(basename "$control" .toml)"
	directory="$WORK/sim/$name"
	status=0
	run_one "$control" 1 "$directory" || status=$?
	if [ "$status" = 0 ]; then
		echo "FAIL: planted control $name passed"
		fail=1
	elif grep -qF 'FAIL    the guest ELF is readable' "$directory/out.log"; then
		echo "FAIL: planted control $name could not read its guest"
		fail=1
	elif ! grep -qF 'SPATIAL_FABRIC_GATE_FAIL' "$directory/out.log"; then
		echo "FAIL: planted control $name failed, but not by the gate's verdict"
		tail -5 "$directory/out.log"
		fail=1
	else
		echo "control $name: failed as it must, on:"
		grep -E '^FAIL|^CONTROL' "$directory/out.log" | head -4 | cut -c1-160
	fi
done
if [ "$controls" = 0 ]; then
	echo "FAIL: $suite has no planted control"
	fail=1
fi
exit $fail

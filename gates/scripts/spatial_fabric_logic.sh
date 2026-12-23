#!/usr/bin/env bash
# spatial_fabric_logic.sh <tools> <printed> -- runs the map's rules, as the model printed them in the logic
# language's GDScript surface, on the logic language's own kernel, and compares its answers with the model's.
#
# <tools> holds gdrel_to_json, vkrc and vkr_native (hidama-logic-language, relations/). <printed> is the
# gdscript directory spatial_fabric_emit wrote, or the copy of it in the tree: the worlds, the questions and the planted
# programs. Two checks, each of which can fail:
#   - every question, added to its world, gives exactly the model's answers;
#   - every planted program does not give the answers of the program it was made from.
set -euo pipefail
export LC_ALL=C
tools=$1
printed=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# run <program.gd>: the kernel's answers, each once, sorted, joined by ";".
run() {
	"$tools/gdrel_to_json" --gd "$1" "$work/program.json"
	"$tools/vkrc" "$work/program.json" "$work/program.vkr"
	"$tools/vkr_native" "$work/program.vkr" > "$work/answers.txt"
	if grep -q '^!' "$work/answers.txt"; then
		echo "the kernel stopped: $(grep '^!' "$work/answers.txt" | head -1)" >&2
		return 1
	fi
	grep -v '^--$' "$work/answers.txt" | sort -u | paste -sd';' || true
}

failed=0
questions=0
while IFS=$'\t' read -r world solve expected; do
	questions=$((questions + 1))
	cat "$printed/$world.gd" > "$work/question.gd"
	printf '%b' "$solve" >> "$work/question.gd"
	got=$(run "$work/question.gd")
	if [ "$got" != "$expected" ]; then
		failed=$((failed + 1))
		printf 'FAIL    question %d in %s\n        asked    %s\n        kernel   %s\n        model    %s\n' \
			"$questions" "$world" "$solve" "$got" "$expected"
	fi
done < "$printed/questions.txt"

planted=0
caught=0
while IFS=$'\t' read -r name expected; do
	planted=$((planted + 1))
	got=$(run "$printed/$name.gd")
	if [ "$got" != "$expected" ]; then
		caught=$((caught + 1))
	else
		echo "CONTROL PASSED (it must not): $name gives the answers of the rules it was planted in"
	fi
done < "$printed/planted.txt"

echo "spatial_fabric_logic: $questions questions, $failed answered otherwise; $planted planted programs, $caught caught"
if [ "$failed" = 0 ] && [ "$questions" -gt 0 ] && [ "$planted" -gt 0 ] && [ "$caught" = "$planted" ]; then
	echo SPATIAL_FABRIC_LOGIC_PASS
else
	echo SPATIAL_FABRIC_LOGIC_FAIL
	exit 1
fi

#!/usr/bin/env bash
# four_forms.sh <tools> <diagrams> <logic> -- asks one script the same questions in each form that can be run,
# and compares the answers with the ones written down beside it.
#
# <tools> holds gdrel_to_json, vkrc and vkr_native; <diagrams> holds gdrel_diagrams (hidama-logic-language,
# relations/). <logic> holds toggle.gd, toggle.gdrel, toggle.gltf and questions.txt. A line of questions.txt is
# who answers, the nodes pressed in order ("-" for none), and the answer:
#   kernel  the microKanren kernel, which runs the start handler only and has no entry for a press: what the
#           script logs at start;
#   graph   gdrel_diagrams, which starts the graph and presses the nodes: the variables and glTF properties
#           the run ends with, and its log.
# Each question is asked of the GDScript text, the gdrel text and the committed glTF graph. The shrubbery tree
# is not asked: no tool reads one back into a program.
#
# Two checks, each of which can fail:
#   - every form gives every question's answer;
#   - two planted scripts do not: the GDScript text without its toggle line, and the committed graph with
#     the two value wires of its math/select exchanged.
set -euo pipefail
export LC_ALL=C
tools=$1
diagrams=$2
logic=$3
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# kernel_answer <graph.json>: what the kernel logs, lines joined by ";".
kernel_answer() {
	"$tools/vkrc" "$1" "$work/program.vkr"
	"$tools/vkr_native" "$work/program.vkr" > "$work/kernel.txt"
	if grep -q '^!' "$work/kernel.txt"; then
		echo "the kernel stopped: $(grep '^!' "$work/kernel.txt" | head -1)" >&2
		return 1
	fi
	grep -v '^--$' "$work/kernel.txt" | paste -sd';' || true
}

# graph_answer <program.gdrel|program.gltf> <presses>: what the run ends with, as gdrel_diagrams words it.
graph_answer() {
	local select=()
	if [ "$2" != "-" ]; then
		select=(--select "$2")
	fi
	"$diagrams/gdrel_diagrams" --fonts "$work/no_fonts" "${select[@]}" "$1" "$work/run.lot" > "$work/run.log" 2>&1 || {
		cat "$work/run.log" >&2
		return 1
	}
	python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["meta"]["d"].split("Its variables end as ", 1)[1])' \
		"$work/run.lot"
}

# answers <name> <graph.json> <program for gdrel_diagrams>: the count of questions the form answers otherwise.
answers() {
	local otherwise=0 asked got
	while IFS=$'\t' read -r who presses expected; do
		if [ "$who" = kernel ]; then
			got=$(kernel_answer "$2")
		else
			got=$(graph_answer "$3" "$presses")
		fi
		if [ "$got" != "$expected" ]; then
			otherwise=$((otherwise + 1))
			if [ "${quiet:-0}" = 0 ]; then
				printf 'FAIL    %s, %s, pressed %s\n        got      %s\n        expected %s\n' \
					"$1" "$who" "$presses" "$got" "$expected"
			fi
		fi
	done < "$logic/questions.txt"
	echo "$otherwise" > "$work/otherwise"
}

questions=$(wc -l < "$logic/questions.txt")
failed=0
forms=0

"$tools/gdrel_to_json" --gd "$logic/toggle.gd" "$work/from_gd.gltf"
"$tools/gdrel_to_json" "$logic/toggle.gdrel" "$work/from_gdrel.gltf"
cp "$logic/toggle.gdrel" "$work/toggle.gdrel"
cp "$logic/toggle.gltf" "$work/committed.gltf"
for form in "GDScript:$work/from_gd.gltf:$work/from_gd.gltf" "gdrel:$work/from_gdrel.gltf:$work/toggle.gdrel" \
	"glTF:$work/committed.gltf:$work/committed.gltf"; do
	IFS=: read -r name graph program <<< "$form"
	answers "$name" "$graph" "$program"
	forms=$((forms + 1))
	failed=$((failed + $(cat "$work/otherwise")))
done

planted=0
caught=0
quiet=1

# The GDScript text without the line that toggles.
grep -v 'lit = (not lit)' "$logic/toggle.gd" > "$work/no_toggle.gd"
if cmp -s "$work/no_toggle.gd" "$logic/toggle.gd"; then
	echo "control: the toggle line was not found in toggle.gd"
	exit 1
fi
"$tools/gdrel_to_json" --gd "$work/no_toggle.gd" "$work/no_toggle.gltf"
answers "no toggle line" "$work/no_toggle.gltf" "$work/no_toggle.gltf"
planted=$((planted + 1))
if [ "$(cat "$work/otherwise")" != 0 ]; then
	caught=$((caught + 1))
else
	echo "CONTROL PASSED (it must not): the script without its toggle line gives the same answers"
fi

# The committed graph with the math/select's a and b wires exchanged: lit picks the other colour.
python3 - "$logic/toggle.gltf" "$work/exchanged.gltf" <<'PYTHON'
import json
import sys

document = json.load(open(sys.argv[1]))
graph = document["extensions"]["KHR_interactivity"]["graphs"][0]
select = [index for index, declaration in enumerate(graph["declarations"]) if declaration["op"] == "math/select"]
nodes = [node for node in graph["nodes"] if node["declaration"] in select]
if len(nodes) != 1:
    sys.exit("control: the graph does not have exactly one math/select node")
values = nodes[0]["values"]
values["a"], values["b"] = values["b"], values["a"]
json.dump(document, open(sys.argv[2], "w"))
PYTHON
answers "exchanged wires" "$work/exchanged.gltf" "$work/exchanged.gltf"
planted=$((planted + 1))
if [ "$(cat "$work/otherwise")" != 0 ]; then
	caught=$((caught + 1))
else
	echo "CONTROL PASSED (it must not): the graph with exchanged wires gives the same answers"
fi

echo "four_forms: $questions questions asked of $forms forms, $failed answered otherwise; $planted planted scripts, $caught caught"
if [ "$failed" = 0 ] && [ "$questions" -gt 0 ] && [ "$forms" = 3 ] && [ "$caught" = "$planted" ]; then
	echo FOUR_FORMS_PASS
else
	echo FOUR_FORMS_FAIL
	exit 1
fi

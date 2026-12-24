#!/usr/bin/env bash
# four_forms -- one script of the logic language in its forms: the committed gdrel, GDScript, glTF graph and shrubbery are what the pinned tools write, the forms that run give the same answers, and the graph is valid KHR_interactivity, with planted controls
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "Build the logic language's tools and its graph runner" <<'STEP'
nix build --print-build-logs '.#logic_language_tools' -o result-logic-language
nix build --print-build-logs '.#logic_language_diagrams' -o result-logic-diagrams
STEP

# toggle.gdrel is the text the tools write the other three from. The GDScript text also gives the graph, and
# it must be the same bytes.
step "The committed GDScript, glTF graph and shrubbery are what the tools write (fail on drift)" <<'STEP'
logic=layers/vsekaiCommons/logic
tools=result-logic-language/bin
"$tools/gdrel_to_json" --to-gd "$logic/toggle.gdrel" "$WORK/toggle.gd"
"$tools/gdrel_to_json" "$logic/toggle.gdrel" "$WORK/toggle.gltf"
"$tools/gdrel_to_json" --gd "$logic/toggle.gd" "$WORK/toggle_from_gd.gltf"
"$tools/gdrel_to_json" --shrubbery "$logic/toggle.gdrel" "$WORK/toggle.shrubbery"
status=0
cmp "$WORK/toggle.gd" "$logic/toggle.gd" || status=1
cmp "$WORK/toggle.gltf" "$logic/toggle.gltf" || status=1
cmp "$WORK/toggle_from_gd.gltf" "$logic/toggle.gltf" || status=1
cmp "$WORK/toggle.shrubbery" "$logic/toggle.shrubbery" || status=1
if [ "$status" != 0 ]; then
	echo "FAIL: the committed forms are not what the tools write from toggle.gdrel. Run gdrel_to_json with --to-gd, with no option and with --shrubbery on it, and copy the three files into place." >&2
	exit 1
fi
STEP

# The comparison must be able to fail: a graph edited by hand is a difference.
step "Control: a hand-edited copy of the committed graph is seen as drift" <<'STEP'
sed 's/"nodeIndex":{"value":\[0\]}/"nodeIndex":{"value":[1]}/' layers/vsekaiCommons/logic/toggle.gltf > "$WORK/edited.gltf"
if cmp -s "$WORK/edited.gltf" layers/vsekaiCommons/logic/toggle.gltf; then
	echo "control: the copy was not changed"
	exit 1
fi
if cmp -s "$WORK/edited.gltf" "$WORK/toggle.gltf"; then
	echo "control: an edited graph compared equal"
	exit 1
fi
STEP

step "The shrubbery tree reads and writes back unchanged" <<'STEP'
result-logic-language/bin/gdrel_to_json --sexp layers/vsekaiCommons/logic/toggle.shrubbery "$WORK/again.shrubbery"
cmp "$WORK/again.shrubbery" layers/vsekaiCommons/logic/toggle.shrubbery
STEP

step -a "The GDScript text, the gdrel text and the glTF graph give the same answers" <<'STEP'
bash gates/scripts/four_forms.sh result-logic-language/bin result-logic-diagrams/bin layers/vsekaiCommons/logic | tee "$WORK/answers.log"
grep -F 'FOUR_FORMS_PASS' "$WORK/answers.log"
grep -E '[1-9][0-9]* questions asked of 3 forms, 0 answered otherwise; 2 planted scripts, 2 caught' "$WORK/answers.log"
STEP

step -a "The committed graph is valid against the Khronos schemas of KHR_interactivity" <<'STEP'
nix build --print-build-logs '.#khronos_interactivity_schema' -o result-interactivity-schema
nix build --print-build-logs '.#json_schema_validator' -o result-json-schema-validator
result-json-schema-validator/bin/python3 gates/scripts/check_interactivity_schema.py result-interactivity-schema \
	layers/vsekaiCommons/logic/toggle.gltf | tee "$WORK/schema.log"
grep -E '0 errors; 3 planted graphs, 3 refused' "$WORK/schema.log"
STEP

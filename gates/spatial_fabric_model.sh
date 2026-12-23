#!/usr/bin/env bash
# spatial_fabric_model -- the logic language's Lean model holds its hand-worked answers, the committed rule rows, gold answers, GDScript and script of the procedures are what the models print, and the logic language's own kernel gives the model's answers
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# The emitter checks the model against answers worked by hand before it prints anything, and checks that each
# planted defect in the model changes an answer. It prints PASS only when both hold.
step "Build the model and print from it" <<'STEP'
mkdir -p "$WORK/out"
out="$WORK/out"
nix develop --print-build-logs .#morton-lean --command bash -euo pipefail -c "
  cd fdbserver/spatial_fabric/lean
  lake build spatial_fabric_emit
  lake exe spatial_fabric_emit '$out'
" | tee "$WORK/model.log"
grep -F 'SPATIAL_FABRIC_MODEL_PASS' "$WORK/model.log"
grep -E '[1-9][0-9]* hand-worked answers hold, [1-9][0-9]* planted controls caught' "$WORK/model.log"
STEP

step "The committed rule rows and gold answers are what the model prints (fail on drift)" <<'STEP'
status=0
cmp "$WORK/out/map_rules_gen.h" fdbserver/spatial_fabric/map_rules_gen.h || status=1
cmp "$WORK/out/rules_gold.txt" fdbserver/spatial_fabric/corpus/rules_gold.txt || status=1
diff -r "$WORK/out/gdscript" fdbserver/spatial_fabric/gdscript || status=1
if [ "$status" != 0 ]; then
	echo "FAIL: the committed files are not what the model prints. Run, in fdbserver/spatial_fabric/lean: lake exe spatial_fabric_emit out, and copy out/map_rules_gen.h, out/rules_gold.txt and out/gdscript into place." >&2
	exit 1
fi
STEP

# The comparison must be able to fail: one byte added to a copy of the printed header is a difference.
step "Control: a changed copy of the printed rows is seen as drift" <<'STEP'
sed '1s/^/x/' "$WORK/out/map_rules_gen.h" > "$WORK/changed.h"
if cmp -s "$WORK/changed.h" "$WORK/out/map_rules_gen.h"; then
	echo "control: the copy was not changed"
	exit 1
fi
if cmp -s "$WORK/changed.h" fdbserver/spatial_fabric/map_rules_gen.h; then
	echo "control: a changed header compared equal"
	exit 1
fi
STEP

# The model of the stock procedures checks itself against steps worked by hand, and against its own planted
# defects, before it prints the script the map guest is held to (gates/procedures.sh replays it).
step "Build the model of the procedures and print its script" <<'STEP'
mkdir -p "$WORK/procedures"
out="$WORK/procedures"
nix develop --print-build-logs .#morton-lean --command bash -euo pipefail -c "
  cd fdbserver/spatial_fabric/lean
  lake build spatial_fabric_procedures
  lake exe spatial_fabric_procedures '$out'
" | tee "$WORK/procedures.log"
grep -F 'SPATIAL_FABRIC_PROCEDURES_PASS' "$WORK/procedures.log"
grep -E '[1-9][0-9]* hand-worked steps hold, [1-9][0-9]* planted controls caught' "$WORK/procedures.log"
STEP

step "The committed script of the procedures is what the model prints (fail on drift)" <<'STEP'
if ! cmp "$WORK/procedures/procedures_gold.txt" fdbserver/spatial_fabric/corpus/procedures_gold.txt; then
	echo "FAIL: the committed script is not what the model prints. Run, in fdbserver/spatial_fabric/lean: lake exe spatial_fabric_procedures out, and copy out/procedures_gold.txt into corpus." >&2
	exit 1
fi
STEP

# The comparison must be able to fail: one byte changed in a copy of the printed script is a difference.
step "Control: a changed copy of the printed script is seen as drift" <<'STEP'
sed '$s/0/1/' "$WORK/procedures/procedures_gold.txt" > "$WORK/changed_gold.txt"
if cmp -s "$WORK/changed_gold.txt" "$WORK/procedures/procedures_gold.txt"; then
	echo "control: the copy was not changed"
	exit 1
fi
if cmp -s "$WORK/changed_gold.txt" fdbserver/spatial_fabric/corpus/procedures_gold.txt; then
	echo "control: a changed script compared equal"
	exit 1
fi
STEP

# The rules in the tree's GDScript, run by the logic language's own compiler and kernel: a third reading of the
# same rules, beside the model's evaluator and the engine in the cluster. The script's planted programs must
# each give other answers than the rules they were planted in.
step "Build the logic language's tools (.#logic_language_tools)" <<'STEP'
nix build --print-build-logs '.#logic_language_tools' -o result-logic-language
STEP

step "The logic language's kernel gives the model's answers from the tree's GDScript" <<'STEP'
bash gates/scripts/spatial_fabric_logic.sh result-logic-language/bin fdbserver/spatial_fabric/gdscript | tee "$WORK/logic.log"
grep -F 'SPATIAL_FABRIC_LOGIC_PASS' "$WORK/logic.log"
grep -E '[1-9][0-9]* questions, 0 answered otherwise; [1-9][0-9]* planted programs' "$WORK/logic.log"
STEP

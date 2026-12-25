#!/usr/bin/env bash
# spatial_fabric_model -- the logic language's Lean model holds its hand-worked answers, the committed rule rows, gold answers, GDScript and script of the procedures are what the models print, the stock procedures transcribed from their SQL agree with the model step by step, and the logic language's own kernel gives the model's answers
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
grep -E '[1-9][0-9]* trees about 1000 levels deep closed or refused as they must be, [1-9][0-9]* planted counts caught' "$WORK/procedures.log"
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

# The stock procedures a second time: transcribed from their SQL (lean/Stock*.lean) and given MySQL's meaning, with
# nothing decided. The comparison runs one script through that and through the model, and lays each difference to
# a decision of design/stock/README.md. What holds for every input is proved in StockProofs, and is built here.
step "Build the comparison of the stock transcription with the model, and the proofs" <<'STEP'
nix develop --print-build-logs .#morton-lean --command bash -euo pipefail -c "
  cd fdbserver/spatial_fabric/lean
  lake build spatial_fabric_stock_compare StockProofs
" 2>&1 | tee "$WORK/stock_build.log"
if grep -n -w 'sorry' fdbserver/spatial_fabric/lean/StockProofs.lean "$WORK/stock_build.log"; then
	echo "FAIL: a proof is left open" >&2
	exit 1
fi
STEP

# No gold step may be unexplained, every departure a gold step can need must be needed, and the run's own planted
# controls must each be caught: six on the transcription and the table, and for each open finding its own script
# laid to nothing when the finding is left out or claimed by a recogniser that cures nothing.
step "The transcription and the model agree on the gold script, and every planted control is caught" <<'STEP'
status=0
nix develop .#morton-lean --command bash -euo pipefail -c "
  cd fdbserver/spatial_fabric/lean
  lake exe spatial_fabric_stock_compare gold
" > "$WORK/stock_gold.log" || status=$?
grep -v '^gold-' "$WORK/stock_gold.log" | cut -c1-240
[ "$status" = 0 ]
grep -q -F 'SPATIAL_FABRIC_STOCK_COMPARE_GOLD_PASS' "$WORK/stock_gold.log"
grep -E '^spatial_fabric_stock_compare: levels: [1-9][0-9]* trees are closed or refused alike, [1-9][0-9]* planted counts caught' "$WORK/stock_gold.log"
clean="$(grep -c -E '^spatial_fabric_stock_compare: gold-(chained|held): [1-9][0-9]* steps: .* 0 unexplained;' "$WORK/stock_gold.log")"
caught="$(grep -c -F 'spatial_fabric_stock_compare: control caught: ' "$WORK/stock_gold.log")"
shown="$(grep -c -E '^spatial_fabric_stock_compare: finding ' "$WORK/stock_gold.log")"
echo "gold scripts with no step unexplained: $clean of 2; planted controls caught: $caught, of 6 and one for each of $shown findings"
[ "$clean" = 2 ]
[ "$caught" = "$((6 + shown))" ]
if grep -F 'CONTROL PASSED' "$WORK/stock_gold.log"; then
	exit 1
fi
STEP

# Generated scripts reach requests the gold script does not, and show differences no decision accounts for yet.
# Those are recorded as findings, in lean/StockCompare.lean and by name here, and they are OPEN: this step does
# not fail for them. It fails for a step that no recorded finding accounts for, and for a finding named by the
# run and not here, so a new difference breaks the gate and a new entry cannot slip in with the model alone.
step "Generated scripts show no difference but the recorded findings, which are open" <<'STEP'
recorded="spaces_past_the_length terrestrial_index_used"
only_recorded() {
	local name
	for name in $(sed -n 's/^spatial_fabric_stock_compare: generated-[0-9]*: open finding \([a-z_]*\): .*/\1/p' "$1" | sort -u); do
		case " $recorded " in
		*" $name "*) ;;
		*)
			echo "a finding that is not recorded in this gate: $name"
			return 1
			;;
		esac
	done
}
status=0
nix develop .#morton-lean --command bash -euo pipefail -c "
  cd fdbserver/spatial_fabric/lean
  lake exe spatial_fabric_stock_compare generated - 3000 1
" > "$WORK/stock_generated.log" || status=$?
grep -v '^generated-' "$WORK/stock_generated.log"
[ "$status" = 0 ]
grep -q -F 'SPATIAL_FABRIC_STOCK_COMPARE_GENERATED_PASS' "$WORK/stock_generated.log"
grep -q -E '^spatial_fabric_stock_compare: generated-[0-9]+: 0 unexplained steps laid to no recorded finding' "$WORK/stock_generated.log"
only_recorded "$WORK/stock_generated.log"
# Control: the same output with one finding of another name in it is refused.
{
	cat "$WORK/stock_generated.log"
	echo "spatial_fabric_stock_compare: generated-1: open finding planted_finding: 1 steps"
} > "$WORK/stock_generated_planted.log"
if only_recorded "$WORK/stock_generated_planted.log" > /dev/null; then
	echo "control: a finding that is not recorded passed"
	exit 1
fi
echo "NOT SETTLED: $(grep -F 'spatial_fabric_stock_compare: OPEN: ' "$WORK/stock_generated.log" | sed 's/^spatial_fabric_stock_compare: OPEN: //')"
STEP

# The transcribed files are written by a reader of the stock SQL (tools/stock_transcription.py). The SQL is not
# in the tree: the flake pins it (.#stock_map_database_source). Read again, it must give the committed files.
step "The committed transcription is what the reader writes from the pinned stock SQL (fail on drift)" <<'STEP'
nix build --print-build-logs '.#stock_map_database_source' -o result-stock-map-database
mkdir -p "$WORK/transcription"
python3 -B fdbserver/spatial_fabric/tools/stock_transcription.py result-stock-map-database/MySQL "$WORK/transcription" > "$WORK/transcription.log"
written=0
status=0
for file in "$WORK"/transcription/*.lean; do
	written=$((written + 1))
	cmp "$file" "fdbserver/spatial_fabric/lean/$(basename "$file")" || status=1
done
echo "transcribed files written and compared: $written"
if [ "$status" != 0 ] || [ "$written" != 8 ]; then
	echo "FAIL: the committed transcription is not what the reader writes. Run: python3 fdbserver/spatial_fabric/tools/stock_transcription.py <MSF_Map_Db>/MySQL fdbserver/spatial_fabric/lean" >&2
	exit 1
fi
STEP

# The reader must see the SQL: with one statement of one stock procedure changed, what it writes is another file.
step "Control: a changed stock procedure is seen as drift" <<'STEP'
cp -r --no-preserve=mode result-stock-map-database/MySQL "$WORK/changed_sql"
sed -i 's/SET nError = nError + 1;/SET nError = nError + 2;/' "$WORK/changed_sql/Procedures/call_Error.sql"
if cmp -s "$WORK/changed_sql/Procedures/call_Error.sql" result-stock-map-database/MySQL/Procedures/call_Error.sql; then
	echo "control: the copy was not changed"
	exit 1
fi
mkdir -p "$WORK/changed_transcription"
python3 -B fdbserver/spatial_fabric/tools/stock_transcription.py "$WORK/changed_sql" "$WORK/changed_transcription" > /dev/null
if cmp -s "$WORK/changed_transcription/StockFunctions.lean" fdbserver/spatial_fabric/lean/StockFunctions.lean; then
	echo "control: a changed procedure gave the committed file"
	exit 1
fi
for file in "$WORK"/changed_transcription/*.lean; do
	name="$(basename "$file")"
	if [ "$name" != StockFunctions.lean ] && ! cmp -s "$file" "fdbserver/spatial_fabric/lean/$name"; then
		echo "control: the change reached $name too"
		exit 1
	fi
done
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

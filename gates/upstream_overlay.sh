#!/usr/bin/env bash
# upstream_overlay -- the list of FoundationDB's files that this repository replaces is the tree's, with planted controls
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# The build lays this repository over FoundationDB's tree, so a file here at one of that tree's paths replaces it
# without a line anywhere saying so. The list says so, and this holds the list to the tree. It fetches the pinned
# tree when the store does not have it, and builds nothing.
step "The list of replaced files is what the tree holds" <<'STEP'
upstream="$(nix build --no-link --print-out-paths .#fdb-upstream-source)"
echo "$upstream" > "$WORK/upstream"
bash gates/scripts/upstream_overlay.sh "$ROOT" "$upstream" gates/scripts/upstream_overlay.tsv
STEP

step -a "Control: a list that leaves one replaced file out is caught" <<'STEP'
grep -v 'fdbserver/worker/worker.cpp' gates/scripts/upstream_overlay.tsv > "$WORK/left_out.tsv"
if bash gates/scripts/upstream_overlay.sh "$ROOT" "$(cat "$WORK/upstream")" "$WORK/left_out.tsv" > "$WORK/left_out.log"; then
	echo "control: a list without fdbserver/worker/worker.cpp passed"
	exit 1
fi
grep -F 'fdbserver/worker/worker.cpp' "$WORK/left_out.log"
STEP

step -a "Control: a list that calls a changed file the same is caught" <<'STEP'
sed 's|^content\tfdbserver/worker/worker.cpp$|same\tfdbserver/worker/worker.cpp|' gates/scripts/upstream_overlay.tsv > "$WORK/called_same.tsv"
if bash gates/scripts/upstream_overlay.sh "$ROOT" "$(cat "$WORK/upstream")" "$WORK/called_same.tsv" > "$WORK/called_same.log"; then
	echo "control: a list that calls fdbserver/worker/worker.cpp the same passed"
	exit 1
fi
grep -F 'fdbserver/worker/worker.cpp' "$WORK/called_same.log"
STEP

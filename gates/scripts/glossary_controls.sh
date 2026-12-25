#!/usr/bin/env bash
# glossary_controls.sh <built glossary> <work directory>: the planted controls of the cards. Each control
# changes a copy of the built glossary and must be caught by the check named with it: `figures` for a loop,
# `cards` for a card. Runs in the flake's documentation shell, with the gate's browser.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/../.." && pwd)"
built="$(cd "$1" && pwd -P)"
work="$2"
terms="$root/layers/vsekaiCommons/documentation/glossary/terms.json"
. "$here/documentation_browser.sh"
check=(python3 "$here/documentation_check.py")
status=0

# control <name> <check> <words of the finding> <command run in the copy>
control() {
	local name="$1" which="$2" words="$3"
	shift 3
	rm -rf "$work/cards-control"
	cp -rL "$built" "$work/cards-control"
	chmod -R u+w "$work/cards-control"
	(cd "$work/cards-control" && "$@")
	local answer=0
	if [ "$which" = figures ]; then
		"${check[@]}" figures "$work/cards-control/figures-generated.checks" "$(command -v tvg-svg2png)" "$(command -v tvg-lottie2gif)" >"$work/cards-control.log" 2>&1 || answer=1
	else
		"${check[@]}" cards "$work/cards-control" "$terms" >"$work/cards-control.log" 2>&1 || answer=1
	fi
	if [ "$answer" = 0 ]; then
		echo "NOT CAUGHT  $name"
		status=1
	elif ! grep -q "$words" "$work/cards-control.log"; then
		echo "NOT CAUGHT  $name: it failed for another reason: $(grep '^  ' "$work/cards-control.log" | head -1 | cut -c1-120)"
		status=1
	else
		echo "caught  $name: $(grep "$words" "$work/cards-control.log" | head -1 | cut -c3-150)"
	fi
}

# Changes the loop of the first card that has a part of the kind named: "p" for a part that drifts, "o" for one
# that fades.
loop() {
	python3 - "$1" "$2" <<'PYTHON'
import json
import sys
from pathlib import Path

for path in sorted(Path("figures-generated.checks").glob("card-*.light.json")):
    data = json.loads(path.read_text())
    for layer in data["layers"]:
        keys = layer["ks"][sys.argv[1]]
        seen_at_rest = layer["ks"]["o"].get("a") != 1 or layer["ks"]["o"]["k"][0]["s"] != [0]
        if keys.get("a") == 1 and seen_at_rest:
            if sys.argv[2] == "jump":
                keys["k"][-1]["s"] = [value + 5 for value in keys["k"][-1]["s"]]
            else:
                keys["k"][1]["s"] = [value + 60 for value in keys["k"][1]["s"]]
            path.write_text(json.dumps(data))
            sys.exit(0)
sys.exit("no loop has such a part")
PYTHON
}
export -f loop

echo "== planted controls of the cards"
control "a loop that is not at rest where it ends" figures "the loop jumps" bash -c 'loop p jump'
control "a part of a loop that moves too far" figures "a part that is seen at rest moves at most" bash -c 'loop p far'
control "a card with no loop file" cards "has no figure file light.json" bash -c 'rm "$(ls figures-generated.checks/card-*.light.json | head -1)"'
control "a card with no How" cards "has no How" bash -c 'page=$(grep -l "term-card" ./*.html | head -1) && sed -i "0,/<dt>How<\/dt>/s///" "$page"'
control "a card with no anchor by DOI" cards "has no DOI" bash -c 'page=$(grep -l "term-card" ./*.html | head -1) && sed -i "s#https://doi.org/#https://example.invalid/#g" "$page"'
control "a term with no card" cards "has no card" bash -c 'page=$(grep -l "term-card" ./*.html | head -1) && sed -i "0,/<article class=\"card term-card/s//<article class=\"card planted-card/" "$page"'
control "a player that moves for a reader who asked for less motion" cards "with less motion asked for" bash -c 'player=$(find . -name card_player.js) && sed -i "s/if (still.matches) { Array.from(running.keys()).forEach(close); return; }//" "$player"'
exit $status

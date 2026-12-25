#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# people_look.sh -- pictures of other people, and what each costs, in a few minutes. It opens the engine's window off
# the screen and uses the graphics card, and no headset and no OpenXR: for a desk where nobody plays.
#
#   GODOT=/path/to/godot client/desk/people_look.sh DIR [AVATAR,AVATAR]
#
# DIR gets the pictures of tests/cube_sandbox/people_pictures.gd and cost.txt, the times of people_cost.gd: once in the
# one wide view it was measured in before, and once in two eyes from one transform. A time counts only from a quiet
# desk, so cost.txt says first what else was running.
set -uo pipefail
client="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
: "${GODOT:?name the engine binary in GODOT}"
out="${1:?name a directory for the pictures}"
avatars="${2:+--avatar=$2}"
mkdir -p "$out"
out="$(cd "$out" && pwd -W 2>/dev/null || pwd)"
cd "$client"
[ ! -e override.cfg ] || { echo "people look: client/override.cfg is there already; another run?" >&2; exit 2; }
trap 'rm -f "$client/override.cfg"' EXIT
window=(--position "-4000,100")

"$GODOT" --path . "${window[@]}" --resolution 640x480 --script res://tests/cube_sandbox/people_pictures.gd \
	-- "--out=$out" $avatars > "$out/pictures.log" 2>&1
pictures=$?
grep -aE '^PEOPLE_PICTURES|SCRIPT ERROR' "$out/pictures.log"

if command -v powershell.exe > /dev/null; then
	powershell.exe -NoProfile -Command '"processor at {0} in 100; busiest: {1}" -f (Get-CimInstance Win32_Processor).LoadPercentage,
		((Get-Process | Sort-Object CPU -Descending | Select-Object -First 5 -ExpandProperty Name) -join ", ")'
else
	uptime
fi > "$out/cost.txt"
cost() {
	"$GODOT" --path . "${window[@]}" --resolution 640x360 --script res://tests/cube_sandbox/people_cost.gd -- --rounds=5 "$@" \
		> "$out/cost.log" 2>&1
	grep -aE '^PEOPLE_COST|^two eyes:|SCRIPT ERROR' "$out/cost.log" | tee -a "$out/cost.txt"
}
cost
cp tests/two_eyes.cfg override.cfg
cost --two-eyes --split=springs,legs,arms,nameplates,shadows
grep -q '^PEOPLE_COST milliseconds.*two eyes' "$out/cost.txt" || { echo "people look: nothing was measured in two eyes" >&2; exit 1; }
[ "$pictures" -eq 0 ] || { echo "people look: the pictures were not all made" >&2; exit 1; }
echo "people look: $out"

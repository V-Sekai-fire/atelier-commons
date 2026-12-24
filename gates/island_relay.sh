#!/usr/bin/env bash
# island_relay -- the recruited island authority relays a held cube, judged by the visibility check per viewer and per tick in eight situations, with fenced write-behind commits, and planted controls and misses (a cold build is long)
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# The role's numbers are the contract's: each is marked in the header with its place in core.json.
step "The island authority's numbers are core.json's, and a changed one is seen" <<'STEP'
python3 gates/scripts/check_island_numbers.py
sed 's/^constexpr uint64_t DURABILITY_WINDOW_TICKS = 8;/constexpr uint64_t DURABILITY_WINDOW_TICKS = 16;/' fdbserver/islandauthority/island_relay.h > "$WORK/planted.h"
if python3 gates/scripts/check_island_numbers.py --header "$WORK/planted.h"; then
	echo "control: a header with another durability window compared equal"
	exit 1
fi
STEP

# The party's schedule is a pure function that a client computes too. Its cases are one file that both read, written
# by a second program from the statement of the rule.
step "The party's vectors are what the schedule gives, and two planted schedules are not" <<'STEP'
${CXX:-c++} -std=c++20 -I. gates/scripts/party_vectors.cpp -o "$WORK/party_vectors"
"$WORK/party_vectors" layers/vsekaiCommons/design/party_vectors.json
for planted in no_reflection restarted; do
	if "$WORK/party_vectors" layers/vsekaiCommons/design/party_vectors.json "$planted"; then
		echo "control: the vectors hold for a schedule with $planted"
		exit 1
	fi
done
STEP

step "Build the simulation server (.#fdbserver)" <<'STEP'
nix build --print-build-logs '.#fdbserver' -o result-fdbserver
STEP

step -a "Nine situations: two runs a seed with one Unseed, and the level out of 8" <<'STEP'
bash gates/scripts/island_relay_sim.sh pass
STEP

step -a "Several instances of the role: three scenarios on two seeds each, and the level out of 6" <<'STEP'
bash gates/scripts/island_relay_sim.sh roles
STEP

step -a "The game loop: a build committed and then seen, on two seeds" <<'STEP'
bash gates/scripts/island_relay_sim.sh game
STEP

step -a "Each planted control fails by the workload's verdict" <<'STEP'
bash gates/scripts/island_relay_sim.sh controls
STEP

step -a "Each planted miss of the visibility check is found in each of the 8 situations" <<'STEP'
bash gates/scripts/island_relay_sim.sh misses
STEP

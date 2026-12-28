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
# Nobody crosses a ring between two readings of it at the top speed. A speed or a falloff of the rate that breaks that
# is seen.
for planted in 's/"v_max_um_per_tick": 500000/"v_max_um_per_tick": 50000000/' 's/"rate_falloff": 4/"rate_falloff": 64/'; do
	sed "$planted" layers/vsekaiCommons/design/core.json > "$WORK/planted.json"
	if python3 gates/scripts/check_island_numbers.py --rings-only --contract "$WORK/planted.json"; then
		echo "control: a ring that can be crossed unseen passed: $planted"
		exit 1
	fi
done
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

# Where the party goes is a pure function too, of the committed rows and the seed. Its cases are one file that the
# client's test reads as well, written by a second program from the statement of the rule.
step "The party goes where the cases say, and nine planted rules send it elsewhere" <<'STEP'
python3 gates/scripts/featured_vectors.py check
${CXX:-c++} -std=c++20 -O2 -I. gates/scripts/featured_vectors.cpp -o "$WORK/featured_vectors"
"$WORK/featured_vectors" layers/vsekaiCommons/design/featured_vectors.json
for planted in no_fading no_saturation returns_in_full circle_in_full invited_in_full no_lift no_wear circle_not_worn \
	no_grace; do
	if "$WORK/featured_vectors" layers/vsekaiCommons/design/featured_vectors.json "$planted"; then
		echo "control: the cases hold for a rule with $planted"
		exit 1
	fi
done
STEP

step "Over made-up days the party moves on, nobody keeps it, new work gets it, and coming back all day gains little" <<'STEP'
python3 gates/scripts/featured_vectors.py days
STEP

# The steps after this one keep each simulation's result and use it again for the same program, test file, seed and
# flags. A server rebuilt to other bytes means a full run. A rebase that touches no source of the server gives the same
# store path and so the same bytes, and then only the drawn runs are simulated. The test files are among those sources.
step "Simulation results are kept and used again, and a wrong one in the store is caught" <<'STEP'
bash gates/scripts/simulation_store_test.sh
STEP

step "Build the simulation server (.#fdbserver)" <<'STEP'
nix build --print-build-logs '.#fdbserver' -o result-fdbserver
STEP

step -a "Eighteen situations: two runs a seed with one Unseed, and the level out of 8" <<'STEP'
bash gates/scripts/island_relay_sim.sh pass
STEP

step -a "Several instances of the role: three scenarios on two seeds each, and the level out of 6" <<'STEP'
bash gates/scripts/island_relay_sim.sh roles
STEP

step -a "At an island's boundary: twelve situations judged by the world's oracle, and the level out of 12" <<'STEP'
bash gates/scripts/island_relay_sim.sh boundary
STEP

step -a "With the simulator's own kills: six runs, each twice to one Unseed" <<'STEP'
bash gates/scripts/island_relay_sim.sh kills
STEP

step -a "The game loop: a build, the party, and entering an overlay, each on two seeds" <<'STEP'
bash gates/scripts/island_relay_sim.sh game
STEP

step -a "Each planted control fails by the workload's verdict" <<'STEP'
bash gates/scripts/island_relay_sim.sh controls
STEP

step -a "Each planted miss of the visibility check is found in each of the 8 situations" <<'STEP'
bash gates/scripts/island_relay_sim.sh misses
STEP

step -a "Each planted miss across islands is found in each situation where it can show" <<'STEP'
bash gates/scripts/island_relay_sim.sh across
STEP

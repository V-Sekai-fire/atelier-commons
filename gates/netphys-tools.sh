#!/usr/bin/env bash
# netphys-tools -- the netphys proofs and differentials, each with its planted controls
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# Needs no Nix build, so it runs first and a missing inventory row fails the job in seconds.
step "Key inventory lists every key netphys builds" <<'STEP'
python3 gates/scripts/check_netphys_key_inventory.py --self-test
python3 gates/scripts/check_netphys_key_inventory.py
STEP

step "netphys sources name no hosting vendor" <<'STEP'
python3 gates/scripts/check_netphys_vendor_names.py --self-test
python3 gates/scripts/check_netphys_vendor_names.py
STEP

step "Build the netphys tools (.#netphys-tools)" <<'STEP'
nix build --print-build-logs '.#netphys-tools' -o result-tools
STEP

step "lease_differential" <<'STEP'
result-tools/bin/lease_differential
STEP

step "build_differential" <<'STEP'
result-tools/bin/build_differential
STEP

step "rebac_differential" <<'STEP'
result-tools/bin/rebac_differential
STEP

step "hold_differential" <<'STEP'
result-tools/bin/hold_differential
STEP

step "rebac_property" <<'STEP'
result-tools/bin/rebac_property
STEP

# The witness-cpp planted-build discipline: each mutant of rebacApply's 1021 resolve MUST be caught
# by a property, so each planted binary MUST exit non-zero. A bare run would turn their failure green;
# invert it, and fail the step if a mutant slips through undetected.
step "rebac_property planted mutants are caught" <<'STEP'
for mutant in rebac_property_plant_noguard rebac_property_plant_blind; do
  if result-tools/bin/$mutant; then
    echo "FAIL: $mutant passed -- a rebacApply mutant went undetected by the properties"
    exit 1
  fi
  echo "$mutant was caught (exited non-zero), as a planted build must"
done
STEP

step "merge_differential" <<'STEP'
result-tools/bin/merge_differential
STEP

step "route_differential" <<'STEP'
result-tools/bin/route_differential
STEP

step "proximity_differential" <<'STEP'
result-tools/bin/proximity_differential
STEP

step "interest_differential (each session is fed its halo 0; a feed-everyone and a forgetful table are caught)" <<'STEP'
result-tools/bin/interest_differential
STEP

step "people_on_tick_proof (a person walks, is seen in halo 0 with their parts, stops, comes back; four planted controls)" <<'STEP'
result-tools/bin/people_on_tick_proof layers/vsekaiCommons/design/player_vectors.json
STEP

step "sight_rings_proof (everything is sent however far, the farther the more seldom; six planted controls)" <<'STEP'
result-tools/bin/sight_rings_proof
STEP

step "vischeck_differential" <<'STEP'
result-tools/bin/vischeck_differential
STEP

step "scaling_differential (halo-0 message order of growth; crowding and quiet controls)" <<'STEP'
result-tools/bin/scaling_differential
STEP

step "visgate_differential" <<'STEP'
result-tools/bin/visgate_differential
STEP

step "scene_rows_proof" <<'STEP'
result-tools/bin/scene_rows_proof
STEP

step "silent_island_proof" <<'STEP'
result-tools/bin/silent_island_proof
STEP

step -t 1200 "tick_catch_up_proof (a late tick steps the world for the time that passed, and a ghost takes the same steps)" <<'STEP'
result-tools/bin/tick_catch_up_proof result-guest/share/cube.elf
STEP

step "ghost_differential" <<'STEP'
result-tools/bin/ghost_differential
STEP

step "throw_across_proof" <<'STEP'
result-tools/bin/throw_across_proof
STEP

step "ghost_replay_proof" <<'STEP'
result-tools/bin/ghost_replay_proof
STEP

step "predict_differential (the position predictor against Predict.lean's vectors)" <<'STEP'
result-tools/bin/predict_differential fdbserver/netphys/tools/predict_golden.csv
STEP

step "store_tuple_differential (the store v1 tuple codec against the spec's corpus)" <<'STEP'
result-tools/bin/store_tuple_differential fdbserver/netphys/tools/store-tuple-v1.txt
STEP

step "store_catalog_differential (the store v1 catalog against the spec's rows corpus)" <<'STEP'
result-tools/bin/store_catalog_differential fdbserver/netphys/tools/store-rows-v1.txt
STEP

step "casync_programs_differential (the casync chunker and caibx against the spec's programs corpus)" <<'STEP'
result-tools/bin/casync_programs_differential fdbserver/netphys/tools/store-programs-v1.txt
STEP

step "flowrv_differential corpus (FP ops and fflags/frm/fcsr access against the reference interpreter)" <<'STEP'
result-tools/bin/flowrv_differential corpus 20000
STEP

step "flowrv_differential control (a planted loss of fflags must be caught)" <<'STEP'
result-tools/bin/flowrv_differential control 2000
STEP

step "drive_spin_proof (a drive sleeps while its transaction is in flight, with a datagram queued)" <<'STEP'
result-tools/bin/drive_spin_proof
STEP

step "server_gauges_proof (known ticks give the expected gauges; a granted node posts them byte for byte)" <<'STEP'
result-tools/bin/server_gauges_proof check
STEP

step "server_gauges_proof control (a dropped step max is caught; a node with no grant sends nothing)" <<'STEP'
result-tools/bin/server_gauges_proof control
STEP

# .#seed links libfdb_c, so it builds in netphysd-seal beside netphysd. Here nothing needs libfdb_c: on a
# cache miss this job used to build it from scratch for 15-24 minutes.
step "Build the bring-up client (.#netphys-wtclient) and start it" <<'STEP'
nix build --print-build-logs '.#netphys-wtclient' -o result-wtclient
bash gates/scripts/check_binary_starts.sh result-wtclient/bin/netphys_wtclient
STEP

step "Build the load client (.#netphys-loadclient)" <<'STEP'
nix build --print-build-logs '.#netphys-loadclient' -o result-loadclient
STEP

step -t 300 "netphys_loadclient self-test (session count and pacing against a loopback stub)" <<'STEP'
result-loadclient/bin/netphys_loadclient self-test
STEP

step "Build the resident AVBD guest ELF (.#avbd-guest)" <<'STEP'
nix build --print-build-logs '.#avbd-guest' -o result-guest
STEP

step -t 600 "resident_proof determinism (double run, bit-identical per-tick digests)" <<'STEP'
result-tools/bin/resident_proof result-guest/share/cube.elf determinism
STEP

step -t 600 "flowrv_differential guest (the resident guest bit-identical to the reference interpreter)" <<'STEP'
result-tools/bin/flowrv_differential guest result-guest/share/cube.elf
STEP

step -t 600 "flowrv_differential fenv (at most 1 host fenv call per 1000 guest instructions)" <<'STEP'
result-tools/bin/flowrv_differential fenv result-guest/share/cube.elf
STEP

step -t 600 "netphysd_steps_differential (a step of netphysd is what it was before it could be taken in parts)" <<'STEP'
result-tools/bin/netphysd_steps_differential result-guest/share/cube.elf fdbserver/netphys/tools/netphysd_steps_f734a880.txt
STEP

step -t 1800 "role_step_differential (the island authority steps the guest as netphysd does, and what a new holder keeps)" <<'STEP'
result-tools/bin/role_step_differential result-guest/share/cube.elf "$(sha256sum result-guest/share/cube.elf | cut -d " " -f 1)"
STEP

step -t 1800 "carried_cube_proof (a cube is at the hand that carries it for a minute at 4 and 6 m/s)" <<'STEP'
result-tools/bin/carried_cube_proof result-guest/share/cube.elf
STEP

step -t 600 "island_machine_proof (a cube or a world too many is refused, and a late world is made up for)" <<'STEP'
result-tools/bin/island_machine_proof result-guest/share/cube.elf
STEP

step -t 600 "resident_proof broadcast (a tick's frames come from memory and dead-reckon onto the island's path)" <<'STEP'
result-tools/bin/resident_proof result-guest/share/cube.elf broadcast
STEP

step -t 600 "resident_proof hold lease (a released or silent hold lets its cube fall)" <<'STEP'
result-tools/bin/resident_proof result-guest/share/cube.elf holdlease
STEP

step -t 600 "resident_proof release (a RELEASE hands back the controls with the hold)" <<'STEP'
result-tools/bin/resident_proof result-guest/share/cube.elf release
STEP

step -t 600 "resident_proof throw (a throw leaves the hand at the velocity its pushes carry)" <<'STEP'
result-tools/bin/resident_proof result-guest/share/cube.elf throw
STEP

# Runs even when a step above failed, so one run reports every resident gate.
step -a -t 600 "resident_proof holdsample (a thinned hand stream drives the cube along the every-tick path)" <<'STEP'
result-tools/bin/resident_proof result-guest/share/cube.elf holdsample
STEP

step -a -t 600 "flowrv_kanren_differential gate (the resident guest as microKanren rules, bit-identical to FlowRV)" <<'STEP'
result-tools/bin/flowrv_kanren_differential result-guest/share/cube.elf gate 300
STEP

step -a -t 600 "flowrv_kanren_differential control (a swapped branch and ADD-as-SUB in the rules must diverge)" <<'STEP'
result-tools/bin/flowrv_kanren_differential result-guest/share/cube.elf control 300
STEP

step -a -t 600 "resident_proof holdfeed (netphysd feeds each push as a sample; a ghost replays it and takes over)" <<'STEP'
result-tools/bin/resident_proof result-guest/share/cube.elf holdfeed
STEP

step -a -t 600 "resident_proof heldframes (a held cube's frames carry its hand's velocity, with no spike at a push)" <<'STEP'
result-tools/bin/resident_proof result-guest/share/cube.elf heldframes
STEP

step -a -t 600 "resident_proof spin (a prop's frame carries its angular velocity)" <<'STEP'
result-tools/bin/resident_proof result-guest/share/cube.elf spin
STEP

step -a -t 600 "resident_proof holdinsolver (a knock on a held cube decays over ticks; the cube follows the hand)" <<'STEP'
result-tools/bin/resident_proof result-guest/share/cube.elf holdinsolver
STEP

# Last, and run even when a step above failed, so one run reports the feed's gate and the resident ones.
step -a "people_delivery_proof (24 and 64 people all arrive from a busy host; two planted controls)" <<'STEP'
result-tools/bin/people_delivery_proof
STEP
step -a "space_feed_proof" <<'STEP'
result-tools/bin/space_feed_proof fdbserver/netphys/tools/heartbeat_golden.csv
STEP

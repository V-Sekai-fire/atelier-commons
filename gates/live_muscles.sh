#!/usr/bin/env bash
# live_muscles -- the activations shown for the wearer's muscles give the motion's torques and leave the avatar's pose alone, with planted controls; the simulated body stays a known failure
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "Build the library for Windows and Linux, and its test" <<'STEP'
nix build --print-build-logs .#client_live_muscles -o "$WORK/muscles"
nix build --print-build-logs .#client_motion_matching -o "$WORK/walk"
for licence in LICENSE.mujoco.txt THIRD_PARTY_NOTICES.mujoco.txt LICENSE.ms_human_700.txt; do
	test -s "$WORK/muscles/client/licenses/$licence"
done
STEP

# The skeleton and its motions are not in the repository and no flake output has them, so a desk brings its own.
step "The desk has the skeleton and its motions" <<'STEP'
data="${LIVE_MUSCLES_DATA:-$ROOT/client/live_muscles/built}"
for file in body.mjb muscle_motions.bin; do
	if [ ! -s "$data/$file" ]; then
		echo "missing: $data/$file. Name the directory that has it in LIVE_MUSCLES_DATA."
		exit 1
	fi
done
echo "$data" >"$WORK/data"
STEP

step "They stay out of the repository" <<'STEP'
if git ls-files client | grep -E '\.mjb$|muscle_motions'; then
	echo "the skeleton or its motions are tracked"
	exit 1
fi
STEP

step -t 1800 "What is shown is right, every control fails, and the simulated body is not passed as calm" <<'STEP'
data="$(cat "$WORK/data")"
"$WORK/muscles/bin/live_body_test" "$data/body.mjb" "$data/muscle_motions.bin" "$WORK/walk/client/walk.clips" | tee "$WORK/test.log"
grep -q '^KNOWN FAILURE: the simulated body is not calm; it stays off' "$WORK/test.log"
# While it is not calm nothing may turn it on by itself.
grep -q 'simulate{ false }' client/live_muscles/native/live_body.h
grep -q '^var simulate := false' client/live_muscles/live_muscles.gd
grep -q 'get("muscles-simulate", "0")' client/cube_sandbox/cube_sandbox_config.gd
STEP

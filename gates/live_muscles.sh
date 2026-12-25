#!/usr/bin/env bash
# live_muscles -- the activations shown for the wearer's muscles give the motion's torques and leave the avatar's pose alone, with planted controls; the simulated body stays a known failure
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "Build the libraries, the skeleton and its motions from their pinned sources" <<'STEP'
nix build --print-build-logs .#client_live_muscles -o "$WORK/muscles"
nix build --print-build-logs .#client_motion_matching -o "$WORK/walk"
cat "$WORK/muscles/made.txt"
grep -q '^MOTIONS fit$' "$WORK/muscles/made.txt"
STEP

step "The licences go with the files" <<'STEP'
for licence in LICENSE.mujoco.txt THIRD_PARTY_NOTICES.mujoco.txt LICENSE.ms_human_700.txt LICENSES_OF_THE_MUSCLES.md \
	LICENSES_OF_THE_CLIPS.md CITATION.interactor-motion-matching-guest.cff LICENSE_APACHE2.TXT LICENSE_MIT.TXT; do
	if [ ! -s "$WORK/muscles/client/licenses/$licence" ]; then
		echo "missing: $licence"
		exit 1
	fi
done
STEP

step "Control: motions with the feet exchanged do not fit" <<'STEP'
guest="$(nix build --no-link --print-out-paths .#client_motion_matching.guest)"
if "$WORK/muscles/bin/make_motions" --exchange "$WORK/muscles/client/body.mjb" "$WORK/exchanged.bin" \
	"$guest/data/kimodo-locomotion/idle" "$guest/data/kimodo-locomotion/walk" >"$WORK/exchanged.txt"; then
	cat "$WORK/exchanged.txt"
	echo "exchanged feet pass"
	exit 1
fi
grep -q '^MOTIONS do not fit$' "$WORK/exchanged.txt"
STEP

step -t 1800 "What is shown is right, every control fails, and the simulated body is not passed as calm" <<'STEP'
"$WORK/muscles/bin/live_body_test" "$WORK/muscles/client/body.mjb" "$WORK/muscles/client/muscle_motions.bin" \
	"$WORK/walk/client/walk.clips" | tee "$WORK/test.log"
grep -q '^KNOWN FAILURE: the simulated body is not calm; it stays off' "$WORK/test.log"
# While it is not calm nothing may turn it on by itself.
grep -q 'simulate{ false }' client/live_muscles/native/live_body.h
grep -q '^var simulate := false' client/live_muscles/live_muscles.gd
grep -q 'get("muscles-simulate", "0")' client/cube_sandbox/cube_sandbox_config.gd
STEP

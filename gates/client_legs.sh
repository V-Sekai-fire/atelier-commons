#!/usr/bin/env bash
# client_legs -- the hips and legs of an avatar against limits, on the pinned Windows engine from a WSL desk: the feet that stand, the bones' lengths, the matcher against its own repository's test, and the cost for eight people, with planted controls
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "The desk runs Windows programs" <<'STEP'
if ! command -v cmd.exe >/dev/null || ! (cd /mnt/c && cmd.exe /c exit 0); then
	echo "missing: WSL with Windows interop. The client's engine (.#client-engine-custom-windows) is built for Windows only."
	exit 1
fi
local_data="$(cd /mnt/c && cmd.exe /c 'echo %LOCALAPPDATA%' 2>/dev/null | tr -d '\r\n')"
mktemp -d "$(wslpath -u "$local_data")/Temp/client-legs.XXXXXX" >"$WORK/copy"
STEP

step "Build the matcher and its clips, and run its own test on them" <<'STEP'
nix build --max-jobs 1 --cores 2 '.#client_motion_matching' -o "$WORK/matcher"
cat "$WORK/matcher/packed.txt"
# Its cases that want clips for a belly crawl and a long jump fail: the walk has none. Its TRACE lines are what is wanted.
"$WORK/matcher/bin/mm_core_test" "$WORK/matcher/unpacked" >"$WORK/traces.txt" || true
grep -c '^TRACE ' "$WORK/traces.txt"
STEP

step "The same feet stand and go in the same steps of the world for every viewer; with a step in every drawn frame they do not" <<'STEP'
"$WORK/matcher/bin/legs_rate_test" "$WORK/matcher/client/walk.clips"
if "$WORK/matcher/bin/legs_rate_test" "$WORK/matcher/client/walk.clips" --per-frame >"$WORK/per_frame.log"; then
	echo "NOT CAUGHT  steps at the frame rate"
	exit 1
fi
echo "caught  steps at the frame rate: $(grep -m1 'then others' "$WORK/per_frame.log")"
STEP

step "Fetch the pinned engine, copy the client and import it" <<'STEP'
copy="$(cat "$WORK/copy")"
nix build '.#client-engine-custom-windows' -o "$WORK/engine"
mkdir "$copy/engine"
cp -L "$WORK"/engine/*.exe "$copy/engine/"
git ls-files -z client | tar --null -T - -c | tar -x -C "$copy"
mkdir -p "$copy/client/motion_matching/built"
cp -rL --no-preserve=mode "$WORK"/matcher/client/. "$copy/client/motion_matching/built/"
cp -rL --no-preserve=mode "$WORK/matcher/unpacked" "$WORK/traces.txt" "$copy/"
cd "$copy/client"
if ! ../engine/godot.windows.editor.double.x86_64.console.exe --headless --path . --import >"$WORK/import.log" 2>&1; then
	tail -40 "$WORK/import.log"
	exit 1
fi
STEP

step "The matcher is the one of its repository; with its clips shuffled it is not" <<'STEP'
copy="$(cat "$WORK/copy")"
cd "$copy/client"
same() {
	../engine/godot.windows.editor.double.x86_64.console.exe --headless --path . \
		--script res://tests/motion_matching/same_controller_test.gd -- --clips=../unpacked --against=../traces.txt "$@"
}
same
if same --shuffled >"$WORK/shuffled.log"; then
	echo "NOT CAUGHT  shuffled clips"
	exit 1
fi
echo "caught  shuffled clips: $(grep SAME_CONTROLLER "$WORK/shuffled.log")"
STEP

step -t 900 "In the engine too every viewer sees the same steps, and one with another clock does not" <<'STEP'
cd "$(cat "$WORK/copy")/client"
../engine/godot.windows.editor.double.x86_64.console.exe --headless --path . --script res://tests/motion_matching/same_steps_test.gd
STEP

# AVATARS: files of avatars to walk, with spaces between; without it the desk's own (client/tools/fetch_mire_avatar.gd).
step -t 1800 "Legs hold their limits at 72, 90 and 144 uneven frames a second, and each control does not" <<'STEP'
cd "$(cat "$WORK/copy")/client"
legs() {
	../engine/godot.windows.editor.double.x86_64.console.exe --headless --path . --script res://tests/motion_matching/legs_test.gd -- "$@"
}
for avatar in ${AVATARS:-default}; do
	for rate in 72 90 144; do
		legs --rate="$rate" $([ "$avatar" = default ] || echo "--avatar=$(wslpath -m "$avatar")")
	done
done
for control in planting floor swapped stretch; do
	if legs --rate=90 --control="$control" >"$WORK/control.log" || ! grep -q '^  FAIL ' "$WORK/control.log"; then
		echo "NOT CAUGHT  $control"
		cat "$WORK/control.log"
		exit 1
	fi
	echo "caught  $control: $(grep -m1 '^  FAIL ' "$WORK/control.log")"
done
STEP

step -t 600 "Eight people cost less than their share of a frame" <<'STEP'
cd "$(cat "$WORK/copy")/client"
../engine/godot.windows.editor.double.x86_64.console.exe --headless --path . --script res://tests/motion_matching/people_walk_test.gd
STEP

if [ -s "$WORK/copy" ] && [ "${#GATE_FAILED[@]}" = 0 ]; then
	rm -rf "$(cat "$WORK/copy")"
elif [ -s "$WORK/copy" ]; then
	echo "the copy is kept in $(cat "$WORK/copy")"
fi

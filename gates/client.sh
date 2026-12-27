#!/usr/bin/env bash
# client -- the checks of the Godot client that need no server and no headset, on its pinned Windows engine from a WSL desk, with planted controls
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# A Linux desk has no Windows programs, but the checks that need no custom module still run on the
# stock engine: run those here, and let the Windows path below run the rest on a WSL desk.
if ! command -v cmd.exe >/dev/null; then
  step "stock-engine client checks" <<'STEP'
nix build --print-build-logs nixpkgs#godot -o result-godot
for check in drawing_oracle motion_predict dead_reckoning jitter_buffer round_trip session_hello party_schedule party_beacon featuring arm_calibration vrm_capsule tapered_capsule joint_display desktop_source command_packets people_in_sight; do
  GODOT="$(pwd)/result-godot/bin/godot" ONLY="$check" client/desk/client_checks.sh || exit 1
done
STEP
  exit 0
fi

# The engine is published for Windows only, so this gate needs a desk that runs Windows programs: WSL with interop.
# It works in a copy on the Windows side, because the engine writes its import cache beside the project.
step "The desk runs Windows programs" <<'STEP'
if ! command -v cmd.exe >/dev/null || ! (cd /mnt/c && cmd.exe /c exit 0); then
	echo "missing: WSL with Windows interop. The client's engine (.#client-engine-custom-windows) is built for Windows"
	echo "only, and the flake has no Linux build of it."
	exit 1
fi
local_data="$(cd /mnt/c && cmd.exe /c 'echo %LOCALAPPDATA%' 2>/dev/null | tr -d '\r\n')"
mktemp -d "$(wslpath -u "$local_data")/Temp/client-gate.XXXXXX" >"$WORK/copy"
STEP

step "Fetch the pinned engine and copy the client" <<'STEP'
copy="$(cat "$WORK/copy")"
nix build '.#client-engine-custom-windows' -o "$WORK/engine"
mkdir "$copy/engine"
cp -L "$WORK"/engine/*.exe "$copy/engine/"
git ls-files -z client layers/vsekaiCommons/design | tar --null -T - -c | tar -x -C "$copy"
STEP

step -t 1200 "Import the project" <<'STEP'
cd "$(cat "$WORK/copy")/client"
if ! ../engine/godot.windows.editor.double.x86_64.console.exe --headless --path . --import >"$WORK/import.log" 2>&1; then
	tail -40 "$WORK/import.log"
	exit 1
fi
STEP

# The avatar checks use the avatar in the desk's own cache (client/tools/fetch_mire_avatar.gd). Without one they say
# they are skipped, and the line below counts them.
step -t 3600 "Every check that needs no server" <<'STEP'
cd "$(cat "$WORK/copy")/client"
TMPDIR="$WORK" GODOT=../engine/godot.windows.editor.double.x86_64.console.exe bash desk/client_checks.sh | tee "$WORK/checks.log"
echo "$(grep -c '^ok ' "$WORK/checks.log") ok, $(grep -c SKIPPED "$WORK/checks.log" || true) of them skipped for want of an avatar"
STEP

step -t 1800 "Controls: a defect planted in the client fails the check that is there for it" <<'STEP'
cd "$(cat "$WORK/copy")/client"
plant() { # what, the check, file, sed expression
	cp "$3" "$WORK/kept"
	sed -i -E "$4" "$3"
	if cmp -s "$3" "$WORK/kept"; then
		echo "control: $1: the copy was not changed"
		exit 1
	fi
	if TMPDIR="$WORK" ONLY="$2" GODOT=../engine/godot.windows.editor.double.x86_64.console.exe \
		bash desk/client_checks.sh >"$WORK/planted.log"; then
		echo "NOT CAUGHT  $1"
		exit 1
	fi
	cp "$WORK/kept" "$3"
	grep -E "^FAIL  $2 .*_FAIL" "$WORK/planted.log" >"$WORK/named.log" || { echo "NOT NAMED  $1"; cat "$WORK/planted.log"; exit 1; }
	echo "caught  $1: $(head -1 "$WORK/named.log")"
}
plant "a peer nobody draws" peer_bodies cube_sandbox/peer_bodies.gd 's/if player == p_self or player == left_out:/if player == p_self or player == 203:/'
plant "a moved field of a part" player_packets cube_sandbox/player_packets.gd 's/^(const PART_HEAD := )1/\12/'
plant "a person who stays cubes on the tick" people_session cube_sandbox/player_on_tick.gd 's/^\tup = true/\tup = false/'
plant "labels placed by the overview camera" people_session cube_sandbox/cube_sandbox.gd 's/return overview if eyes == null or overview.current else eyes/return overview/'
STEP

if [ -s "$WORK/copy" ] && [ "${#GATE_FAILED[@]}" = 0 ]; then
	rm -rf "$(cat "$WORK/copy")"
elif [ -s "$WORK/copy" ]; then
	echo "the copy is kept in $(cat "$WORK/copy")"
fi

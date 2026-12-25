#!/usr/bin/env bash
# avbd_hair -- the client's hair: its solver library and Mire's hair file build, and with an engine at hand the hair on a skeleton goes where the page's does, with planted controls
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# That the solver's C++ gives the page's bits, the hair's frames included, is gates/avbd_core.sh, which needs no engine.
step -t 3600 "Build the library for Linux and Windows (.#avbd_hair)" <<'STEP'
nix build --print-build-logs '.#avbd_hair' -o "$WORK/hair"
STEP

step -t 1200 "Make Mire's hair from her pinned file, twice the same (.#mire_hair)" <<'STEP'
nix build --print-build-logs '.#mire_hair' -o "$WORK/mire"
grep -q 'TERMS AND CONDITIONS' "$WORK/mire/LICENSE.txt"
head -c 4000 "$WORK/mire/VRM_mire.strands" | grep -qa 'https://www.apache.org/licenses/LICENSE-2.0'
STEP

step "Control: another avatar than the pinned one is refused" <<'STEP'
{ cat "$WORK/mire/VRM_mire.vrm"; echo; } >"$WORK/other.vrm"
sum="$(sed -n 's/^const MIRE_SHA256 := "\(.*\)"$/\1/p' client/cube_sandbox/avatar_cache.gd)"
read_it() {
	nix shell --inputs-from . nixpkgs#nodejs --command node --input-type=module \
		-e 'const {read_mire}=await import(process.cwd()+"/client/tools/read_mire_hair.mjs");console.log(read_mire(process.argv[1],process.argv[2]).license)' "$1" "$sum"
}
read_it "$WORK/mire/VRM_mire.vrm" | grep -x 'https://www.apache.org/licenses/LICENSE-2.0'
if read_it "$WORK/other.vrm" >"$WORK/other.log" 2>&1; then
	echo "CONTROL PASSED (it must not): another avatar was read"
	exit 1
fi
grep 'is not the avatar of' "$WORK/other.log"
STEP

# The engine is published for Windows only.
if ! command -v cmd.exe >/dev/null || ! (cd /mnt/c && cmd.exe /c exit 0) >/dev/null 2>&1; then
	echo "NOT RUN: the hair on a skeleton in the engine (no Windows desk here to run it on)"
	exit
fi

step -t 1800 "In the engine: the hair on a skeleton is the page's, and avatars put it on" <<'STEP'
local_data="$(cd /mnt/c && cmd.exe /c 'echo %LOCALAPPDATA%' 2>/dev/null | tr -d '\r\n')"
copy="$(mktemp -d "$(wslpath -u "$local_data")/Temp/avbd-hair.XXXXXX")"
trap 'rm -rf "$copy"' EXIT
nix build '.#client-engine-custom-windows' -o "$WORK/engine"
git ls-files -z client | tar --null -T - -c | tar -x -C "$copy"
cp -L "$WORK"/engine/*.exe "$copy/"
cp -L --no-preserve=mode "$WORK/hair"/avbd.* "$copy/client/avbd_hair/native/"
nix shell --inputs-from . nixpkgs#nodejs --command node editor/tests/physics/hang_tape.mjs "$copy/client/ball.tape"
cd "$copy/client"
for check in parity_test wear_test; do
	timeout 600 ../godot.windows.editor.double.x86_64.console.exe --headless --path . --script "res://tests/avbd_hair/$check.gd" -- ball.tape | tr -d '\r' | tee "$WORK/$check.log"
	grep -qx 'AVBD_HAIR PASS' "$WORK/$check.log"
	! grep -q '^FAIL' "$WORK/$check.log"
done
test "$(grep -c '^PASS control' "$WORK/parity_test.log")" = 3
test "$(grep -c '^PASS control' "$WORK/wear_test.log")" = 3
STEP

#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
# make_test_package.sh DESTINATION -- a folder and a zip of the client with a world of its own, for a Windows computer
# with nothing installed: the server programs, the engine, the client of HEAD, an avatar and the licences.
# Run it as `nix run .#test-package -- DESTINATION`. FDB_WINDOWS names server programs that are already built;
# AVATAR names a copy of Mire that is already here.
set -euo pipefail
destination="${1:?name the folder to make the package in}"
root="$(git rev-parse --show-toplevel)"
here="$root/client/desk/test_package"
name=V-Sekai-Commons-Test
build() { nix build --no-link --print-out-paths "$root#$1"; }
server="${FDB_WINDOWS:-$(build fdb-windows)}"
engine="$(build client-engine-custom-windows)"
guest="$(build avbd-guest)"
avatar_commit=cc9e4fb76fc523aaa5d26a09facb485f4833c24f
avatar_sha=f55383a06b98bdd5f9858fd5eaf562d0e393badfe50744c7be991e2b911dd485

mkdir -p "$destination"
package="$destination/$name"
[ ! -e "$package" ] || { echo "$package is already there" >&2; exit 1; }
mkdir -p "$package"/{server,engine,avatar,licences/server}

cp -L --no-preserve=mode "$server"/bin/{fdbserver.exe,fdbcli.exe,netphysd.exe,seed.exe,fdb_c.dll} "$guest/share/cube.elf" "$package/server/"
cp -L --no-preserve=mode "$engine"/*.exe "$package/engine/"
tar -xzf "$engine/windows-editor-double.licences.tar.gz" -C "$package/licences"
mv "$package/licences/licences" "$package/licences/engine"
cp "$here"/licences/*.txt "$package/licences/server/"
cp "$root/contrib/blake3/LICENSE" "$package/licences/server/BLAKE3.txt"
for library in mbedtls picoquic picotls; do
	cp "$root/contrib/fz/thirdparty/$library/$library/LICENSE" "$package/licences/server/$library.txt"
done
cp "$root/guests/avbd/LICENSE" "$package/licences/server/physics-guest.txt"

# The client as committed, without the desk's scripts, its long documents and every check but the one the package runs.
git -C "$root" archive HEAD client | tar -x -C "$package" --exclude='client/desk' --exclude='client/design' \
	--exclude='client/*.md' --exclude='client/export_presets.cfg' --exclude='client/tests'
git -C "$root" archive HEAD client/tests/cube_sandbox/play_through.gd | tar -x -C "$package"

if [ -n "${AVATAR:-}" ]; then
	cp --no-preserve=mode "$AVATAR" "$package/avatar/VRM_mire.vrm"
else
	curl -sfL -o "$package/avatar/VRM_mire.vrm" \
		"https://raw.githubusercontent.com/chibifire-stages/character-mire/$avatar_commit/vsk_default/scenes/test/mire/VRM_mire.vrm"
fi
echo "$avatar_sha  $package/avatar/VRM_mire.vrm" | sha256sum --check --quiet
cp "$root/client/tools/MIRE_NOTICE.txt" "$package/avatar/"
for file in LICENSE CITATION.cff; do
	curl -sfL -o "$package/avatar/$file" "https://raw.githubusercontent.com/chibifire-stages/character-mille-mire-feuille/main/$file"
done

crlf() { sed 's/\r$//; s/$/\r/' "$1" > "$2"; }
for file in "READ ME FIRST.txt" "MY NOTES.txt" run.ps1; do crlf "$here/$file" "$package/$file"; done
starter() { # file name, mode, what follows
	printf '@echo off\r\npowershell -NoProfile -ExecutionPolicy Bypass -File "%%~dp0run.ps1" -Mode %s\r\n%s\r\n' "$2" "$3" > "$package/$1.cmd"
}
starter "1 Check this computer" check pause
starter "2 Start in a headset" headset 'if errorlevel 1 pause'
starter "3 Start on the desktop" desktop 'if errorlevel 1 pause'
starter "Stop everything" stop pause
printf 'Client          %s\r\nEngine          %s\r\nPhysics guest   %s\r\nAvatar          character-mire %s\r\n' \
	"$(git -C "$root" rev-parse --short=8 HEAD)" "$(basename "$engine" | sed 's/.*-windows-//')" \
	"$(basename "$guest" | sed 's/.*-//')" "${avatar_commit:0:8}" > "$package/VERSIONS.txt"
(cd "$package" && find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS)

# Nothing of the desk may leave with it: its paths, its accounts, or a repository that is not public.
# The compilers' public build machines (/home/runner) and OpenXR's /input/home are not the desk's.
private='(?<!input)/home/(?!runner/)[a-z]|Users[\\/][a-z]+\.[a-z]+|x-access-token|ghs_[A-Za-z0-9]{8}'
if grep -rlaP "$private" "$package"; then echo "private text in the files above" >&2; exit 1; fi
if grep -vE '^(#|\s*$|the desk|operator)' "$root/gates/scripts/documentation_names.txt" | tr -d '\r' \
	| grep -rlFf - "$package" --include='*.txt' --include='*.ps1' --include='*.gd' --include='*.godot'; then
	echo "a private name in the files above" >&2
	exit 1
fi
(cd "$destination" && rm -f "$name.zip" && zip -qr -9 "$name.zip" "$name")
sha256sum "$destination/$name.zip"

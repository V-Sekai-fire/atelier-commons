#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
# NEVER RUN. A film of 17 s of Mire before and now, from the front, the side and behind, and stills of skirt and side bangs
# from near. Only the step `assemble` was tried. It needs a window and the graphics card; it touches no headset. In Git Bash:
#   mire_before_and_now.sh assemble|headless|film WORK [ENGINE AUTHOR NEW BUILT HAIR]
# WORK    a folder for the project and the pictures, outside the tree
# ENGINE  the client's engine, its console program
# AUTHOR  VRM_mire.vrm as fetched; NEW  mire_springs.vrm
# BUILT   motion_matching/built of `nix run .#client_motion_matching_write`
# HAIR    avbd.windows.x86_64.dll of ../../avbd_hair/native/build_windows.ps1
# The project is the client at f39d245f, which has legs and the PuzzleBoard floor, with this branch's springs in it.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd) client=$(cd "$here/../.." && pwd) step=$1 work=$2
project=$work/project/client
if [ "$step" != assemble ]; then
	engine=$3 author=$4 new=$5 built=$6 hair=$7
	sum=$(sha256sum < "$new" | cut -d' ' -f1)
	# This one's skirt stands up when she sits (../../README.md, "Where Mire and Maro stand").
	[ "$sum" != 1ee0cc23ead6b995d0d68c3bd735f88112283692a1d3baf9778d1f4212ba90fe ] || { echo "that file is not for a film"; exit 1; }
	grep -q "MIRE_SPRINGS_SHA256 := \"$sum\"" "$client/cube_sandbox/avatar_cache.gd" || { echo "$new is not the file that avatar_cache.gd names"; exit 1; }
fi
rm -rf "$work/project" && mkdir -p "$work/project" "$work/out"
git -C "$client/.." archive f39d245f client | tar -x -C "$work/project"
patch -s -p1 -d "$work/project" < "$here/avatar.patch"
cp -r "$client/avbd_hair" "$project/"
cp "$client"/cube_sandbox/{avatar_cache,avatar_recipe,skirt,spring_chains,twist_constraints}.gd "$project/cube_sandbox/"
cp "$client/addons/vrm/node_constraint/bone_node_constraint.gd" "$project/addons/vrm/node_constraint/"
cp "$here/compare_film.gd" "$project/tests/motion_matching/"
if [ "$step" = assemble ]; then exit 0; fi
mkdir -p "$project/motion_matching/built" && cp "$built"/* "$project/motion_matching/built/"
cp "$hair" "$project/avbd_hair/native/"
# avatar.patch adds springs in memory to a file of this name alone.
cp "$author" "$work/mire.vrm"
run() { (cd "$project" && timeout 590 cmd //c start "" //b //wait //low //affinity 3 "$(cygpath -w "$engine")" --xr-mode off --path . "$@"); }
run --headless --import
look=(--headless)
[ "$step" = headless ] || look=(--position -4000,100 --resolution 1920x1080 --write-movie "$(cygpath -m "$work/out/film.avi")")
run "${look[@]}" --fixed-fps 60 --script res://tests/motion_matching/compare_film.gd -- --old="$(cygpath -m "$work/mire.vrm")" --new="$(cygpath -m "$new")" --out="$(cygpath -m "$work/out")" --hair=springs
[ "$step" = headless ] || ffmpeg -loglevel error -y -threads 2 -i "$work/out/film.avi" -c:v libx264 -crf 18 -pix_fmt yuv420p "$work/out/mire_before_and_now.mp4"

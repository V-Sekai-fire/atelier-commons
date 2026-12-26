# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
# What walks the legs of the client's avatars: the controller of V-Sekai-fire/interactor-motion-matching-guest at a
# pinned commit, compiled as it is into an engine extension for Windows and Linux, and those of its clips that the walk
# needs, in one file. bin/ has the pinned repository's own test for both systems, and that of the legs'
# steps, which needs no engine; unpacked/ has the clips the first runs on.
#   nix run .#client_motion_matching_write    puts the files where the client loads them from
{ lib, stdenv, fetchFromGitHub, fetchurl, llvmMingw }:
let
  guest = fetchFromGitHub {
    owner = "V-Sekai-fire";
    repo = "interactor-motion-matching-guest";
    rev = "2ec81273d0f361df4c03240e0388394ac6c3c4d7";
    hash = "sha256-dbPlj5twSVob77zjfFjI6ukYiVL2pcZaORQPgMXNrqI=";
  };
  # The engine's own C interface, as godot-cpp 4.5 carries it (MIT). Later engines keep every function of it.
  engineInterface = fetchurl {
    url = "https://raw.githubusercontent.com/godotengine/godot-cpp/e83fd0904c13356ed1d4c3d09f8bb9132bdc6b77/gdextension/gdextension_interface.h";
    hash = "sha256-pArE/KD1JpEL0OavxtpsFp9QgByE1OKcTOKJHK3HtVA=";
  };
  # Standing, walking every way, turning, jogging, running and crouching. The test sorts clips by name, and a clip is
  # known by its place, so these are in that order.
  # Left out, because the matcher took them where they do not belong: running clips that go at a walk (run_left,
  # run_right, run_steady, jog_long, jog_left), clips of many things (crouching_1, crouch_down_up,
  # walk_zigzag, turn_around), and those that step sideways with one leg across the other (strafe_, diag_).
  clips = lib.sort lib.lessThan (map (name: "kimodo-locomotion/${name}") [
    "crouch_idle" "crouch_walk" "crouch_walk_left" "crouch_walk_right" "deep_crouch_walk"
    "idle" "jog" "jog_right" "run_to_walk" "start_run" "start_walk" "stop_run" "stop_walk"
    "turn_left" "turn_right" "walk" "walk_back" "walk_circle_left" "walk_circle_right"
    "walk_left" "walk_right" "walk_slow" "walk_to_run"
  ] ++ map (name: "o3de-motionmatching/${name}") [ "turn_on_spot_1" "walk_1" "walk_stop_turn_1" ]);
in
stdenv.mkDerivation {
  name = "client_motion_matching";
  passthru = { inherit guest clips; }; # client/nix/live_muscles.nix puts the same clips on the skeleton of the muscles
  src = ../motion_matching/native;
  dontConfigure = true;
  buildPhase = ''
    runHook preBuild
    cp ${engineInterface} gdextension_interface.h
    # No fused multiply-add, as the pinned repository builds its own test.
    flags="-std=c++20 -O2 -ffp-contract=off -I. -I${guest} -I${guest}/src"
    windows=${llvmMingw}/bin/x86_64-w64-mingw32-clang++
    $CXX $flags -fPIC -shared -fvisibility=hidden -static-libstdc++ -static-libgcc motion_matching_extension.cpp -o motion_matching.linux.x86_64.so
    $windows $flags -shared -static motion_matching_extension.cpp -o motion_matching.windows.x86_64.dll
    mkdir bin
    $CXX $flags ${guest}/tests/mm_core_test.cpp -o bin/mm_core_test
    $windows $flags -static ${guest}/tests/mm_core_test.cpp -o bin/mm_core_test.exe
    $CXX $flags -pthread legs_rate_test.cpp -o bin/legs_rate_test
    $CXX $flags pack_clips.cpp -o pack_clips
    ./pack_clips walk.clips unpacked ${lib.concatMapStringsSep " " (clip: "${guest}/data/${clip}") clips} | tee packed.txt
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    install -Dm644 -t $out/client motion_matching.gdextension motion_matching.linux.x86_64.so motion_matching.windows.x86_64.dll walk.clips
    install -Dm644 -t $out/client/licenses ${guest}/data/o3de-motionmatching/LICENSE*
    install -Dm644 ${guest}/LICENSE $out/client/licenses/LICENSE.interactor-motion-matching-guest.txt
    install -Dm644 ${guest}/CITATION.cff $out/client/licenses/CITATION.interactor-motion-matching-guest.cff
    install -Dm644 -t $out/client/licenses LICENSES_OF_THE_CLIPS.md
    install -Dm644 packed.txt $out/packed.txt
    cp -r bin unpacked $out/
    runHook postInstall
  '';
}

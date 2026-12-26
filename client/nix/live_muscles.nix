# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
# What computes the wearer's 700 muscles (client/live_muscles): an engine extension for Windows and Linux on MuJoCo's own
# release libraries; the skeleton of the muscles, made from MS-Human-700; the walk's own clips put on that skeleton; the
# test of them all, and the licences. No part of the client loads it yet.
#   nix run .#client_live_muscles_write    puts the files where the client loads them from
{ lib, stdenv, fetchurl, fetchFromGitHub, autoPatchelfHook, unzip, llvmMingw, clientMotionMatching }:
let
  version = "3.4.0";
  release = name: hash: fetchurl {
    url = "https://github.com/google-deepmind/mujoco/releases/download/${version}/mujoco-${version}-${name}";
    inherit hash;
  };
  linuxRelease = release "linux-x86_64.tar.gz" "sha256-Ow5H2IgNoABbYf5eQ6TQWOtQl+bjukT0ojzitfqyJE0=";
  windowsRelease = release "windows-x86_64.zip" "sha256-SwctM1UMqbLBuuS1Kdm6ewXHnUNtuzb+pwUlR0yiKs4=";
  # Apache-2.0. The release has the notices of what is in it, and not the licence itself.
  mujocoLicense = fetchurl {
    url = "https://raw.githubusercontent.com/google-deepmind/mujoco/${version}/LICENSE";
    hash = "sha256-z8d0m5b2O9McPEK1xHG/dWgUBT6EfBDz6wA0F7xSPTA=";
  };
  # MS-Human-700, Apache-2.0, as the MuJoCo Menagerie has it.
  menagerie = fetchFromGitHub {
    owner = "google-deepmind";
    repo = "mujoco_menagerie";
    rev = "0b8773ab17a2472e819ac366cd9f73d4df352435";
    sparseCheckout = [ "ms_human_700" ];
    hash = "sha256-O/5O/yLrrZab00+SsIR48iwZbFoV42CK/CrQsyuJKMI=";
  };
  # The engine's own C interface, as godot-cpp 4.5 carries it (MIT). Later engines keep every function of it.
  engineInterface = fetchurl {
    url = "https://raw.githubusercontent.com/godotengine/godot-cpp/e83fd0904c13356ed1d4c3d09f8bb9132bdc6b77/gdextension/gdextension_interface.h";
    hash = "sha256-pArE/KD1JpEL0OavxtpsFp9QgByE1OKcTOKJHK3HtVA=";
  };
  clips = lib.concatMapStringsSep " " (clip: "${clientMotionMatching.guest}/data/${clip}") clientMotionMatching.clips;
in
stdenv.mkDerivation {
  name = "client_live_muscles";
  # live_body.h reads the walk's clips with motion_matching/native/clips.hpp.
  src = builtins.path {
    path = ./..;
    name = "live_muscles_source";
    filter = path: type: builtins.match ".*/client/(live_muscles|motion_matching)(/native(/[^/]*)?)?" path != null;
  };
  nativeBuildInputs = [ autoPatchelfHook unzip ];
  buildInputs = [ stdenv.cc.cc.lib ];
  dontConfigure = true;
  buildPhase = ''
    runHook preBuild
    tar -xzf ${linuxRelease} && mv mujoco-${version} mujoco
    # The names in the archive have backslashes, which unzip remarks on.
    unzip -q -j ${windowsRelease} 'bin*mujoco.dll' || true
    cp ${engineInterface} gdextension_interface.h
    cp ${../../contrib/blake3/blake3.h} blake3.h
    # The solver is all vectors: AVX2, which any computer that runs a headset has.
    flags="-std=c++20 -O3 -march=x86-64-v3 -ffp-contract=off -Wall -I. -Imujoco/include"
    link="-Lmujoco/lib -lmujoco -pthread"
    from=live_muscles/native
    muscles="$from/muscle_body.cpp $from/live_body.cpp"
    $CXX $flags -fPIC -shared -fvisibility=hidden $muscles $from/live_muscles_extension.cpp $link -Wl,-rpath,'$ORIGIN' \
      -o liblive_muscles.linux.x86_64.so
    ${llvmMingw}/bin/x86_64-w64-mingw32-clang++ $flags -shared -static $muscles $from/live_muscles_extension.cpp mujoco.dll \
      -o live_muscles.windows.x86_64.dll
    $CXX $flags $muscles $from/live_body_test.cpp $link -o live_body_test
    $CXX $flags $from/make_body.cpp $link -o make_body
    $CXX $flags $from/make_motions.cpp $link -o make_motions
    export LD_LIBRARY_PATH=$PWD/mujoco/lib:${stdenv.cc.cc.lib}/lib
    ./make_body ${menagerie}/ms_human_700/MS-Human-700.xml body.mjb | tee made.txt
    ./make_motions body.mjb muscle_motions.bin ${clips} | tee -a made.txt
    unset LD_LIBRARY_PATH
    runHook postBuild
  '';
  # Only the programs run here; the library for the client goes to other systems as it is.
  dontAutoPatchelf = true;
  installPhase = ''
    runHook preInstall
    install -Dm644 -t $out/client live_muscles/native/live_muscles.gdextension liblive_muscles.linux.x86_64.so \
      live_muscles.windows.x86_64.dll mujoco.dll mujoco/lib/libmujoco.so.${version} body.mjb muscle_motions.bin
    install -Dm644 ${mujocoLicense} $out/client/licenses/LICENSE.mujoco.txt
    install -Dm644 mujoco/THIRD_PARTY_NOTICES $out/client/licenses/THIRD_PARTY_NOTICES.mujoco.txt
    install -Dm644 ${menagerie}/ms_human_700/LICENSE $out/client/licenses/LICENSE.ms_human_700.txt
    install -Dm644 -t $out/client/licenses live_muscles/native/LICENSES_OF_THE_MUSCLES.md
    # Whose the clips are: the notices that the walk carries.
    cp --no-preserve=mode ${clientMotionMatching}/client/licenses/* $out/client/licenses/
    install -Dm644 made.txt $out/made.txt
    install -Dm755 -t $out/bin live_body_test make_body make_motions
    install -Dm644 mujoco/lib/libmujoco.so.${version} $out/lib/libmujoco.so.${version}
    runHook postInstall
  '';
  postFixup = ''
    addAutoPatchelfSearchPath $out/lib
    autoPatchelf $out/bin $out/lib
  '';
}

# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
# What computes the wearer's 700 muscles (client/live_muscles): an engine extension for Windows and Linux on MuJoCo's own
# release libraries, its test, and the licences. The skeleton (body.mjb) and its motions (muscle_motions.bin) are not
# built here: the motions are not for a package, and are put beside the library by hand.
#   nix run .#client_live_muscles_write    puts the library where the client loads it from
{ stdenv, fetchurl, autoPatchelfHook, unzip, llvmMingw }:
let
  version = "3.4.0";
  release = name: hash: fetchurl {
    url = "https://github.com/google-deepmind/mujoco/releases/download/${version}/mujoco-${version}-${name}";
    inherit hash;
  };
  linuxRelease = release "linux-x86_64.tar.gz" "sha256-SwctM1UMqbLBuuS1Kdm6ewXHnUNtuzb+pwUlR0yiKs4=";
  windowsRelease = release "windows-x86_64.zip" "sha256-Ow5H2IgNoABbYf5eQ6TQWOtQl+bjukT0ojzitfqyJE0=";
  # Apache-2.0. The release has the notices of what is in it, and not the licence itself.
  mujocoLicense = fetchurl {
    url = "https://raw.githubusercontent.com/google-deepmind/mujoco/${version}/LICENSE";
    hash = "sha256-z8d0m5b2O9McPEK1xHG/dWgUBT6EfBDz6wA0F7xSPTA=";
  };
  # Apache-2.0: MS-Human-700, of which the skeleton is made.
  skeletonLicense = fetchurl {
    url = "https://raw.githubusercontent.com/google-deepmind/mujoco_menagerie/0b8773ab17a2472e819ac366cd9f73d4df352435/ms_human_700/LICENSE";
    hash = "sha256-HrhfyXIkWY2tGFK11kg7vPCqhgh5DcxleloqdhrpyMY=";
  };
  # The engine's own C interface, as godot-cpp 4.5 carries it (MIT). Later engines keep every function of it.
  engineInterface = fetchurl {
    url = "https://raw.githubusercontent.com/godotengine/godot-cpp/e83fd0904c13356ed1d4c3d09f8bb9132bdc6b77/gdextension/gdextension_interface.h";
    hash = "sha256-pArE/KD1JpEL0OavxtpsFp9QgByE1OKcTOKJHK3HtVA=";
  };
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
    # The solver is all vectors: AVX2, which any computer that runs a headset has.
    flags="-std=c++20 -O3 -march=x86-64-v3 -ffp-contract=off -Wall -I. -Imujoco/include"
    muscles="live_muscles/native/muscle_body.cpp live_muscles/native/live_body.cpp"
    $CXX $flags -fPIC -shared -fvisibility=hidden $muscles live_muscles/native/live_muscles_extension.cpp \
      -Lmujoco/lib -lmujoco -Wl,-rpath,'$ORIGIN' -pthread -o liblive_muscles.linux.x86_64.so
    ${llvmMingw}/bin/x86_64-w64-mingw32-clang++ $flags -shared -static $muscles live_muscles/native/live_muscles_extension.cpp \
      mujoco.dll -o live_muscles.windows.x86_64.dll
    $CXX $flags $muscles live_muscles/native/live_body_test.cpp -Lmujoco/lib -lmujoco -pthread -o live_body_test
    runHook postBuild
  '';
  # Only the test runs here; the library for the client goes to other systems as it is.
  dontAutoPatchelf = true;
  installPhase = ''
    runHook preInstall
    install -Dm644 -t $out/client live_muscles/native/live_muscles.gdextension liblive_muscles.linux.x86_64.so \
      live_muscles.windows.x86_64.dll mujoco.dll
    install -Dm644 mujoco/lib/libmujoco.so.${version} $out/client/libmujoco.so.${version}
    install -Dm644 ${mujocoLicense} $out/client/licenses/LICENSE.mujoco.txt
    install -Dm644 mujoco/THIRD_PARTY_NOTICES $out/client/licenses/THIRD_PARTY_NOTICES.mujoco.txt
    install -Dm644 ${skeletonLicense} $out/client/licenses/LICENSE.ms_human_700.txt
    install -Dm755 -t $out/bin live_body_test
    install -Dm644 mujoco/lib/libmujoco.so.${version} $out/lib/libmujoco.so.${version}
    runHook postInstall
  '';
  postFixup = ''
    addAutoPatchelfSearchPath $out/lib
    autoPatchelf $out/bin $out/lib
  '';
}

# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
# Mire as a VRM 1.0 with springs and colliders in the file: ../tools/make_mire_vrm.mjs makes it from her author's file,
# which is fetched and stays as it is. The build makes it twice alike, holds it to the sum the client names, and has
# ../tools/check_springs.mjs play a person's moves through the client's own stepper.
{ lib, stdenv, fetchurl, nodejs }:
let
  cache = builtins.readFile ../cube_sandbox/avatar_cache.gd;
  constant = name: builtins.head (builtins.match ".*const ${name} := \"([^\"]*)\".*" cache);
  author = fetchurl { url = constant "MIRE_URL"; sha256 = constant "MIRE_SHA256"; };
in
stdenv.mkDerivation {
  name = "mire_springs";
  src = lib.fileset.toSource {
    root = ../..;
    fileset = lib.fileset.unions [
      ../tools/make_mire_vrm.mjs ../tools/vrm_file.mjs ../tools/vrm_one.mjs ../tools/body_colliders.mjs ../tools/hang_springs.mjs
      ../tools/check_springs.mjs ../tools/engine_walk.json ../tools/MIRE_NOTICE.txt ../cube_sandbox/avatar_cache.gd
      ../avbd_hair/native/spring_chains.hpp ../avbd_hair/native/spring_chains_replay.cpp ../../editor/LICENSES/Apache-2.0.txt
    ];
  };
  nativeBuildInputs = [ nodejs ];
  dontConfigure = true;
  buildPhase = ''
    node client/tools/make_mire_vrm.mjs ${author} mire_springs.vrm
    node client/tools/make_mire_vrm.mjs ${author} again.vrm >/dev/null
    cmp mire_springs.vrm again.vrm
    echo "${constant "MIRE_SPRINGS_SHA256"}  mire_springs.vrm" | sha256sum -c
    $CXX -std=c++20 -O3 -ffp-contract=off -Wall client/avbd_hair/native/spring_chains_replay.cpp -o spring_chains_replay
    node client/tools/check_springs.mjs ./spring_chains_replay mire_springs.vrm
  '';
  installPhase = ''
    install -Dm644 -t $out mire_springs.vrm client/tools/MIRE_NOTICE.txt
    install -Dm644 editor/LICENSES/Apache-2.0.txt $out/LICENSE.txt
  '';
}

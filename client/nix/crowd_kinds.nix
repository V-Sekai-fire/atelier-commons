# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
# What the client draws a crowd in, made here so that no player's machine has to: NAME.crowd of each avatar, with the
# licence it is under. The avatars are fetched from their pinned addresses and are not in the output themselves.
# nixpkgs' engine makes them, for it runs on Linux without a graphics card; the client's own reads what it writes.
{ lib, stdenvNoCC, fetchurl, godot }:
let
  cache = builtins.readFile ../cube_sandbox/avatar_cache.gd;
  constant = name: builtins.head (builtins.match ".*const ${name} := \"([^\"]*)\".*" cache);
  mire = fetchurl { url = constant "MIRE_URL"; sha256 = constant "MIRE_SHA256"; };
in
stdenvNoCC.mkDerivation {
  name = "client_crowd_kinds";
  src = lib.fileset.toSource {
    root = ../..;
    fileset = lib.fileset.unions [
      ../project.godot ../addons ../cube_sandbox ../crowd ../tools/bake_crowd_kinds.gd ../tools/MIRE_NOTICE.txt
      ../tests/crowd/crowd_baked_test.gd ../../editor/LICENSES/Apache-2.0.txt
    ];
  };
  nativeBuildInputs = [ godot ];
  dontConfigure = true;
  # A script that breaks leaves the engine running and its exit code as it was: hence the time, and what each prints.
  buildPhase = ''
    export HOME=$PWD/home
    mkdir -p "$HOME" baked
    cp ${mire} mire.vrm
    engine=$(ls ${godot}/bin/godot* | head -n 1)
    timeout 1200 "$engine" --headless --path client --import > import.log 2>&1 || true
    timeout 1200 "$engine" --headless --path client --script res://tools/bake_crowd_kinds.gd -- --out=$PWD/baked $PWD/mire.vrm | tee bake.log
    grep -x BAKE_CROWD_KINDS_PASS bake.log
  '';
  doCheck = true;
  checkPhase = ''
    timeout 1200 "$engine" --headless --path client --script res://tests/crowd/crowd_baked_test.gd -- --baked=$PWD/baked/mire.crowd | tee check.log
    grep -x CROWD_BAKED_TEST_PASS check.log
  '';
  installPhase = ''
    install -Dm644 -t $out baked/*.crowd client/tools/MIRE_NOTICE.txt check.log
    install -Dm644 editor/LICENSES/Apache-2.0.txt $out/LICENSE.txt
  '';
}

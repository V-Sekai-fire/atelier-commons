# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
# What the client draws a crowd in, made here so that no player's machine has to: NAME.crowd of each avatar, with the
# licence it is under. `avatars` are VRM files by name, of any kind of input; without it there is Mire, as her author
# made her, from her pinned address. They are not in the output themselves.
# nixpkgs' engine makes them, for it runs on Linux without a graphics card; the client's own reads what it writes.
{ lib, stdenvNoCC, fetchurl, godot, avatars ? null }:
let
  cache = builtins.readFile ../cube_sandbox/avatar_cache.gd;
  constant = name: builtins.head (builtins.match ".*const ${name} := \"([^\"]*)\".*" cache);
  kinds = if avatars != null then avatars else {
    mire = fetchurl { url = constant "MIRE_URL"; sha256 = constant "MIRE_SHA256"; };
  };
  names = builtins.attrNames kinds;
in
stdenvNoCC.mkDerivation {
  name = "client_crowd_kinds";
  src = lib.fileset.toSource {
    root = ../..;
    fileset = lib.fileset.unions [
      ../project.godot ../addons ../cube_sandbox ../crowd ../tools/bake_crowd_kinds.gd ../tools/MIRE_NOTICE.txt
      ../tests/crowd/crowd_baked_test.gd ../tests/crowd/crowd_outline_test.gd ../../editor/LICENSES/Apache-2.0.txt
    ];
  };
  nativeBuildInputs = [ godot ];
  dontConfigure = true;
  # A script that breaks leaves the engine running and its exit code as it was: hence the time, and what each prints.
  buildPhase = ''
    export HOME=$PWD/home
    mkdir -p "$HOME" avatars baked
    ${lib.concatMapStringsSep "\n    " (name: "cp ${kinds.${name}} avatars/${name}.vrm") names}
    engine=$(ls ${godot}/bin/godot* | head -n 1)
    timeout 1200 "$engine" --headless --path client --import > import.log 2>&1 || true
    timeout 1200 "$engine" --headless --path client --script res://tools/bake_crowd_kinds.gd -- --out=$PWD/baked $PWD/avatars/*.vrm | tee bake.log
    grep -x BAKE_CROWD_KINDS_PASS bake.log
  '';
  doCheck = true;
  checkPhase = ''
    timeout 1200 "$engine" --headless --path client --script res://tests/crowd/crowd_baked_test.gd -- --baked=${lib.concatMapStringsSep "," (name: "$PWD/baked/${name}.crowd") names} | tee check.log
    timeout 1200 "$engine" --headless --path client --script res://tests/crowd/crowd_outline_test.gd -- --baked=${lib.concatMapStringsSep "," (name: "$PWD/baked/${name}.crowd") names} | tee outline.log
    grep -x CROWD_BAKED_TEST_PASS check.log
    grep -x CROWD_OUTLINE_TEST_PASS outline.log
  '';
  installPhase = ''
    install -Dm644 -t $out baked/*.crowd client/tools/MIRE_NOTICE.txt check.log outline.log
    install -Dm644 editor/LICENSES/Apache-2.0.txt $out/LICENSE.txt
  '';
}

# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
# Mire with her moving hair: her own file, unchanged, from the pinned address, and beside it what
# ../tools/make_mire_hair.mjs makes of it, with the licence both are under. The client puts the hair on her because
# the two files lie next to each other under one name.
{ lib, stdenvNoCC, fetchurl, nodejs }:
let
  cache = builtins.readFile ../cube_sandbox/avatar_cache.gd;
  constant = name: builtins.head (builtins.match ".*const ${name} := \"([^\"]*)\".*" cache);
  avatar = fetchurl { url = constant "MIRE_URL"; sha256 = constant "MIRE_SHA256"; };
  # The version and the sum of ../../editor/package-lock.json: the editor's modules import it.
  three = (builtins.fromJSON (builtins.readFile ../../editor/package-lock.json)).packages."node_modules/three";
in
stdenvNoCC.mkDerivation {
  name = "mire_hair";
  src = lib.fileset.toSource {
    root = ../..;
    fileset = lib.fileset.unions [
      ../tools/make_mire_hair.mjs ../tools/read_mire_hair.mjs ../tools/MIRE_NOTICE.txt ../cube_sandbox/avatar_cache.gd
      ../../editor/package.json ../../editor/src ../../editor/LICENSES/Apache-2.0.txt
    ];
  };
  nativeBuildInputs = [ nodejs ];
  dontConfigure = true;
  buildPhase = ''
    mkdir -p editor/node_modules/three
    tar -xzf ${fetchurl { url = three.resolved; hash = three.integrity; }} -C editor/node_modules/three --strip-components=1
    cp ${avatar} VRM_mire.vrm
    node client/tools/make_mire_hair.mjs VRM_mire.vrm VRM_mire.strands
    node client/tools/make_mire_hair.mjs VRM_mire.vrm again.strands
    cmp VRM_mire.strands again.strands
  '';
  installPhase = ''
    install -Dm644 -t $out VRM_mire.vrm VRM_mire.strands client/tools/MIRE_NOTICE.txt
    install -Dm644 editor/LICENSES/Apache-2.0.txt $out/LICENSE.txt
  '';
}

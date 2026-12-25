# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
# The avatar the client wears when none is named: the VRM consortium's twist sample, unchanged, from the pinned address,
# with the notice of whose it is and under what terms.
{ stdenvNoCC, fetchurl }:
let
  cache = builtins.readFile ../cube_sandbox/avatar_cache.gd;
  constant = name: builtins.head (builtins.match ".*const ${name} := \"([^\"]*)\".*" cache);
in
stdenvNoCC.mkDerivation {
  name = "twist_sample";
  dontUnpack = true;
  installPhase = ''
    install -Dm644 ${fetchurl { url = constant "TWIST_SAMPLE_URL"; sha256 = constant "TWIST_SAMPLE_SHA256"; }} "$out/${constant "TWIST_SAMPLE_FILE"}"
    install -Dm644 ${../tools/VRM1_SAMPLES_NOTICE.txt} $out/VRM1_SAMPLES_NOTICE.txt
  '';
}

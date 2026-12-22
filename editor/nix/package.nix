# SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
# SPDX-License-Identifier: MIT
# One tree, three entry points: the static editor web server, the Companion
# and the MCP server. The editor's assets are built once here so the server
# and anything that reads them see the same files.
{
  lib
, stdenv
, buildNpmPackage
, makeWrapper
, nodejs_24
, source
}:

buildNpmPackage rec {
  pname = "atelier";
  version = "0.1.0";

  src = source;

  # npm ci resolves package-lock.json; the hash covers that locked tree.
  npmDepsHash = "sha256-rkbdPJIPzPZRM/tnmaqldAduYXVbfb3CKthH14VpQVM=";

  dontNpmBuild = true;

  buildPhase = ''
    runHook preBuild
    npm run build:web
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p $out/lib/atelier $out/bin
    cp -r . $out/lib/atelier
    chmod -R u+w $out/lib/atelier

    local bin="$out/bin"
    makeWrapper ${nodejs_24}/bin/node $bin/atelier-web \
      --add-flags "$out/lib/atelier/deploy/web.mjs"
    makeWrapper ${nodejs_24}/bin/node $bin/atelier-companion \
      --add-flags "$out/lib/atelier/companion/main.mjs"
    makeWrapper ${nodejs_24}/bin/node $bin/atelier-mcp \
      --add-flags "$out/lib/atelier/mcp/server.mjs"

    runHook postInstall
  '';

  meta = with lib; {
    description = "Shape, dress and animate 3D characters in the browser";
    homepage = "https://anime-atelier.chibifire.com/";
    license = licenses.mit;
    mainProgram = "atelier-web";
    platforms = platforms.linux ++ platforms.darwin;
  };
}

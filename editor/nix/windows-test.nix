# SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
# SPDX-License-Identifier: MIT
#
# Proton/Wine runner: exercises companion/install.mjs under a REAL Windows
# node.exe so process.platform is win32 and the %LOCALAPPDATA% release-root rule
# runs for real — the location the editor's generated command must match. Driven
# through Nix: Wine and a pinned Windows Node runtime come from here. Windows
# PowerShell under Wine 11 did not run out of the box, so the generated command's
# PowerShell is executed instead by the sealed `checks.companion-linux` under
# nixpkgs pwsh; this runner covers the installer side under genuine Windows.
#
# Not a sandboxed `nix flake check`: Wine's first-run prefix creation is not
# hermetic. Invoke on demand with `nix run .#companion-windows-test`.
{ pkgs, atelier }:
let
  # Pinned to the same archive the installer command verifies (see
  # src/platform/web/install-command.js runtime.win.x64).
  nodeWin = pkgs.fetchurl {
    url = "https://nodejs.org/dist/v24.24.0/node-v24.24.0-win-x64.zip";
    sha256 = "97cde0e6f2bfc44422cdb37ea507ca06f257b8bd70852ee532d44684e46561fc";
  };
  runner = pkgs.writeShellApplication {
    name = "companion-windows-test";
    runtimeInputs = [ pkgs.nodejs_24 pkgs.wine64 pkgs.unzip pkgs.coreutils ];
    text = ''
      set -euo pipefail
      work="$(mktemp -d)"
      trap 'wineserver -k >/dev/null 2>&1 || true; rm -rf "$work"' EXIT

      # A writable copy of the built tree (source + node_modules) for buildCli.
      cp -r ${atelier}/lib/atelier/. "$work/repo"
      chmod -R u+w "$work/repo"

      mkdir -p "$work/node-win"
      unzip -q ${nodeWin} -d "$work/node-win"
      export NODE_WIN="$work/node-win/node-v24.24.0-win-x64/node.exe"

      export WINEPREFIX="$work/wine" WINEARCH=win64 WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml="
      echo "Initialising Wine prefix (first run only)..."
      wineboot --init >/dev/null 2>&1 || true
      wineserver -w >/dev/null 2>&1 || true

      cd "$work/repo"
      exec node nix/windows-test/run.mjs
    '';
  };
in
{ inherit runner; }

# SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
# SPDX-License-Identifier: MIT
#
# Anime Atelier in Nix: a dev shell, the static editor and the Companion, plus
# a NixOS module that runs the editor and Companion as services. Node.js matches
# the version CI tests on; the README only promises 22.12 or newer, so the shell
# stays ahead of that floor.
{
  description = "Anime Atelier editor and Companion";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.05";

  outputs = { self, nixpkgs }:
    let
      inherit (nixpkgs) lib;
      systems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (
        system: f nixpkgs.legacyPackages.${system} system
      );

      # The whole tree, minus what a build regenerates or a checkout carries:
      # the web build writes output/, npm writes node_modules/, and the QA
      # scripts' scratch dirs are not inputs. The build stages files by name
      # (AUTHORS, LICENSES.md, the package notices), so a hand-picked list of
      # directories drops more than it keeps.
      source = lib.cleanSourceWith {
        src = ./.;
        filter = path: _type:
          let base = baseNameOf path;
          in !(lib.hasSuffix "/.git" path || lib.hasSuffix "/node_modules" path ||
               lib.hasSuffix "/output" path || lib.hasSuffix "/dist" path ||
               lib.hasSuffix "/tmp" path || base == "output" || base == "node_modules");
      };
    in
    {
      devShells = forAllSystems (pkgs: system:
        let
          atelier = pkgs.callPackage ./nix/package.nix { inherit source; };
        in
        {
          default = pkgs.mkShell {
            packages = [
              pkgs.nodejs_24
              pkgs.git
              # FoundationDB's pair for Python: black formats, flake8 judges.
              pkgs.python3
              pkgs.python3Packages.black
              pkgs.python3Packages.flake8
            ];

            # The banner goes to stderr: `nix develop --command cmd` captures
            # stdout, and a greeting there would end up inside the command's
            # own output.
            shellHook = ''
              if [ -z "''${CI:-}" ]; then
                {
                  echo "Anime Atelier dev shell: $(node --version), npm $(npm --version)"
                  echo "  npm ci            install dependencies"
                  echo "  npm run dev       editor at localhost:5848/editor"
                  echo "  npm run test:public, npm run build:web, npm run packages:audit"
                  echo "The Playwright QA scripts drive Chrome through its channel, so"
                  echo "they need a Chrome installed on the host; nixpkgs Chromium is"
                  echo "not in the paths Playwright probes."
                } >&2
              fi
            '';
          };
        }
      );

      packages = forAllSystems (pkgs: system:
        {
          default = pkgs.callPackage ./nix/package.nix { inherit source; };
          atelier = self.packages.${system}.default;
        }
      );

      nixosModules = {
        default = import ./nix/module.nix;
        atelier = import ./nix/module.nix;
      };

      # Sealed, offline end-to-end coverage for the Companion install/restart
      # flow. `nix flake check` builds this: it runs the exhaustive
      # feature-by-feature suite (GOLD/control/invariant/fuzz) against the real
      # companion/install.mjs in throwaway HOMEs, serving the ZIP and the Node
      # runtime over loopback so nothing leaves the sandbox. PowerShell is on
      # PATH so the Windows base-directory expression is executed for real, not
      # just asserted as text.
      checks = forAllSystems (pkgs: system:
        {
          companion-linux = pkgs.buildNpmPackage {
            pname = "atelier-companion-e2e";
            version = "0.1.0";
            src = source;
            npmDepsHash = "sha256-4DMLFPhPg60904QdVtFNvKWh/3BBeHHEJ9G14HUrW7A=";
            nodejs = pkgs.nodejs_24;
            dontNpmBuild = true;
            nativeBuildInputs = [ pkgs.powershell pkgs.unzip pkgs.gnutar pkgs.curl pkgs.coreutils ];
            doCheck = true;
            checkPhase = ''
              runHook preCheck
              export HOME="$TMPDIR"
              node --test tests/companion/install-flow.test.mjs
              runHook postCheck
            '';
            installPhase = ''
              runHook preInstall
              touch "$out"
              runHook postInstall
            '';
          };
        }
      );

      apps = forAllSystems (pkgs: system:
        nixpkgs.lib.optionalAttrs (system == "x86_64-linux") {
          # Genuine-Windows check through Nix: runs companion/install.mjs under a
          # real Windows node.exe (via Wine) to confirm the installer resolves its
          # release root under %LOCALAPPDATA% on win32 — the location the editor's
          # command must match. The command's PowerShell itself is executed in the
          # sealed `companion-linux` check under pwsh.
          #   nix run .#companion-windows-test
          companion-windows-test = {
            type = "app";
            program = "${(import ./nix/windows-test.nix {
              inherit pkgs;
              atelier = self.packages.${system}.default;
            }).runner}/bin/companion-windows-test";
          };
        }
      );
    };
}

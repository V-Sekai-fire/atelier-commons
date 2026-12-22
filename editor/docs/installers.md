<!-- SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee -->
<!-- SPDX-License-Identifier: MIT -->
# Installing and Running

Anime Atelier runs as two local services: the **editor website** and the **Companion**
that prepares character files on your machine and runs optional local tools. There is no
desktop application — you open the editor in a browser. The Nix flake builds and installs
both, and the same flake exposes a NixOS module that runs them as services.

## Install with Nix

```sh
nix profile add 'github:V-Sekai-fire/atelier-commons?dir=editor#atelier'
```

This puts `atelier-web`, `atelier-companion` and `atelier-mcp` on your PATH. Your projects
and Companion data live under your own account (`~/Anime Atelier`), not inside the install,
so replacing the package leaves them untouched.

## Run

Start the Companion and the website, each in its own terminal:

```sh
atelier-companion   # local file preparation and solvers, on 127.0.0.1:5868
atelier-web         # the editor website, on 127.0.0.1:5850
```

Open the editor at <http://127.0.0.1:5850/editor> in desktop Chrome or Edge, approve the
Companion connection, review the listed packages and terms, then choose **Download**.

## As a NixOS Service

The flake's module runs both as systemd services:

```nix
{
  imports = [ inputs.atelier.nixosModules.atelier ];
  services.atelier.enable = true;
}
```

`services.atelier.web.port` sets the website port (default 5850); the Companion stays on 5868.

## Building from a Checkout

```sh
nix build .#atelier
```

The dev shell (`nix develop`) provides Node and the Python formatters. For development,
`npm run dev` serves the editor at <http://localhost:5848/editor>.

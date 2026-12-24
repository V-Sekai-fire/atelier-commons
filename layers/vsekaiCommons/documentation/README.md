<!-- SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee -->
<!-- SPDX-License-Identifier: Apache-2.0 -->
# Documents

This directory holds the documentation standard (`standard/`), the style guide (`guide/`), the sample set that
the gate plants its controls in (`sample/`), and the landing page of the published documents (`site/`). The
contract pages are in `layers/vsekaiCommons/design/`.

## Build and check

```bash
nix build .#documentation_site      # the bundle: style-guide/, commons/, documents/
nix run .#gates -- documentation    # every check, then every planted control
```

## Publish

The documents ship in the one deployment of the web editor, under `/documents/`, `/style-guide/` and
`/commons/` of anime-atelier.fly.dev. Nothing deploys on a push. Deploy from a clean checkout of a commit on
which the gates `documentation` and `editor` pass:

```bash
GH_TOKEN=<a token that reads the library-v1 release> nix run .#atelier-deploy
```

## Releases

| Date       | Commit    | Release | Image                                                                |
| ---------- | --------- | ------- | -------------------------------------------------------------------- |
| 2026-12-24 | `f112e2a` | v45     | `registry.fly.io/anime-atelier:deployment-01MAMVJT23WK9H0KJXV70TQKQ0` |
| 2026-12-24 | `db64835` | v44     | `registry.fly.io/anime-atelier:deployment-01MAMQGS17NNYD72DKHCJZDK6W` |
| 2026-12-24 | `d6f4ec9` | v43     | `registry.fly.io/anime-atelier:deployment-01MAKE9NRJ7TPZ2AK0SR1TRKY4` |
| 2026-12-24 | `7265b01` | v42     | `registry.fly.io/anime-atelier:deployment-01MAKBM4T13TBV5W36EP6XKD7M` |
| 2026-12-24 | `d16522e` | v41     | `registry.fly.io/anime-atelier:deployment-01MAK80HD3KHX57PHZ4P7MCE28` |
| 2026-12-24 | `595ea02` | v40     | `registry.fly.io/anime-atelier:deployment-01MAK40WXSM598D47TCF88P2KC` |

The commits of v41, v42 and v43 were on branches before they were replayed onto `main`, and `main` holds the
same changes under other identifiers.

## Roll back

To put release v44 back, run this from the repository root. It deploys the earlier image with the settings of
`editor/fly.toml`, and it builds nothing:

```bash
(cd editor && FLY_API_TOKEN=$(bao-fly-token --app anime-atelier) nix run --inputs-from .. nixpkgs-editor#flyctl -- deploy --image registry.fly.io/anime-atelier:deployment-01MAMQGS17NNYD72DKHCJZDK6W)
```

After a deploy, add its row to the table and change the image in the command to that of the release before it.

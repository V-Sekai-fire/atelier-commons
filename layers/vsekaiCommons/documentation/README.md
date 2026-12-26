<!-- SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee -->
<!-- SPDX-License-Identifier: Apache-2.0 -->
# Documents

This directory holds the documentation standard (`standard/`), the style guide (`guide/`), the glossary
(`glossary/`), the sample set that the gate plants its controls in (`sample/`), and the landing page of the
published documents (`site/`). The contract pages are in `layers/vsekaiCommons/design/`.

## Build and check

```bash
nix build .#documentation_site      # the bundle: style-guide/, commons/, documents/ with documents/glossary/
nix run .#gates -- documentation    # every check, then every planted control
```

## The fox

The project's mascot ships with the documents, as a Lottie loop at `/documents/mascot/fox.json` and as a still
picture at `/documents/mascot/fox.svg`. The files are in `standard/vendor/mascot/`, byte for byte `favicon.json`,
`favicon.svg` and `mascot.character.json` of V-Sekai-fire/hidama-cube-sandbox at `55f455c`, the commit before that
repository deleted its web client. The figures of the glossary's cards are drawn in her manner, with her colours.

## The glossary

The glossary is one card for one term, drawn from `glossary/terms.json`. A card has a code of four levels
(realm, group, cluster, card), a figure, a state, a face, and an anchor: one related published work that is
found by its DOI. The references are `glossary/CITATION.cff`.

```bash
python3 gates/scripts/check_glossary.py                # the cards against the tree; no network
python3 gates/scripts/glossary_references.py resolve   # reads the network, without a sign-in
python3 gates/scripts/glossary_references.py check     # the references against the record; no network
```

To add or change a card, change `terms.json` and run the first command. It names a path, a page, a heading or
a gate that is not there. To add or change a reference, change `CITATION.cff` and run `resolve`: it asks doi.org
for the record of each DOI and each address for an answer, and writes `gates/scripts/glossary_references.tsv`
and `glossary/references.json`. Commit both. A DOI is never written from memory: it is found by a search of the
registry by title, and `resolve` compares the title of its record. A face above common (rare, foil) is a claim
about other games; the card gives its ground in one line, and a person who knows the games decides it.

## Links out of the pages

The inventory (`innovations*.md`) and the prior-art pages link each name to where a reader can open it. A program
writes the links; an author writes the name as plain code text. After a rebase, or a change to a file that a page links
to, run this from a clean checkout and commit what it writes:

```bash
python3 gates/scripts/documentation_links.py refresh    # some seconds, no network
```

It marks each link again as the same file or as an earlier version of it, and settles files that are new here. If a
page names something it can't look for, such as a new commit or a branch of another repository, it says so, writes
nothing and exits 1; then, and before a deploy:

```bash
python3 gates/scripts/documentation_links.py resolve <a directory for clones>   # reads the network, without a sign-in
python3 gates/scripts/documentation_links.py verify <the same directory>        # before a deploy: every link answers
```

The programs write `gates/scripts/documentation_links.tsv`, which the gate checks without the network. A link to a file
names a full commit. This repository is never linked: a path of it links to the public repository that it continues,
or stays plain text. The home of a third-party project is a line of
`gates/scripts/documentation_third_party_homes.tsv`, with the file of this tree that gives it.

## Publish

The documents ship in the one deployment of the web editor, under `/documents/`, `/style-guide/` and
`/commons/` of anime-atelier.fly.dev; the glossary is under `/documents/glossary/`. Nothing deploys on a push.
Deploy from a clean checkout of a commit on which the gates `documentation` and `editor` pass, after
`documentation_links.py verify` and `glossary_references.py resolve` have passed:

```bash
GH_TOKEN=<a token that reads the library-v1 release> nix run .#atelier-deploy
```

## Releases

| Date       | Commit    | Release | Image                                                                |
| ---------- | --------- | ------- | -------------------------------------------------------------------- |
| 2026-12-25 | `8cb4eb2` | v51     | `registry.fly.io/anime-atelier:deployment-01MAQSNTXMF2QADJH8GD2929K3` |
| 2026-12-25 | `62e3e4e` | v50     | `registry.fly.io/anime-atelier:deployment-01MAQ93EMDGN1E59Y29K6WY9GB` |
| 2026-12-24 | `af774e7` | v46     | `registry.fly.io/anime-atelier:deployment-01MAN0Y7X3TXZED37ERCYYAWB6` |
| 2026-12-24 | `f112e2a` | v45     | `registry.fly.io/anime-atelier:deployment-01MAMVJT23WK9H0KJXV70TQKQ0` |
| 2026-12-24 | `db64835` | v44     | `registry.fly.io/anime-atelier:deployment-01MAMQGS17NNYD72DKHCJZDK6W` |
| 2026-12-24 | `d6f4ec9` | v43     | `registry.fly.io/anime-atelier:deployment-01MAKE9NRJ7TPZ2AK0SR1TRKY4` |
| 2026-12-24 | `7265b01` | v42     | `registry.fly.io/anime-atelier:deployment-01MAKBM4T13TBV5W36EP6XKD7M` |
| 2026-12-24 | `d16522e` | v41     | `registry.fly.io/anime-atelier:deployment-01MAK80HD3KHX57PHZ4P7MCE28` |
| 2026-12-24 | `595ea02` | v40     | `registry.fly.io/anime-atelier:deployment-01MAK40WXSM598D47TCF88P2KC` |

The commits of v41, v42 and v43 were on branches before they were replayed onto `main`, and `main` holds the
same changes under other identifiers.

## Roll back

To put release v50 back, run this from the repository root. It deploys the earlier image with the settings of
`editor/fly.toml`, and it builds nothing:

```bash
(cd editor && FLY_API_TOKEN=$(bao-fly-token --app anime-atelier) nix run --inputs-from .. nixpkgs-editor#flyctl -- deploy --image registry.fly.io/anime-atelier:deployment-01MAQ93EMDGN1E59Y29K6WY9GB)
```

After a deploy, add its row to the table and change the image in the command to that of the release before it.

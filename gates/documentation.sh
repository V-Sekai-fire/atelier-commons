#!/usr/bin/env bash
# documentation -- the documentation standard: its sample set, the style guide and the glossary as website, EPUB and PDF built in the sandbox, seven checks on each, the glossary's cards against the tree, then every planted control (a cold run fetches Quarto and Chromium)
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# What takes seconds comes first, and a fault there stops the gate before anything is built.
step -a "Links of the inventory and the prior-art pages: as recorded, and the planted controls" <<'STEP'
bash gates/scripts/documentation_links.sh "$WORK"
STEP

# A page is read in the book and, as Markdown, on the hosting site, and the two name a heading by different
# rules. A link to a heading must be right under both.
step -a "Heading links of the contract pages: right in the book and on the hosting site, and the planted control" <<'STEP'
python3 gates/scripts/documentation_check.py anchors layers/vsekaiCommons/design
cp -r layers/vsekaiCommons/design "$WORK/anchors"
printf '\n## 9. A planted heading\n\nSee [the planted heading](#a-planted-heading).\n' >>"$WORK/anchors/world.md"
if python3 gates/scripts/documentation_check.py anchors "$WORK/anchors" >"$WORK/anchors.log" 2>&1; then
  echo "NOT CAUGHT  a link that is right in the book only"
  exit 1
fi
echo "caught  a link that is right in the book only: $(grep 'hosting site' "$WORK/anchors.log" | head -1)"
STEP

# A card of the glossary says where its code is, which page of the contract has the full text, and which
# published work anchors it. Each of those is checked against the tree and the record, with no network.
step -a "The glossary's cards against the tree, and the planted controls" <<'STEP'
python3 gates/scripts/check_glossary.py
STEP

step -a "The glossary's references against the record of what was checked, and the planted controls" <<'STEP'
bash gates/scripts/glossary_references.sh "$WORK"
STEP

step "No browser of this gate can reach a keyring" <<'STEP'
bash gates/scripts/documentation_browser.sh --lint
STEP

if [ "${#GATE_FAILED[@]}" -gt 0 ]; then exit 1; fi

step "Build the sample set and the style guide in the sandbox (.#documentation_sample, .#documentation_guide)" <<'STEP'
nix build --print-build-logs --max-jobs 4 '.#documentation_sample' -o result-documentation-sample
nix build --print-build-logs --max-jobs 4 '.#documentation_guide' -o result-documentation-guide
STEP

GATE_SHELL=".#documentation"

step -a "Sample set: pdf, web, epub, figures, names, same, links" <<'STEP'
bash gates/scripts/documentation_checks.sh result-documentation-sample
STEP

step -a "Style guide: pdf, web, epub, figures, names, same, links" <<'STEP'
bash gates/scripts/documentation_checks.sh result-documentation-guide
STEP

# The contract's pages are plain Markdown from main, made a book as they are. Every check counts: no orphan,
# no widow and no lost margin in the PDF. A page with no value taken from source is allowed.
step -a "Contract pages as they are on main: pdf, web, epub, names, same, links" <<'STEP'
nix build --print-build-logs --max-jobs 4 '.#documentation_commons' -o result-documentation-commons
DOCUMENTATION_VALUES=optional bash gates/scripts/documentation_checks.sh result-documentation-commons
STEP

step -a "Glossary: pdf, web, epub, figures, names, same, links, and one card for one term" <<'STEP'
nix build --print-build-logs --max-jobs 4 '.#documentation_glossary' -o result-documentation-glossary
bash gates/scripts/documentation_checks.sh result-documentation-glossary
. gates/scripts/documentation_browser.sh
python3 gates/scripts/documentation_check.py cards result-documentation-glossary layers/vsekaiCommons/documentation/glossary/terms.json
STEP

step -a "Planted controls of the cards: each fault in a copy of the built glossary must be caught" <<'STEP'
bash gates/scripts/glossary_controls.sh result-documentation-glossary "$WORK"
STEP

# The EPUB and the PDF hold all pages in one text, where two pages can have a heading of the same name.
step -a "Heading links in the EPUB and the PDF: each lands on the page its author named, and the planted control" <<'STEP'
check=(python3 gates/scripts/documentation_check.py landings)
"${check[@]}" result-documentation-commons layers/vsekaiCommons/design
mkdir -p "$WORK/landings"
cp -rL --no-preserve=mode result-documentation-commons/typst-source.checks "$WORK/landings/"
sed -i -E 's/#link\(<gates-[0-9]+>\)/#link(<gates>)/' "$WORK"/landings/typst-source.checks/*.typ
if "${check[@]}" "$WORK/landings" layers/vsekaiCommons/design >"$WORK/landings.log" 2>&1; then
  echo "NOT CAUGHT  a link that lands on another page's heading of the same name"
  exit 1
fi
echo "caught  a link that lands on another page's heading of the same name: $(grep ' lands ' "$WORK/landings.log" | head -1)"
STEP

step -a "Planted controls: each fault in a copy of the sample set must be caught" <<'STEP'
. gates/scripts/documentation_browser.sh
ROOT_LICENSE="$(nix eval --raw '.#documentation_sample.rootLicence')"
SVG2PNG="$(command -v tvg-svg2png)"
LOTTIE2GIF="$(command -v tvg-lottie2gif)"
export ROOT_LICENSE SVG2PNG LOTTIE2GIF
python3 gates/scripts/documentation_controls.py "$ROOT" layers/vsekaiCommons/documentation/sample "$WORK/controls"
STEP

step -a "The bundle the deploy adds to the editor's site: a dry check, and its planted controls" <<'STEP'
nix build --print-build-logs --max-jobs 4 '.#documentation_site' -o result-documentation-site
# The bundle holds the PDFs without the source Typst made them from. The names of a PDF are read in the
# source beside the PDF of the same bytes in its own set.
nix build --max-jobs 4 '.#documentation_guide' -o result-documentation-guide
nix build --max-jobs 4 '.#documentation_commons' -o result-documentation-commons
nix build --max-jobs 4 '.#documentation_glossary' -o result-documentation-glossary
export DOCUMENTATION_SETS="$PWD/result-documentation-guide:$PWD/result-documentation-commons:$PWD/result-documentation-glossary"
. gates/scripts/documentation_browser.sh
bash gates/scripts/documentation_bundle.sh result-documentation-site "$WORK"
STEP

step -a "The editor's server: its own paths answer as before, the documents' directories answer" <<'STEP'
bash gates/scripts/documentation_server.sh result-documentation-site "$WORK"
STEP

GATE_SHELL=""

step -a "A second build of the style guide gives the same bytes" <<'STEP'
nix build --rebuild --max-jobs 4 '.#documentation_guide' --no-link
STEP

step -a "A change to the documents changes no program, and its planted control" <<'STEP'
bash gates/scripts/documentation_filesets.sh "$ROOT" "$WORK"
STEP

#!/usr/bin/env bash
# prior_art_lists.sh: writes the four prior_art_list_*.md pages of the contract from the listings in
# documentation_listings/, beside this file. It first reads the area pages for the repositories they
# describe, and fails if one of them names a repository that is not in the listings. It reads no network.
# Run it with node on PATH (the dev shell .#documentation has one), then run the documentation gate.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
design="$here/../../layers/vsekaiCommons/design"
described="$(mktemp)"
trap 'rm -f "$described"' EXIT
node "$here/prior_art_mentions.js" "$here/documentation_listings" "$design" "$described"
node "$here/prior_art_lists.js" "$here/documentation_listings" "$design" "$described" >/dev/null
echo "wrote $(ls "$design"/prior_art_list_*.md | wc -l) list pages"

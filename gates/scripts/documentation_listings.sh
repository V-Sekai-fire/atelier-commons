#!/usr/bin/env bash
# documentation_listings.sh: reads the public repositories of the five organisations from the host, with no
# token, and writes one listing to an organisation in documentation_listings/, beside this file: the name,
# "public", "archived" or nothing, "fork" or nothing, the date of the last push, the licence the host
# reports, and the main language. The host's descriptions are not kept. No gate runs this: it reads the
# network. After it, run documentation_public_repositories.sh with the date, and prior_art_lists.sh.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
unset GH_TOKEN GITHUB_TOKEN
for organisation in V-Sekai-fire V-Sekai V-Sekai-archive sinew-mocap chibifire-stages; do
	rows="$(mktemp)"
	page=1
	while :; do
		body="$(curl -sS -H "Accept: application/vnd.github+json" "https://api.github.com/orgs/$organisation/repos?per_page=100&type=public&page=$page")"
		count="$(printf '%s' "$body" | jq 'if type=="array" then length else -1 end')"
		if [ "$count" = -1 ]; then
			echo "$organisation page $page: $(printf '%s' "$body" | jq -r .message)" >&2
			exit 1
		fi
		printf '%s' "$body" | jq -r '.[] | [.name, (if .private then "private" else "public" end), (if .archived then "archived" else "" end), (if .fork then "fork" else "" end), (.pushed_at // "" | .[0:10]), (.license.spdx_id // "None"), (.language // "")] | @tsv' >>"$rows"
		if [ "$count" -lt 100 ]; then break; fi
		page=$((page + 1))
	done
	sort -f "$rows" >"$here/documentation_listings/$organisation.tsv"
	rm -f "$rows"
	echo "$organisation: $(wc -l <"$here/documentation_listings/$organisation.tsv")"
done

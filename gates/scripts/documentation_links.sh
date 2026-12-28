#!/usr/bin/env bash
# documentation_links.sh <work directory>: the links of the inventory and of the prior-art pages against the
# record of them, documentation_links.tsv, and the planted controls. No network. Each control changes a copy of
# the pages, or of the record, and must be caught with the finding it is meant for.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/../.." && pwd)"
design="$root/layers/vsekaiCommons/design"
work="$1/links"
status=0
python3 "$here/documentation_links.py" check "$design" || status=1

control() {
	local name="$1" words="$2"
	shift 2
	rm -rf "$work"
	mkdir -p "$work"
	cp -r "$design" "$work/design"
	cp "$here/documentation_links.tsv" "$work/links.tsv"
	(cd "$work" && "$@")
	if diff -rq "$design" "$work/design" >/dev/null && cmp -s "$here/documentation_links.tsv" "$work/links.tsv"; then
		echo "NOT PLANTED  $name"
		status=1
	elif DOCUMENTATION_LINKS="$work/links.tsv" python3 "$here/documentation_links.py" check "$work/design" >"$work/log" 2>&1 || ! grep -q "$words" "$work/log"; then
		echo "NOT CAUGHT  $name"
		status=1
	else
		echo "caught  $name:$(grep "$words" "$work/log" | head -1 | cut -c1-150)"
	fi
}
# Changes the first record of one kind that says "same" today, so the plant does not depend on one file staying the same.
awk_first() {
	awk -F '\t' -v OFS='\t' '!done && $1 ~ /'"$1"'/ && $2 == "same" { '"$2"'; done = 1 } { print }' links.tsv >planted.tsv
	mv planted.tsv links.tsv
}
echo "== planted controls"
control "a public repository named in the inventory without its link" "not as documentation_links.py writes it" \
	bash -c 'printf "\nSee \`V-Sekai-fire/hidama-netphysd\` for it.\n" >>design/innovations_logic.md'
control "a public repository of a list without its link" "a public repository without its link" \
	sed -i 's#\[`V-Sekai/hydro`\](https://github.com/V-Sekai/hydro)#`V-Sekai/hydro`#' design/prior_art_list_v_sekai.md
control "a link that says the same of a file that differs" "recorded as same, and the file here is another one" \
	sed -i -E '/^path flake.nix\t/ s/\tearlier\t/\tsame\t/' links.tsv
control "a link that says earlier of a file that is the same" "recorded as earlier, and the file here is the same" \
	awk_first '^path ' '$2 = "earlier"'
control "a link to a line that does not hold the name" "the line it links to does not hold the name" \
	awk_first '^symbol ' 'sub(/#L[0-9]+/, "#L1")'
control "a file linked by the name of a branch" "must name a full commit" \
	sed -i -E '/^path flake.nix\t/ s#/blob/[0-9a-f]{40}/#/blob/main/#' links.tsv
control "a record of a repository that is not public" "not on the list of public ones" \
	sed -i -E '/^path flake.nix\t/ s#V-Sekai-fire/datasource-commons#V-Sekai-fire/planted_private_thing#' links.tsv
# refresh undoes both kinds of wrong state, and gives the record and the pages of this commit again.
rm -rf "$work"
mkdir -p "$work"
cp -r "$design" "$work/design"
awk -F '\t' -v OFS='\t' '$2 == "same" { $2 = "earlier"; print; next } $2 == "earlier" { $2 = "same" } { print }' \
	"$here/documentation_links.tsv" >"$work/links.tsv"
if DOCUMENTATION_LINKS="$work/links.tsv" python3 "$here/documentation_links.py" refresh "$work/design" >"$work/log" &&
	diff -r "$design" "$work/design" && cmp "$here/documentation_links.tsv" "$work/links.tsv"; then
	echo "refresh puts back every link whose state was turned round: $(tail -1 "$work/log")"
else
	echo "refresh does not give the committed record and pages: $(tail -1 "$work/log")"
	status=1
fi
printf '\nIt came in commit `0123456`.\n' >>"$work/design/innovations_logic.md"
if DOCUMENTATION_LINKS="$work/links.tsv" python3 "$here/documentation_links.py" refresh "$work/design" >"$work/log"; then
	echo "NOT CAUGHT  a new name that refresh can't look for"
	status=1
else
	echo "caught  a new name that refresh can't look for:$(grep "only resolve" "$work/log" | head -1)"
fi
exit $status

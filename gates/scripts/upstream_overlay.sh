#!/usr/bin/env bash
# upstream_overlay.sh ROOT UPSTREAM LIST -- this repository is laid over FoundationDB's tree at the pinned release,
# and a file here at a path that tree also has takes its place. LIST names every such path, one a line, as
# "state<TAB>path": `content` when the file here differs from FoundationDB's, `line_ends` when it differs only in
# its line ends, `same` when it is byte for byte FoundationDB's. This fails when the list and the tree disagree:
# a path that is not listed, a listed path that is gone, or a state that is not the one found. The files are
# read as HEAD has them, not as a checkout wrote them.
set -euo pipefail
root="$1"
upstream="$2"
list="$3"
found="$(mktemp)"
trap 'rm -f "$found"' EXIT
git -C "$root" ls-files | LC_ALL=C sort | while IFS= read -r path; do
	[ -f "$upstream/$path" ] || continue
	if git -C "$root" cat-file blob "HEAD:$path" | cmp -s - "$upstream/$path"; then
		printf 'same\t%s\n' "$path"
	elif cmp -s <(git -C "$root" cat-file blob "HEAD:$path" | tr -d '\r') <(tr -d '\r' < "$upstream/$path"); then
		printf 'line_ends\t%s\n' "$path"
	else
		printf 'content\t%s\n' "$path"
	fi
done > "$found"
if ! diff <(grep -v '^#' "$list" | tr -d '\r') "$found"; then
	echo "upstream_overlay: the list (<) and the tree (>) disagree"
	exit 1
fi
echo "upstream_overlay: $(grep -c '^content' "$found") files differ from FoundationDB's in content, $(grep -c '^line_ends' "$found") in line ends only, $(grep -c '^same' "$found") are the same"

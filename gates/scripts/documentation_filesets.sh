#!/usr/bin/env bash
# documentation_filesets.sh <repository root> <work directory>: a change to a page, to the standard or to
# the design directory changes the derivation of no program. The planted control changes a header that the
# programs do read, and their derivations must then change.
set -euo pipefail
root="$1"
work="$2"
programs="fdbserver libfdb_c netphysd tidepool-fire"
paths() {
	for program in $programs; do
		nix eval --raw "$1#$program.drvPath"
		echo
	done
}
git -C "$root" worktree add --quiet --detach "$work/pages" HEAD
git -C "$root" worktree add --quiet --detach "$work/header" HEAD
trap 'git -C "$root" worktree remove --force "$work/pages"; git -C "$root" worktree remove --force "$work/header"' EXIT
for page in layers/vsekaiCommons/documentation/guide/index.qmd layers/vsekaiCommons/documentation/standard/lua/source.lua layers/vsekaiCommons/design/CORE.md \
	layers/vsekaiCommons/documentation/glossary/terms.json; do
	echo "" >>"$work/pages/$page"
done
echo "// a planted change" >>"$work/header/fdbserver/netphys/NetphysWire.h"
before="$(paths "$root")"
pages="$(paths "$work/pages")"
header="$(paths "$work/header")"
if [ "$before" != "$pages" ]; then
	echo "a change to the documents changes a program:"
	diff <(echo "$before") <(echo "$pages") || true
	exit 1
fi
echo "a change to four documentation files leaves these derivations as they were: $programs"
if [ "$before" = "$header" ]; then
	echo "the planted change to a header changed no program: the comparison sees nothing"
	exit 1
fi
echo "the planted change to a header changes a program, as it must"

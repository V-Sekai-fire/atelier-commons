#!/usr/bin/env bash
# documentation_checks.sh <built document set>: the seven checks of documentation_check.py on one set,
# every one run even when an earlier one fails. Runs in the flake's documentation shell.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
set="$(cd "$1" && pwd -P)"
. "$here/documentation_browser.sh"
check=(python3 "$here/documentation_check.py")
failed=0
run() {
	echo "== $1"
	shift
	"$@" || failed=1
}
run pdf "${check[@]}" pdf "$(ls "$set"/*.pdf)" "$here/../../layers/vsekaiCommons/documentation/standard"
run web "${check[@]}" web "$set"
run epub "${check[@]}" epub "$(ls "$set"/*.epub)" "$(command -v epubcheck)"
if [ -d "$set/figures-generated.checks" ]; then
	run figures "${check[@]}" figures "$set/figures-generated.checks" "$(command -v tvg-svg2png)" "$(command -v tvg-lottie2gif)"
else
	echo "== figures: the set draws none"
fi
run names "${check[@]}" names "$set" "$here/documentation_names.txt"
run same "${check[@]}" same "$set" "${DOCUMENTATION_VALUES:-required}"
run links "${check[@]}" links "$set"
if ! grep -rq 'class="edition"' "$set"/index.html; then
	echo "== edition: the website has no edition line"
	failed=1
fi
exit $failed

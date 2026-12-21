#!/usr/bin/env bash
# gates/run.sh [gate...] -- run the named gates and report each; with no name, list them.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")" || exit 1
if [ "$#" = 0 ]; then
	for gate in *.sh; do
		case "$gate" in lib.sh | run.sh) continue ;; esac
		sed -n '2s/^# //p' "$gate"
	done
	exit 0
fi
failed=()
for name in "$@"; do
	if [ ! -x "$name.sh" ] || [ "$name" = run ]; then
		echo "no gate named $name"
		failed+=("$name")
	elif ! "./$name.sh"; then
		failed+=("$name")
	fi
done
if [ "${#failed[@]}" -gt 0 ]; then
	echo "FAILED: ${failed[*]}"
	exit 1
fi
echo "all passed: $*"

#!/usr/bin/env bash
# side_by_side.sh: sourced by a script whose planted controls each change a copy of their own. `beside <command>`
# runs a command with the others, four at a time, each with its own scratch directory in $OWN. `together` waits
# for them, prints what each said in the order they were started, and fails if any failed.
BESIDE="$(mktemp -d "${WORK:-${TMPDIR:-/tmp}}/beside.XXXXXX")"
BESIDE_COUNT=0
beside() {
	while [ "$(jobs -rp | wc -l)" -ge 4 ]; do wait -n || true; done
	BESIDE_COUNT=$((BESIDE_COUNT + 1))
	local place="$BESIDE/$BESIDE_COUNT"
	mkdir "$place"
	(
		OWN="$place"
		answer=0
		"$@" >"$place/said" 2>&1 || answer=$?
		echo "$answer" >"$place/answer"
		rm -rf "$place/copy"
	) &
}
together() {
	local number failed=0
	wait
	for number in $(seq "$BESIDE_COUNT"); do
		cat "$BESIDE/$number/said"
		# A command that was killed left no answer, and that is a failure too.
		[ "$(cat "$BESIDE/$number/answer" 2>/dev/null)" = 0 ] || failed=1
	done
	return $failed
}

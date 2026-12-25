#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
# The judge's word on tapes of record_tapes.sh, into RUN/verdicts.tsv for the film. Nobody writes that file by hand.
#   judge_tapes.sh JUDGE RUN TAPE=PROGRAM...    JUDGE is judge_people_sight.py, PROGRAM the netphysd that was asked for
# The film is about people, so the word is that of the judge's line PEOPLE, and never VIS, which speaks of cubes as well.
# Nobody holds a cube in these walks: cubes.txt says "not judged here", unless the judge found fault with those at rest.
# On a tape that is not good nothing is judged. Exit 0 when people pass on every tape.
set -euo pipefail
judge="$1" run="$2"
shift 2
: > "$run/verdicts.tsv"
echo "not judged here" > "$run/cubes.txt"
passed=0
for pair in "$@"; do
	tape="${pair%%=*}" status=0
	python3 -B "$judge" "$run/$tape" --server-before "$run/$tape.before" --server-after "$run/$tape.after" \
		--server-log "$run/$tape.server" --program "${pair#*=}" --setting NETPHYSD_PEOPLE=1 --any-part-offset \
		> "$run/$tape.judge" 2>&1 || status=$?
	word="NO RESULT"
	case "$status" in
	0 | 1 | 4) word="$(sed -n 's/^PEOPLE: \(PASS\|FAIL\)$/\1/p' "$run/$tape.judge")" ;;
	esac
	if [ -z "$word" ] || ! grep -Fqx 'TAPE GOOD' "$run/$tape.record" || grep -Fq 'NO RESULT' "$run/$tape.judge"; then word="NO RESULT"; fi
	if [ "$word" != "NO RESULT" ] && grep -Fqx 'CUBES: FAIL' "$run/$tape.judge"; then echo FAIL > "$run/cubes.txt"; fi
	printf '%s\t%s\n' "$tape" "$word" | tee -a "$run/verdicts.tsv"
	if [ "$word" != PASS ]; then passed=1; fi
	# A and B, whom the film is about, on their own.
	if [ "$tape" = walks ]; then
		pair="no verdict, so no figures"
		if [ "$word" != "NO RESULT" ]; then pair="$(python3 -B "$(dirname "$0")/pair_checks.py" "$judge" "$run/$tape" 201 203 || echo "not counted")"; fi
		echo "$pair" | tail -1 | tee "$run/pair.txt"
	fi
done
exit "$passed"

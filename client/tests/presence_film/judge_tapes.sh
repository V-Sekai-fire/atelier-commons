#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
# The judge's word on tapes of record_tapes.sh, into RUN/verdicts.tsv for the film. Nobody writes that file by hand.
#   judge_tapes.sh JUDGE RUN TAPE=PROGRAM...    JUDGE is judge_people_sight.py, PROGRAM the netphysd that was asked for
# A PASS stands only if the tape itself is good. Exit 0 when every tape passes.
set -euo pipefail
judge="$1" run="$2"
shift 2
: > "$run/verdicts.tsv"
passed=0
for pair in "$@"; do
	tape="${pair%%=*}" status=0
	python3 -B "$judge" "$run/$tape" --server-before "$run/$tape.before" --server-after "$run/$tape.after" \
		--server-log "$run/$tape.server" --program "${pair#*=}" --setting NETPHYSD_PEOPLE=1 --any-part-offset \
		> "$run/$tape.judge" 2>&1 || status=$?
	case "$status" in
	0) word=PASS ;;
	1) word=FAIL ;;
	*) word="NO RESULT" ;;
	esac
	if [ "$word" = PASS ] && ! grep -Fqx 'TAPE GOOD' "$run/$tape.record"; then word="NO RESULT"; fi
	# A judge that broke down also ends with 1, and has judged nothing.
	if grep -Fq 'Traceback' "$run/$tape.judge"; then word="NO RESULT"; fi
	printf '%s\t%s\n' "$tape" "$word" | tee -a "$run/verdicts.tsv"
	if [ "$word" != PASS ]; then passed=1; fi
	# A and B, whom the film is about, on their own.
	if [ "$tape" = walks ]; then
		pair="no verdict, so no figures"
		if [ "$word" != "NO RESULT" ]; then pair="$(python3 -B "$(dirname "$0")/pair_checks.py" "$judge" "$run/$tape" 201 202 || echo "not counted")"; fi
		echo "$pair" | tail -1 | tee "$run/pair.txt"
	fi
done
exit "$passed"

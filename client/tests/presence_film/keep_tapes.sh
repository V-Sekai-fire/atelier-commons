#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
# Copies the good tapes of a run to a folder that lasts: keep_tapes.sh RUN KEPT
# They go to KEPT/<name of RUN>. No trial and no tape without TAPE GOOD is taken, nothing there is written over, and
# every copy is compared with its tape and with the hashes in NAME.made_by. Exit 0 when all that was copied is the same.
set -euo pipefail
run="${1%/}" kept="$2/$(basename "$1")"
if [ -e "$run/TRIAL" ]; then
	echo "$run holds a trial: nothing is kept of it"
	exit 1
fi
taken=0
for record in "$run"/*.record; do
	name="$(basename "$record" .record)"
	if ! grep -Fqx 'TAPE GOOD' "$record" || [ ! -s "$run/$name.made_by" ]; then
		echo "$name: not kept, it is no good tape or does not say what it was made by"
		continue
	fi
	if ! (cd "$run" && grep -E "  $name\.[a-z]+$" "$name.made_by" | sha256sum --check --quiet); then
		echo "$name: not kept, it was changed after it was recorded"
		exit 1
	fi
	mkdir -p "$kept"
	for file in "$run/$name".*; do
		copy="$kept/$(basename "$file")"
		if [ -e "$copy" ]; then
			cmp -s "$file" "$copy" || { echo "$copy is there already and differs: it is left as it is"; exit 1; }
			continue
		fi
		cp "$file" "$copy"
		cmp "$file" "$copy"
	done
	(cd "$kept" && grep -E "  $name\.[a-z]+$" "$name.made_by" | sha256sum --check --quiet)
	echo "$name: kept"
	taken=$((taken + 1))
done
[ "$taken" -gt 0 ] || { echo "no tape was kept"; exit 1; }
du -sh "$kept"

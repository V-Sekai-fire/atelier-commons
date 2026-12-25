#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# live_desk_run.sh -- run a live test against the desk, and only against the authority that it means to test.
#
#   live_desk_run.sh --commit ID --sha256 HEX [--planted NAME] [--record FILE] -- COMMAND...
#
# Exit 0 PASS: the command said so. 1 FAIL: the command said no. 3 NO RESULT: the authority was not up, was another
# build, had other settings, or was not the same process from the first look to the last. A NO RESULT says nothing about
# the rules, whatever the command printed.
#
# LIVE_DESK_UNITS and LIVE_DESK_PORT name the desk, as for live_desk_start.sh. BUILD beside the program names the commit
# it was built from: lines "SHA256 COMMIT NAME", written by whoever built it.
set -uo pipefail

unit="${LIVE_DESK_UNITS:-atelier-live-desk}-netphysd.service"
port="${LIVE_DESK_PORT:-7483}"
commit="" sha256="" planted="" record=/dev/null
while [ $# -gt 0 ]; do
	case "$1" in
	--commit) commit="$2"; shift 2 ;;
	--sha256) sha256="$2"; shift 2 ;;
	--planted) planted="$2"; shift 2 ;;
	--record) record="$2"; shift 2 ;;
	--) shift; break ;;
	*) echo "live desk: unknown option $1" >&2; exit 2 ;;
	esac
done
[ -n "$commit" ] && [ -n "$sha256" ] && [ $# -gt 0 ] || { sed -n 3,6p "$0" >&2; exit 2; }

no_result() {
	echo "NO RESULT: $1" | tee -a "$record"
	exit 3
}

setting() { # of the running process, not of the unit file
	tr '\0' '\n' < "/proc/$process/environ" | sed -n "s/^$1=//p"
}

# Sets `process` and `identity`, or ends the run.
look() {
	systemctl --user is-active --quiet "$unit" || no_result "$1: $unit is not up"
	process="$(systemctl --user show -p MainPID --value "$unit")"
	local program running
	program="$(readlink "/proc/$process/exe")" || no_result "$1: $unit has no process"
	running="$(sha256sum < "/proc/$process/exe" | cut -d' ' -f1)"
	[ "$running" = "$sha256" ] || no_result "$1: $program runs with sha256 $running, wanted $sha256"
	grep -q "^$sha256 $commit" "$(dirname "$program")/BUILD" 2>/dev/null ||
		no_result "$1: nothing beside $program says it was built from $commit"
	[ "$(setting NETPHYSD_PLANT)" = "$planted" ] ||
		no_result "$1: the planted defect is '$(setting NETPHYSD_PLANT)', wanted '$planted'"
	[ "$(setting NETPHYSD_PORT)" = "$port" ] || no_result "$1: it serves port $(setting NETPHYSD_PORT), wanted $port"
	# In ticks since the start of the machine: the wall clock that ps works out from them drifts under WSL.
	identity="process $process, start tick $(sed 's/.*) //' "/proc/$process/stat" | cut -d' ' -f20), sha256 $running, commit $commit"
}

look "before the run"
first="$identity"
{
	echo "authority: $identity"
	echo "started: $(ps -o lstart= -p "$process")"
	echo "settings: $(tr '\0' '\n' < "/proc/$process/environ" | grep -E '^NETPHYSD_' | grep -v SEED | sort | tr '\n' ' ')"
} | tee -a "$record"
status=0
"$@" || status=$?
look "after the run"
[ "$identity" = "$first" ] || no_result "it started again during the run: $first; then $identity"
if [ "$status" = 0 ]; then
	echo "PASS: $*" | tee -a "$record"
	exit 0
fi
echo "FAIL (exit $status): $*" | tee -a "$record"
exit 1

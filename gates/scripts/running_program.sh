# Sourced by the live checks: proves which program answered them. A check that ran against a server that is down,
# another build, or a server that started again in between has NO RESULT, which is neither a pass nor a failure.
#
# program_is NAME PID EXPECTED_FILE    prints the program's SHA-256, its start and its settings, and keeps them. It is
#                                      NO RESULT when the process is gone or is not the expected file's bytes.
# program_still NAME                   the same process with the same bytes and settings must still run
NO_RESULT=75
declare -A program_pid program_facts

no_result() {
	echo "NO RESULT: $*"
	exit "$NO_RESULT"
}

# The process may be a wrapper of systemd's or an interpreter's child: the facts are the process's own.
facts_of() {
	local pid="$1" began digest settings
	[ -r "/proc/$pid/stat" ] || return 1
	began="$(sed 's/^.*) //' "/proc/$pid/stat" | cut -d' ' -f20)" || return 1
	digest="$(sha256sum < "/proc/$pid/exe" | cut -d' ' -f1)" || return 1
	settings="$(tr '\0' ' ' < "/proc/$pid/cmdline")$(tr '\0' '\n' < "/proc/$pid/environ" | grep -E '^ISLAND_|^NETPHYSD_' | sort | paste -sd ' ')" || return 1
	echo "sha256 $digest, pid $pid, started $(date -u -d "@$(($(awk '/^btime/ { print $2 }' /proc/stat) + began / $(getconf CLK_TCK)))" +%FT%TZ) (tick $began), $settings"
}

program_is() {
	local name="$1" pid="$2" file="$3" facts
	facts="$(facts_of "$pid")" || no_result "$name: its process $pid does not run"
	case "$facts" in
	"sha256 $(sha256sum < "$file" | cut -d' ' -f1), "*) ;;
	*) no_result "$name: the running program is not $file: $facts" ;;
	esac
	program_pid[$name]="$pid"
	program_facts[$name]="$facts"
	echo "$name: $facts"
}

program_still() {
	local name="$1" facts
	facts="$(facts_of "${program_pid[$name]}")" || no_result "$name: its process ${program_pid[$name]} is gone since the check began"
	[ "$facts" = "${program_facts[$name]}" ] || no_result "$name changed during the check: was ${program_facts[$name]}, is $facts"
	echo "$name: the same process to the end of the check"
}

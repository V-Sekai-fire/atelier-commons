# Sourced by a script that runs simulations: keeps what a run ended with, and uses it again.
#
# A simulation is a function of the program, the test file, the seed and the flags. A run's key is the BLAKE3 of those
# and of which of the two runs of the seed it is, so the second run of a seed is never answered by the first. The
# run is kept under that key: its log, exit status, Unseed and the count of Severity 40 events, which is all a check
# reads. Its value is kept under the BLAKE3 of the run's key and the checking script's bytes: the score line, the
# Unseed and the log's path. When only the checking script changed, the kept log is read again and nothing is simulated.
#
# Verdicts always come from the log, by the script that runs now. Only a run that ended is kept: not one that was
# killed, timed out or left no count of its tests. Of what the store could answer, one run of a level and one planted
# run, drawn at random, are simulated all the same and must give what is stored.
#
# A program with other bytes has other keys, so everything runs again. The nix build of a tree whose sources of the
# server did not change is the same store path, and so the same bytes. A development build carries the commit that its
# build directory was configured at, so another one of the same sources can differ.
#
# $SIMULATION_STORE is the directory; "off" keeps and reads nothing. The caller has set $runs, $server and $ROOT.
SIMULATION_STORE="${SIMULATION_STORE:-${XDG_CACHE_HOME:-$HOME/.cache}/atelier/simulation_results}"
SIMULATION_FLAGS="-r simulation -b on"

# <the scripts that judge...>
store_open() {
	[ "$SIMULATION_STORE" != off ] || return 0
	mkdir -p "$SIMULATION_STORE/runs" "$SIMULATION_STORE/values"
	blake3_of="$runs/blake3_of"
	${CXX:-c++} -std=c++20 -O2 -I"$ROOT" "$ROOT/gates/scripts/blake3_of.cpp" -o "$blake3_of"
	program_digest="$("$blake3_of" "$(readlink -f "$server")")"
	check_digest="$("$blake3_of" "$@" | "$blake3_of")"
}

# <name>: which of a seed's runs it is
run_label() {
	case "$1" in
	*-a) echo a ;;
	*-b) echo b ;;
	*) echo once ;;
	esac
}
# <name> <test file> <seed>
run_key() {
	printf 'program %s\ntest %s\nseed %s\nflags %s\nrun %s\n' "$program_digest" "$("$blake3_of" "$2")" "$3" \
		"$SIMULATION_FLAGS" "$(run_label "$1")" | "$blake3_of"
}
# <run key>
value_key() { printf 'run %s\ncheck %s\n' "$1" "$check_digest" | "$blake3_of"; }

# <directory of a run>: what of it is judged, and must be the same each time
run_result() {
	echo "status $(cat "$1/status")"
	cat "$1/unseed"
	echo "severity_40 $(cat "$1/severity_40")"
	grep -E '^island_relay |tests passed;' "$1/out.log" || true
}
# <directory of a run> <run key>: its value
write_value() {
	local key temporary
	key="$(value_key "$2")"
	temporary="$(mktemp "$SIMULATION_STORE/values/.writing.XXXXXX")"
	{
		echo "score $(grep -E '^island_relay [a-z_]+: (PASS|FAIL)' "$1/out.log" | head -1)"
		echo "unseed $(cat "$1/unseed")"
		echo "log $SIMULATION_STORE/runs/$2/out.log"
	} > "$temporary"
	mv "$temporary" "$SIMULATION_STORE/values/$key"
}
# <directory of a run> <run key>
store_save() {
	local status temporary file
	status="$(cat "$1/status")"
	[ "$status" != 124 ] && [ "$status" -lt 126 ] && [ -s "$1/unseed" ] && grep -q 'tests passed;' "$1/out.log" || return 0
	temporary="$(mktemp -d "$SIMULATION_STORE/runs/.writing.XXXXXX")"
	for file in out.log status unseed severity_40; do
		cp "$1/$file" "$temporary/"
	done
	mv -T "$temporary" "$SIMULATION_STORE/runs/$2" 2>/dev/null || rm -rf "$temporary"
	write_value "$1" "$2"
}

# <list>: takes from the store what it can answer. Leaves $runs/to_run, the lines to simulate; $runs/keys, each run's
# name, key and what was done with it; and $runs/drawn, the ones that are simulated although they are stored.
store_plan() {
	local name file seed key value kind
	: > "$runs/to_run"
	: > "$runs/keys"
	: > "$runs/drawn"
	if [ "$SIMULATION_STORE" = off ]; then
		cp "$1" "$runs/to_run"
		return 0
	fi
	: > "$runs/stored"
	while IFS=$'\t' read -r name file seed; do
		key="$(run_key "$name" "$(sed "s/^'//; s/'\$//" <<< "$file")" "$seed")"
		if [ -d "$SIMULATION_STORE/runs/$key" ]; then
			echo "$(run_label "$name" | sed 's/[ab]/level/; s/once/planted/') $name $key $seed $file" >> "$runs/stored"
		else
			echo "$name $file $seed" >> "$runs/to_run"
			echo "$name $key simulated" >> "$runs/keys"
		fi
	done < <(quoted_lines "$1")
	for kind in level planted; do
		[ "${STORE_DRAWS:-yes}" = yes ] || break
		{ grep "^$kind " "$runs/stored" || true; } | shuf -n 1 >> "$runs/drawn"
	done
	while read -r kind name key seed file; do
		if grep -qF " $name $key " "$runs/drawn"; then
			echo "$name $file $seed" >> "$runs/to_run"
			echo "$name $key simulated, to hold the store against" >> "$runs/keys"
			continue
		fi
		mkdir -p "$runs/$name"
		cp "$SIMULATION_STORE/runs/$key/"* "$runs/$name/"
		value="$SIMULATION_STORE/values/$(value_key "$key")"
		if [ ! -f "$value" ]; then
			write_value "$runs/$name" "$key"
			echo "$name $key log read again" >> "$runs/keys"
		elif [ "$(sed -n 's/^unseed //p' "$value")" = "$(cat "$runs/$name/unseed")" ] &&
			grep -qxF "score $(grep -E '^island_relay [a-z_]+: (PASS|FAIL)' "$runs/$name/out.log" | head -1)" "$value"; then
			echo "$name $key reused" >> "$runs/keys"
		else
			echo "$name $key its value is not what its log says" >> "$runs/keys"
		fi
	done < "$runs/stored"
}
# The list with each test file's path kept as one word, blanks and all, as xargs reads it.
quoted_lines() { sed -E "s/^([^ ]+) '(.*)' ([0-9]+)\$/\1\t'\2'\t\3/" "$1"; }

# After the runs: keeps the new ones, and holds the drawn ones against what is stored. Fails when one differs, and
# takes that one out of the store.
store_close() {
	local name key seed what bad=0
	[ "$SIMULATION_STORE" != off ] || return 0
	while read -r name key what; do
		case "$what" in
		simulated) store_save "$runs/$name" "$key" ;;
		"its value is not"*)
			echo "FAIL: the store's value of $name is not what its log says (key $key)"
			bad=1 ;;
		"simulated, to"*)
			if cmp -s <(run_result "$runs/$name") <(run_result "$SIMULATION_STORE/runs/$key"); then
				echo "the store was held against $name, simulated again: the same ($(cat "$runs/$name/unseed"))"
				write_value "$runs/$name" "$key" # the drawn run too has a value under this check
			else
				echo "FAIL: the store has another result for $name than the simulation gives (key $key)"
				diff <(run_result "$SIMULATION_STORE/runs/$key") <(run_result "$runs/$name") | cut -c1-240 | head -8 || true
				rm -rf "${SIMULATION_STORE:?}/runs/$key"
				bad=1
			fi ;;
		esac
	done < "$runs/keys"
	echo "RESULTS: $(grep -c ' simulated' "$runs/keys" || true) simulated, $(grep -c ' reused$' "$runs/keys" || true) reused, $(grep -c 'read again$' "$runs/keys" || true) read again from their logs; program $program_digest, check $check_digest"
	grep -E ' reused$|read again$' "$runs/keys" | sed -E 's/^([^ ]+) ([^ ]+) (.*)$/\3: \1, key \2/' || true
	return "$bad"
}

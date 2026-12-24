#!/usr/bin/env bash
# actor_scan.sh ROOT EXCEPTIONS -- counts, per file, the lines that name something an actor may not use, and holds
# the counts to the list in EXCEPTIONS (lines of "count<TAB>path"). It fails when a file has more such lines than the
# list allows it, and a file the list leaves out is allowed none. A count below the list's is progress: it is printed,
# and the list should be lowered to it.
set -euo pipefail
root="$1"
exceptions="$2"

# The authority's sources. A directory followed by / is read with what is under it, one without is read alone.
scanned=(
	fdbserver/islandauthority/
	packaging/netphys-flow/
	fdbserver/netphys
	fdbserver/netphys/tools/netphys_loadclient.cpp
	fdbserver/spatial_fabric/state_machine.h
	fdbserver/workloads/IslandAuthorityGate.cpp
	fdbserver/workloads/NetphysFlowEdge.h
	fdbserver/workloads/NetphysFlowTxn.h
	fdbserver/workloads/NetphysServer.cpp
	fdbserver/workloads/island_relay.cpp
)

files() {
	local entry
	for entry in "${scanned[@]}"; do
		if [ -f "$root/$entry" ]; then
			echo "$entry"
		elif [ -d "$root/$entry" ]; then
			local depth=(-maxdepth 1)
			case "$entry" in */) depth=() ;; esac
			(cd "$root" && find "${entry%/}" "${depth[@]}" -type f \( -name '*.h' -o -name '*.cpp' -o -name '*.c' \))
		fi
	done | LC_ALL=C sort -u
}

# Prints "line:text" for each line of the file that names one. Comments are not read. A name in `calls` counts only
# as a call of the system's function: `socket->bind(` and `fz_quic_connect(` are not it, and neither is the
# declaration of a method of that name (`void bind(NetworkAddress const&) override`). The system's send() is left
# out, because a callback named send is common here; the socket it would need is caught where it is opened.
lines() {
	awk '
	BEGIN {
		named = "std::thread|std::jthread|std::async|pthread_|IThreadPool|fdb_run_network"
		named = named "|std::(recursive_|shared_|timed_)?mutex|std::condition_variable|std::(lock_guard|unique_lock|scoped_lock)"
		named = named "|std::atomic|sig_atomic_t"
		named = named "|epoll_|eventfd|WSAPoll"
		named = named "|nanosleep|usleep|sleep_for|sleep_until|timeBeginPeriod"
		named = named "|clock_gettime|gettimeofday|std::chrono|QueryPerformanceCounter|GetTickCount"
		named = named "|getrandom|BCryptGenRandom|urandom|std::random_device|arc4random|fz_entropy_force_host\\(0\\)"
		calls = "(poll|ppoll|select|recvfrom|recvmsg|recv|sendto|sendmsg|accept|connect|bind|listen|socket|getaddrinfo"
		calls = calls "|sleep|Sleep|time|rand|fork|vfork|waitpid|posix_spawn|execv|execvp|execve)\\("
		split("return else case throw do co_return co_await co_yield", words, " ")
		for (word in words) {
			keyword[words[word]] = 1
		}
	}
	function is_call(text,    rest, offset, before, token) {
		rest = text
		offset = 0
		while (match(rest, calls)) {
			before = substr(text, 1, offset + RSTART - 1)
			offset += RSTART + RLENGTH - 1
			rest = substr(text, offset + 1)
			if (before ~ /[>.A-Za-z0-9_]$/) {
				continue
			}
			if (match(before, /[A-Za-z_][A-Za-z0-9_:<>]*[*&]?[ \t]+$/)) {
				token = substr(before, RSTART)
				sub(/[*&]?[ \t]+$/, "", token)
				if (!(token in keyword)) {
					continue
				}
			}
			return 1
		}
		return 0
	}
	{
		text = $0
		sub(/\/\/.*$/, "", text)
		if (text ~ /^[ \t]*(\/\*|\*)/) {
			next
		}
		if (text ~ named || is_call(text)) {
			print NR ":" $0
		}
	}' "$root/$1"
}

failed=0
total=0
allowed_total=0
seen="$(mktemp)"
trap 'rm -f "$seen"' EXIT
while read -r file; do
	found="$(lines "$file" | wc -l | tr -d ' ')"
	allowed="$(awk -F'\t' -v path="$file" '$2 == path { print $1 }' "$exceptions")"
	echo "$file" >> "$seen"
	if [ "$found" = 0 ] && [ -z "$allowed" ]; then
		continue
	fi
	total=$((total + found))
	allowed_total=$((allowed_total + ${allowed:-0}))
	if [ -z "$allowed" ]; then
		echo "NOT AN ACTOR, and not on the list: $file has $found"
		lines "$file" | cut -c1-160
		failed=1
	elif [ "$found" -gt "$allowed" ]; then
		echo "ROSE: $file has $found, the list allows $allowed"
		lines "$file" | cut -c1-160
		failed=1
	elif [ "$found" -lt "$allowed" ]; then
		echo "lower: $file has $found, the list allows $allowed (lower the list)"
	else
		echo "known: $file has $found"
	fi
done < <(files)

# A listed file that is gone, or is no longer scanned, is a line the list should lose.
while IFS=$'\t' read -r allowed path; do
	path="${path%$'\r'}"
	case "$allowed" in '' | '#'*) continue ;; esac
	if ! grep -qxF "$path" "$seen"; then
		echo "gone: $path is on the list and was not scanned (take it off the list)"
	fi
done < "$exceptions"

echo "actor_scan: $total lines in files that are not actors yet, the list allows $allowed_total"
exit "$failed"

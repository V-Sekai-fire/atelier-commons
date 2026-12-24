#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# long_haul.sh -- sites an ocean apart, on one Linux desk: a network namespace for each site, joined through one
# router namespace, with the delay, jitter, burst loss, reordering, duplication and rate of each directed pair
# of sites taken from a profile (profiles/*.profile). Processes started in a site use the kernel's real network
# stack, so a transport's handshake, loss recovery and pacing meet the distance, as do voice and the hop from
# an authority to its database. It needs root (sudo without a prompt) and changes nothing outside its own names.
#
#   long_haul.sh up <profile> [placement] [--engine netem|departure]
#   long_haul.sh down                              remove everything up made, and nothing else
#   long_haul.sh status
#   long_haul.sh exec <site> -- <command>          run a command in a site, as the calling user
#   long_haul.sh start <site> <name> -- <command>  the same as a systemd unit lh_<name>, stopped by down
#   long_haul.sh address <site>                    the site's address
#   long_haul.sh set <from> <to> <key> <value>...  change one directed pair while a session runs
#   long_haul.sh loopback <site> <to_site> <port>  send the site's own 127.0.0.1:<port> (UDP) to another site
#   long_haul.sh probe <from> <to> [packets] [each_second] [bytes]   test datagrams, each with its own tail
#   long_haul.sh measure <seconds> <file>          record every UDP datagram that leaves or reaches a site
#   long_haul.sh report <file> [--rows]            what the network did, for each directed pair, beside what
#                                                  the profile asked
#   long_haul.sh snapshot                          the desk's namespaces, links and queues, to diff around a run
#
# Two engines apply a profile. "netem" is the kernel's network emulator, one for each directed pair. "departure"
# is one traffic-control BPF program (long_haul_departure.bpf.c) that sets each packet's earliest departure
# time for the fq queue: the whole matrix is one map, and a pair's delay can replay a series against the clock.
#
# Every name this script makes starts with lh_: namespaces, links, units, and two directories under /run. up
# refuses to start when one exists; down removes exactly those. No link is made in the default namespace.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
prefix="lh_"
network="10.203" # long_haul_departure.bpf.c holds the same two bytes
router="${prefix}router"
state="/run/${prefix}state"
program_directory="/run/${prefix}bpf"
probe_port=47000
series_capacity=524288
departure_source="$here/long_haul_departure.bpf.c"

fail() {
	echo "long haul: $*" >&2
	exit 1
}

root() { sudo -n "$@"; }
inside() { # namespace, then a command run as root
	local namespace="$1"
	shift
	root nsenter --net="/run/netns/$namespace" -- "$@"
}

find_bpftool() {
	local candidate
	for candidate in "${BPFTOOL:-}" /usr/lib/linux-tools/*/bpftool "$(command -v bpftool || true)"; do
		if [ -n "$candidate" ] && [ -x "$candidate" ] && "$candidate" version > /dev/null 2>&1; then
			echo "$candidate"
			return 0
		fi
	done
	return 1
}

leftovers() {
	ip netns list 2> /dev/null | awk -v p="$prefix" 'index($1, p) == 1 { print "namespace " $1 }'
	ip -o link show | awk -F': ' -v p="$prefix" 'index($2, p) == 1 { print "link " $2 }'
	local path
	for path in /run/"$prefix"*; do
		[ -e "$path" ] && echo "path $path"
	done
	systemctl list-units --all --plain --no-legend "${prefix}*.service" 2> /dev/null | awk '{ print "unit " $1 }'
	return 0
}

site_number() { # name -> 1..7, from the running state
	awk -v name="$1" '$2 == name { print $1; found = 1 } END { exit !found }' "$state/sites" ||
		fail "no site named $1 (sites: $(awk '{ printf "%s ", $2 }' "$state/sites"))"
}

need_up() { [ -f "$state/sites" ] || fail "nothing is up"; }

field() { # "key value key value ..." and a key and a default
	awk -v want="$2" -v otherwise="$3" '{ for (i = 1; i < NF; i += 2) if ($i == want) { print $(i + 1); exit } print otherwise }' <<< "$1"
}

# Reads a profile for one placement into $state/sites ("number name") and $state/links
# ("from to key value ..."). Lines before the first placement belong to every placement.
read_profile() {
	local file="$1" placement="$2"
	awk -v placement="$placement" -v sites="$state/sites" -v links="$state/links" '
		{ sub(/#.*/, "") }
		NF == 0 { next }
		$1 == "site" { number += 1; printf "%d %s\n", number, $2 > sites; known[$2] = 1; next }
		$1 == "placement" { current = $2; placements[$2] = 1; next }
		$1 == "link" {
			if (!($2 in known) || !($3 in known)) { print "unknown site in: " $0 > "/dev/stderr"; bad = 1 }
			if (NF % 2 != 1) { print "a key without a value in: " $0 > "/dev/stderr"; bad = 1 }
			if (current == "" || current == placement) { $1 = ""; sub(/^ /, ""); print > links }
			next
		}
		{ print "not understood: " $0 > "/dev/stderr"; bad = 1 }
		END {
			if (number > 7) { print "more than 7 sites" > "/dev/stderr"; bad = 1 }
			if (placement != "" && !(placement in placements)) { print "no placement " placement > "/dev/stderr"; bad = 1 }
			if (placement == "" && length(placements) > 0) {
				printf "name a placement:" > "/dev/stderr"; for (p in placements) printf " %s", p > "/dev/stderr"; print "" > "/dev/stderr"; bad = 1
			}
			exit bad
		}' "$file"
}

netem_arguments() { # the keys of one link -> the arguments of netem
	awk '{
		for (i = 1; i < NF; i += 2) v[$i] = $(i + 1)
		# A change keeps whatever it does not name, so every option is named every time.
		out = sprintf("limit 100000 delay %sms %sms %s%%", v["delay_ms"] + 0, v["jitter_ms"] + 0, v["correlation_percent"] + 0)
		if (v["jitter_ms"] + 0 > 0) out = out " distribution normal"
		loss = v["loss_percent"] + 0; burst = v["burst_packets"] + 0
		if (loss > 0 && burst > 1) {
			to_good = 100 / burst
			out = out sprintf(" loss gemodel %.6f%% %.6f%% 100%% 0%%", loss * to_good / (100 - loss), to_good)
		} else out = out sprintf(" loss random %s%%", loss)
		out = out sprintf(" reorder %s%% duplicate %s%% rate %sbit", v["reorder_percent"] + 0, v["duplicate_percent"] + 0, v["rate_mbit"] * 1000000)
		print out
	}' <<< "$1"
}

little_endian_words() { # decimal 64-bit numbers -> bytes for bpftool
	local number hexadecimal out="" index
	for number in "$@"; do
		printf -v hexadecimal '%016x' "$number"
		for index in 14 12 10 8 6 4 2 0; do
			out+="${hexadecimal:$index:2} "
		done
	done
	echo "$out"
}

# One-way delay samples in milliseconds, one a line, for a link: a file beside the profile (plain or gzip, a
# recorded trace; series_slot_ms says how long each sample lasts), or "generated"
# from the link's own delay and jitter: a normal series whose neighbours are alike (first-order autoregressive,
# alike over jitter_period_ms, 300 by default), brought to the exact mean and deviation asked. A delay that
# wanders in time, and not from packet to packet, is what keeps a path's packets in order.
series_samples() {
	local keys="$1" name
	name="$(field "$keys" series "")"
	if [ "$name" = generated ]; then
		awk -v seed="$2" '{
			for (i = 1; i < NF; i += 2) v[$i] = $(i + 1)
			period = ("jitter_period_ms" in v) ? v["jitter_period_ms"] : 300
			slot = ("series_slot_ms" in v) ? v["series_slot_ms"] : 10
			srand(seed); rho = exp(-slot / period); x = 0; count = 4096
			for (n = 0; n < count; n += 1) {
				z = sqrt(-2 * log(1 - rand())) * cos(6.283185307179586 * rand())
				x = rho * x + sqrt(1 - rho * rho) * z
				series[n] = x; sum += x; squares += x * x
			}
			mean = sum / count; deviation = sqrt(squares / count - mean * mean)
			for (n = 0; n < count; n += 1) {
				d = v["delay_ms"] + v["jitter_ms"] * (series[n] - mean) / deviation
				printf "%.3f\n", (d < 0 ? 0 : d)
			}
		}' <<< "$keys"
	else
		[ -f "$(cat "$state/profile_directory")/$name" ] || fail "no series file $name beside the profile"
		zcat -f "$(cat "$state/profile_directory")/$name" | awk '{ sub(/#.*/, "") } NF { print $1 + 0 }'
	fi
}

apply_link() { # "from to key value ...", and add|change
	local line="$1" verb="$2" from to keys from_number to_number engine device
	read -r from to keys <<< "$line"
	from_number="$(site_number "$from")"
	to_number="$(site_number "$to")"
	engine="$(cat "$state/engine")"
	device="${prefix}r${to_number}"
	if [ "$engine" = netem ]; then
		[ -z "$(field "$keys" series "")" ] || fail "a series needs --engine departure ($from to $to)"
		# shellcheck disable=SC2046
		inside "$router" tc qdisc "$verb" dev "$device" parent "1:$from_number" handle "$((10 + from_number)):" \
			netem $(netem_arguments "$keys")
		return
	fi
	local bpftool words series_offset=0 series_length=0 slot=0 delay
	bpftool="$(cat "$state/bpftool")"
	delay="$(field "$keys" delay_ms 0)"
	# This engine has no random delay for each packet: a link with jitter gets a series generated from its figures.
	if [ -z "$(field "$keys" series "")" ] && awk -v j="$(field "$keys" jitter_ms 0)" 'BEGIN { exit !(j > 0) }'; then
		keys="$keys series generated"
	fi
	if [ -n "$(field "$keys" series "")" ]; then
		series_offset="$(cat "$state/series_next")"
		local samples="$state/series_${from}_${to}"
		series_samples "$keys" "$((from_number * 8 + to_number))" > "$samples"
		series_length="$(wc -l < "$samples")"
		[ "$series_length" -gt 0 ] || fail "an empty series for $from to $to"
		[ "$((series_offset + series_length))" -le "$series_capacity" ] || fail "the series map is full"
		echo "$((series_offset + series_length))" > "$state/series_next"
		slot="$(awk -v ms="$(field "$keys" series_slot_ms 10)" 'BEGIN { printf "%d", ms * 1000000 }')"
		awk -v offset="$series_offset" -v map="$program_directory/maps/long_haul_series" '{
			k = offset + NR - 1; u = int($1 * 1000 + 0.5)
			printf "map update pinned %s key %d %d %d %d value %d %d %d %d\n", map,
				k % 256, int(k / 256) % 256, int(k / 65536) % 256, int(k / 16777216) % 256,
				u % 256, int(u / 256) % 256, int(u / 65536) % 256, int(u / 16777216) % 256
		}' "$samples" > "$state/series_batch"
		root "$bpftool" batch file "$state/series_batch" > /dev/null
		delay=0 # the samples are the whole delay
	fi
	# shellcheck disable=SC2046
	words="$(little_endian_words 1 $(awk -v delay="$delay" -v offset="$series_offset" -v length_="$series_length" -v slot="$slot" '{
		for (i = 1; i < NF; i += 2) v[$i] = $(i + 1)
		loss = v["loss_percent"] / 100; burst = v["burst_packets"] + 0; full = 4294967296
		if (loss > 0 && burst > 1) { to_good = full / burst; to_bad = full * loss / burst / (1 - loss); in_bad = full; in_good = 0 }
		else { to_good = 0; to_bad = 0; in_bad = 0; in_good = full * loss }
		printf "%d %d %d %d %d %d %d %d %d 0 0 0 0 0", delay * 1000000, offset, length_, slot, to_bad, to_good, in_bad, in_good, v["rate_mbit"] * 1000000
	}' <<< "$keys"))"
	# shellcheck disable=SC2086
	root "$bpftool" map update pinned "$program_directory/maps/long_haul_pairs" \
		key $((from_number * 8 + to_number)) 0 0 0 value hex $words
}

command_up() {
	local profile="" placement="" engine=netem
	while [ "$#" -gt 0 ]; do
		case "$1" in
		--engine) engine="$2"; shift 2 ;;
		*) if [ -z "$profile" ]; then profile="$1"; else placement="$1"; fi; shift ;;
		esac
	done
	[ -n "$profile" ] || fail "up <profile> [placement] [--engine netem|departure]"
	[ -f "$profile" ] || profile="$here/profiles/$profile.profile"
	[ -f "$profile" ] || fail "no profile $profile"
	case "$engine" in netem | departure) ;; *) fail "no engine $engine (netem or departure)" ;; esac
	root true || fail "sudo without a prompt is needed"
	local left
	left="$(leftovers)"
	[ -z "$left" ] || fail "leftovers exist; run down first, or remove them by hand:"$'\n'"$left"

	root mkdir "$state"
	root chown "$(id -u):$(id -g)" "$state"
	echo "$engine" > "$state/engine"
	dirname "$(readlink -f "$profile")" > "$state/profile_directory"
	echo "$(basename "$profile" .profile) ${placement:-all}" > "$state/profile"
	echo 0 > "$state/series_next"
	: > "$state/sites"
	: > "$state/links"
	read_profile "$profile" "$placement" || { root rm -rf "$state"; fail "the profile did not read"; }

	# The modules stay loaded afterwards; that is the one thing down does not undo.
	root modprobe -a sch_netem sch_prio sch_fq cls_u32 cls_bpf 2> /dev/null || true
	root ip netns add "$router"
	inside "$router" ip link set lo up
	inside "$router" sysctl -qw net.ipv4.ip_forward=1
	local number name
	while read -r number name; do
		root ip netns add "$prefix$name"
		root ip link add "${prefix}r$number" netns "$router" type veth peer name "${prefix}s$number" netns "$prefix$name"
		inside "$router" ip address add "$network.$number.1/24" dev "${prefix}r$number"
		inside "$router" ip link set "${prefix}r$number" up
		inside "$prefix$name" ip link set lo up
		inside "$prefix$name" ip address add "$network.$number.2/24" dev "${prefix}s$number"
		inside "$prefix$name" ip link set "${prefix}s$number" up
		inside "$prefix$name" ip route add default via "$network.$number.1"
		# A test datagram is counted as it arrives and then dropped, so no error message travels back for it.
		inside "$prefix$name" nft -f - <<- RULES
			table ip ${prefix}probe {
				chain input { type filter hook input priority 0; udp dport $probe_port drop; }
			}
		RULES
	done < "$state/sites"

	if [ "$engine" = departure ]; then
		local bpftool compiler
		bpftool="$(find_bpftool)" || fail "no working bpftool (name one in BPFTOOL)"
		echo "$bpftool" > "$state/bpftool"
		compiler="${BPF_CLANG:-clang}"
		"$compiler" -O2 -g -target bpf -I"/usr/include/$(uname -m)-linux-gnu" -c "$departure_source" \
			-o "$state/long_haul_departure.o" || fail "the BPF program did not compile (name a clang in BPF_CLANG)"
		root mkdir "$program_directory"
		root mount -t bpf bpf "$program_directory"
		root "$bpftool" prog load "$state/long_haul_departure.o" "$program_directory/program" type classifier \
			pinmaps "$program_directory/maps" || fail "the kernel refused the BPF program"
	fi
	while read -r number name; do
		local device="${prefix}r$number"
		if [ "$engine" = netem ]; then
			# Band 8 takes whatever no filter claims; bands 1 to 7 are the source sites.
			inside "$router" tc qdisc add dev "$device" root handle 1: prio bands 8 priomap 7 7 7 7 7 7 7 7 7 7 7 7 7 7 7 7
			local other
			for other in $(awk '{ print $1 }' "$state/sites"); do
				inside "$router" tc filter add dev "$device" parent 1: protocol ip prio 1 u32 \
					match ip src "$network.$other.0/24" flowid "1:$other"
			done
		else
			inside "$router" tc qdisc add dev "$device" root fq limit 100000 flow_limit 100000
			inside "$router" tc qdisc add dev "$device" clsact
			inside "$router" tc filter add dev "$device" egress bpf direct-action pinned "$program_directory/program"
		fi
	done < "$state/sites"
	local line
	while read -r line; do
		apply_link "$line" add
	done < "$state/links"
	echo "long haul: up, $(cat "$state/profile"), engine $engine"
	awk '{ printf "  %s\n", $2 }' "$state/sites"
}

command_down() {
	root true || fail "sudo without a prompt is needed"
	local unit namespace
	if [ -f "$state/measure_process" ]; then
		root kill "$(cat "$state/measure_process")" 2> /dev/null || true
	fi
	for unit in $(systemctl list-units --all --plain --no-legend "${prefix}*.service" 2> /dev/null | awk '{ print $1 }'); do
		root systemctl stop "$unit" 2> /dev/null || true
		root systemctl reset-failed "$unit" 2> /dev/null || true
	done
	for namespace in $(ip netns list 2> /dev/null | awk -v p="$prefix" 'index($1, p) == 1 { print $1 }'); do
		# Whatever still runs in the namespace would keep its links alive.
		local process
		for process in $(root ip netns pids "$namespace" 2> /dev/null); do
			root kill "$process" 2> /dev/null || true
		done
		root ip netns delete "$namespace"
	done
	if mountpoint -q "$program_directory" 2> /dev/null; then
		root rm -rf "$program_directory/program" "$program_directory/maps"
		root umount "$program_directory"
	fi
	[ ! -d "$program_directory" ] || root rmdir "$program_directory"
	root rm -rf "$state"
	local left
	left="$(leftovers)"
	[ -z "$left" ] || fail "down left these behind:"$'\n'"$left"
	echo "long haul: down"
}

command_status() {
	if [ ! -f "$state/sites" ]; then
		echo "long haul: nothing is up"
		leftovers
		return 0
	fi
	echo "profile: $(cat "$state/profile")   engine: $(cat "$state/engine")"
	echo "sites:"
	awk -v network="$network" '{ printf "  %-12s %s.%d.2\n", $2, network, $1 }' "$state/sites"
	echo "links (directed):"
	sed 's/^/  /' "$state/links"
	local number name
	while read -r number name; do
		echo "queue toward $name:"
		inside "$router" tc -s qdisc show dev "${prefix}r$number" | grep -E '^qdisc| Sent ' | sed 's/^/  /'
	done < "$state/sites"
	systemctl list-units --all --plain --no-legend "${prefix}*.service" 2> /dev/null | sed 's/^/unit: /'
}

run_in_site() { # site, then a command, as the calling user
	local site="$1"
	shift
	site_number "$site" > /dev/null
	root nsenter --net="/run/netns/$prefix$site" -- setpriv --reuid="$(id -u)" --regid="$(id -g)" --init-groups -- \
		env HOME="$HOME" USER="$(id -un)" PATH="$PATH" "$@"
}

command_exec() {
	need_up
	local site="${1:-}"
	[ "${2:-}" = "--" ] && [ "$#" -ge 3 ] || fail "exec <site> -- <command>"
	shift 2
	run_in_site "$site" "$@"
}

command_start() {
	need_up
	local site="${1:-}" name="${2:-}"
	[ "${3:-}" = "--" ] && [ "$#" -ge 4 ] || fail "start <site> <name> -- <command>"
	shift 3
	site_number "$site" > /dev/null
	root systemd-run --quiet --collect --unit="$prefix$name" \
		--property=NetworkNamespacePath="/run/netns/$prefix$site" \
		--property=User="$(id -un)" --setenv=HOME="$HOME" --setenv=PATH="$PATH" \
		--property=StandardOutput="append:$state/$name.out" --property=StandardError="append:$state/$name.out" "$@"
	echo "long haul: started $prefix$name in $site; its output is $state/$name.out"
}

command_set() {
	need_up
	local from="${1:-}" to="${2:-}"
	[ "$#" -ge 4 ] || fail "set <from> <to> <key> <value>..."
	shift 2
	local old new verb=change
	old="$(awk -v f="$from" -v t="$to" '$1 == f && $2 == t' "$state/links")"
	[ -n "$old" ] || { old="$from $to"; verb=add; }
	new="$(awk -v changes="$*" '{
		count = split(changes, c, " ")
		for (i = 3; i < NF; i += 2) { order[++n] = $i; v[$i] = $(i + 1) }
		for (i = 1; i < count; i += 2) { if (!(c[i] in v)) order[++n] = c[i]; v[c[i]] = c[i + 1] }
		out = $1 " " $2
		for (i = 1; i <= n; i += 1) out = out " " order[i] " " v[order[i]]
		print out
	}' <<< "$old")"
	apply_link "$new" "$verb"
	awk -v f="$from" -v t="$to" '!($1 == f && $2 == t)' "$state/links" > "$state/links.new"
	echo "$new" >> "$state/links.new"
	mv "$state/links.new" "$state/links"
	echo "long haul: $new"
}

# A program that only dials 127.0.0.1 reaches another site: its datagrams to the port are rewritten to that
# site's address as they leave, and the answers are rewritten back. The rules die with the namespace.
command_loopback() {
	need_up
	local site="${1:-}" to="${2:-}" port="${3:-}"
	[ -n "$port" ] || fail "loopback <site> <to_site> <port>"
	local number to_number
	number="$(site_number "$site")"
	to_number="$(site_number "$to")"
	inside "$prefix$site" sysctl -qw net.ipv4.conf.all.route_localnet=1
	inside "$prefix$site" nft -f - <<- RULES
		table ip ${prefix}loopback {
			chain output {
				type nat hook output priority -100;
				ip daddr 127.0.0.1 udp dport $port dnat to $network.$to_number.2
			}
			chain postrouting {
				type nat hook postrouting priority 100;
				ip saddr 127.0.0.1 oifname "${prefix}s$number" snat to $network.$number.2
			}
		}
	RULES
	echo "long haul: in $site, 127.0.0.1:$port (UDP) now reaches $to"
}

command_address() {
	need_up
	echo "$network.$(site_number "${1:-}").2"
}

# Test datagrams. Each ends in 32 bytes no other datagram has, which is how measure tells them apart.
command_probe() {
	need_up
	local from="${1:-}" to="${2:-}" packets="${3:-1000}" each_second="${4:-100}" bytes="${5:-100}"
	[ -n "$to" ] || fail "probe <from> <to> [packets] [each_second] [bytes]"
	local address
	address="$network.$(site_number "$to").2"
	# shellcheck disable=SC2016
	run_in_site "$from" bash -c '
		address="$1"; port="$2"; packets="$3"; each_second="$4"; bytes="$5"
		padding="$(printf "%*s" "$((bytes > 32 ? bytes - 32 : 0))" "")"
		# The pause is a read that times out, on a pipe nothing writes to.
		pipe="$(mktemp -u)"; mkfifo "$pipe"; exec 8<> "$pipe"; rm -f "$pipe"
		exec 9> "/dev/udp/$address/$port"
		# The pause is a fixed time, less what a turn of the loop itself takes, measured over the first hundred.
		# A schedule by the wall clock would send a burst whenever that clock is stepped, as the clock of a
		# virtual machine is; the only steady clock a shell has is too coarse to schedule by.
		pause="$(awk -v r="$each_second" "BEGIN { printf \"%.6f\", 1 / r }")"
		read -r began _ < /proc/uptime
		for ((sequence = 0; sequence < packets; sequence += 1)); do
			printf "%s%016d%08x%08x" "$padding" "$sequence" "$$" "$RANDOM$RANDOM" >&9 2> /dev/null || true
			read -rt "$pause" -u 8 || true
			if [ "$sequence" -eq 99 ]; then
				read -r now _ < /proc/uptime
				pause="$(awk -v r="$each_second" -v took="$now" -v began="$began" "BEGIN { p = 2 / r - (took - began) / 100; printf \"%.6f\", (p > 0.0005 ? p : 0.0005) }")"
			fi
		done' probe "$address" "$probe_port" "$packets" "$each_second" "$bytes"
}

# One line for each UDP datagram a site sends (as it is queued, before any shaping) and one for each it
# receives, stamped by the one kernel clock both ends share. The last 16 bytes identify the datagram.
command_measure() {
	need_up
	local seconds="${1:-}" file="${2:-}"
	[ -n "$file" ] || fail "measure <seconds> <file>"
	local point offset letter
	echo 'BEGIN { printf("ready\n"); }' > "$state/measure.bt"
	for point in "net_dev_queue 14 q" "netif_receive_skb 0 r"; do
		read -r point offset letter <<< "$point"
		# A queued frame starts at its Ethernet header, a received one at its IP header.
		sed -e "s/POINT/$point/; s/OFFSET/$offset/; s/LETTER/$letter/" >> "$state/measure.bt" << 'TRACE'
tracepoint:net:POINT
/ strncmp(str(args->name), "lh_s", 4) == 0 /
{
	$skb = (struct sk_buff *)args->skbaddr;
	$ip = $skb->data + OFFSET;
	if (*(uint8 *)($ip + 9) == 17) {
		$length = (*(uint8 *)($ip + 2) << 8) | *(uint8 *)($ip + 3);
		if ($length >= 44) {
			printf("LETTER %llu %08x %08x %04x %04x %u %016llx%016llx\n", nsecs,
				*(uint32 *)($ip + 12), *(uint32 *)($ip + 16), *(uint16 *)($ip + 20), *(uint16 *)($ip + 22), $length,
				*(uint64 *)($ip + $length - 16), *(uint64 *)($ip + $length - 8));
		}
	}
}
TRACE
	done
	: > "$file"
	# Where the kernel's build tree is absent, bpftrace still asks for one header of it; an empty one serves,
	# because the types come from the kernel's own type information.
	local kernel_source="/lib/modules/$(uname -r)/build"
	if [ ! -f "$kernel_source/include/linux/kconfig.h" ]; then
		kernel_source="$state/kernel"
		mkdir -p "$kernel_source/include/linux"
		: > "$kernel_source/include/linux/kconfig.h"
	fi
	root env BPFTRACE_PERF_RB_PAGES=1024 BPFTRACE_KERNEL_SOURCE="$kernel_source" timeout --signal=INT "$seconds" bpftrace "$state/measure.bt" >> "$file" 2>&1 &
	echo "$!" > "$state/measure_process"
	local attempt
	for attempt in $(seq 100); do
		grep -qs '^ready' "$file" && break
		[ "$attempt" -lt 100 ] || fail "the trace did not attach"
		sleep 0.2
	done
	echo "long haul: measuring for $seconds seconds into $file"
	wait || true
	rm -f "$state/measure_process"
}

command_report() {
	local file="${1:-}" rows="${2:-}"
	[ -f "$file" ] || fail "report <file> [--rows]"
	need_up
	command -v gawk > /dev/null || fail "report needs gawk"
	gawk -v rows="$rows" -v sites_file="$state/sites" -v links_file="$state/links" '
		function site_of(address,    number) { number = strtonum("0x" substr(address, 3, 2)); return (number in site) ? site[number] : "" }
		function percentile(sorted, count, p,    index_) { index_ = int(count * p + 0.999999); if (index_ < 1) index_ = 1; return sorted[index_] / 1000000 }
		BEGIN {
			while ((getline line < sites_file) > 0) { split(line, part, " "); site[part[1]] = part[2] }
			while ((getline line < links_file) > 0) {
				count = split(line, part, " "); pair = part[1] ">" part[2]
				for (i = 3; i < count; i += 2) asked[pair, part[i]] = part[i + 1]
			}
		}
		/Lost [0-9]+ events/ { lost_events += $2 }
		$1 != "q" && $1 != "r" { next }
		{
			# The address is printed as the processor read it, its last byte on the wire is the first two digits.
			from = site_of($3); to = site_of($4)
			if (from == "" || to == "" || substr($3, 1, 2) != "02" || substr($4, 1, 2) != "02") next
			pair = from ">" to; key = $3 $4 $5 $6 $7 $8; last = $2
			if ($1 == "q") {
				if (key in sent_at) next
				sent_at[key] = $2; sent[pair] += 1; order[key] = sent[pair]; when[pair, sent[pair]] = $2
				if (!(pair in seen)) { seen[pair] = 1; pairs[++pair_count] = pair }
				next
			}
			if (!(key in sent_at)) next
			if (key in arrived) { duplicate[pair] += 1; next }
			arrived[key] = 1; got[pair, order[key]] = 1
			delay[pair][++received[pair]] = $2 - sent_at[key]
			if (order[key] < newest[pair]) late[pair] += 1; else newest[pair] = order[key]
		}
		END {
			if (lost_events) printf "WARNING the trace itself lost %d events; the loss figures are too high\n", lost_events
			if (rows == "") printf "%-22s %6s %6s %7s %6s %6s %7s %5s | %8s %8s %8s %8s | %8s %8s %6s %5s\n", "pair", "sent", "got", "loss%", "bursts", "burst", "late%", "dup", "min", "median", "p95", "max", "asked", "asked95", "loss%", "burst"
			for (p = 1; p <= pair_count; p += 1) {
				pair = pairs[p]; counted = 0; lost = 0; bursts = 0; run = 0
				# A datagram sent in the last two seconds may still be on its way.
				for (i = 1; i <= sent[pair]; i += 1) {
					if (when[pair, i] > last - 2000000000) break
					counted += 1
					if ((pair, i) in got) { run = 0 } else { lost += 1; if (run == 0) bursts += 1; run += 1 }
				}
				count = received[pair]
				if (count > 0) { asort(delay[pair], sorted) } else { delete sorted; sorted[1] = 0 }
				want = ((pair, "delay_ms") in asked) ? asked[pair, "delay_ms"] : "-"
				want95 = (want == "-") ? "-" : sprintf("%.2f", want + 1.645 * asked[pair, "jitter_ms"])
				want_loss = ((pair, "loss_percent") in asked) ? asked[pair, "loss_percent"] : "-"
				want_burst = ((pair, "burst_packets") in asked) ? asked[pair, "burst_packets"] : "-"
				format = (rows == "") ? "%-22s %6d %6d %7.3f %6d %6.2f %7.3f %5d | %8.2f %8.2f %8.2f %8.2f | %8s %8s %6s %5s\n" : "%s %d %d %.4f %d %.3f %.4f %d %.3f %.3f %.3f %.3f %s %s %s %s\n"
				printf format, pair, counted, counted - lost, (counted ? 100 * lost / counted : 0), bursts, (bursts ? lost / bursts : 0),
					(count ? 100 * late[pair] / count : 0), duplicate[pair] + 0,
					sorted[1] / 1000000, percentile(sorted, count, 0.5), percentile(sorted, count, 0.95), sorted[count ? count : 1] / 1000000,
					want, want95, want_loss, want_burst
			}
		}' "$file"
}

command_snapshot() {
	echo "# namespaces"
	ip netns list | awk '{ print $1 }' | sort
	echo "# links of the default namespace"
	ip -o link show | awk -F': ' '{ print $2 }'
	echo "# queues of the default namespace"
	tc qdisc show
	echo "# filters of loopback0, if there is one"
	tc filter show dev loopback0 2> /dev/null || true
	tc filter show dev loopback0 ingress 2> /dev/null || true
	echo "# paths and units of this script"
	leftovers
}

command="${1:-}"
[ "$#" -gt 0 ] && shift
case "$command" in
up | down | status | exec | start | set | loopback | probe | measure | report | snapshot | address) "command_$command" "$@" ;;
*)
	sed -n '2,/^set -euo/p' "${BASH_SOURCE[0]}" | sed '$d; s/^# \{0,1\}//'
	exit 2
	;;
esac

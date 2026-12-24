#!/usr/bin/env bash
# actor_scan -- the authority's sources name no thread, lock, private event loop, blocking socket call, sleep, system clock, system random source or fork, but for a list of files that may only shrink, with planted controls
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# The authority runs as coroutines on the one run loop, with time, randomness and sockets from Flow, so the
# simulator sees all of it. The files that are not there yet are listed with a count each. Needs no build.
step "The authority's sources hold to the list" <<'STEP'
bash gates/scripts/actor_scan.sh "$ROOT" gates/scripts/actor_scan_exceptions.tsv
STEP

plant() { # the scanned sources, copied to $WORK/$1
	mkdir -p "$WORK/$1"
	git -C "$ROOT" ls-files fdbserver/islandauthority packaging/netphys-flow fdbserver/netphys \
		fdbserver/spatial_fabric/state_machine.h fdbserver/workloads | tar -C "$ROOT" -cf - -T - | tar -C "$WORK/$1" -xf -
}
export -f plant

step -a "Control: a std::thread planted in the role is caught" <<'STEP'
plant thread
printf '#include <thread>\nstatic std::thread planted;\n' >> "$WORK/thread/fdbserver/islandauthority/IslandAuthority.cpp"
if bash gates/scripts/actor_scan.sh "$WORK/thread" gates/scripts/actor_scan_exceptions.tsv > "$WORK/thread.log"; then
	echo "control: the scan passed a role with a planted std::thread"
	exit 1
fi
grep -F 'NOT AN ACTOR, and not on the list: fdbserver/islandauthority/IslandAuthority.cpp has 1' "$WORK/thread.log"
STEP

step -a "Control: one more sleep in a listed file is seen to rise" <<'STEP'
plant rise
printf 'static void planted() { nanosleep(nullptr, nullptr); }\n' >> "$WORK/rise/fdbserver/netphys/netphysd_main.cpp"
if bash gates/scripts/actor_scan.sh "$WORK/rise" gates/scripts/actor_scan_exceptions.tsv > "$WORK/rise.log"; then
	echo "control: the scan passed a listed file whose count rose"
	exit 1
fi
grep -E '^ROSE: fdbserver/netphys/netphysd_main.cpp has ' "$WORK/rise.log"
STEP

step -a "Control: a new file with a private event loop is caught" <<'STEP'
plant loop
printf 'static int planted() { return epoll_create1(0); }\n' > "$WORK/loop/packaging/netphys-flow/planted.cpp"
if bash gates/scripts/actor_scan.sh "$WORK/loop" gates/scripts/actor_scan_exceptions.tsv > "$WORK/loop.log"; then
	echo "control: the scan passed a new file with epoll in it"
	exit 1
fi
grep -F 'NOT AN ACTOR, and not on the list: packaging/netphys-flow/planted.cpp has 1' "$WORK/loop.log"
STEP

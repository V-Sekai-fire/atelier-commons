#!/usr/bin/env bash
# presence -- two real clients see each other as walking bodies on a desk of the gate's own, with three planted controls
#
# What runs where. The judge's own test, the builds, the database, the authority, its bot and the judge run in Linux. The
# client's engine is a Windows program at the pinned build, so the two clients need Windows: this gate passes only in WSL
# on a Windows desk. Anywhere else, and where any other part is missing, it fails and says which. It never passes without
# the clients.
#
# The authority is the program that .#netphysd builds from this tree, or the one that PRESENCE_NETPHYSD names, which
# PRESENCE_COMMIT says the source of. Its SHA-256 is printed, and live_desk_run.sh holds every run to it. NO RESULT fails
# the gate too, and says nothing about presence: the server was down, was another build, started again during the run, or
# server or client had no time to work.
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

export PRESENCE_PORT="${PRESENCE_PORT:-24901}" # UDP, and TCP on the port after it
export LIVE_DESK_UNITS="presence-gate-$PRESENCE_PORT" LIVE_DESK_PORT="$PRESENCE_PORT"
export LIVE_DESK_FDB_PORT="${PRESENCE_FDB_PORT:-4901}" LIVE_DESK_STATE="$WORK/desk" LIVE_DESK_ENVIRONMENT=/dev/null

step -t 300 "The judge passes two people who were there, and holds seven planted records to be no pass" <<'STEP'
python3 gates/scripts/presence_judge_test.py
STEP

step -a -t 60 "Every part of the live run is here" <<'STEP'
missing=0
need() { # what is wrong when the command after it fails
	local what="$1"
	shift
	"$@" > /dev/null 2>&1 || { echo "MISSING: $what"; missing=1; }
}
need "Windows. The client's engine is a Windows program at the pinned build, so run this gate in WSL on a Windows desk" \
	bash -c 'command -v wslpath && cd /mnt/c && cmd.exe /c ver < /dev/null'
need "systemd's user units, which the desk is made of" systemctl --user show-environment
need "client/desk/live_desk_run.sh, which holds a run to one server program. It comes with the authority's side of people" \
	test -f client/desk/live_desk_run.sh
need "LIVE_DESK_UNITS in live_desk_start.sh and live_desk_stop.sh. Without it this gate would stop the desk that others use" \
	bash -c 'grep -q LIVE_DESK_UNITS client/desk/live_desk_start.sh && grep -q LIVE_DESK_UNITS client/desk/live_desk_stop.sh'
[ -n "${PRESENCE_NETPHYSD:-}" ] ||
	need "people in netphysd: this tree's has no NETPHYSD_PEOPLE, so two clients can never see each other through it" \
		grep -q NETPHYSD_PEOPLE fdbserver/netphys/netphysd_main.cpp
if [ -n "${PRESENCE_NETPHYSD:-}" ]; then
	need "PRESENCE_COMMIT, the source of the program that PRESENCE_NETPHYSD names" test -n "${PRESENCE_COMMIT:-}"
	need "the program that PRESENCE_NETPHYSD names: $PRESENCE_NETPHYSD" test -x "$PRESENCE_NETPHYSD"
fi
exit "$missing"
STEP

step "Build the desk's programs and fetch the client's engine" <<'STEP'
for output in fdbserver fdbcli seed avbd-guest netphys-loadclient client-engine-windows; do
	nix build --print-build-logs ".#$output" -o "$WORK/$output"
done
if [ -n "${PRESENCE_NETPHYSD:-}" ]; then
	netphysd="$PRESENCE_NETPHYSD" commit="$PRESENCE_COMMIT"
else
	nix build --print-build-logs .#netphysd -o "$WORK/netphysd"
	netphysd="$WORK/netphysd/bin/netphysd"
	commit="$(git rev-parse HEAD)$(git diff --quiet HEAD -- || echo +changed)"
fi
mkdir "$WORK/authority"
cp -L "$netphysd" "$WORK/authority/netphysd"
chmod u+wx "$WORK/authority/netphysd"
sha256="$(sha256sum < "$WORK/authority/netphysd" | cut -d' ' -f1)"
echo "$sha256 $commit netphysd" > "$WORK/authority/BUILD"
echo "the authority: sha256 $sha256, built from $commit"

# The store keeps the engine as plain files, which Windows runs and WSL does not start.
mkdir "$WORK/engine"
cp -L "$WORK"/client-engine-windows/*editor*.exe "$WORK/engine/"
chmod u+wx "$WORK/engine"/*.exe
cp -r client "$WORK/project"
engine="$WORK/engine/godot.windows.editor.double.x86_64.console.exe"
[ -x "$engine" ] || { echo "MISSING: $engine: .#client-engine-windows has no console editor"; exit 1; }
echo "the client's engine: sha256 $(sha256sum < "$engine" | cut -d' ' -f1)"
cat > "$WORK/programs.sh" <<EOF
export FDB_SERVER="$WORK/fdbserver/bin/fdbserver" FDB_CLI="$WORK/fdbcli/bin/fdbcli" SEED="$WORK/seed/bin/seed"
export LOADCLIENT="$WORK/netphys-loadclient/bin/netphys_loadclient" GUEST_ELF="$WORK/avbd-guest/share/cube.elf"
export NETPHYSD="$WORK/authority/netphysd" AUTHORITY_SHA256="$sha256" AUTHORITY_COMMIT="$commit"
export ENGINE="$engine" PROJECT="$WORK/project"
EOF
timeout 600 "$engine" --headless --path "$(wslpath -w "$WORK/project")" --import > "$WORK/import.out" 2>&1 < /dev/null ||
	{ tail -20 "$WORK/import.out"; echo "the client's project was not imported"; exit 1; }
STEP

step -t 300 "Start a desk of the gate's own" <<'STEP'
. "$WORK/programs.sh"
# Stops the desk's units when the gate ends, however it ends (lib.sh, finish).
nohup bash -c 'trap "bash client/desk/live_desk_stop.sh; kill \$waits; exit" TERM; sleep infinity & waits=$!; wait' \
	> "$WORK/stop.out" 2>&1 &
echo $! >> "$WORK/background.pid"
bash client/desk/live_desk_start.sh
STEP

step -t 400 "Two people see each other walk" <<'STEP'
bash gates/scripts/presence_live.sh both
STEP

step -t 400 "Control: hands drawn on the wrong side are caught" <<'STEP'
bash gates/scripts/presence_live.sh swap-hands
STEP

step -t 400 "Control: a person under another's name is caught" <<'STEP'
bash gates/scripts/presence_live.sh swap-names
STEP

step -t 400 "Control: a person who has gone is not seen as there" <<'STEP'
bash gates/scripts/presence_live.sh leaves
STEP

step -t 120 "A server of another build, and one that is stopped during the run, give no result" <<'STEP'
bash gates/scripts/presence_live.sh no-result
STEP

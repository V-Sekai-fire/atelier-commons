#!/usr/bin/env bash
# island_edge -- the recruited island authority on a real network: its edge on a cluster of its own, and the desk whose authority it is, each with controls that must fail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "A session's token is not the run's own generator's, and a planted one that is gets caught" <<'STEP'
bash gates/scripts/check_session_token.sh
sed 's/uint64_t drawn = draw_token();/uint64_t drawn = deterministicRandom()->randomUInt64();/' fdbserver/islandauthority/island_relay.cpp > "$WORK/planted.cpp"
if bash gates/scripts/check_session_token.sh "$WORK/planted.cpp"; then
	echo "control: a token from the run's generator passed"
	exit 1
fi
STEP

step "Build the server, the tools, the seeder, the guest and the headless clients" <<'STEP'
for output in fdbserver fdbcli seed avbd-guest netphys-loadclient netphys-wtclient client-engine-windows; do
	nix build --print-build-logs ".#$output" -o "$WORK/$output"
done
cat > "$WORK/programs.sh" <<EOF
export FDBSERVER="$WORK/fdbserver/bin/fdbserver" FDB_SERVER="$WORK/fdbserver/bin/fdbserver"
export FDBCLI="$WORK/fdbcli/bin/fdbcli" FDB_CLI="$WORK/fdbcli/bin/fdbcli" SEED="$WORK/seed/bin/seed"
export GUEST_ELF="$WORK/avbd-guest/share/cube.elf" LOADCLIENT="$WORK/netphys-loadclient/bin/netphys_loadclient"
export WTCLIENT="$WORK/netphys-wtclient/bin/netphys_wtclient"
export ENGINE="$WORK/client-engine-windows/godot.windows.editor.double.x86_64.console.exe"
EOF
STEP

step -a "A cube is grabbed through the role's edge on a real UDP port" <<'STEP'
. "$WORK/programs.sh"
bash gates/scripts/island_edge_real.sh
STEP

step -a "The role's desk serves its certificate's hash and zone 7777" <<'STEP'
. "$WORK/programs.sh"
bash gates/scripts/island_desk.sh
STEP

step -a "People are relayed at the full rate while the role steps a pile" <<'STEP'
. "$WORK/programs.sh"
bash gates/scripts/island_presence.sh
STEP

# The engine is a Windows program, so this step needs WSL.
step -a "The real client carries a cube through the role, and a second participant sees it" <<'STEP'
. "$WORK/programs.sh"
bash gates/scripts/island_client.sh
STEP

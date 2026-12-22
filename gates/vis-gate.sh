#!/usr/bin/env bash
# vis-gate -- four bots on a live netphysd: each stands at its place and sees who it must; prints the 50 m verdict
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# What NetphysVisGate.h is to say of the server. netphysd feeds every cube to every session, so today the verdict is
# "fail" because players see too much. The change that gives each player its own halo sets this to "pass"; until then
# an unexpected "pass" fails here too, since it would mean that the gate stopped seeing the leak.
export VIS_GATE_EXPECT="${VIS_GATE_EXPECT:-fail}"
export VIS_GATE_FDB_PORT="${VIS_GATE_FDB_PORT:-4806}" VIS_GATE_PORT="${VIS_GATE_PORT:-7463}"

step "Build the server, the seeder, the guest and the bots" <<'STEP'
for output in fdbserver seed netphysd avbd-guest netphys-loadclient; do
  nix build --print-build-logs ".#$output" -o "$WORK/$output"
done
STEP

step -t 120 "Start a one-process database and netphysd" <<'STEP'
mkdir -p "$WORK/data" "$WORK/logs" && mkdir -m 700 "$WORK/certs"
cluster="$WORK/fdb.cluster" elf="$WORK/avbd-guest/share/cube.elf"
echo "vis:gate@127.0.0.1:$VIS_GATE_FDB_PORT" > "$cluster"
nohup "$WORK/fdbserver/bin/fdbserver" -p "127.0.0.1:$VIS_GATE_FDB_PORT" -C "$cluster" -d "$WORK/data" -L "$WORK/logs" \
  > "$WORK/fdbserver.out" 2>&1 &
echo $! >> "$WORK/background.pid"
timeout 60 "$WORK/fdbserver/bin/fdbcli" -C "$cluster" --exec 'configure new single ssd'
SEED_ZONES=7777 SEED_PLAYERS=101,102,103,104 "$WORK/seed/bin/seed" "$cluster" "$elf"
(umask 077 && head -c 32 /dev/urandom | base64 -w0 > "$WORK/certs/ca-seed.b64")
NETPHYSD_CLUSTER_FILE="$cluster" NETPHYSD_GUEST_SHA="$(sha256sum "$elf" | cut -d' ' -f1)" NETPHYSD_ZONE=7777 \
  NETPHYSD_CERT_DIR="$WORK/certs" NETPHYSD_CA_SEED_FILE="$WORK/certs/ca-seed.b64" NETPHYSD_MTLS=0 \
  NETPHYSD_PORT="$VIS_GATE_PORT" NETPHYSD_HASH_PORT="$((VIS_GATE_PORT + 1))" \
  nohup "$WORK/netphysd/bin/netphysd" > "$WORK/netphysd.out" 2>&1 &
echo $! >> "$WORK/background.pid"
for _ in $(seq 60); do
  if grep -Fqs 'serving WebTransport' "$WORK/netphysd.out"; then exit 0; fi
  sleep 0.5
done
cat "$WORK/netphysd.out"; exit 1
STEP

# The roster of visgate_differential: 101, 102 and 103 are in each other's halo, 104 is in nobody's.
step -t 120 "Every bot stands at its place, misses nobody, and the verdict is the expected one" <<'STEP'
printf '101 0 1 0 0\n102 10 1 0 0\n103 20 1 0 3\n104 200 1 0 0\n' > "$WORK/roster"
"$WORK/netphys-loadclient/bin/netphys_loadclient" run --cert-dir "$WORK/certs" --port "$VIS_GATE_PORT" \
  --roster "$WORK/roster" --travel-speed 20 --hertz 30 --warmup 2 --seconds 8 > "$WORK/verdict.json" 2> "$WORK/bots.err" \
  || { tail -5 "$WORK/bots.err"; echo "the observations are not sound"; }
python3 gates/scripts/check_vis_verdict.py "$WORK/verdict.json" --expect "$VIS_GATE_EXPECT"
STEP

step -t 120 "A bot put beside its place is named, and there is no verdict" <<'STEP'
"$WORK/netphys-loadclient/bin/netphys_loadclient" run --cert-dir "$WORK/certs" --port "$VIS_GATE_PORT" \
  --roster "$WORK/roster" --misplace 103 --travel-speed 20 --hertz 30 --warmup 2 --seconds 3 \
  > "$WORK/misplaced.json" 2> "$WORK/bots.err" && { echo "the client called a misplaced bot sound"; exit 1; }
python3 gates/scripts/check_vis_verdict.py "$WORK/misplaced.json" --expect unsound --misplaced 103
STEP

#!/usr/bin/env bash
# Minimal single-node fork FoundationDB (8.0.1) on Fly, tagged with the leader datacenter id.
# All durable state (cluster file, data, the configured marker) lives on the /data volume, so a
# restart resumes the same database instead of re-creating it.
set -uo pipefail
export PATH=/opt/fdb/bin:$PATH
DATA=/data
mkdir -p "$DATA/data" "$DATA/logs"
CLUSTER="$DATA/fdb.cluster"
if [ ! -s "$CLUSTER" ]; then
  echo "fdb:$(head -c 8 /dev/urandom | od -An -tx1 | tr -d ' \n')@127.0.0.1:4500" > "$CLUSTER"
fi
export FDB_CLUSTER_FILE="$CLUSTER"
echo "[entrypoint] cluster file: $(cat "$CLUSTER")"

/opt/fdb/bin/fdbserver -p 127.0.0.1:4500 -C "$CLUSTER" \
  -d "$DATA/data" -L "$DATA/logs" \
  --locality-dcid=sjc-leader-29f7b1d3669f3499 --locality-machineid=sjc-leader-0 &
pid=$!
sleep 4

# Configure the database exactly once, on first boot of a fresh volume.
if [ ! -f "$DATA/.configured" ]; then
  if fdbcli -C "$CLUSTER" --exec "configure new single ssd" --timeout 60; then
    touch "$DATA/.configured"
    echo "[entrypoint] configured new single ssd"
  fi
else
  echo "[entrypoint] existing database on /data; not reconfiguring"
fi

for _ in $(seq 1 60); do
  if fdbcli -C "$CLUSTER" --exec "status minimal" --timeout 10 2>/dev/null | grep -q "is available"; then
    echo "[entrypoint] FDB_AVAILABLE"
    break
  fi
  sleep 2
done
echo "[entrypoint] ===== fdbcli status ====="
fdbcli -C "$CLUSTER" --exec "status" --timeout 15 || true
echo "[entrypoint] ===== end status ====="
wait "$pid"

#!/usr/bin/env bash
# fdb-sidecar -- .#fdbserver starts a one-process database and fdbcli sees it available (a cold build is long)
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
export FDB_SIDECAR_PORT="${FDB_SIDECAR_PORT:-4599}" # not 4500, where the desk's own database may listen

step "Build .#fdbserver, .#fdbcli and .#libfdb_c" <<'STEP'
start=$(date +%s)
nix build --print-build-logs '.#fdbserver' '.#fdbcli' '.#libfdb_c' -o result
echo "build or download: $(( $(date +%s) - start )) s"
nix path-info --closure-size --human-readable ./result ./result-1 ./result-2
STEP

step "Start a one-process database" <<'STEP'
data="$WORK/fdb"
mkdir -p "$data/data" "$data/logs"
echo "sidecar:sidecar@127.0.0.1:$FDB_SIDECAR_PORT" > "$data/fdb.cluster"
nohup ./result/bin/fdbserver -p 127.0.0.1:$FDB_SIDECAR_PORT -C "$data/fdb.cluster" \
  -d "$data/data" -L "$data/logs" > "$data/fdbserver.out" 2>&1 &
echo $! > "$WORK/background.pid"
timeout 120 ./result-1/bin/fdbcli -C "$data/fdb.cluster" --exec 'configure new single memory'
STEP

step "status minimal reports the database available" <<'STEP'
cli=./result-1/bin/fdbcli
cluster="$WORK/fdb/fdb.cluster"
# A database reports available before it has settled, and the settled wording ends the sentence
# with a period while an unsettled one adds ", but has issues". Poll for the settled wording so
# a slow recruit is not a failure, and print the full status past the deadline so the log names
# the issue rather than leaving a string match to guess at.
status=""
for _ in $(seq 1 24); do
  status=$(timeout 60 "$cli" -C "$cluster" --exec 'status minimal')
  echo "$status"
  [[ "$status" == *"The database is available."* ]] && break
  sleep 5
done
if [[ "$status" != *"The database is available."* ]]; then
  timeout 60 "$cli" -C "$cluster" --exec 'status details' || true
  exit 1
fi
STEP

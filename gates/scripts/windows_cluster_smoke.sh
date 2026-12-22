#!/usr/bin/env bash
# windows_cluster_smoke.sh WINE BIN STATE_DIR
# One fdbserver.exe under Wine: create a database, write a key, kill the server, start it on the same files, read the
# key back. The control reads a key that was never written.
set -uo pipefail
wine="$1" bin="$2" state="$3"
port="${WINDOWS_SMOKE_PORT:-4821}"
mkdir -p "$state/data" "$state/logs" && cd "$state" || exit 1
export WINEPREFIX="$state/wine" WINEDEBUG=-all
echo "smoke:smoke@127.0.0.1:$port" > fdb.cluster
server=
stop() { if [ -n "$server" ]; then kill -9 -- "-$server" 2>/dev/null; wait "$server" 2>/dev/null; server=; fi; }
trap stop EXIT
fail() { echo "FAIL $*"; tail -5 server.out; grep -h 'Severity="40"' logs/*.xml | tail -5 | cut -c1-400; exit 1; }
start() {
	setsid "$wine" "$bin/fdbserver.exe" -p "127.0.0.1:$port" -C fdb.cluster -d data -L logs >> server.out 2>&1 &
	server=$!
}
cli() { timeout 90 "$wine" "$bin/fdbcli.exe" -C fdb.cluster --timeout 60 --exec "$1" 2>&1 | tr -d '\r'; }

"$wine" wineboot -i > /dev/null 2>&1
value="value-$RANDOM$RANDOM"
start
cli 'configure new single ssd' | grep -q 'Database created' || fail 'configure new single ssd'
cli "writemode on; set smoke $value" | grep -q 'Committed' || fail 'the write did not commit'
stop
# A server that outlived the kill would answer below from memory.
if (exec 3<> "/dev/tcp/127.0.0.1/$port") 2> /dev/null; then fail 'the server is still there after the kill'; fi
start
cli 'get smoke' | grep -qF "is \`$value'" || fail 'the key is gone after the kill'
cli 'get never-written' | grep -q 'not found' || fail 'control: a key that was never written was found'
if grep -hq 'Severity="40"' logs/*.xml; then fail 'the trace has SevError events'; fi
echo "fdbserver.exe kept $value over a kill"

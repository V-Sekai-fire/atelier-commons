L=$HOME/build-loop-tools/level.sh
run() { echo "## $*"; "$@" 2>&1 | grep -E '^LEVEL|false' ; }
run bash $L 8 0 0
run bash $L 32 0 0
run bash $L 2 64 0
run bash $L 2 1000 0
run bash $L 2 0 2
run bash $L 2 0 10
DISK=1 run bash $L 2 0 0
run bash $L 2 0 0 NETPHYSD_LEASE=1

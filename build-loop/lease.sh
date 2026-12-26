L=$HOME/build-loop-tools/level.sh
KEEP=1 JOBS=8 bash $L 2 0 0 NETPHYSD_LEASE=1 2>&1 | tail -3; d=$(ls -dt /dev/shm/build-loop.* | head -1); tail -5 $d/0/netphysd.out; rm -rf $d

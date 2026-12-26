# level.sh PEOPLE PIECES LOSS [env...]: one level with the incremental binaries.
set -a; . ~/.config/atelier-live-desk.env; set +a
B=~/build-loop-inc/fdb-source/build/bin
export SEED=$B/seed NETPHYSD=$B/netphysd BUILD_LOOP=$B/build_loop
ls -la $B/seed $B/netphysd $B/build_loop | awk '{print $6,$7,$8,$9}'
time bash ~/build-loop-inc/fdb-source/fdbserver/netphys/tools/build_loop_frontier.sh "$@"

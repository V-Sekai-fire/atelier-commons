# world.sh start|restart|stop : one persistent world for the client session (zone 7801, port 7690, store 4790).
set -a; . ~/.config/atelier-live-desk.env; set +a
B=~/build-loop-inc/fdb-source/build/bin
export SEED=$B/seed NETPHYSD=$B/netphysd BUILD_LOOP=$B/build_loop
F=~/build-loop-inc/fdb-source/fdbserver/netphys/tools/build_loop_frontier.sh
w=/dev/shm/build-loop-world
stop() { systemctl --user stop build-loop-fdb build-loop-netphysd 2>/dev/null; }
serve() {
  systemctl --user stop build-loop-netphysd 2>/dev/null; : > $w/netphysd.out
  systemd-run --user --quiet --collect --unit=build-loop-netphysd --property=KillSignal=SIGKILL \
    --property=StandardOutput=append:$w/netphysd.out --property=StandardError=append:$w/netphysd.out \
    --setenv=NETPHYSD_CLUSTER_FILE=$w/fdb.cluster --setenv=NETPHYSD_GUEST_SHA=$(sha256sum $GUEST_ELF | cut -d' ' -f1) \
    --setenv=NETPHYSD_ZONE=7801 --setenv=NETPHYSD_MTLS=0 --setenv=NETPHYSD_CERT_DIR=$w/certs \
    --setenv=NETPHYSD_CA_SEED_FILE=$w/certs/ca-seed.b64 --setenv=NETPHYSD_PORT=7690 --setenv=NETPHYSD_HASH_PORT=7691 $NETPHYSD
  for i in $(seq 200); do grep -Fqs 'serving WebTransport' $w/netphysd.out && { echo serving; return; }; sleep 0.05; done; tail $w/netphysd.out; exit 1
}
case $1 in
stop) stop;;
restart) serve;;
start) stop; rm -rf $w; mkdir -p $w/data $w/logs $w/certs; echo "loop:world@127.0.0.1:4790" > $w/fdb.cluster
  systemd-run --user --quiet --collect --unit=build-loop-fdb $FDB_SERVER -p 127.0.0.1:4790 -C $w/fdb.cluster -d $w/data -L $w/logs
  timeout 60 $FDB_CLI -C $w/fdb.cluster --exec 'configure new single ssd' --timeout 50
  SEED_ZONES=7801 SEED_PLAYERS=201,202,203 SEED_BUILDERS=201,202,203 $SEED $w/fdb.cluster $GUEST_ELF | tail -2
  (umask 077 && head -c 32 /dev/urandom | base64 -w0 > $w/certs/ca-seed.b64); serve;;
esac

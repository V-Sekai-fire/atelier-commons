# Levels one after another once the desk is quiet; turns of a level run four at once.
while systemctl --user is-active -q atelier-land-muscles || systemctl --user is-active -q 'Gates-group-1'; do sleep 5; done
P=$HOME/build-loop-tools
date; uptime
for level in "2 0 2" "2 0 10" "2 1000 0" "2 0 0" "8 0 0" "32 0 0" "2 64 0" "2 0 0 NETPHYSD_LEASE=1 NETPHYSD_NODE_ID=1"; do timeout 280 bash $P/level.sh $level 2>&1 | grep -E "situation|LEVEL|real"; done
DISK=1 timeout 280 bash $P/level.sh 2 0 0 2>&1 | grep -E "situation|LEVEL|real"
uptime

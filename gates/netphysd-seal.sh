#!/usr/bin/env bash
# netphysd-seal -- libfdb_c and the runtime ignore the hidama sources, and netphysd links and starts
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
use_scratch_tree

# The repository carries only the fork's overlay; Apple's tree is fetched by the flake. The seal gate appends a byte to
# flow/Error.cpp as its planted control, so lay the composed source around the checkout first. It must be the source
# with the fork's files in it: .#libfdb_c.src has Apple's, and laying it reverted 14 of ours, so this gate used to
# build and test a netphysd that was not the checkout's.
step "Lay Apple's tree around the checkout" <<'STEP'
# On a line of its own, so a failed build ends the step. Inside the cp it was ignored, and cp -a ""/. copied the whole disk.
source=$(nix build --no-link --print-out-paths .#fdb-source)
[ -f "$source/flow/Error.cpp" ]
cp -a "$source"/. .
chmod -R u+w .
git checkout --quiet -- . # every tracked file is the fork's again
STEP

# A PR that touches only hidama code must not rebuild libfdb_c or the Flow runtime. In a scratch
# worktree, a byte appended to every hidama file must keep the derivation paths of .#libfdb_c,
# .#fdb-runtime and .#fdb-runtime-asan and move those of .#fdbserver and .#netphysd. Its planted
# control, a byte appended to flow/Error.cpp, must move all three. It evaluates and builds nothing.
step "libfdb_c and the Flow runtime do not depend on hidama sources" <<'STEP'
python3 gates/scripts/check_library_leaves_out_hidama.py
STEP

step "Build .#netphysd" <<'STEP'
nix build --print-build-logs '.#netphysd' -o result-netphysd
STEP

step "Every library netphysd needs resolves" <<'STEP'
readelf -d result-netphysd/bin/netphysd | grep -E 'NEEDED|RUNPATH'
# libm and the loader are glibc's split of the libc family, not new dependencies. OpenSSL is
# fz's QUIC crypto: the same library FoundationDB links, so the seal still names nothing new.
allowed='libfdb_c.so libssl.so.3 libcrypto.so.3 libc.so.6 libm.so.6 ld-linux-x86-64.so.2'
readelf -d result-netphysd/bin/netphysd | sed -n 's/.*Shared library: \[\(.*\)\]/\1/p' > needed.txt
unexpected=$(grep -vxF -f <(printf '%s\n' $allowed) needed.txt || true)
if [ -n "$unexpected" ]; then echo "unexpected NEEDED entries:" $unexpected; exit 1; fi
LD_TRACE_LOADED_OBJECTS=1 result-netphysd/bin/netphysd | tee libraries.txt
if grep -q 'not found' libraries.txt; then exit 1; fi
STEP

step "netphysd starts, serves and exits without a cluster" <<'STEP'
state="$WORK/netphysd"
mkdir -p "$state"
head -c 32 /dev/urandom | base64 -w0 > "$state/ca-seed.b64"
NETPHYSD_RUN_SECONDS=3 NETPHYSD_CLUSTER_FILE="$state/absent.cluster" \
  NETPHYSD_CERT_DIR="$state" NETPHYSD_CA_SEED_FILE="$state/ca-seed.b64" \
  timeout 60 result-netphysd/bin/netphysd 2>&1 | tee netphysd.log
grep -q 'serving WebTransport' netphysd.log
STEP

step "netphysd takes its node id from NETPHYSD_MACHINE_ID" <<'STEP'
state="$WORK/netphysd-machine-id"
mkdir -p "$state"
head -c 32 /dev/urandom | base64 -w0 > "$state/ca-seed.b64"
run_netphysd() {
  NETPHYSD_RUN_SECONDS=3 NETPHYSD_CLUSTER_FILE="$state/absent.cluster" \
    NETPHYSD_CERT_DIR="$state" NETPHYSD_CA_SEED_FILE="$state/ca-seed.b64" \
    timeout 60 result-netphysd/bin/netphysd "$@" 2>&1
}
# With a machine id and no node id, the node id comes from the machine id.
env NETPHYSD_LEASE=1 NETPHYSD_MACHINE_ID=ci-runner "$(command -v bash)" -c \
  "$(declare -f run_netphysd); state='$state'; run_netphysd" | tee machine-id.log || true
grep -q 'netphysd: node id [0-9]* from NETPHYSD_MACHINE_ID' machine-id.log
# Planted control: lease mode with neither variable must name the error and exit non-zero.
status=0
env NETPHYSD_LEASE=1 "$(command -v bash)" -c \
  "$(declare -f run_netphysd); state='$state'; run_netphysd" > control.log 2>&1 || status=$?
cat control.log
if [ "$status" -eq 0 ]; then echo "control: lease mode without a node id exited 0"; exit 1; fi
grep -q 'netphysd: lease mode (NETPHYSD_LEASE=1) needs a node id' control.log
STEP

# seed links libfdb_c like netphysd, so it builds here, where libfdb_c is already in the store.
step "Build the seeder (.#seed) and start it" <<'STEP'
nix build --print-build-logs '.#seed' -o result-seed
bash gates/scripts/check_binary_starts.sh result-seed/bin/seed
STEP

# inc.sh FILES [TARGETS]: sync the listed files from the Windows worktree and build incrementally with nix's own
# unpack, patch and configure steps, run once.
set -euo pipefail
export PATH=/nix/var/nix/profiles/default/bin:$HOME/.nix-profile/bin:$PATH NIX_CONFIG="experimental-features = nix-command flakes"
W=$DESKTOP/atelier-build; T=~/build-loop-tree; I=~/build-loop-inc
sync() { for f in $(cat "$1"); do mkdir -p "$2/$(dirname $f)"; tr -d '\r' < $W/$f > /tmp/inc.$$; cmp -s /tmp/inc.$$ $2/$f || { cat /tmp/inc.$$ > $2/$f; echo "changed $f"; }; done; rm -f /tmp/inc.$$; }
sync "$1" $T > /dev/null; git -C $T add -A fdbserver gates flake.nix client layers
mkdir -p $I
cat > /tmp/inc-dev.sh <<D
set -e
cd $I; export NIX_BUILD_TOP=$I TMPDIR=$I/tmp TMP=$I/tmp TEMP=$I/tmp; mkdir -p $I/tmp
if [ ! -f $I/ready ]; then
  rm -rf $I/fdb-source; ( set +e; cmakeBuildDir=build; eval "\${unpackPhase:-unpackPhase}"; cd \$sourceRoot; chmod -R u+w .; eval "\${patchPhase:-patchPhase}"; eval "\${configurePhase:-configurePhase}" ) > $I/configure.log 2>&1 || true
  ls -d $I/fdb-source/build/build.ninja || { tail -30 $I/configure.log; exit 1; }
  touch $I/ready
fi
D
cd $T; nix develop .#seed --command bash -c 'source $stdenv/setup; '"source /tmp/inc-dev.sh"
R=$I/fdb-source; [ -f $R/build/build.ninja ] || { rm -f $I/ready; tail -20 $I/configure.log; exit 1; }; sync "$1" $R
[ -n "${3:-}" ] && exit 0
time nix develop .#seed --command bash -c "cd $R/build && ninja -j 10 ${2:-netphysd seed build_loop build_proof}" 2>&1 | grep -E "error|FAILED|undefined|ninja:|Linking|^real" | tail -40

#!/usr/bin/env bash
# build-and-deploy.sh -- the minimal single-node fork FoundationDB leader on Fly.
#
# Parked record of the 2026-12-20 bring-up (app `twelve-dollar-2core`, region sjc, shared-cpu-2x, a
# persistent 10 GB volume `fdb_data` at /data). This is the §2 leader datacenter's FoundationDB, minimal:
# the fork `fdbserver` (nix) + the lab's pinned `fdbcli` 8.0.1, no netphysd/guest/seed yet.
#
# Run from a machine that has the fork's nix store, podman and flyctl (a logged-in Fly account).
# Env: APP, IMAGE, FDBSERVER (nix store path of the fork fdbserver), FDBCLI (pinned 8.0.1 fdbcli).
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
app="${APP:-twelve-dollar-2core}"
image="${IMAGE:-registry.fly.io/$app:fdb-vol}"

fdbserver="${FDBSERVER:-$(ls -d /nix/store/*-foundationdb-vsekai-fdbserver-8.0.1 2>/dev/null | grep -v '\.drv$' | head -1)}"
fdbcli="${FDBCLI:-$HOME/.local/state/hidama-lab/pinned/image-base/fdbcli}"
[ -n "${fdbserver:-}" ] && [ -e "$fdbserver/bin/fdbserver" ] || { echo "set FDBSERVER to the fork fdbserver nix output" >&2; exit 1; }
[ -e "$fdbcli" ] || { echo "set FDBCLI to the pinned 8.0.1 fdbcli" >&2; exit 1; }

ctx="$(mktemp -d)"; trap 'chmod -R u+w "$ctx"; rm -rf -- "$ctx"' EXIT
mkdir -p "$ctx/rootfs/opt/fdb/bin" "$ctx/rootfs/nix/store"
ln -s "$fdbserver/bin/fdbserver" "$ctx/rootfs/opt/fdb/bin/fdbserver"
cp "$fdbcli" "$ctx/rootfs/opt/fdb/bin/fdbcli"; chmod +x "$ctx/rootfs/opt/fdb/bin/fdbcli"
cp -a $(nix-store -qR "$fdbserver") "$ctx/rootfs/nix/store/"
cp "$here/entrypoint.sh" "$ctx/rootfs/entrypoint.sh"
cp "$here/Dockerfile" "$ctx/Dockerfile"

sudo -n podman build --platform linux/amd64 -t "$image" "$ctx"

# One-time, before the first deploy:
#   flyctl volumes create fdb_data -a "$app" -r sjc -s 10
flyctl auth token | sudo -n podman login registry.fly.io -u x --password-stdin
sudo -n podman push "$image"
flyctl deploy -a "$app" -c "$here/fly.toml" --image "$image" --ha=false -y

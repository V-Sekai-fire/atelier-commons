#!/usr/bin/env bash
# clang-format -- clang-format 19 over the tree, contrib/ and the vendored guests left out
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# The clang-format hook of the root .pre-commit-config.yaml, with prek and clang-format 19 from the
# flake. `.:` keeps the run to the root config; the vendored subrepos carry their own.
step "clang-format" <<'STEP'
nix develop .#format --command prek run --all-files --show-diff-on-failure .:clang-format
STEP

#!/usr/bin/env bash
# editor -- the Anime Atelier editor: its flake outputs, dev shell, pre-commit hooks, tests, web build and package
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# npm ci and the web build write node_modules/ and output/ into editor/, so the steps run in a worktree of HEAD.
use_scratch_tree

step -t 1800 "The editor outputs evaluate for every system they declare" <<'STEP'
for system in x86_64-linux aarch64-linux x86_64-darwin aarch64-darwin; do
  for output in packages devShells apps; do
    echo "$output.$system: $(nix eval ".#$output.$system" --apply builtins.attrNames)"
  done
  nix eval --raw ".#packages.$system.atelier.drvPath" && echo
  nix eval --raw ".#devShells.$system.atelier.drvPath" && echo
  nix eval --raw ".#checks.$system.companion-linux.drvPath" && echo
  nix eval --raw ".#apps.$system.atelier-deploy.program" && echo
done
nix eval --raw '.#apps.x86_64-linux.companion-windows-test.program' && echo
test "$(nix eval --raw '.#nixosModules' --apply 'modules: toString (builtins.attrNames modules)')" = atelier
STEP

# The desk has a Node of its own and `nix develop` keeps the ambient PATH, so asking what is installed proves
# nothing. Ask where it came from: the shell's Node must be the store path the flake declares.
step -t 1800 "The dev shell brings Node.js 24 from the store" <<'STEP'
node_path=$(nix develop .#atelier --command sh -c 'command -v node')
node_version=$(nix develop .#atelier --command node --version)
echo "node $node_version at $node_path"
case "$node_version" in
  v24.*) ;;
  *) echo "Expected Node.js v24.x, got $node_version" >&2; exit 1 ;;
esac
case "$node_path" in
  /nix/store/*) ;;
  *) echo "Node came from the desk, not flake.nix: $node_path" >&2; exit 1 ;;
esac
STEP

# The hooks a commit under editor/ runs, at the versions editor/.pre-commit-config.yaml pins; the dev shell's
# own black is a newer one and formats differently. prek is in .#format. A hook that rewrites a file fails here,
# and the rewrite stays in the scratch tree.
GATE_SHELL=".#format"

step -a -t 1800 "The editor's pre-commit hooks pass on every file (black, flake8)" <<'STEP'
prek run --all-files --show-diff-on-failure editor/
STEP

# From here each step runs inside the editor's dev shell.
GATE_SHELL=".#atelier"

step -t 1800 "Install the locked dependencies (npm ci)" <<'STEP'
cd editor
npm ci
STEP

step -a "Documentation links" <<'STEP'
cd editor
node scripts/docs-check.mjs
STEP

step "License notices are current" <<'STEP'
cd editor
npm run licenses:check
STEP

step "No restricted file is in the source" <<'STEP'
cd editor
npm run packages:audit -- --source-only
STEP

step -t 1800 "The public tests pass" <<'STEP'
cd editor
npm run test:public
STEP

step -t 1800 "The web editor builds" <<'STEP'
cd editor
npm run build:web
STEP

step "No restricted file is in the build" <<'STEP'
cd editor
npm run packages:audit
STEP

GATE_SHELL=""

# Nothing above reads npmDepsHash, so only this catches it drifting out of step with package-lock.json.
step -a -t 3600 "The Nix package builds (.#atelier)" <<'STEP'
nix build --print-build-logs --no-link '.#atelier'
STEP

step -a -t 3600 "The sealed Companion install checks pass (.#checks.x86_64-linux.companion-linux)" <<'STEP'
nix build --print-build-logs --no-link '.#checks.x86_64-linux.companion-linux'
STEP

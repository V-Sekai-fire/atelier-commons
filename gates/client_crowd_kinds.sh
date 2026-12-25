#!/usr/bin/env bash
# client_crowd_kinds -- what the client draws a crowd in is baked in the sandbox, is the same twice, and its simpler meshes still are the avatar, with planted controls
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "Bake the crowd's avatars and check their simpler meshes (.#client-crowd-kinds)" <<'STEP'
nix build --print-build-logs '.#client-crowd-kinds' -o result-crowd-kinds
grep -x CROWD_BAKED_TEST_PASS result-crowd-kinds/check.log
STEP

step "Controls: missing ankles and colours mixed up, and an eye painted over were each seen, and a mesh 2 pixels aside" <<'STEP'
test "$(grep -c '^ok   control, no ankles' result-crowd-kinds/check.log)" -ge 4
test "$(grep -c '^ok   control, colours of others' result-crowd-kinds/check.log)" -ge 4
test "$(grep -c '^ok   control, one eye painted over' result-crowd-kinds/check.log)" -ge 4
STEP

step "The outline moves less than a pixel where the mesh changes" <<'STEP'
test "$(grep -c '^ok   control, 2 pixels aside' result-crowd-kinds/outline.log)" -ge 5
grep -x CROWD_OUTLINE_TEST_PASS result-crowd-kinds/outline.log
STEP

step "A second bake gives the same bytes" <<'STEP'
nix build --rebuild '.#client-crowd-kinds' -o result-crowd-kinds-again
STEP

#!/usr/bin/env bash
# avbd_core -- the editor's solver core gives the same bits as WebAssembly and as C++, and the committed WebAssembly is what its Slang source compiles to, with planted controls
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# The comparison is part of the build. Its planted cases are a fused multiply-add and a step 1e-15 too long.
step -t 3600 "Build the core from Slang and compare WebAssembly with C++ bit for bit (.#avbd_core)" <<'STEP'
nix build --print-build-logs '.#avbd_core' -o "$WORK/core"
cat "$WORK/core/checks.txt"
test "$(grep -cE '^PASS (block|hair): .* gives the bits of the page$' "$WORK/core/checks.txt")" = 10
test "$(grep -cE '^PASS (block|hair): .* parts from the page in step [0-9]* \(planted\)$' "$WORK/core/checks.txt")" = 4
STEP

step "The committed WebAssembly is the one just built (else nix run .#avbd_core_write)" <<'STEP'
cmp "$WORK/core/avbd_core.js" editor/src/physics/avbd_core.js
STEP

step "Control: one changed character of the committed WebAssembly is seen" <<'STEP'
sed "s/^'AGFzbQ/'AGFzbR/" editor/src/physics/avbd_core.js > "$WORK/changed.js"
! cmp -s "$WORK/changed.js" editor/src/physics/avbd_core.js
if cmp -s "$WORK/core/avbd_core.js" "$WORK/changed.js"; then
	echo "CONTROL PASSED (it must not): a changed core was accepted"
	exit 1
fi
STEP

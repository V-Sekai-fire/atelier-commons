#!/usr/bin/env bash
# no_fnv -- no first-party code hashes with FNV beyond the shrinking allowlist, and the tree's BLAKE3 gives the reference known answers, with planted controls
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# Needs no build, so it runs first. The self-test plants uses in a scratch repository: a constant with no
# name, a name with no constant and the mistyped basis must each be counted, and FNV in a third-party
# directory must not be.
step "Control: the scan counts planted uses and passes a third-party one" <<'STEP'
python3 gates/scripts/check_no_fnv.py --self-test | tee "$WORK/self_test.log"
grep -E '[1-9][0-9]* planted uses caught' "$WORK/self_test.log"
STEP

step -a "No FNV in first-party code beyond the allowlist, which only shrinks" <<'STEP'
python3 gates/scripts/check_no_fnv.py | tee "$WORK/scan.log"
grep -E '^no_fnv: [0-9]+ lines of FNV remain' "$WORK/scan.log"
STEP

step -a "Build the BLAKE3 known-answer check (.#blake3_known_answers)" <<'STEP'
nix build --print-build-logs '.#blake3_known_answers' -o result-blake3
STEP

step "The tree's BLAKE3 gives the reference repository's known answers" <<'STEP'
result-blake3/bin/blake3_known_answers result-blake3/share/blake3/test_vectors.json | tee "$WORK/known_answers.log"
grep -E '^[1-9][0-9]* known answers, 0 not given by the header$' "$WORK/known_answers.log"
grep -x PASS "$WORK/known_answers.log"
STEP

# The first digest's first hex digit a (1010) becomes b (1011): one bit of one expected digest.
step "Control: one changed bit in an expected digest fails the check" <<'STEP'
sed '0,/"hash": "af1349b9/s//"hash": "bf1349b9/' result-blake3/share/blake3/test_vectors.json > "$WORK/changed.json"
if cmp -s "$WORK/changed.json" result-blake3/share/blake3/test_vectors.json; then
	echo "control: the copy was not changed"
	exit 1
fi
if result-blake3/bin/blake3_known_answers "$WORK/changed.json" > "$WORK/changed.log"; then
	echo "CONTROL PASSED (it must not): a changed digest was accepted"
	exit 1
fi
grep -E '^[1-9][0-9]* known answers, 1 not given by the header$' "$WORK/changed.log"
STEP

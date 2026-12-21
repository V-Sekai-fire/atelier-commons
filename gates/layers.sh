#!/usr/bin/env bash
# layers -- every directory under layers/ puts its state in FoundationDB
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "The planted control is flagged" <<'STEP'
python3 gates/scripts/check_layers_are_fdb.py --self-test
STEP

step "Every layer touches FoundationDB" <<'STEP'
python3 gates/scripts/check_layers_are_fdb.py
STEP

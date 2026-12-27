#!/usr/bin/env bash
# editor-asyncapi -- the companion's AsyncAPI document names the routes the
# code serves, and no others, with a planted control that must fail.
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "The AsyncAPI document names the routes the code serves, and no others" <<'STEP'
python3 gates/scripts/editor_asyncapi_contract.py
STEP

step "A route dropped from the document fails the contract" <<'STEP'
sed '/address: \/v1\/godot-pair/d' editor/companion/asyncapi.yaml > "$WORK/planted.yaml"
if python3 gates/scripts/editor_asyncapi_contract.py "$WORK/planted.yaml"; then
  echo "FAIL the planted drop of /v1/godot-pair passes"
  exit 1
fi
echo "ok planted drop caught"
STEP

#!/usr/bin/env bash
# editor-sources -- every download the editor pins still answers with the pinned size (reads the network)
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

GATE_SHELL=".#atelier"

# Metadata only: it sends HEAD requests, and never accepts terms, retrieves a model or updates a pin.
step -t 900 "Each pinned source answers 200 with the pinned byte count" <<'STEP'
cd editor
node scripts/qa/package-sources.mjs
STEP

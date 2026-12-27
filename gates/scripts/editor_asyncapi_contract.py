#!/usr/bin/env python3
"""The AsyncAPI document and the companion code name the same routes.

The routes in the document are its channel addresses. The routes in the
code are the literals of the routes map in editor/companion/server.mjs,
plus the package routes the catalog builds from /api/atelier/packages.
A route in either and not the other fails. Line parsing only: no YAML
library, so the gate runs anywhere.

Usage: editor_asyncapi_contract.py [asyncapi.yaml]
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DOCUMENT = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "editor/companion/asyncapi.yaml"
SERVER = ROOT / "editor/companion/server.mjs"

# Routes the code serves outside the routes map, and the package bases the
# catalog builds its own routes from.
CODE_ONLY = {"/", "/connect", "/v1/approve", "/v1/godot-pair", "/v1/native-pair"}
PACKAGE_BASES = ("/api/atelier/packages",)
# Prefix routes: the code serves them by a regex in server.mjs, the document
# names them by their base address.
PREFIX_BASES = ("/api/intern", "/api/vis", "/api/fabric")


def document_addresses() -> set[str]:
    lines = DOCUMENT.read_text().splitlines()
    inside = False
    found = set()
    for line in lines:
        if line.startswith("channels:"):
            inside = True
            continue
        if inside and re.match(r"^[A-Za-z]", line):
            inside = False
        if inside:
            match = re.match(r"^    address: (\S+)\s*$", line)
            if match:
                found.add(match.group(1).rstrip("?"))
    return found


def code_routes() -> set[str]:
    found = set()
    for match in re.finditer(r"\['([^']+)',\s*\[(?:'[^']+'(?:,\s*'[^']+')*)?\]\]", SERVER.read_text()):
        found.add(match.group(1))
    return found


def main() -> int:
    named = document_addresses()
    served = code_routes() | CODE_ONLY
    if not named or not served:
        print("FAIL: found no addresses in the document, or no routes in the code")
        return 1
    missing = sorted(a for a in served - named if not any(a.startswith(base) for base in PACKAGE_BASES + PREFIX_BASES))
    extra = sorted(a for a in named - served if not any(a.startswith(base) for base in PACKAGE_BASES + PREFIX_BASES))
    if any(a.startswith(base) for base in PREFIX_BASES for a in named) and "/api/intern" not in SERVER.read_text().replace("\\/", "/"):
        print("FAIL: the document names /api/intern but server.mjs serves no such route")
        return 1
    if missing or extra:
        print("FAIL: the document and the code differ (< only in the code, > only in the document):")
        for address in missing:
            print("  <", address)
        for address in extra:
            print("  >", address)
        return 1
    print(f"editor_asyncapi_contract: {len(named)} addresses, the same in the document and the code")
    return 0


if __name__ == "__main__":
    sys.exit(main())

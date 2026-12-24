#!/usr/bin/env python3
"""Fail when a number of the island authority is not the contract's.

fdbserver/islandauthority/island_relay.h marks each contract number with its place in
layers/vsekaiCommons/design/core.json: `constexpr <type> NAME = <integer>; // [a.b.c]`. This reads both and compares.

  check_island_numbers.py                  compare the header with core.json
  check_island_numbers.py --header FILE    compare another header, for the planted control
"""

import argparse
import json
import re
import sys
from pathlib import Path

MARKED = re.compile(r"^constexpr\s+\w+\s+(\w+)\s*=\s*(\d+)\s*;\s*//\s*\[([\w.]+)\]", re.MULTILINE)
FEWEST = 8


def main() -> int:
    root = Path(__file__).resolve().parents[2]
    parser = argparse.ArgumentParser()
    parser.add_argument("--header", type=Path, default=root / "fdbserver/islandauthority/island_relay.h")
    parser.add_argument("--contract", type=Path, default=root / "layers/vsekaiCommons/design/core.json")
    arguments = parser.parse_args()
    contract = json.loads(arguments.contract.read_text(encoding="utf-8"))
    marked = MARKED.findall(arguments.header.read_text(encoding="utf-8"))
    wrong = 0
    for name, value, place in marked:
        found = contract
        for key in place.split("."):
            found = found.get(key) if isinstance(found, dict) else None
        if found is None:
            print(f"UNKNOWN: {name} names {place}, which core.json does not have")
            wrong += 1
        elif int(value) != found:
            print(f"DIFFERS: {name} is {value}, and core.json {place} is {found}")
            wrong += 1
    if len(marked) < FEWEST:
        print(f"TOO FEW: {len(marked)} numbers are marked, and at least {FEWEST} were expected")
        wrong += 1
    print(f"check_island_numbers: {len(marked)} numbers, {wrong} wrong")
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())

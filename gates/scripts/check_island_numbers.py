#!/usr/bin/env python3
"""Fail when a number of the island authority is not the contract's.

fdbserver/islandauthority/island_relay.h marks each contract number with its place in
layers/vsekaiCommons/design/core.json: `constexpr <type> NAME = <integer>; // [a.b.c]`. This reads both and compares.

  check_island_numbers.py                  compare the header with core.json
  check_island_numbers.py --header FILE    compare another header, for the planted control
  check_island_numbers.py --rings-only     only assert, from core.json alone, that no ring can be crossed unseen

Ring n of the concentric halos reaches halo0_m * radius_factor^n and is read every halo1_every_ticks * rate_falloff^(n-1)
ticks. Two things close at twice the top speed. In one period, and in the durability window that the rows read may be
behind, they must close less than the ring is wide.
"""

import argparse
import json
import re
import sys
from pathlib import Path

MARKED = re.compile(r"^constexpr\s+\w+\s+(\w+)\s*=\s*(\d+)\s*;\s*//\s*\[([\w.]+)\]", re.MULTILINE)
FEWEST = 8
RINGS = 16  # past the edge of the frame


def rings_crossed(contract: dict) -> int:
    world, vis = contract["world"], contract["vis"]
    metres_a_second = contract["packet"]["v_max_um_per_tick"] * world["physics_step_hz"] / 1e6
    metres_a_tick = 2 * metres_a_second / world["tick_hz"]
    window = contract["tick"]["durability_window_ticks"]
    crossed = 0
    least = None
    for ring in range(1, RINGS + 1):
        period = vis["halo1_every_ticks"] * vis["rate_falloff"] ** (ring - 1)
        width = vis["halo0_m"] * (vis["radius_factor"] ** ring - vis["radius_factor"] ** (ring - 1))
        closes = metres_a_tick * (period + window)
        least = width / closes if least is None else min(least, width / closes)
        if closes >= width:
            print(f"CROSSED: ring {ring} is {width:.0f} m wide, and two things close {closes:.0f} m between readings")
            crossed += 1
    print(f"check_island_numbers: {RINGS} rings at {metres_a_second:.0f} m/s, {crossed} can be crossed unseen, margin {least:.1f}")
    return crossed


def main() -> int:
    root = Path(__file__).resolve().parents[2]
    parser = argparse.ArgumentParser()
    parser.add_argument("--header", type=Path, default=root / "fdbserver/islandauthority/island_relay.h")
    parser.add_argument("--contract", type=Path, default=root / "layers/vsekaiCommons/design/core.json")
    parser.add_argument("--rings-only", action="store_true")
    arguments = parser.parse_args()
    contract = json.loads(arguments.contract.read_text(encoding="utf-8"))
    crossed = rings_crossed(contract)
    if arguments.rings_only:
        return 1 if crossed else 0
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
    return 1 if wrong or crossed else 0


if __name__ == "__main__":
    sys.exit(main())

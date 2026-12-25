#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
"""How far apart two clients draw the people of one tape: drawn_apart.py LIVE NEWER, two files of drawn_places.gd

LIVE is by the client that recorded the tape. For root, head and hands it says the most and what 99 in 100 are within.
Somebody, or a part of somebody, whom only one of the two draws has no distance and is counted on its own.
Exit 0 when everything is drawn by both and less than 1 mm apart, else 1.
"""

import math
import sys

NAMES = ("root", "head", "left hand", "right hand")
LIMIT_MM = 1.0


def read(path: str) -> dict:
    places = {}
    with open(path) as file:
        for line in file:
            session, frame, player, *parts = line.rstrip("\n").split("\t")
            places[(int(session), int(frame), int(player))] = [
                None if part == "-" else tuple(map(float, part.split(",")))
                for part in parts
            ]
    return places


def main() -> int:
    live, newer = map(read, sys.argv[1:3])
    if not live or not newer:
        print("DRAWN_APART_FAIL nobody is drawn in one of the files")
        return 1
    alone = len(live.keys() ^ newer.keys())
    parts_alone = 0
    apart = {name: [] for name in NAMES}
    for key in live.keys() & newer.keys():
        for name, one, other in zip(NAMES, live[key], newer[key], strict=True):
            if one is not None and other is not None:
                apart[name].append(1000 * math.dist(one, other))
            elif one is not other:
                parts_alone += 1
    most = 0.0
    for name, distances in apart.items():
        if not distances:
            print(f"{name}: nowhere drawn by both")
            continue
        distances.sort()
        within = distances[math.ceil(0.99 * len(distances)) - 1]
        most = max(most, distances[-1])
        print(
            f"{name}: at most {distances[-1]:.3f} mm apart, 99 in 100 within {within:.3f} mm, of {len(distances)}"
        )
    print(f"drawn by one client only: {alone} times a person, {parts_alone} times a part")
    small = most < LIMIT_MM and not alone and not parts_alone and bool(apart["root"])
    print(f"DRAWN_APART_{'PASS' if small else 'FAIL'} at most {most:.3f} mm")
    return 0 if small else 1


if __name__ == "__main__":
    sys.exit(main())

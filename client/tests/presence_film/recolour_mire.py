#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
"""A copy of Mire's VRM with hair and dress in another colour, so that two people of a film are told apart:

    recolour_mire.py VRM_mire.vrm VRM_mire_second_colour.vrm

Only the base colours of those two materials are written, never the skin's or the face's. The file stays outside the tree.
"""

import hashlib
import json
import struct
import sys
from pathlib import Path

MIRE_SHA256 = "f55383a06b98bdd5f9858fd5eaf562d0e393badfe50744c7be991e2b911dd485"
MATERIALS = {"Mire.Mt.Hair", "Mire.Mt.Fleure.Dress"}
COLOUR = [0.871, 0.485, 0.254, 1.0]  # linear, of sRGB f0b98a


def main() -> int:
    source, target = map(Path, sys.argv[1:])
    data = source.read_bytes()
    if hashlib.sha256(data).hexdigest() != MIRE_SHA256:
        print(f"{source} is not the file that is meant")
        return 1
    length = struct.unpack_from("<I", data, 12)[0]
    document = json.loads(data[20 : 20 + length])
    done = set()
    for material in document["materials"]:
        if material["name"] in MATERIALS:
            material["pbrMetallicRoughness"]["baseColorFactor"] = COLOUR
            done.add(material["name"])
    if done != MATERIALS:
        print("a material is missing")
        return 1
    text = json.dumps(document, ensure_ascii=False, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    rest = data[20 + length :]
    total = 20 + len(text) + len(rest)
    target.write_bytes(
        data[:8] + struct.pack("<III", total, len(text), 0x4E4F534A) + text + rest
    )
    print(f"{target} {hashlib.sha256(target.read_bytes()).hexdigest()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

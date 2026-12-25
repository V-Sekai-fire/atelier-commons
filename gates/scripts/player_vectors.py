#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
"""The reference for the packets and the arithmetic of a person on the tick: MOVE, avatar and tracked_part.

  player_vectors.py write     writes layers/vsekaiCommons/design/player_vectors.json
  player_vectors.py check     fails unless that file is what this program writes, byte for byte

The rules are those of entity_packet.md, commands.md and moving.md in that directory, and the numbers are read from
core.json there. The readers (gates/scripts/player_vectors_reader.cpp and client/cube_sandbox/player_packets.gd)
share no code with this. A 64-bit number is written as decimal text, because JSON readers keep only 53 bits of one.
"""

import json
import math
import os
import struct
import sys

DESIGN = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "layers", "vsekaiCommons", "design")
VECTORS = "player_vectors.json"
FULL = 32767
INT64_MOST = 2**63 - 1
# Two physics substeps of 500000 micrometres at full scale: one island tick.
TICK_FULL_SCALE_UM = 2 * 500000

# (first byte, bytes, name, type) as the tables of the pages have them; interfaces_check.py holds the two together.
AVATAR_PAYLOAD = [(68, 8, "tick", "u64"), (76, 4, "zone", "u32"), (80, 2, "parts", "u16"), (84, 8, "input_tick", "u64")]
PART_PAYLOAD = [(68, 8, "tick", "u64"), (76, 4, "zone", "u32")]
MOVE_RUN_BYTES = 22


def core():
    with open(os.path.join(DESIGN, "core.json"), encoding="utf-8") as file:
        return json.load(file)


CORE = core()
CLASS = CORE["wire"]["packet_classes"]
PART = CORE["wire"]["tracked_parts"]
COMMAND = CORE["wire"]["command_types"]
PLAYERS = CORE["players"]


def packet(gid, position, velocity, hlc, packet_class, owner, sub_index, rotation, payload):
    raw = struct.pack("<I3q3h3hQII3h", gid, *position, *velocity, 0, 0, 0, hlc, packet_class << 24 | owner, sub_index, *rotation)
    raw += payload + bytes(2)
    assert len(raw) == 100
    return raw


def avatar(player, zone, position, velocity, hlc, tick, parts, input_tick):
    payload = bytes(6) + struct.pack("<QIHHQ", tick, zone, parts, 0, input_tick) + bytes(6)
    return packet(player, position, velocity, hlc, CLASS["avatar"], player, 0, (0, 0, 0), payload)


def tracked_part(player, zone, part, position, velocity, rotation, hlc, tick):
    payload = bytes(6) + struct.pack("<QI", tick, zone) + bytes(18)
    return packet(player, position, velocity, hlc, CLASS["tracked_part"], player, part, rotation, payload)


def move(zone, player, tick, direction, parts):
    run = struct.pack("<IIQhhH", zone, player, tick, *direction, parts).ljust(78, b"\0")
    return (bytes(4) + run[:36] + bytes(8) + struct.pack("<II", CLASS["command"] << 24, MOVE_RUN_BYTES << 16 | COMMAND["move"])
            + run[36:] + bytes(2))


def divide_rounded(numerator, denominator):
    """To the nearest, and a half away from zero."""
    whole = (2 * abs(numerator) + denominator) // (2 * denominator)
    return whole if numerator >= 0 else -whole


def divide_truncated(numerator, denominator):
    return abs(numerator) // denominator * (1 if numerator >= 0 else -1)


def clamp(value, least, most):
    return max(least, min(most, value))


def step(root, direction):
    """The root and its velocity code after one island tick with this direction."""
    x, z = direction
    squares = x * x + z * z
    if squares > FULL * FULL:
        length = math.isqrt(squares)
        x, z = divide_truncated(x * FULL, length), divide_truncated(z * FULL, length)
    velocity = [divide_rounded(axis * PLAYERS["move_speed_code_max"], FULL) for axis in (x, 0, z)]
    moved = [clamp(at + divide_rounded(code * TICK_FULL_SCALE_UM, FULL), -INT64_MOST - 1, INT64_MOST)
             for at, code in zip(root, velocity)]
    return moved, velocity


def held(value):
    return clamp(value, -INT64_MOST - 1, INT64_MOST)


def take_up_part(root, root_velocity, client_root, client_place, client_velocity):
    """A client's part as the authority sends it in the step that takes it up: its place and velocity in the world."""
    reach = PLAYERS["part_reach_um"]
    place, velocity = [], []
    for axis in range(3):
        by_root = held(root[axis] + held(client_place[axis] - client_root[axis]))
        near = clamp(by_root, held(root[axis] - reach), held(root[axis] + reach))
        place.append(near)
        velocity.append(client_velocity[axis] if near == by_root else root_velocity[axis])
    return place, velocity


def client_part(player, zone, part, position, velocity, rotation, root, tick):
    layout = PLAYERS["part_layout"]
    payload = bytes(6) + struct.pack("<QIBBqq", tick, zone, layout, 0, root[1], root[2])
    raw = bytearray(packet(player, position, velocity, 0, CLASS["tracked_part"], player, part, rotation, payload))
    raw[40:48] = struct.pack("<q", root[0])
    return bytes(raw)


def text(values):
    return [str(value) for value in values]


def build():
    body = 1 << PART["head"] | 1 << PART["left_hand"] | 1 << PART["right_hand"]
    packets, refused, steps, parts = [], [], [], []

    def add_move(name, zone, player, tick, direction, mask):
        packets.append({"name": name, "kind": "move", "from": "client", "zone": zone, "player": player, "tick": str(tick),
                        "direction": list(direction), "parts": mask, "hex": move(zone, player, tick, direction, mask).hex()})

    def add_avatar(name, zone, player, position, velocity, hlc, tick, mask, input_tick):
        packets.append({"name": name, "kind": "avatar", "from": "authority", "zone": zone, "player": player,
                        "position_um": text(position), "velocity": list(velocity), "hlc": str(hlc), "tick": str(tick),
                        "parts": mask, "input_tick": str(input_tick),
                        "hex": avatar(player, zone, position, velocity, hlc, tick, mask, input_tick).hex()})

    def add_client_part(name, zone, player, part, position, velocity, rotation, root, tick):
        packets.append({"name": name, "kind": "tracked_part", "from": "client", "zone": zone, "player": player, "part": part,
                        "position_um": text(position), "velocity": list(velocity), "rotation": list(rotation),
                        "root_um": text(root), "tick": str(tick),
                        "hex": client_part(player, zone, part, position, velocity, rotation, root, tick).hex()})

    def add_part(name, sender, zone, player, part, position, velocity, rotation, hlc, tick):
        packets.append({"name": name, "kind": "tracked_part", "from": sender, "zone": zone, "player": player, "part": part,
                        "position_um": text(position), "velocity": list(velocity), "rotation": list(rotation),
                        "hlc": str(hlc), "tick": str(tick),
                        "hex": tracked_part(player, zone, part, position, velocity, rotation, hlc, tick).hex()})

    add_move("standing", 7777, 201, 1, (0, 0), body)
    add_move("ahead at full", 7777, 201, 2, (0, -FULL), body)
    add_move("slanting, one hand lost", 7777, 203, 90_000, (12000, -23170), body & ~(1 << PART["left_hand"]))
    add_move("nothing tracked", 1, 1, 77, (-1, 1), 0)
    add_move("every field at its end", 2**32 - 1, 2**24 - 1, 2**64 - 1, (-FULL - 1, FULL), 0b11110)
    stamp = 1_766_620_800_000 << 16
    add_avatar("standing", 7777, 201, (0, 0, 1_600_000), (0, 0, 0), stamp, 640, body, 1)
    add_avatar("walking", 7777, 203, (-1_234_567, 0, 89_012_345), (1500, 0, -2896), stamp | 7, 641, 0b01010, 90_000)
    add_avatar("before any MOVE", 1, 1, (5, 0, -5), (0, 0, 0), stamp, 1, 0, 0)
    add_avatar("every field at its end", 2**32 - 1, 2**24 - 1, (INT64_MOST, -INT64_MOST - 1, INT64_MOST), (4096, 0, -4096),
               2**64 - 1, 2**64 - 1, 0b11110, 2**64 - 1)
    add_client_part("the head, from its client", 7777, 201, PART["head"], (12_000, 1_600_000, 1_444_996), (10, -20, -4066),
                    (100, -200, 16384), (0, 0, 1_474_996), 2)
    add_part("the head, relayed", "authority", 7777, 201, PART["head"], (12_000, 1_600_000, 1_570_000), (10, -20, 30),
             (100, -200, 16384), stamp, 640)
    add_part("the left hand, relayed", "authority", 7777, 203, PART["left_hand"], (-1_534_567, 1_100_000, 88_612_345),
             (1510, 4, -2900), (-5000, 6000, -32768), stamp | 7, 641)
    add_client_part("the right hand, from its client", 7777, 203, PART["right_hand"], (-934_567, 1_100_000, 88_612_345),
                    (1500, 0, -2896), (32767, -32767, 32767), (-1_234_567, 0, 89_012_345), 90_000)
    add_client_part("the hips from a client, every field at its end", 2**32 - 1, 2**24 - 1, PART["hips"],
                    (-INT64_MOST - 1, INT64_MOST, -INT64_MOST - 1), (-FULL - 1, FULL, -FULL - 1), (-FULL, FULL, -FULL - 1),
                    (INT64_MOST, -INT64_MOST - 1, INT64_MOST), 2**64 - 1)
    add_part("the hips, every field at its end", "authority", 2**32 - 1, 2**24 - 1, PART["hips"],
             (-INT64_MOST - 1, INT64_MOST, -INT64_MOST - 1), (-FULL - 1, FULL, -FULL - 1), (-FULL, FULL, -FULL - 1),
             2**64 - 1, 2**64 - 1)

    good_move = move(7777, 201, 2, (0, -FULL), body)
    left = 1 << CORE["players"]["avatar_left_bit"]
    add_avatar("has left", 7777, 203, (-1_234_567, 0, 89_012_345), (0, 0, 0), stamp, 642, left, 90_001)
    good_avatar = avatar(201, 7777, (0, 0, 0), (0, 0, 0), stamp, 640, body, 1)
    good_part = tracked_part(201, 7777, PART["head"], (0, 1_600_000, 0), (0, 0, 0), (0, 0, 0), stamp, 640)

    def refuse(name, sender, source, *changes):
        raw = bytearray(source)
        for at, value in changes:
            raw[at] = value
        refused.append({"name": name, "from": sender, "hex": bytes(raw).hex()})

    refuse("a position sent by a client: an avatar", "client", good_avatar)
    refuse("the retired class 3", "authority", good_avatar, (51, CORE["wire"]["packet_classes_retired"]["persona"]))
    refuse("an avatar whose gid is not its owner", "authority", good_avatar, (0, 202))
    refuse("an avatar of player 0", "authority", good_avatar, (0, 0), (48, 0))
    refuse("an avatar with a sub-index", "authority", good_avatar, (52, 1))
    refuse("an avatar with a part that does not exist", "authority", good_avatar, (80, 0b100010))
    refuse("has left, with a part", "authority", good_avatar, (80, 0b00010), (81, left >> 8))
    refuse("a MOVE that says its player has left", "client", good_move, (24, 0), (25, left >> 8))
    refuse("part 0", "authority", good_part, (52, 0))
    refuse("part 5", "authority", good_part, (52, 5))
    refuse("a part whose gid is not its owner", "authority", good_part, (0, 202))
    own_part = client_part(201, 7777, PART["head"], (0, 1_600_000, 0), (0, 0, 0), (0, 0, 0), (0, 0, 0), 2)
    refuse("a part from a client in layout 0", "client", own_part, (80, 0))
    refuse("a part from a client in layout 2", "client", own_part, (80, 2))
    refuse("a part as the authority sends it, from a client", "client", good_part)
    for at in (34, 62, 81, 98):
        refuse(f"a part from a client with byte {at} set", "client", own_part, (at, 1))
    refuse("a MOVE from the authority", "authority", good_move)
    refuse("a MOVE of 21 bytes", "client", good_move, (54, 21))
    refuse("a MOVE with a byte after its run", "client", good_move, (30, 1))
    refuse("a MOVE with a gid", "client", good_move, (0, 1))
    refuse("a MOVE with a part that does not exist", "client", good_move, (24, 1))
    refuse("a MOVE of player 0", "client", good_move, (8, 0))
    refused.append({"name": "a MOVE cut short", "from": "client", "hex": good_move[:99].hex()})

    root = [0, 0, 1_600_000]
    for direction in ((0, 0), (0, -FULL), (0, -FULL), (FULL, 0), (FULL, FULL), (-FULL - 1, -FULL - 1), (12000, -23170), (1, -1), (4, -4),
                      (5, -5), (-3, 32766), (FULL, 1), (0, 0)):
        after, velocity = step(root, direction)
        steps.append({"direction": list(direction), "root_um": text(root), "after_um": text(after), "velocity": velocity})
        root = after
    for start, direction in (([INT64_MOST - 5, 7, -INT64_MOST], (FULL, -FULL)), ([-61_000_000_000_000_000, 0, 3], (-9000, 100))):
        after, velocity = step(start, direction)
        steps.append({"direction": list(direction), "root_um": text(start), "after_um": text(after), "velocity": velocity})

    reach = PLAYERS["part_reach_um"]
    most, least = INT64_MOST, -INT64_MOST - 1
    for root, root_velocity, own_root, own_place, own_velocity in (
            ([0, 0, 1_600_000], [0, 0, -4096], [0, 0, 1_600_000], [12_000, 1_600_000, 1_570_000], [10, -20, -4066]),
            ([875_028, 0, 0], [4096, 0, 0], [0, 0, 0], [300_000, 1_100_000, 0], [4096, 0, 0]),
            ([0, 0, 0], [0, 0, 0], [40_000, -7, 0], [340_000, 1_099_993, 5], [100, 6, -7]),
            ([-5_000_000, 0, 0], [0, 0, 0], [0, 0, 0], [reach, -reach, reach + 1], [100, 100, 100]),
            ([0, 0, 0], [4096, 0, 0], [0, 0, 0], [900_000_000, 1_100_000, -900_000_000], [500, 6, -500]),
            ([5, 6, 7], [0, 0, 0], [1_000_000_000, 0, 0], [0, 1_600_000, 0], [1, 2, 3]),
            ([5, 6, 7], [0, 0, 0], [least, most, least], [most, least, least], [1, 2, 3]),
            ([most, 0, least], [0, 0, 0], [0, 0, 0], [1, 2, -3], [1, 2, 3])):
        place, velocity = take_up_part(root, root_velocity, own_root, own_place, own_velocity)
        parts.append({"root_um": text(root), "root_velocity": root_velocity, "client_root_um": text(own_root),
                      "client_um": text(own_place), "client_velocity": own_velocity,
                      "position_um": text(place), "velocity": velocity})

    return {"_comment": "Written by gates/scripts/player_vectors.py; don't edit. packets: each decodes to its fields and "
                        "encodes back. refused: a receiver drops each, given who sent it. steps: moving.md, The step. The tick of an avatar and of a part from the authority counts those steps, not the heartbeat's tick. "
                        "parts: a client's part in the step in which the authority takes it up.",
            "packets": packets, "refused": refused, "steps": steps, "parts": parts}


def rendered():
    """One vector to a line, so that a change shows as the vector it changes."""
    built = build()
    sections = [f'  "_comment": {json.dumps(built.pop("_comment"))}']
    for name, rows in built.items():
        sections.append(f'  "{name}": [\n' + ",\n".join("    " + json.dumps(row) for row in rows) + "\n  ]")
    return "{\n" + ",\n".join(sections) + "\n}\n"


def main():
    path = os.path.join(DESIGN, VECTORS)
    if sys.argv[1:] == ["write"]:
        with open(path, "w", encoding="utf-8", newline="\n") as file:
            file.write(rendered())
        return 0
    if len(sys.argv) in (2, 3) and sys.argv[1] == "check":
        with open(sys.argv[2] if len(sys.argv) == 3 else path, encoding="utf-8") as file:
            there = file.read().splitlines()
        wanted = rendered().splitlines()
        wrong = [number for number in range(max(len(there), len(wanted)))
                 if there[number:number + 1] != wanted[number:number + 1]]
        for number in wrong[:5]:
            print(f"{VECTORS}:{number + 1}: not what the reference writes")
        if not wrong:
            print(f"{VECTORS}: {len(wanted)} lines, as the reference writes them")
        return 1 if wrong else 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main())

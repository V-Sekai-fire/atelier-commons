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
AVATAR_PAYLOAD = [(68, 8, "tick", "u64"), (76, 4, "zone", "u32"), (80, 2, "parts", "u16"), (84, 8, "input_tick", "u64"),
                  (92, 4, "crossings", "u32")]
PART_PAYLOAD = [(68, 8, "tick", "u64"), (76, 4, "zone", "u32"), (82, 6, "turning", "3 × Int16")]
# root_x is where the authority's packets have their hlc.
CLIENT_PART = [(40, 8, "root_x", "Int64"), (68, 8, "tick", "u64"), (76, 4, "zone", "u32"), (80, 1, "part_layout", "u8"),
               (82, 8, "root_y", "Int64"), (90, 8, "root_z", "Int64")]
MOVE_RUN_BYTES = 64
TURNING_PARTS = 8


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


def avatar(player, zone, position, velocity, hlc, tick, parts, input_tick, crossings=0):
    payload = bytes(6) + struct.pack("<QIHHQI", tick, zone, parts, 0, input_tick, crossings) + bytes(2)
    return packet(player, position, velocity, hlc, CLASS["avatar"], player, 0, (0, 0, 0), payload)


def tracked_part(player, zone, part, position, velocity, rotation, hlc, tick, turning=(0, 0, 0)):
    payload = bytes(6) + struct.pack("<QIH3h", tick, zone, 0, *turning) + bytes(10)
    return packet(player, position, velocity, hlc, CLASS["tracked_part"], player, part, rotation, payload)


def move(zone, player, tick, direction, parts, earlier=(), crossed=0, tick_there=0, zone_there=0):
    run = struct.pack("<IIQhhHBB", zone, player, tick, *direction, parts, len(earlier), crossed)
    run += b"".join(struct.pack("<2h", *one) for one in earlier).ljust(28, b"\0")
    run = (run + struct.pack("<QI", tick_there, zone_there)).ljust(78, b"\0")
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


def motion_at(line, tick):
    """Where a line (tick, position, velocity, rotation, turning) says that its thing is at a tick that is not before it."""
    since = tick - line["tick"]
    position = [held(at + divide_rounded(code * TICK_FULL_SCALE_UM, FULL) * since)
                for at, code in zip(line["position"], line["velocity"])]
    rotation = [code + divide_rounded(rate * since, TURNING_PARTS) for code, rate in zip(line["rotation"], line["turning"])]
    swing = [clamp(code, -FULL, FULL) for code in rotation[:2]]
    return position, swing + [(rotation[2] + 32768) % 65536 - 32768]


class Drawer:
    """What a viewer draws of the lines that came. The place is in micrometres and the turn in codes, in floats."""

    # Micrometres a tick.
    FASTEST = 6.0 * 1e6 / 32
    FASTER = 2.0 * 1e6 / 32  # than the thing, when that is faster already
    MIXED_IN = 3.0 * 1e6 / 32
    FITS, FITS_CODES = 20000, 728
    LEAST, RATE_IN = 4, 2  # ticks

    def __init__(self):
        self.lines, self.mixes = [], {}  # mixes: by a line's tick, from where what is drawn goes over to it
        self.off, self.rate, self.since, self.takes = [0.0] * 6, [0.0] * 6, 0.0, 0

    @staticmethod
    def near(twist, other):
        turns = (twist - other) / 65536
        return twist - 65536 * math.copysign(math.floor(abs(turns) + 0.5), turns)

    def of(self, line, tick):
        position, rotation = motion_at(line, tick)
        return [float(number) for number in position + rotation]

    def knot(self, tick):
        for index in range(len(self.lines) - 1, -1, -1):
            line = self.lines[index]
            if line["tick"] <= tick:
                return self.of(line, tick)
            if index and tick > self.mixes[line["tick"]] and tick > self.lines[index - 1]["tick"]:
                after, before = self.of(line, tick), self.of(self.lines[index - 1], tick)
                before[5] = self.near(before[5], after[5])
                start = self.mixes[line["tick"]]
                part = 1 if start < 0 else (tick - start) / (line["tick"] - start)
                return [one + (other - one) * part for one, other in zip(before, after)]
        return self.of(self.lines[0], self.lines[0]["tick"])

    def mixes_from(self, older, newer, at):
        meet = newer["tick"] - 1
        before, after = self.of(older, meet), self.of(newer, meet)
        before[5] = self.near(before[5], after[5])
        apart = math.hypot(*(one - other for one, other in zip(before[:3], after[:3])))
        if apart <= self.FITS and max(abs(one - other) for one, other in zip(before[3:], after[3:])) <= self.FITS_CODES:
            return meet
        start = math.floor(at) + 1
        return start if apart <= self.MIXED_IN * (meet + 1 - start) else -1

    @staticmethod
    def tangent(slopes):
        after = abs(slopes[3] - slopes[2]) + abs(slopes[3] + slopes[2]) / 2
        before = abs(slopes[1] - slopes[0]) + abs(slopes[1] + slopes[0]) / 2
        middle = (slopes[1] + slopes[2]) / 2
        return middle if after + before == 0 else (after * slopes[1] + before * slopes[2]) / (after + before)

    def curve(self, at):
        tick = math.floor(at)
        part = at - tick
        knots = [self.knot(tick - 2 + index) for index in range(6)]
        for index in range(1, 6):
            knots[index][5] = self.near(knots[index][5], knots[index - 1][5])
        place, rate = [], []
        for axis in range(6):
            slopes = [knots[index + 1][axis] - knots[index][axis] for index in range(5)]
            start, end = self.tangent(slopes[0:4]), self.tangent(slopes[1:5])
            place.append(knots[2][axis] + (3 * part**2 - 2 * part**3) * slopes[2] + (part**3 - 2 * part**2 + part) * start
                         + (part**3 - part**2) * end)
            rate.append((6 * part - 6 * part**2) * slopes[2] + (3 * part**2 - 4 * part + 1) * start
                        + (3 * part**2 - 2 * part) * end)
        return place, rate

    def correction(self, passed):
        part, fast = min(passed / self.takes, 1.0), min(passed / self.RATE_IN, 1.0)
        carries = [rate * self.RATE_IN / 3 for rate in self.rate]
        place = [(2 * part**3 - 3 * part**2 + 1) * (off + way) - (1 - fast)**3 * way for off, way in zip(self.off, carries)]
        rate = [(6 * part**2 - 6 * part) * (off + way) / self.takes + (1 - fast)**2 * rate
                for off, way, rate in zip(self.off, carries, self.rate)]
        return place, rate

    def draw(self, at):
        place, rate = self.curve(at)
        if 0 <= at - self.since < self.takes:
            off, off_rate = self.correction(at - self.since)
            place = [one + other for one, other in zip(place, off)]
            rate = [one + other for one, other in zip(rate, off_rate)]
        return place, rate

    def take(self, line, at):
        """A line that came while the moment `at` was drawn. What is drawn does not jump."""
        if any(other["tick"] == line["tick"] for other in self.lines):
            return
        before = self.draw(at) if self.lines else None
        self.lines = sorted(self.lines + [line], key=lambda one: one["tick"])[-16:]
        for older, newer in zip(self.lines, self.lines[1:]):
            if line in (older, newer):
                self.mixes[newer["tick"]] = self.mixes_from(older, newer, at)
        if before is None:
            return
        place, rate = self.curve(at)
        before[0][5] = self.near(before[0][5], place[5])
        self.off = [one - other for one, other in zip(before[0], place)]
        self.rate = [one - other for one, other in zip(before[1], rate)]
        self.since, self.takes = at, 0
        if max(abs(off) + abs(change) for off, change in zip(self.off, self.rate)) < 1:
            return
        thing = math.hypot(*rate[:3])
        for kept in self.lines:
            if kept["tick"] >= at or kept is self.lines[-1]:
                here, after = self.of(kept, kept["tick"]), self.of(kept, kept["tick"] + 1)
                thing = max(thing, math.hypot(*(one - other for one, other in zip(after[:3], here[:3]))))
        way = math.hypot(*(off + rate * self.RATE_IN / 3 for off, rate in zip(self.off[:3], self.rate[:3])))
        self.takes = max(self.LEAST, math.ceil(1.5 * way / (max(self.FASTEST, thing + self.FASTER) - thing)))


class Depth:
    """How many ticks behind the newest one others are drawn, in floats. Counted in what comes, and not in seconds."""

    LEAST, MOST, CHANGES, SHRINKS = 3.0, 8.0, 0.05, 1 / 396

    def __init__(self):
        self.newest, self.wanted, self.behind = 0, self.LEAST, self.LEAST

    def heard(self, tick):
        self.newest = max(self.newest, tick)

    def came(self, tick):
        late = self.newest - min(self.newest, tick)
        if late < self.LEAST:
            self.wanted = max(self.LEAST, self.wanted - self.SHRINKS)
        else:
            self.wanted = max(self.wanted, min(late + 2, self.MOST))

    def advance(self, ticks):
        most = self.CHANGES * ticks
        self.behind += clamp(self.wanted - self.behind, -most, most)
        return self.behind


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
    packets, refused, steps, parts, motions, draws, depths, orders = [], [], [], [], [], [], [], []

    def add_move(name, zone, player, tick, direction, mask, earlier=(), crossed=0, tick_there=0, zone_there=0):
        packets.append({"name": name, "kind": "move", "from": "client", "zone": zone, "player": player, "tick": str(tick),
                        "direction": list(direction), "parts": mask, "earlier": [axis for one in earlier for axis in one],
                        "crossed": crossed, "tick_there": str(tick_there), "zone_there": zone_there,
                        "hex": move(zone, player, tick, direction, mask, earlier, crossed, tick_there, zone_there).hex()})

    def add_avatar(name, zone, player, position, velocity, hlc, tick, mask, input_tick, crossings=0):
        packets.append({"name": name, "kind": "avatar", "from": "authority", "zone": zone, "player": player,
                        "position_um": text(position), "velocity": list(velocity), "hlc": str(hlc), "tick": str(tick),
                        "parts": mask, "input_tick": str(input_tick), "crossings": crossings,
                        "hex": avatar(player, zone, position, velocity, hlc, tick, mask, input_tick, crossings).hex()})

    def add_client_part(name, zone, player, part, position, velocity, rotation, root, tick):
        packets.append({"name": name, "kind": "tracked_part", "from": "client", "zone": zone, "player": player, "part": part,
                        "position_um": text(position), "velocity": list(velocity), "rotation": list(rotation),
                        "root_um": text(root), "tick": str(tick),
                        "hex": client_part(player, zone, part, position, velocity, rotation, root, tick).hex()})

    def add_part(name, sender, zone, player, part, position, velocity, rotation, hlc, tick, turning=(0, 0, 0)):
        packets.append({"name": name, "kind": "tracked_part", "from": sender, "zone": zone, "player": player, "part": part,
                        "position_um": text(position), "velocity": list(velocity), "rotation": list(rotation),
                        "hlc": str(hlc), "tick": str(tick), "turning": list(turning),
                        "hex": tracked_part(player, zone, part, position, velocity, rotation, hlc, tick, turning).hex()})

    add_move("standing", 7777, 201, 1, (0, 0), body)
    add_move("ahead at full", 7777, 201, 2, (0, -FULL), body)
    add_move("slanting, one hand lost", 7777, 203, 90_000, (12000, -23170), body & ~(1 << PART["left_hand"]))
    add_move("nothing tracked", 1, 1, 77, (-1, 1), 0)
    add_move("with the direction of the tick before", 7777, 201, 2, (0, -FULL), body, [(0, 0)])
    add_move("with seven", 7777, 201, 90_000, (100, -200), body, [(1, -1), (2, -2), (3, -3), (4, -4), (5, -5), (6, -6), (7, -7)])
    add_move("the first tick in another island", 7778, 201, 5000, (0, FULL), body, [(0, FULL), (5, 6)], 1, 90_004, 7777)
    add_move("the eighth there, and its first is lost", 7778, 201, 5007, (0, 0), body, [(0, 9)] * 7, 8, 90_004, 7777)
    add_move("into an island whose count is at the start", 7778, 201, 1, (0, 0), 0, [], 1, 2**64 - 1, 0)
    add_move("every field at its end", 2**32 - 1, 2**24 - 1, 2**64 - 1, (-FULL - 1, FULL), 0b11110,
             [(-FULL - 1, FULL), (FULL, -FULL - 1)] * 3 + [(-1, -FULL)], 8, 2**64 - 1, 2**32 - 1)
    stamp = 1_766_620_800_000 << 16
    add_avatar("standing", 7777, 201, (0, 0, 1_600_000), (0, 0, 0), stamp, 640, body, 1)
    add_avatar("walking", 7777, 203, (-1_234_567, 0, 89_012_345), (1500, 0, -2896), stamp | 7, 641, 0b01010, 90_000)
    add_avatar("before any MOVE", 1, 1, (5, 0, -5), (0, 0, 0), stamp, 1, 0, 0)
    add_avatar("every field at its end", 2**32 - 1, 2**24 - 1, (INT64_MOST, -INT64_MOST - 1, INT64_MOST), (4096, 0, -4096),
               2**64 - 1, 2**64 - 1, 0b11110, 2**64 - 1, 2**32 - 1)
    add_client_part("the head, from its client", 7777, 201, PART["head"], (12_000, 1_600_000, 1_444_996), (10, -20, -4066),
                    (100, -200, 16384), (0, 0, 1_474_996), 2)
    add_part("the head, relayed", "authority", 7777, 201, PART["head"], (12_000, 1_600_000, 1_570_000), (10, -20, 30),
             (100, -200, 16384), stamp, 640)
    add_part("the left hand, relayed", "authority", 7777, 203, PART["left_hand"], (-1_534_567, 1_100_000, 88_612_345),
             (1510, 4, -2900), (-5000, 6000, -32768), stamp | 7, 641, (400, -8000, 32767))
    add_client_part("the right hand, from its client", 7777, 203, PART["right_hand"], (-934_567, 1_100_000, 88_612_345),
                    (1500, 0, -2896), (32767, -32767, 32767), (-1_234_567, 0, 89_012_345), 90_000)
    add_client_part("the hips from a client, every field at its end", 2**32 - 1, 2**24 - 1, PART["hips"],
                    (-INT64_MOST - 1, INT64_MOST, -INT64_MOST - 1), (-FULL - 1, FULL, -FULL - 1), (-FULL, FULL, -FULL - 1),
                    (INT64_MOST, -INT64_MOST - 1, INT64_MOST), 2**64 - 1)
    add_part("the hips, every field at its end", "authority", 2**32 - 1, 2**24 - 1, PART["hips"],
             (-INT64_MOST - 1, INT64_MOST, -INT64_MOST - 1), (-FULL - 1, FULL, -FULL - 1), (-FULL, FULL, -FULL - 1),
             2**64 - 1, 2**64 - 1, (FULL, -FULL - 1, -1))

    good_move = move(7777, 201, 2, (0, -FULL), body)
    left = 1 << CORE["players"]["avatar_left_bit"]
    add_avatar("has left", 7777, 203, (-1_234_567, 0, 89_012_345), (0, 0, 0), stamp, 642, left, 90_001, 3)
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
    refuse("a MOVE of 22 bytes, as it was before", "client", good_move, (54, 22))
    refuse("a MOVE with a byte after its run", "client", good_move, (84, 1))
    refuse("a MOVE with an earlier direction beyond those that it counts", "client", good_move, (30, 1))
    refuse("a MOVE with eight earlier directions", "client", good_move, (26, 8))
    refuse("a MOVE with a tick there and no crossing", "client", good_move, (72, 1))
    refuse("a MOVE that crossed nine ticks ago", "client", move(7777, 201, 20, (0, 0), 0), (27, 9))
    refuse("a MOVE that crossed before the first tick", "client", good_move, (27, 3))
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

    for line, ticks in (
            ({"tick": 100, "position": [0, 1_100_000, 5], "velocity": [4096, 10, -4096], "rotation": [100, -200, 300],
              "turning": [0, 0, 0]}, (100, 101, 108, 1100)),
            ({"tick": 100, "position": [0, 0, 0], "velocity": [0, 1, -1], "rotation": [32000, -32000, 32000],
              "turning": [400, -4000, 4001]}, (101, 102, 103, 108)),
            ({"tick": 7, "position": [INT64_MOST - 5, -INT64_MOST, 0], "velocity": [FULL, -FULL, -FULL - 1],
              "rotation": [0, 0, -32768], "turning": [-1, 3, -5]}, (8, 9, 11, 300))):
        for tick in ticks:
            position, rotation = motion_at(line, tick)
            motions.append({"tick": str(line["tick"]), "position_um": text(line["position"]), "velocity": line["velocity"],
                            "rotation": line["rotation"], "turning": line["turning"], "at": str(tick),
                            "after_um": text(position), "after_rotation": rotation})

    def walk(tick, position, velocity, rotation=(0, 0, 0), turning=(0, 0, 0)):
        return {"tick": tick, "position": list(position), "velocity": list(velocity), "rotation": list(rotation),
                "turning": list(turning)}

    running = 125_004
    for name, arrivals in (
            ("news in time: from standing to walking", [(walk(100, (0, 0, 0), (0, 0, 0)), 100.5), (walk(110, (running, 0, 0), (4096, 0, 0)), 107.5)]),
            ("a turn back that comes four ticks late", [(walk(100, (0, 0, 0), (4096, 0, 0)), 100.5),
                                                        (walk(110, (9 * running, 0, 0), (-4096, 0, 0)), 113.5)]),
            ("a stop that comes ten ticks late", [(walk(100, (0, 0, 0), (0, 0, 4096)), 100.5),
                                                  (walk(110, (0, 0, 9 * running), (0, 0, 0)), 119.5)]),
            ("a change between two is lost", [(walk(100, (0, 0, 0), (0, 0, 0)), 100.5),
                                              (walk(130, (12 * running, 0, 9 * running), (0, 0, 0)), 127.5)]),
            ("a change between two is late by a tick", [(walk(100, (0, 0, 0), (4096, 0, 0)), 100.5),
                                                        (walk(111, (9 * running, 0, running), (0, 0, 4096)), 108.5),
                                                        (walk(110, (9 * running, 0, 0), (0, 0, 0)), 109.5)]),
            ("the older of two comes last", [(walk(100, (0, 0, 0), (4096, 0, 0)), 100.5),
                                             (walk(112, (10 * running, 0, 2 * running), (0, 0, 0)), 112.25),
                                             (walk(110, (10 * running, 0, 0), (0, 0, 4096)), 114.5)]),
            ("a hand that turns", [(walk(100, (0, 1_100_000, 0), (100, 0, 0), (1000, -2000, 32000), (4000, 0, 8000)), 100.5),
                                   (walk(106, (18_000, 1_100_000, 0), (0, 0, 0), (4000, -2000, -30000), (0, 0, 0)), 107.5)])):
        drawer, drawn = Drawer(), []
        first, last = arrivals[0][1], arrivals[-1][1]
        waiting = list(arrivals)
        for quarter in range(int((last - first) * 4) + 4 * 24):
            at = first + quarter / 4
            while waiting and waiting[0][1] <= at:
                drawer.take(*waiting.pop(0))
            place = drawer.draw(at)[0]
            if at >= last - 1 or quarter % 8 == 0:
                drawn.append([at] + [round(number, 3) for number in place])
        draws.append({"name": name, "lines": [[line["tick"], came, *line["position"], *line["velocity"], *line["rotation"], *line["turning"]]
                                              for line, came in arrivals],
                      "drawn": drawn})

    # By tick: how late the states are that come in it, and how many in time.
    for name, ticks, late, in_time in (
            ("nothing is late", 60, {}, 1),
            ("up to two ticks late is in time", 60, {10: 1, 20: 2}, 1),
            ("one repair, and then it shrinks", 400, {10: 4}, 5),
            ("later than the most", 200, {10: 20}, 0),
            ("a second one while the first still shows", 300, {10: 3, 30: 5, 60: 4}, 8)):
        depth, seen = Depth(), []
        for tick in range(1, ticks + 1):
            depth.heard(1000 + tick)
            if tick in late:
                depth.came(1000 + tick - late[tick])
            for _ in range(in_time):
                depth.came(1000 + tick)
            behind = depth.advance(1)
            if tick % 10 == 0:
                seen.append([tick, round(behind, 6)])
        depths.append({"name": name, "ticks": ticks, "late": [[tick, by] for tick, by in late.items()] or [[0, 0]],
                       "in_time": in_time, "behind": seen})

    # Of one person: crossings, tick and hlc of an avatar and of the one that a receiver has.
    for one, other in (((7, 90, 5), (7, 89, 9)), ((7, 90, 5), (7, 90, 4)), ((8, 1, 1), (7, 500, 9)),
                       ((0, 1, 1), (0xffffffff, 500, 9)), ((0x80000006, 1, 1), (7, 500, 9)), ((5, 5, 5), (5, 5, 5))):
        ahead = (one[0] - other[0]) & 0xffffffff
        later = 0 < ahead < 0x80000000 if ahead else one[1:] > other[1:]
        orders.append({"one": one, "other": other, "later": int(later)})
        orders.append({"one": other, "other": one, "later": int(not later and one != other)})

    return {"_comment": "Written by gates/scripts/player_vectors.py; don't edit. packets: each decodes to its fields and "
                        "encodes back. refused: a receiver drops each, given who sent it. steps: moving.md, The step. The tick of an avatar and of a part from the authority counts those steps, not the heartbeat's tick. "
                        "parts: a client's part in the step in which the authority takes it up. "
                        "motions: where what was said at a tick puts a thing at a later one. "
                        "draws: what a viewer draws, at each moment (a tick and its fraction) the place in micrometres and the turn in codes. "
                        "orders: whether an avatar (crossings, tick, hlc) is the later word of a person than another. Crossings go round: one "
                        "is after another when it is less than 2^31 ahead of it. "
                        "depths: how many ticks behind the newest others are drawn; in each tick first comes a state that is late, if one is listed, "
                        "and then in_time states of that tick; within a millionth is right. "
                        "A line is its tick, the moment that was drawn when it came, place, velocity, rotation, turning; within 1 and a hundred-thousandth is right.",
            "packets": packets, "refused": refused, "steps": steps, "parts": parts, "motions": motions, "draws": draws,
            "depths": depths, "orders": orders}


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

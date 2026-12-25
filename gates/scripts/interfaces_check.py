#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
"""Hold the wire's reserved numbers to one place each: core.json, one table on one page, and the code that reads them.

  interfaces_check.py [ROOT]     exits 1 with a line for each fault

It checks that no number and no name is reserved twice, a retired one included; that the table of each kind of number
on its page says what core.json says, and that no other page numbers the same thing; that the layout table of each
command is core.json's run of it, and those of the avatar and the tracked part the reference's; and that the constants of the C++ and GDScript readers are
core.json's.
"""

import json
import os
import re
import sys

ROOT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
DESIGN = os.path.join(ROOT, "layers", "vsekaiCommons", "design")
sys.dont_write_bytecode = True
import player_vectors  # noqa: E402  the reference beside this file: its layouts

RUN_BYTES = 78

faults = []


def fault(text):
    faults.append(text)


def read(*parts):
    with open(os.path.join(ROOT, *parts), encoding="utf-8") as file:
        return file.read()


def object_with_unique_names(pairs):
    names = [name for name, _ in pairs]
    for name in sorted(set(names)):
        if names.count(name) > 1:
            fault(f"core.json: the name {name} is written {names.count(name)} times in one object")
    return dict(pairs)


core = json.loads(read("layers", "vsekaiCommons", "design", "core.json"), object_pairs_hook=object_with_unique_names)
wire = core["wire"]


def unique(kind, *tables):
    seen = {}
    for table in tables:
        for name, number in table.items():
            if number in seen:
                fault(f"core.json: {kind} {number} is reserved twice, for {seen[number]} and for {name}")
            seen[number] = name


unique("packet class", wire["packet_classes"], wire["packet_classes_retired"])
unique("part", wire["tracked_parts"])
unique("command type", wire["command_types"])
unique("operation", wire["operations"])
unique("answer", wire["answers"], wire["answers_never_sent"])

if set(wire["command_runs"]) != set(wire["command_types"]):
    fault(f"core.json: a command without a run, or a run without a command: {set(wire['command_runs']) ^ set(wire['command_types'])}")
for name, run in wire["command_runs"].items():
    end = 0
    for at, size, field, _ in run:
        if at != end:
            fault(f"core.json: {name}: {field} is at {at}, and the field before it ends at {end}")
        end = at + size
    if end > RUN_BYTES:
        fault(f"core.json: {name}: a run of {end} bytes, and a command holds {RUN_BYTES}")

pages = {name: read("layers", "vsekaiCommons", "design", name) for name in sorted(os.listdir(DESIGN)) if name.endswith(".md")}


def section(page, heading):
    """The lines under a heading, to the next heading."""
    match = re.search(r"^#+ " + re.escape(heading) + r"\n(.*?)(?=^#|\Z)", pages[page], re.M | re.S)
    if match is None:
        fault(f"{page}: no heading '{heading}'")
        return ""
    return match.group(1)


def rows(text):
    for line in text.splitlines():
        cells = [cell.strip().strip("`") for cell in line.strip().strip("|").split("|")]
        if line.startswith("|") and len(cells) > 1:
            yield cells


def numbers(page, heading, kind, wanted, retired=()):
    """The table under a heading: a number, then its name."""
    found = {}
    for cells in rows(section(page, heading)):
        if not cells[0].isdigit():
            continue
        number = int(cells[0])
        if number in found:
            fault(f"{page}: {kind} {number} is in the table twice, for {found[number]} and for {cells[1]}")
        found[number] = cells[1]
    for number, name in found.items():
        if name == "retired":
            if number not in retired:
                fault(f"{page}: {kind} {number} is retired there and not in core.json")
        elif wanted.get(name) != number:
            fault(f"{page}: {kind} {number} is {name} there, and core.json has {name} at {wanted.get(name)}")
    for name, number in wanted.items():
        if number not in found:
            fault(f"{page}: {kind} {number}, {name}, is not in the table")
    for number in retired:
        if found.get(number) != "retired":
            fault(f"{page}: {kind} {number} is retired and the table does not say so")


numbers("entity_packet.md", "Classes", "packet class", wire["packet_classes"], wire["packet_classes_retired"].values())
numbers("entity_packet.md", "The parts of a body", "part", wire["tracked_parts"])
numbers("commands.md", "The command types", "command type", wire["command_types"])
numbers("commands.md", "The operations", "operation", wire["operations"])
numbers("commands.md", "The answers", "answer", {**wire["answers"], **wire["answers_never_sent"]})

# A page that numbers a command says what core.json says, and the tables stand on one page each.
for page, text in pages.items():
    for heading, home in (("Classes", "entity_packet.md"), ("The parts of a body", "entity_packet.md"), ("The command types", "commands.md"),
                          ("The operations", "commands.md"), ("The answers", "commands.md")):
        if page != home and re.search(r"^#+ " + re.escape(heading) + r"$", text, re.M):
            fault(f"{page}: a second table of numbers, '{heading}', which is on {home}")
    if page != "changelog.md":
        flat = re.sub(r"\s+", " ", text)
        for name, number in re.findall(r"(?:The |`)(\w+)`? (?:command )?is (?:`command` type|command type) (\d+)", flat):
            name = name.lower()
            if name in wire["command_types"] and wire["command_types"][name] != int(number):
                fault(f"{page}: {name} is called command type {number}, and it is {wire['command_types'][name]}")


def layout(page, heading, wanted):
    """The rows of a layout table, those that say 'zero' aside, against the reference's."""
    found = []
    wanted = [tuple(row) for row in wanted]
    for cells in rows(section(page, heading)):
        span = re.fullmatch(r"(\d+)(?:–(\d+))?", cells[0])
        if span and cells[1] != "zero":
            found.append((int(span[1]), int(span[2] or span[1]) - int(span[1]) + 1, cells[1], cells[2]))
    for row in wanted:
        if row not in found:
            fault(f"{page}, {heading}: the reference has {row[2]} at {row[0]}, {row[1]} bytes, {row[3]}, and the table has not")
    for row in found:
        if row not in wanted:
            fault(f"{page}, {heading}: the table has {row[2]} at {row[0]}, {row[1]} bytes, {row[3]}, and the reference has not")


for heading, name in (("MOVE", "move"), ("The party", "party"), ("The Like", "like"), ("LAYER", "layer"),
                      ("HELLO, WELCOME, and BYE", "hello"), ("HELLO, WELCOME, and BYE", "welcome"),
                      ("HELLO, WELCOME, and BYE", "bye"), ("REDIRECT", "redirect")):
    layout("commands.md", heading, wire["command_runs"][name])
    size = sum(row[1] for row in wire["command_runs"][name])
    if f"0x{size << 16 | wire['command_types'][name]:08x}" not in section("commands.md", heading):
        fault(f"commands.md, {heading}: the sub_index of {name} is 0x{size << 16 | wire['command_types'][name]:08x}")
layout("entity_packet.md", "The payload of an avatar", player_vectors.AVATAR_PAYLOAD)
layout("entity_packet.md", "The payload of a tracked part", player_vectors.PART_PAYLOAD)
layout("entity_packet.md", "A tracked part from a client", player_vectors.CLIENT_PART)


def constant(path, name, wanted):
    match = re.search(r"\b" + name + r"\b\s*:?=\s*(0x[0-9a-fA-F]+|\d+)", read(*path.split("/")))
    if match is None:
        fault(f"{path}: no {name}")
    elif int(match[1], 0) != wanted:
        fault(f"{path}: {name} is {match[1]}, and core.json has {wanted}")


GDSCRIPT = "client/cube_sandbox/entity_packet.gd"
PLAYER = "client/cube_sandbox/player_packets.gd"
for name, number in wire["packet_classes"].items():
    constant(GDSCRIPT, "CLASS_" + name.upper(), number)
for name, number in wire["tracked_parts"].items():
    constant(PLAYER, "PART_" + name.upper(), number)
constant(PLAYER, "COMMAND_MOVE", wire["command_types"]["move"])
COMMANDS = "client/cube_sandbox/command_packets.gd"
for name in ("party", "like", "layer", "hello", "welcome", "redirect", "bye"):
    constant(COMMANDS, "TYPE_" + name.upper(), wire["command_types"][name])
for name in ("grab", "state", "release", "reset"):
    constant("client/cube_sandbox/cube_hold.gd", "OP_" + name.upper(), wire["operations"][name])
for name in ("committed", "busy", "pending"):
    constant("client/cube_sandbox/cube_hold.gd", "OUTCOME_" + name.upper(), wire["answers"][name])
for name in ("grab", "take", "state", "release"):
    constant("fdbserver/netphys/NetphysWire.h", "OP_" + name.upper(), wire["operations"][name])
for name, there in (("committed", "OUT_COMMITTED"), ("denied", "OUT_DENIED"), ("conflict", "OUT_CONFLICT"), ("error", "OUT_ERR")):
    constant("fdbserver/netphys/NetphysCore.h", there, wire["answers"][name])
for name in ("move_speed_code_max", "move_held_ticks", "part_reach_um"):
    constant(PLAYER, name.upper(), core["players"][name])
for name in ("rests", "taken"):
    constant("fdbserver/netphys/NetphysWire.h", "ANSWER_" + name.upper(), wire["answers"][name])
constant("fdbserver/netphys/NetphysWire.h", "CLASS_PROP", wire["packet_classes"]["prop"])
constant("fdbserver/netphys/NetphysWire.h", "CLASS_COMMAND", wire["packet_classes"]["command"])
constant("fdbserver/netphys/NetphysWire.h", "COMMAND_ISLAND_HEARTBEAT", wire["command_types"]["heartbeat"])

for text in faults:
    print(text)
if not faults:
    count = sum(len(wire[table]) for table in ("packet_classes", "packet_classes_retired", "tracked_parts", "command_types", "operations",
                                               "answers", "answers_never_sent"))
    print(f"interfaces: {count} numbers, each reserved once and on one page, and the layouts and constants agree")
sys.exit(1 if faults else 0)

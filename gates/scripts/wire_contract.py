#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
"""Hold the AsyncAPI document of an island session to core.json and to what the codecs do, each way.

  wire_contract.py ASYNCAPI CORE [authority=LINES] [client=LINES]     exits 1 with a line for each fault

LINES is a file of what a codec was seen to do, one fact to a line: gates/scripts/entity_wire_probe.cpp prints the
authority's and client/tests/cube_sandbox/wire_probe.gd the client's. What the document has and core.json or a codec
has not is a fault, and so is what they have and it has not. A codec may lack only what the document's x-not-in-codec
says it lacks.
"""

import json
import sys

import yaml

SIZES = {"u8": 1, "u16": 2, "u32": 4, "u64": 8, "Int16": 2, "Int64": 8}
NUMBERS = {"class": "packet_classes", "part": "tracked_parts", "operation": "operations", "answer": "answers"}

faults = []


def fault(text):
    faults.append(text)


class UniqueKeys(yaml.SafeLoader):
    """The library keeps the last of two equal keys and says nothing."""


def mapping(loader, node):
    keys = [loader.construct_object(key) for key, _ in node.value]
    for key in sorted({str(key) for key in keys if keys.count(key) > 1}):
        fault(f"the document: {key} is written twice, at line {node.start_mark.line + 1}")
    return yaml.SafeLoader.construct_mapping(loader, node, deep=True)


UniqueKeys.add_constructor(yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, mapping)


def size_of(kind):
    if kind in SIZES:
        return SIZES[kind]
    count, _, unit = kind.partition(" ")
    if unit == "bytes" and count.isdigit():
        return int(count)
    if unit.startswith("x ") and unit[2:] in SIZES and count.isdigit():
        return int(count) * SIZES[unit[2:]]
    fault(f"the document: {kind} is no type")
    return 0


def runs(places):
    text, places = [], sorted(places)
    for place in places:
        if text and text[-1][1] == place - 1:
            text[-1][1] = place
        else:
            text.append([place, place])
    return ",".join(f"{first}-{last}" for first, last in text) or "nowhere"


with open(sys.argv[1], encoding="utf-8") as file:
    document = yaml.load(file, UniqueKeys)
with open(sys.argv[2], encoding="utf-8") as file:
    core = json.load(file)
wire = core["wire"]
observed = dict(argument.split("=", 1) for argument in sys.argv[3:])

components = document["components"]
frames, numbers, messages = components["x-frames"], components["x-numbers"], components["messages"]


def check_references(node, path):
    if isinstance(node, dict):
        target = node.get("$ref")
        if target is not None:
            place = document
            for key in target.removeprefix("#/").split("/"):
                place = place.get(key) if isinstance(place, dict) else None
            if place is None:
                fault(f"the document: {path} refers to {target}, which is not there")
        for key, value in node.items():
            check_references(value, f"{path}/{key}")
    elif isinstance(node, list):
        for index, value in enumerate(node):
            check_references(value, f"{path}/{index}")


check_references(document, "#")
carried = {entry["$ref"].rsplit("/", 1)[1] for channel in document["channels"].values() for entry in channel["messages"].values()}
for name in sorted(set(messages) - carried):
    fault(f"the document: no channel carries {name}")

# --- the document and core.json ---------------------------------------------------------------------------------------
for table in ("packet_classes", "packet_classes_retired", "tracked_parts", "command_types", "operations", "answers", "answers_never_sent"):
    there, here = wire[table], numbers.get(table, {})
    for name in sorted(set(there) | set(here)):
        if name not in here:
            fault(f"{table}: core.json has {name}, {there[name]}, and the document has not")
        elif name not in there:
            fault(f"{table}: the document has {name}, {here[name]}, and core.json has not")
        elif here[name] != there[name]:
            fault(f"{table}: {name} is {here[name]} in the document and {there[name]} in core.json")

described = {"packet_classes": {"command"}, "command_types": set()}
for name, message in messages.items():
    layout = message["x-wire"]
    if "class" in layout:
        described["packet_classes"].add(layout["class"])
    if "command" in layout:
        described["command_types"].add(layout["command"])
for table, names in described.items():
    without = set(components["x-without-message"][table])
    for name in sorted(set(wire[table]) - names - without):
        fault(f"{table}: no message of the document is a {name}, and it is not listed as having none")
    for name in sorted((names | without) - set(wire[table])):
        fault(f"{table}: the document has a message for {name}, and core.json has no such name")
    for name in sorted(names & without):
        fault(f"{table}: {name} is listed as having no message, and has one")

for name, message in messages.items():
    layout = message["x-wire"]
    if "command" not in layout or layout["command"] not in wire["command_runs"]:
        continue
    here, end = [], 0
    for field, kind in layout["fields"]:
        size = size_of(kind)
        here.append([end, size, field, "bytes" if kind.endswith(" bytes") else kind])
        end += size
    there = [[at, size, field, kind.replace("×", "x")] for at, size, field, kind in wire["command_runs"][layout["command"]]]
    for row in there:
        if row not in here:
            fault(f"{name}: core.json has {row[2]} at {row[0]} of the run, {row[1]} bytes, {row[3]}, and the document has not")
    for row in here:
        if row not in there:
            fault(f"{name}: the document has {row[2]} at {row[0]} of the run, {row[1]} bytes, {row[3]}, and core.json has not")


for name, message in messages.items():
    for field, value in message["x-wire"].get("constants", {}).items():
        if core["players"].get(field) != value:
            fault(f"{name}: {field} is {value} in the document and {core['players'].get(field)} in core.json")


# --- the document and the codecs --------------------------------------------------------------------------------------
def placed(name, fields, places):
    """Each field with the bytes it takes, in order. The fields must take all of them."""
    rows, at = [], 0
    for field, kind in fields:
        size = size_of(kind)
        rows.append((field, kind, places[at:at + size]))
        at += size
    if at != len(places):
        fault(f"{name}: its fields take {at} bytes, and there are {len(places)}")
    return [row for row in rows if row[0] != "zero"]


def expected():
    """What a codec that agrees with the document does: {message: (size, class, sub_index, {field: (bytes, type)})}."""
    whole = frames["entityPacket"]
    packet = {field: (kind, places) for field, kind, places in placed("packet", whole["fields"], list(range(whole["bytes"])))}
    result = {"packet": (whole["bytes"], None, None, {field: (runs(places), kind) for field, (kind, places) in packet.items() if field != "payload"})}
    for name, message in messages.items():
        layout = message["x-wire"]
        size = message["payload"]["maxLength"]
        if message["payload"]["minLength"] != size:
            fault(f"{name}: a message has one length")
        frame = layout.get("frame")
        if frame is None:
            fields = list(layout["fields"])
            if "extends" in layout:
                fields = messages[layout["extends"]]["x-wire"]["fields"] + fields
            if layout["bytes"] != size:
                fault(f"{name}: {layout['bytes']} bytes, and a payload of {size}")
            rows = placed(name, fields, list(range(size)))
            result[name] = (size, None, None, {field: (runs(places), kind) for field, kind, places in rows})
            continue
        if frames[frame]["bytes"] != size:
            fault(f"{name}: a frame of {frames[frame]['bytes']} bytes, and a payload of {size}")
        if frame == "command":
            run = [first + index for first, count in frames["command"]["run"] for index in range(count)]
            used = sum(size_of(kind) for _, kind in layout["fields"])
            rows = placed(name, layout["fields"] + [["zero", f"{len(run) - used} bytes"]], run)
            sub_index = used << 16 | numbers["command_types"].get(layout["command"], 0)
            result[name] = (size, numbers["packet_classes"].get("command"), sub_index, {field: (runs(places), kind) for field, kind, places in rows})
            continue
        rows = placed(name, layout["fields"], packet["payload"][1])
        fields = {field: (runs(places), kind) for field, kind, places in rows}
        if name != "prop":  # its codec is of the payload alone
            fields["player"] = (runs(packet["gid"][1][:3] + packet["class_owner"][1][:3]), "u24")
            for field in ("pos", "vel", "accel", "hlc", "rot"):
                other, kind = layout.get("instead", {}).get(field, (field, packet[field][0]))
                if size_of(kind) != len(packet[field][1]):
                    fault(f"{name}: {other} takes {size_of(kind)} bytes, and {field} has {len(packet[field][1])}")
                if field not in layout.get("zero", []):
                    fields[other] = (runs(packet[field][1]), kind)
            if not isinstance(layout["sub_index"], int):
                fields["sub_index"] = (runs(packet["sub_index"][1]), packet["sub_index"][0])
        for field, value in layout.get("constants", {}).items():
            at, kind = fields.pop(field)
            if kind != "u8":
                fault(f"{name}: {field} is a constant of {kind}, and only one byte can be")
            constants[name, int(at.partition("-")[0])] = value
        result[name] = (size, numbers["packet_classes"].get(layout["class"]), 0, fields)
    return result


def read_lines(path):
    """The same from what a codec was seen to do, and its numbers and bits."""
    seen, tables, fixed = {}, {}, {}
    with open(path, encoding="utf-8") as file:
        for line in file:
            words = line.split()
            if not words:
                continue
            if words[0] == "bit":
                tables.setdefault(f"bit {words[1]}", set()).add(int(words[2]))
            elif words[0] in NUMBERS:
                tables.setdefault(words[0], set()).add(int(words[1]))
            else:
                name = words[1]
                if name.startswith("command:"):
                    number = int(name.partition(":")[2])
                    name = next((command for command, value in numbers["command_types"].items() if value == number), name)
                if words[0] == "message":
                    whole = len(words) > 3
                    seen[name] = (int(words[2]), int(words[4]) if whole else None, int(words[6], 16) if whole else None, {})
                elif words[0] == "constant":
                    fixed[name, int(words[2])] = int(words[3])
                elif words[0] == "field":
                    seen[name][3][words[-1]] = (words[2], " ".join(words[3:-1]))
                else:
                    fault(f"{path}: {line.strip()}: not a line of a probe")
    if not seen or not tables:
        fault(f"{path}: the probe said nothing")
    return seen, tables, fixed


constants = {}  # (message, byte): its value
wanted = expected()
for side, path in observed.items():
    seen, tables, fixed = read_lines(path)
    lacks, used = set(document["info"]["x-not-in-codec"][side]), set()

    def missing(what):
        used.add(what)
        if what not in lacks:
            fault(f"{side}: the document has {what}, and the codec has not")

    for name in sorted(set(wanted) - set(seen)):
        missing(f"message {name}")
    for name in sorted(set(seen) - set(wanted)):
        fault(f"{side}: the codec has the message {name}, and the document has not")
    for name in sorted(set(seen) & set(wanted)):
        size, number, sub_index, fields = wanted[name]
        if seen[name][0] != size:
            fault(f"{side}: {name} has {seen[name][0]} bytes in the codec and {size} in the document")
        if name != "packet" and (seen[name][1], seen[name][2]) != (number, sub_index):
            fault(f"{side}: {name} is class {seen[name][1]}, sub_index {seen[name][2]} in the codec, and class {number}, sub_index {sub_index} in the document")
        for field in sorted(set(fields) | set(seen[name][3])):
            if field not in seen[name][3]:
                fault(f"{side}: {name}: the document has the field {field}, and the codec has not")
            elif field not in fields:
                fault(f"{side}: {name}: the codec has the field {field}, and the document has not")
            else:
                (places, kind), (places_seen, kind_seen) = fields[field], seen[name][3][field]
                if places != places_seen or kind_seen not in ("-", kind):
                    fault(f"{side}: {name}: {field} is bytes {places_seen}, {kind_seen}, in the codec, and bytes {places}, {kind}, in the document")
    for name, at in sorted(set(constants) | set(fixed)):
        if name in seen and constants.get((name, at)) != fixed.get((name, at)):
            fault(f"{side}: {name}: byte {at} is always {fixed.get((name, at), 0)} in the codec and {constants.get((name, at), 0)} in the document")
    lists = {word: numbers[table] for word, table in NUMBERS.items()}
    lists.update({f"bit {name}": message["x-wire"]["bits"]["parts"] for name, message in messages.items() if "bits" in message["x-wire"]})
    for word, table in lists.items():
        there = tables.get(word, set())
        for name, number in table.items():
            if number not in there:
                missing(f"{word} {name}")
        for number in sorted(there - set(table.values())):
            fault(f"{side}: the codec takes {word} {number}, and the document has no such number")
    for what in sorted(lacks - used):
        print(f"note: {side}: {what} is in the codec now; take it off the document's x-not-in-codec")
    print(f"{side}: {len(seen)} layouts read, {len(used)} things of the document not in this codec")

for text in faults:
    print(text)
if not faults:
    print(f"wire contract: {len(messages)} messages and {sum(len(table) for table in numbers.values())} numbers agree")
sys.exit(1 if faults else 0)

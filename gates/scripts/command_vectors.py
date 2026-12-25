#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
"""The reference for the party, the Like, LAYER, the session's commands, and requests and their answers.

  command_vectors.py write     writes layers/vsekaiCommons/design/command_vectors.json
  command_vectors.py check     fails unless that file is what this program writes, byte for byte

The numbers and the run of each command are read from core.json there; commands.md says what they mean. The client's
reader (client/cube_sandbox/command_packets.gd) shares no code with this. A 64-bit number is written as decimal text,
because JSON readers keep only 53 bits of one.
"""

import json
import os
import struct
import sys

DESIGN = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "layers", "vsekaiCommons", "design")
VECTORS = "command_vectors.json"
FORMATS = {"u8": "<B", "u16": "<H", "u32": "<I", "u64": "<Q", "Int16": "<h", "Int64": "<q"}
RUN_BYTES = 78
FROM_AUTHORITY = ("party", "welcome", "redirect")

with open(os.path.join(DESIGN, "core.json"), encoding="utf-8") as core_file:
    WIRE = json.load(core_file)["wire"]


def packet(name, fields):
    run = bytearray(RUN_BYTES)
    end = 0
    for at, size, field, kind in WIRE["command_runs"][name]:
        raw = fields[field] if kind == "bytes" else struct.pack(FORMATS[kind], fields[field])
        assert len(raw) == size
        end = at + size
        run[at:end] = raw
    head = struct.pack("<II", WIRE["packet_classes"]["command"] << 24, end << 16 | WIRE["command_types"][name])
    raw = bytes(4) + run[:36] + bytes(8) + head + run[36:] + bytes(2)
    assert len(raw) == 100
    return raw


def request(operation, zone, gid, player, identity):
    return struct.pack(">BIII", WIRE["operations"][operation], zone, gid, player) + identity_bytes(identity)


def answer(outcome, gid, identity):
    return struct.pack(">BI", WIRE["answers"][outcome], gid) + identity_bytes(identity)


def identity_bytes(identity):
    return b"" if identity is None else struct.pack(">I", identity)


def build():
    packets, refused, requests, answers = [], [], [], []

    def add(label, name, **fields):
        shown = {}
        for _, size, field, _ in WIRE["command_runs"][name]:
            value = fields[field]
            shown[field] = value.hex() if isinstance(value, bytes) else str(value) if size == 8 else value
        packets.append({"name": label, "command": name, "from": "authority" if name in FROM_AUTHORITY else "client",
                        "fields": shown, "hex": packet(name, fields).hex()})

    most32, most64, most_player = 2**32 - 1, 2**64 - 1, 2**24 - 1
    add("a party", "party", zone=7777, seed=0x5EED, period=41, x=-899_999_999, z=123_456_789, radius_millimeters=50_000,
        ticks_to_next_move=1919)
    add("every field at its end", "party", zone=most32, seed=most64, period=most64, x=-2**63, z=2**63 - 1,
        radius_millimeters=most32, ticks_to_next_move=most32)
    add("a Like for the build of a tick", "like", zone=7777, gid=12, commit_counter=87_334, player=202)
    add("a Like for whatever stands there", "like", zone=7777, gid=12, commit_counter=0, player=202)
    add("every field at its end", "like", zone=most32, gid=most32, commit_counter=most64, player=most_player)
    add("entering an overlay", "layer", zone=7777, player=201, overlay=3, identity=17)
    add("back to the default overlay", "layer", zone=7777, player=201, overlay=0, identity=18)
    add("a new session", "hello", zone=7777, player=201, token=0)
    add("a session gone on with", "hello", zone=7778, player=201, token=0x0123456789ABCDEF)
    add("welcomed", "welcome", zone=7777, player=201, token=0x0123456789ABCDEF)
    add("the session has ended", "welcome", zone=7777, player=201, token=0)
    add("every field at its end", "welcome", zone=most32, player=most_player, token=most64)
    mapped = bytes(10) + b"\xff\xff" + bytes((192, 0, 2, 7))
    digest = bytes(range(0xE0, 0x100))
    add("held by another", "redirect", zone=7778, owner=0xFEDCBA9876543210, address=mapped, port=4433, discovery_port=4434,
        certificate_hash=digest)
    add("held by nobody", "redirect", zone=7778, owner=0, address=bytes(16), port=0, discovery_port=0, certificate_hash=bytes(32))
    add("every field at its end", "redirect", zone=most32, owner=most64, address=b"\xff" * 16, port=65535,
        discovery_port=65535, certificate_hash=b"\xff" * 32)
    add("goodbye", "bye", zone=7777, player=201, token=0x0123456789ABCDEF)

    hello = packet("hello", {"zone": 7777, "player": 201, "token": 0})
    welcome = packet("welcome", {"zone": 7777, "player": 201, "token": 5})
    like = packet("like", {"zone": 7777, "gid": 12, "commit_counter": 0, "player": 202})
    redirect = packet("redirect", {"zone": 7778, "owner": 9, "address": mapped, "port": 4433, "discovery_port": 0,
                                   "certificate_hash": bytes(32)})

    def refuse(label, sender, source, *changes):
        raw = bytearray(source)
        for at, value in changes:
            raw[at] = value
        refused.append({"name": label, "from": sender, "hex": bytes(raw).hex()})

    refuse("a type that was never reserved", "client", hello, (52, 0x04), (53, 0x7F))
    refuse("a WELCOME from a client", "client", welcome)
    refuse("a HELLO from the authority", "authority", hello)
    refuse("a HELLO of 15 bytes", "client", hello, (54, 15))
    refuse("a HELLO with a gid", "client", hello, (0, 1))
    refuse("a HELLO with a byte after its run", "client", hello, (20, 1))
    refuse("a HELLO of player 0", "client", hello, (8, 0))
    refuse("a player of more than 24 bits", "client", hello, (11, 1))
    refuse("a Like with a byte in the second half of the run", "client", like, (97, 1))
    refuse("a REDIRECT of 65 bytes", "authority", redirect, (54, 65))
    refuse("a REDIRECT from a client", "client", redirect)
    refused.append({"name": "a HELLO cut short", "from": "client", "hex": hello[:99].hex()})

    for operation, zone, gid, player, identity in (("grab", 7777, 12, 201, None), ("take", 7777, 12, 202, 1),
                                                   ("state", 7777, 12, 202, 2), ("release", most32, most32, most_player, most32),
                                                   ("reset", 7777, 0, 201, None)):
        requests.append({"operation": operation, "zone": zone, "gid": gid, "player": player, "identity": identity,
                         "hex": request(operation, zone, gid, player, identity).hex()})
    for number, outcome in enumerate(WIRE["answers"]):
        for identity in (None, 0x01020304 + number):
            answers.append({"answer": outcome, "gid": 12, "identity": identity, "hex": answer(outcome, 12, identity).hex()})

    return {"_comment": "Written by gates/scripts/command_vectors.py; don't edit. packets: each decodes to its fields and "
                        "encodes back. refused: a receiver drops each, given who sent it. requests and answers: "
                        "commands.md, Requests and answers.",
            "packets": packets, "refused": refused, "requests": requests, "answers": answers}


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

#!/usr/bin/env python3
"""Write build_golden.csv: the build commands as bytes, from the contract page and not from the C++.

The columns are the command, its fields in the order of the run, and the 100 bytes in hex. build_proof reads
the table on the server's side and client/tests/build_command_test.gd on the client's.
    python3 build_golden.py > build_golden.csv
"""
import struct

SPHERE, BOX, CAPSULE, TORUS = 0x01, 0x02, 0x04, 0x07
PIECE = "<5I4B3I3q3h2I"
SMALL, LARGE = 10_000, 10_000_000


def packet(kind, run):
    data = run + bytes(78 - len(run))
    out = bytearray(100)
    out[4:40] = data[:36]
    out[48:52] = struct.pack("<I", 128 << 24)
    out[52:56] = struct.pack("<I", len(run) << 16 | kind)
    out[56:98] = data[36:]
    return out.hex()


pieces = [
    # zone, player, number, circle, creator, op, colour, sizes, place, turn, from zone, from gid
    (7777, 201, 1, 0, 0, SPHERE, 217, 74, 38, 150_000, 0, 0, 0, 1_200_000, -400_000, 0, 0, 0, 0, 0),
    (7777, 202, 4_294_967_295, 7, 9, BOX, 0, 0, 0, SMALL, LARGE, 250_000, -1, 1, -2_000_000, 1, -1, 32767, 7777, 1),
    (0, 0xFFFFFF, 2, 0xFFFFFFFF, 1, CAPSULE, 255, 255, 255, 300_000, 120_000, 0, 2**53 + 1, -(2**53) - 1, 5, 32767,
     -32767, -32768, 0, 0),
    (4_294_967_295, 3, 77, 1, 2, TORUS, 1, 2, 3, 400_000, 90_000, 0, 0, 0, 0, -12345, 23456, 1024, 7778, 1024),
]
print("command,fields,hex")
for piece in pieces:
    for name, kind in (("build", 2), ("built", 3)):
        print(name, " ".join(map(str, piece)), packet(kind, struct.pack(PIECE, *piece)), sep=",")
for removal in [(7777, 201, 12, 3), (4_294_967_295, 0xFFFFFF, 1024, 4_294_967_295)]:
    print("remove", " ".join(map(str, removal)), packet(4, struct.pack("<4I", *removal)), sep=",")
for zone in (7777, 4_294_967_295):
    print("standing", zone, packet(6, struct.pack("<I", zone)), sep=",")
# The names are in hex here, a minus sign for an empty one, so that a row has no space of its own.
for zone, player, circle, name in [
    (7777, 201, "Lantern Circle", "Maker of Lanterns"),
    (4_294_967_295, 0xFFFFFF, "", "灯" * 11),
]:
    run = struct.pack("<2I35s35s", zone, player, circle.encode(), name.encode())
    print("maker", f"{zone} {player} {circle.encode().hex() or '-'} {name.encode().hex()}", packet(7, run), sep=",")
for answer in [(7777, 201, 1, 1, 0), (7777, 202, 4_294_967_295, 0, 1), (1, 2, 3, 4, 6)]:
    print("answer", " ".join(map(str, answer)), packet(5, struct.pack("<5I", *answer)), sep=",")

# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
"""Pack the smoothed motions of the walk's clips into muscle_motions.bin."""
import sys
import struct
import os
import re
import numpy as np

b = open(sys.argv[1], "rb").read()
n, j = struct.unpack("<ii", b[8:16])
at = 16
names = []
for i in range(n):
    name = b[at : at + 32].split(b"\0")[0].decode()
    (frames,) = struct.unpack("<i", b[at + 32 : at + 36])
    names.append((name, frames, struct.unpack("<f", b[at + 36 : at + 40])[0]))
    at += 32 + 20 + frames * (12 + 18 + 108) + 8 * 12
assert at == len(b), (at, len(b))
if len(sys.argv) < 3:
    print(" ".join(x[0] for x in names))
    sys.exit()
out = open(sys.argv[2], "wb")
out.write(b"MUSCLMO1" + struct.pack("<ii", n, 86))
for name, frames, rate in names:
    q = np.fromfile(f"baked/{name}.qpos", np.float32).reshape(-1, 86)
    print(
        name, frames, rate, round((frames - 1) / rate, 2), "qpos s", (len(q) - 1) / 100
    )
    out.write(name.encode().ljust(32, b"\0") + struct.pack("<i", len(q)) + q.tobytes())
print("bytes", out.tell())

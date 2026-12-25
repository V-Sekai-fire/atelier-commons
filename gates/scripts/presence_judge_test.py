#!/usr/bin/env python3
"""Holds presence_judge.py to records that are made here: two people who walk about, each drawn by the other a tenth of a
second late. They must pass, and each planted fault must be caught by its own words."""

import json
import math
import subprocess
import sys
import tempfile
from pathlib import Path

JUDGE = Path(__file__).with_name("presence_judge.py")
sys.path.insert(0, str(JUDGE.parent))
from presence_judge import name_of  # noqa: E402

SECONDS = 14
LATE_SECONDS = 0.1


def places(player, time):
    """The head and the hands of a person who goes round in a circle and swings the arms."""
    side = 1 if player == 201 else -1
    x, z, swing = 2 * side + math.cos(time), math.sin(time), 0.3 * math.sin(5 * time)
    return [[x, 1.6, z], [x - 0.3, 1.0, z + swing], [x + 0.3, 1.0, z - swing]]


def record(player, other, frames=60, ticks=32, late=LATE_SECONDS, change=lambda drawn: drawn, name=None, seconds=SECONDS,
           there=lambda time: True):
    lines = []
    for index in range(seconds * frames):
        time = index / frames
        lines.append(
            {
                "time": time,
                "server_tick": int(time * ticks),
                "player": player,
                "own": places(player, time),
                "tracked": [True, True, True],
                "up": True,
                "seen": other,
                "name": name or name_of(other),
                "drawn": change(places(other, time - late)) if there(time) else None,
                "tick_ms": 1000 / ticks,
            }
        )
    return lines


def swapped(drawn):
    return [drawn[0], drawn[2], drawn[1]]


def still(_drawn):
    return places(201, 0)


def but_for(start, seconds):
    return lambda time: not start <= time < start + seconds


GOOD = record(201, 202)
# So long that a third of a second of it is less than one frame in a thousand.
LONG_SECONDS = 420
LONG = record(201, 202, frames=30, seconds=LONG_SECONDS)
CASES = [
    ("two people who are there for each other", record(202, 201), 0, "PRESENCE_PASS"),
    ("planted: swapped hands", record(202, 201, change=swapped), 1, "FAIL 202 sees 201: the left hand is where the right hand is"),
    ("planted: another's name", record(202, 201, name=name_of(202)), 1, "FAIL 202 sees 201: named "),
    ("planted: a body that stands still", record(202, 201, change=still), 1, "FAIL 202 sees 201: the head went "),
    ("planted: a body 0.7 s late", record(202, 201, late=0.7), 1, "FAIL 202 sees 201: 0.70 s late"),
    ("planted: a body that blinks for a frame", record(202, 201, there=but_for(6, 0.017)), 1, "FAIL 202 sees 201: drawn in "),
    ("a body missing for 0.2 s of seven minutes", record(202, 201, frames=30, seconds=LONG_SECONDS, there=but_for(60, 0.2)), 0, "PRESENCE_PASS"),
    ("planted: a body missing for 0.3 s of seven minutes", record(202, 201, frames=30, seconds=LONG_SECONDS, there=but_for(60, 0.3)), 1,
     "FAIL 202 sees 201: missing for 0.3"),
    ("planted: a client that recorded nothing", [], 1, "FAIL a client recorded nothing"),
    ("planted: a server with half its ticks", record(202, 201, ticks=15), 3, "PRESENCE_NO_RESULT the server made "),
    ("planted: a client with 10 frames a second", record(202, 201, frames=10), 3, "PRESENCE_NO_RESULT the client of 202 drew "),
]


def main():
    failures = 0
    with tempfile.TemporaryDirectory() as folder:
        paths = [Path(folder) / "one.jsonl", Path(folder) / "other.jsonl"]
        for what, other, status, words in CASES:
            for path, lines in zip(paths, (LONG if len(other) == len(LONG) else GOOD, other)):
                path.write_text("".join(json.dumps(line) + "\n" for line in lines), encoding="utf-8")
            ran = subprocess.run([sys.executable, JUDGE, *paths], capture_output=True, text=True, check=False)
            held = ran.returncode == status and any(line.startswith(words) for line in ran.stdout.splitlines())
            failures += not held
            print("PASS" if held else "FAIL", what)
            if not held:
                print(f"  exit {ran.returncode}, wanted {status} and '{words}'\n{ran.stdout}{ran.stderr}")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()

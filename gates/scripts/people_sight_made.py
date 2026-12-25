#!/usr/bin/env python3
"""Make recordings whose right verdict is known, and hold judge_people_sight.py to it. No server and no network.

An imagined server shows everybody to everybody just as the rule asks. The judge must pass it, and must catch each defect
that it plants in it. Then the same recording with other words about the server, or about the recorder: each must be
NO RESULT, neither pass nor fail.
"""

import argparse
import hashlib
import json
import math
import random
import struct
import subprocess
import sys
from pathlib import Path

STEP_US = 31_250
SECONDS = 40
ZONE = 7777
# Metres along the floor from the first of them; the last walks from near to beyond 210 m and back.
PLACES = {1: 0, 2: 10, 3: 49, 4: 51, 5: 199, 6: 201, 7: 207, 8: 209, 9: 700, 10: 900}
WALKER, STRANGER = 11, 12
BEGIN_US = 1_000_000


def root(player: int, step: int) -> tuple[int, int, int]:
    if player != WALKER:
        return PLACES[player] * 1_000_000, 0, 0
    way = step / (SECONDS * 32)
    return round((30 + 190 * (1 - abs(2 * way - 1))) * 1e6), 0, 5_000_000


def packet(
    gid: int,
    place: tuple,
    stamp: int,
    kind: int,
    owner: int,
    sub_index: int,
    tick: int,
    parts: int,
) -> bytes:
    made = bytearray(100)
    struct.pack_into("<I3q", made, 0, gid, *place)
    struct.pack_into("<QII", made, 40, stamp, kind << 24 | owner, sub_index)
    struct.pack_into("<QIH", made, 68, tick, ZONE, parts)
    return bytes(made)


def make(prefix: Path) -> None:
    chosen = random.Random(1)
    players = [*PLACES, WALKER]
    events = [(BEGIN_US, player, player, "connect") for player in [*players, STRANGER]]
    events += [(BEGIN_US + 1, player, player, "up") for player in [*players, STRANGER]]
    events += [(BEGIN_US + 2, player, player, "line enter") for player in players]
    events += [
        (BEGIN_US + 3, 1, 1, "line grab 1"),
        (BEGIN_US + 4, 1, 1, "grab_answer 0"),
    ]
    end = BEGIN_US + SECONDS * 1_000_000
    events += [(end, 0, 0, "schedule 1 1 1"), (end + 1, 0, 0, "finished")]
    rings: dict[tuple[int, int], int] = {}
    records = []
    for step in range(1, SECONDS * 32):
        roots = {player: root(player, step) for player in players}
        for viewer in players:
            at = BEGIN_US + step * STEP_US + chosen.randrange(8000)
            sent = (
                [packet(0, (0, 0, 0), step, 128, 0, 0, step, 0)]
                if step % 8 == 0
                else []
            )
            for person, place in roots.items():
                far = math.dist(place, roots[viewer]) / 1e6
                before = rings.get((viewer, person), 2)
                ring = (
                    0
                    if far <= 50 or (before == 0 and far <= 52)
                    else 1 if far <= 200 or (before < 2 and far <= 208) else 2
                )
                rings[(viewer, person)] = ring
                if (step + person) % (1, 2, 8)[ring]:
                    continue
                sent.append(packet(person, place, step, 1, person, 0, step, 14))
                if person == 1:  # the cube in their hand goes with them
                    sent.append(packet(1, (0, 1_200_000, 0), step, 4, 1, ZONE, step, 0))
                for part in (1, 2, 3) if ring == 0 else ():
                    offset = (part * 100_000, part * 400_000, 0)
                    sent.append(
                        packet(
                            person,
                            tuple(map(sum, zip(place, offset))),
                            step,
                            2,
                            person,
                            part,
                            step,
                            0,
                        )
                    )
            if step == 3:
                sent.append(
                    packet(2, (5_000_000, 100_000, 0), 1, 4, 0, ZONE, step, 0)
                )  # a cube that rests
            records += [struct.pack("<QI", at, viewer) + each for each in sent]
        records.append(
            struct.pack("<QI", BEGIN_US + step * STEP_US, STRANGER)
            + packet(0, (0, 0, 0), step, 128, 0, 0, step, 0)
        )
    Path(f"{prefix}.packets").write_bytes(b"".join(records))
    Path(f"{prefix}.events").write_text(
        "".join(f"{a} {b} {c} {what}\n" for a, b, c, what in events)
    )


def main() -> int:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("directory", type=Path)
    directory = parser.parse_args().directory
    directory.mkdir(parents=True, exist_ok=True)
    prefix, judge = directory / "made", Path(__file__).with_name(
        "judge_people_sight.py"
    )
    make(prefix)
    program = Path(__file__)  # any file will do as the build under test
    good = {
        "port": 1,
        "program": hashlib.sha256(program.read_bytes()).hexdigest(),
        "process": 1,
        "started": 1,
        "settings": {"NETPHYSD_PEOPLE": "1"},
    }
    events = Path(f"{prefix}.events").read_text()
    keeps_up, starved = "steps=1000 lost=0 in", "steps=1000 lost=50 in"
    stalls = "".join(f"{BEGIN_US + 9 + index} 0 0 stall 41000\n" for index in range(6))
    head, tail = events.split("\n", 1)
    cases = {  # what differs, the exit status, and a line that must be there
        "right": ({}, {}, events, keeps_up, 0, "VIS: PASS"),
        "stopped": (
            {"program": None},
            {"program": None},
            events,
            keeps_up,
            3,
            "NO RESULT: nothing answers",
        ),
        "other_build": (
            {"program": "0" * 64},
            {"program": "0" * 64},
            events,
            keeps_up,
            3,
            "NO RESULT: before the walks",
        ),
        "restarted": (
            {},
            {"process": 2},
            events,
            keeps_up,
            3,
            "NO RESULT: the server was started again",
        ),
        "other_setting": (
            {"settings": {}},
            {"settings": {}},
            events,
            keeps_up,
            3,
            "NO RESULT: before the walks",
        ),
        "recorder_still": (
            {},
            {},
            f"{head}\n{stalls}{tail}",
            keeps_up,
            3,
            "NO RESULT: the recorder stood still",
        ),
        "recorder_lost": (
            {},
            {},
            f"{head}\n{BEGIN_US} 1 1 overflow 4\n{tail}",
            keeps_up,
            3,
            "NO RESULT: the recorder lost",
        ),
        "recorder_failed": (
            {},
            {},
            events.replace("finished", "failed"),
            keeps_up,
            3,
            "NO RESULT: the recorder lost",
        ),
        "starved_and_right": ({}, {}, events, starved, 0, "VIS: PASS"),
    }
    failed = False
    for name, (before, after, said, steps, status, line) in cases.items():
        Path(f"{prefix}.before").write_text(json.dumps({**good, **before}))
        Path(f"{prefix}.after").write_text(json.dumps({**good, **after}))
        Path(f"{prefix}.events").write_text(said)
        Path(f"{prefix}.server").write_text(
            f"netphysd: people zone 7777 {steps} 10 s\n"
        )
        command = [
            sys.executable,
            str(judge),
            str(prefix),
            "--program",
            str(program),
            "--setting",
            "NETPHYSD_PEOPLE=1",
        ]
        for option, ending in (
            ("--server-before", "before"),
            ("--server-after", "after"),
            ("--server-log", "server"),
        ):
            command += [option, f"{prefix}.{ending}"]
        if name == "right":
            command += ["--controls", "--ring", "0", "--ring", "1", "--ring", "2"]
        answer = subprocess.run(command, capture_output=True, text=True)
        verdict = "VIS:" in answer.stdout
        right = (
            answer.returncode == status
            and line in answer.stdout
            and verdict == (status != 3)
        )
        print(f"{'ok' if right else 'WRONG'}: {name}, exit status {answer.returncode}")
        if name == "right" or not right:
            print(answer.stdout + answer.stderr)
        failed = failed or not right
    Path(f"{prefix}.events").write_text(events)
    print("FAIL" if failed else "PASS")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())

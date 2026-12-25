#!/usr/bin/env python3
"""Make recordings whose right verdict is known, and hold judge_people_sight.py to it. No server and no network.

An imagined server sends people as intents, just as the rule asks. The judge must pass it, also when one packet in twenty
is lost, and must catch each defect that it plants in it, and the same loss without repeats. Then the same recording with other words about the server, or about the recorder: each must be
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
from fractions import Fraction
from pathlib import Path

STEP_US = 31_250
SECONDS = 40
ZONE = 7777
# Metres along the floor from the first of them; the last walks from near to beyond 210 m and back.
PLACES = {
    1: 0,
    2: 10,
    3: 49,
    4: 51,
    5: 199,
    6: 201,
    7: 207,
    8: 209,
    9: 700,
    10: 900,
    13: 30,
}
WALKER, STRANGER = 11, 12
TURNS, BLINKS = 2, 13
LEAVING = {8: (20, 24), 3: (18, 23), 13: (19, 22)}  # seconds: from, and to
BEGIN_US = 1_000_000


def codes(player: int, step: int) -> tuple[int, int, int]:
    """The velocity code of the step that reaches a tick."""
    if player == WALKER:  # out and back
        return (4096 * 8 - 1, 0, 0) if step <= SECONDS * 16 else (1 - 4096 * 8, 0, 0)
    if player == TURNS:
        turn = step // 8 % 8 * math.pi / 4
        return round(4096 * math.cos(turn)), 0, round(4096 * math.sin(turn))
    return 0, 0, 0


def swing(step: int) -> int:
    """A hand that goes to and fro beside whoever stands, a metre at 1.6 m a second."""
    return abs(step % 40 - 20) * 50_000


def is_away(player: int, step: int) -> bool:
    since, until = LEAVING.get(player, (0, 0))
    return since * 32 <= step < until * 32


def tracked(player: int, step: int) -> int:
    """The third part of one of them is untracked for half a second, three times."""
    untracked = player == BLINKS and any(at <= step < at + 16 for at in (200, 258, 316))
    return 6 if untracked else 14


def step_um(code: int) -> int:
    return round(
        Fraction(code * 1_000_000, 32767)
    )  # 32767 is odd, so there is no half to round


def rotation(part: int, step: int) -> tuple[int, int, int]:
    """As people_recorder turns the parts of whoever says `turn`; the MOVE of each step has its number."""
    twist = (step // 16 + part) % 8 * 8192
    return step // 16 % 4 * 2000, part * 1000, twist - 65536 if twist > 32767 else twist


def packet(
    gid: int,
    place: tuple,
    velocity: tuple,
    stamp: int,
    kind: int,
    sub_index: int,
    tick: int,
    parts: int,
    turned=(0, 0, 0),
) -> bytes:
    made = bytearray(100)
    struct.pack_into("<I3q3h", made, 0, gid, *place, *velocity)
    struct.pack_into(
        "<QII", made, 40, stamp, kind << 24 | (0 if kind == 128 else gid), sub_index
    )
    struct.pack_into("<3h", made, 56, *turned)
    struct.pack_into("<QIH2xQ", made, 68, tick, ZONE, parts, tick)
    return bytes(made)


class Told:
    """What the imagined server last sent one viewer of one person."""

    def __init__(self) -> None:
        self.place, self.velocity = (0, 0, 0), None
        self.again = 0
        self.ring = 2
        self.goodbyes = 0
        self.first = 0


def make(prefix: Path, loss: float, repeats: int) -> None:
    chosen = random.Random(1)
    players = [*PLACES, WALKER]
    events = [(BEGIN_US, player, player, "connect") for player in [*players, STRANGER]]
    events += [(BEGIN_US + 1, player, player, "up") for player in [*players, STRANGER]]
    events += [(BEGIN_US + 2, player, player, "line enter") for player in players]
    events += [
        (BEGIN_US + 3, 1, 1, "line grab 1"),
        (BEGIN_US + 4, 1, 1, "grab_answer 0"),
    ]
    events += [
        (
            BEGIN_US + (since - 10) * 1_000_000,
            player,
            player,
            f"line mute {until - since + 10}",
        )
        for player, (since, until) in LEAVING.items()
    ]
    events += [(BEGIN_US + 32 * STEP_US + 10_000, TURNS, TURNS, "line turn")]
    for step in range(33, SECONDS * 32):
        for part in (1, 2, 3) if step == 33 or step % 16 == 0 else ():
            pose = " ".join(map(str, rotation(part, step)))
            events += [
                (
                    BEGIN_US + step * STEP_US,
                    TURNS,
                    TURNS,
                    f"sent_pose {part} {step} {pose}",
                )
            ]
    events += [
        (BEGIN_US + step * STEP_US, 1, 1, f"hand_at {swing(step)} 1200000 5000000")
        for step in range(1, SECONDS * 32)
    ]
    end = BEGIN_US + SECONDS * 1_000_000
    events += [(end, 0, 0, "schedule 1 1 1"), (end + 1, 0, 0, "finished")]
    roots = {
        player: (PLACES.get(player, -300) * 1_000_000, 0, 5_000_000)
        for player in players
    }
    told = {(viewer, person): Told() for viewer in players for person in players}
    records = []
    for step in range(1, SECONDS * 32):
        ways = {player: codes(player, step) for player in players}
        for player in players:
            roots[player] = tuple(
                at + step_um(code) for at, code in zip(roots[player], ways[player])
            )
        for viewer in players:
            sent = (
                [packet(0, (0, 0, 0), (0, 0, 0), step, 128, 0, step, 0)]
                if step % 8 == 0
                else []
            )
            for person, place in roots.items():
                state = told[(viewer, person)]
                far = math.dist(place, roots[viewer]) / 1e6
                near = far <= 50 or (state.ring == 0 and far <= 52)
                comes_near = near and state.ring != 0
                state.ring = (
                    0
                    if near
                    else 1 if far <= 200 or (state.ring < 2 and far <= 208) else 2
                )
                if is_away(person, step) or is_away(viewer, step):
                    if not is_away(viewer, step) and state.goodbyes < 3:
                        sent.append(
                            packet(person, place, (0, 0, 0), step, 1, 0, step, 1 << 15)
                        )
                    state.goodbyes += 1
                    state.velocity = None
                    continue
                state.goodbyes = 0
                if state.velocity is None:
                    state.first = 3  # whoever is new goes out three times, however far
                expected = state.velocity and tuple(
                    at + step_um(code) for at, code in zip(state.place, state.velocity)
                )
                new = (
                    (person == TURNS and (step % 16 == 0 or step == 33))
                    or expected != place
                    or state.velocity != ways[person]
                    or tracked(person, step) != tracked(person, step - 1)
                )
                state.place = expected
                turn = step % (1, 2, 8)[state.ring] == 0
                if (new and turn) or comes_near:  # their parts are new to the viewer
                    state.again = repeats + 1
                if (
                    (turn and state.again)
                    or state.first > 0
                    or person == viewer
                    or (step + person) % 32
                    < 1 + (repeats > 0)  # or three lost in a row are a silence
                ):
                    state.again -= state.again > 0 and turn
                    state.first -= state.first > 0
                    state.place, state.velocity = place, ways[person]
                    if person == viewer or chosen.random() >= loss:
                        sent.append(
                            packet(
                                person,
                                place,
                                ways[person],
                                step,
                                1,
                                0,
                                step,
                                tracked(person, step),
                            )
                        )
                    for part in (
                        (1, 2, 3) if state.ring == 0 and person != viewer else ()
                    ):
                        if not tracked(person, step) & 1 << part:
                            continue
                        turned = (
                            rotation(part, step)
                            if person == TURNS and step > 32
                            else (0, 0, 0)
                        )
                        at = (
                            place[0] + part * 100_000,
                            place[1] + part * 400_000,
                            place[2],
                        )
                        if chosen.random() >= loss:
                            sent.append(
                                packet(
                                    person,
                                    at,
                                    ways[person],
                                    step,
                                    2,
                                    part,
                                    step,
                                    0,
                                    turned,
                                )
                            )
                if (
                    person == 1 and step % (1, 2, 8)[state.ring] == 0
                ):  # the cube in their hand
                    sent.append(
                        packet(
                            1,
                            (swing(step), 1_200_000, 5_000_000),
                            (0, 0, 0),
                            step,
                            4,
                            ZONE,
                            step,
                            0,
                        )
                    )
            if step == 3:
                sent.append(
                    packet(2, (5_000_000, 100_000, 0), (0, 0, 0), 1, 4, ZONE, step, 0)
                )  # a cube that rests
            at = BEGIN_US + step * STEP_US + chosen.randrange(8000)
            records += [struct.pack("<QI", at, viewer) + each for each in sent]
        beat = packet(0, (0, 0, 0), (0, 0, 0), step, 128, 0, step, 0)
        records.append(struct.pack("<QI", BEGIN_US + step * STEP_US, STRANGER) + beat)
    records.sort(key=lambda record: int.from_bytes(record[:8], "little"))
    Path(f"{prefix}.packets").write_bytes(b"".join(records))
    Path(f"{prefix}.events").write_text(
        "".join(f"{a} {b} {c} {what}\n" for a, b, c, what in sorted(events))
    )


def main() -> int:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("directory", type=Path)
    parser.add_argument("--only", nargs="*", help="these cases and no others")
    options = parser.parse_args()
    directory = options.directory
    directory.mkdir(parents=True, exist_ok=True)
    prefix, judge = directory / "made", Path(__file__).with_name(
        "judge_people_sight.py"
    )
    make(prefix, 0, 2)
    make(directory / "loss", 0.05, 2)
    make(directory / "loss_once", 0.05, 0)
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
    kept = [line for line in events.splitlines(True) if "hand_at" not in line]
    cases["lines"] = ({}, {}, events, keeps_up, 0, "every kind of line is there")
    cases["lines_missing"] = ({}, {}, "".join(kept), keeps_up, 1, "FAIL: a kind")
    cases["half_in_a_thousand"] = ({}, {}, events, keeps_up, 0, "VIS: PASS")
    failed = False
    cases["loss"] = (
        {},
        {},
        Path(f"{directory}/loss.events").read_text(),
        keeps_up,
        0,
        "VIS: PASS",
    )
    cases["loss_once"] = (
        {},
        {},
        Path(f"{directory}/loss_once.events").read_text(),
        keeps_up,
        1,
        "CHECKS: FAIL",
    )
    for name, (before, after, said, steps, status, line) in cases.items():
        if options.only and name not in options.only:
            continue
        prefix = directory / (name if name in ("loss", "loss_once") else "made")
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
        if name == "half_in_a_thousand":
            command += ["--fail-share", "0.5"]
        if name.startswith("lines"):
            command += ["--lines"]
        if name.startswith("loss"):
            command += ["--loss"]
        if name == "right":
            command += ["--returns"]
            command += ["--controls", "--ring", "0", "--ring", "1", "--ring", "2"]
        answer = subprocess.run(command, capture_output=True, text=True)
        verdict = "VIS:" in answer.stdout
        right = (
            answer.returncode == status
            and line in answer.stdout
            and verdict == (status != 3 and not name.startswith("lines"))
        )
        print(f"{'ok' if right else 'WRONG'}: {name}, exit status {answer.returncode}")
        if name == "right" or not right:
            print(answer.stdout + answer.stderr)
        failed = failed or not right
    (directory / "made.events").write_text(events)
    print("FAIL" if failed else "PASS")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())

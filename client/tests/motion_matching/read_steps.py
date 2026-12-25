# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
"""Read from the pictures of legs_film.gd --view=read how far each planted foot slides on the PuzzleBoard floor.

  read_steps.py DIR [EVERY]          DIR has walk*.png and trace.csv; every EVERYth picture is read, 2 when left out

A disc under the ball of each foot is found by its colour, and the floor's own pattern around it says where it is. The
place is read from the picture alone; the trace only says in which pictures the ball stands on the floor. Limit, written
before any reading: 20 mm in a step.
"""

import csv
import math
import sys
from pathlib import Path

import cv2
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "presence_film"))
from read_floor import BOARDS, FEWEST_CORNERS, corners_of  # noqa: E402

LIMIT_METRES = 0.02
COLOURS = ((255, 0, 255), (0, 255, 0))  # blue, green, red of the left foot's disc and the right one's
FEWEST_PIXELS = 12
STANDS_BELOW = 0.004


def places_of(picture: np.ndarray) -> list[tuple[float, float] | None]:
    grid, pixels = corners_of(cv2.cvtColor(picture, cv2.COLOR_BGR2GRAY))
    if len(grid) < FEWEST_CORNERS:
        return [None, None]
    fit, inside = cv2.findHomography(pixels, grid, cv2.RANSAC, 0.1)
    if fit is None or inside.sum() < FEWEST_CORNERS:
        return [None, None]
    square, column, row = BOARDS["short"]
    places = []
    for colour in COLOURS:
        near = np.abs(picture.astype(int) - np.array(colour)).max(axis=2) < 50
        if near.sum() < FEWEST_PIXELS:
            places.append(None)
            continue
        rows, columns = np.nonzero(near)
        x, y, w = fit @ np.array([columns.mean(), rows.mean(), 1.0])
        places.append(((x / w - column) * square, (y / w - row) * square))
    return places


def main(directory: Path, every: int) -> bool:
    trace = list(csv.reader(open(directory / "trace.csv")))
    pictures = sorted(directory.glob("walk*.png"))
    read = {index: places_of(cv2.imread(str(pictures[index]))) for index in range(0, len(pictures), every)}
    truth = [[tuple(map(float, row[-6 + 3 * side : -3 + 3 * side or None])) for side in range(2)] for row in trace]

    def off(shift: int) -> float:
        apart = [math.hypot(places[side][0] - truth[index + shift][side][0], places[side][1] - truth[index + shift][side][2])
                 for index, places in read.items() for side in range(2)
                 if places[side] and 0 <= index + shift < len(truth) and truth[index + shift][side][1] < STANDS_BELOW]
        return float(np.median(apart)) if apart else math.inf

    shift = min(range(-8, 9), key=off)
    print(f"{len(read)} pictures; the disc is read {off(shift) * 1000:.1f} mm from the skeleton's place in the middle, {shift} lines on")
    worst, steps, unread = 0.0, 0, 0
    for side in range(2):
        places: list[tuple[float, float]] = []
        began = 0
        for index in [*read, None]:
            line = index + shift if index is not None else -1
            stands = 0 <= line < len(trace) and trace[line][7 + 8 * side] == "1" and truth[line][side][1] < STANDS_BELOW
            if stands:
                began = began if places else line
                if read[index][side] is None:
                    unread += 1
                else:
                    places.append(read[index][side])
                continue
            if len(places) > 2:
                slide = max(math.dist(place, places[0]) for place in places)
                steps += 1
                print(f"  {'left ' if side == 0 else 'right'} step at {float(trace[began][0]):6.2f} s, {trace[began][1]}: {len(places)} pictures, slides {slide * 1000:.1f} mm")
                worst = max(worst, slide)
            places = []
    print(f"{steps} steps; a foot slides at most {worst * 1000:.1f} mm in a step, read from the floor (limit {LIMIT_METRES * 1000:.0f} mm); {unread} times not read")
    return steps > 0 and worst <= LIMIT_METRES


if __name__ == "__main__":
    passed = main(Path(sys.argv[1]), int(sys.argv[2]) if len(sys.argv) > 2 else 2)
    print("READ_STEPS_PASS" if passed else "READ_STEPS_FAIL")
    sys.exit(0 if passed else 1)

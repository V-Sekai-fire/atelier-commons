# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
"""Read where a camera stands from a picture of the PuzzleBoard floor (puzzle_floor.gd), with calib-targets.

  read_floor.py proof DIR            the pictures of floor_proof.gd, their controls, the posts, and calib-targets' own sheet
  read_floor.py feet DIR SIGHT OUT [long]   TAPE.TICK.PLAYER.png, written by presence_film.gd --feet, held to the judge's metres

Each board is 500 squares across, one cut of the master from its row 0 and column 0. Master corner (column, row) is the
corner before square (column, row), +X is along the columns and +Z along the rows; BOARDS says which corner is the
world's origin. Limit, written before any reading: 2 cm.
"""

import csv
import math
import sys
from collections import defaultdict
from pathlib import Path

import calib_targets as ct
import cv2
import numpy as np

LIMIT_METRES = 0.02
# (metres of a square, master column and row at the world's origin)
BOARDS = {"short": (0.25, 250, 250), "long": (0.5, 70, 250)}
MASTER = 501
BOARD = ct.PuzzleBoardParams.for_board(ct.PuzzleBoardSpec(rows=500, cols=500, cell_size=250.0))
FEWEST_CORNERS = 20
AROUND, START_ROW, HIGH = 24, 75, 36


def corners_of(picture: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    found = ct.detect_puzzleboard(picture, params=BOARD)
    if found is None:
        return np.zeros((0, 2)), np.zeros((0, 2))
    return np.array([divmod(c.id, MASTER)[::-1] for c in found.corners], float), np.array([c.position for c in found.corners], float)


def place_of(picture: np.ndarray, board: str = "short") -> tuple[float, float, int]:
    """The place under the middle of the picture, in metres, and how many corners say so; 0 when it cannot be read."""
    grid, pixels = corners_of(picture)
    if len(grid) < FEWEST_CORNERS:
        return 0.0, 0.0, 0
    fit, inside = cv2.findHomography(pixels, grid, cv2.RANSAC, 0.1)
    if fit is None or inside.sum() < FEWEST_CORNERS or np.linalg.det(fit[:2, :2]) <= 0:
        return 0.0, 0.0, 0  # few corners, or a floor seen from below
    # A pixel's middle is at a whole number for the detector, so the middle of the picture is at half its size less one half.
    height, width = picture.shape
    x, y, w = fit @ np.array([(width - 1) / 2, (height - 1) / 2, 1.0])
    square, column, row = BOARDS[board]
    return (x / w - column) * square, (y / w - row) * square, int(inside.sum())


def own_sheet() -> bool:
    """calib-targets draws two cuts of its own; where it says a corner is, this program must agree."""
    good = True
    for row, column in ((0, 0), (238, 240)):
        page = ct.PageSpec(size=ct.PageSize(kind="custom", width_mm=280, height_mm=280), margin_mm=20)
        sheet = ct.puzzleboard_document(24, 24, 10.0, origin_row=row, origin_col=column, page=page, render=ct.RenderOptions(png_dpi=254))
        picture = cv2.imdecode(np.frombuffer(ct.render_target_bundle(sheet).png_bytes, np.uint8), cv2.IMREAD_GRAYSCALE)
        grid, pixels = corners_of(picture)
        truth = np.column_stack([(pixels[:, 0] + 0.5 - 200) / 100 + column, (pixels[:, 1] + 0.5 - 200) / 100 + row]) if len(grid) else grid
        worst = float(np.abs(truth - grid).max()) if len(grid) else math.inf
        print(f"calib-targets' own sheet from row {row}, column {column}: {len(grid)} corners, the farthest {worst:.3f} squares off")
        good = good and len(grid) > 400 and worst < 0.05
    return good


def proof(directory: Path) -> bool:
    good = own_sheet()
    posts = {}
    for row in csv.DictReader(open(directory / "places.tsv"), delimiter="\t"):
        picture = cv2.imread(str(directory / row["file"]), cv2.IMREAD_GRAYSCALE)
        kind, x, z = row["kind"], float(row["x"]), float(row["z"])
        if kind == "post":
            columns = read_post(picture)
            number = int(row["file"][5])
            posts[number] = columns
            right = bool(columns) and all(number * HIGH <= column <= (number + 1) * HIGH for column in columns)
            print(f"{row['file']}: {len(columns)} corners of columns {min(columns, default=-1)} to {max(columns, default=-1)}, its own are {number * HIGH} to {(number + 1) * HIGH}: {'ok' if right else 'NOT READ'}")
            good = good and right
            continue
        read_x, read_z, count = place_of(picture, "long" if kind == "long" else "short")
        off = math.hypot(read_x - x, read_z - z) if count else math.inf
        if kind == "mirrored":
            right = count == 0
        elif kind == "shifted":
            right = count > 0 and off > LIMIT_METRES
        else:
            right = count > 0 and off <= LIMIT_METRES
        print(f"{row['file']}: {count} corners, {'nothing read' if not count else f'{off * 1000:.2f} mm off'}: {'ok' if right else 'WRONG'}")
        good = good and right
    return good


def read_post(picture: np.ndarray) -> list[int]:
    """The master columns seen on a post, by a reading that is told nothing of which post it is."""
    grid, _ = corners_of(picture)
    if not all(START_ROW <= row <= START_ROW + AROUND + 2 for row in grid[:, 1]):
        return []
    return [int(column) for column in grid[:, 0]]


def feet(directory: Path, sight: Path, out: Path, board: str = "short") -> bool:
    metres = {}
    for row in csv.DictReader(open(sight), delimiter="\t"):
        metres[(int(row["tick"]), int(row["viewer"]), int(row["person"]))] = float(row["metres"])
    read: dict[int, dict[int, tuple]] = defaultdict(dict)
    with open(out, "w") as table:
        print("tick", "player", "x", "z", "corners", sep="\t", file=table)
        for path in sorted(directory.glob("*.png")):
            _, tick, player, _ = path.name.split(".")
            place = place_of(cv2.imread(str(path), cv2.IMREAD_GRAYSCALE), board)
            read[int(tick)][int(player)] = place
            print(tick, player, f"{place[0]:.6f}", f"{place[1]:.6f}", place[2], sep="\t", file=table)
    pairs = unread = 0
    worst = 0.0
    for tick, places in read.items():
        for (one, here), (other, there) in [tuple(places.items())] if len(places) == 2 else []:
            truth = metres.get((tick, one, other), metres.get((tick, other, one)))
            if truth is None:
                continue
            if not here[2] or not there[2]:
                unread += 1
                continue
            pairs += 1
            off = abs(math.hypot(here[0] - there[0], here[1] - there[1]) - truth)
            worst = max(worst, off)
            if off > LIMIT_METRES:
                print(f"tick {tick}, {one} and {other}: the floor says {off * 1000:.1f} mm otherwise than the server")
    print(f"{pairs} distances read from the floor, {unread} not read, the farthest {worst * 1000:.2f} mm from the server's (limit {LIMIT_METRES * 1000:.0f} mm)")
    return pairs > 0 and unread == 0 and worst <= LIMIT_METRES


if __name__ == "__main__":
    passed = proof(Path(sys.argv[2])) if sys.argv[1] == "proof" else feet(*map(Path, sys.argv[2:5]), *sys.argv[5:6])
    print("READ_FLOOR_PASS" if passed else "READ_FLOOR_FAIL")
    sys.exit(0 if passed else 1)

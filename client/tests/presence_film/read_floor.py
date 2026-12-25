# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
"""Read where a camera stands from a picture of the PuzzleBoard floor (puzzle_floor.gd), with calib-targets.

  read_floor.py proof DIR            the pictures of floor_proof.gd, their controls, the posts, and calib-targets' own sheet
  read_floor.py feet DIR OUT         the pictures of presence_film.gd --feet: where the client has the walker, by the disc

Each board is 500 squares across, one cut of the master from its row 0 and column 0. Master corner (column, row) is the
corner before square (column, row), +X is along the columns and +Z along the rows; BOARDS says which corner is the
world's origin. Limit, written before any reading: 2 cm.
"""

import csv
import math
import sys
from pathlib import Path

import calib_targets as ct
import cv2
import numpy as np

LIMIT_METRES = 0.02
# (metres of a square, master column and row at the world's origin)
BOARDS = {"short": (0.25, 250, 250), "long": (0.5, 70, 250)}
MARK_COLOUR, FEWEST_MARK_PIXELS = 60, 30
MASTER = 501
BOARD = ct.PuzzleBoardParams.for_board(ct.PuzzleBoardSpec(rows=500, cols=500, cell_size=250.0))
FEWEST_CORNERS = 20
AROUND, START_ROW, HIGH = 24, 75, 36


def corners_of(picture: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    found = ct.detect_puzzleboard(picture, params=BOARD)
    if found is None:
        return np.zeros((0, 2)), np.zeros((0, 2))
    return np.array([divmod(c.id, MASTER)[::-1] for c in found.corners], float), np.array([c.position for c in found.corners], float)


def place_of(picture: np.ndarray, board: str = "short", pixel: tuple[float, float] | None = None) -> tuple[float, float, int]:
    """The place under a pixel, or under the middle of the picture, in metres, and how many corners say so; 0 when it cannot be read."""
    grid, pixels = corners_of(picture)
    if len(grid) < FEWEST_CORNERS:
        return 0.0, 0.0, 0
    fit, inside = cv2.findHomography(pixels, grid, cv2.RANSAC, 0.1)
    if fit is None or inside.sum() < FEWEST_CORNERS or np.linalg.det(fit[:2, :2]) <= 0:
        return 0.0, 0.0, 0  # few corners, or a floor seen from below
    # A pixel's middle is at a whole number for the detector, so the middle of the picture is at half its size less one half.
    height, width = picture.shape
    x, y, w = fit @ np.array([*(pixel or ((width - 1) / 2, (height - 1) / 2)), 1.0])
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


def mark_of(picture: np.ndarray) -> tuple[float, float] | None:
    """The middle of the coloured disc on the grey floor, in pixels; None without one, or when the edge cuts it."""
    colour = picture.max(axis=2).astype(float) - picture.min(axis=2)
    colour[colour < MARK_COLOUR] = 0.0
    if (colour > 0).sum() < FEWEST_MARK_PIXELS:
        return None
    if colour[[0, -1], :].any() or colour[:, [0, -1]].any():
        return None
    rows, columns = np.indices(colour.shape)
    return float((colour * columns).sum() / colour.sum()), float((colour * rows).sum() / colour.sum())


def feet(directory: Path, out: Path) -> bool:
    """Reads where the client has the walker, by the disc, and holds it to the client's own number; how far that is from
    the server's place is the result, whatever it is."""
    count = unread = outside = 0
    wrong = farthest = 0.0
    with open(out, "w") as table:
        print("picture", "off", "away", sep="\t", file=table)
        for row in csv.DictReader(open(directory / "truth.tsv"), delimiter="\t"):
            count += 1
            name = row["picture"].replace(":", ".")
            under_viewer, under_walker = (cv2.imread(str(directory / f"{name}.{who}.png")) for who in ("viewer", "walker"))
            here = place_of(cv2.cvtColor(under_viewer, cv2.COLOR_BGR2GRAY), row["board"])
            mark = mark_of(under_walker)
            if mark is None:
                outside += 1
                continue
            there = place_of(cv2.cvtColor(under_walker, cv2.COLOR_BGR2GRAY), row["board"], mark)
            if not here[2] or not there[2]:
                unread += 1
                continue
            wrong = max(wrong, math.hypot(there[0] - float(row["client_x"]), there[1] - float(row["client_z"])))
            wrong = max(wrong, math.hypot(here[0] - float(row["viewer_x"]), here[1] - float(row["viewer_z"])))
            off = math.hypot(there[0] - float(row["server_x"]), there[1] - float(row["server_z"]))
            farthest = max(farthest, off)
            print(row["picture"], f"{off:.6f}", f"{math.hypot(there[0] - here[0], there[1] - here[1]):.6f}", sep="\t", file=table)
    print(f"{count} pairs of pictures, {unread} not read, in {outside} no disc in view")
    print(f"the reading is at most {wrong * 1000:.2f} mm from the places it reads (limit {LIMIT_METRES * 1000:.0f} mm)")
    print(f"the client has the walker at most {farthest * 100:.1f} cm from the server's place, read from the floor")
    return count > 0 and unread == 0 and wrong <= LIMIT_METRES


if __name__ == "__main__":
    passed = proof(Path(sys.argv[2])) if sys.argv[1] == "proof" else feet(*map(Path, sys.argv[2:4]))
    print("READ_FLOOR_PASS" if passed else "READ_FLOOR_FAIL")
    sys.exit(0 if passed else 1)

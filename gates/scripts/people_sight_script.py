#!/usr/bin/env python3
"""Write the walks of the people of gates/scripts/people_sight_live.sh, for people_recorder.

Everybody is shown to everybody, and the distance decides how often: the rings end at 50 m (52 for whoever was nearer) and
at 200 m (208). Everybody starts at one spot and walks 4 m a second, and MOVE can't say a place, so the farthest take 150 s.
"""

import argparse
import math
import random

CENTRE = 301
CENTRE_X = -300  # so that 900 m from the centre is 600 m from where everybody starts

# The case of each person of `cases`, about the centre unless it says otherwise. The script begins with them, as comments.
ROSTER = {
    301: "the centre, with a cube in hand, and head and hands that turn",
    302: "at 49 m",
    303: "at 51 m, come from inside",
    304: "at 51 m, come from outside",
    305: "at 53 m, in depth",
    306: "at 53 m on the slant",
    307: "at 199 m",
    308: "at 201 m, come from inside",
    309: "at 201 m, come from outside",
    310: "at 207 m, come from inside",
    311: "at 209 m",
    312: "at 700 m",
    313: "at 900 m, with a cube in hand",
    314: "walks from near to 215 m and back, with a cube in hand, and head and hands that turn",
    315: "walks along the edge of 50 m, turning all the time",
    316: "walks along the edge of 200 m, turning all the time",
    317: "takes the cube beside that of 318, walks apart from them, passes them, and passes them again",
    318: "takes the cube beside that of 317, walks apart from them, passes them, and passes them again",
    319: "to and fro over the edge of 50 m",
    320: "twenty seconds before their first MOVE",
    321: "never says MOVE",
    322: "silent for fourteen seconds, and back",
    323: "gone without a word, and back",
    324: "near, with a cube 40 m over their head, and no tracked part",
    325: "silent as 322 is, and back before them",
    326: "silent as 322 is, and back after them",
    327: "still beside 322",
    328: "still beside 322, with head and hands that turn",
    347: "still beside 322, after a hand of theirs was not tracked four times",
}


# A hand that isn't tracked for half a second. Four times, 1.8 s apart, so that the keyframe hides it once at most.
HAND_LOST = ["parts 6", "wait 0.5", "parts 14", "wait 1.3"] * 4


def take(cube: int, after: float = 0, high: float = 1.2) -> list[str]:
    """The cubes lie in rows of four, 34 cm apart. Held ones that touch drag each other, so each is taken from a corner when
    the one before is metres away."""
    wait = [f"wait {after:g}"] if after else []
    return [*wait, f"hand 0 {high:g} 0", f"grab {cube}"]


def cases() -> list[str]:
    """One centre and people about it, each with one thing to do; everybody is judged against everybody."""
    lines: list[str] = []

    def walk(player: int, *commands: str, parts: int = 14) -> None:
        begin = [f"parts {parts}", "enter", "wait 1"]
        lines.extend(
            f"{player} {command}" for command in [*begin, *commands, "meet end 28"]
        )

    def go(x: float, z: float) -> str:
        return f"go {CENTRE_X + x:g} {z:g}"

    walk(CENTRE, "turn", *take(1, 4), go(0, 0), "wait 120")
    walk(302, go(49, 0))
    walk(303, go(0, 8), go(0, 51))
    walk(304, go(60, -20), go(51, 0))
    walk(305, go(0, -53))
    walk(306, go(37.5, 37.5))  # though each axis is far under 50
    walk(307, go(199, 0))
    walk(308, go(190, 5), "wait 30", go(201, 5))
    walk(309, go(215, -5), "wait 60", go(201, -5))
    walk(310, go(190, 10), "wait 30", go(207, 10))
    walk(311, go(209, -10))
    walk(312, go(700, 0))
    walk(313, *take(4), go(900, 0))
    walk(314, "turn", *take(13, 8), go(10, 3), go(215, 3), go(10, 3))
    walk(315, go(0, 50), f"arc {CENTRE_X} 0 50 150")
    walk(316, go(200, 20), f"arc {CENTRE_X} 0 200 150")
    walk(
        317,
        *take(6, 16),
        go(-6, 8),
        "meet pair 2",
        go(-36, 8),
        f"pass {CENTRE_X} 8",
        go(36, 8),
        go(-36, 8),
        go(-34, 40),
    )
    walk(
        318,
        *take(7, 16),
        go(6, 8),
        "meet pair 2",
        go(36, 8),
        f"pass {CENTRE_X} 8",
        go(-36, 8),
        go(36, 8),
        go(-36, 42),
    )
    walk(319, go(0, -40), *[go(0, -56), go(0, -44)] * 5)
    lines.append("320 wait 20")
    walk(320, go(20, 0))
    lines.append("321 wait 5")
    walk(322, go(10, -10), "mute 14", "wait 3", go(10, -14))
    walk(
        323,
        go(-10, -10),
        "vanish",
        "wait 14",
        "connect",
        "enter",
        "wait 3",
        go(-10, -14),
    )
    walk(324, *take(16, 12, 40), go(4, -20), parts=0)
    # Everybody's keyframe has a tick of its own, by their number. These and 305 are some ten ticks apart, so that whenever 322
    # is back, somebody's is not at hand to hide that they were not sent again.
    walk(325, go(14, -8), "mute 12.5", "wait 3")
    walk(326, go(18, -10), "mute 19", "wait 3")
    walk(327, go(6, -16))
    walk(347, go(16, -16), *HAND_LOST)
    lines.append("328 wait 0.25")  # their head turns at other ticks than 301's
    walk(328, "turn", go(4, -8))
    return lines


def short() -> list[str]:
    """Fifteen people and a minute, in which each planted defect of the server shows."""
    lines: list[str] = []

    def walk(player: int, *commands: str) -> None:
        lines.extend(
            f"{player} {command}"
            for command in ["parts 14", "enter", "wait 1", *commands, "meet end 15"]
        )

    walk(301, "turn", *take(1), "go -3 0", "wait 60")
    walk(302, "go 0 -6")  # stands for 40 s: gone from every client without keyframes
    walk(303, "go 60 0")  # a cut at 52 m
    walk(304, "turn", "go -70 0")
    for player, x in (
        (305, 12),
        (306, -12),
        (307, 25),
    ):  # news four times a second, and any that is lost shows
        walk(player, f"go {x} 0", f"arc {x} 8 8 50")
    walk(
        308, "go 5 -10", "mute 16", "wait 4"
    )  # leaves the world after ten seconds, and returns
    walk(309, "go -5 -10", "vanish", "wait 16", "connect", "enter", "wait 4")
    walk(310, *take(16, 4), "go 20 20", "pass -20 20", "pass 20 20", "go -20 20")
    # 308, 313 and 314 come back at three times. Who stands still has keyframes some ten ticks apart, by their numbers 302,
    # 312 and 322, so that somebody's is never at hand to hide that they were not sent again.
    walk(312, "go 3 4", *HAND_LOST)
    walk(322, "go -3 4")
    walk(313, "go 8 -6", "mute 13", "wait 4")
    walk(314, "go -8 -6", "mute 19.3", "wait 4")
    lines.append("321 wait 0.25")  # their head turns at other ticks than 301's
    walk(321, "turn", "go 2 8")
    return lines


def trial() -> list[str]:
    """Twenty seconds in which each kind of line that the judge lives on must come. The world lets go after ten of silence."""
    walks = {
        301: ["turn", *take(1), "go -3 0"],
        302: ["go 0 -6", *HAND_LOST[:4]],
        308: ["go 3 -3", "mute 14", "wait 2"],
        313: ["go 3 3", "mute 12.5", "wait 2"],
    }
    return [
        f"{player} {command}"
        for player, commands in walks.items()
        for command in ["parts 14", "enter", "wait 1", *commands, "meet end 4"]
    ]


def crowd(
    people: int, seconds: float, least: float, most: float, seed: int
) -> list[str]:
    """One person who stands, and random walks about them at `least` to `most` metres."""
    lines: list[str] = []
    chosen = random.Random(seed)

    def place() -> tuple[float, float]:
        way, turn = math.sqrt(chosen.uniform(least**2, most**2)), chosen.uniform(
            0, 2 * math.pi
        )
        return way * math.cos(turn), way * math.sin(turn)

    for player in range(401, 401 + people):
        here = (0.0, 0.0) if player == 401 else place()
        lines += [
            f"{player} parts {2 if player % 4 == 0 else 0}",
            f"{player} enter",
            f"{player} wait 1",
        ]
        lines += [
            f"{player} go {here[0]:.3f} {here[1]:.3f}",
            f"{player} meet spread {people}",
        ]
        left = seconds * 4.0 if player != 401 else 0
        while left > 0:
            after = place()
            middle = math.hypot(here[0] + after[0], here[1] + after[1]) / 2
            if middle < least:
                continue  # the straight way there would lead through the empty middle
            left -= math.dist(here, after)
            here = after
            lines.append(f"{player} pass {here[0]:.3f} {here[1]:.3f}")
        lines.append(f"{player} meet end {people}")
    return lines


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("walks", choices=["trial", "cases", "short", "crowd"])
    parser.add_argument("--people", type=int, default=64)
    parser.add_argument("--seconds", type=float, default=60.0)
    parser.add_argument(
        "--least", type=float, default=0.0, help="metres from the middle"
    )
    parser.add_argument("--most", type=float, default=24.0)
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument(
        "--pauses",
        action="store_true",
        help="each third client stands still for 60 ms every 2 s",
    )
    options = parser.parse_args()
    if options.walks == "cases":
        lines = cases()
    elif options.walks == "trial":
        lines = trial()
    elif options.walks == "short":
        lines = short()
    else:
        lines = crowd(
            options.people, options.seconds, options.least, options.most, options.seed
        )
    if options.pauses:
        players = sorted({int(line.split()[0]) for line in lines})
        lines = [f"{player} pauses 2 60" for player in players[::3]] + lines
    if options.walks == "cases":
        lines = [f"# {player} {case}" for player, case in ROSTER.items()] + lines
    print("\n".join(lines))


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Read what netphys_loadclient --roster says of a run, print it as a table, and fail unless it is as expected."""

import argparse
import json
import sys
from pathlib import Path


def problems(run: dict, expect: str, misplaced: int | None) -> list[str]:
    found = []
    if run["vis_gate"] != expect:
        found.append(f"the verdict is {run['vis_gate']}, expected {expect}")
    named = [bot["player"] for bot in run["bots"] if not bot["placed"]]
    if named != ([misplaced] if misplaced else []):
        found.append(f"not at their place: {named}, expected {[misplaced] if misplaced else []}")
    if run["viewers"] != len(run["bots"]):
        found.append(f"{run['viewers']} of {len(run['bots'])} bots connected")
    if misplaced is None and run["viewers_missing_a_peer"]:
        found.append(f"{run['viewers_missing_a_peer']} bots miss a player who is in their halo")
    if expect == "fail" and not run["viewers_seeing_too_much"]:
        found.append("the run failed for another reason than players who see too much")
    return found


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run", type=Path)
    parser.add_argument("--expect", choices=["pass", "fail", "unsound"], required=True)
    parser.add_argument("--misplaced", type=int, help="the one bot that is to be named as not at its place")
    options = parser.parse_args()
    lines = options.run.read_text().splitlines()
    if not lines:
        print("the bots wrote no result")
        return 1
    run = json.loads(lines[-1])
    print("player  at (m)            off (m)  sees             feed Hz  late p99 (ms)")
    for bot in run["bots"]:
        place = " ".join(f"{um / 1e6:g}" for um in bot["point_um"])
        sees = " ".join(map(str, bot["observed"])) or "nobody"
        print(
            f"{bot['player']:<7} {place:<17} {bot['position_error_m']:<8.2f} {sees:<16} {bot['feed_hz_mean']:<8.1f} "
            f"{bot['lateness_us_p99'] / 1000:.1f}"
        )
    print(
        f"verdict: {run['vis_gate']}; {run['viewers_seeing_too_much']} of {run['viewers']} see too much, "
        f"{run['viewers_missing_a_peer']} miss a player"
    )
    found = problems(run, options.expect, options.misplaced)
    for problem in found:
        print("PROBLEM:", problem)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())

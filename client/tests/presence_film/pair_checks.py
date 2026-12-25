#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
"""The judge's checks of two people alone, each as the other's viewer: pair_checks.py JUDGE RECORDING ONE OTHER

It counts nothing itself: JUDGE is judge_people_sight.py, and its own judge_pair is asked for these two.
"""

import importlib.util
import sys


def main() -> int:
    path, prefix, one, other = sys.argv[1:]
    spec = importlib.util.spec_from_file_location("judge_people_sight", path)
    judge = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = judge
    spec.loader.exec_module(judge)
    recording = judge.Recording(prefix)
    truth, verdict = judge.Truth(recording), judge.Verdict()
    people = {int(one), int(other)}
    for session, viewer in recording.player.items():
        for zone, person in truth.ways:
            if people == {viewer, person}:
                judge.judge_pair(truth, verdict, session, zone, person, None)
    due, wrong = sum(verdict.due.values()), sum(verdict.wrong.values())
    if not due:
        print("no checks")
        return 1
    # Never rounded up to a whole 100.
    share = int(1e5 * (due - wrong) / due) / 1e3
    print(f"{due - wrong} of {due} checks hold, {share:.3f} %")
    return 0


if __name__ == "__main__":
    sys.exit(main())

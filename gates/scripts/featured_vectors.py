#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
"""Where the party goes: the reference for the cases, written from the statement below and not from the C++ or GDScript.

  featured_vectors.py write     writes layers/vsekaiCommons/design/featured_vectors.json
  featured_vectors.py check     fails unless that file is what this program writes, and every planted fault changes it
  featured_vectors.py days      plays made-up days and fails unless the party behaves, and the planted faults don't

Time is counted in periods of the island: 1920 ticks, a minute. Whole numbers only; every division rounds down.

The rows
  build    {key, circle, committed_period}
  stay     {build, person, circle, period, activity, invited}: one stay of one person, written when it ends. `activity`
           is in eighths of a minute: an active minute is 8, an idle one 1, taking a copy or building on it 24.
           `invited` is true for somebody the party's invitation brought.
  hosted   {period, build}: the period the party came to a build

fade(age, half) = a - a * (age % half) / (2 * half), where a = ONE >> (age / half), and 0 from 20 halves on

The score of a build at period p
  worth    of a stay with period <= p: ONE * activity / (activity + ACTIVITY_HALF), times fade(p - period, HEAT_HALF)
           / ONE. Divided by INSIDER when the person is of the build's circle or was invited.
  heat     for each person, their worths at the build from the greatest: the first whole, each next one halved once
           more; the sum over all persons
  lift     LIFT * KNOWN / (KNOWN + persons who ever stayed there) * max(fade(p - committed_period, NEW_HALF), ONE / 8)
           / ONE, multiplied before it is divided
  worn     for each hosting by a build of the same circle: its length in periods * fade(p - its end, WORN_HALF),
           halved when it was another build. The hosting that runs ends at p
  score    1 + (heat + lift) * REST * ONE / (REST * ONE + worn)

The party's place in period p, given where it was
  others   the builds committed by p, but the one that hosts now, in the order of their keys. None: nothing changes.
  best     the greatest score among them
  move     with nobody hosting, always. Else when draw(seed ^ STREAM, 2p) % (best + hold) < best, where
           hold = HOLD * (score of the host) + GRACE * best * fade(periods it has hosted, GRACE_HALF) / ONE
  where    draw(seed ^ STREAM, 2p + 1) % (sum of the scores), walking them
`draw` is party_schedule's. No build is ever shut out and none is ever certain: a score is at least 1.
"""

import collections
import json
import pathlib
import random
import sys

NUMBERS = {
    "ONE": 1024,
    "ACTIVITY_HALF": 80,
    "HEAT_HALF": 60,
    "INSIDER": 8,
    "LIFT": 2048,
    "KNOWN": 4,
    "NEW_HALF": 1440,
    "WORN_HALF": 240,
    "REST": 30,
    "HOLD": 8,
    "GRACE": 32,
    "GRACE_HALF": 10,
}
# Each takes one part of the rule away. The cases must catch every one.
PLANTED = (
    "no_fading",
    "no_saturation",
    "returns_in_full",
    "circle_in_full",
    "invited_in_full",
    "no_lift",
    "no_wear",
    "circle_not_worn",
    "no_grace",
    "strict_top",
)
STREAM = 0x6665617475726564
MASK = (1 << 64) - 1
FILE = pathlib.Path(__file__).resolve().parents[2] / "layers/vsekaiCommons/design/featured_vectors.json"
globals().update(NUMBERS)


def draw(seed, index):
    mixed = (seed + (index + 1) * 0x9E3779B97F4A7C15) & MASK
    mixed = ((mixed ^ (mixed >> 30)) * 0xBF58476D1CE4E5B9) & MASK
    mixed = ((mixed ^ (mixed >> 27)) * 0x94D049BB133111EB) & MASK
    return (mixed ^ (mixed >> 31)) >> 1


def fade(age, half):
    if age // half >= 20:
        return 0
    base = ONE >> (age // half)
    return base - base * (age % half) // (2 * half)


def heat_of(build, period, stays, planted):
    by_person = collections.defaultdict(list)
    for stay in stays:
        if stay["build"] != build["key"] or stay["period"] > period:
            continue
        activity = stay["activity"]
        worth = ONE * activity // ACTIVITY_HALF if planted == "no_saturation" else ONE * activity // (activity + ACTIVITY_HALF)
        if planted != "no_fading":
            worth = worth * fade(period - stay["period"], HEAT_HALF) // ONE
        insider = stay["circle"] == build["circle"] and planted != "circle_in_full"
        if insider or (stay["invited"] and planted != "invited_in_full"):
            worth //= INSIDER
        by_person[stay["person"]].append(worth)
    heat = 0
    for worths in by_person.values():
        for turn, worth in enumerate(sorted(worths, reverse=True)):
            heat += worth if planted == "returns_in_full" else worth >> min(turn, 40)
    return heat, len(by_person)


def worn_of(build, period, circle_of, hosted, planted):
    worn = 0
    for index, (start, key) in enumerate(hosted):
        if start >= period or circle_of[key] != build["circle"]:
            continue
        end = hosted[index + 1][0] if index + 1 < len(hosted) else period
        tired = (end - start) * fade(period - end, WORN_HALF)
        if key != build["key"]:
            tired = 0 if planted == "circle_not_worn" else tired // 2
        worn += tired
    return 0 if planted == "no_wear" else worn


def score_of(build, period, stays, circle_of, hosted, planted=""):
    heat, persons = heat_of(build, period, stays, planted)
    lift = 0
    if planted != "no_lift":
        lift = LIFT * KNOWN * max(fade(period - build["committed_period"], NEW_HALF), ONE // 8) // ((KNOWN + persons) * ONE)
    worn = worn_of(build, period, circle_of, hosted, planted)
    return 1 + (heat + lift) * REST * ONE // (REST * ONE + worn)


def place(seed, period, builds, stays, hosted, planted=""):
    """The key of the build that hosts in `period`; empty while there is none. `hosted` holds the rows before it."""
    current = hosted[-1][1] if hosted else ""
    circle_of = {build["key"]: build["circle"] for build in builds}
    others = sorted(
        (build for build in builds if build["committed_period"] <= period and build["key"] != current),
        key=lambda build: build["key"],
    )
    if not others:
        return current
    scores = [score_of(build, period, stays, circle_of, hosted, planted) for build in others]
    best = max(scores)
    if planted == "strict_top":
        own = score_of(next(b for b in builds if b["key"] == current), period, stays, circle_of, hosted) if current else 0
        return others[scores.index(best)]["key"] if best > own else current
    if current:
        host = next(build for build in builds if build["key"] == current)
        hold = HOLD * score_of(host, period, stays, circle_of, hosted, planted)
        if planted != "no_grace":
            hold += GRACE * best * fade(period - hosted[-1][0], GRACE_HALF) // ONE
        if draw(seed ^ STREAM, 2 * period) % (best + hold) >= best:
            return current
    at = draw(seed ^ STREAM, 2 * period + 1) % sum(scores)
    for build, score in zip(others, scores):
        at -= score
        if at < 0:
            return build["key"]
    raise AssertionError("the walk ends inside the sum")


def run(scenario, planted=""):
    hosted = []
    for period in range(scenario["periods"]):
        key = place(int(scenario["seed"]), period, scenario["builds"], scenario["stays"], hosted, planted)
        if key and (not hosted or hosted[-1][1] != key):
            hosted.append((period, key))
    return [{"period": period, "build": key} for period, key in hosted]


def build(key, circle, committed_period=0):
    return {"key": key, "circle": circle, "committed_period": committed_period}


def stay(at, person, circle, period, activity=160, invited=False):
    return {"build": at, "person": person, "circle": circle, "period": period, "activity": activity, "invited": invited}


def scenarios():
    draws = random.Random(20261228)
    names = ("amber", "birch", "cedar", "delta")
    yield "nobody has been anywhere", 7, 240, [build("a", "amber"), build("b", "birch"), build("c", "cedar", 90)], []
    yield "one build only", 7, 40, [build("a", "amber", 5)], [stay("a", "p1", "birch", 9)]
    yield "no build at all", 7, 5, [], []
    busy = [stay("a1", f"p{n}", "delta", 20 + 7 * n) for n in range(24)]
    busy += [stay("b1", "keen", "delta", 5 * n, 24 + n) for n in range(60)]
    busy += [stay("c1", f"c{n % 5}", "cedar", 8 * n) for n in range(36)]
    busy += [stay("a2", f"g{n}", "delta", 60 + 4 * n, 80, True) for n in range(30)]
    works = [build("a1", "amber"), build("a2", "amber"), build("b1", "birch"), build("c1", "cedar"), build("d1", "delta", 100)]
    for seed in (1, 20261228, 2**63 + 11):
        yield f"five builds, four circles, seed {seed}", seed, 300, works, busy
    mixed = [build(f"w{n:02d}", names[n % 4], 25 * n) for n in range(10)]
    walks = [
        stay(f"w{draws.randrange(10):02d}", f"p{draws.randrange(30)}", draws.choice(names), draws.randrange(320),
             draws.choice((1, 8, 24, 80, 400)), draws.random() < 0.3)
        for _ in range(160)
    ]
    walks.append(stay("w00", "p1", "amber", 10_000))
    yield "ten builds made over time, thirty people", 99, 320, mixed, walks


def document():
    rows = []
    for name, seed, periods, builds, stays in scenarios():
        scenario = {"name": name, "seed": str(seed), "periods": periods, "builds": builds, "stays": stays}
        rows.append(scenario | {"hosted": run(scenario)})
    what = (
        "Where the party goes, period by period from 0, each period seeing the hostings before it; written by "
        "gates/scripts/featured_vectors.py, whose head states the rule. `numbers` are first guesses. Nothing runs the "
        "rule yet: no authority records who stays at a build."
    )
    lines = ",\n".join("\t\t" + json.dumps(row) for row in rows)
    return f'{{\n\t"what": {json.dumps(what)},\n\t"numbers": {json.dumps(NUMBERS)},\n\t"scenarios": [\n{lines}\n\t]\n}}\n'


def check(path):
    held = path.read_text(encoding="utf-8")
    problems = [] if held == document() else [f"{path.name} is not what the reference writes; run it with `write`"]
    rows = json.loads(held)["scenarios"]
    for planted in PLANTED:
        changed = sum(run(row, planted) != row["hosted"] for row in rows)
        print(f"{planted}: {changed} of {len(rows)} scenarios change")
        if not changed:
            problems.append(f"control: no case catches {planted}")
    return problems


def day(seed, planted="", builds=24, people=40, periods=1440, faker=False):
    """A made-up day: people stay at builds they are drawn to, three of them loved, and some come by the invitation."""
    luck = random.Random(seed)
    works = [build(f"w{n:02d}", f"circle{n // 2}", 0 if n < builds * 2 // 3 else luck.randrange(periods)) for n in range(builds)]
    draw_to = [6 if n in (0, 1, 4) else 1 for n in range(builds)]
    stays, hosted = [], []
    for period in range(periods):
        if period % 2 == 0:
            person = luck.randrange(people)
            here = [n for n in range(builds) if works[n]["committed_period"] <= period]
            invited = bool(hosted) and luck.random() < 0.4
            at = hosted[-1][1] if invited else works[luck.choices(here, [draw_to[n] for n in here])[0]]["key"]
            stays.append(stay(at, f"p{person}", f"circle{person % (builds // 2)}", period, luck.choice((8, 40, 80, 240)), invited))
        if faker and period % 3 == 0:
            stays.append(stay("w10", "faker", "nobody", period, 240))
        recent = [row for row in stays if row["period"] > period - 600] if planted != "no_fading" else stays
        key = place(seed, period, works, recent, hosted, planted)
        if not hosted or hosted[-1][1] != key:
            hosted.append((period, key))
    time_at = collections.Counter()
    for (start, key), (end, _) in zip(hosted, [*hosted[1:], (periods, "")]):
        time_at[key] += end - start
    circles = collections.Counter()
    for key, spent in time_at.items():
        circles[works[int(key[1:])]["circle"]] += spent
    late = {row["key"] for row in works if 0 < row["committed_period"] < periods - 240}
    return {
        "minutes a stop": periods / len(hosted),
        "loved builds' share": sum(time_at[key] for key in ("w00", "w01", "w04")) / periods,
        "one build's most": max(time_at.values()) / periods,
        "one circle's most": max(circles.values()) / periods,
        "new builds that had it": len(late & set(time_at)) / max(1, len(late)),
        "the 11th build's share": time_at["w10"] / periods,
    }


# What a day has to look like, on average: a tendency, and never a promise about one moment.
WANTED = {
    "minutes a stop": (10, 30),
    "loved builds' share": (0.17, 0.35),
    "one build's most": (0, 0.2),
    "one circle's most": (0, 0.25),
    "new builds that had it": (0.8, 1),
    "the 11th build's share": (0, 0.15),
}


def days(count=6):
    """The rule plain and with one person who comes back to the 11th build all day, and three faults that must show."""
    import concurrent.futures

    kinds = [("", False), ("", True), ("returns_in_full", True), ("no_grace", False), ("strict_top", False)]
    problems = []
    with concurrent.futures.ProcessPoolExecutor(4) as pool:
        waiting = [[pool.submit(day, 100 + seed, name, faker=faker) for seed in range(count)] for name, faker in kinds]
        for (name, faker), jobs in zip(kinds, waiting):
            found = [job.result() for job in jobs]
            means = {key: sum(row[key] for row in found) / count for key in WANTED}
            outside = [key for key, (low, high) in WANTED.items() if not low <= means[key] <= high]
            title = (name or "the rule") + (" with a person who keeps coming back" if faker else "")
            print(f"{title}: " + ", ".join(f"{key} {mean:.2f}" for key, mean in means.items()), flush=True)
            if bool(outside) != bool(name):
                problems.append(f"{title}: {'outside what is wanted: ' + ', '.join(outside) if outside else 'the fault does not show'}")
    return problems


def main():
    path = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else FILE
    if sys.argv[1:2] == ["write"]:
        path.write_text(document(), encoding="utf-8", newline="\n")
    elif sys.argv[1:2] == ["check"]:
        problems = check(path)
        print("\n".join(problems) if problems else "featured_vectors: the file is the reference's, and every planted fault changes it")
        sys.exit(1 if problems else 0)
    elif sys.argv[1:2] == ["days"]:
        problems = days()
        print("\n".join(problems) if problems else "featured_vectors: the days are as wanted, and the three faults show")
        sys.exit(1 if problems else 0)
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()

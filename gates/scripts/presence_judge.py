#!/usr/bin/env python3
"""Whether two people were there for each other, from what their two clients recorded of the same seconds.

presence_judge.py A.jsonl B.jsonl

Each file is one client's own record (client/tests/cube_sandbox/presence_client.gd --record): a line a frame, with where
that person's head and hands were, and where the client drew the other's, by the bones of the avatar. Both clocks are one
machine's. The other is drawn a little in the past, by the network, the island's tick and the buffer. So for each side
one delay is found, the one at which the drawing fits best, and then every frame is held to the limits at that delay.

A part that two clients placed right but on the wrong side, a name that is somebody else's and a body that stands still
while its person moves are each a line that starts with FAIL. Prints PRESENCE_PASS or PRESENCE_FAIL, and exits 0 or 1.

A server that made too few ticks, or a client that drew too few frames, was a machine without time for the test. Then
nothing is said of the presence: PRESENCE_NO_RESULT, and exit 3.
"""

import bisect
import json
import math
import sys

# The limits. A frame is held to the first two at p95: a stall of the machine is not a fault of the drawing.
HEAD_METRES = 0.15
HAND_METRES = 0.25
DELAY_SECONDS_MOST = 0.4
FRAMES_FEWEST = 200
TICKS_A_SECOND_FEWEST = 20
FRAMES_A_SECOND_FEWEST = 20
# Every frame of a viewer in which the other is there is one check of whether they are drawn.
DRAWN_SHARE = 0.999
MISSING_SECONDS_MOST = 0.25
MOVED_METRES = 0.05
# The first second after the other is first drawn is not judged: the buffer finds its depth in it.
SETTLES_SECONDS = 1.0
PARTS = ("head", "left hand", "right hand")


def name_of(player):
    """peer_bodies.gd name_of()."""
    return f"Guest {100 + ((player * 2654435761) & 0xFFFFFFFF) // 65536 % 900}"


def read(path):
    frames = []
    with open(path, encoding="utf-8") as lines:
        for line in lines:
            try:
                frames.append(json.loads(line))
            except json.JSONDecodeError:
                pass  # the last line of a client that was stopped
    return frames


class Track:
    """Where a person's own client had them, at any moment between its frames."""

    def __init__(self, frames):
        self.frames = [frame for frame in frames if frame["up"]]
        self.times = [frame["time"] for frame in self.frames]

    def at(self, time, part):
        index = bisect.bisect_right(self.times, time)
        if index == 0 or index == len(self.times):
            return None
        before, after = self.frames[index - 1], self.frames[index]
        if after["time"] - before["time"] > 0.25 or not (before["tracked"][part] and after["tracked"][part]):
            return None
        share = (time - before["time"]) / (after["time"] - before["time"])
        return [a + (b - a) * share for a, b in zip(before["own"][part], after["own"][part])]


def p95(values):
    return sorted(values)[int((len(values) - 1) * 0.95)] if values else math.inf


def starved(frames):
    """Why this record says nothing, or None."""
    up = [frame for frame in frames if frame["up"]]
    if len(up) < 2:
        return None
    player, seconds = up[0]["player"], up[-1]["time"] - up[0]["time"]
    ticks = (up[-1]["server_tick"] - up[0]["server_tick"]) / seconds
    if ticks < TICKS_A_SECOND_FEWEST:
        return f"the server made {ticks:.1f} ticks a second for {player}, fewer than {TICKS_A_SECOND_FEWEST}"
    if len(up) / seconds < FRAMES_A_SECOND_FEWEST:
        return f"the client of {player} drew {len(up) / seconds:.1f} frames a second, fewer than {FRAMES_A_SECOND_FEWEST}"
    return None


def judge(viewer, seen):
    """The faults in how viewer's client drew the person of seen's record, and a line that says what was measured."""
    faults = []
    if not viewer or not seen:
        return ["a client recorded nothing"], ""
    watcher, watched = viewer[0]["player"], seen[0]["player"]
    who = f"{watcher} sees {watched}"
    track = Track(seen)
    drawn = [frame for frame in viewer if frame.get("seen") == watched and frame.get("drawn")]
    if not drawn or not track.times:
        return [f"{who}: never drawn"], ""
    start = drawn[0]["time"] + SETTLES_SECONDS
    end = min(viewer[-1]["time"], track.times[-1])
    due = [frame for frame in viewer if start <= frame["time"] <= end]
    drawn = [frame for frame in drawn if start <= frame["time"] <= end]
    if len(due) < FRAMES_FEWEST:
        return [f"{who}: the two were there together for {len(due)} frames, fewer than {FRAMES_FEWEST}"], ""
    share = len(drawn) / len(due)
    if share < DRAWN_SHARE:
        faults.append(f"{who}: drawn in {len(drawn)} of {len(due)} frames, {share:.2%}, fewer than {DRAWN_SHARE:.1%}")
    seen_at = [start] + [frame["time"] for frame in drawn] + [due[-1]["time"]]
    missing = max((after - before for before, after in zip(seen_at, seen_at[1:])), default=0.0)
    # A client that drew no frame meanwhile saw nobody missing.
    checks = [frame["time"] for frame in due]
    pause = max((after - before for before, after in zip(checks, checks[1:])), default=0.0)
    if missing > max(MISSING_SECONDS_MOST, pause):
        faults.append(f"{who}: missing for {missing:.2f} s, more than {MISSING_SECONDS_MOST}")

    def errors(delay, part, other=None):
        found = []
        for frame in drawn:
            there = track.at(frame["time"] - delay, part if other is None else other)
            if there is not None:
                found.append(math.dist(there, frame["drawn"][part]))
        return found

    # By the three parts together: a head that only turns fits at any delay.
    delays = [step / 100 for step in range(0, 81, 2)]
    delay = min(delays, key=lambda each: sum(p95(errors(each, part)) for part in range(3)))
    if delay > DELAY_SECONDS_MOST:
        faults.append(f"{who}: {delay:.2f} s late, more than {DELAY_SECONDS_MOST}")
    said = []
    for part, name in enumerate(PARTS):
        worst = p95(errors(delay, part))
        limit = HEAD_METRES if part == 0 else HAND_METRES
        said.append(f"{name} {worst * 1000:.0f} mm")
        if worst > limit:
            faults.append(f"{who}: the {name} is {worst * 1000:.0f} mm off at p95, more than {limit * 1000:.0f}")
        path = sum(math.dist(a["own"][part], b["own"][part]) for a, b in zip(track.frames, track.frames[1:])
                   if start <= b["time"] <= end)
        shown = sum(math.dist(a["drawn"][part], b["drawn"][part]) for a, b in zip(drawn, drawn[1:]))
        if path > MOVED_METRES and shown < 0.5 * path:
            faults.append(f"{who}: the {name} went {path:.2f} m and was shown to go {shown:.2f}")
    for part, other in ((1, 2), (2, 1)):
        if p95(errors(delay, part)) > p95(errors(delay, part, other)):
            faults.append(f"{who}: the {PARTS[part]} is where the {PARTS[other]} is")
    names = {frame["name"] for frame in drawn}
    if names != {name_of(watched)}:
        faults.append(f"{who}: named {', '.join(sorted(names))}, and is {name_of(watched)}")
    ticks = [frame["tick_ms"] for frame in drawn if "tick_ms" in frame]
    return faults, (f"{who}: drawn in {share:.3%} of {len(due)} checks, missing for {missing:.2f} s at most, {delay * 1000:.0f} ms late, at p95 {', '.join(said)} off, "
                    f"as {names.pop() if len(names) == 1 else names}, a tick of {p95(ticks) if ticks else 0:.1f} ms")


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    one, other = read(sys.argv[1]), read(sys.argv[2])
    why = starved(one) or starved(other)
    if why:
        print("PRESENCE_NO_RESULT", why)
        sys.exit(3)
    faults = []
    for viewer, seen in ((one, other), (other, one)):
        found, said = judge(viewer, seen)
        faults += found
        if said:
            print(said)
    for fault in faults:
        print("FAIL", fault)
    print("PRESENCE_FAIL" if faults else "PRESENCE_PASS")
    sys.exit(1 if faults else 0)


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Judge whether everybody was shown to everybody, from a recording of people_recorder and by a rule of its own.

The rule is the operator's: everything is shown, however far, and the distance decides only how often and in how much
detail. To 50 m, and to 52 m for whoever was nearer before, a person comes at each of the 32 ticks a second, with their
tracked parts. To 200 m, kept to 208 m, they come at every second tick, and beyond that at every eighth, without parts.

PRESENT   the longest time with nothing of a person, on the clock and in ticks: 150 ms and 4, 250 ms and 8, 500 ms and 16
RATE      what came in a second of the recorder's own clock, against 32, 16 and 4. Not against the ticks that somebody
          was sent: a server that makes three steps and sends one has none of the others in any recording
PLACE     each person where they were at that tick, which their own avatar says; each resting cube where it rests
DETAIL    the parts of whoever is within 50 m
STRANGERS nothing for a session that has not said MOVE
COST      parts from beyond 52 m: nobody sees wrongly for it, so it is told apart and decides nothing

The places are the people's own. Every person is sent their own avatar wherever they stand, so the distance of two people
is known without asking the server who sees whom. Between two of them a person walked straight. About the edge of a ring
the farther ring's lower demands hold for as long as the pair may be on either side of it, from how fast they move then.
A person is due APPEARS_WITHIN_US after their first MOVE: it has to reach the server and be stepped.

A result is about one build. running_server.py says who answers on the port before the walks and after them. When that
is nobody, another program or other settings than were asked for, or when it was started again meanwhile, the answer is
NO RESULT, with exit status 3. So it is when the recorder itself lost packets or stood still too often. When the host gave up more than
STEPS_LOST_MOST of its steps, it had no processor time: a failure of RATE or PRESENT is then told and is NO RESULT.
"""

import argparse
import bisect
import hashlib
import json
import math
import re
import struct
import sys
from array import array
from collections import Counter, defaultdict
from collections.abc import Callable, Iterator
from pathlib import Path

NEAR_M, KEPT_M = (50.0, 200.0), (52.0, 208.0)  # of the rings 0 and 1; ring 2 has no end
A_SECOND = (32, 16, 4)
GAP_US = (150_000, 250_000, 500_000)
GAP_TICKS = (4, 8, 16)
# Of what is due. A single pair with exactly 98 in 100 passes; a viewer who loses one in fifty of everything does not.
PAIR_LEAST, VIEWER_LEAST = 0.98, 0.99
JUDGED_FROM_S = (
    5.0  # a pair that was in a ring for less has too few packets for a share
)
APPEARS_WITHIN_US = 500_000
HEARTBEAT_GAP_US = 1_500_000  # then a client takes the island for gone
STEPS_LOST_MOST = 0.01
STILL_US, STILL_MOST = (
    40_000,
    5,
)  # the recorder may stand still for longer than this so many times
CELL_US = 125_000  # the distances are taken this often
GONE_AFTER_US = 10_000_000  # moving.md: with no MOVE
PART_REACH_UM = 3_000_000  # on each axis (entity_packet.md)
REST_WITHIN_UM = 10_000
AVATAR, PART, PROP, COMMAND = 1, 2, 4, 128
RECORD = struct.Struct("<QI100s")
FIELDS = struct.Struct(
    "<I3q12xQII12xQIH"
)  # gid, place, hlc, class_owner, sub_index, tick, zone, parts
VERDICTS = ("PRESENT", "RATE", "PLACE", "DETAIL", "STRANGERS")
SHOWN = 8

Place = tuple[int, int, int]


def metres(one: Place, other: Place) -> float:
    return math.dist(one, other) / 1e6


class Stream:
    """What came of one thing to one session: when, and which tick or stamp of it."""

    def __init__(self) -> None:
        self.at = array("q")
        self.tick = array("q")

    def add(self, at: int, tick: int) -> None:
        self.at.append(at)
        self.tick.append(tick)

    def kept(self, keep: Callable[[int, int], bool]) -> "Stream":
        stream = Stream()
        for at, tick in zip(self.at, self.tick):
            if keep(at, tick):
                stream.add(at, tick)
        return stream


class Recording:
    def __init__(self, prefix: str):
        self.path = Path(prefix + ".packets")
        self.events: list[tuple[int, int, int, str]] = []
        for line in Path(prefix + ".events").read_text().splitlines():
            at, session, player, what = line.split(" ", 3)
            self.events.append((int(at), int(session), int(player), what))
        self.player = {
            session: player
            for _, session, player, what in self.events
            if what == "connect"
        }
        self.begin, self.end = self.events[0][0], self.events[-1][0]
        self.avatars: dict[tuple[int, int], Stream] = defaultdict(
            Stream
        )  # by session and person
        self.parts: dict[tuple[int, int, int], Stream] = defaultdict(
            Stream
        )  # by session, person and part
        self.cubes: dict[tuple[int, int], Stream] = defaultdict(
            Stream
        )  # by session and cube
        self.cube_places: dict[tuple[int, int], tuple[int, Place]] = (
            {}
        )  # the newest stamp and its place
        self.beats: dict[int, list[int]] = defaultdict(list)
        self.own: dict[int, dict[int, Place]] = defaultdict(
            dict
        )  # by player and tick, from their own sessions
        self.said: dict[tuple[int, int], int] = (
            {}
        )  # by player and tick: the parts that their own avatar tells of
        self.walk: dict[int, list[tuple[int, Place]]] = defaultdict(
            list
        )  # by player: when, where
        self.held: dict[int, list[tuple[int, Place]]] = defaultdict(
            list
        )  # by cube: as its holder is sent it
        self.count = 0
        for (
            at,
            session,
            gid,
            place,
            stamp,
            kind,
            owner,
            sub_index,
            tick,
            parts,
        ) in self.packets():
            self.count += 1
            if kind == AVATAR:
                self.avatars[(session, gid)].add(at, tick)
                if gid == self.player[session]:
                    self.own[gid][tick] = place
                    self.said[(gid, tick)] = parts
                    self.walk[gid].append((at, place))
            elif kind == PART:
                self.parts[(session, gid, sub_index)].add(at, tick)
            elif kind == PROP:
                self.cubes[(session, gid)].add(at, stamp)
                if stamp >= self.cube_places.get((session, gid), (0, place))[0]:
                    self.cube_places[(session, gid)] = (stamp, place)
                if owner == self.player[session]:
                    self.held[gid].append((at, place))
            elif kind == COMMAND:
                self.beats[session].append(at)

    def packets(self) -> Iterator[tuple]:
        """Each packet's fields; a tick has its island in it, so that no two islands share one."""
        with self.path.open("rb") as file:
            while chunk := file.read(RECORD.size * 65536):
                for at, session, packet in RECORD.iter_unpack(
                    chunk[: len(chunk) // RECORD.size * RECORD.size]
                ):
                    gid, x, y, z, stamp, class_owner, sub_index, tick, zone, parts = (
                        FIELDS.unpack_from(packet)
                    )
                    kind, owner = class_owner >> 24, class_owner & 0xFFFFFF
                    yield at, session, gid, (x, y, z), stamp, kind, owner, sub_index, (
                        zone % 2**20 << 40
                    ) + tick, parts

    def cell(self, at: int) -> int:
        return (at - self.begin) // CELL_US


class Truth:
    """Where everybody was, and when they were in the world, by their own packets and their own script."""

    def __init__(self, recording: Recording):
        self.recording = recording
        self.cells = recording.cell(recording.end) + 1
        self.entered: dict[int, int] = {}
        here: dict[int, list[list[int]]] = defaultdict(list)  # by player: from, to
        self.holds: dict[int, list[int]] = {}  # by cube: from, to
        holds: dict[int, int] = {}
        wanted: dict[int, int] = {}
        for at, _, player, what in recording.events:
            words = what.split()
            if what == "line enter":
                self.entered.setdefault(player, at)
                here[player].append([at + APPEARS_WITHIN_US, recording.end])
            elif (
                words[:2] == ["line", "mute"] and float(words[2]) * 1e6 > GONE_AFTER_US
            ):
                here[player][-1][1] = at + GONE_AFTER_US - APPEARS_WITHIN_US
                here[player].append(
                    [at + int(float(words[2]) * 1e6) + APPEARS_WITHIN_US, recording.end]
                )
            elif what == "line vanish":
                here[player][-1][1] = at
            elif words[:2] == ["line", "grab"]:
                wanted[player] = int(words[2])
            elif what == "grab_answer 0":
                holds[player] = wanted[player]
                self.holds[holds[player]] = [at + APPEARS_WITHIN_US, recording.end]
            elif what == "line release" and player in holds:
                self.holds[holds.pop(player)][1] = at
        self.here = here
        self.tracks = {
            player: self.track(walk) for player, walk in recording.walk.items()
        }
        self.cube_tracks = {gid: self.track(recording.held[gid]) for gid in self.holds}
        self.in_world = {player: self.inside(spans) for player, spans in here.items()}

    def inside(self, spans: list[list[int]]) -> list[bool]:
        cells = [self.recording.begin + cell * CELL_US for cell in range(self.cells)]
        return [
            any(start <= at and at + CELL_US <= end for start, end in spans)
            for at in cells
        ]

    def track(
        self, walk: list[tuple[int, Place]]
    ) -> list[tuple[float, float, float] | None]:
        """The place at the middle of each cell, on the straight way between the packets before and after it."""
        walk = sorted(walk)
        track: list[tuple[float, float, float] | None] = []
        after = 0
        for cell in range(self.cells):
            at = self.recording.begin + cell * CELL_US + CELL_US // 2
            while after < len(walk) and walk[after][0] < at:
                after += 1
            if after == 0 or after == len(walk):
                known = walk[min(after, len(walk) - 1)] if walk else None
                track.append(
                    tuple(map(float, known[1]))
                    if known and abs(known[0] - at) < 1_000_000
                    else None
                )
                continue
            (start, one), (end, other) = walk[after - 1], walk[after]
            share = (at - start) / max(end - start, 1)
            track.append(tuple(a + (b - a) * share for a, b in zip(one, other)))
        return track

    def rings(
        self, viewer: int, track: list, inside: list[bool]
    ) -> list[tuple[int, int, float] | None]:
        """For each cell the ring, the ring whose demands are sure to hold, and the metres; None: nothing is due."""
        stands, viewer_inside = self.tracks.get(viewer, []), self.in_world.get(
            viewer, []
        )
        distances = [
            math.dist(one, other) / 1e6 if one and other and here and there else None
            for one, other, here, there in zip(stands, track, viewer_inside, inside)
        ]
        rings: list[tuple[int, int, float] | None] = []
        ring = sure = 2
        for cell, distance in enumerate(distances):
            if distance is None:
                rings.append(None)
                ring = sure = 2
                continue
            about = [
                other
                for other in distances[max(cell - 2, 0) : cell + 3]
                if other is not None
            ]
            ring = ring_of(distance, ring)
            sure = ring_of(distance + max(about) - min(about) + 1e-6, sure)
            rings.append((ring, max(ring, sure), distance))
        return rings


def ring_of(distance: float, before: int) -> int:
    for ring in (0, 1):
        if distance <= NEAR_M[ring] or (before <= ring and distance <= KEPT_M[ring]):
            return ring
    return 2


class Verdict:
    def __init__(self) -> None:
        self.faults: dict[str, list[str]] = {name: [] for name in VERDICTS}
        self.notes: Counter = Counter()
        # By viewer and ring: seconds times people, and packets.
        self.due: dict[tuple[int, int], float] = defaultdict(float)
        self.came: Counter = Counter()
        self.longest: dict[int, tuple[float, str]] = {}


def judge_stream(
    recording: Recording,
    verdict: Verdict,
    viewer: int,
    name: str,
    stream: Stream,
    rings: list,
) -> None:
    """One thing to one viewer: no longer without it than its ring allows, and as often as it is due."""
    seconds, came = [0.0, 0.0, 0.0], [0, 0, 0]
    index = 0
    cells = len(rings)
    cell = 0
    while cell < cells:
        if rings[cell] is None:
            cell += 1
            continue
        first = cell
        while cell < cells and rings[cell] is not None:
            cell += 1
        start, end = recording.begin + first * CELL_US, recording.begin + cell * CELL_US
        # What came before the thing was due still tells when it was last seen, but owes nothing.
        index = bisect.bisect_left(stream.at, start)
        before, before_tick = start, None
        while True:
            more = index < len(stream.at) and stream.at[index] < end
            at = stream.at[index] if more else end
            tick = stream.tick[index] if more else None
            low, high = recording.cell(before), min(recording.cell(at), cells - 1)
            allowed = max(
                (ring[1] for ring in rings[low : high + 1] if ring is not None),
                default=2,
            )
            ticks = (
                tick - before_tick
                if tick is not None and before_tick is not None
                else 0
            )
            if at - before > GAP_US[allowed] or GAP_TICKS[allowed] < ticks < 2**40:
                ring = rings[min(low, cells - 1)]
                moment = (before - recording.begin) / 1e6
                verdict.faults["PRESENT"].append(
                    f"{viewer} was sent nothing of {name} for {(at - before) / 1000:.0f} ms and {ticks} ticks, from second "
                    f"{moment:.1f} on, {ring[2] if ring else 0:.2f} m away; {GAP_US[allowed] // 1000} ms are allowed"
                )
            if at - before > verdict.longest.get(allowed, (0.0, ""))[0]:
                verdict.longest[allowed] = (at - before, f"{viewer} of {name}")
            if not more:
                break
            now = rings[recording.cell(at)]
            if now is not None and now[0] == now[1] and tick != before_tick:
                came[now[0]] += 1
            before, before_tick = at, tick
            index += 1
        for ring in rings[first:cell]:
            if ring[0] == ring[1]:
                seconds[ring[0]] += CELL_US / 1e6
    for ring in range(3):
        due = seconds[ring] * A_SECOND[ring]
        if seconds[ring] < JUDGED_FROM_S:
            continue
        verdict.due[(viewer, ring)] += due
        verdict.came[(viewer, ring)] += min(came[ring], math.ceil(due) + 1)
        if came[ring] + 1 < PAIR_LEAST * due:
            verdict.faults["RATE"].append(
                f"{viewer} was sent {name} {came[ring] / seconds[ring]:.2f} times a second for {seconds[ring]:.0f} s in ring "
                f"{ring}, and {A_SECOND[ring]} are due"
            )


def judge(recording: Recording, truth: Truth, clock_file=None) -> Verdict:
    verdict = Verdict()
    live = {
        session: player
        for session, player in recording.player.items()
        if player in truth.in_world
    }
    streams = 0
    for session, viewer in live.items():
        spans = [
            at for at, of, _, what in recording.events if of == session and what == "up"
        ]
        gone = [
            at
            for at, _, player, what in recording.events
            if player == viewer and what == "line vanish"
        ]
        first = (
            max(spans[0] if spans else recording.end, truth.entered[viewer])
            + APPEARS_WITHIN_US
        )
        last = min((at for at in gone if at > first), default=recording.end)
        mine = [
            first <= recording.begin + cell * CELL_US < last
            for cell in range(truth.cells)
        ]
        for person in truth.in_world:
            rings = truth.rings(
                viewer,
                truth.tracks.get(person, [None] * truth.cells),
                truth.in_world[person],
            )
            rings = [ring if of_mine else None for ring, of_mine in zip(rings, mine)]
            if person not in truth.tracks or viewer not in truth.tracks:
                verdict.faults["PRESENT"].append(
                    f"{viewer} and {person}: one of them was never sent their own avatar"
                )
                continue
            stream = recording.avatars.get((session, person), Stream())
            judge_stream(recording, verdict, viewer, str(person), stream, rings)
            streams += 1
            if person != viewer:
                judge_parts(recording, verdict, session, person, stream, rings)
            if clock_file is not None:
                write_clock(clock_file, recording, viewer, person, stream, rings)
        for gid, track in truth.cube_tracks.items():
            rings = truth.rings(viewer, track, truth.inside([truth.holds[gid]]))
            rings = [ring if of_mine else None for ring, of_mine in zip(rings, mine)]
            judge_stream(
                recording,
                verdict,
                viewer,
                f"held cube {gid}",
                recording.cubes.get((session, gid), Stream()),
                rings,
            )
        beats = [
            first,
            *(at for at in recording.beats[session] if first < at < last),
            last,
        ]
        for before, after in zip(beats, beats[1:]):
            if after - before > HEARTBEAT_GAP_US:
                verdict.faults["PRESENT"].append(
                    f"{viewer} had no heartbeat for {(after - before) / 1e6:.1f} s"
                )
    verdict.notes["people and viewers judged, each with each"] = streams
    for (viewer, ring), due in sorted(verdict.due.items()):
        if verdict.came[(viewer, ring)] < VIEWER_LEAST * due:
            share = 100 * verdict.came[(viewer, ring)] / due
            verdict.faults["RATE"].append(
                f"{viewer} was sent {share:.1f} in 100 of what is due to them in ring {ring}"
            )
    judge_resting(recording, truth, verdict, live)
    judge_strangers(recording, truth, verdict)
    return verdict


def judge_parts(
    recording: Recording,
    verdict: Verdict,
    session: int,
    person: int,
    avatars: Stream,
    rings: list,
) -> None:
    viewer = recording.player[session]
    ticks: dict[int, set[int]] = {}
    for part in range(1, 5):
        stream = recording.parts.get((session, person, part))
        if stream is None:
            continue
        ticks[part] = set(stream.tick)
        for at in stream.at:
            ring = rings[min(recording.cell(at), len(rings) - 1)]
            verdict.notes["COST: parts from beyond 52 m"] += (
                ring is not None and ring[2] > KEPT_M[0] + 1.0
            )
    due = came = 0
    for at, tick in zip(avatars.at, avatars.tick):
        ring = rings[min(recording.cell(at), len(rings) - 1)]
        said = (
            recording.said.get((person, tick), 0)
            if ring is not None and ring[1] == 0
            else 0
        )
        for part in range(1, 5):
            if said & (1 << part):
                due += 1
                came += tick in ticks.get(part, ())
    if due >= JUDGED_FROM_S * A_SECOND[0] and came < PAIR_LEAST * due:
        verdict.faults["DETAIL"].append(
            f"{viewer} was sent {came} of {due} parts of {person} that go with the avatars that came, within 50 m"
        )


def judge_places(
    recording: Recording,
    verdict: Verdict,
    any_part_offset: bool,
    swap: tuple[int, int, int] | None,
) -> None:
    """Every avatar and part against the place that the person's own avatar of the same tick says."""
    for _, session, gid, place, _, kind, _, sub_index, tick, _ in recording.packets():
        if kind not in (AVATAR, PART):
            continue
        viewer = recording.player[session]
        if swap is not None and viewer == swap[0] and gid in swap[1:]:
            gid = (
                swap[2] if gid == swap[1] else swap[1]
            )  # the defect: each has the other's number
        own = recording.own.get(gid, {}).get(tick)
        if own is None:
            verdict.notes[
                "not held to a place: the person's own packet of that tick is missing"
            ] += 1
            continue
        verdict.notes["held to a place"] += 1
        if kind == AVATAR:
            if place != own:
                verdict.faults["PLACE"].append(
                    f"{viewer} was sent {gid} {metres(place, own):.3f} m from where they were"
                )
            continue
        offset = tuple(a - b for a, b in zip(place, own))
        right = offset == (
            sub_index * 100_000,
            sub_index * 400_000,
            0,
        )  # as people_recorder sends them
        if not right and not (
            any_part_offset and max(map(abs, offset)) <= PART_REACH_UM
        ):
            verdict.faults["PLACE"].append(
                f"{viewer} was sent part {sub_index} of {gid} at {offset} from their root"
            )


def judge_resting(
    recording: Recording, truth: Truth, verdict: Verdict, live: dict[int, int]
) -> None:
    """At the end everybody who is there must know every cube, at the place that the newest word of it says."""
    newest: dict[int, tuple[int, Place]] = {}
    for (_, gid), known in recording.cube_places.items():
        newest[gid] = max(newest.get(gid, known), known)
    for session, viewer in live.items():
        if not truth.in_world[viewer][max(truth.cells - 8, 0)] or session != max(
            of for of, player in live.items() if player == viewer
        ):
            continue
        for gid, (_, place) in newest.items():
            if gid in truth.holds and truth.holds[gid][1] == recording.end:
                continue  # in somebody's hand, and judged by its ring
            verdict.notes["resting cubes judged"] += 1
            known = recording.cube_places.get((session, gid))
            if known is None:
                verdict.faults["PRESENT"].append(
                    f"{viewer} was never sent cube {gid}, which rests"
                )
            elif math.dist(known[1], place) > REST_WITHIN_UM:
                verdict.faults["PLACE"].append(
                    f"{viewer} has cube {gid} {metres(known[1], place):.3f} m from where it rests"
                )


def judge_strangers(recording: Recording, truth: Truth, verdict: Verdict) -> None:
    kinds = (
        ("people", recording.avatars),
        ("parts", recording.parts),
        ("cubes", recording.cubes),
    )
    for session, viewer in recording.player.items():
        entered = truth.entered.get(viewer, recording.end + 1)
        verdict.notes["sessions that never said MOVE"] += viewer not in truth.entered
        for name, streams in kinds:
            early = sum(
                bisect.bisect_left(stream.at, entered)
                for key, stream in streams.items()
                if key[0] == session
            )
            if early:
                verdict.faults["STRANGERS"].append(
                    f"{viewer} was sent {early} packets of {name} before any MOVE of theirs"
                )


def write_clock(
    file, recording: Recording, viewer: int, person: int, stream: Stream, rings: list
) -> None:
    came = Counter(recording.cell(at) for at in stream.at)
    for cell, ring in enumerate(rings):
        if ring is not None:
            due = A_SECOND[ring[0]] * CELL_US / 1e6
            print(
                cell * CELL_US // 1000,
                viewer,
                person,
                f"{ring[2]:.3f}",
                ring[0],
                f"{due:g}",
                came[cell],
                sep="\t",
                file=file,
            )


# ---- defects planted in the recording: what a server that has them would have sent -----------------------


def plant(name: str, recording: Recording, truth: Truth) -> tuple[dict, str]:
    """The streams of people as the defect leaves them, and whom it struck."""
    # The pair with the most packets, so that a defect of one of them is a long one.
    pairs = {
        key: len(stream.at)
        for key, stream in recording.avatars.items()
        if recording.player[key[0]] != key[1]
    }
    session, other = max(pairs, key=lambda key: (pairs[key], key))
    viewer = recording.player[session]
    lowest_of_last = sorted(truth.in_world)[-max(len(truth.in_world) // 4, 1)]
    ticks = sorted(
        {tick for stream in recording.avatars.values() for tick in stream.tick}
    )
    third = {tick: index % 3 for index, tick in enumerate(ticks)}
    changed = {}
    for (session, person), stream in recording.avatars.items():
        of = recording.player[session]
        if name == "two_of_three_ticks":
            changed[(session, person)] = stream.kept(lambda at, tick: third[tick] == 0)
        elif name == "last_starved" and person >= lowest_of_last and person != of:
            changed[(session, person)] = stream.kept(lambda at, tick: tick % 4 == 0)
        elif name == "one_never" and (of, person) == (viewer, other):
            changed[(session, person)] = Stream()
        elif name == "one_in_fifty" and of == viewer:
            changed[(session, person)] = stream.kept(
                lambda at, tick: (tick + person) % 50 != 0
            )
        elif name == "one_in_twenty_five" and (of, person) == (viewer, other):
            changed[(session, person)] = stream.kept(lambda at, tick: tick % 25 != 0)
        elif (
            name in ("cut_at_52", "ring_never")
            and person != of
            and person in truth.tracks
            and of in truth.tracks
        ):
            rings = truth.rings(of, truth.tracks[person], truth.in_world[person])
            struck = (1, 2) if name == "cut_at_52" else (1,)
            changed[(session, person)] = stream.kept(
                lambda at, tick: (ring := rings[recording.cell(at)]) is None
                or ring[0] not in struck
            )
    gone = sum(
        len(recording.avatars[key].at) - len(stream.at)
        for key, stream in changed.items()
    )
    pair = f", {viewer} of {other}"
    whom = {
        "one_never": pair,
        "one_in_twenty_five": pair,
        "one_in_fifty": f", of {viewer}",
    }.get(name, "")
    return {**recording.avatars, **changed}, f"{gone} avatars fewer{whom}"


PLANTS = {
    "cut_at_52": "PRESENT",
    "ring_never": "PRESENT",
    "one_never": "PRESENT",
    "last_starved": "RATE",
    "two_of_three_ticks": "RATE",
    "one_in_fifty": "RATE",
    "one_in_twenty_five": "RATE",
    "swapped": "PLACE",
    "parts_left_out": "DETAIL",
    "stranger_served": "STRANGERS",
}


def controls(
    recording: Recording, truth: Truth, options: argparse.Namespace, clean: Verdict
) -> bool:
    """Judge again with each defect planted. True when each was caught by a fault that the clean recording has not."""
    all_caught = True
    for name, kind in PLANTS.items():
        avatars, parts, player = recording.avatars, recording.parts, recording.player
        if name == "swapped":
            people = sorted(truth.tracks)
            after = Verdict()
            judge_places(
                recording,
                after,
                options.any_part_offset,
                (people[0], people[1], people[2]),
            )
            what = f"{people[0]} is sent {people[1]} and {people[2]} each under the other's number"
        else:
            if name == "parts_left_out":
                gone = {key for key in parts if key[2] == 1}
                recording.parts = {
                    key: stream for key, stream in parts.items() if key not in gone
                }
                what = f"{len(gone)} heads never sent"
            elif name == "stranger_served":
                strange = max(player) + 1
                recording.player = {**player, strange: 9999}
                recording.avatars = {
                    **avatars,
                    (strange, 1): next(iter(avatars.values())),
                }
                what = "a session that never said MOVE is sent one person"
            else:
                recording.avatars, what = plant(name, recording, truth)
            after = judge(recording, truth)
            recording.avatars, recording.parts, recording.player = (
                avatars,
                parts,
                player,
            )
        fresh = sorted(set(after.faults[kind]) - set(clean.faults[kind]))
        caught = len(after.faults[kind]) > len(clean.faults[kind])
        print(
            f"control {name} ({what}): {'caught' if caught else 'NOT CAUGHT'} by {kind}, {len(fresh)} new faults"
        )
        if fresh:
            print("   ", fresh[0])
        all_caught = all_caught and caught
    return all_caught


# ---- is it the build under test, and could it keep up ----------------------------------------------------


def why_no_result(options: argparse.Namespace) -> str | None:
    """Why the recording says nothing of the program under test, or None when it does."""
    try:
        first, last = (
            json.loads(path.read_text())
            for path in (options.server_before, options.server_after)
        )
        wanted = hashlib.sha256(options.program.read_bytes()).hexdigest()
    except (OSError, ValueError) as error:
        return f"it is not known which server answered: {error}"
    for moment, server in (("before the walks", first), ("after the walks", last)):
        if server["program"] is None:
            return f"nothing answers on port {server['port']} {moment}"
        if server["program"] != wanted:
            return f"{moment} the server is {server['program'][:12]}, and the build under test is {wanted[:12]}"
        for setting in options.setting:
            name, value = setting.split("=", 1)
            if server["settings"].get(name) != value:
                return f"{moment} the server has {name}={server['settings'].get(name)}, and {setting} is to be tested"
    if (first["process"], first["started"]) != (last["process"], last["started"]):
        return "the server was started again during the walks"
    print(
        f"the server on port {first['port']} is {wanted[:12]}, the same process before and after, with {options.setting}"
    )
    if "ran_ns" in first:
        ran, waited = (
            (last[field] - first[field]) / 1e9 for field in ("ran_ns", "waited_ns")
        )
        print(f"    it ran for {ran:.1f} s and waited {waited:.1f} s for a processor")
    if "drops" in first:
        meanwhile = {
            name: last["udp"][name] - first["udp"][name] for name in first["udp"]
        }
        print(
            f"    the kernel dropped {last['drops'] - first['drops']} packets at its socket; the whole machine: {meanwhile}"
        )
    return None


def share_of_steps_lost(recording: Recording, log: Path) -> float:
    """Print what the host and the recorder say of themselves; the share of the steps of people that were given up."""
    lines = re.findall(
        r"netphysd: people .* steps=(\d+) lost=(\d+) in",
        log.read_text(errors="replace"),
    )
    made, lost = sum(int(line[0]) for line in lines), sum(
        int(line[1]) for line in lines
    )
    print(f"    it says that it made {made} steps of people and gave up {lost}")
    stalls = [
        int(what.split()[1]) / 1000
        for _, _, _, what in recording.events
        if what.startswith("stall ")
    ]
    print(
        f"the recorder lost no packet; it stood still {len(stalls)} times, {max(stalls, default=0):.0f} ms at most"
    )
    for _, _, _, what in recording.events:
        if what.startswith("schedule "):
            ran, waited = (int(field) / 1e9 for field in what.split()[1:3])
            print(
                f"    it ran for {ran:.1f} s and waited {waited:.1f} s for a processor"
            )
    return lost / (made + lost) if made else 0.0


def main() -> int:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("recording", help="the PREFIX that people_recorder was given")
    parser.add_argument(
        "--server-before",
        type=Path,
        required=True,
        help="what running_server.py said before",
    )
    parser.add_argument("--server-after", type=Path, required=True, help="and after")
    parser.add_argument(
        "--server-log",
        type=Path,
        required=True,
        help="what the server printed: its steps made and lost",
    )
    parser.add_argument(
        "--program", type=Path, required=True, help="the server under test"
    )
    parser.add_argument(
        "--setting",
        action="append",
        default=[],
        help="NAME=VALUE that it must be running with",
    )
    parser.add_argument(
        "--expect",
        choices=["pass", *VERDICTS],
        default="pass",
        help="a planted server: what must fail",
    )
    parser.add_argument(
        "--ring",
        type=int,
        action="append",
        default=[],
        help="a ring that the walks must have been in",
    )
    parser.add_argument(
        "--any-part-offset",
        action="store_true",
        help="the parts are real poses: hold them to their reach alone",
    )
    parser.add_argument(
        "--clock",
        action="store_true",
        help="write RECORDING.clock.tsv: what was due and came, by time",
    )
    parser.add_argument(
        "--controls", action="store_true", help="judge again with each defect planted"
    )
    options = parser.parse_args()
    reason = why_no_result(options)
    if reason is not None:
        print(f"NO RESULT: {reason}")
        return 3
    recording = Recording(options.recording)
    dropped = [
        what for _, _, _, what in recording.events if what.startswith("overflow")
    ]
    if dropped or recording.events[-1][3] != "finished":
        ended = recording.events[-1][3]
        print(
            f"NO RESULT: the recorder lost packets {len(dropped)} times, and it ended with {ended!r}"
        )
        return 3
    still = [
        what
        for _, _, _, what in recording.events
        if what.startswith("stall ") and int(what.split()[1]) > STILL_US
    ]
    if len(still) > STILL_MOST:
        print(
            f"NO RESULT: the recorder stood still for more than {STILL_US // 1000} ms {len(still)} times"
        )
        return 3
    kept_up = share_of_steps_lost(recording, options.server_log) <= STEPS_LOST_MOST
    truth = Truth(recording)
    if options.clock:
        with open(options.recording + ".clock.tsv", "w") as file:
            print(
                "ms",
                "viewer",
                "person",
                "metres",
                "ring",
                "due",
                "came",
                sep="\t",
                file=file,
            )
            verdict = judge(recording, truth, file)
    else:
        verdict = judge(recording, truth)
    judge_places(recording, verdict, options.any_part_offset, None)
    print(
        f"{recording.count} packets to {len(recording.player)} sessions in {(recording.end - recording.begin) / 1e6:.0f} s"
    )
    for name, count in sorted(verdict.notes.items()):
        print(f"    {count:>9} {name}")
    failed = False
    for ring in range(3):
        due = sum(value for key, value in verdict.due.items() if key[1] == ring)
        came = sum(value for key, value in verdict.came.items() if key[1] == ring)
        if due:
            longest, who = verdict.longest.get(ring, (0.0, "nobody"))
            print(
                f"ring {ring}: {A_SECOND[ring] * came / due:.2f} of {A_SECOND[ring]} a second came; the longest time with "
                f"nothing is {longest / 1000:.0f} ms, {who}"
            )
        elif ring in options.ring:
            print(
                f"PROBLEM: nobody was in ring {ring} for {JUDGED_FROM_S:g} s, so nothing is said of it"
            )
            failed = True
    for name in VERDICTS:
        faults = verdict.faults[name]
        starved = not kept_up and name in ("PRESENT", "RATE") and faults
        print(f"{name}: {'NO RESULT, the host gave up too many steps;' if starved else 'FAIL,' if faults else 'PASS'}"
              f"{f' {len(faults)} faults' if faults else ''}")  # fmt: skip
        for fault in faults[:SHOWN]:
            print("   ", fault)
        failed = failed or bool(faults)
    if options.controls and not controls(recording, truth, options, verdict):
        failed = True
        print(
            "PROBLEM: a control was not caught, so this judge can't see that defect in this recording"
        )
    if options.expect != "pass":
        caught = bool(verdict.faults[options.expect])
        print(
            f"the planted server is {'caught' if caught else 'NOT caught'} by {options.expect}"
        )
        return 0 if caught else 1
    print(f"VIS: {'FAIL' if failed else 'PASS'}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())

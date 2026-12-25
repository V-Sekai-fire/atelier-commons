#!/usr/bin/env python3
"""Judge whether everybody was shown to everybody, from a recording of people_recorder and by a rule of its own.

The rule is the operator's: everything is shown, however far. People are sent as intents: an avatar says where a person was
at a tick and how they go on, and nothing more comes until they go otherwise, except a keyframe once a second. So packets
in a second measure nothing. What a viewer's client would draw does: at each tick of the people it steps the newest avatar
that it has, by the step of moving.md in a port of this file's own, and that is held to where the person truly was.

TOLD      a person's own avatars, one a tick, go into one another
EXACT     the drawn place is the true one, but for the ticks after a change that LATE_TICKS allows, in 98 of 100 ticks
          for each pair and 99 for each viewer, and it is never older than OLDEST_TICKS. And of the changes that a viewer
          is due, 98 in 100 were known in that time: whoever turns seldom has few ticks to be wrong in
PRESENT   nobody who stands in the world is missing for a viewer who does, for more than OLDEST_TICKS
GONE      who has left is not drawn GONE_WITHIN_US later. Bit 15 of `parts` says so; without the word a client waits
          SILENT_TICKS
PLACE     every packet of a person is of their true place at its tick, each part is about its root, and each cube is where
          it rests
DETAIL    the parts of the PARTS_OF_NEAREST people within 50 m, drawn like the people, to PART_OFF_UM
CLOCK     the ticks of the people came at 32 a second: all of the above is counted in them, so a slow one would hide much
STRANGERS nothing for a session that has not said MOVE
For information: what a second brought in each ring, the kilobits a second of each viewer, and parts from beyond 52 m.

The truth is a person's own avatars, which their session is sent at every tick, and where one is missing what another was
sent. A tick is over when the first packet of it, or of a later one, has come to anybody.

A result is about one build. running_server.py says who answers on the port before the walks and after them. When that
is nobody, another program or other settings than were asked for, or when it was started again meanwhile, the answer is
NO RESULT, with exit status 3. So it is when the recorder itself lost packets or stood still too often. When the host gave
up more than STEPS_LOST_MOST of its steps, it had no processor time: a failure of anything but PLACE and STRANGERS is then
told and is NO RESULT.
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
LATE_TICKS = (3, 4, 16)
OLDEST_TICKS = 38  # 1.2 s
GONE_WITHIN_US = 1_500_000
SILENT_TICKS = 100  # a client takes away whom it has not heard of for so long
LEFT_THE_WORLD = 1 << 15  # in `parts`
PARTS_OF_NEAREST, PART_OFF_UM = 32, 3_000
CHANGES_LEAST = 50  # a viewer who was due fewer has too few for a share
# Of the ticks due. A single pair with exactly 98 in 100 passes.
PAIR_LEAST, VIEWER_LEAST = 0.98, 0.99
JUDGED_FROM_TICKS = 160  # a pair that was there for less has too few ticks for a share
APPEARS_WITHIN_US = 500_000
HEARTBEAT_GAP_US = 1_500_000  # then a client takes the island for gone
CUBE_GAP_US = (150_000, 250_000, 500_000)
STEPS_LOST_MOST = 0.01
STILL_US, STILL_MOST = (
    40_000,
    5,
)  # the recorder may stand still for longer than this so many times
CLOCK_LEAST, CLOCK_GAP_US = 31.4, 150_000
STEP_US = 31_250
BLOCK_TICKS = 8  # the distances are taken this often
LEAVES_AFTER_US = 10_000_000  # moving.md: with no MOVE
PART_REACH_UM = 3_000_000  # on each axis (entity_packet.md)
REST_WITHIN_UM = 10_000
CODE_FULL, FULL_STEP_UM = 32767, 1_000_000
AVATAR, PART, PROP, COMMAND = 1, 2, 4, 128
RECORD = struct.Struct("<QI100s")
# gid, place, velocity codes, hlc, class_owner, sub_index, tick, zone, parts
FIELDS = struct.Struct("<I3q3h6xQII12xQIH")
VERDICTS = ("TOLD", "EXACT", "PRESENT", "GONE", "PLACE", "DETAIL", "CLOCK", "STRANGERS")
WITHOUT_PROCESSOR = ("PLACE", "STRANGERS")  # what counts though the host was starved
SHOWN = 8

Place = tuple[int, int, int]
Line = tuple[
    Place, Place
]  # the step of each tick, and the place at tick 0: the same line is the same way


def step_of(code: int) -> int:
    """Micrometres in a step at a velocity code: code * 1,000,000 / 32767, half away from zero."""
    way = (2 * abs(code) * FULL_STEP_UM + CODE_FULL) // (2 * CODE_FULL)
    return -way if code < 0 else way


def line_of(place: Place, codes: Place, tick: int) -> Line:
    steps = tuple(map(step_of, codes))
    return steps, tuple(at - step * tick for at, step in zip(place, steps))


def place_at(line: Line, tick: int) -> Place:
    return tuple(start + step * tick for step, start in zip(*line))


def metres(one: Place, other: Place) -> float:
    return math.dist(one, other) / 1e6


def ring_of(distance: float, before: int) -> int:
    for ring in (0, 1):
        if distance <= NEAR_M[ring] or (before <= ring and distance <= KEPT_M[ring]):
            return ring
    return 2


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
        self.avatars: dict[tuple[int, int, int], Stream] = defaultdict(
            Stream
        )  # by session, island and person
        self.parts: dict[tuple[int, int, int, int], Stream] = defaultdict(
            Stream
        )  # and part
        self.cubes: dict[tuple[int, int], Stream] = defaultdict(
            Stream
        )  # by session and cube
        self.cube_places: dict[tuple[int, int], Place] = {}  # by cube and stamp
        self.beats: dict[int, list[int]] = defaultdict(list)
        self.states: dict[tuple[int, int], dict[int, tuple[Line, int]]] = defaultdict(
            dict
        )  # by island and person: by tick
        self.own: set[tuple[int, int, int]] = (
            set()
        )  # the states that the person themself was sent: island, person, tick
        self.moments: dict[int, tuple[int, array]] = (
            {}
        )  # by island: its first tick, and when each was over
        self.packets_of: Counter = Counter()  # by session
        for (
            at,
            session,
            gid,
            place,
            codes,
            stamp,
            kind,
            _,
            sub_index,
            tick,
            zone,
            parts,
        ) in self.packets():
            self.packets_of[session] += 1
            if kind == AVATAR and parts & LEFT_THE_WORLD:
                self.avatars[(session, zone, gid)].add(
                    at, -tick
                )  # the word that they are gone
            elif kind == AVATAR:
                self.avatars[(session, zone, gid)].add(at, tick)
                own = gid == self.player[session]
                states, state = self.states[(zone, gid)], (
                    line_of(place, codes, tick),
                    parts,
                )
                states.setdefault(tick, state)
                if own:
                    states[tick] = state
                    self.own.add((zone, gid, tick))
            elif kind == PART:
                self.parts[(session, zone, gid, sub_index)].add(at, tick)
            elif kind == PROP:
                self.cubes[(session, gid)].add(at, stamp)
                self.cube_places[(gid, stamp)] = place
            elif kind == COMMAND:
                self.beats[session].append(at)
            if kind in (AVATAR, PART):
                first, moments = self.moments.setdefault(zone, (tick, array("q")))
                while first + len(moments) <= tick:
                    moments.append(at)

    def packets(self) -> Iterator[tuple]:
        with self.path.open("rb") as file:
            while chunk := file.read(RECORD.size * 65536):
                for at, session, packet in RECORD.iter_unpack(
                    chunk[: len(chunk) // RECORD.size * RECORD.size]
                ):
                    gid, x, y, z, a, b, c, stamp, class_owner, *rest = (
                        FIELDS.unpack_from(packet)
                    )
                    kind, owner = class_owner >> 24, class_owner & 0xFFFFFF
                    yield at, session, gid, (x, y, z), (
                        a,
                        b,
                        c,
                    ), stamp, kind, owner, *rest

    def tick_at(self, zone: int, at: int) -> int:
        """The first tick that was over at a moment or later: what came by then is drawn from this tick on."""
        first, moments = self.moments[zone]
        return first + bisect.bisect_left(moments, at)


class Way:
    """How one person went in one island: pieces of one line each, by the avatars that anybody was sent."""

    def __init__(self, states: dict[int, tuple[Line, int]]):
        self.first: list[int] = []
        self.last: list[int] = []
        self.line: list[Line] = []
        self.untold: list[tuple[int, int, float]] = (
            []
        )  # from, to, and how far the avatars are apart
        self.unknown: list[tuple[int, int]] = (
            []
        )  # no truth from the first to before the second
        self.tick = sorted(states)
        self.said = [states[tick][1] for tick in self.tick]
        before = None
        for tick in self.tick:
            line = states[tick][0]
            if self.line and line == self.line[-1]:
                self.last[-1] = tick
            else:
                first = tick
                if self.line:
                    # A tick's code is of the step that reached it, so both ways lead through the tick of the turn.
                    turned = next(
                        (
                            at
                            for at in range(before, tick)
                            if place_at(self.line[-1], at) == place_at(line, at)
                        ),
                        None,
                    )
                    if turned is None:
                        self.untold.append(
                            (
                                before,
                                tick,
                                metres(
                                    place_at(self.line[-1], tick), place_at(line, tick)
                                ),
                            )
                        )
                        self.unknown.append((before + 1, tick))
                    else:
                        self.last[-1], first = turned, turned + 1
                self.first.append(first)
                self.last.append(tick)
                self.line.append(line)
            before = tick

    def piece(self, tick: int) -> int:
        return bisect.bisect_right(self.first, tick) - 1

    def place(self, tick: int) -> Place:
        return place_at(self.line[max(self.piece(tick), 0)], tick)

    def parts(self, tick: int) -> int:
        return self.said[max(bisect.bisect_right(self.tick, tick) - 1, 0)]


class Truth:
    """Where everybody was, and when they were in the world, by their avatars and their own script."""

    def __init__(self, recording: Recording):
        self.recording = recording
        self.ways = {key: Way(states) for key, states in recording.states.items()}
        self.entered: dict[int, int] = {}
        self.here: dict[int, list[list[int]]] = defaultdict(list)  # by player: from, to
        self.left: dict[int, list[list[int]]] = defaultdict(list)  # by player: from, to
        self.holds: dict[int, list[int]] = {}  # by cube: player, from, to
        wanted: dict[int, int] = {}
        end = recording.end
        for at, _, player, what in recording.events:
            words = what.split()
            if what == "line enter":
                self.entered.setdefault(player, at)
                self.here[player].append([at + APPEARS_WITHIN_US, end])
                if self.left[player]:
                    self.left[player][-1][1] = at
            elif (
                words[:2] == ["line", "mute"]
                and float(words[2]) * 1e6 > LEAVES_AFTER_US
            ):
                back = at + int(float(words[2]) * 1e6)
                self.here[player][-1][1] = at + LEAVES_AFTER_US - APPEARS_WITHIN_US
                self.here[player].append([back + APPEARS_WITHIN_US, end])
                self.left[player].append([at + LEAVES_AFTER_US, back])
            elif what == "line vanish":
                self.here[player][-1][1] = at
                self.left[player].append([at + LEAVES_AFTER_US, end])
            elif words[:2] == ["line", "grab"]:
                wanted[player] = int(words[2])
            elif what == "grab_answer 0":
                self.holds[wanted[player]] = [player, at + APPEARS_WITHIN_US, end]
            elif what == "line release":
                for hold in self.holds.values():
                    if hold[0] == player:
                        hold[2] = at
        self.sessions: dict[int, tuple[int, int]] = (
            {}
        )  # of those who said MOVE: from, to
        for session, player in recording.player.items():
            ups = [
                at
                for at, of, _, what in recording.events
                if of == session and what == "up"
            ]
            if player not in self.entered or not ups:
                continue
            gone = [
                at
                for at, _, of, what in recording.events
                if of == player and what == "line vanish" and at > ups[0]
            ]
            self.sessions[session] = (ups[0], min(gone, default=end))
        self.cache: dict[tuple[int, int, int], list[tuple[int, float]]] = {}
        self.nearest: dict[tuple[int, int, int], set[int]] = {}

    def due(self, session: int, person: int, zone: int) -> list[tuple[int, int]]:
        """The ticks at which a session's viewer and a person both stand in an island: from, and to before."""
        recording = self.recording
        viewer = recording.player[session]
        since, until = self.sessions[session]
        spans = []
        for start, end in self.here[viewer]:
            for other_start, other_end in self.here[person]:
                low = recording.tick_at(zone, max(since, start, other_start))
                high = recording.tick_at(
                    zone, min(until, end, other_end, recording.end - APPEARS_WITHIN_US)
                )
                if low < high:
                    spans.append((low, high))
        return spans

    def rings(self, zone: int, viewer: int, person: int) -> list[tuple[int, float]]:
        """For each block of ticks the ring whose demands are sure to hold, and the metres."""
        key = (zone, min(viewer, person), max(viewer, person))
        if key not in self.cache:
            first, moments = self.recording.moments[zone]
            one, other = self.ways[(zone, viewer)], self.ways[(zone, person)]
            rings, ring, before = [], 2, None
            for tick in range(first, first + len(moments) + BLOCK_TICKS, BLOCK_TICKS):
                distance = metres(one.place(tick), other.place(tick))
                ring = ring_of(
                    distance + abs(distance - (distance if before is None else before)),
                    ring,
                )
                rings.append((ring, distance))
                before = distance
            self.cache[key] = rings
        return self.cache[key]

    def ring(self, zone: int, viewer: int, person: int, tick: int) -> tuple[int, float]:
        rings = self.rings(zone, viewer, person)
        return rings[
            min(
                max(tick - self.recording.moments[zone][0], 0) // BLOCK_TICKS,
                len(rings) - 1,
            )
        ]

    def is_among_nearest(self, zone: int, viewer: int, person: int, tick: int) -> bool:
        block = tick // 32
        key = (zone, viewer, block)
        if key not in self.nearest:
            at = block * 32 + 16
            others = [of for island, of in self.ways if island == zone and of != viewer]
            others.sort(key=lambda of: self.ring(zone, viewer, of, at)[1])
            self.nearest[key] = set(others[:PARTS_OF_NEAREST])
        return person in self.nearest[key]


class Verdict:
    def __init__(self) -> None:
        self.faults: dict[str, list[str]] = {name: [] for name in VERDICTS}
        self.notes: Counter = Counter()
        self.due: Counter = Counter()  # ticks, by viewer
        self.wrong: Counter = Counter()
        self.ring_ticks: Counter = Counter()  # by ring, for information
        self.ring_packets: Counter = Counter()
        self.oldest = [0, 0, 0]
        self.changes: Counter = Counter()  # by viewer: those that they were due
        self.changes_late: Counter = Counter()


def judge_pair(
    truth: Truth, verdict: Verdict, session: int, zone: int, person: int, clock_file
) -> None:
    """What one viewer's client draws of one person, against where they were."""
    recording = truth.recording
    viewer = recording.player[session]
    way = truth.ways[(zone, person)]
    stream = recording.avatars.get((session, zone, person), Stream())
    came = [
        (recording.tick_at(zone, at), tick) for at, tick in zip(stream.at, stream.tick)
    ]
    for low, high in truth.due(session, person, zone):
        judge_changes(truth, verdict, viewer, zone, person, came, low, high)
        due, wrong, name = high - low, 0, f"{viewer} of {person}"
        known: int | None = None  # the newest tick of which an avatar came
        heard = low
        index = 0
        tick = low
        told = False
        nobody_since = low

        def missing(since: int, start: int, end: int) -> int:
            nonlocal told
            late = max(start, since + OLDEST_TICKS + 1)
            if late < end and not told:
                far = truth.ring(zone, viewer, person, start)[1]
                verdict.faults["PRESENT"].append(
                    f"{viewer} had nobody at the place of {person} for {(end - since) / 32:.1f} s, from tick {since} on, "
                    f"{far:.2f} m away"
                )
                told = True
            return max(end - late, 0)

        while tick < high:
            while index < len(came) and came[index][0] <= tick:
                of_tick = came[index][1]
                if of_tick >= 0:
                    known = of_tick if known is None else max(known, of_tick)
                    told = False
                elif known is None or -of_tick >= known:  # they are said to be gone
                    known, nobody_since = None, max(came[index][0], low)
                heard = came[index][0]
                index += 1
            until = min(came[index][0] if index < len(came) else high, high)
            if known is None:
                wrong += missing(nobody_since, tick, until)
                tick = until
                continue
            silent = heard + SILENT_TICKS
            if (
                tick >= silent
            ):  # the client has taken them away: they are missing from here on, and were not to be
                told = False
                wrong += missing(silent - OLDEST_TICKS - 1, tick, until)
                tick = until
                continue
            until = min(until, silent)
            drawn = way.piece(known)
            piece = way.piece(tick)
            until = min(
                until, way.first[piece + 1] if piece + 1 < len(way.first) else until
            )
            if piece > drawn and way.line[piece] != way.line[drawn]:
                end = way.last[drawn]
                ring, far = truth.ring(zone, viewer, person, tick)
                wrong += max(until - max(tick, end + LATE_TICKS[ring] + 1), 0)
                age = until - 1 - end
                verdict.oldest[ring] = max(verdict.oldest[ring], age)
                if age > OLDEST_TICKS and tick - 1 - end <= OLDEST_TICKS:
                    off = metres(
                        place_at(way.line[drawn], until - 1), way.place(until - 1)
                    )
                    verdict.faults["EXACT"].append(
                        f"{viewer} had {person} wrong for more than 1.2 s at tick {until - 1}, by {off:.3f} m, {far:.2f} m away"
                    )
            tick = until
        for start, end in way.unknown:
            verdict.notes["ticks not judged, since nobody was told of a change"] += max(
                min(end, high) - max(start, low), 0
            )
        verdict.due[viewer] += due
        verdict.wrong[viewer] += wrong
        verdict.notes["ticks of a viewer and a person judged"] += due
        if due >= JUDGED_FROM_TICKS and due - wrong < PAIR_LEAST * due:
            verdict.faults["EXACT"].append(
                f"{name}: right in {100 * (due - wrong) / due:.1f} of 100 ticks of {due}"
            )
        packets = Counter(
            (tick - recording.moments[zone][0]) // BLOCK_TICKS
            for at_tick, tick in came
            if low <= at_tick < high
        )
        for block_tick in range(low, high, BLOCK_TICKS):
            ring, far = truth.ring(zone, viewer, person, block_tick)
            brought = packets[(block_tick - recording.moments[zone][0]) // BLOCK_TICKS]
            if person != viewer:  # their own comes at every tick
                verdict.ring_ticks[ring] += BLOCK_TICKS
                verdict.ring_packets[ring] += brought
            if clock_file is not None:
                print(
                    block_tick,
                    viewer,
                    person,
                    f"{far:.3f}",
                    ring,
                    brought,
                    sep="\t",
                    file=clock_file,
                )
        if person != viewer:
            judge_parts(truth, verdict, session, zone, person, low, high)


def judge_changes(
    truth: Truth,
    verdict: Verdict,
    viewer: int,
    zone: int,
    person: int,
    came: list,
    low: int,
    high: int,
) -> None:
    """Of the changes of a person's way, how many a viewer knew in time."""
    way = truth.ways[(zone, person)]
    index, known = 0, -1
    for piece in range(1, len(way.first)):
        first = way.first[piece]
        late = first + LATE_TICKS[truth.ring(zone, viewer, person, first)[0]]
        if (
            not low < first
            or late >= high
            or way.last[piece] < late
            or way.line[piece] == way.line[piece - 1]
        ):
            continue  # what is over before it is due is no loss
        while index < len(came) and came[index][0] <= late:
            known = max(known, came[index][1])
            index += 1
        verdict.changes[viewer] += 1
        verdict.changes_late[viewer] += known < first


def judge_parts(
    truth: Truth,
    verdict: Verdict,
    session: int,
    zone: int,
    person: int,
    low: int,
    high: int,
) -> None:
    """The parts, drawn as the people are. The recorder holds each at one offset, so it goes the way of its root."""
    recording = truth.recording
    viewer = recording.player[session]
    way = truth.ways[(zone, person)]
    for part in range(1, 5):
        stream = recording.parts.get((session, zone, person, part), Stream())
        came = [
            (recording.tick_at(zone, at), tick)
            for at, tick in zip(stream.at, stream.tick)
        ]
        index, known, heard = 0, None, low
        due = wrong = run = missing = 0
        for block in range(low, high - BLOCK_TICKS + 1, BLOCK_TICKS):
            near = truth.ring(zone, viewer, person, block)[
                0
            ] == 0 and truth.is_among_nearest(zone, viewer, person, block)
            tracked = (
                way.parts(block) & way.parts(block + BLOCK_TICKS - 1) & (1 << part)
            )
            for tick in range(block, block + BLOCK_TICKS):
                while index < len(came) and came[index][0] <= tick:
                    known = (
                        came[index][1] if known is None else max(known, came[index][1])
                    )
                    heard = came[index][0]
                    index += 1
                if not near or not tracked:
                    run = missing = 0
                    continue
                due += 1
                if known is None or tick >= heard + SILENT_TICKS:
                    missing += 1
                    wrong += missing > OLDEST_TICKS
                    continue
                missing = 0
                drawn, piece = way.line[way.piece(known)], way.line[way.piece(tick)]
                off = (
                    drawn != piece
                    and math.dist(place_at(drawn, tick), place_at(piece, tick))
                    > PART_OFF_UM
                )
                run = run + 1 if off else 0
                wrong += run > LATE_TICKS[0]
        if due >= JUDGED_FROM_TICKS and due - wrong < PAIR_LEAST * due:
            verdict.faults["DETAIL"].append(
                f"{viewer} had part {part} of {person} right at {due - wrong} of the {due} ticks when they were due"
            )
        verdict.notes["ticks of a part judged"] += due
        for tick in stream.tick:
            beyond = (
                low <= tick < high
                and truth.ring(zone, viewer, person, tick)[1] > KEPT_M[0] + 1.5
            )
            verdict.notes["COST: parts from beyond 52 m"] += beyond


def judge_gone(truth: Truth, verdict: Verdict) -> None:
    """Nobody is drawn who has left: a client is told, or has not heard of them for SILENT_TICKS."""
    recording = truth.recording
    for person, spans in truth.left.items():
        for left, back in spans:
            for (session, zone, of), stream in recording.avatars.items():
                if (
                    of != person
                    or session not in truth.sessions
                    or recording.player[session] == person
                ):
                    continue
                since, until = truth.sessions[session]
                index = bisect.bisect_left(stream.at, back) - 1
                if index < 0 or not since < left + GONE_WITHIN_US < min(
                    until, back, recording.end
                ):
                    continue
                verdict.notes["people who left, by each who saw them"] += 1
                while (
                    index > 0 and stream.tick[index] < 0 and stream.tick[index - 1] < 0
                ):
                    index -= 1  # the first of the words
                drawn_until = stream.at[index] + (
                    SILENT_TICKS * STEP_US if stream.tick[index] >= 0 else 0
                )
                if drawn_until > left + GONE_WITHIN_US + 2 * STEP_US:
                    verdict.faults["GONE"].append(
                        f"{recording.player[session]} still drew {person} {(min(drawn_until, back) - left) / 1e6:.1f} s after they left"
                    )


def judge_cubes(truth: Truth, verdict: Verdict) -> None:
    """A held cube: what a viewer has of it is what its newest word said a ring's time ago, or within a centimetre."""
    recording = truth.recording
    pooled: dict[int, list[tuple[int, int]]] = defaultdict(
        list
    )  # by cube: when a newer stamp came to anybody first
    seen: dict[tuple[int, int], int] = {}
    for (_, gid), stream in recording.cubes.items():
        for at, stamp in zip(stream.at, stream.tick):
            seen[(gid, stamp)] = min(seen.get((gid, stamp), at), at)
    for (gid, stamp), at in seen.items():
        pooled[gid].append((at, stamp))
    newest = {gid: max(stamp for _, stamp in stamps) for gid, stamps in pooled.items()}
    for stamps in pooled.values():
        stamps.sort()
    for session, (since, until) in truth.sessions.items():
        viewer = recording.player[session]
        for gid, stamps in pooled.items():
            stream = recording.cubes.get((session, gid), Stream())
            hold = truth.holds.get(gid)
            due = right = 0
            if hold is not None:
                zone = next(
                    (zone for zone, person in truth.ways if person == hold[0]), None
                )
                spans = [
                    (max(a, since, hold[1]), min(b, until, hold[2]))
                    for a, b in truth.here[viewer]
                ]
                for start, end in spans:
                    for at in range(start + 1_000_000, end - 500_000, 125_000):
                        ring = truth.ring(
                            zone, viewer, hold[0], recording.tick_at(zone, at)
                        )[0]
                        index = bisect.bisect_right(stream.at, at) - 1
                        then = (
                            bisect.bisect_right(stamps, (at - CUBE_GAP_US[ring], 2**63))
                            - 1
                        )
                        if then < 0:
                            continue
                        due += 1
                        if index >= 0:
                            stamp, wanted = stream.tick[index], stamps[then][1]
                            places = recording.cube_places
                            same = (
                                math.dist(places[(gid, stamp)], places[(gid, wanted)])
                                <= REST_WITHIN_UM
                            )
                            right += stamp >= wanted or same
            verdict.notes["moments of a viewer and a held cube judged"] += due
            if due >= 40 and right < PAIR_LEAST * due:
                verdict.faults["EXACT"].append(
                    f"{viewer} had held cube {gid} late or not at all at {due - right} of {due} moments"
                )
            at_the_end = (
                truth.here[viewer][-1][0] < recording.end - 2_000_000
                and until == recording.end
            )
            if at_the_end and (hold is None or hold[2] < recording.end):
                verdict.notes["resting cubes judged"] += 1
                if not len(stream.at):
                    verdict.faults["PRESENT"].append(
                        f"{viewer} was never sent cube {gid}, which rests"
                    )
                    continue
                here, there = (
                    recording.cube_places[(gid, max(stream.tick))],
                    recording.cube_places[(gid, newest[gid])],
                )
                if math.dist(here, there) > REST_WITHIN_UM:
                    verdict.faults["PLACE"].append(
                        f"{viewer} has cube {gid} {metres(here, there):.3f} m from where it rests"
                    )


def judge_strangers(truth: Truth, verdict: Verdict) -> None:
    recording = truth.recording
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


def judge_clock(truth: Truth, verdict: Verdict) -> None:
    recording = truth.recording
    for zone, (first, moments) in recording.moments.items():
        seconds = (moments[-1] - moments[0]) / 1e6
        rate = (len(moments) - 1) / seconds if seconds else 0.0
        gap, after = max(
            ((b - a, index) for index, (a, b) in enumerate(zip(moments, moments[1:]))),
            default=(0, 0),
        )
        verdict.notes[
            f"ticks of the people of island {zone}, {rate:.2f} a second, {gap // 1000} ms apart at most"
        ] = len(moments)
        if rate < CLOCK_LEAST:
            verdict.faults["CLOCK"].append(
                f"island {zone} made {rate:.2f} ticks of its people a second, and 32 are due"
            )
        if gap > CLOCK_GAP_US:
            verdict.faults["CLOCK"].append(
                f"nobody in island {zone} was sent anything for {gap // 1000} ms after tick {first + after}"
            )
    for session, (since, until) in truth.sessions.items():
        beats = [
            since,
            *(at for at in recording.beats[session] if since < at < until),
            until,
        ]
        for before, after in zip(beats, beats[1:]):
            if after - before > HEARTBEAT_GAP_US:
                verdict.faults["CLOCK"].append(
                    f"{recording.player[session]} had no heartbeat for {(after - before) / 1e6:.1f} s"
                )


def judge(truth: Truth, clock_file=None) -> Verdict:
    verdict = Verdict()
    recording = truth.recording
    for (zone, person), way in sorted(truth.ways.items()):
        for start, end, apart in way.untold:
            verdict.faults["TOLD"].append(
                f"nobody was told that {person} turned between ticks {start} and {end}: they were {apart:.3f} m from where "
                "their avatar leads"
            )
    people = {person for person in truth.entered}
    for session in truth.sessions:
        viewer = recording.player[session]
        for person in sorted(people):
            zones = [
                zone
                for zone in recording.moments
                if (zone, person) in truth.ways and (zone, viewer) in truth.ways
            ]
            if not zones:
                verdict.faults["PRESENT"].append(
                    f"nobody was ever sent one of {viewer} and {person}"
                )
            for zone in zones:
                judge_pair(truth, verdict, session, zone, person, clock_file)
    for viewer, due in verdict.due.items():
        if due - verdict.wrong[viewer] < VIEWER_LEAST * due:
            verdict.faults["EXACT"].append(
                f"{viewer} had everybody right in {100 * (due - verdict.wrong[viewer]) / due:.1f} of 100 ticks"
            )
    for viewer, due in verdict.changes.items():
        late = verdict.changes_late[viewer]
        if due >= CHANGES_LEAST and due - late < PAIR_LEAST * due:
            verdict.faults["EXACT"].append(
                f"{viewer} knew {due - late} of {due} changes in time"
            )
    judge_gone(truth, verdict)
    judge_cubes(truth, verdict)
    judge_clock(truth, verdict)
    judge_strangers(truth, verdict)
    return verdict


def judge_places(
    truth: Truth,
    verdict: Verdict,
    any_part_offset: bool,
    swap: tuple[int, int, int] | None,
) -> None:
    """Every avatar and part against the way of its person."""
    recording = truth.recording
    for (
        _,
        session,
        gid,
        place,
        codes,
        _,
        kind,
        _,
        sub_index,
        tick,
        zone,
        parts,
    ) in recording.packets():
        if kind not in (AVATAR, PART) or (kind == AVATAR and parts & LEFT_THE_WORLD):
            continue
        viewer = recording.player[session]
        if swap is not None and viewer == swap[0] and gid in swap[1:]:
            gid = (
                swap[2] if gid == swap[1] else swap[1]
            )  # the defect: each has the other's number
        way = truth.ways.get((zone, gid))
        if (
            way is None
            or not way.first[0] <= tick <= way.last[-1]
            or any(a <= tick < b for a, b in way.unknown)
        ):
            verdict.notes[
                "not held to a place: the person's way is not known then"
            ] += 1
            continue
        verdict.notes["held to a place"] += 1
        own = way.place(tick)
        if kind == AVATAR:
            if place != own:
                verdict.faults["PLACE"].append(
                    f"{viewer} was sent {gid} {metres(place, own):.3f} m from where they were"
                )
            elif way.line[way.piece(tick)] != line_of(place, codes, tick):
                verdict.faults["PLACE"].append(
                    f"{viewer} was sent {gid} going another way than another was told"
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


# ---- defects planted in the recording: what a server that has them would have sent -----------------------


def plant(name: str, truth: Truth) -> str:
    """Change the recording's streams of people as the defect does, and say whom it struck."""
    recording = truth.recording
    chosen = [
        key
        for key in recording.avatars
        if key[0] in truth.sessions and recording.player[key[0]] != key[2]
    ]
    # The one who turns most often, as the person who saw them most is told of them.
    key = max(
        chosen,
        key=lambda key: (
            len(truth.ways[key[1:]].first),
            len(recording.avatars[key].at),
            key,
        ),
    )
    session, zone, person = key
    viewer = recording.player[session]
    changed = {}
    for (of, island, whom), stream in recording.avatars.items():
        way, seer = truth.ways[(island, whom)], recording.player[of]
        turns = set(way.first)
        here = (of, island, whom)
        if name == "one_never_sent" and here == key:
            changed[here] = Stream()
        elif name == "no_keyframes" and whom != seer:
            changed[here] = stream.kept(
                lambda at, tick: tick < 0
                or any(tick - late in turns for late in range(17))
            )
        elif name == "change_swallowed" and here == key:
            changed[here] = stream.kept(
                lambda at, tick: tick < 0 or way.piece(tick) % 2 == 0
            )  # each second one
        elif name == "no_repeats_and_loss" and whom != seer:
            changed[here] = stream.kept(
                lambda at, tick: (
                    tick in turns or tick - 1 not in turns and tick - 2 not in turns
                )
                and (tick * 7919 + of * 104729 + whom * 1299709) % 20 != 0
            )
        elif name == "cut_at_52" and whom != seer and (island, seer) in truth.ways:
            changed[here] = stream.kept(
                lambda at, tick: tick < 0
                or truth.ring(island, seer, whom, tick)[0] == 0
            )
        elif name == "gone_never_said":
            changed[here] = stream.kept(lambda at, tick: tick >= 0)
    gone = sum(
        len(recording.avatars[here].at) - len(stream.at)
        for here, stream in changed.items()
    )
    recording.avatars = {**recording.avatars, **changed}
    struck = f", {viewer} of {person}" if len(changed) == 1 else ""
    return f"{abs(gone)} avatars {'fewer' if gone >= 0 else 'more'}{struck}"


def every_third(stream: Stream) -> Stream:
    return stream.kept(lambda at, tick: tick % 3 == 0)


PLANTS = {
    "one_never_sent": "PRESENT",
    "cut_at_52": "PRESENT",
    "no_keyframes": "PRESENT",
    "change_swallowed": "EXACT",
    "no_repeats_and_loss": "EXACT",
    "gone_never_said": "GONE",
    "swapped": "PLACE",
    "parts_left_out": "DETAIL",
    "two_of_three_ticks": "EXACT",
    "stranger_served": "STRANGERS",
}


def controls(truth: Truth, options: argparse.Namespace, clean: Verdict) -> bool:
    """Judge again with each defect planted. True when each was caught by more faults than the clean recording has."""
    all_caught = True
    recording = truth.recording
    for name, kind in PLANTS.items():
        avatars, parts, player = recording.avatars, recording.parts, recording.player
        if name == "swapped":
            people = sorted(person for _, person in truth.ways)
            after = Verdict()
            judge_places(
                truth, after, options.any_part_offset, (people[0], people[1], people[2])
            )
            what = f"{people[0]} is sent {people[1]} and {people[2]} each under the other's number"
        else:
            if name == "parts_left_out":
                recording.parts = {
                    key: stream for key, stream in parts.items() if key[3] != 1
                }
                what = "no head is sent"
            elif name == "two_of_three_ticks":
                recording.parts = {
                    key: every_third(stream) for key, stream in parts.items()
                }
                recording.avatars = {
                    key: every_third(stream) for key, stream in avatars.items()
                }
                what = "only each third is sent to anybody"
            elif name == "stranger_served":
                strange = max(player) + 1
                recording.player = {**player, strange: 9999}
                recording.avatars = {
                    **avatars,
                    (strange, 0, 1): next(iter(avatars.values())),
                }
                what = "a session that never said MOVE is sent one person"
            else:
                what = plant(name, truth)
            after = judge(truth)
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
                "tick",
                "viewer",
                "person",
                "metres",
                "ring",
                "avatars",
                sep="\t",
                file=file,
            )
            verdict = judge(truth, file)
    else:
        verdict = judge(truth)
    judge_places(truth, verdict, options.any_part_offset, None)
    seconds = (recording.end - recording.begin) / 1e6
    print(
        f"{sum(recording.packets_of.values())} packets to {len(recording.player)} sessions in {seconds:.0f} s"
    )
    for name, count in sorted(verdict.notes.items()):
        print(f"    {count:>9} {name}")
    failed = False
    for ring in range(3):
        ticks = verdict.ring_ticks[ring]
        if ticks:
            print(
                f"ring {ring}: {32 * verdict.ring_packets[ring] / ticks:.2f} avatars a second of each person, for "
                f"{ticks / 32:.0f} s; one was drawn on an old way for {verdict.oldest[ring]} ticks at most"
            )
        elif ring in options.ring:
            print(f"PROBLEM: nobody was in ring {ring}, so nothing is said of it")
            failed = True
    rates = sorted(
        (
            recording.packets_of[session] * 0.8 / ((until - since) / 1e6),
            recording.player[session],
        )
        for session, (since, until) in truth.sessions.items()
        if until - since > 10_000_000
    )
    if rates:
        middle, most = rates[len(rates) // 2], rates[-1]
        print(
            f"a viewer was sent {middle[0]:.0f} kbit/s in the middle and {most[0]:.0f} at most ({most[1]}), in packets of 100 bytes"
        )
    for name in VERDICTS:
        faults = verdict.faults[name]
        starved = not kept_up and name not in WITHOUT_PROCESSOR and faults
        word = (
            "NO RESULT, the host gave up too many steps;"
            if starved
            else "FAIL," if faults else "PASS"
        )
        print(f"{name}: {word}{f' {len(faults)} faults' if faults else ''}")
        for fault in faults[:SHOWN]:
            print("   ", fault)
        failed = failed or bool(faults)
    if options.controls and not controls(truth, options, verdict):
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

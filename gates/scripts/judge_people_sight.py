#!/usr/bin/env python3
"""Judge whether everybody was shown to everybody, from a recording of people_recorder and by a rule of its own.

The rule is the operator's: everything is shown, however far. People are sent as intents: an avatar says where a person was
at a tick and how they go on, and nothing more comes until they go otherwise, except a keyframe once a second. So packets
in a second measure nothing. What a viewer's client would draw does: at each tick of the people it steps the newest avatar
that it has, by the step of moving.md in a port of this file's own, and that is held to where the person truly was.

CHECKS    a check is one viewer, one other person and one tick at which both stand in the island. It holds when the viewer
          draws them at the exact place, or no more than LATE_TICKS after a change, or ENTER_TICKS after one of the two
          came. 999 in 1000 must hold, over all and for each viewer, and 995 for each pair. The first and the last of
          these are the marks of V-Sekai-fire/mmo-server-challenge and of the operator
CHANGES   995 in 1000 of the changes that a viewer is due are known in that time: whoever turns seldom has few checks to
          fail
PRESENT   whoever comes is known within ENTER_TICKS, and nobody is ever missing for more than MISSING_TICKS
GONE      whoever leaves is taken away in the same time. Bit 15 of `parts` says so; without the word a client waits
          SILENT_TICKS
PLACE     every packet of a person is of their true place at its tick, and each part is about its root
CUBES     each cube rests where it does; a held one is within HAND_OFF_UM of a hand that its holder pushed in the last
          HAND_WITHIN_US, and comes as often as the ring of its own distance asks. So a cube that is that much late passes,
          0.4 m at 4 m a second. HAND_GOAL_UM at the same tick is the goal, and is told and not judged yet: a packet of a
          cube doesn't say of which hand it is, so it is held to the hand of one delay for all, the best for that cube
DETAIL    the parts of the nearest people within 50 m, drawn like the people, to PART_OFF_UM and half a degree
CLOCK     the ticks of the people came at 32 a second and evenly, and each viewer had their own avatar of each
CONNECTED sessions were welcomed within two seconds, and stayed
TOLD      a person's own avatars, one a tick, go into one another
STRANGERS nothing for a session that has not said MOVE
For information: what a second brought in each ring, the kilobits a second of each viewer, and parts from beyond 52 m.

A viewer whose client stood still by its script is held to all this from RECOVER_TICKS after each pause to the next one.
The truth is a person's own avatars, which their session is sent at every tick, and where one is missing what another was
sent. A tick is over when the first packet of it, or of a later one, has come to anybody.

A result is about one build. running_server.py says who answers on the port before the walks and after them. When that
is nobody, another program or other settings than were asked for, or when it was started again meanwhile, the answer is
NO RESULT, with exit status 3. VIS passes when both people and cubes do; exit status 4 says that people passed and CUBES did not. So it is when the recorder itself lost packets or stood still too often. When the host gave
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
ENTER_TICKS, MISSING_TICKS, RECOVER_TICKS = 4, 8, 8
SILENT_TICKS = 100  # a client takes away whom it has not heard of for so long
LEFT_THE_WORLD = 1 << 15  # in `parts`
PART_OFF_UM = 3_000
PART_OFF_CODES = 92  # half a degree, of the swing and of the twist
PARTS_OF_NEAREST = (
    26  # the authority sends those of 32, and who is the 32nd changes at each step
)
LEAST, PAIR_LEAST = 0.999, 0.995
PAIR_FREE = 5  # so many failed checks are no share of a pair that met for a moment
CHECKS_LEAST = 100_000
CUBE_LEAST = 0.98  # of the moments; this mark is the judge's own, for the challenge names none for things
HAND_OFF_UM = 250_000  # a cube's width and a bit; this mark is the judge's own too
RING_UNSURE_M = 2.0  # what a viewer and a cube may go before the ring follows
HAND_WITHIN_US = (
    100_000  # for the packet, the step of the physics, the commit and the way back
)
HAND_GOAL_UM = 50_000
HAND_MOVES_UM = 50_000  # in 50 ms: 1 m a second
LIFTED_US = 2_000_000  # so long a cube may take from the floor to the hand
CHANGES_LEAST = 100  # a viewer who was due fewer has too few for a share
JITTER_US = {95: 50_000, 99: 100_000}
MISSED_MOST, CONNECTED_LEAST, WELCOME_US, WELCOMED_LEAST = 0.005, 0.99, 2_000_000, 0.999
APPEARS_WITHIN_US = 500_000
HEARTBEAT_GAP_US = 1_500_000  # then a client takes the island for gone
CUBE_GAP_US = (150_000, 250_000, 500_000)
STEPS_LOST_MOST = 0.01
STILL_US, STILL_MOST = (
    40_000,
    5,
)  # the recorder may stand still for longer than this so many times
CLOCK_LEAST, CLOCK_MOST, CLOCK_GAP_US = 31.4, 32.6, 150_000
STEP_US = 31_250
BLOCK_TICKS = 8  # the distances are taken this often
LEAVES_AFTER_US = 10_000_000  # moving.md: with no MOVE
PART_REACH_UM = 3_000_000  # on each axis (entity_packet.md)
REST_WITHIN_UM = 10_000
CODE_FULL, FULL_STEP_UM = 32767, 1_000_000
AVATAR, PART, PROP, COMMAND = 1, 2, 4, 128
RECORD = struct.Struct("<QI100s")
# gid, place, velocity codes, hlc, class_owner, sub_index, rotation, tick, zone, parts, input tick
FIELDS = struct.Struct("<I3q3h6xQII3h6xQIH2xQ")
VERDICTS = (
    "CHECKS",
    "CHANGES",
    "PRESENT",
    "GONE",
    "PLACE",
    "CUBES",
    "DETAIL",
    "CLOCK",
    "CONNECTED",
    "TOLD",
    "STRANGERS",
)
WITHOUT_PROCESSOR = ("PLACE", "STRANGERS")  # what counts though the host was starved
SHOWN = 8
ONLY_CUBES_FAILED = 4  # the exit status

Place = tuple[int, int, int]
Line = tuple[
    Place, Place
]  # the step of each tick, and the place at tick 0: the same line is the same way


def step_of(code: int) -> int:
    """Micrometres in a step at a velocity code: code * 1,000,000 / 32767, half away from zero."""
    way = (2 * abs(code) * FULL_STEP_UM + CODE_FULL) // (2 * CODE_FULL)
    return -way if code < 0 else way


def rotation_is_off(one: Place, other: Place) -> bool:
    twist = abs(one[2] - other[2]) % 65536
    off = max(abs(one[0] - other[0]), abs(one[1] - other[1]), min(twist, 65536 - twist))
    return off > PART_OFF_CODES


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
        self.rotations: dict[tuple[int, int, int, int], Place] = (
            {}
        )  # by island, person, part and tick
        self.input: dict[tuple[int, int, int], int] = (
            {}
        )  # by island, person and tick: of their newest MOVE
        self.moments: dict[int, tuple[int, array]] = (
            {}
        )  # by island: its first tick, and when each was over
        self.packets_of: Counter = Counter()  # by session
        for packet in self.packets():
            at, session, gid, place, codes, stamp, kind, _, sub_index = packet[:9]
            rotation, tick, zone, parts, input_tick = packet[9:]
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
                    self.input[(zone, gid, tick)] = input_tick
                    self.own.add((zone, gid, tick))
            elif kind == PART:
                self.parts[(session, zone, gid, sub_index)].add(at, tick)
                self.rotations[(zone, gid, sub_index, tick)] = rotation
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
                    fields = FIELDS.unpack_from(packet)
                    gid, stamp, class_owner, sub_index = fields[0], *fields[7:10]
                    kind, owner = class_owner >> 24, class_owner & 0xFFFFFF
                    yield (
                        at,
                        session,
                        gid,
                        fields[1:4],
                        fields[4:7],
                        stamp,
                        kind,
                        owner,
                        sub_index,
                        fields[10:13],
                        *fields[13:],
                    )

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
        # When parts are tracked again, and which.
        self.again = [
            (tick, now & ~old)
            for tick, old, now in zip(self.tick[1:], self.said, self.said[1:])
            if now & ~old & ~LEFT_THE_WORLD and not old & LEFT_THE_WORLD
        ]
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

    def is_known(self, tick: int) -> bool:
        index = bisect.bisect_right(self.unknown, (tick, 2**62)) - 1
        return index < 0 or tick >= self.unknown[index][1]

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
        # What the recorder says that it sent: by player and part, the ticks of MOVE from which each pose holds.
        self.sent: dict[tuple[int, int], tuple[list[int], list[Place]]] = defaultdict(
            lambda: ([], [])
        )
        for _, _, player, what in recording.events:
            if what.startswith("sent_pose "):
                part, move, *pose = map(int, what.split()[1:])
                self.sent[(player, part)][0].append(move)
                self.sent[(player, part)][1].append(tuple(pose))
        # Where each held their hand, as they pushed it.
        self.hands: dict[int, tuple[list[int], list[Place]]] = defaultdict(
            lambda: ([], [])
        )
        for at, _, player, what in recording.events:
            if what.startswith("hand_at "):
                x, y, z = map(int, what.split()[1:])
                self.hands[player][0].append(at)
                self.hands[player][1].append((x, y, z))
        self.turning = {player for player, _ in self.sent}
        self.parts_within = ENTER_TICKS  # after two came together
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
        # The ticks at which each player stood in each island, by their own avatars and their script.
        self.spans: dict[tuple[int, int], list[tuple[int, int]]] = {}
        self.leaves: list[tuple[int, int, int, int]] = (
            []
        )  # island, player, the tick they left at, and came back at
        own: dict[tuple[int, int], list[int]] = defaultdict(list)
        for zone, player, tick in sorted(recording.own):
            own[(zone, player)].append(tick)
        for (zone, player), ticks in own.items():
            self.spans[(zone, player)] = self.spans_of(zone, player, ticks)
        self.pauses: dict[int, list[tuple[int, int]]] = defaultdict(
            list
        )  # by session: ticks that are not judged
        since: dict[int, int] = {}
        for at, session, _, what in recording.events:
            if what == "pause":
                since[session] = at
            elif what == "pause_end" and session in since:
                zone = min(recording.moments)
                start = recording.tick_at(zone, since.pop(session))
                self.pauses[session].append(
                    (start, recording.tick_at(zone, at) + RECOVER_TICKS)
                )
        self.cache: dict[tuple[int, int, int], list[tuple[int, float]]] = {}
        self.nearest: dict[tuple[int, int, int], set[int]] = {}

    def spans_of(self, zone: int, player: int, own: list[int]) -> list[tuple[int, int]]:
        recording = self.recording
        spans: list[list[int]] = []
        left: list[tuple[int, int]] = []

        def begin(at: int) -> None:
            index = bisect.bisect_left(own, recording.tick_at(zone, at))
            if index < len(own):
                spans.append(
                    [
                        own[index],
                        recording.tick_at(zone, recording.end - APPEARS_WITHIN_US),
                    ]
                )

        def last_own_before(at: int) -> int:
            return (
                own[max(bisect.bisect_left(own, recording.tick_at(zone, at)) - 1, 0)]
                + 1
            )

        for at, _, of, what in recording.events:
            words = what.split()
            if of != player or not spans and what != "line enter":
                continue
            if what == "line enter":
                begin(at)
            elif (
                words[:2] == ["line", "mute"]
                and float(words[2]) * 1e6 > LEAVES_AFTER_US
            ):
                back = at + int(float(words[2]) * 1e6)
                spans[-1][1] = last_own_before(
                    min(back, at + LEAVES_AFTER_US + 1_000_000)
                )
                left.append((len(spans), spans[-1][1]))
                begin(back)
            elif what == "line vanish":
                spans[-1][1] = recording.tick_at(zone, at)
                left.append((len(spans), recording.tick_at(zone, at + LEAVES_AFTER_US)))
        for index, tick in left:
            back = spans[index][0] if index < len(spans) else 2**62
            self.leaves.append((zone, player, tick, back))
        return [(start, end) for start, end in spans if start < end]

    def due(self, session: int, person: int, zone: int) -> list[tuple[int, int]]:
        """The ticks at which a session's viewer and a person both stand in an island: from, and to before."""
        since, until = (
            self.recording.tick_at(zone, at) for at in self.sessions[session]
        )
        spans = []
        for start, end in self.spans.get((zone, self.recording.player[session]), []):
            for other_start, other_end in self.spans.get((zone, person), []):
                low, high = max(start, other_start, since), min(end, other_end, until)
                if low < high:
                    spans.append((low, high))
        return spans

    def due_alone(self, session: int, zone: int) -> list[tuple[int, int]]:
        since, until = (
            self.recording.tick_at(zone, at) for at in self.sessions[session]
        )
        spans = self.spans.get((zone, self.recording.player[session]), [])
        return [(max(low, since), min(high, until)) for low, high in spans]

    def pose(self, player: int, part: int, move: int) -> Place:
        """The rotation of a part in the newest MOVE; before the first that was turned, none."""
        moves, poses = self.sent[(player, part)]
        index = bisect.bisect_right(moves, move) - 1
        return poses[index] if index >= 0 else (0, 0, 0)

    def left_before(self, session: int, zone: int, tick: int) -> int | None:
        """When the viewer of a session left who came back at this tick in the same session."""
        ends = None
        for start, end in sorted(self.due_alone(session, zone)):
            if start == tick:
                return ends
            if start < end:
                ends = end
        return None

    def judged(self, session: int, start: int, end: int) -> int:
        """How many of these ticks are outside the pauses of a session."""
        return (
            end
            - start
            - sum(
                max(min(end, b) - max(start, a), 0)
                for a, b in self.pauses.get(session, ())
            )
        )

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
        self.entered: Counter = Counter()  # "due" and "late"
        self.left: Counter = Counter()
        self.parts_waits: list[tuple[int, str]] = (
            []
        )  # from a coming to the first parts, in ticks
        self.returns: Counter = (
            Counter()
        )  # of a viewer in the same session, by what the person seen did
        self.lowest_pair = (1.0, "nobody", 0)
        self.in_hand: list[str] = []  # by held cube, for information
        self.hands_unknown = False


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
        judge_changes(truth, verdict, session, zone, person, came, low, high)
        fails: list[tuple[int, int]] = []
        known: int | None = None  # the newest tick of which an avatar came
        heard = tick = nobody_since = low
        grace = ENTER_TICKS
        index = 0
        verdict.entered["due"] += truth.judged(session, low, low + 1)

        while tick < high:
            while index < len(came) and came[index][0] <= tick:
                of_tick = came[index][1]
                if of_tick >= 0:
                    known = of_tick if known is None else max(known, of_tick)
                elif known is None or -of_tick >= known:  # they are said to be gone
                    known = None
                    if tick > low:
                        nobody_since, grace = tick, -1
                heard = came[index][0]
                index += 1
            until = min(came[index][0] if index < len(came) else high, high)
            silent = heard + SILENT_TICKS
            if known is None or tick >= silent:
                if (
                    known is not None and nobody_since < silent
                ):  # the client has taken them away
                    nobody_since, grace = silent, -1
                if until > nobody_since + grace + 1:
                    start = max(tick, nobody_since + grace + 1)
                    fails.append((start, until))
                    if (
                        grace == ENTER_TICKS
                        and tick <= start
                        and truth.judged(session, start, start + 1)
                    ):
                        verdict.entered["late"] += start == nobody_since + grace + 1
                if (
                    tick <= nobody_since + MISSING_TICKS < until
                    and truth.judged(session, nobody_since, until) > MISSING_TICKS
                ):
                    far = truth.ring(zone, viewer, person, tick)[1]
                    verdict.faults["PRESENT"].append(
                        f"{viewer} had nobody at the place of {person} for more than 0.25 s from tick {nobody_since} on, "
                        f"{far:.2f} m away"
                    )
                tick = until
                continue
            until = min(until, silent)
            drawn, piece = way.piece(known), way.piece(tick)
            until = min(
                until, way.first[piece + 1] if piece + 1 < len(way.first) else until
            )
            if piece > drawn and way.line[piece] != way.line[drawn]:
                end = way.last[drawn]
                ring = truth.ring(zone, viewer, person, tick)[0]
                start = max(tick, end + LATE_TICKS[ring] + 1)
                if start < until:
                    fails.append((start, until))
                if truth.judged(session, tick, until) == until - tick:
                    verdict.oldest[ring] = max(verdict.oldest[ring], until - 1 - end)
            tick = until
        for start, end in way.unknown:
            verdict.notes[
                "ticks not judged, since the person's own avatars don't fit"
            ] += max(min(end, high) - max(start, low), 0)
        if person != viewer:
            due = truth.judged(session, low, high)
            wrong = sum(truth.judged(session, start, end) for start, end in fails)
            verdict.due[viewer] += due
            verdict.wrong[viewer] += wrong
            verdict.notes[
                "checks not held to the marks, in and after a pause of the client"
            ] += (high - low - due)
            share = 1 - wrong / due if due else 1.0
            if wrong > PAIR_FREE:
                verdict.lowest_pair = min(
                    verdict.lowest_pair, (share, f"{viewer} of {person}", due)
                )
            if wrong > max((1 - PAIR_LEAST) * due, PAIR_FREE):
                verdict.faults["CHECKS"].append(
                    f"{viewer} of {person}: {100 * share:.2f} in 100 of {due} checks, the first failed at tick {fails[0][0]}"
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
            judge_first_parts(truth, verdict, session, zone, person, low, high)


def judge_changes(
    truth: Truth,
    verdict: Verdict,
    session: int,
    zone: int,
    person: int,
    came: list,
    low: int,
    high: int,
) -> None:
    """Of the changes of a person's way, how many a viewer knew in time."""
    viewer, way = truth.recording.player[session], truth.ways[(zone, person)]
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
        if truth.judged(session, first, late + 1) <= late - first:
            continue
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
    turning, pauses = person in truth.turning, session in truth.pauses
    blocks = []  # the ticks at which parts are due, each with those that are tracked
    for block in range(low, high - BLOCK_TICKS + 1, BLOCK_TICKS):
        if truth.ring(zone, viewer, person, block)[0] != 0:
            continue
        around = (max(block - 32, 0), block, block + 32)
        if all(truth.is_among_nearest(zone, viewer, person, at) for at in around):
            last = block + BLOCK_TICKS - 1
            one_line = (
                way.line[way.piece(block)]
                if way.piece(block) == way.piece(last)
                else None
            )
            blocks.append((block, way.parts(block) & way.parts(last), one_line))
    for part in range(1, 5):
        stream = recording.parts.get((session, zone, person, part), Stream())
        came = [
            (recording.tick_at(zone, at), tick)
            for at, tick in zip(stream.at, stream.tick)
        ]
        index, known, heard, after = 0, None, low, None
        due = wrong = run = missing = 0

        def right_at(tick: int) -> bool:
            drawn, piece = way.line[way.piece(known)], way.line[way.piece(tick)]
            if (
                drawn != piece
                and math.dist(place_at(drawn, tick), place_at(piece, tick))
                > PART_OFF_UM
            ):
                return False
            move = recording.input.get((zone, person, tick)) if turning else None
            if move is None:
                return True
            verdict.notes["ticks of a turning part judged"] += 1
            wanted = truth.pose(person, part, move)
            return not rotation_is_off(
                recording.rotations[(zone, person, part, known)], wanted
            )

        for block, tracked, one_line in blocks:
            if not tracked & (1 << part):
                after = None
                continue
            if after != block:
                run = missing = 0
            after = block + BLOCK_TICKS
            while index < len(came) and came[index][0] <= block:
                known = came[index][1] if known is None else max(known, came[index][1])
                heard = came[index][0]
                index += 1
            if (
                known is not None
                and not turning
                and not pauses
                and one_line is not None
                and way.line[way.piece(known)] == one_line
                and after <= heard + SILENT_TICKS
            ):  # nothing that can come in these ticks makes it wrong
                due += BLOCK_TICKS
                run = missing = 0
                continue
            for tick in range(block, after):
                while index < len(came) and came[index][0] <= tick:
                    known = (
                        came[index][1] if known is None else max(known, came[index][1])
                    )
                    heard = came[index][0]
                    index += 1
                if pauses and not truth.judged(session, tick, tick + 1):
                    run = missing = 0
                    continue
                due += 1
                if known is None or tick >= heard + SILENT_TICKS:
                    missing += 1
                    wrong += missing > MISSING_TICKS
                    continue
                missing = 0
                run = 0 if right_at(tick) else run + 1
                wrong += run > LATE_TICKS[0]
        if wrong > max((1 - PAIR_LEAST) * due, PAIR_FREE):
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


def judge_first_parts(
    truth: Truth,
    verdict: Verdict,
    session: int,
    zone: int,
    person: int,
    low: int,
    high: int,
) -> None:
    """How long parts take when two begin to stand together, and when parts are tracked again: a client cleared them."""
    way = truth.ways[(zone, person)]
    if judge_new_parts(truth, verdict, session, zone, person, low, high, ~0):
        left = truth.left_before(session, zone, low)
        if left is not None:
            verdict.returns[what_was_seen(truth, zone, person, left, low)] += 1
    for tick, which in way.again:
        if low + BLOCK_TICKS <= tick < high:
            verdict.returns["tracked again"] += judge_new_parts(
                truth, verdict, session, zone, person, tick, high, which
            )


def judge_new_parts(
    truth: Truth,
    verdict: Verdict,
    session: int,
    zone: int,
    person: int,
    low: int,
    high: int,
    which: int,
) -> bool:
    """The first of these parts from a tick on. False when none is due."""
    recording = truth.recording
    viewer, way = recording.player[session], truth.ways[(zone, person)]
    after = low + BLOCK_TICKS
    if (
        high - low < 32
        or truth.judged(session, low, after + 1) != after + 1 - low
        or any(truth.ring(zone, viewer, person, at)[0] != 0 for at in (low, after))
        or not all(
            truth.is_among_nearest(zone, viewer, person, at)
            for at in (max(low - 32, 0), low, low + 32)
        )
    ):
        return False
    tracked = way.parts(low) & way.parts(after) & which
    waits = []
    for part in range(1, 5):
        if tracked & (1 << part):
            stream = recording.parts.get((session, zone, person, part), Stream())
            # Those of before are no answer, even when they come now.
            first = next(
                (
                    recording.tick_at(zone, at)
                    for at, tick in zip(stream.at, stream.tick)
                    if tick >= low
                ),
                high,
            )
            waits.append(max(min(first, high) - low, 0))
    if waits:
        verdict.parts_waits.append(
            (max(waits), f"{viewer} had the parts of {person}, from tick {low} on,")
        )
    return bool(waits)


def what_was_seen(truth: Truth, zone: int, person: int, left: int, back: int) -> str:
    """What a person did whom a viewer sees again."""
    way = truth.ways[(zone, person)]
    if any(left < start <= back for start, _ in truth.spans[(zone, person)]):
        return "away as well"
    if person in truth.turning:
        return "turning"
    line = way.line[way.piece(back + 32)]
    still = way.line[way.piece(max(back - 32, 0))] == line and not any(line[0])
    return "still" if still else "walking"


def judge_gone(truth: Truth, verdict: Verdict) -> None:
    """Nobody is drawn who has left: a client is told, or has not heard of them for SILENT_TICKS."""
    recording = truth.recording
    for zone, person, left, back in truth.leaves:
        for session in truth.sessions:
            viewer = recording.player[session]
            stands = any(
                low <= left - 32 and left + SILENT_TICKS < high
                for low, high in truth.due_alone(session, zone)
            )
            stream = recording.avatars.get((session, zone, person))
            if viewer == person or not stands or stream is None:
                continue
            if not truth.judged(session, left, left + 1):
                continue
            verdict.left["due"] += 1
            drawn_until = left
            for at, tick in zip(stream.at, stream.tick):
                since = recording.tick_at(zone, at)
                if since >= back:
                    break
                drawn_until = (
                    since
                    if tick < 0 and drawn_until > since
                    else since + SILENT_TICKS if tick >= 0 else drawn_until
                )
            late = min(drawn_until, back) - left
            verdict.left["late"] += late > ENTER_TICKS
            if late > MISSING_TICKS:
                verdict.faults["GONE"].append(
                    f"{viewer} still drew {person} {late / 32:.2f} s after they left at tick {left}"
                )


def hand_at(ats: list[int], hands: list[Place], at: int) -> Place:
    """The hand between two pushes."""
    after = min(max(bisect.bisect_right(ats, at), 1), len(ats) - 1)
    span = max(ats[after] - ats[after - 1], 1)
    share = min(max((at - ats[after - 1]) / span, 0), 1)
    return tuple(a + (b - a) * share for a, b in zip(hands[after - 1], hands[after]))


def behind_the_hand(
    ats: list[int], hands: list[Place], moments: list[tuple[int, Place]]
) -> str:
    """The delay with which a cube follows a hand that moves, and how far off it is even so."""
    moving = [
        (at, place)
        for at, place in moments
        if math.dist(hand_at(ats, hands, at), hand_at(ats, hands, at - 50_000))
        >= HAND_MOVES_UM
    ]
    if len(ats) < 2 or not moving:
        return "the hand did not move"
    some = moving[:: max(len(moving) // 500, 1)]

    def offs(delay: int, of: list[tuple[int, Place]]) -> list[float]:
        return sorted(
            math.dist(place, hand_at(ats, hands, at - delay)) for at, place in of
        )

    delay = min(
        range(0, 300_001, 5_000), key=lambda each: offs(each, some)[len(some) // 2]
    )
    apart = offs(delay, moving)
    share = 100 * bisect.bisect_right(apart, HAND_GOAL_UM) / len(apart)
    return (
        f"while the hand moved, it was nearest to the hand of {delay // 1000} ms before, delivery included: {share:.1f} in"
        f" 100 of {len(apart)} moments within {HAND_GOAL_UM / 1e6:.2f} m of that, {apart[len(apart) // 2] / 1e6:.3f} m in"
        f" the middle, {apart[-1] / 1e6:.3f} m at most"
    )


def judge_in_hand(
    truth: Truth, verdict: Verdict, gid: int, stamps: list[tuple[int, int]]
) -> None:
    """How far a held cube is from the hand: a cube that comes often may still be anywhere."""
    player, since, until = truth.holds[gid]
    ats, hands = truth.hands[player]
    if not ats:
        verdict.hands_unknown = True
        return
    places = truth.recording.cube_places
    moments = [
        (at, places[(gid, stamp)])
        for at, stamp in stamps
        if since + LIFTED_US <= at < until
    ]
    # By the clock and not by packet: a cube that nobody is told of any more isn't in a hand that walks on.
    offs = []
    for at in range(since + LIFTED_US, until, 125_000):
        pushed = hands[
            bisect.bisect_left(ats, at - HAND_WITHIN_US) : bisect.bisect_right(ats, at)
        ]
        newest = bisect.bisect_right(stamps, (at, 2**63)) - 1
        if pushed and newest >= 0:
            place = places[(gid, stamps[newest][1])]
            offs.append(min(math.dist(place, hand) for hand in pushed))
    if not offs:
        verdict.faults["CUBES"].append(
            f"cube {gid}, held by {player}, was sent to nobody"
        )
        return
    offs.sort()
    right = bisect.bisect_right(offs, HAND_OFF_UM)
    middle, most = offs[len(offs) // 2] / 1e6, offs[-1] / 1e6
    said = (
        f"cube {gid} was in the hand of {player} at {right} of {len(offs)} moments, {middle:.2f} m off in the middle and"
        f" {most:.2f} m at most"
    )
    verdict.in_hand += [said, "    " + behind_the_hand(ats, hands, moments)]
    if right < CUBE_LEAST * len(offs):
        verdict.faults["CUBES"].append(said)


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
    for gid, stamps in pooled.items():
        stamps.sort()
        if gid in truth.holds:
            judge_in_hand(truth, verdict, gid, stamps)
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
                        now = bisect.bisect_right(stamps, (at, 2**63)) - 1
                        if now < 0:
                            continue
                        cube = recording.cube_places[(gid, stamps[now][1])]
                        own = truth.ways[(zone, viewer)].place(
                            recording.tick_at(zone, at)
                        )
                        far = metres(cube, own) + RING_UNSURE_M
                        ring = 0 if far <= NEAR_M[0] else 1 if far <= NEAR_M[1] else 2
                        index = bisect.bisect_right(stream.at, at) - 1
                        then = (
                            bisect.bisect_right(stamps, (at - CUBE_GAP_US[ring], 2**63))
                            - 1
                        )
                        tick = recording.tick_at(zone, at)
                        if then < 0 or not truth.judged(session, tick, tick + 1):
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
            if due >= 40 and right < CUBE_LEAST * due:
                verdict.faults["CUBES"].append(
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
                    verdict.faults["CUBES"].append(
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
        apart = [b - a for a, b in zip(moments, moments[1:])] or [0]
        jitter = sorted(abs(gap - STEP_US) for gap in apart)
        jitters = {
            share: jitter[min(len(jitter) * share // 100, len(jitter) - 1)]
            for share in JITTER_US
        }
        verdict.notes[
            f"ticks of the people of island {zone}, {rate:.2f} a second, {max(apart) // 1000} ms apart at most, off by "
            f"{jitters[95] / 1000:.1f} ms (95 in 100) and {jitters[99] / 1000:.1f} ms (99 in 100)"
        ] = len(moments)
        if not CLOCK_LEAST <= rate <= CLOCK_MOST:
            verdict.faults["CLOCK"].append(
                f"island {zone} made {rate:.2f} ticks of its people a second, and 32 are due"
            )
        for share, most in JITTER_US.items():
            if jitters[share] >= most:
                verdict.faults["CLOCK"].append(
                    f"{share} in 100 ticks of island {zone} are up to {jitters[share] / 1000:.1f} ms off"
                )
        if max(apart) > CLOCK_GAP_US:
            after = first + apart.index(max(apart))
            verdict.faults["CLOCK"].append(
                f"nobody in island {zone} was sent anything for {max(apart) // 1000} ms after tick {after}"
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


def judge_connections(truth: Truth, verdict: Verdict) -> None:
    recording = truth.recording
    asked = {
        session: at for at, session, _, what in recording.events if what == "connect"
    }
    up = {session: at for at, session, _, what in recording.events if what == "up"}
    down = {session for _, session, _, what in recording.events if what == "down"}
    welcomed = sum(
        session in up and up[session] - at <= WELCOME_US
        for session, at in asked.items()
    )
    slowest = max(
        (up[session] - at for session, at in asked.items() if session in up), default=0
    )
    due = missed = 0
    for session in truth.sessions:
        for zone in recording.moments:
            own = set(
                recording.avatars.get(
                    (session, zone, recording.player[session]), Stream()
                ).tick
            )
            for low, high in truth.due_alone(session, zone):
                due += max(high - low, 0)
                missed += sum(tick not in own for tick in range(low, high))
    share, dropped = missed / max(due, 1), len(down) / max(len(asked), 1)
    verdict.notes[
        f"sessions asked for: {welcomed} welcomed within 2 s, the slowest after {slowest / 1000:.0f} ms, {len(down)} dropped"
    ] = len(asked)
    verdict.notes[f"own avatars due, {100 * share:.3f} in 100 of them missed"] = due
    if share + dropped >= MISSED_MOST:
        verdict.faults["CONNECTED"].append(
            f"{100 * share:.2f} in 100 of {due} own ticks were missed and {len(down)} of {len(asked)} sessions dropped"
        )
    if len(set(up) - down) < CONNECTED_LEAST * len(asked):
        verdict.faults["CONNECTED"].append(
            f"{len(set(up) - down)} of {len(asked)} sessions were connected and stayed"
        )
    if welcomed < WELCOMED_LEAST * len(asked):
        verdict.faults["CONNECTED"].append(
            f"{welcomed} of {len(asked)} sessions were welcomed within 2 s"
        )


def judge(truth: Truth, clock_file=None, fail_share: float = 0.0) -> Verdict:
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
        verdict.wrong[viewer] += round(due * fail_share)
        if verdict.wrong[viewer] > (1 - LEAST) * due:
            share = 1 - verdict.wrong[viewer] / due
            verdict.faults["CHECKS"].append(
                f"{viewer}: {100 * share:.3f} in 100 of {due} checks"
            )
    due, wrong = sum(verdict.due.values()), sum(verdict.wrong.values())
    if wrong > (1 - LEAST) * due:
        verdict.faults["CHECKS"].insert(
            0, f"all: {100 * (1 - wrong / due):.3f} in 100 of {due} checks"
        )
    for viewer, due in verdict.changes.items():
        late = verdict.changes_late[viewer]
        if due >= CHANGES_LEAST and late > max((1 - PAIR_LEAST) * due, 2):
            verdict.faults["CHANGES"].append(
                f"{viewer} knew {due - late} of {due} changes in time"
            )
    judge_gone(truth, verdict)
    for kind, cases, what in (
        ("PRESENT", verdict.entered, "came"),
        ("GONE", verdict.left, "left"),
    ):
        if cases["late"] > max((1 - LEAST) * cases["due"], 1):
            verdict.faults[kind].append(
                f"{cases['late']} of {cases['due']} times somebody {what}, a viewer knew it later than {ENTER_TICKS} ticks"
            )
    for wait, whose in sorted(verdict.parts_waits, reverse=True):
        if wait > truth.parts_within:
            verdict.faults["DETAIL"].append(f"{whose} after {wait} ticks")
    judge_cubes(truth, verdict)
    judge_clock(truth, verdict)
    judge_connections(truth, verdict)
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
    for packet in recording.packets():
        (
            _,
            session,
            gid,
            place,
            codes,
            _,
            kind,
            _,
            sub_index,
            _,
            tick,
            zone,
            parts,
            _,
        ) = packet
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
            or not way.is_known(tick)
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


def late_at_first(
    stream: Stream, truth: Truth, key: tuple[int, int, int, int]
) -> Stream:
    """The parts of the first 28 ticks come after them."""
    if not len(stream.at):
        return stream
    until = stream.at[0] + 28 * STEP_US
    late = Stream()
    for at, tick in zip(stream.at, stream.tick):
        late.add(max(at, until), tick)
    return late


def is_left_out(truth: Truth, key: tuple[int, int, int, int], tick: int) -> bool:
    _, zone, person, part = key
    pose = truth.recording.rotations[(zone, person, part, tick)]
    moves, poses = truth.sent[(person, part)]
    move = truth.recording.input.get((zone, person, tick))
    index = bisect.bisect_right(moves, move) - 1 if move is not None else -1
    return index % 2 == 1 and poses[index] == pose


def late_after_return(
    stream: Stream, truth: Truth, key: tuple[int, int, int, int]
) -> Stream:
    """A viewer who comes back is taken for one who has the parts already."""
    session, zone, _, _ = key
    if session not in truth.sessions:
        return stream
    backs = [
        start
        for start, _ in truth.due_alone(session, zone)
        if truth.left_before(session, zone, start) is not None
    ]
    return stream.kept(
        lambda at, tick: not any(back <= tick < back + 8 for back in backs)
    )


def late_when_tracked(
    stream: Stream, truth: Truth, key: tuple[int, int, int, int]
) -> Stream:
    """A part that is tracked again is taken for one that the viewer has already."""
    _, zone, person, part = key
    backs = [
        tick for tick, which in truth.ways[(zone, person)].again if which & 1 << part
    ]
    return stream.kept(
        lambda at, tick: not any(back <= tick < back + 8 for back in backs)
    )


def four_a_second(stream: Stream) -> Stream:
    thin = Stream()
    for at, stamp in zip(stream.at, stream.tick):
        if not len(thin.at) or at - thin.at[-1] >= 250_000:
            thin.add(at, stamp)
    return thin


def every_third(stream: Stream) -> Stream:
    return stream.kept(lambda at, tick: tick % 3 == 0)


PLANTS = {
    "one_never_sent": "PRESENT",
    "cut_at_52": "PRESENT",
    "no_keyframes": "PRESENT",
    "change_swallowed": "CHECKS",
    "no_repeats_and_loss": "CHECKS",
    "gone_never_said": "GONE",
    "swapped": "PLACE",
    "parts_left_out": "DETAIL",
    "parts_do_not_turn": "DETAIL",
    "parts_come_late": "DETAIL",
    "turns_left_out": "DETAIL",
    "parts_missed_on_return": "DETAIL",
    "parts_missed_when_tracked": "DETAIL",
    "cubes_four_a_second": "CUBES",
    "cubes_left_behind": "CUBES",
    "cubes_not_sent_on": "CUBES",
    "two_of_three_ticks": "CONNECTED",
    "stranger_served": "STRANGERS",
    "two_in_a_thousand": "CHECKS",
}


def controls(truth: Truth, options: argparse.Namespace, clean: Verdict) -> bool:
    """Judge again with each defect planted. True when each was caught by more faults than the clean recording has."""
    all_caught = True
    recording = truth.recording
    for name, kind in PLANTS.items():
        avatars, parts, player = recording.avatars, recording.parts, recording.player
        rotations, cubes = recording.rotations, recording.cubes
        places = recording.cube_places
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
            elif name == "cubes_four_a_second":
                holders = {gid: hold[0] for gid, hold in truth.holds.items()}
                recording.cubes = {
                    (session, gid): (
                        four_a_second(stream)
                        if player.get(session) == holders.get(gid)
                        else stream
                    )
                    for (session, gid), stream in cubes.items()
                }
                what = "to whoever holds them"
            elif name == "cubes_not_sent_on":
                recording.cubes = {
                    (session, gid): (
                        stream.kept(
                            lambda at, stamp: at < truth.holds[gid][1] + 5_000_000
                        )
                        if gid in truth.holds
                        else stream
                    )
                    for (session, gid), stream in cubes.items()
                }
                what = "from five seconds after the grab"
            elif name == "cubes_left_behind":
                recording.cube_places = {
                    (gid, stamp): (
                        (place[0] - 1_000_000, *place[1:])
                        if gid in truth.holds
                        else place
                    )
                    for (gid, stamp), place in places.items()
                }
                what = "a metre from the hand"
            elif name == "parts_do_not_turn":
                recording.rotations = dict.fromkeys(rotations, (0, 0, 0))
                what = f"of {sorted(truth.turning)}"
            elif name == "parts_come_late":
                recording.parts = {
                    key: late_at_first(stream, truth, key)
                    for key, stream in parts.items()
                }
                what = "28 ticks after the avatar"
            elif name == "parts_missed_on_return":
                recording.parts = {
                    key: late_after_return(stream, truth, key)
                    for key, stream in parts.items()
                }
                what = f"{sum(clean.returns.values()) - clean.returns['tracked again']} times"
            elif name == "parts_missed_when_tracked":
                recording.parts = {
                    key: late_when_tracked(stream, truth, key)
                    for key, stream in parts.items()
                }
                what = f"{clean.returns['tracked again']} times"
            elif name == "turns_left_out":
                recording.parts = {
                    key: (
                        stream.kept(lambda at, tick: not is_left_out(truth, key, tick))
                        if key[2] in truth.turning
                        else stream
                    )
                    for key, stream in parts.items()
                }
                what = f"each second one of {sorted(truth.turning)}"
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
            elif name == "two_in_a_thousand":
                what = "checks fail"
            else:
                what = plant(name, truth)
            after = judge(truth, None, 0.002 if name == "two_in_a_thousand" else 0.0)
            recording.avatars, recording.parts = avatars, parts
            recording.player, recording.rotations = player, rotations
            recording.cubes, recording.cube_places = cubes, places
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


def lines_are_there(truth: Truth, verdict: Verdict) -> bool:
    """Whether a short first walk brought every kind of line that the judge lives on. No mark is held to."""
    right = bool(truth.holds and truth.turning)
    for gid, (player, *_) in sorted(truth.holds.items()):
        ats, hands = truth.hands[player]
        ways = [way for (_, person), way in truth.ways.items() if person == player]
        far = [
            min(
                metres(hand, way.place(truth.recording.tick_at(zone, at)))
                for way in ways
            )
            for zone in truth.recording.moments
            for at, hand in zip(ats[::16], hands[::16])
        ]
        near = bool(far) and max(far) < 3
        print(
            f"cube {gid}: {len(ats)} lines of the hand of {player}, {max(far, default=0):.2f} m from their root at most"
        )
        right = right and near
    for player in sorted(truth.turning):
        poses = [len(truth.sent[(player, part)][0]) for part in (1, 2, 3)]
        got = sum(
            key[2] == player and len(stream.at)
            for key, stream in truth.recording.parts.items()
        )
        print(
            f"{player} turns: {poses} lines of poses, and {got} packets of their parts came to others"
        )
        right = right and min(poses) > 1 and got > 0
    for kind in ("still", "turning", "away as well", "tracked again"):
        print(f"seen again, {kind}: {verdict.returns[kind]} times")
        right = right and verdict.returns[kind] > 0
    return right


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


def drops_at_the_server(before: Path, after: Path) -> str:
    """The packets of clients that the kernel dropped at the server's socket: MOVEs, parts and acknowledgements."""
    first, last = json.loads(before.read_text()), json.loads(after.read_text())
    if "drops" not in first or "drops" not in last:
        return "the drops at the server's socket were not recorded"
    drops = last["drops"] - first["drops"]
    came = last["udp"]["InDatagrams"] - first["udp"]["InDatagrams"]
    share = 100 * drops / max(drops + came, 1)
    return f"the server's socket dropped {drops} packets, {share:.2f} in 100 of all UDP packets of this computer"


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
        choices=["pass", "measured", *VERDICTS],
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
        "--loss",
        action="store_true",
        help="packets are lost on purpose: first parts may take 8 ticks",
    )
    parser.add_argument(
        "--lines",
        action="store_true",
        help="only whether every kind of line is there; no verdict",
    )
    parser.add_argument(
        "--returns",
        action="store_true",
        help="NO RESULT unless viewers came back to who is still, turns, and was away, and parts were tracked again",
    )
    parser.add_argument(
        "--figures",
        action="store_true",
        help="after NO RESULT for stalls or few checks, the figures",
    )
    parser.add_argument(
        "--clock",
        action="store_true",
        help="write RECORDING.clock.tsv: what was due and came, by time",
    )
    parser.add_argument(
        "--fail-share", type=float, default=0.0, help="fail so many checks in 1000 more"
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
    # Nothing is due while the first clients still connect.
    enters = min(
        (at for at, _, _, what in recording.events if what == "line enter"),
        default=recording.begin,
    )
    stalls = [
        int(what.split()[1])
        for at, _, _, what in recording.events
        if what.startswith("stall ") and at > enters
    ]
    still = [stall for stall in stalls if stall > STILL_US]
    print(
        f"after the first person entered, the recorder stood still for more than {STILL_US // 1000} ms {len(still)} times"
    )
    no_result = len(still) > STILL_MOST
    if no_result and not options.lines:
        print(
            f"NO RESULT: the recorder stood still too often, {STILL_MOST} times are allowed"
        )
        if not options.figures:
            return 3
        print("What follows are figures of this NO RESULT, and no verdict.")
    kept_up = share_of_steps_lost(recording, options.server_log) <= STEPS_LOST_MOST
    truth = Truth(recording)
    if options.loss:
        truth.parts_within = MISSING_TICKS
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
            verdict = judge(truth, file, options.fail_share / 1000)
    else:
        verdict = judge(truth, None, options.fail_share / 1000)
    judge_places(truth, verdict, options.any_part_offset, None)
    seconds = (recording.end - recording.begin) / 1e6
    print(
        f"{sum(recording.packets_of.values())} packets to {len(recording.player)} sessions in {seconds:.0f} s"
    )
    for name, count in sorted(verdict.notes.items()):
        print(f"    {count:>9} {name}")
    due, wrong = sum(verdict.due.values()), sum(verdict.wrong.values())
    if options.lines:
        there = lines_are_there(truth, verdict)
        for name in VERDICTS:  # for information
            for fault in verdict.faults[name][:3]:
                print(f"    {name}: {fault}")
        print(
            "every kind of line is there"
            if there
            else "FAIL: a kind of line is missing"
        )
        return 0 if there else 1
    if due < CHECKS_LEAST:
        print(f"NO RESULT: {due} checks are too few, and {CHECKS_LEAST} are needed")
        return 3
    print(f"{100 * (1 - wrong / due):.4f} in 100 of {due} checks hold")
    share, viewer = min(
        (1 - verdict.wrong[viewer] / count, viewer)
        for viewer, count in verdict.due.items()
        if count
    )
    print(
        f"    the lowest viewer: {viewer} with {100 * share:.3f} in 100 of {verdict.due[viewer]}"
    )
    share, name, count = verdict.lowest_pair
    print(f"    the lowest pair: {name} with {100 * share:.2f} in 100 of {count}")
    late = sum(verdict.changes_late.values())
    print(f"    {late} of {sum(verdict.changes.values())} changes were known late")
    waits = [wait for wait, _ in verdict.parts_waits]
    print(
        f"    {sum(wait > ENTER_TICKS for wait in waits)} of {len(waits)} times that two came together, the parts came later"
        f" than {ENTER_TICKS} ticks, {max(waits, default=0)} ticks at most"
    )
    kinds = ("still", "turning", "away as well", "tracked again", "walking")
    seen = ", ".join(f"{verdict.returns[kind]} {kind}" for kind in kinds)
    print(
        f"    a viewer who came back in the same session saw somebody, or had parts of somebody again: {seen}"
    )
    if options.returns and not all(verdict.returns[kind] for kind in kinds[:4]):
        print("NO RESULT: not every kind of return was walked")
        return 3
    for cases, what in ((verdict.entered, "came"), (verdict.left, "left")):
        print(
            f"    {cases['late']} of {cases['due']} times that somebody {what}, a viewer knew it late"
        )
    failed = False
    for ring in range(3):
        ticks = verdict.ring_ticks[ring]
        if ticks:
            print(
                f"ring {ring}: {32 * verdict.ring_packets[ring] / ticks:.2f} avatars a second of each person, for "
                f"{ticks / 32:.0f} s; one was drawn on an old way {verdict.oldest[ring]} ticks after it at most"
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
    for said in verdict.in_hand:
        print(said)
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
        if name == "CUBES":
            cubes_failed = bool(faults)
        else:
            failed = failed or bool(faults)
    if options.controls and not controls(truth, options, verdict):
        failed = True
        print(
            "PROBLEM: a control was not caught, so this judge can't see that defect in this recording"
        )
    print(
        f"held cubes are asked for at {100 * CUBE_LEAST:.0f} in 100 moments, a mark of this judge's own"
    )
    print(drops_at_the_server(options.server_before, options.server_after))
    if no_result:
        print("NO RESULT, as said above")
        return 3
    if options.expect == "measured":
        print(
            f"VIS: {'FAIL' if failed or cubes_failed else 'PASS'}, measured as a known open point and not counted"
        )
        return 0
    if options.expect != "pass":
        caught = bool(verdict.faults[options.expect])
        print(
            f"the planted server is {'caught' if caught else 'NOT caught'} by {options.expect}"
        )
        return 0 if caught else 1
    print(f"PEOPLE: {'FAIL' if failed else 'PASS'}")
    unjudged = verdict.hands_unknown and not cubes_failed
    print(f"CUBES: {'FAIL' if cubes_failed else 'NOT JUDGED' if unjudged else 'PASS'}")
    if unjudged and not failed:
        print(
            "VIS: NOT JUDGED, the recording doesn't say where the hands with cubes were"
        )
    else:
        print(f"VIS: {'FAIL' if failed or cubes_failed else 'PASS'}")
    return 1 if failed else ONLY_CUBES_FAILED if cubes_failed or unjudged else 0


if __name__ == "__main__":
    sys.exit(main())

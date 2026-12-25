# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## People who are sent only when their walk changes are where the authority has them. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/people_step_test.gd
## A scripted authority steps PEOPLE people who walk, turn and stand at random, and tells the client of one in the tick
## in which stepping would go wrong, in the REPEATS ticks after it, and once in KEYFRAME_TICKS; the first TRACKED of
## them have a head and hands that move, told by the same rule. This person's own avatar comes in every tick. For
## MINUTES it is asked, with nothing lost and with one packet in twenty lost:
##   exact   each packet that comes, a keyframe or a change, puts the person where the authority has them, to the micrometre;
##   place   the drawn root is where the authority had them at the tick drawn, within NEAR_METRES but for a share of
##           the time of OFF_SHARE_MOST, and never wrong for longer than a keyframe takes to come and be blended in;
##           with nothing lost it is within STEPPED_METRES always, so nobody creeps before they set off;
##   parts   the same of a head and hands, within PART_METRES;
##   there   nobody who did not leave is missing in any frame, and one who left is gone at the word, or after
##           Packets.AVATAR_GONE_AFTER_TICKS when every word of it was lost;
##   stand   when nothing at all comes for five seconds, all stay, and after the first of them nobody moves.
## Controls, each of which must fail: a client that does not step; an authority that repeats nothing; a client that
## takes eight silent ticks for leaving; one that knows no word of leaving.

const CubeFeed := preload("res://cube_sandbox/cube_feed.gd")
const EntityPacket := preload("res://cube_sandbox/entity_packet.gd")
const Packets := preload("res://cube_sandbox/player_packets.gd")
const VIEWER := 201
const ZONE := 7777
const TICK_USEC := 31250
const TRAVEL_USEC := 20000
const PEOPLE := 12
const TRACKED := 3
const REPEATS := 2
const KEYFRAME_TICKS := 32
const MINUTES := 10.0
const CONTROL_MINUTES := 2.0
const NEAR_METRES := 0.25
const STEPPED_METRES := 0.001
const PART_METRES := 0.02
const PART_STEPS_OFF_METRES := 0.003
const OFF_SHARE_MOST := 0.002
const OFF_SECONDS_MOST := 1.6
const CASES := {
	"nothing lost": { minutes = 2.0 }, "one in twenty lost": { loss = 0.05 }, "nothing comes for 5 s": { silence = true, minutes = 0.5 },
	"the word lost": { minutes = 0.5, word_lost = true },
	"control: not stepped": { not_stepped = true }, "control: nothing repeated": { loss = 0.05, once = true },
	"control: silence is leaving": { hasty = true }, "control: no word of leaving": { deaf = true },
}


## What the authority has of a root or a part, and what it last told.
class Told extends RefCounted:
	var place: Array[int] = [0, 0, 0]
	var codes: Array[int] = [0, 0, 0]
	var told_tick := -1000
	var told_place: Array[int] = [0, 0, 0]
	var told_step: Array[int] = [0, 0, 0]
	var again := 0


class Person extends RefCounted:
	var player := 0
	var walk := Vector2i.ZERO
	var walk_until := 0
	var root := Told.new()
	var parts: Array[Told] = [Told.new(), Told.new(), Told.new()]
	var truth := {} # tick -> [the root and then the parts, in metres]
	var off_since := -1
	var left_tick := -1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var problems := PackedStringArray()
	for name: String in CASES:
		var wrong := _case(name, CASES[name])
		if wrong.is_empty() == name.begins_with("control"):
			problems.append(name)
	print("PEOPLE_STEP_PASS" if problems.is_empty() else "PEOPLE_STEP_FAIL " + ", ".join(problems))
	quit(0 if problems.is_empty() else 1)


func _case(p_name: String, p_case: Dictionary) -> PackedStringArray:
	var wrong := {}
	var random := RandomNumberGenerator.new()
	random.seed = 7
	var feed: RefCounted = CubeFeed.new()
	feed.players.stepping = not p_case.get("not_stepped", false)
	var people: Array[Person] = []
	for index in PEOPLE:
		var person := Person.new()
		person.player = 202 + index
		person.root.place = [index * 3_000_000, 0, -index * 1_000_000] as Array[int]
		people.append(person)
	var viewer := Told.new()
	var minutes: float = p_case.get("minutes", CONTROL_MINUTES if p_name.begins_with("control") else MINUTES)
	var ticks := int(minutes * 60.0 * 32.0)
	var tick := 1000
	var now := 5_000_000
	var frames := 0
	var off_frames := 0
	var worst := { off = 0.0, part = 0.0, seconds = 0.0, packets = 0 }
	var stood := {}
	for step in ticks:
		tick += 1
		now += TICK_USEC
		var silent: bool = p_case.get("silence", false) and step > 400 and step < 560
		var leaves := step > ticks * 2 / 3
		var packets: Array = [[_avatar(VIEWER, viewer, tick, 0), null]]
		for person in people:
			if person.player == 202 and leaves:
				if person.left_tick < 0:
					person.left_tick = tick
				var since := tick - person.left_tick
				if not p_case.get("word_lost", false) and (since < 3 or since < 100 and since % KEYFRAME_TICKS == 0):
					packets.append([_avatar(person.player, person.root, tick, Packets.PARTS_LEFT), null])
				continue
			_step(person, tick, random)
			packets.append_array(_told_of(person, tick, REPEATS if not p_case.get("once", false) else 0))
		for sent: Array in packets:
			worst.packets += 1
			if silent or random.randf() < p_case.get("loss", 0.0) or p_case.get("deaf", false) and Packets.decode_avatar(sent[0]).get("parts", 0) == Packets.PARTS_LEFT:
				continue
			feed.receive_datagram(sent[0], now + TRAVEL_USEC)
			if sent[1] != null:
				var at: Variant = feed.players.root_at(sent[1].player, tick)
				if at == null or (at as Vector3).distance_to(sent[1].truth[tick][0]) > 1e-7:
					wrong.exact = "a packet leaves %d off" % sent[1].player
		# Two frames in each tick, at moments that fall anywhere in it.
		for frame in 2:
			var moment := now + TRAVEL_USEC + frame * 15000 + random.randi_range(0, 9000)
			feed.players.advance(feed, TICK_USEC / 2e6)
			if p_case.get("hasty", false):
				for player: int in feed.players.players.keys():
					if feed.players.ticks_unheard(player) >= 8:
						feed.players.remove(feed, player)
			for person in people:
				var known: bool = feed.players.players.has(person.player)
				if person.left_tick >= 0:
					var allowed := (Packets.AVATAR_GONE_AFTER_TICKS + 2) if p_case.get("word_lost", false) else 4
					if known and tick - person.left_tick > allowed:
						wrong.gone = "%d is still there %d ticks after they left" % [person.player, tick - person.left_tick]
					continue
				if step < 40:
					continue
				if not known:
					wrong.there = "%d is missing at tick %d" % [person.player, tick]
					continue
				frames += 1
				var drawn: Vector3 = (feed.players.drawn(feed, person.player, 0, moment) as Transform3D).origin
				if p_case.get("silence", false) and step > 400 and step < 620:
					if step > 440 and step < 559:
						if stood.has(person.player) and (stood[person.player] as Vector3).distance_to(drawn) > 0.0001:
							wrong.stand = "%d goes on with nothing heard" % person.player
						stood[person.player] = drawn
					continue
				var at: float = feed.players.shown_tick(feed, person.player, moment)
				var off := drawn.distance_to(_truth(person, at, 0))
				worst.off = maxf(worst.off, off)
				if off > (STEPPED_METRES if p_case.get("loss", 0.0) == 0.0 else NEAR_METRES):
					off_frames += 1
					if person.off_since < 0:
						person.off_since = moment
					worst.seconds = maxf(worst.seconds, (moment - person.off_since) / 1e6)
				else:
					person.off_since = -1
				if person.player >= 202 + TRACKED:
					continue
				for part in 3:
					var shown: Variant = feed.players.drawn(feed, person.player, part + 1, moment)
					if shown == null:
						wrong.parts = "%d has no part %d at tick %d" % [person.player, part + 1, tick]
						continue
					var part_off: float = (shown as Transform3D).origin.distance_to(_truth(person, at, part + 1))
					worst.part = maxf(worst.part, part_off)
					if part_off > PART_METRES and p_case.get("loss", 0.0) == 0.0:
						wrong.parts = "part %d of %d is %.0f mm off at step %d" % [part + 1, person.player, part_off * 1e3, step]
	var share := float(off_frames) / maxi(frames, 1)
	if share > (OFF_SHARE_MOST if p_case.get("loss", 0.0) > 0.0 else 0.0) or worst.seconds > OFF_SECONDS_MOST:
		wrong.place = "off for %.2f%% of the time, up to %.2f s" % [share * 100.0, worst.seconds]
	print("PEOPLE_STEP %-28s %s; %.0f minutes, %.1f packets a second for %d people, root at most %.3f m off and for %.3f%% of the time, parts %.0f mm%s" % [
			p_name, "ok" if wrong.is_empty() else "caught" if p_name.begins_with("control") else "FAIL", minutes, worst.packets / (minutes * 60.0),
			PEOPLE, worst.off, share * 100.0, worst.part * 1e3, "" if wrong.is_empty() else ": " + "; ".join(wrong.values())])
	return PackedStringArray(wrong.values())


## Where the authority had a track at a tick with its fraction.
static func _truth(p_person: Person, p_tick: float, p_track: int) -> Vector3:
	var whole := floori(p_tick)
	if not p_person.truth.has(whole + 1):
		return p_person.truth[p_person.truth.keys().max()][p_track]
	return (p_person.truth[whole][p_track] as Vector3).lerp(p_person.truth[whole + 1][p_track], p_tick - whole)


static func _step(p_person: Person, p_tick: int, p_random: RandomNumberGenerator) -> void:
	if p_tick >= p_person.walk_until:
		p_person.walk_until = p_tick + p_random.randi_range(16, 160)
		var turn := p_random.randf_range(0.0, TAU)
		var share := 0.0 if p_random.randf() < 0.3 else p_random.randf_range(0.3, 1.0)
		p_person.walk = Vector2i(int(sin(turn) * share * 32767.0), int(cos(turn) * share * 32767.0))
	var root := p_person.root
	root.codes = Packets.velocity_of(p_person.walk)
	root.place = Packets.step_root(root.place, root.codes)
	var at: Array = [EntityPacket.position_metres(root.place)]
	for part in 3:
		var told := p_person.parts[part]
		var seconds := p_tick / 32.0
		var offset := Vector3([0.0, -0.3, 0.3][part] + 0.1 * sin(seconds * 1.7 + part), [1.6, 1.0, 1.1][part] + 0.05 * sin(seconds * 2.9), -0.2 * cos(seconds * 1.1))
		for axis in 3:
			var next := root.place[axis] + roundi(offset[axis] * 1e6)
			told.codes[axis] = clampi(roundi((next - told.place[axis]) * 32767.0 / 1e6), -32767, 32767)
			told.place[axis] = next
		at.append(EntityPacket.position_metres(told.place))
	p_person.truth[p_tick] = at
	p_person.truth.erase(p_tick - 200)


## What the authority says of p_person at p_tick.
static func _told_of(p_person: Person, p_tick: int, p_repeats: int) -> Array:
	var packets := []
	var tracked := p_person.player < 202 + TRACKED
	var keyframe := (p_tick + p_person.player) % KEYFRAME_TICKS == 0
	if keyframe or _is_due(p_person.root, p_tick, 0.0, p_repeats):
		_tell(p_person.root, p_tick)
		packets.append([_avatar(p_person.player, p_person.root, p_tick, 0b1110 if tracked else 0), p_person])
	for part in 3 if tracked else 0:
		var told := p_person.parts[part]
		if keyframe or _is_due(told, p_tick, PART_STEPS_OFF_METRES, p_repeats):
			_tell(told, p_tick)
			packets.append([Packets.encode_part({ player = p_person.player, zone = ZONE, part = part + 1, position_micrometres = told.place.duplicate(),
					velocity_codes = told.codes.duplicate(), rotation_codes = [0, 0, 0] as Array[int], hlc = p_tick << 16, tick = p_tick }), null])
	return packets


static func _is_due(p_told: Told, p_tick: int, p_metres: float, p_repeats: int) -> bool:
	var off := 0.0
	for axis in 3:
		off = maxf(off, absf(p_told.told_place[axis] + p_told.told_step[axis] * (p_tick - p_told.told_tick) - p_told.place[axis]) / 1e6)
	if off > p_metres:
		p_told.again = p_repeats
		return true
	p_told.again -= 1
	return p_told.again >= 0


static func _tell(p_told: Told, p_tick: int) -> void:
	p_told.told_tick = p_tick
	p_told.told_place = p_told.place.duplicate()
	p_told.told_step = Packets.step_root([0, 0, 0], p_told.codes)


static func _avatar(p_player: int, p_root: Told, p_tick: int, p_parts: int) -> PackedByteArray:
	return Packets.encode_avatar({ player = p_player, zone = ZONE, position_micrometres = p_root.place.duplicate(), velocity_codes = p_root.codes.duplicate(),
			hlc = p_tick << 16, tick = p_tick, parts = p_parts, input_tick = 0 })

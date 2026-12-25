# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## People who are sent only when their walk changes are where the authority has them. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/people_step_test.gd
## A scripted authority steps PEOPLE people who walk, turn and stand at random, and tells the client of one in the tick
## in which stepping would go wrong, one and three ticks after it, and once in KEYFRAME_TICKS; the first TRACKED of
## them have a head and hands that move, told by the same rule. This person's own avatar comes in every tick. For
## MINUTES it is asked, with nothing lost and with one packet in twenty lost:
##   exact   each packet that comes, a keyframe or a change, puts the person where the authority has them, to the micrometre;
##   place   the drawn root is where the authority had them at the tick drawn, within NEAR_METRES but for a share of
##           the time of OFF_SHARE_MOST, and never wrong for longer than a keyframe takes to come and be blended in;
##           with nothing lost it is within STEPPED_METRES always, so nobody creeps before they set off;
##   still   a hand held still for ten seconds stays where it is;
##   lost    when the word of a root's change is lost and the parts' is not, the parts are where the authority has them;
##           and when a head's is lost, it is no longer drawn by its last packet HEAD_LATE_TICKS after the root turned;
##   parts   the same of a head and hands, within PART_METRES;
##   there   nobody who did not leave is missing in any frame, and one who left is gone at the word, or after
##           Packets.AVATAR_GONE_AFTER_TICKS when every word of it was lost;
##   stand   when nothing at all comes for five seconds, all stay, and after the first of them nobody moves.
## Controls, each of which must fail: a client that does not step; an authority that repeats nothing; a client that
## takes eight silent ticks for leaving; one that knows no word of leaving; and one that moves
## the parts with the root.
## --minutes=N holds each case to that. people_step_vectors.json, beside this file, is written by --write-vectors=PATH: packets as [player, tick, root in
## micrometres, velocity codes, parts], and places as [player, tick, root in micrometres].

const CubeFeed := preload("res://cube_sandbox/cube_feed.gd")
const EntityPacket := preload("res://cube_sandbox/entity_packet.gd")
const Packets := preload("res://cube_sandbox/player_packets.gd")
const VIEWER := 201
const ZONE := 7777
const TICK_USEC := 31250
const TRAVEL_USEC := 20000
const PEOPLE := 12
const TRACKED := 3
const KEYFRAME_TICKS := 32
const MINUTES := 10.0
const CONTROL_MINUTES := 2.0
const NEAR_METRES := 0.25
const STEPPED_METRES := 0.001
const PART_METRES := 0.02
const PART_STEPS_OFF_METRES := 0.003
const OFF_SHARE_MOST := 0.002
const OFF_SECONDS_MOST := 1.6
const HEAD_LATE_TICKS := 6
const VECTOR_TICKS := 640
const STILL := 203
const CASES := {
	"nothing lost": { minutes = 2.0 }, "one in twenty lost": { loss = 0.05 }, "nothing comes for 5 s": { silence = true, minutes = 0.5 },
	"a still hand": { minutes = 0.6, still = true }, "a still hand, one in twenty": { minutes = 0.6, still = true, loss = 0.05 },
	"a root's change lost": { lose_root = true, minutes = 2.0 }, "a head's packets lost": { lose_head = true, minutes = 2.0 },
	"control: parts by the root": { lose_root = true, by_root = true },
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
	var changed := -1000


class Person extends RefCounted:
	var player := 0
	var walk := Vector2i.ZERO
	var walk_until := 0
	var root := Told.new()
	var parts: Array[Told] = [Told.new(), Told.new(), Told.new()]
	var truth := {} # tick -> [the root and then the parts, in metres]
	var off_since := -1
	var turned := 0
	var left_tick := -1


var _minutes_most := INF


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--minutes="):
			_minutes_most = argument.trim_prefix("--minutes=").to_float()
		if argument.begins_with("--write-vectors="):
			_write_vectors(argument.trim_prefix("--write-vectors="))
			quit()
			return
	var problems := PackedStringArray()
	for name: String in CASES:
		var wrong := _case(name, CASES[name])
		if wrong.is_empty() == name.begins_with("control"):
			problems.append(name)
	print("PEOPLE_STEP_PASS" if problems.is_empty() else "PEOPLE_STEP_FAIL " + ", ".join(problems))
	quit(0 if problems.is_empty() else 1)


## For another stepper of the same people, such as a shader: what the authority sends of everybody in VECTOR_TICKS, and
## where it has them in every seventh tick.
static func _write_vectors(p_path: String) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 7
	var packets := PackedStringArray()
	var places := PackedStringArray()
	for index in PEOPLE:
		var person := Person.new()
		person.player = 202 + index
		person.root.place = [index * 3_000_000, 0, -index * 1_000_000] as Array[int]
		for tick in range(1000, 1000 + VECTOR_TICKS):
			_step(person, tick, random)
			for sent: Array in _told_of(person, tick, true):
				var avatar := Packets.decode_avatar(sent[0])
				if not avatar.is_empty():
					packets.append(JSON.stringify([avatar.player, avatar.tick, avatar.position_micrometres, avatar.velocity_codes, avatar.parts]))
			if tick >= 1000 + KEYFRAME_TICKS and tick % 7 == 0:
				places.append(JSON.stringify([person.player, tick, person.root.place]))
	var file := FileAccess.open(p_path, FileAccess.WRITE)
	file.store_string("{\n\"packets\": [\n%s\n],\n\"places\": [\n%s\n]\n}\n" % [",\n".join(packets), ",\n".join(places)])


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
	minutes = minf(minutes, _minutes_most)
	var ticks := int(minutes * 60.0 * 32.0)
	var tick := 1000
	var now := 5_000_000
	var frames := 0
	var off_frames := 0
	var worst := { off = 0.0, part = 0.0, seconds = 0.0, packets = 0, without = 0 }
	var asked := 0
	var stood := {}
	var about := {}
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
			_step(person, tick, random, p_case.get("still", false) and person.player == STILL and step > 400)
			packets.append_array(_told_of(person, tick, not p_case.get("once", false)))
		for sent: Array in packets:
			worst.packets += 1
			if silent or random.randf() < p_case.get("loss", 0.0) or p_case.get("deaf", false) and Packets.decode_avatar(sent[0]).get("parts", 0) == Packets.PARTS_LEFT:
				continue
			var of := Packets.decode_part(sent[0])
			if p_case.get("lose_root", false) and sent[1] != null and sent[1].root.changed == tick:
				continue
			if p_case.get("lose_head", false) and of.get("part", 0) == 1 and step > 300:
				continue
			feed.receive_datagram(sent[0], now + TRAVEL_USEC)
			if p_case.get("by_root", false) and not of.is_empty() and feed.players.players.has(of.player):
				about[[of.player, of.part]] = EntityPacket.position_metres(of.position_micrometres) - feed.players.root_at(of.player, tick)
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
					var turned: int = person.turned
					if p_case.get("lose_head", false) and part == 0 and step > 300:
						if shown != null and turned > 1301 and tick > turned + HEAD_LATE_TICKS:
							wrong.lost = "%d keeps an old head %d ticks after they turned" % [person.player, tick - turned]
						continue
					if shown == null:
						# With packets lost it may be that the root's word came and the part's did not.
						if p_case.get("loss", 0.0) == 0.0 or p_case.get("still", false) and person.player == STILL and step > 410:
							wrong.parts = "%d has no part %d at tick %d" % [person.player, part + 1, tick]
						worst.without += 1
						continue
					if p_case.get("by_root", false):
						shown = Transform3D(Basis.IDENTITY, drawn + about.get([person.player, part + 1], Vector3.ZERO))
					asked += 1
					var part_off: float = (shown as Transform3D).origin.distance_to(_truth(person, at, part + 1))
					worst.part = maxf(worst.part, part_off)
					if part_off > PART_METRES and p_case.get("loss", 0.0) == 0.0:
						wrong.parts = "part %d of %d is %.0f mm off at step %d" % [part + 1, person.player, part_off * 1e3, step]
	var share := float(off_frames) / maxi(frames, 1)
	if share > (OFF_SHARE_MOST if p_case.get("loss", 0.0) > 0.0 else 0.0) or worst.seconds > OFF_SECONDS_MOST:
		wrong.place = "off for %.2f%% of the time, up to %.2f s" % [share * 100.0, worst.seconds]
	print("PEOPLE_STEP %-28s %s; %.0f minutes, %.1f packets a second for %d people, root at most %.3f m off and for %.3f%% of the time, parts %.0f mm and undrawn %.2f%%%s" % [
			p_name, "ok" if wrong.is_empty() else "caught" if p_name.begins_with("control") else "FAIL", minutes, worst.packets / (minutes * 60.0),
			PEOPLE, worst.off, share * 100.0, worst.part * 1e3, 100.0 * worst.without / maxi(asked, 1), "" if wrong.is_empty() else ": " + "; ".join(wrong.values())])
	return PackedStringArray(wrong.values())


## Where the authority had a track at a tick with its fraction.
static func _truth(p_person: Person, p_tick: float, p_track: int) -> Vector3:
	var whole := floori(p_tick)
	if not p_person.truth.has(whole + 1):
		return p_person.truth[p_person.truth.keys().max()][p_track]
	return (p_person.truth[whole][p_track] as Vector3).lerp(p_person.truth[whole + 1][p_track], p_tick - whole)


static func _step(p_person: Person, p_tick: int, p_random: RandomNumberGenerator, p_still := false) -> void:
	if p_still:
		p_person.walk = Vector2i.ZERO
	elif p_tick >= p_person.walk_until:
		p_person.walk_until = p_tick + p_random.randi_range(16, 160)
		var turn := p_random.randf_range(0.0, TAU)
		var share := 0.0 if p_random.randf() < 0.3 else p_random.randf_range(0.3, 1.0)
		p_person.walk = Vector2i(int(sin(turn) * share * 32767.0), int(cos(turn) * share * 32767.0))
	var root := p_person.root
	if root.codes != Packets.velocity_of(p_person.walk):
		p_person.turned = p_tick
	root.codes = Packets.velocity_of(p_person.walk)
	root.place = Packets.step_root(root.place, root.codes)
	var at: Array = [EntityPacket.position_metres(root.place)]
	for part in 3:
		var told := p_person.parts[part]
		var seconds := p_tick / 32.0 if not p_still else 0.0
		var offset := Vector3([0.0, -0.3, 0.3][part] + 0.1 * sin(seconds * 1.7 + part), [1.6, 1.0, 1.1][part] + 0.05 * sin(seconds * 2.9), -0.2 * cos(seconds * 1.1))
		for axis in 3:
			var next := root.place[axis] + roundi(offset[axis] * 1e6)
			told.codes[axis] = clampi(roundi((next - told.place[axis]) * 32767.0 / 1e6), -32767, 32767)
			told.place[axis] = next
		at.append(EntityPacket.position_metres(told.place))
	p_person.truth[p_tick] = at
	p_person.truth.erase(p_tick - 200)


## What the authority says of p_person at p_tick.
static func _told_of(p_person: Person, p_tick: int, p_repeats: bool) -> Array:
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


static func _is_due(p_told: Told, p_tick: int, p_metres: float, p_repeats: bool) -> bool:
	var off := 0.0
	for axis in 3:
		off = maxf(off, absf(p_told.told_place[axis] + p_told.told_step[axis] * (p_tick - p_told.told_tick) - p_told.place[axis]) / 1e6)
	if off > p_metres:
		p_told.changed = p_tick if p_repeats else -1000
		return true
	return p_told.changed + 1 == p_tick or p_told.changed + 3 == p_tick


static func _tell(p_told: Told, p_tick: int) -> void:
	p_told.told_tick = p_tick
	p_told.told_place = p_told.place.duplicate()
	p_told.told_step = Packets.step_root([0, 0, 0], p_told.codes)


static func _avatar(p_player: int, p_root: Told, p_tick: int, p_parts: int) -> PackedByteArray:
	return Packets.encode_avatar({ player = p_player, zone = ZONE, position_micrometres = p_root.place.duplicate(), velocity_codes = p_root.codes.duplicate(),
			hlc = p_tick << 16, tick = p_tick, parts = p_parts, input_tick = 0 })

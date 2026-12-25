# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Everybody on an island is drawn, however far away. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/people_far_test.gd [-- --avatar=PATH]
## A feeder sends people as the authority does: when their walk changes, one and three ticks after that and once in 32
## ticks; to 50 m (kept to 52) with their parts. How soon one change may come after another goes by how far they are: in
## the next tick there, in the second one to 200 m, and beyond in the eighth. Some stand or walk about a square at one distance
## between 1 and 900 m; others walk out and back over 50 m and over 200 m; and some are taken over by another island.
## In every frame, from the first packet of a person on, it requires:
##   there    a body, whole or coarse: the longest time without one is zero;
##   place    within PLACE_METRES, and a thousandth of how far they are, of where they were at some moment no more than
##            LATE_SECONDS ago;
##   smooth   no step longer than a walk's in that frame, by SMOOTH_METRES more;
##   one      a person whom two islands take over from each other, each with ticks of its own and starting them
##            HAND_OVER_SECONDS behind, stays one body that goes on smoothly, and a late word of the old one is dropped;
##   trunk    the hips no more than TRUNK_METRES from over the root, but for TRUNK_SECONDS: the four ticks in which a
##            part may still come after the root turned, and the fifth of a second to the calm pose;
##   legs     what the legs are told of the walk is no faster than the walk, however the drawing is corrected;
##   posed    unless its packets are kept back, the head no more than POSED_METRES from standing over the root, and never leaping about it.
## The same is asked with one packet in twenty lost, by limits of its own. So it is with the head's
## packets kept back for a second, and for ever. Controls, each of which must fail: a client whose legs
## take a correction for walking; one whose parts go on by
## themselves; a client
## that hides whoever is beyond 52 m; one that takes a second's silence for leaving; one that does not step.

const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const CubeFeed := preload("res://cube_sandbox/cube_feed.gd")
const Packets := preload("res://cube_sandbox/player_packets.gd")
const PeerBodies := preload("res://cube_sandbox/peer_bodies.gd")
const VIEWER := 201
const ZONE := 7777
const TICK_USEC := 31250
const FRAME_USEC := 6944
const RUN_SECONDS := 26.0
const SPEED := 4.0
const LATE_SECONDS := 0.5
const PLACE_METRES := 0.35
const SMOOTH_METRES := 0.06
const POSED_METRES := 0.35
const LEAP_METRES := 0.05
const TRUNK_METRES := 0.25
const TRUNK_SECONDS := 0.33
const GAIT_MOST := 4.2 # full speed is 4 m/s, and a twentieth for rounding
const STANDING := [1.0, 5.0, 20.0, 40.0, 49.0, 53.0, 80.0, 150.0, 199.0, 210.0, 400.0, 900.0]
const WALKING := [8.0, 33.0, 60.0, 120.0, 300.0, 600.0, 899.0]
const CROSSING := [28.0, 50.0, 200.0]
const HAND_OVER_SECONDS := 0.06
const HAND_OVER_EVERY := 5.0
const CASES := {
	"every distance": {}, "packets lost": { loss = 0.05 },
	"head kept back for 1 s": { withheld = 1.0 }, "head kept back for ever": { withheld = 100.0 },
	"control: corrections are walked": { withheld = 100.0, walked = true },
	"control: a part goes alone": { withheld = 100.0, alone = true },
	"control: hidden beyond 52 m": { hides = true }, "control: silence is leaving": { hasty = true },
	"control: not stepped": { not_stepped = true },
}
## With packets lost a change is known up to a keyframe late, and is made good quickly.
const LOST_PLACE_METRES := 2.0
const LOST_SMOOTH_METRES := 0.4


class Person extends RefCounted:
	var player := 0
	var metres := 0.0
	var kind := ""
	var bearing := 0.0
	var stride := 0
	var whole := false
	var first_sent := -1
	var drawn_last := Vector3.INF
	var head_last := Vector3.INF
	var without := 0.0
	var apart := 0.0
	var moved_usec := 0
	var changed := -1000
	var told: Array[int] = [0, 0, 0]
	var told_codes: Array[int] = [0, 0, 0]
	var told_tick := 0
	var told_parts := -1
	var told_zone := 0
	var islands := 0 # how many times another island has taken them over

	## Where they are at a moment, in seconds.
	func at(p_seconds: float) -> Vector3:
		var out := Vector3(sin(bearing), 0.0, -cos(bearing))
		var side := Vector3(-out.z, 0.0, out.x)
		match kind:
			"walks", "taken over":
				var along := fposmod(p_seconds * SPEED, 40.0)
				var corner := [Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10), Vector2(0, 0)]
				var edge := int(along / 10.0)
				var place: Vector2 = (corner[edge] as Vector2).lerp(corner[edge + 1], fposmod(along, 10.0) / 10.0)
				return out * (metres + place.x) + side * place.y
			"crosses":
				return out * (metres + 24.0 - absf(48.0 - fposmod(p_seconds * SPEED, 96.0)))
		return out * metres


var _path := AvatarCache.default_avatar()
var _late_word: Array = []


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--avatar="):
			_path = argument.trim_prefix("--avatar=")
	_run.call_deferred()


func _run() -> void:
	var problems := PackedStringArray()
	var only := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--only="):
			only = argument.trim_prefix("--only=")
	var ran := 0
	for name: String in CASES:
		if not only.is_empty() and not name.replace(" ", "_").contains(only):
			continue
		ran += 1
		var bodies: Node3D = PeerBodies.new()
		bodies.avatar_path = _path
		root.add_child(bodies)
		bodies.prepare()
		var found: PackedStringArray = _case(CASES[name], bodies, name)
		bodies.free()
		if found.is_empty() == name.begins_with("control"):
			problems.append(name)
	if ran == 0:
		problems.append("no case is called %s" % only)
	print("PEOPLE_FAR_PASS" if problems.is_empty() else "PEOPLE_FAR_FAIL " + ", ".join(problems))
	quit(0 if problems.is_empty() else 1)


func _case(p_case: Dictionary, p_bodies: Node3D, p_name: String) -> PackedStringArray:
	var feed: RefCounted = CubeFeed.new()
	feed.players.stepping = not p_case.get("not_stepped", false)
	var lossy: bool = p_case.has("loss")
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.global_position = Vector3(0.0, 1.6, 0.0)
	var random := RandomNumberGenerator.new()
	random.seed = 5
	var people: Array[Person] = []
	for kind: Array in [["stands", STANDING], ["walks", WALKING], ["crosses", CROSSING], ["taken over", [6.0, 44.0, 90.0]]]:
		for metres: float in kind[1]:
			var person := Person.new()
			person.player = 202 + people.size()
			person.kind = kind[0]
			person.metres = metres
			person.bearing = people.size() * TAU / 22.0
			people.append(person)
	var wrong := {}
	var worst := { without = 0.0, place = 0.0, late = 0.0, step = 0.0, trunk = 0.0, apart = 0.0, gait = 0.0, head = 0.0, leap = 0.0 }
	var now := 1_000_000
	var tick := 100
	var next_tick := now
	var until := now + int(RUN_SECONDS * 1e6)
	while now < until:
		var delta_usec := FRAME_USEC + random.randi_range(-3000, 3000)
		now += delta_usec
		var delta := delta_usec / 1e6
		while next_tick <= now:
			tick += 1
			feed.receive_datagram(Packets.encode_avatar({ player = VIEWER, zone = ZONE, position_micrometres = [0, 0, 0] as Array[int],
					velocity_codes = [0, 0, 0] as Array[int], hlc = tick << 16, tick = tick, parts = 0, input_tick = 0 }), next_tick)
			for person in people:
				_send(feed, person, tick, next_tick, random.randf() < p_case.get("loss", 0.0), absf(now / 1e6 - 9.0 - p_case.get("withheld", 0.0) * 0.5) < p_case.get("withheld", 0.0) * 0.5)
			next_tick += TICK_USEC
		if p_case.get("hasty", false):
			for player: int in feed.players.players.keys():
				if feed.players.ticks_unheard(player) >= 8:
					feed.players.remove(feed, player)
		feed.players.advance(feed, delta)
		if p_case.get("alone", false):
			feed.players._turned.clear()
		p_bodies.draw(feed, VIEWER, now, camera, delta)
		if p_case.get("walked", false):
			for body: Node3D in p_bodies.bodies.values():
				if body.avatar != null:
					body._walked = {}
		for person in people:
			if person.first_sent < 0:
				continue
			var body: Node3D = p_bodies.bodies.get(person.player)
			var there: bool = p_bodies.is_drawn(person.player) if _path != "none" else body != null
			if p_case.get("hides", false) and body != null and body.metres > 52.0:
				there = false
			if not there:
				person.without += delta
				worst.without = maxf(worst.without, person.without)
				wrong.there = "%s at %.0f m has no body for %.2f s" % [person.player, person.metres, person.without]
				continue
			person.without = 0.0
			# One that is moved in every fourth frame may be that much behind.
			var nearest := INF
			var late := 0.0
			for back in range(0, 90):
				var off: float = person.at(now / 1e6 - back * 0.01).distance_to(body.root_place)
				nearest = minf(nearest, off)
			for back in range(0, 90):
				late = back * 0.01
				if person.at(now / 1e6 - late).distance_to(body.root_place) < nearest + 0.05:
					break
			var allowed := (LOST_PLACE_METRES if lossy else PLACE_METRES) + person.metres * 0.001
			if now - person.first_sent > 1_000_000:
				worst.place = maxf(worst.place, nearest)
				if person.kind != "stands":
					worst.late = maxf(worst.late, late)
				if nearest > allowed or late > LATE_SECONDS + person.islands * HAND_OVER_SECONDS:
					wrong.place = "%d at %.0f m is %.2f m from where they were, %.2f s late" % [person.player, person.metres, nearest, late]
				if body.avatar != null and body.avatar.visible:
					var skeleton: Skeleton3D = body.avatar.skeleton
					var trunk: Vector3 = (skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("Hips"))).origin - body.root_place
					worst.trunk = maxf(worst.trunk, Vector2(trunk.x, trunk.z).length())
					var gait: float = body.avatar.frame.velocity.length()
					worst.gait = maxf(worst.gait, gait if now - person.first_sent > 1_000_000 else 0.0)
					if worst.gait > GAIT_MOST:
						wrong.legs = "the legs of %d at %.0f m are told of %.1f m/s" % [person.player, person.metres, worst.gait]
					person.apart = person.apart + delta if Vector2(trunk.x, trunk.z).length() > TRUNK_METRES else 0.0
					worst.apart = maxf(worst.apart, person.apart)
					if person.apart > TRUNK_SECONDS and person.apart >= worst.apart:
						wrong.trunk = "%d at %.0f m has their hips off their root for %.2f s" % [person.player, person.metres, person.apart]
				if person.drawn_last.is_finite():
					var step := person.drawn_last.distance_to(body.root_place) - SPEED * 1.3 * (now - person.moved_usec) / 1e6
					worst.step = maxf(worst.step, step)
					if step > (LOST_SMOOTH_METRES if lossy else SMOOTH_METRES) and step >= worst.step:
						wrong.smooth = "%d at %.0f m goes %.2f m too far in a frame, %.1f s in" % [person.player, person.metres, step, now / 1e6]
			var head: Vector3 = body.shown[0].pose.origin - body.root_place
			worst.head = maxf(worst.head, head.distance_to(Vector3.UP * 1.6) if body.measured else 0.0)
			if person.head_last.is_finite():
				worst.leap = maxf(worst.leap, head.distance_to(person.head_last) if body.measured else 0.0)
			if not p_case.has("withheld") and (worst.head > POSED_METRES or worst.leap > LEAP_METRES):
				wrong.posed = "%d at %.0f m has their head %.2f m from standing, leaping %.2f m" % [person.player, person.metres, worst.head, worst.leap]
			if person.drawn_last != body.root_place:
				person.moved_usec = now
			person.drawn_last = body.root_place
			person.head_last = head
	camera.free()
	print("PEOPLE_FAR %-30s %s; without a body %.2f s, %.2f m off, %.2f s late, %.3f m over a step, trunk %.2f m off and for %.2f s, legs at %.1f m/s, head %.2f m off and leaping %.3f m%s" % [p_name,
			"ok" if wrong.is_empty() else "caught" if p_name.begins_with("control") else "FAIL", worst.without, worst.place, worst.late, worst.step,
			worst.trunk, worst.apart, worst.gait, worst.head, worst.leap, "" if wrong.is_empty() else ": " + "; ".join(wrong.values())])
	return PackedStringArray(wrong.values())


func _send(p_feed: RefCounted, p_person: Person, p_tick: int, p_usec: int, p_lost: bool, p_headless := false) -> void:
	var zone := ZONE
	var tick := p_tick
	if p_person.kind == "taken over":
		var islands := int(p_usec / 1e6 / HAND_OVER_EVERY)
		if islands != p_person.islands and p_person.first_sent >= 0:
			# The old island's last word comes after the new one's first.
			_late_word = [p_person.player, p_person.islands]
		p_person.islands = islands
		zone += islands % 2
		tick += 50000 * (islands % 2)
	var moment := p_usec / 1e6 - p_person.islands * HAND_OVER_SECONDS
	var place := p_person.at(moment)
	var before := p_person.at(moment - TICK_USEC / 1e6)
	var metres := place.length()
	p_person.whole = metres < (52.0 if p_person.whole else 50.0)
	p_person.stride = 1 if p_person.whole else 2 if metres < 200.0 else 8
	var codes: Array[int] = []
	var micrometres: Array[int] = []
	for axis in 3:
		codes.append(clampi(roundi((place[axis] - before[axis]) * 32767.0), -32767, 32767))
		micrometres.append(roundi(place[axis] * 1e6))
	var off := 0.0
	for axis in 3:
		off = maxf(off, absf(p_person.told[axis] + Packets.step_root([0, 0, 0], p_person.told_codes)[axis] * (tick - p_person.told_tick) - micrometres[axis]))
	var said_parts := 0b1110 if p_person.whole else 0
	var again := p_person.changed + 1 == p_tick or p_person.changed + 3 == p_tick
	if (off > 300.0 or said_parts != p_person.told_parts or zone != p_person.told_zone) and p_tick >= p_person.changed + p_person.stride:
		p_person.changed = p_tick
		again = true
	var keyframe := (p_tick + p_person.player) % 32 == 0 or p_person.first_sent < 0
	if not keyframe and not again:
		return
	p_person.told.assign(micrometres)
	p_person.told_codes.assign(codes)
	p_person.told_tick = tick
	p_person.told_parts = said_parts
	p_person.told_zone = zone
	if p_lost:
		return
	if p_person.first_sent < 0:
		p_person.first_sent = p_usec
	var said := { player = p_person.player, zone = zone, position_micrometres = micrometres, velocity_codes = codes, hlc = tick << 16, tick = tick }
	p_feed.receive_datagram(Packets.encode_avatar(said.merged({ parts = 0b1110 if p_person.whole else 0, input_tick = 0 })), p_usec)
	if not _late_word.is_empty() and _late_word[0] == p_person.player:
		var old := int(_late_word[1]) % 2
		p_feed.receive_datagram(Packets.encode_avatar(said.merged({ parts = 0, input_tick = 0, zone = ZONE + old, tick = p_tick + 50000 * old }, true)), p_usec)
		_late_word = []
	if not p_person.whole:
		return
	for part in [2, 3] if p_headless else [1, 2, 3]:
		var offset: Vector3 = [Vector3(0.0, 1.6, 0.0), Vector3(-0.3, 1.1, -0.3), Vector3(0.3, 1.1, -0.3)][part - 1]
		var there: Array[int] = []
		for axis in 3:
			there.append(roundi((place + offset)[axis] * 1e6))
		p_feed.receive_datagram(Packets.encode_part(said.merged({ part = part, position_micrometres = there, rotation_codes = [0, 0, 0] as Array[int] }, true)), p_usec)

# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Who the crowd is given by peer_bodies.gd, and where. Run, in client/:
##   godot --headless --path . --script res://tests/crowd/crowd_people_test.gd [-- --avatar=PATH --people=2000]
## It needs no graphics card and says nothing of what is drawn: the crowd here has its books and no drawing. People are
## sent as packets and in every frame it requires:
##   there    everybody has a whole avatar, or is in the crowd and not covered;
##   place    the crowd has them within PLACE_METRES of where they walk, or, under a tracked head, of under the head;
##   near     whoever walks up to the viewer becomes a whole avatar;
##   gone     whoever left, and nobody else, is out of the crowd.
## Controls, each of which must fail: somebody covered whom nothing draws; somebody held at the root and not under the head;
## nobody looked at again once they are calm. It prints what a frame costs the main thread too, on whatever machine it runs.

const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const CubeFeed := preload("res://cube_sandbox/cube_feed.gd")
const Packets := preload("res://cube_sandbox/player_packets.gd")
const PeerBodies := preload("res://cube_sandbox/peer_bodies.gd")
const Crowd := preload("res://crowd/crowd.gd")
const ZONE := 7777
const TICK_USEC := 31250
const FRAME_USEC := 6944
const PLACE_METRES := 0.02
const SPEED := 1.3
const HEAD_OFF := Vector3(0.6, 1.6, 0.2)
enum Kind { STANDS, WALKS, WALKS_UP, HEAD_TRACKED, CHANGES_ISLAND, LEAVES }


## The crowd without its drawing.
class Books extends Crowd:
	func prepare(_baked: PackedStringArray) -> bool:
		bakes.append(RefCounted.new())
		_tall.resize(KINDS_MOST)
		_strides.resize(KINDS_MOST * 16)
		_begin()
		return true

	func _exit_tree() -> void:
		pass


var _path := AvatarCache.default_avatar()
var _many := 2000


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--avatar="):
			_path = argument.trim_prefix("--avatar=")
		elif argument.begins_with("--people="):
			_many = int(argument.trim_prefix("--people="))
	_run.call_deferred()


func _run() -> void:
	var problems := PackedStringArray()
	# A control has to be caught by the one thing it breaks, and by nothing else.
	for case: Array in [["everybody", "", null], ["control: covered by nobody", "covered", "there"], ["control: held at the root", "root", Kind.HEAD_TRACKED],
			["control: calm for ever", "calm", "near"]]:
		var found := _case(case[1], 120)
		print("CROWD_PEOPLE %-28s %s" % [case[0], "ok" if found.is_empty() else ("caught: " if not case[1].is_empty() else "WRONG: ") + "; ".join(found.values())])
		if ",".join(found.keys()) != ("" if case[2] == null else str(case[2])):
			problems.append(case[0])
	if _many > 0:
		_case("", _many, 6.0)
		_case("", _many, 45.0)
	print("CROWD_PEOPLE_PASS" if problems.is_empty() else "CROWD_PEOPLE_FAIL " + ", ".join(problems))
	quit(0 if problems.is_empty() else 1)


func _case(p_fault: String, p_people: int, p_nearest := 0.0) -> Dictionary:
	var timed := p_nearest > 0.0
	var bodies: Node3D = PeerBodies.new()
	bodies.avatar_path = _path
	bodies.crowd_files = "books"
	bodies.crowd_node = Books.new()
	root.add_child(bodies)
	bodies.prepare()
	var wrong := {}
	if bodies.crowd == null:
		return { none = "no crowd: is there an avatar? %s" % _path }
	var crowd: Node3D = bodies.crowd.crowd
	var feed: RefCounted = CubeFeed.new()
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.global_position = Vector3(0.0, 1.6, 0.0)
	var roots: Array = []
	var codes: Array = []
	for who in p_people:
		var place := Vector2.from_angle(who * 2.399963) * (maxf(p_nearest, 6.0) + 110.0 * sqrt((who + 0.5) / p_people))
		var way := Vector2.from_angle(who * 1.7) * SPEED
		match who % Kind.size():
			Kind.STANDS, Kind.LEAVES:
				way = Vector2.ZERO
			Kind.WALKS_UP:
				way = -place.normalized() * SPEED
		if timed and who % Kind.size() == Kind.HEAD_TRACKED:
			way = Vector2.ZERO
		roots.append([roundi(place.x * 1e6), 0, roundi(place.y * 1e6)])
		codes.append(Packets.velocity_of(Vector2i((way / 4.0 * Packets.DIRECTION_FULL).round())))
	var now := 1_000_000
	var tick := 100
	var next_tick := now
	var frames := int((4.0 if timed else 24.0) * 1e6 / FRAME_USEC)
	var times := PackedInt32Array()
	var steps := PackedInt32Array()
	var hears := PackedInt32Array()
	var most_taken := 0
	var first := 0
	var advances := PackedInt32Array()
	var received := 0
	var packets := 0
	var became_near := 0
	var far_at_first := roots.map(func(p_root: Array) -> bool: return Vector2(p_root[0], p_root[2]).length() > 38e6)
	for frame in frames:
		now += FRAME_USEC
		while next_tick <= now:
			tick += 1
			var other_island := int(tick / 160) % 2
			for who in p_people:
				var kind := who % Kind.size()
				if tick > 101:
					roots[who] = Packets.step_root(roots[who], codes[who])
				var left := kind == Kind.LEAVES and tick > 300
				if tick != 101 and (tick + who) % 32 != 0 and not (kind == Kind.LEAVES and tick == 301) and not (kind == Kind.CHANGES_ISLAND and tick % 160 == 0):
					continue
				if left and tick != 301:
					continue
				var zone := ZONE + (other_island if kind == Kind.CHANGES_ISLAND else 0)
				var tracked := kind == Kind.HEAD_TRACKED and not timed
				var said := { player = 300 + who, zone = zone, position_micrometres = roots[who], velocity_codes = codes[who], hlc = tick << 16,
						tick = tick + 50000 * (zone - ZONE), parts = Packets.PARTS_LEFT if left else 0b10 if tracked else 0, input_tick = 0 }
				var bytes := Packets.encode_avatar(said)
				var asked := Time.get_ticks_usec()
				feed.receive_datagram(bytes, next_tick)
				received += Time.get_ticks_usec() - asked
				packets += 1
				if tracked:
					var head: Array[int] = []
					for axis in 3:
						head.append(roots[who][axis] + roundi(HEAD_OFF[axis] * 1e6))
					feed.receive_datagram(Packets.encode_part(said.merged({ part = 1, position_micrometres = head, rotation_codes = [0, 0, 0] as Array[int] }, true)), next_tick)
			next_tick += TICK_USEC
		var before := Time.get_ticks_usec()
		feed.players.advance(feed, FRAME_USEC / 1e6)
		var advanced := Time.get_ticks_usec()
		if p_fault == "calm":
			for body: Node3D in bodies.bodies.values():
				body.metres = 80.0
		crowd.heard_microseconds = 0
		bodies.draw(feed, 1, now, camera, FRAME_USEC / 1e6)
		if timed:
			first = maxi(first, Time.get_ticks_usec() - advanced)
			if frame > 144:
				times.append(Time.get_ticks_usec() - advanced)
				steps.append(crowd.microseconds)
				advances.append(advanced - before)
				most_taken = maxi(most_taken, bodies.crowd.taken)
				hears.append(crowd.heard_microseconds)
			continue
		if p_fault == "covered" and frame > 1000:
			crowd.cover(300 + 114, true) # who stands far off
		for who in p_people:
			var player := 300 + who
			var kind := who % Kind.size()
			var state: Dictionary = feed.players.players.get(player, {})
			if state.is_empty():
				if crowd.is_there(player):
					wrong.gone = "%d left and is still in the crowd" % player
				continue
			var body: Node3D = bodies.bodies.get(player)
			var whole: bool = body != null and body.avatar != null and body.avatar.visible and body.near > 0.0
			if not whole and not crowd.is_drawn(player):
				wrong.there = "%d is drawn by nobody, %.1f s in" % [player, frame * FRAME_USEC / 1e6]
				continue
			became_near += int(whole and kind == Kind.WALKS_UP and frame == frames - 1 and far_at_first[who])
			if whole or frame < 200:
				continue
			var shown: float = feed.players.tick_shown_of(state.zone, now)
			var ticks: float = tick + 50000 * (state.zone - ZONE) - shown
			var step := Packets.step_root([0, 0, 0], codes[who])
			var place := (Vector3(roots[who][0], roots[who][1], roots[who][2]) - Vector3(step[0], step[1], step[2]) * ticks) / 1e6
			if kind == Kind.HEAD_TRACKED:
				place += Vector3(HEAD_OFF.x, 0.0, HEAD_OFF.z)
				if p_fault == "root":
					crowd.hold(player, body.root_place, 0.0, shown)
			var off := place.distance_to(crowd.place_shown(player))
			if off > PLACE_METRES:
				wrong[kind] = "a %s is %.3f m off, %.1f s in" % [Kind.find_key(kind), off, frame * FRAME_USEC / 1e6]
	if timed:
		times.sort()
		steps.sort()
		advances.sort()
		hears.sort()
		print("CROWD_PEOPLE %d people from %.0f m on, %d calm: peer_bodies.draw() takes %.2f ms at the median, %.2f at 95%%, %.2f at most, of a headless run; the crowd's step is %.2f of it and what it hears %.2f, at most %d packets a frame; the longest frame of all, with everybody arriving, %.1f. Besides it, player_feed.gd: advance() %.2f at the median, a packet received %.1f us" % [p_people, p_nearest,
				bodies.crowd.calm.size(), times[times.size() / 2] / 1e3, times[times.size() * 95 / 100] / 1e3, times[-1] / 1e3, steps[steps.size() / 2] / 1e3, hears[hears.size() / 2] / 1e3, most_taken, first / 1e3, advances[advances.size() / 2] / 1e3, received / float(packets)])
	elif became_near == 0:
		wrong.near = "nobody who walked up became a whole avatar"
	camera.free()
	bodies.free()
	return wrong

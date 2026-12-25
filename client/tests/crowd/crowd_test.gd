# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends "crowd_view.gd"
## Holds the crowd to what it promises. It needs a graphics card, so a window, which stays off the screen:
##   godot --path . --position -4000,-4000 --script res://tests/crowd/crowd_test.gd -- [--vectors=DIR] [--tapes=DIR] [--only=steps,...]
## The limits were written before the first run.
##   steps      n ticks in one go are step_root taken n times, for every vector of player_vectors.json, in whole
##              micrometres; and the graphics card draws a person of whom nothing was heard for n ticks there, to
##              PLACE_METRES. Control: a step rounded once at the end must differ.
##   everybody  a picture from above of 2,000 people in every frame has something at the place of each, with all mesh
##              levels in use. Control: one person left out must be missed in every frame.
##   near       with 60 people packed within 3 m of somebody, everybody within the least reach of a level has that mesh or a
##              finer one. Control: the same with no least reach.
##   feet       pictures from under the floor of nothing but what is within TOUCH_METRES of it, in which each point says whose
##              it is and where on them: while a foot is down, its sole moves no more than SLIDE_METRES along the floor, for
##              people of every kind of avatar who walk at three paces, turn, stop and go on; and the lower of a
##              person's two soles, which is the one that carries them, is never more than HEIGHT_METRES over the floor or
##              in it, and it is said for how much of the time it is more than half of that. Controls: feet at another
##              pace than the body, feet that are not planted, and people 15 mm over the floor.
##   levels     while one who walks changes from each mesh to the next, seen as large as a headset has them there, a picture
##              of them never changes more from a frame to the next than CHANGE_MOST times as much as before the change.
##              Control: meshes changed at once.

##   eyes       both layers of the one picture for two eyes hold every one of EYES_PEOPLE people, and one 2 m away is as far
##              apart in them as eyes are, to APART_METRES. Controls: the second layer empty, and the first one twice.

const Packets := preload("res://cube_sandbox/player_packets.gd")
const PLACE_METRES := 0.0002
const TOUCH_METRES := 0.005
const SLIDE_METRES := 0.020
const HEIGHT_METRES := 0.010
const HEIGHT_LAYER := 1 << 19
const CHANGE_MOST := 2.5
const APART_METRES := 0.004
const EYES_PEOPLE := 15
const FEET_PIXELS := 1536
const FEET_METRES := 4.5
const FEET_EVERY := 3
const MISSING_REACH_METRES := 0.12

var _vectors := ""
var _only := ""
var _problems := PackedStringArray()


func _run() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--vectors="):
			_vectors = argument.trim_prefix("--vectors=")
		elif argument.begins_with("--only="):
			_only = argument.trim_prefix("--only=")
	_options.across = 20.0
	_options.along = 100.0
	_options.seconds = 20.0
	if not build():
		quit(1)
		return
	for case: Array in [["steps", _steps], ["everybody", _everybody], ["feet", _feet], ["near", _near], ["levels", _levels], ["eyes", _eyes]]:
		if _only.is_empty() or case[0] in _only.split(","):
			await case[1].call()
	print("CROWD_PASS" if _problems.is_empty() else "CROWD_FAIL " + ", ".join(_problems))
	quit(0 if _problems.is_empty() else 1)


func _require(p_holds: bool, p_what: String) -> void:
	print("  %s %s" % ["ok   " if p_holds else "WRONG", p_what])
	if not p_holds:
		_problems.append(p_what)


## Nobody is there, and the next who come are new.
func _clear(p_fault := Crowd.Fault.NONE) -> void:
	for player: int in crowd._slots.keys():
		crowd.leave(player)
	for frame in 100:
		crowd.step(eyes.global_position, { 0: seconds * 32.0 }, 0.01)
		await process_frame
	crowd.control = p_fault


static func _whole(p_list: Array) -> Array:
	return p_list.map(func(p_text: String) -> int: return -0x7fffffffffffffff - 1 if p_text == "-9223372036854775808" else p_text.to_int())


func _steps() -> void:
	var directory := _vectors if not _vectors.is_empty() else ProjectSettings.globalize_path("res://").path_join("../layers/vsekaiCommons/design")
	var vectors: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(directory.path_join("player_vectors.json")))
	var same := 0
	var control_same := 0
	var at_the_end := 0
	var worst := 0.0
	var drawn := 0
	for vector: Dictionary in vectors.steps:
		var codes: Array = vector.velocity.map(func(p_code: float) -> int: return int(p_code))
		var root_um := _whole(vector.root_um)
		for ticks: int in [1, 32, 997]:
			var stepped := root_um.duplicate()
			for tick in ticks:
				stepped = Packets.step_root(stepped, codes)
			if ticks == 1 and stepped != _whole(vector.after_um):
				_problems.append("step_root itself")
			# The world ends where 64 bits do, and a person who gets there stays; at once they would go round it.
			if stepped.any(func(p_place: int) -> bool: return absi(p_place) > 0x7ffffffffffff000 or p_place == -0x7fffffffffffffff - 1):
				at_the_end += 1
				continue
			var at_once := []
			var rounded_last := []
			for axis in 3:
				at_once.append(root_um[axis] + ticks * Packets.tick_micrometres(codes[axis]))
				rounded_last.append(root_um[axis] + Packets._divide_rounded(ticks * codes[axis] * Packets.TICK_FULL_SCALE_MICROMETRES, Packets.DIRECTION_FULL))
			same += int(at_once == stepped)
			control_same += int(rounded_last == stepped)
			if at_once != stepped:
				_problems.append("%s after %d ticks" % [vector.root_um, ticks])
			if root_um.any(func(p_place: int) -> bool: return absi(p_place) > 1_000_000_000_000_000):
				continue
			await _clear()
			crowd.heard(1, root_um, codes, 0)
			var at := Vector3(stepped[0], stepped[1], stepped[2]) / 1e6
			crowd.step(at, { 0: float(ticks) }, 0.0)
			var state := read()
			var slot: int = crowd._slots[1]
			var off := Vector3(state.anchor) - at
			off += Vector3(state.people[slot * 4], state.people[slot * 4 + 1], state.people[slot * 4 + 2])
			worst = maxf(worst, off.length())
			drawn += 1
	print("steps: %d of a vector's root after 1, 32 and 997 ticks, %d at the end of the numbers and left out" % [same, at_the_end])
	_require(same > 20 and worst <= PLACE_METRES and drawn > 10, "at once is the same as tick by tick, and %d drawn are %.4f mm off (limit %.1f)" % [drawn, worst * 1e3, PLACE_METRES * 1e3])
	await _steps_of_the_near()
	_require(control_same < same, "control: rounded once at the end, %d of %d differ" % [same - control_same, same])


## The places that near bodies have in a recorded run of 12 people, whole micrometres of a tick, against where the crowd
## draws the same people from the same packets.
func _steps_of_the_near() -> void:
	var file := "res://tests/cube_sandbox/people_step_vectors.json"
	if not FileAccess.file_exists(file):
		_problems.append("no people_step_vectors.json")
		return
	var vectors: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(file))
	for late: int in [0, 1]:
		await _clear()
		var next := 0
		var packets: Array = vectors.packets
		packets.sort_custom(func(p_one: Array, p_other: Array) -> bool: return p_one[1] < p_other[1])
		var places := {}
		for place: Array in vectors.places:
			places.get_or_add(int(place[1]), []).append(place)
		var ticks: Array = places.keys()
		ticks.sort()
		var worst := 0.0
		var looked := 0
		for tick: int in ticks:
			while next < packets.size() and packets[next][1] <= tick:
				var packet: Array = packets[next]
				crowd.heard(int(packet[0]), _whole(packet[2]), _whole(packet[3]), int(packet[1]) + late)
				next += 1
			var eyes := Vector3(places[tick][0][2][0], 0.0, places[tick][0][2][2]) / 1e6
			# Far longer than an error takes to run out, so that what is left is the place itself.
			crowd.step(eyes, { 0: float(tick) }, 3.0)
			var state := read()
			for place: Array in places[tick]:
				var slot: int = crowd._slots.get(int(place[0]), -1)
				if slot < 0:
					continue
				var drawn := Vector3(state.anchor) + Vector3(state.people[slot * 4], state.people[slot * 4 + 1], state.people[slot * 4 + 2])
				worst = maxf(worst, drawn.distance_to(Vector3(place[2][0], place[2][1], place[2][2]) / 1e6))
				looked += 1
		var what := "%d places of near bodies, at most %.3f mm from where the crowd has them (limit %.1f)" % [looked, worst * 1e3, PLACE_METRES * 1e3]
		_require(looked > 200 and (worst <= PLACE_METRES) == (late == 0), ("control, heard as of a tick later: " if late else "steps: ") + what)


func _flat_view(p_pixels: Vector2i, p_metres_high: float) -> Array:
	var view := SubViewport.new()
	view.size = p_pixels
	view.world_3d = root.find_world_3d()
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var camera := Camera3D.new()
	view.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.size = p_metres_high
	return [view, camera]


func _floor_shown(p_shown: bool) -> void:
	for node in world.get_children():
		if node.get_script() == PuzzleFloor:
			node.visible = p_shown
	crowd._nodes[-1].visible = p_shown


func _everybody() -> void:
	const PIXELS_A_METRE := 20.0
	var made := _flat_view(Vector2i(500, 2160), 108.0)
	var view: SubViewport = made[0]
	made[1].position = Vector3(0.0, 40.0, 0.0)
	made[1].rotation = Vector3(-PI / 2.0, 0.0, 0.0)
	_floor_shown(false)
	for fault: int in [Crowd.Fault.NONE, Crowd.Fault.ONE_LEFT_OUT]:
		await _clear(fault)
		seconds = 0.0
		_next_tick = 0
		var frames := 0
		var frames_missing := 0
		var most_missing := 0
		var fewest_drawn := 1 << 30
		var levels := PackedInt32Array([0, 0, 0, 0, 0])
		for frame in 480:
			advance(FRAME_SECONDS)
			await RenderingServer.frame_post_draw
			if frame < 60:
				continue # they fade in
			var picture := view.get_texture().get_image()
			picture.convert(Image.FORMAT_RGB8)
			var state := read()
			fewest_drawn = mini(fewest_drawn, state.there)
			for level in 5:
				levels[level] = maxi(levels[level], state.counts[level])
			var around := picture.get_pixel(0, 0)
			var missing := 0
			for who in source.people:
				var place: Vector3 = crowd.place_of(who + 1, seconds * 32.0)
				var middle := Vector2(place.x * PIXELS_A_METRE + 250.0, place.z * PIXELS_A_METRE + 1080.0)
				var found := false
				for y in range(floori(middle.y - MISSING_REACH_METRES * PIXELS_A_METRE), floori(middle.y + MISSING_REACH_METRES * PIXELS_A_METRE) + 1):
					for x in range(floori(middle.x - MISSING_REACH_METRES * PIXELS_A_METRE), floori(middle.x + MISSING_REACH_METRES * PIXELS_A_METRE) + 1):
						found = found or not picture.get_pixel(clampi(x, 0, 499), clampi(y, 0, 2159)).is_equal_approx(around)
				missing += int(not found)
			frames += 1
			frames_missing += int(missing > 0)
			most_missing = maxi(most_missing, missing)
		var what := "%d frames of %d people, levels held up to %s: %d frames with somebody missing, at most %d, never fewer than %d in the lists" % [frames,
				source.people, levels, frames_missing, most_missing, fewest_drawn]
		if fault == Crowd.Fault.NONE:
			_require(frames_missing == 0 and fewest_drawn == source.people and levels[0] * levels[1] * levels[2] * levels[3] * levels[4] > 0, "everybody: " + what)
		else:
			_require(frames_missing == frames and most_missing == 1, "control, one left out: " + what)
	_floor_shown(true)
	view.queue_free()


func _near() -> void:
	var none: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]
	for least: Array[float] in [Crowd.LEAST_METRES, none]:
		await _clear()
		crowd.least = least
		for index in 60:
			var place := Vector2.from_angle(index * 2.399963) * 3.0 * sqrt((index + 0.5) / 60.0)
			crowd.heard(index + 1, [roundi(place.x * 1e6), 0, roundi(place.y * 1e6)], [0, 0, 0], 0)
		for frame in 400: # until how far the levels go has settled
			crowd.step(Vector3(0.0, 1.0, 0.0), { 0: frame * FRAME_SECONDS * 32.0 }, FRAME_SECONDS)
			await process_frame
		var state := read()
		var too_coarse := 0
		for player: int in crowd._slots:
			var metres: float = crowd.place_of(player, 0.0).distance_to(Vector3(0.0, 1.0, 0.0))
			var level: int = state.state.decode_s32(crowd._slots[player] * Crowd.PERSON_BYTES + 128)
			for finer in Crowd.LEVELS - 1:
				# A level is kept a little beyond its edge, so that nobody goes back and forth.
				too_coarse += int(level > finer and metres < Crowd.LEAST_METRES[finer] * 0.95)
		var what := "%d of 60 packed people have a coarser mesh than they are close enough for; levels %s" % [too_coarse, state.counts]
		if least == none:
			_require(too_coarse > 0, "control, no least reach: " + what)
		else:
			_require(too_coarse == 0, "near: " + what)
	crowd.least = Crowd.LEAST_METRES


## People each in a lane of their own along z: [player, x, [[from this second, direction, metres a second], ...]].
const WALKERS := [
	[1, -1.8, [[0.0, 0.0, 1.2]]],
	[2, -0.6, [[0.0, 0.0, 0.8]]],
	[3, 0.6, [[0.0, 0.0, 1.45], [1.7, 0.0, 0.0], [3.6, 0.0, 1.0]]],
	[4, 1.6, [[0.0, 0.0, 1.1], [1.5, 0.6, 1.1], [2.1, -0.5, 1.1], [2.9, 0.0, 1.1]]],
]


func _feet() -> void:
	var made := _flat_view(Vector2i(FEET_PIXELS, FEET_PIXELS), FEET_METRES)
	var view: SubViewport = made[0]
	var camera: Camera3D = made[1]
	view.use_hdr_2d = true
	# From under the floor, up through no more than the first millimetres over it.
	camera.position = Vector3(0.0, -1.0, 0.0)
	camera.rotation = Vector3(PI / 2.0, 0.0, 0.0)
	camera.near = 0.9
	camera.far = 1.0 + TOUCH_METRES
	var high := _flat_view(Vector2i(FEET_PIXELS, FEET_PIXELS), FEET_METRES)
	high[0].use_hdr_2d = true
	high[1].transform = camera.transform
	high[1].near = 0.75
	high[1].far = 1.25
	high[1].cull_mask |= HEIGHT_LAYER
	camera.cull_mask &= ~HEIGHT_LAYER
	if not _options.out.is_empty():
		for wait in 3:
			await process_frame
		await RenderingServer.frame_post_draw
		var seen := view.get_texture().get_image()
		seen.convert(Image.FORMAT_RGBAH)
		seen.linear_to_srgb()
		seen.save_png(_options.out.path_join("under_the_floor.png"))
	_floor_shown(false)
	for material: ShaderMaterial in crowd._materials:
		material.set_shader_parameter(&"marks", true)
	for kind in crowd.bakes.size():
		for fault: int in [Crowd.Fault.NONE, Crowd.Fault.WRONG_PACE, Crowd.Fault.UNPLANTED, Crowd.Fault.OVER_THE_FLOOR]:
			if kind > 0 and fault != Crowd.Fault.NONE:
				continue # what the controls prove is of the check, not of an avatar
			await _clear(fault)
			for walker: Array in WALKERS:
				crowd.dress(walker[0], kind)
			var places := {}
			var said := {}
			crowd.heard_microseconds = 0
			for walker: Array in WALKERS:
				places[walker[0]] = [roundi(walker[1] * 1e6), 0, -2_600_000]
			var held := {} # player, side -> { last: cell -> place, off, worst, frames }
			var steps: Array[float] = []
			var heights := PackedFloat64Array()
			var now := 0.0
			var tick := 0
			for frame in int(5.4 * 144.0):
				now = frame * FRAME_SECONDS
				while tick / 32.0 <= now:
					for walker: Array in WALKERS:
						var way: Array = walker[2][0]
						for one: Array in walker[2]:
							if tick / 32.0 >= one[0]:
								way = one
						var direction: Vector2 = Vector2(sin(way[1]), cos(way[1])) * way[2] / 4.0 * Packets.DIRECTION_FULL
						var codes := Packets.velocity_of(Vector2i(direction.round()))
						if tick == 0 or said[walker[0]] != codes or tick % 32 == 0:
							crowd.heard(walker[0], places[walker[0]], codes, tick)
						said[walker[0]] = codes
						places[walker[0]] = Packets.step_root(places[walker[0]], codes)
					tick += 1
				crowd.step(Vector3(0.0, 1.6, 0.0), { 0: now * 32.0 }, FRAME_SECONDS)
				await RenderingServer.frame_post_draw
				if frame % FEET_EVERY == 0 and frame > 45:
					var about := PackedVector3Array()
					for walker: Array in WALKERS:
						about.append(crowd.place_of(walker[0], now * 32.0))
					_follow_soles(view.get_texture().get_image(), camera, about, held, steps)
					_lower_soles(high[0].get_texture().get_image(), about, heights)
			for foot: Dictionary in held.values():
				if foot.frames > 3:
					steps.append(foot.worst)
			steps.sort()
			var worst: float = steps[-1] if not steps.is_empty() else INF
			var median: float = steps[steps.size() / 2] if not steps.is_empty() else INF
			var what := "%s: %d steps, the farthest a sole slid in one %.1f mm, half of them under %.1f mm (limit %.0f)" % ["kind %d" % kind, steps.size(), worst * 1e3, median * 1e3, SLIDE_METRES * 1e3]
			var highest := -INF
			var deepest := INF
			var off := 0
			for height in heights:
				highest = maxf(highest, height)
				deepest = minf(deepest, height)
				off += int(absf(height) > HEIGHT_METRES / 2.0)
			var on_floor := heights.size() > 800 and highest <= HEIGHT_METRES and deepest >= -HEIGHT_METRES
			var how_high := "kind %d: the carrying foot from %.1f mm to %.1f mm over the floor (limit %.0f either way), more than %.0f mm off for %.1f%% of the time, of %d looks" % [
					kind, deepest * 1e3, highest * 1e3, HEIGHT_METRES * 1e3, HEIGHT_METRES * 5e2, 100.0 * off / maxi(heights.size(), 1), heights.size()]
			if fault == Crowd.Fault.NONE:
				_require(on_floor, "heights: " + how_high)
			elif fault == Crowd.Fault.OVER_THE_FLOOR:
				_require(heights.size() > 800 and not on_floor, "control, over the floor: " + how_high)
				continue
			if fault == Crowd.Fault.NONE:
				_require(steps.size() >= 20 and worst <= SLIDE_METRES, "feet: " + what)
			elif fault == Crowd.Fault.WRONG_PACE:
				_require(steps.size() >= 20 and worst > SLIDE_METRES, "control, another pace: " + what)
			else:
				_require(steps.size() >= 20 and worst > SLIDE_METRES, "control, not planted: " + what)
	for material: ShaderMaterial in crowd._materials:
		material.set_shader_parameter(&"marks", false)
	_floor_shown(true)
	view.queue_free()
	high[0].queue_free()


## The part of a picture from under the floor that has the feet of somebody at p_place.
static func _about(p_place: Vector3) -> Rect2i:
	var pixels := FEET_PIXELS / FEET_METRES
	# Seen from below with +X to the right, +Z is up in the picture.
	var middle := Vector2(p_place.x + FEET_METRES / 2.0, FEET_METRES / 2.0 - p_place.z) * pixels
	var half := Vector2(0.45, 0.75) * pixels
	return Rect2i(Vector2i(middle - half), Vector2i(half * 2.0)).intersection(Rect2i(0, 0, FEET_PIXELS, FEET_PIXELS))


## For everybody who is wholly in the picture, how high the lower of their soles is.
func _lower_soles(p_picture: Image, p_about: PackedVector3Array, p_heights: PackedFloat64Array) -> void:
	p_picture.convert(Image.FORMAT_RGBAF)
	for index in p_about.size():
		var part := _about(p_about[index])
		if part.size.y < int(1.4 * FEET_PIXELS / FEET_METRES):
			continue
		var number: float = crowd._slots[WALKERS[index][0]] + 1.0
		var numbers := p_picture.get_region(part).get_data().to_float32_array()
		var least := INF
		for at in range(2, numbers.size(), 4):
			if absf(numbers[at] - number) < 0.1:
				least = minf(least, numbers[at - 2] - 0.25)
		# Nothing of them down there at all is somebody in the air.
		p_heights.append(least if least < INF else 0.25)


## Every pixel says which point of a sole it is. What a sole moved between two pictures is the middle of what the points
## that touch the floor in both have moved, so that a foot which rolls from heel to toe is not taken for one that slides.
func _follow_soles(p_picture: Image, p_camera: Camera3D, p_about: PackedVector3Array, p_held: Dictionary, p_steps: Array[float]) -> void:
	p_picture.convert(Image.FORMAT_RGBAF)
	var right := p_camera.global_basis.x
	var up := p_camera.global_basis.y
	var metre := FEET_METRES / FEET_PIXELS
	var now := {}
	for index in p_about.size():
		var part := _about(p_about[index])
		if not part.has_area():
			continue
		var numbers := p_picture.get_region(part).get_data().to_float32_array()
		# The third number says whose it is, one more than their slot.
		var number: float = crowd._slots[WALKERS[index][0]] + 1.0
		for at in range(2, numbers.size(), 4):
			if absf(numbers[at] - number) > 0.1:
				continue
			var x := (at / 4) % part.size.x + part.position.x
			var y := (at / 4) / part.size.x + part.position.y
			var place := right * ((x + 0.5) * metre - FEET_METRES / 2.0) - up * ((y + 0.5) * metre - FEET_METRES / 2.0)
			var rest := Vector2(numbers[at - 2] - 0.5, numbers[at - 1] - 0.5)
			var foot := Vector2i(index, 1 if rest.x > 0.0 else -1)
			if not now.has(foot):
				now[foot] = {}
			var cell := Vector2i((rest / 0.004).floor())
			var sum: Array = now[foot].get(cell, [0.0, 0.0, 0])
			now[foot][cell] = [sum[0] + place.x, sum[1] + place.z, sum[2] + 1]
	# A few points are a foot that is leaving the floor.
	for foot: Vector2i in now.keys():
		if now[foot].size() < 8:
			now.erase(foot)
	for foot: Vector2i in p_held.keys():
		if not now.has(foot):
			if p_held[foot].frames > 3:
				p_steps.append(p_held[foot].worst)
			p_held.erase(foot)
	for foot: Vector2i in now:
		if not p_held.has(foot):
			p_held[foot] = { last = now[foot], off = Vector2.ZERO, worst = 0.0, frames = 0 }
			continue
		var one: Dictionary = p_held[foot]
		var along := PackedFloat64Array()
		var across := PackedFloat64Array()
		for cell: Vector2i in now[foot]:
			if one.last.has(cell):
				var before: Array = one.last[cell]
				var after: Array = now[foot][cell]
				along.append(after[0] / after[2] - before[0] / before[2])
				across.append(after[1] / after[2] - before[1] / before[2])
		if along.size() >= 6:
			one.off += Vector2(_median(along), _median(across))
			one.worst = maxf(one.worst, one.off.length())
			one.frames += 1
		one.last = now[foot]


func _levels() -> void:
	var pixels_a_radian := TwoEyes.EYE_PIXELS.y / 2.0 / tan(deg_to_rad(TwoEyes.FIELD_DEGREES / 2.0))
	var reaches := Crowd.reaches_of(TwoEyes.EYE_PIXELS.y, [])
	for fault: int in [Crowd.Fault.NONE, Crowd.Fault.AT_ONCE]:
		var worst := 0.0
		var each := PackedStringArray()
		var changes_seen := 0
		for kind in crowd.bakes.size():
			for level in Crowd.LEVELS - 1:
				var metres: float = reaches[level]
				# As many pixels as an eye has for a person there, and only the walk moves in the picture.
				var made := _flat_view(Vector2i(roundi(1.2 / metres * pixels_a_radian), roundi(2.0 / metres * pixels_a_radian)), 2.0)
				var view: SubViewport = made[0]
				view.msaa_3d = Viewport.MSAA_4X
				await _clear(fault)
				crowd.dress(1, kind)
				crowd.heard(1, [0, 0, 0], Packets.velocity_of(Vector2i(0, roundi(1.2 / 4.0 * Packets.DIRECTION_FULL))), 0)
				var last := PackedByteArray()
				var before := PackedFloat64Array()
				var during := PackedFloat64Array()
				var changed_at := -1
				for frame in 420:
					var now := frame * FRAME_SECONDS
					var person := Vector3(0.0, 0.0, 1.2 * now)
					made[1].position = person + Vector3(0.6, 0.0, 0.8) * metres + Vector3.UP * 0.9
					made[1].look_at(person + Vector3.UP * 0.9)
					var far := metres * (1.4 if frame < 200 else 0.6)
					crowd.farthest = reaches.duplicate()
					for other in Crowd.LEVELS - 1:
						crowd.farthest[other] = far if other == level else metres * (0.1 if other < level else 4.0)
					crowd.least = crowd.farthest
					crowd.step(made[1].position, { 0: now * 32.0 }, FRAME_SECONDS)
					await RenderingServer.frame_post_draw
					var picture := view.get_texture().get_image()
					picture.convert(Image.FORMAT_RGB8)
					var bytes := picture.get_data()
					if changed_at < 0 and frame >= 200 and _level_of(crowd._slots[1]) == level + 1:
						changed_at = frame
					if not last.is_empty() and frame > 100:
						var sum := 0
						for index in bytes.size():
							sum += absi(bytes[index] - last[index])
						if frame < 200:
							before.append(sum / float(bytes.size()))
						elif changed_at >= 0 and frame - changed_at < 40:
							during.append(sum / float(bytes.size()))
					last = bytes
				view.queue_free()
				if changed_at < 0 or during.is_empty():
					continue
				changes_seen += 1
				during.sort()
				before.sort()
				# Against the most a frame of the plain walk changes, for a foot in its swing is quicker than one that stands.
				var share := during[-1] / before[int(before.size() * 0.95)]
				worst = maxf(worst, share)
				each.append("%.2f" % share)
		crowd.farthest = []
		crowd.least = Crowd.LEAST_METRES
		var what := "%d changes of mesh, a frame changes at most %.2f times as much as a frame before (limit %.1f): %s" % [changes_seen, worst, CHANGE_MOST, " ".join(each)]
		var all: bool = changes_seen == crowd.bakes.size() * (Crowd.LEVELS - 1)
		if fault == Crowd.Fault.NONE:
			_require(all and worst <= CHANGE_MOST, "levels: " + what)
		else:
			_require(all and worst > CHANGE_MOST, "control, at once: " + what)


func _level_of(p_slot: int) -> int:
	return read().state.decode_s32(p_slot * Crowd.PERSON_BYTES + 128)


func _eyes() -> void:
	await _clear()
	if not eyes.start():
		_require(false, "eyes: two of them")
		return
	eyes.look(Vector3(0.0, 1.2, 0.0))
	# One 2 m away, and fourteen more, no two of whom touch in the picture of either eye.
	var places: Array[Vector3] = [Vector3(0.0, 0.0, -2.0)]
	for index in 7:
		for side: float in [-1.0, 1.0]:
			places.append(Vector3(side * (0.3 + index * 0.105) * 9.0, 0.0, -9.0))
	for index in places.size():
		crowd.heard(index + 1, [roundi(places[index].x * 1e6), 0, roundi(places[index].z * 1e6)], [0, 0, 0], 0)
	_floor_shown(false)
	for frame in 200:
		crowd.step(eyes.global_position, { 0: frame * FRAME_SECONDS * 32.0 }, FRAME_SECONDS, eyes.eyes())
		await process_frame
	await RenderingServer.frame_post_draw
	var pictures: Array[Image] = eyes.pictures()
	_floor_shown(true)
	if pictures.size() != 2:
		_require(false, "eyes: %d layers" % pictures.size())
		return
	var empty := Image.create_empty(pictures[0].get_width(), pictures[0].get_height(), false, pictures[0].get_format())
	empty.fill(pictures[0].get_pixel(0, 0))
	for case: Array in [["eyes", pictures[1], true], ["control, an empty second layer", empty, false], ["control, the first layer twice", pictures[0], false]]:
		var left := _shapes(pictures[0])
		var right := _shapes(case[1])
		var apart := INF
		if not left.is_empty() and not right.is_empty():
			# The largest shape is the one who is near. Its depth is that of a body's middle.
			apart = (left[0].x - right[0].x) * 2.0 * tan(deg_to_rad(TwoEyes.FIELD_DEGREES / 2.0)) / TwoEyes.EYE_PIXELS.y * 2.0
		var good := left.size() == EYES_PEOPLE and right.size() == EYES_PEOPLE and absf(apart - TwoEyes.EYES_APART_METRES) <= APART_METRES
		_require(good == case[2], "%s: %d and %d people of %d, the near one %.1f mm apart for eyes %.0f mm apart" % [case[0], left.size(), right.size(), EYES_PEOPLE,
				apart * 1e3, TwoEyes.EYES_APART_METRES * 1e3])


## The shapes before the plain background, the largest first: middle x, y, and size, in pixels.
func _shapes(p_picture: Image) -> Array[Vector3]:
	var plain := p_picture.get_pixel(0, 0)
	var size := p_picture.get_size() / 2
	var there := BitMap.new()
	there.create(size)
	for y in size.y:
		for x in size.x:
			there.set_bit(x, y, not p_picture.get_pixel(x * 2, y * 2).is_equal_approx(plain))
	var found: Array[Vector3] = []
	var known := PackedByteArray()
	known.resize(size.x * size.y)
	for start in known.size():
		if known[start] != 0 or not there.get_bit(start % size.x, start / size.x):
			continue
		var sum := Vector3.ZERO
		var waiting := PackedInt32Array([start])
		known[start] = 1
		while not waiting.is_empty():
			var at := waiting[-1]
			waiting.resize(waiting.size() - 1)
			var x := at % size.x
			var y := at / size.x
			sum += Vector3(x * 2.0, y * 2.0, 1.0)
			for near_y in range(maxi(y - 1, 0), mini(y + 2, size.y)):
				for near_x in range(maxi(x - 1, 0), mini(x + 2, size.x)):
					var next: int = near_y * size.x + near_x
					if known[next] == 0 and there.get_bit(near_x, near_y):
						known[next] = 1
						waiting.append(next)
		if sum.z > 40.0:
			found.append(Vector3(sum.x / sum.z, sum.y / sum.z, sum.z))
	found.sort_custom(func(p_one: Vector3, p_other: Vector3) -> bool: return p_one.z > p_other.z)
	return found

# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## A picture of the crowd on the PuzzleBoard floor, and what it costs: one or two eyes of 2064 x 2208 at 4x MSAA, two of
## them drawn once from one head by the engine's multiview (two_eyes.gd). The crowd is
## there and not there by turns, so that what else the computer does is taken off. In client/, with a window:
##   godot --path . --script res://tests/crowd/crowd_view.gd -- --people=2000 --across=60 --along=160 --out=DIR [--rounds=8] [--eyes=1]
## The people are a TEST SOURCE's (crowd_source.gd). --avatars=FILE,FILE,... are the kinds of avatar they wear, or else all wear
## the client's own.

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const AvatarRecipe := preload("res://cube_sandbox/avatar_recipe.gd")
const Crowd := preload("res://crowd/crowd.gd")
const Source := preload("crowd_source.gd")
const PuzzleFloor := preload("res://tests/presence_film/puzzle_floor.gd")
const TwoEyes := preload("res://tests/two_eyes.gd")
const FRAME_SECONDS := 1.0 / 144.0
const TURN_FRAMES := 90
const SETTLE_FRAMES := 20

var _options := { people = 2000, across = 60.0, along = 160.0, rounds = 8, seconds = 12.0, out = "", control = 0, height = 1.7, down = 8.0, warm = 3.0, eyes = 2, tapes = "", avatars = "", kept = "user://crowd" }
var crowd: Node3D
var source: RefCounted
var eyes: XROrigin3D
var world := Node3D.new()
var seconds := 0.0
var _next_tick := 0


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		var name_of := argument.trim_prefix("--").get_slice("=", 0)
		if _options.has(name_of):
			_options[name_of] = type_convert(argument.get_slice("=", 1), typeof(_options[name_of]))
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_run.call_deferred()


func advance(p_delta: float) -> void:
	seconds += p_delta
	while _next_tick < source.ticks.size() and _next_tick / 32.0 <= seconds:
		for said: Array in source.ticks[_next_tick]:
			crowd.heard(said[0], said[1], said[2], _next_tick / 32.0)
		_next_tick += 1
	crowd.step(eyes.head_transform().origin, seconds, p_delta, eyes.eyes())


func build() -> bool:
	var before := Time.get_ticks_msec()
	source = Source.new().kept(_options.tapes, _options.people, Vector2(_options.across, _options.along), _options.seconds)
	print("source: %d ms" % (Time.get_ticks_msec() - before))
	root.disable_3d = true
	root.add_child(world)
	eyes = TwoEyes.new()
	root.add_child(eyes)
	eyes.look(Vector3(0.0, _options.height, _options.along * 0.5 - 4.0), Basis(Vector3.RIGHT, -deg_to_rad(_options.down)))
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55.0, 35.0, 0.0)
	light.light_energy = 1.05
	world.add_child(light)
	var surroundings := WorldEnvironment.new()
	surroundings.environment = Environment.new()
	surroundings.environment.background_mode = Environment.BG_COLOR
	surroundings.environment.background_color = Color("c9d3de")
	surroundings.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	surroundings.environment.ambient_light_color = Color(0.6, 0.62, 0.7)
	surroundings.environment.ambient_light_energy = 0.6
	world.add_child(surroundings)
	world.add_child(PuzzleFloor.new().setup(PuzzleFloor.pattern_material(0, 0, Color("8d9095"), Color("b4b7ba")), 0, false, 0.5))
	before = Time.get_ticks_msec()
	crowd = Crowd.new()
	crowd.control = _options.control
	world.add_child(crowd)
	var files: PackedStringArray = _options.avatars.split(",", false) if not _options.avatars.is_empty() else PackedStringArray([AvatarCache.default_avatar()])
	var made: bool = crowd.prepare(files, _read_avatar, _options.kept)
	print("crowd made: %d ms" % (Time.get_ticks_msec() - before))
	for bake in crowd.bakes:
		print("  triangles %s, a walk of %.3f m at %.3f m/s, a jog of %.3f m at %.3f m/s" % [bake.triangles, bake.strides[0], bake.strides[2], bake.strides[1], bake.strides[3]])
	return made and crowd.bakes.size() == files.size()


func _read_avatar(p_file: String) -> Node3D:
	var model := Avatar.load_model(p_file)
	if model == null:
		return null
	world.add_child(model)
	var skeleton: Skeleton3D = model.find_child("GeneralSkeleton", true, false)
	if skeleton != null and skeleton.find_bone("Hair.Root") >= 0:
		AvatarRecipe.apply(model, skeleton, model.find_child("secondary", true, false))
	return model


func _run() -> void:
	if not build() or not eyes.start(_options.eyes == 2):
		quit(1)
		return
	for frame in int(_options.warm * 144.0):
		advance(FRAME_SECONDS)
		await process_frame
	await RenderingServer.frame_post_draw
	var state: Dictionary = read()
	var pictures: Array[Image] = eyes.pictures()
	print("people %d, held %d, in sight %d, within 10 m %d; levels hold %s, reach %s m, %d layers of %s" % [_options.people, state.there, state.drawn,
			_within(state, 10.0), state.counts, state.reach, pictures.size(), pictures[0].get_size()])
	if pictures.size() != _options.eyes:
		print("CROWD_VIEW_FAIL %d pictures for %d eyes" % [pictures.size(), _options.eyes])
		quit(1)
		return
	if not _options.out.is_empty():
		for eye in pictures.size():
			pictures[eye].convert(Image.FORMAT_RGB8)
			pictures[eye].save_png(_options.out.path_join("crowd_%d_eye_%d.png" % [_options.people, eye]))
	await _measure()
	quit()


func read() -> Dictionary:
	var result := [{}]
	RenderingServer.call_on_render_thread(func() -> void: result[0] = crowd.read_back())
	RenderingServer.force_sync()
	return result[0]


func _within(p_state: Dictionary, p_metres: float) -> int:
	var found := 0
	for who in _options.people:
		var at := Vector3(p_state.people[who * 4], p_state.people[who * 4 + 1], p_state.people[who * 4 + 2]) + Vector3(p_state.anchor)
		found += int(Vector2(at.x - eyes.global_position.x, at.z - eyes.global_position.z).length() < p_metres)
	return found


func _measure() -> void:
	var card := [PackedFloat64Array(), PackedFloat64Array()]
	var main := PackedFloat64Array()
	var hearing := PackedFloat64Array()
	var compute := PackedFloat64Array()
	var frames := PackedFloat64Array()
	for turn in _options.rounds * 2:
		var there: bool = turn % 2 == 0
		crowd.visible = there
		var before := Time.get_ticks_usec()
		for frame in TURN_FRAMES:
			crowd.heard_microseconds = 0
			advance(FRAME_SECONDS)
			await process_frame
			var now := Time.get_ticks_usec()
			if frame >= SETTLE_FRAMES:
				card[0 if there else 1].append(eyes.milliseconds())
				if there:
					main.append(crowd.microseconds / 1e3)
					hearing.append(crowd.heard_microseconds / 1e3)
					frames.append((now - before) / 1e3)
			before = now
		compute.append(read().compute_milliseconds)
	print("graphics card, %d of the eyes: with %s ms, without %s ms, the compute pass once a frame %s ms; the crowd %.2f ms by the medians" % [_options.eyes, _of(card[0]), _of(card[1]),
			_of(compute), _median(card[0]) - _median(card[1]) + _median(compute)])
	print("main thread: step %s ms, heard %s ms a frame; whole frames %s ms" % [_of(main), _of(hearing), _of(frames)])


static func _median(p_values: PackedFloat64Array) -> float:
	var sorted := p_values.duplicate()
	sorted.sort()
	return sorted[sorted.size() / 2]


static func _of(p_values: PackedFloat64Array) -> String:
	var sorted := p_values.duplicate()
	sorted.sort()
	return "%.3f (p95 %.3f)" % [sorted[sorted.size() / 2], sorted[int(sorted.size() * 0.95)]]

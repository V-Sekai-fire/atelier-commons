# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## What each other person costs a frame, each a whole avatar that walks and moves head and hands. The desk is never
## quiet, so no time is taken alone: for ROUNDS rounds the scene holds in turn no person, 1, 2, 4 and 8, for a
## second each, and what is reported is the difference a person makes. Then, with eight, one thing at a time is
## switched off, and what is reported is what that saves. Run, in client/, with a window:
##   godot --path . --script res://tests/cube_sandbox/people_cost.gd -- [--avatar=PATH] [--people=8] [--rounds=8] [--split]
## Times are of the main thread: "scene" from the start of the frame to where drawing starts (scripts, modifiers, the
## skeletons), "drawing" what the render server says it prepared and recorded, which leaves out its wait for the
## window: with much on the desk that wait holds every frame to 60 a second, and looked like the cost of names. The graphics card's is of one view the size of two eyes, or, with
## --two-eyes, of two eyes from one transform as a headset has them (tests/two_eyes.gd, which needs its override.cfg).
## The limit is LIMIT_MILLISECONDS a person of the main thread; a frame at 144 a second is 6.94.

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const CubeFeed := preload("res://cube_sandbox/cube_feed.gd")
const PeerBodies := preload("res://cube_sandbox/peer_bodies.gd")
const PlayerOnTick := preload("res://cube_sandbox/player_on_tick.gd")
const PoseSource := preload("res://cube_sandbox/pose_source_scripted.gd")
const ScriptedRelay := preload("scripted_relay.gd")
const VIEWER := 201
const TICK_USEC := 31250
const PHASE_USEC := 1200000
## Of each phase, this much is left out: people fade in, and springs are made anew.
const SETTLE_USEC := 700000
const LIMIT_MILLISECONDS := 0.35
const VIEW_SIZE := Vector2i(4128, 2208)
const TwoEyes := preload("res://tests/two_eyes.gd")
const MODIFIERS := {
	"hair": ["HangingHair"], "springs": ["VRM_internal_skeleton_modifier", "PeerSprings"], "legs": ["Pelvis", "Legs", "Soles"], "arms": ["Arms"],
	"every modifier": ["VRM_internal_skeleton_modifier", "PeerSprings", "Pelvis", "Legs", "Soles", "Arms", "PersonPose"],
}

var _people := 8
var _rounds := 8
var _split := false
var _parts_to_switch: Array = MODIFIERS.keys() + ["following", "blend shapes", "shadows", "outlines", "nameplates", "blended names", "names' edges", "blended hair", "being seen"]
var _relay: RefCounted = ScriptedRelay.new()
var _feed: RefCounted = CubeFeed.new()
var _bodies: Node3D = PeerBodies.new()
var _senders := {}
var _camera := Camera3D.new()
var _view: Viewport = SubViewport.new()
var _eyes: XROrigin3D
var _light := DirectionalLight3D.new()
var _phases: Array = [] # [people, what is off]
var _phase := -1
var _phase_from := 0
var _next_tick := 0
var _frame_from := 0
var _drawing_from := 0
var _own := 0.0
var _times := {} # "people off" -> {scene, drawing, card, draw}
var _draw_milliseconds := 0.0


func _initialize() -> void:
	_bodies.avatar_path = AvatarCache.default_avatar()
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--avatar="):
			_bodies.avatar_path = argument.trim_prefix("--avatar=")
		elif argument.begins_with("--people="):
			_people = int(argument.trim_prefix("--people="))
		elif argument.begins_with("--rounds="):
			_rounds = int(argument.trim_prefix("--rounds="))
		elif argument.begins_with("--split="):
			_split = true
			_parts_to_switch = argument.trim_prefix("--split=").split(",")
		_split = _split or argument == "--split"
		if argument == "--two-eyes":
			_eyes = TwoEyes.new()
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	if _eyes != null:
		_view.free()
		_view = root
		root.add_child(_eyes)
		_camera.free()
		_camera = _eyes.head
	else:
		_view.size = VIEW_SIZE
		_view.msaa_3d = root.msaa_3d
		(_view as SubViewport).render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(_view)
		_view.add_child(_camera)
	_view.add_child(_bodies)
	_view.add_child(_light)
	_light.shadow_enabled = true
	RenderingServer.viewport_set_measure_render_time(_view.get_viewport_rid(), true)
	process_frame.connect(func() -> void: _frame_from = Time.get_ticks_usec())
	RenderingServer.frame_pre_draw.connect(func() -> void: _drawing_from = Time.get_ticks_usec())
	RenderingServer.frame_post_draw.connect(_note)
	_begin.call_deferred()


func _begin() -> void:
	_bodies.prepare()
	if _eyes == null:
		_camera.look_at_from_position(Vector3(0.0, 1.6, 4.0), Vector3(0.0, 1.0, 0.0))
		_camera.current = true
	elif _eyes.start():
		_eyes.look(Vector3(0.0, 1.6, 4.0), Basis.looking_at(Vector3(0.0, -0.6, -4.0)))
	else:
		print("PEOPLE_COST_NO_RESULT two eyes cannot be drawn")
		quit(3)
		return
	for index in _people:
		var player := 202 + index
		_relay.starts[player] = [(index % 4) * 1_300_000 - 1_950_000, 0, -(index / 4) * 1_500_000]
		var source: Node3D = PoseSource.new().setup("generator:walk_about")
		root.add_child(source)
		source.begin()
		source.camera.current = false
		source.seconds = index * 1.3
		_senders[player] = [source, PlayerOnTick.new()]
	for warm in 2:
		_phases.append([_people, "warm"])
	for round_index in _rounds:
		for count: int in [0, 1, 2, 4, 8]:
			if count <= _people:
				_phases.append([count, ""])
		if _split:
			for off: String in _parts_to_switch:
				_phases.append([_people, off])
				_phases.append([_people, ""])
	_next_tick = Time.get_ticks_usec()
	_next_phase()


func _switch(p_off: String, p_on: bool) -> void:
	_light.shadow_enabled = p_on or p_off != "shadows"
	for body: Node3D in _bodies.bodies.values():
		if body.avatar == null:
			continue
		if MODIFIERS.has(p_off):
			for modifier in body.avatar.skeleton.get_children(true):
				# The add-on's own stepper stays off where the engine steps the springs.
				var replaced: bool = body.avatar.springs != null and modifier.name == &"VRM_internal_skeleton_modifier"
				if modifier is SkeletonModifier3D and String(modifier.name) in MODIFIERS[p_off] and not replaced:
					modifier.active = p_on
		if p_off == "blended names":
			body.nameplate.alpha_cut = Label3D.ALPHA_CUT_DISABLED if p_on else Label3D.ALPHA_CUT_DISCARD
		if p_off == "names' edges":
			body.nameplate.outline_size = 18 if p_on else 0
		if p_off == "nameplates" and not p_on:
			body.nameplate.visible = false
		if p_off == "being seen":
			body.avatar.model.visible = p_on
		if p_off == "blended hair":
			for mesh: MeshInstance3D in body.avatar.model.find_children("*", "MeshInstance3D", true, false):
				for surface in mesh.mesh.get_surface_count():
					var hair := mesh.get_active_material(surface) as BaseMaterial3D
					if hair != null and hair.resource_name == "Mire.Mt.Hair":
						hair.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if p_on else BaseMaterial3D.TRANSPARENCY_DISABLED
		if p_off == "blend shapes" or p_off == "outlines":
			for mesh: MeshInstance3D in body.avatar.model.find_children("*", "MeshInstance3D", true, false):
				if p_off == "blend shapes" and mesh.get_blend_shape_count() > 0:
					mesh.visible = p_on
				elif p_off == "outlines":
					for surface in mesh.mesh.get_surface_count():
						var material := mesh.get_active_material(surface)
						if material != null and material.next_pass != null and not p_on:
							material.set_meta(&"kept_pass", material.next_pass)
							material.next_pass = null
						elif material != null and material.has_meta(&"kept_pass") and p_on:
							material.next_pass = material.get_meta(&"kept_pass")
							material.remove_meta(&"kept_pass")


func _next_phase() -> void:
	if _phase >= 0:
		_switch(_phases[_phase][1], true)
	_phase += 1
	_phase_from = Time.get_ticks_usec()


func _process(p_delta: float) -> bool:
	if _phase < 0:
		return false
	if _phase >= _phases.size():
		_report()
		quit(0)
		return true
	var now := Time.get_ticks_usec()
	var count: int = _phases[_phase][0]
	while _next_tick <= now:
		for player: int in _senders:
			var source: Node3D = _senders[player][0]
			source.sample(TICK_USEC / 1e6, 0)
			for bytes: PackedByteArray in _senders[player][1].due(_next_tick, _relay.zone, player, source, source.global_position):
				_relay.take(player, bytes)
		var sent: Dictionary = _relay.step([VIEWER])
		for bytes: PackedByteArray in sent[VIEWER]:
			_feed.receive_datagram(bytes, _next_tick)
		for player: int in _senders:
			var person: RefCounted = _relay.people[player]
			_senders[player][1].confirm({ tick = _relay.tick, input_tick = person.move.tick, position_micrometres = person.root }, _next_tick)
		_next_tick += TICK_USEC
	for player: int in _feed.players.players.keys():
		if player >= 202 + count:
			_feed.players.remove(_feed, player)
	_own = (Time.get_ticks_usec() - now) / 1e3
	var before := Time.get_ticks_usec()
	_feed.players.advance(_feed, p_delta)
	if _phases[_phase][1] != "following":
		_bodies.draw(_feed, VIEWER, now, _camera, p_delta)
	_draw_milliseconds = (Time.get_ticks_usec() - before) / 1e3
	if not _phases[_phase][1] in ["", "warm"]:
		_switch(_phases[_phase][1], false)
		_own += (Time.get_ticks_usec() - before) / 1e3 - _draw_milliseconds
	if now - _phase_from > PHASE_USEC:
		_next_phase()
	return false


func _note() -> void:
	if _phase < 0 or _phase >= _phases.size() or Time.get_ticks_usec() - _phase_from < SETTLE_USEC or _phases[_phase][1] == "warm":
		return
	var key := "%d %s" % _phases[_phase]
	if not _times.has(key):
		_times[key] = { scene = [], drawing = [], card = [], draw = [] }
	_times[key].scene.append((_drawing_from - _frame_from) / 1e3 - _own)
	_times[key].drawing.append(RenderingServer.get_frame_setup_time_cpu() + RenderingServer.viewport_get_measured_render_time_cpu(_view.get_viewport_rid()))
	_times[key].card.append(RenderingServer.viewport_get_measured_render_time_gpu(_view.get_viewport_rid()))
	_times[key].draw.append(_draw_milliseconds)


static func _at(p_times: Array, p_share: float) -> float:
	var sorted := p_times.duplicate()
	sorted.sort()
	return sorted[int((sorted.size() - 1) * p_share)] if not sorted.is_empty() else 0.0


func _report() -> void:
	print("PEOPLE_COST milliseconds, median and p95, %s, of %s on %s, %d rounds" % ["two eyes from one transform" if _eyes != null else "one wide view",_bodies.avatar_path.get_file(), RenderingServer.get_video_adapter_name(), _rounds])
	for key: String in _times:
		var line := "PEOPLE_COST %-24s %5d frames" % [key, _times[key].scene.size()]
		for what: String in ["scene", "draw", "drawing", "card"]:
			line += "  %s %6.2f %6.2f" % [what, _at(_times[key][what], 0.5), _at(_times[key][what], 0.95)]
		print(line)
	for count: int in [1, 2, 4, 8]:
		if count > _people:
			continue
		var each := {}
		for what: String in ["scene", "drawing", "card"]:
			each[what] = [(_at(_times["%d " % count][what], 0.5) - _at(_times["0 "][what], 0.5)) / count, (_at(_times["%d " % count][what], 0.95) - _at(_times["0 "][what], 0.95)) / count]
		print("PEOPLE_COST a person, of %d: scene %.2f, drawing %.2f, card %.2f at the median; %.2f, %.2f, %.2f at p95; the limit of the main thread is %.2f" % [
				count, each.scene[0], each.drawing[0], each.card[0], each.scene[1], each.drawing[1], each.card[1], LIMIT_MILLISECONDS])
	for key: String in _times:
		var off := key.substr(2)
		if not off.is_empty():
			var whole: Dictionary = _times["%d " % _people]
			print("PEOPLE_COST without %-15s saves a person: scene %5.2f, drawing %5.2f, card %5.2f" % [off,
					(_at(whole.scene, 0.5) - _at(_times[key].scene, 0.5)) / _people, (_at(whole.drawing, 0.5) - _at(_times[key].drawing, 0.5)) / _people,
					(_at(whole.card, 0.5) - _at(_times[key].card, 0.5)) / _people])
	var meshes := 0
	var surfaces := 0
	var shapes := 0
	var bones := 0
	var avatar: Node3D = null
	for body: Node3D in _bodies.bodies.values():
		avatar = body.avatar
	if avatar != null:
		bones = avatar.skeleton.get_bone_count()
		for mesh: MeshInstance3D in avatar.model.find_children("*", "MeshInstance3D", true, false):
			meshes += 1
			surfaces += mesh.mesh.get_surface_count()
			shapes += mesh.get_blend_shape_count()
		print("PEOPLE_COST an avatar is %d bones, %d meshes, %d surfaces, %d blend shapes, %d springs, %d nodes" % [bones, meshes, surfaces, shapes,
				avatar.secondary.spring_bones_internal.size() if avatar.secondary != null else 0, avatar.find_children("*", "", true, false).size()])

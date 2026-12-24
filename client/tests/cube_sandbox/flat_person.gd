# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## A person at a desk, end to end, against a live netphysd: the first client (player 201) is a flat person on the
## desktop pose source, driven only by key and mouse events put through the engine's input, as a person's are; the
## second (player 202) is another person, watching and then taking part. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/flat_person.gd --
##     --gw=https://127.0.0.1:7483/zone --disc=http://127.0.0.1:7484/cert-hash --zone=7777 --party-seed=7
##     [--second=0] [--wear=1 --avatar=PATH --capture=DIR] [--net-delay-ms=N --net-jitter-ms=N --net-loss-percent=N]
## The first person looks round (right-button drag), walks (W), raises both hands (Q, E), looks at a cube so that
## the right hand points at it, grabs it (G), carries it by looking aside, puts it down by letting G go, gives the
## build a Like (L), and has the party's beacon counting down. Each step is required of the first client and, where
## there is something to see, of the second: the body moving, the cube carried, the cube at its recorded place.
## Then the second person takes the placed cube from where it lies, carries it and puts it down, the first seeing
## each, and the first Likes the second's build. One keyboard is one keyboard, so only the first person is driven
## through the input; the second's poses are set. No authority keeps a Like, so the two clients are handed one
## likes.gd between them. A peer is seen as three cubes: nobody's avatar is sent.
## --second=0 is a control: with no second participant every "seen by the second" must fail. --wear=1 has the first
## person wear the avatar; with --capture=DIR and a window, their own view and a spectator's are saved there.
## Prints a FLAT line a step, the times, then FLAT_PERSON_PASS or FLAT_PERSON_FAIL.

const SCENE_PATH := "res://cube_sandbox/cube_sandbox.tscn"
const Desktop := preload("res://cube_sandbox/pose_source_desktop.gd")
const Puppet := preload("puppet_pose_source.gd")
const Likes := preload("res://cube_sandbox/likes.gd")
const Avatar := preload("res://cube_sandbox/avatar.gd")
const EntityPacket := preload("res://cube_sandbox/entity_packet.gd")
const FIRST := 201
const SECOND := 202
const SECOND_BODY := "11,12,13"
const BODY_KEYS: Array[String] = ["7777:14", "7777:15", "7777:16"]
const STEP_SECONDS_MOST := 12.0

var _first: Node
var _second: Node
var _desktop: Node3D
var _puppet: Node3D
var _shared := Likes.new()
var _with_second := true
var _wear := false
var _capture := ""
var _steps: Array[String] = ["connect", "look round", "walk", "raise hands", "point", "grab", "carry", "place", "like", "beacon",
		"second takes it", "second carries it", "second places it", "like the second's", "done"]
var _step := 0
var _step_started_ms := 0
var _problems := PackedStringArray()
var _keys_down := {}
## What the second client was fed at the start of the running step: cube key -> [place, rotation codes].
var _seen_before := {}
var _before := {}
var _cube := ""
var _cube_home := Vector3.ZERO
var _times := {}
var _still_frames := 0
var _carry_frames := 0
var _last_drawn := Vector3.INF
var _second_aim := Transform3D.IDENTITY
var _second_grab_at := Vector3.ZERO
var _captured := false
var _spectator: SubViewport
var _first_view: SubViewport


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument == "--second=0":
			_with_second = false
		elif argument == "--wear=1":
			_wear = true
		elif argument.begins_with("--capture="):
			_capture = argument.trim_prefix("--capture=")
	# Each client has a viewport of its own, as it would have a window of its own.
	_first_view = SubViewport.new()
	_first_view.size = Vector2i(1280, 720)
	_first_view.own_world_3d = true
	_first_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_first_view)
	_first = (load(SCENE_PATH) as PackedScene).instantiate()
	_first_view.add_child(_first)
	_first.set("player", FIRST)
	_first.set("wear_avatar", _wear)
	_first.circle = "Lantern Circle"
	_first.creator_name = "Maker of Lanterns"
	_first.likes = _shared
	if _with_second:
		var viewport := SubViewport.new()
		viewport.size = Vector2i(1280, 720)
		viewport.own_world_3d = true
		root.add_child(viewport)
		_second = (load(SCENE_PATH) as PackedScene).instantiate()
		viewport.add_child(_second)
		_second.set("player", SECOND)
		_second.set("wear_avatar", false)
		_second.circle = "Harbour Circle"
		_second.creator_name = "Rope Walker"
		_second.likes = _shared
	_step_started_ms = Time.get_ticks_msec()


func _key(p_key: Key, p_pressed: bool) -> void:
	if _keys_down.get(p_key, false) == p_pressed:
		return
	_keys_down[p_key] = p_pressed
	var event := InputEventKey.new()
	event.keycode = p_key
	event.physical_keycode = p_key
	event.pressed = p_pressed
	Input.parse_input_event(event)


## A mouse move with the right button held, as a person dragging to look.
func _drag(p_pixels: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.relative = p_pixels
	event.button_mask = MOUSE_BUTTON_MASK_RIGHT
	event.position = Vector2(32, 32)
	# Into the first client's viewport, where its window's events go, and so on to whatever takes unhandled input.
	# (A key is given to Input, whose state the pose source reads, as it reads a real key.)
	_first_view.push_input(event)


func _seconds() -> float:
	return (Time.get_ticks_msec() - _step_started_ms) / 1000.0


func _head() -> Transform3D:
	return _first.person.parts[0].pose


static func _yaw_pitch(p_direction: Vector3) -> Vector2:
	var direction := p_direction.normalized()
	return Vector2(atan2(-direction.x, -direction.z), asin(clampf(direction.y, -1.0, 1.0)))


## Drags the look toward a place, a part of the way each frame; true once the middle of the view is on it.
func _look_at(p_place: Vector3) -> bool:
	var now := _yaw_pitch(-_head().basis.z)
	var wanted := _yaw_pitch(p_place - _head().origin)
	var off := Vector2(wrapf(wanted.x - now.x, -PI, PI), wanted.y - now.y)
	if off.length() < deg_to_rad(0.3):
		return true
	_drag(Vector2(-off.x, -off.y) * 0.5 / Desktop.LOOK_RADIANS_PER_PIXEL)
	return false


func _seen(p_key: String) -> Array:
	if _second == null:
		return []
	var cube: Dictionary = _second.feed.cubes.get(p_key, {})
	return [] if cube.is_empty() else [EntityPacket.position_metres(cube.position_micrometres), cube.rotation_codes, cube.owner]


func _note_seen() -> void:
	_seen_before.clear()
	for key: String in BODY_KEYS + ([_cube] if not _cube.is_empty() else []):
		_seen_before[key] = _seen(key)


## How far the second client has been fed a cube moving since the step began; -1 when it is fed nothing of it.
func _seen_moved(p_key: String) -> float:
	var now := _seen(p_key)
	var before: Array = _seen_before.get(p_key, [])
	if now.is_empty() or before.is_empty():
		return -1.0
	return (now[0] as Vector3).distance_to(before[0])


func _fail(p_what: String) -> void:
	_problems.append("%s: %s" % [_steps[_step], p_what])


func _next(p_line: String) -> void:
	print("FLAT %s: %s" % [_steps[_step], p_line])
	_step += 1
	_step_started_ms = Time.get_ticks_msec()
	_before.clear()
	_note_seen()


func _process(p_delta: float) -> bool:
	if _desktop != null and _first.person != null and _capture_due():
		_capture_views()
	var name := _steps[_step]
	if _seconds() > STEP_SECONDS_MOST and name != "done":
		_fail("not done in %.0f s; the client says \"%s\"" % [STEP_SECONDS_MOST, _first.get_node("Interface/Hud").banner_text()])
		return _finish()
	match name:
		"connect":
			if _desktop == null and not _first.cube_nodes().is_empty():
				_desktop = Desktop.new()
				_first.set_person(_desktop)
			if _second != null and _puppet == null and not _second.cube_nodes().is_empty():
				_second.configuration["body"] = SECOND_BODY
				_puppet = Puppet.new()
				_second.set_person(_puppet)
				_pose_second(Vector3(1.2, 1.6, 0.4), Basis.IDENTITY)
			var held := 0
			if _desktop != null:
				for part in _first.body.parts:
					held += 1 if part.hold.committed else 0
			if held == 3 and (_second == null or (_puppet != null and not _seen(BODY_KEYS[0]).is_empty())) and _seconds() > 2.0:
				_next("the first person's head and hands are held%s" % (", and the second is fed them" if _second != null else ""))
		"look round":
			if not _before.has("yaw"):
				_before["yaw"] = _yaw_pitch(-_head().basis.z).x
			if _seconds() < 0.6:
				_drag(Vector2(360.0 * p_delta, 0.0))
			elif _seconds() > 1.2:
				var turned := absf(wrapf(_yaw_pitch(-_head().basis.z).x - float(_before["yaw"]), -PI, PI))
				var seen_turn: bool = not _seen(BODY_KEYS[0]).is_empty() and _seen(BODY_KEYS[0])[1] != _seen_before[BODY_KEYS[0]][1]
				if turned < 0.3:
					_fail("a right-button drag turned the head %.2f rad" % turned)
				if not seen_turn:
					_fail("the second participant did not see the head turn")
				_next("the head turned %.2f rad; the second %s it turn" % [turned, "saw" if seen_turn else "did NOT see"])
		"walk":
			if not _before.has("at"):
				_before["at"] = _head().origin
			_key(KEY_W, _seconds() < 1.0)
			# The authority brings a held cube to where it is pushed at its own pace, about a metre a second: the second
			# participant is given time to be fed the whole walk.
			if (_seconds() > 2.0 and _seen_moved(BODY_KEYS[0]) >= 0.8) or _seconds() > 6.0:
				var walked := _head().origin.distance_to(_before["at"])
				var seen := _seen_moved(BODY_KEYS[0])
				if walked < 1.0:
					_fail("W walked the head %.2f m" % walked)
				if seen < 0.8:
					_fail("the second participant saw the head move %.2f m" % seen)
				_next("walked %.2f m; the second saw the head move %.2f m" % [walked, seen])
		"raise hands":
			if not _before.has("left"):
				_before["left"] = _first.person.parts[1].pose.origin.y
			_key(KEY_Q, _seconds() < 1.2)
			_key(KEY_E, _seconds() < 1.2)
			if _seconds() > 1.0 and not _before.has("risen"):
				_before["risen"] = _first.person.parts[1].pose.origin.y - float(_before["left"])
				_before["seen"] = minf(_seen_moved(BODY_KEYS[1]), _seen_moved(BODY_KEYS[2]))
			# Saving the views takes long enough to starve a hold of its pushes, so they are saved before anything is held.
			var views_wanted := not _capture.is_empty() and not _captured and DisplayServer.get_name() != "headless"
			if _seconds() > 2.0 and views_wanted and _seconds() < 10.0:
				pass
			elif _seconds() > 2.0:
				if _before["risen"] < 0.3:
					_fail("Q raised the left hand %.2f m" % _before["risen"])
				if _before["seen"] < 0.25:
					_fail("the second participant saw the hands move %.2f m" % _before["seen"])
				_next("the hands rose %.2f m; the second saw them move %.2f m" % [_before["risen"], _before["seen"]])
		"point":
			if _cube.is_empty():
				_cube = _nearest_free_cube()
				if _cube.is_empty():
					_fail("no free cube within 4 m")
					return _finish()
				_note_seen()
			var cube_at: Vector3 = (_first.cube_nodes()[_cube] as Node3D).global_position
			if _look_at(cube_at) and _first.pointed_cube() == _cube:
				_cube_home = cube_at
				_next("looking at %s, %.1f m away, the right hand points at it" % [_cube, _head().origin.distance_to(cube_at)])
			elif _seconds() > 6.0:
				_fail("looking at %s the right hand points at \"%s\"" % [_cube, _first.pointed_cube()])
				return _finish()
		"grab":
			_key(KEY_G, true)
			if _first.held != null and _first.held.committed:
				_times["grab pending ms"] = _seconds() * 1000.0
				_next("G grabbed %s; acknowledged after %.0f ms" % [_cube, _times["grab pending ms"]])
		"carry":
			if _seconds() < 1.0:
				_drag(Vector2(-150.0 * p_delta, 0.0))
			# What the second is drawn of the carried cube, frame by frame, while it is being carried.
			if _second != null and _seconds() > 0.3 and _seconds() < 1.0:
				var drawn: Vector3 = (_second.cube_nodes()[_cube] as Node3D).position
				_carry_frames += 1
				if drawn.is_equal_approx(_last_drawn):
					_still_frames += 1
				_last_drawn = drawn
			if _seconds() > 2.0:
				var seen := _seen_moved(_cube)
				var owner: int = _seen(_cube)[2] if not _seen(_cube).is_empty() else -1
				if _first.held == null:
					_fail("the hold was lost")
				if seen < 0.3 or owner != FIRST:
					_fail("the second participant saw the cube move %.2f m, held by %d" % [seen, owner])
				_next("the second saw the carried cube move %.2f m, and it stood still in %d of %d frames drawn" % [seen, _still_frames, _carry_frames])
		"place":
			# As a person puts a thing down: look back at where it lay, so that it is over the floor there, hold still,
			# and let go. Let go in the air it falls and rolls, and is a placement only when it has come to rest.
			if not _before.has("over") and (_look_at(_cube_home) or _seconds() > 4.0):
				_before["over"] = _seconds()
			if _before.has("over") and _seconds() - float(_before["over"]) > 0.8:
				_key(KEY_G, false)
			if _before.has("over") and _seconds() - float(_before["over"]) > 0.9 and not _before.has("pending"):
				_before["pending"] = _first.pending_placements.has(_cube)
				if not _before["pending"]:
					_fail("letting G go with the hand still started no placement")
			if not _first.placements.is_empty() and _seconds() > 2.5:
				var record: Dictionary = _first.placements[_first.placements.size() - 1]
				var at := EntityPacket.position_metres(record.position_micrometres)
				var seen := _seen(_cube)
				var off := INF if seen.is_empty() or seen[2] != 0 else (seen[0] as Vector3).distance_to(at)
				_times["placement answered ms"] = record.answered_milliseconds
				_times["placement recorded ms"] = record.pending_milliseconds
				if off > 0.05:
					_fail("the second participant is fed the placed cube %.3f m from its recorded place" % off)
				_next("put down: answered after %.0f ms, recorded after %.0f ms; the second is fed it %.3f m from the record" % [
						record.answered_milliseconds, record.pending_milliseconds, off])
		"like":
			var cube_at: Vector3 = (_first.cube_nodes()[_cube] as Node3D).global_position
			if _look_at(cube_at) and _first.pointed_cube() == _cube and not _before.has("pressed"):
				_before["pressed"] = _seconds()
			if _before.has("pressed"):
				_key(KEY_L, _seconds() - float(_before["pressed"]) < 0.3)
				if _seconds() - float(_before["pressed"]) > 0.6:
					var count := _shared.count(_shared.build_on(_cube))
					var label: Label3D = (_first.cube_nodes()[_cube] as Node).get_node_or_null("MadeBy")
					var shown := "" if label == null else label.text.replace("\n", ", ")
					if count != 1 or not shown.contains("1 Like (local)"):
						_fail("after L the build has %d Likes and shows \"%s\"" % [count, shown])
					_next("L gave the build a Like; it shows \"%s\"" % shown)
		"beacon":
			if not _before.has("to move") and _first.party != null and _first.party.period >= 0:
				_before["to move"] = _first.party.seconds_to_move
				_before["at"] = _seconds()
			if _before.has("to move") and _seconds() - float(_before["at"]) > 2.0:
				var counted: float = float(_before["to move"]) - _first.party.seconds_to_move
				# It counts the island's ticks, and this authority ticks slower than the clock: it must go down, or have
				# started again after a move.
				if not (counted > 0.1 or counted < -20.0) or not String(_first.party.label.text).contains("local preview"):
					_fail("the beacon counted %.1f s in 2 s and says \"%s\"" % [counted, _first.party.label.text])
				_next("the beacon says \"%s\" and counted down %.1f s in 2 s" % [String(_first.party.label.text).replace("\n", " | "), counted])
			elif _seconds() > 6.0:
				_fail("no party beacon (run with --party-seed=N)")
				_next("no beacon")
		"second takes it":
			if _second == null:
				_fail("there is no second participant")
				return _finish()
			if not _before.has("aimed"):
				_second_grab_at = _seen(_cube)[0]
				_second_aim = Transform3D(Basis.IDENTITY, _second_grab_at + Vector3(0.4, 0.9, 0.6)).looking_at(_second_grab_at, Vector3.UP)
				_before["aimed"] = true
			_pose_second(_second_aim.origin + Vector3(-0.25, 0.45, 0.4), Basis.IDENTITY, _second_aim)
			_puppet.call("_set_action", &"grab", _seconds() > 0.5)
			if _second.held != null and _second.held.committed and _first.feed.cubes[_cube].owner == SECOND:
				_next("the second person pointed at %s where the first put it and grabbed it; the first is fed it as held by %d" % [_cube, SECOND])
		"second carries it":
			var lift := Vector3(0.0, 0.5, 0.0) * clampf(_seconds() / 1.5, 0.0, 1.0)
			_pose_second(_second_aim.origin + Vector3(-0.25, 0.45, 0.4) + lift, Basis.IDENTITY, Transform3D(_second_aim.basis, _second_aim.origin + lift))
			if _seconds() > 2.5:
				var first_sees: Dictionary = _first.feed.cubes[_cube]
				var moved := EntityPacket.position_metres(first_sees.position_micrometres).distance_to(_second_grab_at)
				if moved < 0.3:
					_fail("the first participant saw the cube the second carries move %.2f m" % moved)
				_next("the first saw the second carry it %.2f m" % moved)
		"second places it":
			var lift := Vector3(0.0, 0.5, 0.0) * clampf(1.0 - _seconds() / 1.5, 0.0, 1.0)
			_pose_second(_second_aim.origin + Vector3(-0.25, 0.45, 0.4) + lift, Basis.IDENTITY, Transform3D(_second_aim.basis, _second_aim.origin + lift))
			_puppet.call("_set_action", &"grab", _seconds() < 2.2)
			if not _second.placements.is_empty() and _seconds() > 4.0:
				var record: Dictionary = _second.placements[_second.placements.size() - 1]
				var first_sees: Dictionary = _first.feed.cubes[_cube]
				var off := EntityPacket.position_metres(first_sees.position_micrometres).distance_to(EntityPacket.position_metres(record.position_micrometres))
				var label: Label3D = (_first.cube_nodes()[_cube] as Node).get_node_or_null("MadeBy")
				var shown := "" if label == null else label.text.replace("\n", ", ")
				if off > 0.05 or first_sees.owner != 0 or not shown.begins_with("Harbour Circle / Rope Walker"):
					_fail("the first is fed the second's placement %.3f m from its record and shows \"%s\"" % [off, shown])
				_next("the second put it down, recorded after %.0f ms; the first is fed it %.3f m from the record and shows \"%s\"" % [
						record.pending_milliseconds, off, shown])
		"like the second's":
			var cube_at: Vector3 = (_first.cube_nodes()[_cube] as Node3D).global_position
			if _look_at(cube_at) and _first.pointed_cube() == _cube and not _before.has("pressed"):
				_before["pressed"] = _seconds()
			if _before.has("pressed"):
				_key(KEY_L, _seconds() - float(_before["pressed"]) < 0.3)
				if _seconds() - float(_before["pressed"]) > 0.8:
					var label: Label3D = (_second.cube_nodes()[_cube] as Node).get_node_or_null("MadeBy")
					var shown := "" if label == null else label.text.replace("\n", ", ")
					if not shown.contains("1 Like (local)"):
						_fail("the second's client shows \"%s\" on its build after the first's Like" % shown)
					_next("the first Liked it with L; the second's client shows \"%s\"" % shown)
		"done":
			return _finish()
	return false


func _nearest_free_cube() -> String:
	var best := ""
	var nearest := 4.0
	for key: String in _first.feed.cubes:
		var cube: Dictionary = _first.feed.cubes[key]
		if cube.owner != 0 or cube.gid >= 11:
			continue
		var distance := (_first.cube_nodes()[key] as Node3D).global_position.distance_to(_head().origin)
		if distance < nearest and distance > 1.2:
			nearest = distance
			best = key
	return best


## The second person: the head at a place in the world, and the right hand at a pose in the world.
func _pose_second(p_head: Vector3, p_turn: Basis, p_right := Transform3D.IDENTITY) -> void:
	var origin: Vector3 = _second.PERSON_ORIGIN
	_puppet.poses[0] = Transform3D(p_turn, p_head - origin)
	_puppet.poses[1] = Transform3D(p_turn, p_head - origin + Vector3(-0.3, -0.5, -0.3))
	var right := p_right if p_right != Transform3D.IDENTITY else Transform3D(p_turn, p_head + Vector3(0.3, -0.5, -0.3))
	_puppet.poses[2] = Transform3D(right.basis, right.origin - origin)


func _capture_due() -> bool:
	return not _capture.is_empty() and not _captured and DisplayServer.get_name() != "headless" and _step >= 3 and (_first.avatar != null or not _wear)


## The first person's own view, and a spectator's of them, saved for a person to look at. The spectator is a second
## camera in the first person's own client: no other client is sent an avatar.
func _capture_views() -> void:
	if _spectator == null:
		_spectator = SubViewport.new()
		_spectator.size = Vector2i(960, 720)
		_spectator.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		_first_view.add_child(_spectator)
		_spectator.own_world_3d = false
		var camera := Camera3D.new()
		_spectator.add_child(camera)
		camera.cull_mask = Avatar.spectator_cull_mask(camera.cull_mask)
		camera.look_at_from_position(_head().origin - _head().basis.z * 1.8 + _head().basis.x * 0.6, _head().origin - Vector3(0.0, 0.3, 0.0))
		_spectator_frames = 0
		return
	_spectator_frames += 1
	if _spectator_frames < 6:
		return
	_captured = true
	DirAccess.make_dir_recursive_absolute(_capture)
	var avatar_name := "no_avatar" if _first.avatar == null else String(_first.configuration.get("avatar", "")).get_file().get_basename()
	_first_view.get_texture().get_image().save_png("%s/%s_own_view.png" % [_capture, avatar_name])
	_spectator.get_texture().get_image().save_png("%s/%s_spectator_view.png" % [_capture, avatar_name])
	print("FLAT views saved to %s as %s_own_view.png and %s_spectator_view.png" % [_capture, avatar_name, avatar_name])


var _spectator_frames := 0


func _finish() -> bool:
	for key: Key in _keys_down.keys():
		_key(key, false)
	var times := PackedStringArray()
	for what: String in _times:
		times.append("%s %.0f" % [what, _times[what]])
	print("FLAT times: %s; while carried the cube stood still in %d of %d frames drawn for the second" % [", ".join(times), _still_frames, _carry_frames])
	print("FLAT_PERSON_PASS" if _problems.is_empty() else "FLAT_PERSON_FAIL %s" % "; ".join(_problems))
	quit(0 if _problems.is_empty() else 1)
	return true

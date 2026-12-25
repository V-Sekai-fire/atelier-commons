# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## One whole client against a server, as it is played (cube_sandbox.tscn, started by its own arguments), which says
## what it is shown of one other person. Run, in client/, with a window for --save, else with --headless:
##   godot --path . --script res://tests/cube_sandbox/presence_client.gd -- --gw=URL --disc=URL --zone=N --player=201
##     --body=1,2,3 --poses=generator:walk_about --watch-person=202 [--seconds=12] [--wait=30] [--save=PICTURE.png]
##     [--record=FILE] [--still] [--stay=S]
## It passes when, for --seconds from the first sight of that person, they are drawn as a body in every second, their
## root moves, and their head and both hands move about the root. --still asks no movement of the root. --save looks
## at that person from in front, and beside it (NAME_eyes.png) through this person's own eyes. --stay keeps this person
## in the world for S seconds after the verdict, so that the other client isn't left alone in its last second. --record writes, a line
## a frame, where this person is and where the other is drawn, for gates/scripts/presence_judge.py.
## A second with fewer than FRAMES_FEWEST frames has no result, neither way; with too few seconds left to judge it says
## PRESENCE_CLIENT_NO_RESULT and exits 3. Every line carries the server's newest tick, the clock two logs share.
## Defects to plant, each of which must fail: --plant=swap-hands draws the other's hands swapped; --plant=swap-names
## gives the other this person's name; --stop-after=S closes this client S seconds after the first sight.

const SCENE := "res://cube_sandbox/cube_sandbox.tscn"
const Avatar := preload("res://cube_sandbox/avatar.gd")
const PlayerFeed := preload("res://cube_sandbox/player_feed.gd")
const SkeletonProbe := preload("res://cube_sandbox/skeleton_probe.gd")
const PARTS := ["head", "left hand", "right hand"]
## In each second, along its path: the root in the world, then each part about the root.
const ROOT_MOVES_METRES := 0.3
const PART_MOVES_METRES: Array[float] = [0.01, 0.05, 0.05]
const PICTURE_AT_SECONDS := 4.0
const FRAMES_FEWEST := 20
const JUDGED_SHARE := 0.6

var _scene: Node3D
var _watched := 0
var _seconds := 12.0
var _wait := 30.0
var _save := ""
var _still := false
var _plant := ""
var _stop_after := -1.0
var _stay := 0.0
var _leaves := 0 # when a verdict was given, and with --stay
var _verdict := 0
var _record: FileAccess
var _started := 0
var _seen := 0
var _second := 0
var _judged := 0
var _path: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _last: Array = [null, null, null, null]
var _nose := Vector3.ZERO
var _absent := {} # what was missing -> frames, this second
var _frames := 0
var _problems := PackedStringArray()
var _probe: Object
var _probed: Node3D
var _bones: Array = []
var _portrait: SubViewport
var _portrait_camera: Camera3D
var _saved := false


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		var value := argument.get_slice("=", 1) if argument.contains("=") else ""
		if argument.begins_with("--watch-person="):
			_watched = int(value)
		elif argument.begins_with("--seconds="):
			_seconds = float(value)
		elif argument.begins_with("--wait="):
			_wait = float(value)
		elif argument.begins_with("--save="):
			_save = argument.trim_prefix("--save=")
		elif argument.begins_with("--record="):
			_record = FileAccess.open(argument.trim_prefix("--record="), FileAccess.WRITE)
		elif argument.begins_with("--plant="):
			_plant = value
		elif argument.begins_with("--stop-after="):
			_stop_after = float(value)
		elif argument.begins_with("--stay="):
			_stay = float(value)
		elif argument == "--still":
			_still = true
	_scene = (load(SCENE) as PackedScene).instantiate()
	root.add_child(_scene)
	_started = Time.get_ticks_msec()
	if not _save.is_empty():
		_portrait = SubViewport.new()
		_portrait.size = Vector2i(960, 960)
		_portrait.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(_portrait)
		_portrait.world_3d = root.find_world_3d()
		_portrait_camera = Camera3D.new()
		_portrait_camera.cull_mask = Avatar.spectator_cull_mask(_portrait_camera.cull_mask)
		_portrait.add_child(_portrait_camera)
		_portrait_camera.current = true


func _process(_delta: float) -> bool:
	if _leaves != 0:
		if Time.get_ticks_msec() < _leaves:
			return false
		quit(_verdict)
		return true
	var peers: Node3D = _scene.peers
	var body: Node3D = peers.bodies.get(_watched)
	if _plant == "swap-hands" and body != null and body.avatar != null and not body.has_meta(&"swapped"):
		body.set_meta(&"swapped", true)
		body.avatar.hand_targets.reverse()
	if _plant == "swap-names" and body != null:
		body.nameplate.text = peers.name_of(_scene.player)
	var now := Time.get_ticks_msec()
	if _seen == 0:
		if body != null and body.parts[0].valid:
			_seen = now
			print("PRESENCE_CLIENT tick %d: %d first sees %d after %.1f s, as \"%s\"" % [_server_tick(), _scene.player, _watched, (now - _started) / 1e3, body.nameplate.text])
		elif now - _started > _wait * 1e3:
			return _end("person %d was never drawn: %d people are on the tick here, this person %s one of them, and %d cubes are drawn" % [
					_watched, _scene.feed.players.players.size(), "is" if _scene.on_tick.up else "is not", _scene.cube_nodes().size()])
	_write(body)
	if _seen == 0:
		return false
	_frames += 1
	_measure(body)
	_photograph(body, (now - _seen) / 1e3)
	if (now - _seen) / 1000 > _second:
		_judge_second()
	if _stop_after >= 0.0 and now - _seen > _stop_after * 1e3:
		print("PRESENCE_CLIENT tick %d: %d stops, as asked" % [_server_tick(), _scene.player])
		quit(0)
		return true
	return _end("") if now - _seen > _seconds * 1e3 else false


func _server_tick() -> int:
	return _scene.feed.last_heartbeat.get("tick", 0)


func _miss(p_what: String) -> void:
	_absent[p_what] = _absent.get(p_what, 0) + 1


func _measure(p_body: Node3D) -> void:
	if p_body == null:
		_miss("the body")
		return
	if p_body.avatar == null or not p_body.avatar.visible:
		_miss("the avatar (markers only)")
	var places: Array = [p_body.root_place, null, null, null]
	for index in 3:
		if p_body.parts[index].valid:
			places[index + 1] = p_body.parts[index].pose.origin - p_body.root_place
		else:
			_miss("the " + PARTS[index])
	for index in 4:
		if places[index] != null and _last[index] != null:
			_path[index] += (places[index] as Vector3).distance_to(_last[index])
		_last[index] = places[index]
	# A head that turns moves too: as far as the tip of its nose.
	if p_body.parts[0].valid:
		var nose: Vector3 = -(p_body.parts[0].pose as Transform3D).basis.z * 0.12
		_path[1] += nose.distance_to(_nose)
		_nose = nose


func _judge_second() -> void:
	_second += 1
	var missing := PackedStringArray()
	for what: String in _absent:
		missing.append("%s was missing in %d of %d frames" % [what, _absent[what], _frames])
	if not _still and _path[0] < ROOT_MOVES_METRES:
		missing.append("the root moved %.2f m" % _path[0])
	for index in 3:
		if _path[index + 1] < PART_MOVES_METRES[index]:
			missing.append("the %s moved %.3f m about the root" % [PARTS[index], _path[index + 1]])
	print("PRESENCE_CLIENT second %d, tick %d: root %.2f m, head %.2f m, left hand %.2f m, right hand %.2f m about it, %d frames%s" % [
			_second, _server_tick(), _path[0], _path[1], _path[2], _path[3], _frames, "" if missing.is_empty() else "  <- " + "; ".join(missing)])
	if _frames < FRAMES_FEWEST:
		print("PRESENCE_CLIENT second %d, tick %d: no result, %d frames" % [_second, _server_tick(), _frames])
	else:
		_judged += 1
		if not missing.is_empty():
			_problems.append("second %d: %s" % [_second, "; ".join(missing)])
	_path = [0.0, 0.0, 0.0, 0.0]
	_absent.clear()
	_frames = 0


func _end(p_why: String) -> bool:
	if not p_why.is_empty():
		_problems.append(p_why)
	if not _save.is_empty() and not _saved:
		_problems.append("no picture was taken")
	if _record != null:
		_record.close()
	if _seen > 0 and _judged < JUDGED_SHARE * _second:
		print("PRESENCE_CLIENT_NO_RESULT tick %d: %d of %d seconds had %d frames or more" % [_server_tick(), _judged, _second, FRAMES_FEWEST])
		return _close(3)
	print("PRESENCE_CLIENT_PASS %d saw %d move for %d s, up to tick %d" % [_scene.player, _watched, _judged, _server_tick()] if _problems.is_empty()
			else "PRESENCE_CLIENT_FAIL tick %d: %s" % [_server_tick(), " | ".join(_problems.slice(0, 5))])
	return _close(0 if _problems.is_empty() else 1)


func _close(p_verdict: int) -> bool:
	_verdict = p_verdict
	if _stay > 0.0:
		_leaves = Time.get_ticks_msec() + int(_stay * 1e3)
		return false
	quit(p_verdict)
	return true


## The other's head and hand bones as they were drawn, or where the parts are when no avatar is.
func _drawn_places(p_body: Node3D) -> Array:
	if p_body.avatar == null:
		return p_body.parts.map(func(p_part: Variant) -> Vector3: return p_part.pose.origin)
	if _probed != p_body.avatar:
		_probed = p_body.avatar
		_bones = []
		_probe = SkeletonProbe.on(p_body.avatar.skeleton)
		_probe.read.connect(func() -> void:
			if is_instance_valid(_probed):
				var skeleton: Skeleton3D = _probed.skeleton
				_bones = [Avatar.HEAD_BONE, Avatar.HAND_BONES[0], Avatar.HAND_BONES[1]].map(func(p_name: String) -> Vector3:
						return skeleton.global_transform * (_probe.poses[skeleton.find_bone(p_name)] as Transform3D).origin))
	return _bones


static func _numbers(p_place: Vector3) -> Array:
	return [snappedf(p_place.x, 1e-5), snappedf(p_place.y, 1e-5), snappedf(p_place.z, 1e-5)]


func _write(p_body: Node3D) -> void:
	if _record == null or _scene.person == null:
		return
	var line := { time = Time.get_unix_time_from_system(), server_tick = _server_tick(), player = _scene.player, own = [], tracked = [], up = _scene.on_tick.up }
	for index in 3:
		line.own.append(_numbers(_scene.person.parts[index].pose.origin))
		line.tracked.append(_scene.person.parts[index].valid)
	if p_body != null:
		line.seen = _watched
		line.name = p_body.nameplate.text
		line.tick_ms = snappedf(_scene.feed.players.tick_seconds(_scene.configuration.zone) * 1e3, 0.01)
		line.buffer_ms = snappedf(_scene.feed.players.buffer.delay_seconds * 1e3, 0.1)
		line.drawn = _drawn_places(p_body).map(_numbers)
		line.valid = p_body.parts.map(func(p_part: Variant) -> bool: return p_part.valid)
		line.feet = p_body.foot_places().map(_numbers)
	_record.store_line(JSON.stringify(line))
	_record.flush()


func _photograph(p_body: Node3D, p_seconds: float) -> void:
	if _portrait == null or p_body == null or not p_body.parts[0].valid:
		return
	var head: Transform3D = p_body.parts[0].pose
	var ahead := -head.basis.z
	ahead = Vector3(ahead.x, 0.0, ahead.z).normalized()
	_portrait_camera.look_at_from_position(head.origin + ahead * 2.4 + Vector3(0.5, 0.0, 0.0), head.origin + Vector3.DOWN * 0.65)
	if not _saved and p_seconds > PICTURE_AT_SECONDS:
		_saved = true
		_portrait.get_texture().get_image().save_png(_save)
		root.get_texture().get_image().save_png(_save.get_basename() + "_eyes.png")
		print("PRESENCE_CLIENT pictures ", _save, " and ", _save.get_basename() + "_eyes.png")

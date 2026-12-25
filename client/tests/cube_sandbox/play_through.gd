# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## A scripted participant against a live netphysd: the real scene connects as a desktop run does, grabs a cube,
## carries it, and watches other players' cubes move. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/play_through.gd --
##     --gw=https://127.0.0.1:7483/zone --disc=http://127.0.0.1:7484/cert-hash --zone=7777 --player=201
##     [--watch=101:1] [--watch-seconds=10] [--grab=1] [--connect-seconds=20] [--save=PATH]
## --watch=PLAYER:COUNT[,PLAYER:COUNT]: that many cubes held by that player must each be seen moving in every
## second of the watch. --grab=0 only watches. Prints PLAY_THROUGH_PASS, or PLAY_THROUGH_FAIL with what was
## missing and what the client's banner said, and exits 1.

const SCENE_PATH := "res://cube_sandbox/cube_sandbox.tscn"
const CubeHold := preload("res://cube_sandbox/cube_hold.gd")
const EntityPacket := preload("res://cube_sandbox/entity_packet.gd")
const VIEWPORT_SIZE := Vector2i(1280, 720)
const COMMIT_SECONDS := 5.0
## The carried cube goes round a circle of this radius, once every CARRY_PERIOD_SECONDS.
const CARRY_RADIUS_METRES := 0.25
const CARRY_PERIOD_SECONDS := 4.0
## A watched cube must cover at least this in each second it is watched; a turn counts as TURN_METRES_PER_RADIAN.
const MOVED_METRES_PER_SECOND := 0.02
const TURN_METRES_PER_RADIAN := 0.2
## The carried cube, as the authority feeds it back, must be this near the hand at the end.
const FOLLOW_METRES := 0.3
## The carried cube is drawn this near the hand, whatever the delay to the authority.
const DRAWN_AT_HAND_METRES := 0.001

enum Step { CONNECT, GRAB, COMMIT, WATCH, DONE }

var _scene: Node
var _step := Step.CONNECT
var _step_started_ms := 0
var _watch_seconds := 10.0
var _connect_seconds := 20.0
var _grab := true
var _save_path := ""
## player -> how many of its cubes must move.
var _wanted := {}
## cube key -> {player, last: Vector3, last_turn: Quaternion, seconds: {whole second -> metres covered in it}}
var _watched := {}
var _carry_centre := Vector3.ZERO
var _carried_key := ""
## The carried cube: how long its grab was pending, whether it was drawn as pending then, and the farthest it was
## drawn from the hand while carried.
var _pending_milliseconds := 0.0
var _drawn_pending := false
var _drawn_from_hand_most := 0.0


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--watch-seconds="):
			_watch_seconds = argument.trim_prefix("--watch-seconds=").to_float()
		elif argument.begins_with("--connect-seconds="):
			_connect_seconds = argument.trim_prefix("--connect-seconds=").to_float()
		elif argument.begins_with("--grab="):
			_grab = argument.trim_prefix("--grab=") != "0"
		elif argument.begins_with("--save="):
			_save_path = argument.trim_prefix("--save=")
		elif argument.begins_with("--watch="):
			for pair in argument.trim_prefix("--watch=").split(",", false):
				var parts := pair.split(":")
				_wanted[int(parts[0])] = int(parts[1]) if parts.size() > 1 else 1
	# The headless root window is 64 px whatever is asked, so there the scene runs in a viewport of its own.
	var viewport: Node = root
	if DisplayServer.get_name() == "headless":
		viewport = SubViewport.new()
		viewport.size = VIEWPORT_SIZE
		root.add_child(viewport)
	_scene = (load(SCENE_PATH) as PackedScene).instantiate()
	viewport.add_child(_scene)
	_enter(Step.CONNECT)


func _enter(p_step: Step) -> void:
	_step = p_step
	_step_started_ms = Time.get_ticks_msec()
	# A run that ends with no verdict shows here how far it came.
	print("play_through: %s %s, %.1f s after the engine started" % [Time.get_datetime_string_from_system(true), Step.keys()[p_step], _step_started_ms / 1000.0])


func _seconds_in_step() -> float:
	return (Time.get_ticks_msec() - _step_started_ms) / 1000.0


func _process(_delta: float) -> bool:
	match _step:
		Step.CONNECT:
			if not _scene.cube_nodes().is_empty():
				_enter(Step.GRAB if _grab else Step.WATCH)
			elif _seconds_in_step() >= _connect_seconds:
				_fail(["no cube was drawn in %.0f s" % _connect_seconds])
		Step.GRAB:
			_grab_a_free_cube()
		Step.COMMIT:
			if _scene.held != null and _scene.held.committed:
				_pending_milliseconds = _seconds_in_step() * 1000.0
				_carry_centre = _scene.held.hand + Vector3.UP * 0.5
				_enter(Step.WATCH)
			elif _scene.held == null or _seconds_in_step() >= COMMIT_SECONDS:
				_fail(["the authority did not commit the grab of %s" % _carried_key])
		Step.WATCH:
			_carry()
			_watch()
			if _seconds_in_step() >= _watch_seconds:
				_judge()
	return _step == Step.DONE


## Presses on the free cube nearest the camera, as a pointer would.
func _grab_a_free_cube() -> void:
	var camera: Camera3D = _scene.get_node("Camera")
	var best_key := ""
	var best_distance := INF
	for cube_key: String in _scene.feed.cubes:
		var cube: Dictionary = _scene.feed.cubes[cube_key]
		var node: Node3D = _scene.cube_nodes().get(cube_key)
		if cube.owner != 0 or node == null:
			continue
		var distance := camera.global_position.distance_to(node.global_position)
		if distance < best_distance:
			best_distance = distance
			best_key = cube_key
	if best_key.is_empty():
		if _seconds_in_step() >= COMMIT_SECONDS:
			_fail(["no free cube to grab"])
		return
	var node: Node3D = _scene.cube_nodes()[best_key]
	_scene.call("_grab_at", camera.unproject_position(node.global_position))
	if _scene.held == null:
		_fail(["a press on %s held nothing" % best_key])
		return
	_carried_key = "%d:%d" % [_scene.held.zone, _scene.held.gid]
	var pressed: MeshInstance3D = _scene.cube_nodes()[_carried_key]
	_drawn_pending = is_equal_approx((pressed.material_override as StandardMaterial3D).albedo_color.a, _scene.PENDING_ALPHA)
	_enter(Step.COMMIT)


func _carry() -> void:
	if _scene.held == null:
		return
	var carried: Node3D = _scene.cube_nodes().get(_carried_key)
	if carried != null and _seconds_in_step() > 0.5:
		_drawn_from_hand_most = maxf(_drawn_from_hand_most, carried.position.distance_to(_scene.held.hand))
	var phase := TAU * _seconds_in_step() / CARRY_PERIOD_SECONDS
	_scene.held.hand = _carry_centre + Vector3(cos(phase), 0.0, sin(phase)) * CARRY_RADIUS_METRES


func _watch() -> void:
	var second := int(_seconds_in_step())
	for cube_key: String in _scene.feed.cubes:
		var cube: Dictionary = _scene.feed.cubes[cube_key]
		var position := EntityPacket.position_metres(cube.position_micrometres)
		var turn := EntityPacket.rotation_basis(cube.rotation_codes).get_rotation_quaternion()
		var entry: Dictionary = _watched.get(cube_key, {})
		if entry.is_empty() or entry.player != cube.owner:
			entry = { player = cube.owner, last = position, last_turn = turn, seconds = {} }
			_watched[cube_key] = entry
		entry.seconds[second] = (entry.seconds.get(second, 0.0) + position.distance_to(entry.last)
				+ (entry.last_turn as Quaternion).angle_to(turn) * TURN_METRES_PER_RADIAN)
		entry.last = position
		entry.last_turn = turn


## Whether a watched cube moved in every whole second of the watch.
func _moved_throughout(p_entry: Dictionary) -> bool:
	for second in int(_watch_seconds):
		if p_entry.seconds.get(second, 0.0) < MOVED_METRES_PER_SECOND:
			return false
	return true


func _judge() -> void:
	var problems := PackedStringArray()
	var report := PackedStringArray()
	for player: int in _wanted:
		var moving := 0
		var held := 0
		for cube_key: String in _watched:
			var entry: Dictionary = _watched[cube_key]
			if entry.player != player:
				continue
			held += 1
			if _moved_throughout(entry):
				moving += 1
		report.append("player %d: %d of %d held cubes moved every second" % [player, moving, held])
		if moving < _wanted[player]:
			problems.append("player %d: %d cubes moved for %.0f s, %d wanted (it holds %d)" % [player, moving,
					_watch_seconds, _wanted[player], held])
	if _grab:
		var fed: Dictionary = _scene.feed.cubes.get(_carried_key, {})
		if _scene.held == null:
			problems.append("the hold on %s was lost" % _carried_key)
		elif fed.is_empty() or fed.owner != _scene.player:
			problems.append("the feed does not name this player as the holder of %s" % _carried_key)
		else:
			var gap: float = EntityPacket.position_metres(fed.position_micrometres).distance_to(_scene.held.hand)
			report.append("carried %s: pending %.0f ms and %s as pending; drawn at most %.0f mm from the hand; fed back %.2f m from the hand" % [
					_carried_key, _pending_milliseconds, "drawn" if _drawn_pending else "NOT drawn", _drawn_from_hand_most * 1000.0, gap])
			if not _scene.own_from_feed and _drawn_from_hand_most > DRAWN_AT_HAND_METRES:
				problems.append("the carried cube was drawn %.0f mm from the hand" % (_drawn_from_hand_most * 1000.0))
			if not _drawn_pending:
				problems.append("the grabbed cube was not drawn as pending before the authority answered")
			if gap > FOLLOW_METRES:
				problems.append("the carried cube %s is fed back %.2f m from the hand" % [_carried_key, gap])
		_scene.call("_release")
	if not problems.is_empty():
		_fail(problems)
		return
	if not _save_path.is_empty() and DisplayServer.get_name() != "headless":
		root.get_texture().get_image().save_png(_save_path)
	print("PLAY_THROUGH_PASS player=%d %s" % [_scene.player, "; ".join(report)])
	_enter(Step.DONE)
	quit(0)


func _fail(p_problems: PackedStringArray) -> void:
	print("PLAY_THROUGH_FAIL %s; client says \"%s\"; url=%s" % ["; ".join(p_problems),
			_scene.get_node("Interface/Hud").banner_text(), _scene.configuration.get("url", "")])
	_enter(Step.DONE)
	quit(1)

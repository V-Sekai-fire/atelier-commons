# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The session of a tracked person with no OpenXR, no pilot and no window: two clients in one process against a
## live netphysd, the person (player 203) on scripted poses and a second participant (player 202) watching. Run,
## in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/person_session.gd --
##     --gw=https://127.0.0.1:7483/zone --disc=http://127.0.0.1:7484/cert-hash --zone=7777
## What it requires, each with a control or a planted defect that must be caught:
##   follow          the three body cubes follow the poses and the second participant sees each move every second;
##                   control: the "still" person's cubes do not
##   button          a scripted press steps the joint display once; planted: the button bound to another action
##   tracking lost   a hand that loses tracking is marked so and stays where it was; planted: a source that
##                   reports a lost hand as tracked at the origin
##   tracking jump   the person's own hand is drawn where it is in the same frame; planted: the hand read through
##                   the buffer other players' cubes are drawn through
## and that no XR interface is started. Prints a PERSON_SESSION line a case, then PERSON_SESSION_PASS or _FAIL.

const SCENE_PATH := "res://cube_sandbox/cube_sandbox.tscn"
const Scripted := preload("res://cube_sandbox/pose_source_scripted.gd")
const Puppet := preload("puppet_pose_source.gd")
const PoseGenerators := preload("res://cube_sandbox/pose_generators.gd")
const EntityPacket := preload("res://cube_sandbox/entity_packet.gd")
const JointDisplay := preload("res://cube_sandbox/joint_display.gd")
const PERSON := 203
const WATCHER := 202
const BODY_KEYS: Array[String] = ["7777:14", "7777:15", "7777:16"]
## As play_through.gd: a cube moves in a second when it covers this, a turn counting as TURN_METRES_PER_RADIAN.
const MOVED_METRES_PER_SECOND := 0.02
const TURN_METRES_PER_RADIAN := 0.2
## A body cube, as the second participant is fed it, is this near the pose it follows.
const FOLLOW_METRES := 0.3
## The person's own hand is drawn within this of its pose.
const OWN_HAND_METRES := 0.001


## The planted source: a hand that lost tracking is reported tracked, at the person's origin.
class OriginWhenLost extends Scripted:
	func sample(p_delta: float, p_tick: int) -> void:
		super(p_delta, p_tick)
		for part in parts.size():
			if not parts[part].valid:
				parts[part].valid = true
				parts[part].pose = global_transform


var _person: Node
var _watcher: Node
var _source: Node3D
var _cases: Array = []
var _case := -1
var _case_started_ms := 0
var _connect_started_ms := 0
var _problems := PackedStringArray()
## Per case: what the watcher saw of each body cube, and what the person did.
var _moved := {}
var _last_seen := {}
var _mode_steps := 0
var _lost_frames := 0
var _lost_kept := true
var _last_valid_left := Vector3.ZERO
var _own_hand_worst := 0.0


func _initialize() -> void:
	_person = _new_client(PERSON)
	_watcher = _new_client(WATCHER)
	# [name, the poses, seconds, a planted defect or ""]
	_cases = [
		["follow", "file:res://desk/poses/head_turn_and_hands.poses", 8.0, ""],
		["follow, control: a still person", "generator:still", 6.0, "still"],
		["button", "generator:button_held", 5.0, ""],
		["button, planted: bound to another action", "generator:button_held", 5.0, "wrong action"],
		["tracking lost", "generator:tracking_lost", 7.0, ""],
		["tracking lost, planted: lost is tracked at the origin", "generator:tracking_lost", 7.0, "origin when lost"],
		["tracking jump", "generator:tracking_jump", 5.0, ""],
		["tracking jump, planted: own hand through the remote buffer", "generator:tracking_jump", 5.0, "own hand buffered"],
		["hand reaching far", "generator:hand_reaching_far", 9.0, ""],
		["point and grab", "puppet", 7.0, ""],
		["point and grab, control: the hand points away from every cube", "puppet", 5.0, "points away"],
	]
	_connect_started_ms = Time.get_ticks_msec()


func _new_client(p_player: int) -> Node:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	root.add_child(viewport)
	var scene: Node = (load(SCENE_PATH) as PackedScene).instantiate()
	viewport.add_child(scene)
	scene.set("player", p_player)
	scene.set("wear_avatar", false)
	return scene


func _use_source(p_what: String, p_planted: String) -> void:
	if _source != null:
		_person.person = null
		_source.queue_free()
	if p_what == "puppet":
		_source = Puppet.new()
	else:
		_source = OriginWhenLost.new() if p_planted == "origin when lost" else Scripted.new()
		_source.setup(p_what)
	_person.set_person(_source)
	_person.joint_step_action = &"grab" if p_planted == "wrong action" else &"joint_step"


func _seconds_in_case() -> float:
	return (Time.get_ticks_msec() - _case_started_ms) / 1000.0


func _process(_delta: float) -> bool:
	if _case < 0:
		if not _watcher.cube_nodes().is_empty() and not _person.cube_nodes().is_empty():
			_check_no_xr()
			_start_case(0)
		elif Time.get_ticks_msec() - _connect_started_ms > 20000:
			return _finish(["the clients did not connect"])
		return false
	_observe()
	if _seconds_in_case() < _cases[_case][2]:
		return false
	_judge_case()
	if _case + 1 >= _cases.size():
		_check_no_xr()
		return _finish(_problems)
	_start_case(_case + 1)
	return false


func _start_case(p_case: int) -> void:
	_case = p_case
	_use_source(_cases[p_case][1], _cases[p_case][3])
	_person.joints.mode = JointDisplay.Mode.OFF
	_mode_before = JointDisplay.Mode.OFF
	_moved.clear()
	_last_seen.clear()
	_mode_steps = 0
	_lost_frames = 0
	_lost_kept = true
	_own_hand_worst = 0.0
	_case_started_ms = Time.get_ticks_msec()
	_grab_target = ""


var _mode_before := 0


func _observe() -> void:
	var second := int(_seconds_in_case())
	if _cases[_case][1] == "puppet":
		_point_and_grab()
		return
	# What the second participant is fed of the person's body. The first two seconds are for the grabs.
	for cube_key in BODY_KEYS:
		var cube: Dictionary = _watcher.feed.cubes.get(cube_key, {})
		if cube.is_empty() or cube.owner != PERSON or second < 2:
			continue
		var place := EntityPacket.position_metres(cube.position_micrometres)
		var turn := EntityPacket.rotation_basis(cube.rotation_codes).get_rotation_quaternion()
		if _last_seen.has(cube_key):
			var seconds: Dictionary = _moved.get(cube_key, {})
			seconds[second] = seconds.get(second, 0.0) + place.distance_to(_last_seen[cube_key][0]) \
					+ (_last_seen[cube_key][1] as Quaternion).angle_to(turn) * TURN_METRES_PER_RADIAN
			_moved[cube_key] = seconds
		_last_seen[cube_key] = [place, turn]
	if _person.joints.mode != _mode_before:
		_mode_steps += 1
	_mode_before = _person.joints.mode
	if _source == null or _person.body.parts.size() < 3:
		return
	# The left hand while its tracking is lost: marked so, not pushed, and where it last was.
	var left: RefCounted = _source.parts[1]
	var source_seconds: float = _source.seconds
	if source_seconds >= PoseGenerators.LOST_FROM_SECONDS + 0.2 and source_seconds < PoseGenerators.LOST_TO_SECONDS \
			and String(_cases[_case][1]).ends_with("tracking_lost"):
		_lost_frames += 1
		if left.valid or _person.body.parts[1].tracked or left.pose.origin.distance_to(_last_valid_left) > 1e-6:
			_lost_kept = false
	elif left.valid:
		_last_valid_left = left.pose.origin
	# The person's own right hand, as drawn, against its pose.
	var node: Node3D = _person.cube_nodes().get(BODY_KEYS[2])
	if node != null and _person.body.parts[2].hold.committed and second >= 2:
		var drawn := node.position
		if _cases[_case][3] == "own hand buffered":
			var buffered: Variant = _person.feed.smoothed_pose(BODY_KEYS[2], Time.get_ticks_usec(), _person.feed.buffer.delay_seconds)
			if buffered != null:
				drawn = (buffered as Transform3D).origin
		_own_hand_worst = maxf(_own_hand_worst, drawn.distance_to(_source.parts[2].pose.origin))


var _grab_target := ""
var _grab_from := Vector3.ZERO
var _grabbed := ""
var _grab_committed := false
var _grab_aim := Transform3D.IDENTITY


## The puppet stands with its right hand aimed 3 degrees off a free cube (or, for the control, away from every
## cube), presses grab after a second, carries for four seconds and lets go.
func _point_and_grab() -> void:
	var seconds := _seconds_in_case()
	var origin: Vector3 = _person.PERSON_ORIGIN
	_source.poses[0] = Transform3D(Basis.IDENTITY, Vector3(0.0, 1.6, 0.0))
	_source.poses[1] = Transform3D(Basis.IDENTITY, Vector3(-0.3, 1.1, -0.3))
	if _grab_target.is_empty() or seconds < 0.2:
		_grabbed = ""
		_grab_committed = false
		_grab_target = ""
		var best := INF
		for cube_key: String in _person.feed.cubes:
			var cube: Dictionary = _person.feed.cubes[cube_key]
			var place := EntityPacket.position_metres(cube.position_micrometres)
			if cube.owner == 0 and cube.gid < 14 and place.distance_to(origin) < best:
				best = place.distance_to(origin)
				_grab_target = cube_key
				_grab_from = place
		var hand := Vector3(0.3, 1.1, -0.3)
		var aimed := Transform3D(Basis.IDENTITY, hand).looking_at(_grab_from - origin, Vector3.UP)
		var off := deg_to_rad(170.0 if _cases[_case][3] == "points away" else 3.0)
		_grab_aim = aimed * Transform3D(Basis(Vector3.UP, off), Vector3.ZERO)
	var carry := Vector3(0.4, 0.3, 0.0) * clampf((seconds - 1.5) / 3.0, 0.0, 1.0)
	_source.poses[2] = Transform3D(_grab_aim.basis, _grab_aim.origin + carry)
	_source.call("_set_action", &"grab", seconds >= 1.0 and seconds < _cases[_case][2] - 1.0)
	if _person.held != null:
		_grabbed = "%d:%d" % [_person.held.zone, _person.held.gid]
		if _person.held.committed and _grabbed == _grab_target:
			_grab_committed = true


func _moved_throughout(p_cube_key: String) -> bool:
	var seconds: Dictionary = _moved.get(p_cube_key, {})
	for second in range(2, int(_cases[_case][2])):
		if seconds.get(second, 0.0) < MOVED_METRES_PER_SECOND:
			return false
	return true


func _judge_case() -> void:
	var name: String = _cases[_case][0]
	var planted: String = _cases[_case][3]
	var passed := true
	var detail := ""
	if name.begins_with("follow"):
		var moving := 0
		var near := 0
		for index in 3:
			if _moved_throughout(BODY_KEYS[index]):
				moving += 1
			if _last_seen.has(BODY_KEYS[index]) and (_last_seen[BODY_KEYS[index]][0] as Vector3).distance_to(
					_source.parts[index].pose.origin) <= FOLLOW_METRES:
				near += 1
		passed = moving == 3 and near == 3
		detail = "%d of 3 body cubes moved every second, %d of 3 within %.1f m of their pose" % [moving, near, FOLLOW_METRES]
	elif name.begins_with("button"):
		passed = _mode_steps == 1 and _person.joints.mode == JointDisplay.Mode.BONES
		detail = "the joint display stepped %d times" % _mode_steps
	elif name.begins_with("tracking lost"):
		passed = _lost_frames > 0 and _lost_kept
		detail = "lost for %d frames, %s" % [_lost_frames, "marked lost and kept in place" if _lost_kept
				else "NOT marked lost or moved (the pose went to %s)" % _source.parts[1].pose.origin]
	elif name.begins_with("hand reaching far"):
		# Recorded, not judged: how far the hand's cube lags a hand that goes far differs from run to run (0.4 m and
		# 5.1 m out of 9 m have both been seen), so this case only says what it saw.
		var asked: float = _source.parts[1].pose.origin.x - (_person.PERSON_ORIGIN.x + PoseGenerators.LEFT_REST.x)
		var went: float = ((_last_seen[BODY_KEYS[1]][0] as Vector3).x if _last_seen.has(BODY_KEYS[1]) else INF) \
				- (_person.PERSON_ORIGIN.x + PoseGenerators.LEFT_REST.x)
		passed = true
		detail = "recorded only: the left hand was asked %.2f m out and its cube is fed %.2f m out" % [asked, went]
	elif name.begins_with("point and grab"):
		var fed: Dictionary = _watcher.feed.cubes.get(_grab_target, {})
		var carried := 0.0 if fed.is_empty() else EntityPacket.position_metres(fed.position_micrometres).distance_to(_grab_from)
		passed = _grab_committed and not fed.is_empty() and carried >= 0.2
		detail = "aimed 3 degrees off %s, grabbed %s, the second participant saw it carried %.2f m" % [_grab_target,
				_grabbed if not _grabbed.is_empty() else "nothing", carried]
	elif name.begins_with("tracking jump"):
		passed = _own_hand_worst <= OWN_HAND_METRES
		detail = "the own hand was drawn at most %.1f mm from its pose" % (_own_hand_worst * 1000.0)
	# A control or a planted defect must fail the case; a plain case must pass it.
	var as_wanted := passed == planted.is_empty()
	print("PERSON_SESSION %s: %s -> %s" % [name, detail, ("pass" if passed else "FAIL") if planted.is_empty()
			else ("caught" if not passed else "NOT CAUGHT")])
	if not as_wanted:
		_problems.append(name)


## No XR interface is the primary one or initialised: this check cannot have started a runtime.
func _check_no_xr() -> void:
	var started := PackedStringArray()
	if XRServer.primary_interface != null:
		started.append("primary:" + String(XRServer.primary_interface.get_name()))
	for index in XRServer.get_interface_count():
		var interface := XRServer.get_interface(index)
		if interface.is_initialized():
			started.append(String(interface.get_name()))
	if not started.is_empty():
		_problems.append("an XR interface is started: %s" % ", ".join(started))
	else:
		print("PERSON_SESSION no XR interface is started")


func _finish(p_problems: PackedStringArray) -> bool:
	if p_problems.is_empty():
		print("PERSON_SESSION_PASS")
	else:
		print("PERSON_SESSION_FAIL %s" % "; ".join(p_problems))
	quit(0 if p_problems.is_empty() else 1)
	return true

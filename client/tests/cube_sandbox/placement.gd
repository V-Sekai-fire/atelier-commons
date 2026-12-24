# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Placing, against a live netphysd: two clients in one process, one placing (player 201) and one watching (202).
## Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/placement.gd --
##     --gw=https://127.0.0.1:7483/zone --disc=http://127.0.0.1:7484/cert-hash --zone=7777
## What it requires:
##   three placements   each is pending and drawn see-through from the moment the hand lets go, is recorded only
##                      once the authority has answered and fed the cube back, carries the authority's commit
##                      counter, its place and how long it was pending, shows "circle / creator name", and the
##                      second participant is fed the cube at the recorded place
##   control: unheard   with every datagram of the placing client lost, a placement stays pending and unrecorded;
##                      when the network returns it is recorded, with the whole wait as its pending time
##   control: a throw   a cube let go at speed is no placement: nothing pending, nothing recorded
## Prints a PLACEMENT line a case, then PLACEMENT_PASS or PLACEMENT_FAIL.

const SCENE_PATH := "res://cube_sandbox/cube_sandbox.tscn"
const EntityPacket := preload("res://cube_sandbox/entity_packet.gd")
const PLACER := 201
const WATCHER := 202
const CIRCLE := "Lantern Circle"
const CREATOR_NAME := "Maker of Lanterns"
const PLACEMENTS := 3
## Each cube is lifted and put down where it was picked up, so the next run finds it there, 2 cm over where it
## rests on the floor. A cube put down in the air is at rest there for a moment and then falls.
const CARRY := Vector3.ZERO
const PUT_DOWN_HEIGHT_METRES := 0.11
const CARRY_SECONDS := 1.0
const STILL_SECONDS := 0.5
const CONFIRM_SECONDS := 6.0
const REST_SECONDS := 1.5
## Well under the authority's hold lease of one second, past which it ends the hold itself and refuses the release:
## the release is asked again after one wait, then two more, then four, and with this the first asking after the
## network returns comes before the second is up whatever the wait has grown to under a second.
const UNHEARD_SECONDS := 0.3
## The second participant is fed a placed cube this near its recorded place. How near the record is to where the
## hand let go is printed and not judged: the authority brings a held cube to the hand at a limited speed, and on a
## loaded desk the cube is let go short of it.
const SEEN_METRES := 0.02

enum Step { CONNECT, GRAB, COMMIT, CARRY, LET_GO, CONFIRM, REST, DONE }

var _placer: Node
var _watcher: Node
var _step := Step.CONNECT
var _step_started_ms := 0
## 0 to PLACEMENTS - 1: placements; then the unheard one; then the throw.
var _case := 0
var _key := ""
var _from := Vector3.ZERO
var _let_go_at := Vector3.ZERO
var _recorded_before := 0
var _heard_again := false
var _problems := PackedStringArray()
var _used: Array[String] = []


func _initialize() -> void:
	_placer = _new_client(PLACER)
	_placer.circle = CIRCLE
	_placer.creator_name = CREATOR_NAME
	_watcher = _new_client(WATCHER)
	_enter(Step.CONNECT)


func _new_client(p_player: int) -> Node:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	root.add_child(viewport)
	var scene: Node = (load(SCENE_PATH) as PackedScene).instantiate()
	viewport.add_child(scene)
	scene.set("player", p_player)
	scene.set("wear_avatar", false)
	return scene


func _enter(p_step: Step) -> void:
	_step = p_step
	_step_started_ms = Time.get_ticks_msec()


func _seconds() -> float:
	return (Time.get_ticks_msec() - _step_started_ms) / 1000.0


func _unheard() -> bool:
	return _case == PLACEMENTS


func _thrown() -> bool:
	return _case == PLACEMENTS + 1


func _name() -> String:
	return "control: a throw" if _thrown() else "control: unheard" if _unheard() else "placement %d" % (_case + 1)


func _pending_drawn() -> bool:
	var node: MeshInstance3D = _placer.cube_nodes()[_key]
	return is_equal_approx((node.material_override as StandardMaterial3D).albedo_color.a, _placer.PENDING_ALPHA)


func _process(_delta: float) -> bool:
	match _step:
		Step.CONNECT:
			if not _placer.cube_nodes().is_empty() and not _watcher.cube_nodes().is_empty():
				_enter(Step.GRAB)
			elif _seconds() > 20.0:
				_finish(["no cube was drawn in 20 s"])
		Step.GRAB:
			_grab()
		Step.COMMIT:
			if _placer.held != null and _placer.held.committed:
				_enter(Step.CARRY)
			elif _placer.held == null or _seconds() > 5.0:
				_finish(["%s: the authority did not commit the grab of %s" % [_name(), _key]])
		Step.CARRY:
			if _placer.held == null:
				_finish(["%s: the hold on %s was lost" % [_name(), _key]])
			elif _thrown():
				# Moving at 1.5 m/s when let go, straight up, so that it comes down where it was.
				_placer.held.hand = _from + Vector3(0.0, 0.1 + 1.5 * _seconds(), 0.0)
				if _seconds() > 0.3:
					_let_go()
			else:
				var along := minf(_seconds() / CARRY_SECONDS, 1.0)
				var to := Vector3(_from.x, PUT_DOWN_HEIGHT_METRES, _from.z) + CARRY
				_placer.held.hand = _from.lerp(to, along) + Vector3.UP * 0.2 * sin(PI * along)
				if _seconds() > CARRY_SECONDS + STILL_SECONDS:
					_let_go()
		Step.CONFIRM:
			_confirm()
		Step.REST:
			if _seconds() > REST_SECONDS:
				_judge_rest()
	if _step == Step.DONE and _since_done() > 0.5:
		quit(_exit_code)
		return true
	return false


func _grab() -> void:
	var camera: Camera3D = _placer.get_node("Camera")
	var best_key := ""
	var best_distance := INF
	for cube_key: String in _placer.feed.cubes:
		var cube: Dictionary = _placer.feed.cubes[cube_key]
		var node: Node3D = _placer.cube_nodes().get(cube_key)
		if cube.owner != 0 or node == null or _used.has(cube_key) or _placer.body.part_holding(cube.zone, cube.gid) != null:
			continue
		var distance := camera.global_position.distance_to(node.global_position)
		if distance < best_distance:
			best_distance = distance
			best_key = cube_key
	if best_key.is_empty():
		if _seconds() > 5.0:
			_finish(["%s: no free cube to grab" % _name()])
		return
	_placer.call("_grab_at", camera.unproject_position((_placer.cube_nodes()[best_key] as Node3D).global_position))
	if _placer.held == null:
		_finish(["%s: a press on %s held nothing" % [_name(), best_key]])
		return
	_key = "%d:%d" % [_placer.held.zone, _placer.held.gid]
	_used.append(_key)
	_from = _placer.held.hand
	_enter(Step.COMMIT)


func _let_go() -> void:
	_let_go_at = _placer.held.hand
	_recorded_before = _placer.placements.size()
	if _unheard():
		_placer.transport.loss = 1.0
	_placer.call("_release")
	if _thrown():
		if _placer.pending_placements.has(_key):
			_problems.append("a throw was taken for a placement")
	else:
		if not _placer.pending_placements.has(_key):
			_problems.append("%s: letting go slowly started no placement" % _name())
		if not _pending_drawn():
			_problems.append("%s: the placed cube was not drawn as pending" % _name())
		if _placer.placements.size() != _recorded_before:
			_problems.append("%s: recorded before the authority answered" % _name())
	_heard_again = false
	_enter(Step.CONFIRM)


func _confirm() -> void:
	if _thrown():
		if _seconds() > 3.0:
			if _placer.placements.size() != _recorded_before:
				_problems.append("a throw was recorded as a placement")
			print("PLACEMENT %s: let go of %s at 1.5 m/s: nothing pending, %d recorded as before" % [_name(), _key, _placer.placements.size()])
			_next_case()
		return
	if _unheard() and not _heard_again:
		if _placer.placements.size() != _recorded_before:
			_problems.append("an unheard placement was recorded")
		if not _placer.pending_placements.has(_key) or not _pending_drawn():
			_problems.append("an unheard placement did not stay pending")
		if _seconds() > UNHEARD_SECONDS:
			_placer.transport.loss = 0.0
			_heard_again = true
		return
	if _placer.placements.size() > _recorded_before:
		_enter(Step.REST)
	elif _seconds() > CONFIRM_SECONDS + UNHEARD_SECONDS:
		_finish(["%s: not confirmed in %.0f s" % [_name(), CONFIRM_SECONDS]])


func _judge_rest() -> void:
	var record: Dictionary = _placer.placements[_placer.placements.size() - 1]
	var at := EntityPacket.position_metres(record.position_micrometres)
	var seen: Dictionary = _watcher.feed.cubes.get(_key, {})
	var seen_metres := INF if seen.is_empty() else EntityPacket.position_metres(seen.position_micrometres).distance_to(at)
	var label: Label3D = (_placer.cube_nodes()[_key] as Node).get_node_or_null("MadeBy")
	if "%d:%d" % [record.zone, record.gid] != _key:
		_problems.append("%s: the record names another cube" % _name())
	if seen.is_empty() or seen.owner != 0 or seen_metres > SEEN_METRES:
		_problems.append("%s: the second participant is fed %s %.3f m from the recorded place" % [_name(), _key, seen_metres])
	if _pending_drawn() or _placer.pending_placements.has(_key):
		_problems.append("%s: still pending after it was recorded" % _name())
	if label == null or not label.text.begins_with("%s / %s\n" % [CIRCLE, CREATOR_NAME]):
		_problems.append("%s: the placement does not show its circle and creator name" % _name())
	elif label.text.contains(str(PLACER)):
		_problems.append("%s: the placement shows the player's number" % _name())
	if _unheard() and record.pending_milliseconds < UNHEARD_SECONDS * 1000.0:
		_problems.append("an unheard placement was pending only %.0f ms" % record.pending_milliseconds)
	print("PLACEMENT %s: %s pending %.0f ms (answered at %.0f ms, echoed at %.0f ms), commit counter %d, recorded %.3f m from the hand, second participant %.3f m from the record, shown as \"%s\"" % [
			_name(), _key, record.pending_milliseconds, record.answered_milliseconds, record.echoed_milliseconds, record.commit_counter, at.distance_to(_let_go_at), seen_metres,
			"" if label == null else label.text.replace("\n", ", ")])
	_next_case()


func _next_case() -> void:
	_case += 1
	if _case > PLACEMENTS + 1:
		if _placer.placements.size() != PLACEMENTS + 1:
			_problems.append("%d placements recorded, %d made" % [_placer.placements.size(), PLACEMENTS + 1])
		_finish(_problems)
		return
	_enter(Step.GRAB)


func _finish(p_problems: PackedStringArray) -> void:
	if p_problems.is_empty():
		print("PLACEMENT_PASS %d placements recorded and seen; an unheard one stayed pending; a throw was none" % PLACEMENTS)
	else:
		print("PLACEMENT_FAIL %s" % "; ".join(p_problems))
	_exit_code = 0 if p_problems.is_empty() else 1
	_done_ms = Time.get_ticks_msec()
	_step = Step.DONE


var _exit_code := 0
var _done_ms := 0


func _since_done() -> float:
	return (Time.get_ticks_msec() - _done_ms) / 1000.0

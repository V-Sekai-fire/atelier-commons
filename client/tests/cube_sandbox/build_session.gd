# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Placing builds, against a live netphysd: two clients in one process, each a person of a circle of their own. Run,
## in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/build_session.gd --
##     --gw=https://127.0.0.1:7483/zone --disc=http://127.0.0.1:7484/cert-hash --zone=7777
## No authority keeps a build's maker yet, so the two clients are handed one builds.gd between them, standing in for
## it. The first person places two builds and the second one. Required: each build shows its circle and its creator
## name on both clients and no player's number; the party would be at one of these builds, the one featuring.gd picks
## over these rows. Controls: a placement still pending is no build, and neither is a cube nobody placed.

const SCENE_PATH := "res://cube_sandbox/cube_sandbox.tscn"
const Builds := preload("res://cube_sandbox/builds.gd")
const Featuring := preload("res://cube_sandbox/featuring.gd")
const SEED := 20261223
## Each cube is lifted and put down where it was picked up, so the next run finds it there.
const CARRY := Vector3.ZERO
## 2 cm over where a cube rests on the floor.
const PUT_DOWN_HEIGHT_METRES := 0.11

enum Step { CONNECT, GRAB, COMMIT, CARRY, CONFIRM, JUDGE, DONE }

var _people: Array[Node] = []
var _shared := Builds.new()
## Who places next: 0, 0, 1.
var _placing: Array[int] = [0, 0, 1]
var _placed: Array[String] = []
var _step := Step.CONNECT
var _step_started_ms := 0
var _key := ""
var _from := Vector3.ZERO
var _problems := PackedStringArray()
var _pending_refused := false


func _initialize() -> void:
	for person: Array in [[201, "Lantern Circle", "Maker of Lanterns"], [202, "Harbour Circle", "Rope Walker"]]:
		var viewport := SubViewport.new()
		viewport.size = Vector2i(1280, 720)
		root.add_child(viewport)
		var scene: Node = (load(SCENE_PATH) as PackedScene).instantiate()
		viewport.add_child(scene)
		scene.set("player", person[0])
		scene.set("wear_avatar", false)
		scene.circle = person[1]
		scene.creator_name = person[2]
		scene.builds = _shared
		_people.append(scene)
	_enter(Step.CONNECT)


func _enter(p_step: Step) -> void:
	_step = p_step
	_step_started_ms = Time.get_ticks_msec()


func _seconds() -> float:
	return (Time.get_ticks_msec() - _step_started_ms) / 1000.0


func _placer() -> Node:
	return _people[_placing[_placed.size()]]


func _process(_delta: float) -> bool:
	match _step:
		Step.CONNECT:
			if not _people[0].cube_nodes().is_empty() and not _people[1].cube_nodes().is_empty() and _seconds() > 1.0:
				_enter(Step.GRAB)
			elif _seconds() > 20.0:
				_finish(["no cube was drawn in 20 s"])
		Step.GRAB:
			_grab()
		Step.COMMIT:
			if _placer().held != null and _placer().held.committed:
				_enter(Step.CARRY)
			elif _placer().held == null or _seconds() > 5.0:
				_finish(["the authority did not commit the grab of %s" % _key])
		Step.CARRY:
			if _placer().held == null:
				_finish(["the hold on %s was lost" % _key])
			else:
				var to := Vector3(_from.x, PUT_DOWN_HEIGHT_METRES, _from.z) + CARRY
				_placer().held.hand = _from.lerp(to, minf(_seconds(), 1.0)) + Vector3.UP * 0.2 * sin(PI * minf(_seconds(), 1.0))
				if _seconds() > 1.5:
					_placer().call("_release")
					# Still pending: no build stands there yet.
					if _placer().pending_placements.has(_key) and _shared.build_on(_key).is_empty():
						_pending_refused = true
					else:
						_problems.append("the pending placement of %s is a build already" % _key)
					_enter(Step.CONFIRM)
		Step.CONFIRM:
			if not _shared.build_on(_key).is_empty() and _seconds() > 1.0:
				_placed.append(_key)
				if _placed.size() == _placing.size():
					_enter(Step.JUDGE)
				else:
					_enter(Step.GRAB)
			elif _seconds() > 6.0:
				_finish(["the placement of %s was not confirmed" % _key])
		Step.JUDGE:
			# Captions are written when the cubes are next drawn.
			if _seconds() > 0.3:
				_judge()
	if _step == Step.DONE and _since_done() > 0.5:
		quit(_exit_code)
		return true
	return false


func _grab() -> void:
	var scene := _placer()
	var camera: Camera3D = scene.get_node("Camera")
	var best_key := ""
	var best_distance := INF
	for cube_key: String in scene.feed.cubes:
		var cube: Dictionary = scene.feed.cubes[cube_key]
		var node: Node3D = scene.cube_nodes().get(cube_key)
		if cube.owner != 0 or node == null or _placed.has(cube_key):
			continue
		var distance := camera.global_position.distance_to(node.global_position)
		if distance < best_distance:
			best_distance = distance
			best_key = cube_key
	if best_key.is_empty():
		if _seconds() > 5.0:
			_finish(["no free cube to grab"])
		return
	scene.call("_grab_at", camera.unproject_position((scene.cube_nodes()[best_key] as Node3D).global_position))
	if scene.held == null:
		_finish(["a press on %s held nothing" % best_key])
		return
	_key = best_key
	_from = scene.held.hand
	_enter(Step.COMMIT)


func _caption_on(p_scene: Node, p_cube_key: String) -> String:
	var label: Label3D = (p_scene.cube_nodes()[p_cube_key] as Node).get_node_or_null("MadeBy")
	return "" if label == null else label.text


func _judge() -> void:
	var first: Node = _people[0]
	for index in _placed.size():
		var expected := "%s / %s" % [_people[_placing[index]].circle, _people[_placing[index]].creator_name]
		for scene in _people:
			if _caption_on(scene, _placed[index]) != expected:
				_problems.append("player %d shows \"%s\" on %s, not \"%s\"" % [scene.player, _caption_on(scene, _placed[index]), _placed[index], expected])
			if _caption_on(scene, _placed[index]).contains(str(_people[_placing[index]].player)):
				_problems.append("a caption shows a player's number")
	for cube_key: String in first.feed.cubes:
		if not _placed.has(cube_key) and not _shared.build_on(cube_key).is_empty():
			_problems.append("%s was not placed and is a build" % cube_key)
	if not _pending_refused:
		_problems.append("no pending placement was looked at")
	var period: int = first.party_period() + 1
	var before := _shared.hosted.duplicate()
	var hosting := _shared.party_build(SEED, period)
	var expected_key := ""
	for reviewed in range(int(_shared.builds[0].committed_period), period + 1):
		if before.is_empty() or reviewed > int(before[-1].period):
			expected_key = Featuring.place(SEED, reviewed, _shared.builds, _shared.stays, before)
			if before.is_empty() or before[-1].build != expected_key:
				before.append({ period = reviewed, build = expected_key })
	if hosting.is_empty() or hosting != expected_key:
		_problems.append("the party would be at \"%s\"; the rule says \"%s\"" % [hosting, expected_key])
	print("BUILD_SESSION the party would be at the build of %s" % ("nobody" if hosting.is_empty() else _shared.caption(hosting)))
	_finish(_problems)


func _finish(p_problems: PackedStringArray) -> void:
	if p_problems.is_empty():
		print("BUILD_SESSION_PASS three builds of two circles say who made them; a pending placement and an unplaced cube are none")
	else:
		print("BUILD_SESSION_FAIL %s" % "; ".join(p_problems))
	_exit_code = 0 if p_problems.is_empty() else 1
	_done_ms = Time.get_ticks_msec()
	_step = Step.DONE


var _exit_code := 0
var _done_ms := 0


func _since_done() -> float:
	return (Time.get_ticks_msec() - _done_ms) / 1000.0

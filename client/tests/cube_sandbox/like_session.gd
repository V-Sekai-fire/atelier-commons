# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Placing and Liking, against a live netphysd: two clients in one process, each a person of a circle of their
## own. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/like_session.gd --
##     --gw=https://127.0.0.1:7483/zone --disc=http://127.0.0.1:7484/cert-hash --zone=7777
## No authority keeps a Like yet, so the two clients are handed one likes.gd between them, standing in for it.
## The first person places two builds and the second one; then Likes are given through each client. Required:
## the counts are what was given; each build shows its circle, its creator name and its Likes on both clients and
## says the count is local; what the next period features is featuring.gd's choice over these rows, one build of
## each circle. Controls: a second Like from the same person on the same build is not counted; a Like on a
## placement still pending is refused; a Like on a cube nobody placed is refused.

const SCENE_PATH := "res://cube_sandbox/cube_sandbox.tscn"
const Likes := preload("res://cube_sandbox/likes.gd")
const Featuring := preload("res://cube_sandbox/featuring.gd")
const SEED := 20261223
## Each cube is lifted and put down where it was picked up, so the next run finds it there.
const CARRY := Vector3.ZERO
## 2 cm over where a cube rests on the floor.
const PUT_DOWN_HEIGHT_METRES := 0.11

enum Step { CONNECT, GRAB, COMMIT, CARRY, CONFIRM, JUDGE, DONE }

var _people: Array[Node] = []
var _shared := Likes.new()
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
		scene.likes = _shared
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
					# Still pending: nobody can Like it.
					var other: Node = _people[1 - _placing[_placed.size()]]
					if _placer().pending_placements.has(_key) and other.like_cube(_key) == Likes.Outcome.NOT_A_BUILD:
						_pending_refused = true
					else:
						_problems.append("a Like on the pending placement of %s was not refused" % _key)
					_enter(Step.CONFIRM)
		Step.CONFIRM:
			if not _shared.build_on(_key).is_empty() and _seconds() > 1.0:
				_placed.append(_key)
				if _placed.size() == _placing.size():
					_give_likes()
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


var _counts: Array[int] = []


func _give_likes() -> void:
	var first: Node = _people[0]
	var second: Node = _people[1]
	# The second person Likes the first build twice, and the second build; the first person Likes the third build.
	var outcomes: Array = [second.like_cube(_placed[0]), second.like_cube(_placed[0]), second.like_cube(_placed[1]),
			first.like_cube(_placed[2]), first.like_cube(_placed[0])]
	if outcomes != [Likes.Outcome.GIVEN, Likes.Outcome.ALREADY_GIVEN, Likes.Outcome.GIVEN, Likes.Outcome.GIVEN, Likes.Outcome.GIVEN]:
		_problems.append("the Likes were answered %s" % [outcomes])
	for cube_key in _placed:
		_counts.append(_shared.count(_shared.build_on(cube_key)))
	if _counts != [2, 1, 1]:
		_problems.append("the counts are %s, not [2, 1, 1]" % [_counts])
	# A cube nobody placed.
	var unplaced := ""
	for cube_key: String in first.feed.cubes:
		if not _placed.has(cube_key) and first.feed.cubes[cube_key].owner == 0:
			unplaced = cube_key
	if unplaced.is_empty() or first.like_cube(unplaced) != Likes.Outcome.NOT_A_BUILD:
		_problems.append("a Like on a cube nobody placed was not refused")
	if not _pending_refused:
		_problems.append("no Like on a pending placement was tried")


func _judge() -> void:
	var first: Node = _people[0]
	var captions := PackedStringArray()
	for index in _placed.size():
		var circle: String = _people[_placing[index]].circle
		var creator: String = _people[_placing[index]].creator_name
		var expected := "%s / %s\n%d %s (local)" % [circle, creator, _counts[index], "Like" if _counts[index] == 1 else "Likes"]
		for scene in _people:
			if _caption_on(scene, _placed[index]) != expected:
				_problems.append("player %d shows \"%s\" on %s, not \"%s\"" % [scene.player, _caption_on(scene, _placed[index]), _placed[index], expected])
			if _caption_on(scene, _placed[index]).contains(str(_people[_placing[index]].player)):
				_problems.append("a caption shows a player's number")
		captions.append(expected.replace("\n", ", "))
	# What the next period features: the rule's choice over these rows.
	var period: int = first.party_period() + 1
	var expected_keys := Featuring.select(SEED, period, _shared.builds, _shared.likes, [])
	var lines := _shared.featured_lines(SEED, period)
	var circles := {}
	for key in _shared.featured_keys(period):
		for build: Dictionary in _shared.builds:
			if build.key == key:
				circles[build.circle] = true
	if _shared.featured_keys(period) != expected_keys or lines.size() != 2 or circles.size() != 2:
		_problems.append("the next period features %s; the rule says %s" % [lines, expected_keys])
	print("LIKE_SESSION builds: %s" % "; ".join(captions))
	print("LIKE_SESSION the next period features: %s" % "; ".join(lines))
	_finish(_problems)


func _finish(p_problems: PackedStringArray) -> void:
	if p_problems.is_empty():
		print("LIKE_SESSION_PASS three builds of two circles, Likes counted once a person, a pending placement and an unplaced cube refused")
	else:
		print("LIKE_SESSION_FAIL %s" % "; ".join(p_problems))
	_exit_code = 0 if p_problems.is_empty() else 1
	_done_ms = Time.get_ticks_msec()
	_step = Step.DONE


var _exit_code := 0
var _done_ms := 0


func _since_done() -> float:
	return (Time.get_ticks_msec() - _done_ms) / 1000.0

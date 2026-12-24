# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## How long a grab takes to be acknowledged when its first request is lost, against a live netphysd. Run, in
## client/:
##   godot --headless --path . --script res://tests/cube_sandbox/grab_recovery.gd --
##     --gw=... --disc=... --zone=7777 --player=201 [--net-delay-ms=N --net-jitter-ms=N --net-loss-percent=N]
##     [--resend-ms=500]
## WARM grabs go through untouched, so the client has timed some answers; then LOST grabs each lose their first
## request. Prints the times and GRAB_RECOVERY_PASS when every grab was acknowledged, else GRAB_RECOVERY_FAIL.
## --resend-ms=500 is the client as it was, for comparison.

const SCENE_PATH := "res://cube_sandbox/cube_sandbox.tscn"
const WARM := 4
const LOST := 6
const ACKNOWLEDGE_SECONDS := 6.0

enum Step { CONNECT, GRAB, COMMIT, HOLD, LET_GO, DONE }

var _scene: Node
var _step := Step.CONNECT
var _step_started_usec := 0
var _round := 0
var _key := ""
var _clean_milliseconds: Array[float] = []
var _lost_milliseconds: Array[float] = []
var _resends := 0


func _initialize() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	root.add_child(viewport)
	_scene = (load(SCENE_PATH) as PackedScene).instantiate()
	viewport.add_child(_scene)
	_enter(Step.CONNECT)


func _enter(p_step: Step) -> void:
	_step = p_step
	_step_started_usec = Time.get_ticks_usec()


func _seconds() -> float:
	return (Time.get_ticks_usec() - _step_started_usec) / 1e6


func _process(_delta: float) -> bool:
	match _step:
		Step.CONNECT:
			if not _scene.cube_nodes().is_empty() and _seconds() > 1.0:
				_enter(Step.GRAB)
			elif _seconds() > 20.0:
				_finish("no cube was drawn in 20 s")
		Step.GRAB:
			_grab()
		Step.COMMIT:
			if _scene.held != null and _scene.held.committed:
				(_clean_milliseconds if _round < WARM else _lost_milliseconds).append(_seconds() * 1e3)
				_resends += _scene.get("_grab_resends")
				_enter(Step.HOLD)
			elif _scene.held == null or _seconds() > ACKNOWLEDGE_SECONDS:
				_finish("grab %d of %s was not acknowledged in %.0f s" % [_round + 1, _key, ACKNOWLEDGE_SECONDS])
		Step.HOLD:
			if _seconds() > 0.3:
				_scene.call("_release")
				_enter(Step.LET_GO)
		Step.LET_GO:
			var cube: Dictionary = _scene.feed.cubes.get(_key, {})
			if _seconds() > 0.5 and not cube.is_empty() and cube.owner == 0 and _scene.pending_placements.is_empty():
				_round += 1
				if _round == WARM + LOST:
					_finish("")
				else:
					_enter(Step.GRAB)
			elif _seconds() > ACKNOWLEDGE_SECONDS:
				_finish("the release of %s was not acknowledged" % _key)
	if _step == Step.DONE and _since_done() > 0.5:
		quit(_exit_code)
		return true
	return false


func _grab() -> void:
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
		if _seconds() > 5.0:
			_finish("no free cube to grab")
		return
	if _round >= WARM:
		_scene.transport.lose_next_sent = 1
	_scene.call("_grab_at", camera.unproject_position((_scene.cube_nodes()[best_key] as Node3D).global_position))
	if _scene.held == null:
		_scene.transport.lose_next_sent = 0
		_finish("a press on %s held nothing" % best_key)
		return
	_key = best_key
	_enter(Step.COMMIT)


static func _median(p_values: Array[float]) -> float:
	var sorted := p_values.duplicate()
	sorted.sort()
	return 0.0 if sorted.is_empty() else sorted[sorted.size() / 2]


func _finish(p_problem: String) -> void:
	var estimate: RefCounted = _scene.round_trip
	print("GRAB_RECOVERY acknowledged in ms, request not lost: median %.0f most %.0f; first request lost: median %.0f most %.0f; %d requests sent again in all; an answer takes %.0f ms smoothed, deviation %.0f ms; the wait is now %.0f ms" % [
			_median(_clean_milliseconds), 0.0 if _clean_milliseconds.is_empty() else _clean_milliseconds.max(),
			_median(_lost_milliseconds), 0.0 if _lost_milliseconds.is_empty() else _lost_milliseconds.max(), _resends,
			estimate.smoothed_seconds * 1e3, estimate.deviation_seconds * 1e3, estimate.resend_after(0) * 1e3])
	print("GRAB_RECOVERY_PASS" if p_problem.is_empty() else "GRAB_RECOVERY_FAIL %s" % p_problem)
	_exit_code = 0 if p_problem.is_empty() else 1
	_done_ms = Time.get_ticks_msec()
	_step = Step.DONE


var _exit_code := 0
var _done_ms := 0


func _since_done() -> float:
	return (Time.get_ticks_msec() - _done_ms) / 1000.0

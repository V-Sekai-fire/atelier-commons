# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## How smoothly another participant's cubes arrive and are drawn, measured in a flat client against a live
## netphysd. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/smoothness.gd --
##     --gw=... --disc=... --zone=7777 --player=202 [--seconds=30] [--smooth=0] [--outlier=3]
## For every cube another player holds it records, per packet taken, the time since the one before (to a frame,
## since datagrams are taken once a frame) and the authority's commits on the cube in between (its hlc; held cubes carry no tick); per frame, how far the drawn cube moved. It also
## counts the island's heartbeat ticks. Frames run at FRAMES_PER_SECOND. It prints one SMOOTHNESS line per cube and
## SMOOTHNESS_PASS when no drawn step is above --outlier times the median step, else SMOOTHNESS_FAIL.

const SCENE_PATH := "res://cube_sandbox/cube_sandbox.tscn"
const FRAMES_PER_SECOND := 60
const WARM_SECONDS := 3.0

var _scene: Node
var _seconds := 30.0
var _outlier := 3.0
var _started_usec := 0
var _last_frame_usec := 0
var _frame_milliseconds: Array[float] = []
## cube key -> {owner, tick, at_usec, drawn: Vector3, arrival_milliseconds: [], tick_gaps: [], steps: []}
var _cubes := {}
var _first_heartbeat := {}
var _last_heartbeat := {}


func _initialize() -> void:
	Engine.max_fps = FRAMES_PER_SECOND
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--seconds="):
			_seconds = argument.trim_prefix("--seconds=").to_float()
		elif argument.begins_with("--outlier="):
			_outlier = argument.trim_prefix("--outlier=").to_float()
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	root.add_child(viewport)
	_scene = (load(SCENE_PATH) as PackedScene).instantiate()
	viewport.add_child(_scene)
	_started_usec = Time.get_ticks_usec()


static func _percentile(p_values: Array, p_fraction: float) -> float:
	if p_values.is_empty():
		return 0.0
	var sorted := p_values.duplicate()
	sorted.sort()
	return sorted[mini(int(p_fraction * sorted.size()), sorted.size() - 1)]


func _process(_delta: float) -> bool:
	var now := Time.get_ticks_usec()
	var elapsed := (now - _started_usec) / 1e6
	if elapsed < WARM_SECONDS:
		_last_frame_usec = now
		return false
	_frame_milliseconds.append((now - _last_frame_usec) / 1e3)
	_last_frame_usec = now
	var heartbeat: Dictionary = _scene.feed.last_heartbeat
	if not heartbeat.is_empty():
		if _first_heartbeat.is_empty():
			_first_heartbeat = { tick = heartbeat.tick, at_usec = now }
		_last_heartbeat = { tick = heartbeat.tick, at_usec = now }
	for cube_key: String in _scene.feed.cubes:
		var cube: Dictionary = _scene.feed.cubes[cube_key]
		var node: Node3D = _scene.cube_nodes().get(cube_key)
		if cube.owner == 0 or cube.owner == _scene.player or node == null:
			_cubes.erase(cube_key)
			continue
		var entry: Dictionary = _cubes.get(cube_key, {})
		if entry.is_empty() or entry.owner != cube.owner:
			_cubes[cube_key] = { owner = cube.owner, tick = cube.hlc, at_usec = now, drawn = node.position,
					arrival_milliseconds = [], tick_gaps = [], steps = [] }
			continue
		if cube.hlc != entry.tick:
			entry.arrival_milliseconds.append((now - entry.at_usec) / 1e3)
			entry.tick_gaps.append(float(cube.hlc - entry.tick))
			entry.tick = cube.hlc
			entry.at_usec = now
		# Millimetres at the nominal frame time, so a late frame of this client is not counted as the cube's jump.
		entry.steps.append(node.position.distance_to(entry.drawn) * 1000.0 * (1000.0 / FRAMES_PER_SECOND)
				/ maxf(_frame_milliseconds[_frame_milliseconds.size() - 1], 1.0))
		entry.drawn = node.position
	if elapsed < WARM_SECONDS + _seconds:
		return false
	_report()
	return true


func _report() -> void:
	var tick_rate := 0.0
	if not _first_heartbeat.is_empty() and _last_heartbeat.at_usec > _first_heartbeat.at_usec:
		tick_rate = (_last_heartbeat.tick - _first_heartbeat.tick) * 1e6 / (_last_heartbeat.at_usec - _first_heartbeat.at_usec)
	print("SMOOTHNESS authority %.1f ticks/s; frame ms median %.1f p95 %.1f p99 %.1f max %.1f" % [tick_rate,
			_percentile(_frame_milliseconds, 0.5), _percentile(_frame_milliseconds, 0.95),
			_percentile(_frame_milliseconds, 0.99), _percentile(_frame_milliseconds, 1.0)])
	var passed := not _cubes.is_empty()
	for cube_key: String in _cubes:
		var entry: Dictionary = _cubes[cube_key]
		var median_step := _percentile(entry.steps, 0.5)
		var outliers := 0
		var still := 0
		for step: float in entry.steps:
			if step > _outlier * median_step:
				outliers += 1
			if step < 1e-6:
				still += 1
		if median_step <= 1e-6 or outliers > 0:
			passed = false
		print(("SMOOTHNESS cube %s player %d: %d packets; arrival ms median %.1f p95 %.1f p99 %.1f max %.1f; "
				+ "commits between packets median %.0f p95 %.0f p99 %.0f max %.0f; drawn step mm median %.2f p99 %.2f max %.2f; "
				+ "%d of %d frames above %.0fx the median, %d frames still") % [cube_key, entry.owner,
				entry.arrival_milliseconds.size(), _percentile(entry.arrival_milliseconds, 0.5),
				_percentile(entry.arrival_milliseconds, 0.95), _percentile(entry.arrival_milliseconds, 0.99),
				_percentile(entry.arrival_milliseconds, 1.0), _percentile(entry.tick_gaps, 0.5),
				_percentile(entry.tick_gaps, 0.95), _percentile(entry.tick_gaps, 0.99), _percentile(entry.tick_gaps, 1.0),
				median_step, _percentile(entry.steps, 0.99), _percentile(entry.steps, 1.0), outliers, entry.steps.size(),
				_outlier, still])
	print("SMOOTHNESS_PASS" if passed else "SMOOTHNESS_FAIL")
	quit(0 if passed else 1)

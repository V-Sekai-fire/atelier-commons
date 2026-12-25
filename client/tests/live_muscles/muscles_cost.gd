# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## What the muscles cost a drawn frame: an avatar walks for twelve seconds of real time with the diagram, and as long
## without it. The muscles' ticks are on their own thread, as in the client. Run in client/, with a window:
##   godot --path . --position -4000,100 --resolution 1152x648 --max-fps 144 --disable-vsync \
##         --script res://tests/live_muscles/muscles_cost.gd

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const LiveMuscles := preload("res://live_muscles/live_muscles.gd")
const SECONDS := 12.0
const MAIN_MOST_MS := 0.1
const GRAPHICS_MOST_MS := 0.2


class Part extends RefCounted:
	var pose := Transform3D.IDENTITY
	var valid := true


var _avatar: Node3D
var _muscles: Node3D
var _parts: Array = [Part.new(), Part.new(), Part.new()]
var _camera := Camera3D.new()
var _now := 0.0
var _main: Array[PackedFloat64Array] = [PackedFloat64Array(), PackedFloat64Array()]
var _graphics: Array[PackedFloat64Array] = [PackedFloat64Array(), PackedFloat64Array()]
var _moving := 0
var _state: PackedFloat64Array


func _initialize() -> void:
	root.add_child(_camera)
	var light := DirectionalLight3D.new()
	root.add_child(light)
	light.look_at_from_position(Vector3.ZERO, Vector3(0.3, -1.0, 0.5))
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)


static func _at(p_values: PackedFloat64Array, p_share: float) -> float:
	var sorted := p_values.duplicate()
	sorted.sort()
	return sorted[int((sorted.size() - 1) * p_share)]


func _process(p_delta: float) -> bool:
	if _avatar == null:
		_avatar = Avatar.new()
		root.add_child(_avatar)
		if not _avatar.setup(AvatarCache.default_avatar(), Avatar.HEAD_WHOLE):
			quit(1)
			return true
		var began := Time.get_ticks_usec()
		_muscles = LiveMuscles.on(_avatar)
		if _muscles == null:
			quit(1)
			return true
		var begun := Time.get_ticks_usec()
		_muscles.finish_opening()
		print("reading took %.0f ms beside the frames" % ((Time.get_ticks_usec() - begun) / 1e3))
		began += Time.get_ticks_usec() - begun
		_muscles.show_view(true)
		print("loading took %.0f ms of the main thread" % ((Time.get_ticks_usec() - began) / 1e3))
		return false
	_now += minf(p_delta, 0.05)
	var shown := _now < SECONDS
	if not shown and _muscles.view != null:
		_state = _muscles.status()
		_muscles.show_view(false)
	var ahead := 1.2 * _now
	var head := Transform3D(Basis.IDENTITY, Vector3(0.0, 1.5, -ahead))
	_parts[0].pose = head
	_parts[1].pose = head * Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(-0.24, -0.66, 0.0))
	_parts[2].pose = head * Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(0.24, -0.66, 0.0))
	_avatar.follow(_parts, 0.0, p_delta)
	_camera.look_at_from_position(Vector3(3.9, 0.8, -ahead - 1.2), Vector3(0.0, 1.0, -ahead - 0.6))
	if fmod(_now, SECONDS) > 2.0:
		var which := 0 if shown else 1
		_main[which].append(_muscles.microseconds / 1e3)
		_graphics[which].append(RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid()))
		_moving += int(shown and not _avatar.legs.plain)
	if _now < SECONDS * 2.0:
		return false
	var main := _at(_main[0], 0.95)
	var graphics := _at(_graphics[0], 0.95) - _at(_graphics[1], 0.95)
	print("main thread, ms: p50 %.3f p95 %.3f p99 %.3f; off, p95 %.3f; limit %.1f at p95" % [_at(_main[0], 0.5), main, _at(_main[0], 0.99),
			_at(_main[1], 0.95), MAIN_MOST_MS])
	print("graphics card, ms: with p95 %.3f, without %.3f, so %.3f; limit %.1f" % [_at(_graphics[0], 0.95), _at(_graphics[1], 0.95), graphics, GRAPHICS_MOST_MS])
	print("frames %d, of them %d with muscles computed; ticks %d, late %d, mean %.2f ms, most %.2f ms" % [_main[0].size(), _moving,
			int(_state[LiveMuscles.TICKS]), int(_state[LiveMuscles.LATE]), _state[LiveMuscles.TICK_MEAN] * 1e3, _state[LiveMuscles.TICK_MOST] * 1e3])
	print("PASS" if main <= MAIN_MOST_MS and graphics <= GRAPHICS_MOST_MS else "FAIL")
	return true

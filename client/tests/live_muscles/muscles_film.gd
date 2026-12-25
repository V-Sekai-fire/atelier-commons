# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Ten seconds of an avatar that stands, walks, stops and crouches, with the diagram of its muscles, on the PuzzleBoard
## floor. The muscles run on the film's clock. Run in client/, with a window of the size that is recorded:
##   godot --path . --position -4000,100 --resolution 1152x648 --write-movie DIR/muscles.png --fixed-fps 60 \
##         --script res://tests/live_muscles/muscles_film.gd -- [--avatar=PATH] [--view=side|front]
##         [--muscles=computed|simulated|off] [--trace=FILE]

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const LiveMuscles := preload("res://live_muscles/live_muscles.gd")
const PuzzleFloor := preload("res://tests/presence_film/puzzle_floor.gd")
const HEAD_HEIGHT := 1.5
## name, seconds, speed ahead, height at its end as a share.
const PARTS: Array = [["stand", 2.0, 0.0, 1.0], ["walk", 4.0, 1.3, 1.0], ["stop", 1.5, 0.0, 1.0], ["crouch", 2.5, 0.0, 0.66]]
## From the person's side the diagram is ahead of them.
const VIEWS := { "side": Vector3(3.9, -0.2, -0.6), "front": Vector3(1.4, -0.2, -4.2) }
const BESIDE := { "side": Vector3(0.0, 0.0, 1.25), "front": Vector3(1.1, 0.0, 0.0) }


class Part extends RefCounted:
	var pose := Transform3D.IDENTITY
	var valid := true


var _avatar: Node3D
var _parts: Array = [Part.new(), Part.new(), Part.new()]
var _camera := Camera3D.new()
var _label := Label.new()
var _now := 0.0
var _speed := 0.0
var _height := 1.0
var _ahead := 0.0
var _stride := 0.0
var _view := "side"
var _muscles: Node3D
var _kind := "computed"
var _path := ""
var _trace: FileAccess


func _initialize() -> void:
	_path = AvatarCache.default_avatar()
	for argument in OS.get_cmdline_user_args():
		var value := argument.get_slice("=", 1)
		match argument.get_slice("=", 0):
			"--avatar": _path = value
			"--view": _view = value
			"--muscles": _kind = value
			"--trace": _trace = FileAccess.open(value, FileAccess.WRITE)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("#a9b8cc")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color.WHITE
	environment.environment.ambient_light_energy = 0.7
	root.add_child(environment)
	var light := DirectionalLight3D.new()
	light.shadow_enabled = true
	root.add_child(light)
	light.look_at_from_position(Vector3.ZERO, Vector3(0.3, -1.0, 0.5))
	root.add_child(PuzzleFloor.new().setup(PuzzleFloor.pattern_material(), 0, false, 0.25))
	root.add_child(_camera)
	_camera.fov = 40.0
	_label.position = Vector2(16, 10)
	_label.add_theme_font_size_override("font_size", 22)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 8)
	root.add_child(_label)


func _part_now() -> Array:
	var ends := 0.0
	for part: Array in PARTS:
		ends += part[1]
		if _now < ends:
			return part
	return []


func _process(p_delta: float) -> bool:
	if _avatar == null:
		_avatar = Avatar.new()
		root.add_child(_avatar)
		if not _avatar.setup(_path, Avatar.HEAD_WHOLE):
			quit(1)
			return true
		_muscles = LiveMuscles.on(_avatar)
		if _muscles == null:
			quit(1)
			return true
		_muscles.finish_opening()
		_muscles.native.setting("threaded", 0.0)
		_muscles.native.setting("budget_seconds", 0.0)
		_muscles.simulate = _kind == "simulated"
		if _kind != "off":
			_muscles.show_view(true)
			_muscles.view.beside = BESIDE[_view]
		return false
	var part := _part_now()
	if part.is_empty():
		return true
	_now += p_delta
	_muscles.clock = _now
	_speed = move_toward(_speed, part[2], p_delta * 2.6)
	_height = lerpf(_height, part[3], 1.0 - exp(-p_delta / 0.4))
	_ahead += _speed * p_delta
	_stride += _speed * p_delta / 0.7
	var head := Transform3D(Basis.IDENTITY, Vector3(0.0, HEAD_HEIGHT * _height - _speed * 0.009 * (1.0 - cos(_stride * TAU)), -_ahead))
	var swing := 0.09 * _speed * sin(_stride * PI)
	_parts[0].pose = head
	_parts[1].pose = head * Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(-0.24, -0.66 * _height, -0.06 + swing))
	_parts[2].pose = head * Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(0.24, -0.66 * _height, -0.06 - swing))
	_avatar.follow(_parts, 0.0, p_delta)
	var middle := Vector3(0.0, 1.0, -_ahead - (0.6 if _view == "side" else 0.0)) + (Vector3(-0.5, 0.0, 0.0) if _view == "front" else Vector3.ZERO)
	_camera.look_at_from_position(middle + (VIEWS[_view] as Vector3), middle)
	var legs: Node3D = _avatar.legs
	var state: PackedFloat64Array = _muscles.status()
	_label.text = "%s   %.1f s   clip %s%s" % [part[0], _now, legs.clip_name(), "   plain steps" if legs.plain else ""]
	if _trace != null:
		var line := [_now, part[0], legs.clip_name(), legs.matched.clip_seconds, int(legs.matched.switched), int(legs.plain)]
		line.append_array(Array(state))
		_trace.store_line(",".join(line.map(func(p_value: Variant) -> String: return "%.5f" % p_value if p_value is float else str(p_value))))
	return false

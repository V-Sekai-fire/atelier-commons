# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## A film of an avatar walking as another person sees them, by the scripted person: head and hands are given, the legs
## are the client's own. Run in client/, with a window:
##   godot --path . --position -4000,100 --resolution 960x720 --write-movie DIR/walk.png --fixed-fps 60 \
##         --script res://tests/motion_matching/legs_film.gd -- [--avatar=PATH] [--from=S] [--to=S] [--view=side|front|legs]
##         [--planting=off] [--trace=FILE]

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const ScriptedPerson := preload("scripted_person.gd")
const VIEWS := { "side": Vector3(3.6, -0.35, -1.0), "front": Vector3(0.9, -0.4, -3.2), "legs": Vector3(1.9, -0.9, -0.5) }


class Part extends RefCounted:
	var pose := Transform3D.IDENTITY
	var valid := true


var _person := ScriptedPerson.new()
var _avatar: Node3D
var _parts: Array = [Part.new(), Part.new(), Part.new()]
var _camera := Camera3D.new()
var _label := Label.new()
var _now := 0.0
var _from := 0.0
var _to := INF
var _view := "side"
var _planting := true
var _path := ""
var _trace: FileAccess
var _follow := Vector3.ZERO


func _initialize() -> void:
	_path = AvatarCache.default_avatar()
	for argument in OS.get_cmdline_user_args():
		var value := argument.get_slice("=", 1)
		match argument.get_slice("=", 0):
			"--avatar": _path = value
			"--from": _from = float(value)
			"--to": _to = float(value)
			"--view": _view = value
			"--planting": _planting = value != "off"
			"--trace": _trace = FileAccess.open(value, FileAccess.WRITE)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("#6f86a8")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color.WHITE
	environment.environment.ambient_light_energy = 0.7
	root.add_child(environment)
	var light := DirectionalLight3D.new()
	light.shadow_enabled = true
	root.add_child(light)
	light.look_at_from_position(Vector3.ZERO, Vector3(0.3, -1.0, 0.5))
	_add_floor()
	root.add_child(_camera)
	_camera.fov = 40.0
	_label.position = Vector2(16, 10)
	_label.add_theme_font_size_override("font_size", 26)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 8)
	root.add_child(_label)
	_now = maxf(_from - 1.0, 0.0)


## Tiles of half a metre, so that a foot that slides is seen to.
func _add_floor() -> void:
	var image := Image.create(2, 2, false, Image.FORMAT_RGB8)
	for x in 2:
		for y in 2:
			image.set_pixel(x, y, Color("#d8d2c4") if (x + y) % 2 == 0 else Color("#a9a294"))
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	material.uv1_scale = Vector3(40, 40, 1)
	var plane := PlaneMesh.new()
	plane.size = Vector2(40, 40)
	plane.material = material
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.mesh = plane
	root.add_child(floor_mesh)


func _process(p_delta: float) -> bool:
	if _avatar == null:
		_avatar = Avatar.new()
		root.add_child(_avatar)
		if not _avatar.setup(_path, Avatar.HEAD_WHOLE):
			quit(1)
			return true
		if _avatar.legs != null:
			_avatar.legs.planting = _planting
		_follow = _person.at(_now).origin
		return false
	_now += p_delta
	var head := _person.at(_now)
	_parts[0].pose = head
	var body := Transform3D(Basis(Vector3.UP, head.basis.get_euler().y), head.origin)
	var swing := 0.12 * sin(_now * TAU * 0.95)
	_parts[1].pose = body * Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(-0.24, -0.66, -0.06 + swing))
	_parts[2].pose = body * Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(0.24, -0.66, -0.06 - swing))
	_avatar.follow(_parts, 0.0, p_delta)
	_follow = _follow.lerp(Vector3(head.origin.x, ScriptedPerson.HEAD_HEIGHT, head.origin.z), 1.0 - exp(-p_delta / 0.25))
	var at := _follow + (VIEWS[_view] as Vector3)
	_camera.look_at_from_position(at, _follow + Vector3(0.0, -1.1 if _view == "legs" else -0.62, 0.0))
	var legs: Node3D = _avatar.legs
	if legs != null:
		_label.text = "%s   %5.2f s   clip %s %.2f s%s\nfeet %s %s   pelvis down %3.0f mm" % [_person.part_at(_now), _now, legs.clip_name(),
				legs.matched.clip_seconds, "  SWITCH" if legs.matched.switched else "", "L" if legs.feet[0].planted else "-",
				"R" if legs.feet[1].planted else "-", legs.pelvis_drop * 1e3]
		if _trace != null:
			var line := [_now, _person.part_at(_now), legs.clip_name(), legs.matched.clip_seconds, int(legs.matched.switched), legs.pelvis_drop, legs.microseconds]
			for foot in legs.feet:
				line.append_array([int(foot.planted), foot.place.x, foot.place.y, foot.place.z, foot.sole.x, foot.sole.y, foot.sole.z, foot.turn])
			line.append_array([head.origin.x, head.origin.z, legs.matched.origin.x, legs.matched.origin.z, legs.matched.yaw])
			_trace.store_line(",".join(line.map(func(p_value: Variant) -> String: return "%.5f" % p_value if p_value is float else str(p_value))))
	return _now >= minf(_to, _person.seconds)

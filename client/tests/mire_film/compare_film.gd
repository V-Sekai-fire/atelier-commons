# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## NEVER RUN, not even headless. Two avatars doing the same walk: a row each, seen from the front, the side and behind, and stills from near.
const Avatar := preload("res://cube_sandbox/avatar.gd")
const PuzzleFloor := preload("res://tests/presence_film/puzzle_floor.gd")
const HEAD_HEIGHT := 1.5
const APART := 12.0
const RAMP := 2.6 / 0.45
const STEP := 1.0 / 240.0
## name, seconds, speed ahead, turn over the part, height at its end, nod in degrees at its end
const PARTS: Array = [
	["stand", 1.0, 0.0, 0.0, 1.0, 0.0], ["walk at 1.5 m/s", 2.5, 1.5, 0.0, 1.0, 0.0], ["stop", 1.2, 0.0, 0.0, 1.0, 0.0],
	["walk at 4 m/s", 2.5, 4.0, 0.0, 1.0, 0.0], ["stop short", 1.5, 0.0, 0.0, 1.0, 0.0], ["quick turn", 0.6, 0.0, PI, 1.0, 0.0],
	["stand after the turn", 1.2, 0.0, 0.0, 1.0, 0.0], ["sit down low", 1.2, 0.0, 0.0, 0.66, 0.0], ["sit", 1.5, 0.0, 0.0, 0.66, 0.0],
	["stand up", 1.2, 0.0, 0.0, 1.0, 0.0], ["look up", 0.8, 0.0, 0.0, 1.0, 30.0], ["look up, held", 1.0, 0.0, 0.0, 1.0, 30.0], ["look level", 0.8, 0.0, 0.0, 1.0, 0.0]]
const VIEWS := { front = Vector3(0.0, 0.1, -3.4), side = Vector3(3.4, 0.1, 0.0), back = Vector3(0.0, 0.1, 3.4) }
## Seconds into the script, and what is seen from near: skirt from ahead at one side, side bangs from the side.
const STILLS := { stand = 0.8, walk = 3.0, run = 6.6, stopped_short = 7.4, turned = 9.4, sitting = 12.6, looking_up = 15.6 }
const NEAR := { skirt = [Vector3(0.75, -0.25, -1.05), Vector3(0.0, -0.62, 0.0)], side_bangs = [Vector3(0.75, -0.05, -0.55), Vector3(0.0, -0.12, 0.0)] }

class Part extends RefCounted:
	var pose := Transform3D.IDENTITY
	var valid := true

var _poses: Array[Transform3D] = []
var _avatars: Array = []
var _parts: Array = [Part.new(), Part.new(), Part.new()]
var _cameras: Array = []
var _near: Array = []
var _label := Label.new()
var _now := 0.0
var _yaw := 0.0
var _taken := {}
var _due := ""

func _argument(p_name: String) -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--%s=" % p_name):
			return argument.get_slice("=", 1)
	return ""

func _walk() -> void:
	var place := Vector3.ZERO
	var speed := 0.0
	var turn := 0.0
	var height := 1.0
	var nod := 0.0
	var stride := 0.0
	for part: Array in PARTS:
		var from := [turn, height, nod]
		var count := roundi(part[1] / STEP)
		for index in count:
			var along := smoothstep(0.0, 1.0, float(index) / count)
			speed = move_toward(speed, part[2], RAMP * STEP)
			turn = from[0] + part[3] * along
			height = lerpf(from[1], part[4], along)
			nod = lerpf(from[2], part[5], along)
			place += Basis(Vector3.UP, turn) * Vector3(0.0, 0.0, -speed) * STEP
			stride += speed * STEP / 0.7
			var bob := minf(speed, 1.4) * 0.012 * (1.0 - cos(stride * TAU))
			_poses.append(Transform3D(Basis(Vector3.UP, turn) * Basis(Vector3.RIGHT, deg_to_rad(nod)), place + Vector3.UP * (HEAD_HEIGHT * height - bob)))

func _picture(p_size: Vector2i, p_fov: float) -> Camera3D:
	var view := SubViewport.new()
	view.size = p_size
	view.msaa_3d = Viewport.MSAA_4X
	root.add_child(view)
	view.world_3d = root.world_3d
	var camera := Camera3D.new()
	camera.fov = p_fov
	camera.near = 0.02
	view.add_child(camera)
	return camera

func _set_up() -> bool:
	_walk()
	root.disable_3d = true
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
	root.add_child(PuzzleFloor.new().setup(PuzzleFloor.pattern_material(), 0, false, 0.25))
	for row in 2:
		var avatar: Node3D = Avatar.new()
		root.add_child(avatar)
		if not avatar.setup(_argument(["old", "new"][row]), Avatar.HEAD_WHOLE):
			return false
		_avatars.append(avatar)
		var views: Array = []
		for column in 3:
			var camera := _picture(Vector2i(640, 540), 34.0)
			(camera.get_parent() as SubViewport).render_target_update_mode = SubViewport.UPDATE_ALWAYS
			var shown := TextureRect.new()
			shown.texture = (camera.get_parent() as SubViewport).get_texture()
			shown.position = Vector2(640 * column, 540 * row)
			root.add_child(shown)
			var title := Label.new()
			title.text = "%s, %s" % [["Mire before", "Mire now"][row], VIEWS.keys()[column]]
			title.position = shown.position + Vector2(12, 505)
			root.add_child(title)
			views.append(camera)
		_cameras.append(views)
		_near.append([_picture(Vector2i(1080, 1080), 40.0), _picture(Vector2i(1080, 1080), 40.0)])
		for camera: Camera3D in _near[row]:
			(camera.get_parent() as SubViewport).render_target_update_mode = SubViewport.UPDATE_DISABLED
	_label.position = Vector2(12, 8)
	_label.add_theme_font_size_override("font_size", 26)
	root.add_child(_label)
	return true

func _process(p_delta: float) -> bool:
	if _avatars.is_empty():
		if not _set_up():
			quit(1)
			return true
		return false
	if _due != "":
		for row in 2:
			for index in 2:
				var image: Image = (_near[row][index].get_parent() as SubViewport).get_texture().get_image()
				if image != null:
					image.save_png("%s/%s_%s_%s.png" % [_argument("out"), _due, NEAR.keys()[index], ["old", "new"][row]])
		_due = ""
	var at := clampi(int(_now / STEP), 0, _poses.size() - 1)
	var from := 0.0
	for part: Array in PARTS:
		if _now >= from:
			_label.text = "%s   %5.2f s" % [part[0], _now]
		from += part[1]
	for key: String in STILLS:
		if not _taken.has(key) and _now >= STILLS[key]:
			_taken[key] = true
			_due = key
	for row in 2:
		var head := _poses[at]
		head.origin.x += APART * row
		var forward := -head.basis.z
		_yaw = lerp_angle(_yaw, atan2(-forward.x, -forward.z), 1.0 - exp(-p_delta / 0.6))
		var body := Transform3D(Basis(Vector3.UP, atan2(-forward.x, -forward.z)), head.origin)
		var swing := 0.12 * sin(_now * TAU * 0.95)
		_parts[0].pose = head
		_parts[1].pose = body * Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(-0.30, -0.66, -0.06 + swing))
		_parts[2].pose = body * Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(0.30, -0.66, -0.06 - swing))
		_avatars[row].follow(_parts, 0.0, p_delta)
		var middle := Vector3(head.origin.x, 0.85, head.origin.z)
		var turn := Basis(Vector3.UP, _yaw)
		for column in 3:
			_cameras[row][column].look_at_from_position(middle + turn * (VIEWS.values()[column] as Vector3), middle)
		for index in 2:
			var near: Array = NEAR.values()[index]
			_near[row][index].look_at_from_position(body * (near[0] as Vector3), body * (near[1] as Vector3))
			if _due != "":
				(_near[row][index].get_parent() as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE
	_now += p_delta
	return _now >= _poses.size() * STEP + 0.05

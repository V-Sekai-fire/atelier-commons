# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The wearer does not see their own head, in rendered pixels, and still casts its shadow. It needs a renderer, so
## it runs with a window (kept off the screen), in client/:
##   godot --path . --position 4000,3000 --resolution 640x640 --script res://tests/cube_sandbox/avatar_head_render.gd
##     [-- --avatar=PATH --out=DIR]
## Every mesh is painted by where its surface is, after skinning: magenta inside a ball around the head, green
## elsewhere. From each eye, with the head level, looking down, looking far down, looking up, and turned over a
## shoulder and down, the frame must hold no magenta pixel, and the body's green when looking down. The controls,
## which must show magenta: the same views with the camera's cull mask not set, and of the avatar loaded whole.
## Then with the model's own materials and a sun behind: looking far down, what the wearer sees (their own chest,
## mostly) is darker where the head's shadow falls than it is with the shadow-only meshes taken away. --out saves
## the two frames.

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const Puppet := preload("puppet_pose_source.gd")
const HEAD := Vector3(0.0, 1.6, 0.0)
const ALL_LAYERS := 0xfffff
## The ball that is "the head": centred this far above the head bone along its own up, of this radius.
const BALL_ABOVE_BONE_METRES := 0.10
const BALL_RADIUS_METRES := 0.09
const EYE_HALF_SEPARATION_METRES := 0.032
## [name, pitch in degrees (down is negative), yaw in degrees].
const VIEWS: Array = [["level", 0.0, 0.0], ["down", -35.0, 0.0], ["far down", -70.0, 0.0], ["up", 40.0, 0.0],
		["over the shoulder and down", -35.0, 55.0]]
const SETTLE_FRAMES := 6
## Of 640 x 640: fewer darker pixels than this is no shadow of a head.
const SHADOW_PIXELS_FEWEST := 150
const MARKER := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform vec3 ball_centre;
uniform float ball_radius;
varying vec3 world_place;
void vertex() { world_place = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() { ALBEDO = distance(world_place, ball_centre) < ball_radius ? vec3(1.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0); }
"""

var _path := ""
var _out := ""
var _hidden: Node3D
var _whole: Node3D
var _person: Node3D
var _camera := Camera3D.new()
var _marker := ShaderMaterial.new()
var _frames := 0
## What is left to render: [kind, view index, eye (-1 left, 1 right)], kind one of wearer, unmasked, whole,
## shadow, no shadow.
var _shots: Array = []
var _wait := 0
var _counts := {}
var _shadow_frames := {}
var _problems := PackedStringArray()


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--avatar="):
			_path = argument.trim_prefix("--avatar=")
		elif argument.begins_with("--out="):
			_out = argument.trim_prefix("--out=")
	if _path.is_empty():
		_path = AvatarCache.default_avatar()
	if _path == "none":
		print("AVATAR_SKIPPED Mire has not been fetched (tools/fetch_mire_avatar.gd) and no --avatar=<path to a .vrm> is given")
		quit(0)
		return
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color.BLACK
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color.WHITE
	environment.environment.ambient_light_energy = 0.4
	root.add_child(environment)
	# The person faces -Z; the sun is behind them, so their shadow lies in front.
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	root.add_child(sun)
	sun.look_at_from_position(Vector3.ZERO, Vector3(0.0, -1.0, -0.6))
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(20.0, 20.0)
	floor_mesh.mesh = plane
	var floor_material := StandardMaterial3D.new()
	floor_material.albedo_color = Color(0.8, 0.8, 0.8)
	floor_mesh.material_override = floor_material
	floor_mesh.name = "Floor"
	root.add_child(floor_mesh)
	_camera.fov = 100.0
	root.add_child(_camera)
	_marker.shader = Shader.new()
	_marker.shader.code = MARKER
	_marker.set_shader_parameter("ball_radius", BALL_RADIUS_METRES)
	for view in VIEWS.size():
		for eye: int in [-1, 1]:
			for kind: String in ["wearer", "unmasked", "whole"]:
				_shots.append([kind, view, eye])
	_shots.append(["shadow", 2, -1])
	_shots.append(["no shadow", 2, -1])


static func _meshes(p_avatar: Node3D) -> Array:
	return p_avatar.model.find_children("*", "MeshInstance3D", true, false)


func _head_pose(p_view: int) -> Transform3D:
	var turn := Basis(Vector3.UP, deg_to_rad(VIEWS[p_view][2])) * Basis(Vector3.RIGHT, deg_to_rad(VIEWS[p_view][1]))
	return Transform3D(turn, HEAD)


func _prepare(p_shot: Array) -> void:
	var kind: String = p_shot[0]
	var head := _head_pose(p_shot[1])
	_person.poses[0] = head
	_person.poses[1] = Transform3D(Basis.IDENTITY, HEAD + Vector3(-0.22, -0.38, -0.3))
	_person.poses[2] = Transform3D(Basis.IDENTITY, HEAD + Vector3(0.22, -0.2, -0.38))
	var shown: Node3D = _whole if kind == "whole" else _hidden
	_hidden.visible = shown == _hidden
	_whole.visible = shown == _whole
	_camera.global_transform = head * Transform3D(Basis.IDENTITY, Vector3(p_shot[2] * EYE_HALF_SEPARATION_METRES, 0.0, 0.0))
	_camera.cull_mask = ALL_LAYERS if kind == "unmasked" else Avatar.eye_cull_mask(ALL_LAYERS)
	var marked := kind in ["wearer", "unmasked", "whole"]
	(root.get_node("Floor") as Node3D).visible = not marked
	for avatar: Node3D in [_hidden, _whole]:
		for instance: MeshInstance3D in _meshes(avatar):
			instance.material_override = _marker if marked else null
			if instance.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
				instance.visible = kind != "no shadow"


func _follow() -> void:
	_person.sample(1.0 / 60.0, _frames)
	for avatar: Node3D in [_hidden, _whole]:
		avatar.follow(_person.parts)
	var shown: Node3D = _whole if _whole.visible else _hidden
	var bone: Transform3D = shown.skeleton.global_transform * shown.skeleton.get_bone_global_pose(shown.skeleton.find_bone(Avatar.HEAD_BONE))
	_marker.set_shader_parameter("ball_centre", bone.origin + bone.basis.y.normalized() * BALL_ABOVE_BONE_METRES)


func _process(_delta: float) -> bool:
	if _path == "none":
		return true
	_frames += 1
	if _frames == 1:
		_person = Puppet.new()
		root.add_child(_person)
		_hidden = Avatar.new()
		root.add_child(_hidden)
		_whole = Avatar.new()
		root.add_child(_whole)
		if not _hidden.setup(_path, Avatar.HEAD_HIDDEN_FROM_WEARER) or not _whole.setup(_path, Avatar.HEAD_WHOLE):
			print("AVATAR_HEAD_RENDER_FAIL the model did not load")
			quit(1)
			return true
		for avatar: Node3D in [_hidden, _whole]:
			avatar.set_springs_enabled(false)
		_prepare(_shots[0])
		_wait = SETTLE_FRAMES * 4
		return false
	_follow()
	_wait -= 1
	if _wait > 0:
		return false
	var shot: Array = _shots.pop_front()
	var image := root.get_texture().get_image()
	if shot[0] in ["shadow", "no shadow"]:
		_shadow_frames[shot[0]] = image
		if not _out.is_empty():
			DirAccess.make_dir_recursive_absolute(_out)
			image.save_png("%s/head_%s.png" % [_out, String(shot[0]).replace(" ", "_")])
	else:
		var magenta := 0
		var green := 0
		for y in image.get_height():
			for x in image.get_width():
				var pixel := image.get_pixel(x, y)
				if pixel.r > 0.7 and pixel.b > 0.7 and pixel.g < 0.3:
					magenta += 1
				elif pixel.g > 0.7 and pixel.r < 0.3:
					green += 1
		_counts["%s|%d|%d" % shot] = [magenta, green]
	if _shots.is_empty():
		_judge()
		return true
	_prepare(_shots[0])
	_wait = SETTLE_FRAMES
	return false


func _judge() -> void:
	var report := PackedStringArray()
	var controls := { "unmasked": 0, "whole": 0 }
	for view in VIEWS.size():
		var line := PackedStringArray()
		for eye: int in [-1, 1]:
			var wearer: Array = _counts["wearer|%d|%d" % [view, eye]]
			if wearer[0] != 0:
				_problems.append("%s, %s eye: %d pixels of the wearer's own head" % [VIEWS[view][0], "left" if eye < 0 else "right", wearer[0]])
			if VIEWS[view][1] <= -35.0 and wearer[1] == 0:
				_problems.append("%s, %s eye: none of the wearer's own body" % [VIEWS[view][0], "left" if eye < 0 else "right"])
			for kind: String in controls:
				controls[kind] = maxi(controls[kind], _counts["%s|%d|%d" % [kind, view, eye]][0])
			line.append("%d head and %d body" % [wearer[0], wearer[1]])
		report.append("%s: %s" % [VIEWS[view][0], ", ".join(line)])
	for kind: String in controls:
		if controls[kind] == 0:
			_problems.append("the control \"%s\" shows no pixel of the head in any view" % kind)
	var darker := 0
	var with_shadow: Image = _shadow_frames["shadow"]
	var without: Image = _shadow_frames["no shadow"]
	for y in with_shadow.get_height():
		for x in with_shadow.get_width():
			if without.get_pixel(x, y).get_luminance() - with_shadow.get_pixel(x, y).get_luminance() > 0.08:
				darker += 1
	if darker < SHADOW_PIXELS_FEWEST:
		_problems.append("the head casts no shadow for the wearer: %d pixels darker" % darker)
	print("AVATAR_HEAD_RENDER pixels, left eye then right: %s" % "; ".join(report))
	print("AVATAR_HEAD_RENDER controls, the most head pixels in a view: cull mask not set %d, loaded whole %d; the head's shadow darkens %d pixels of what the wearer sees looking far down" % [
			controls["unmasked"], controls["whole"], darker])
	print("AVATAR_HEAD_RENDER_PASS" if _problems.is_empty() else "AVATAR_HEAD_RENDER_FAIL %s" % "; ".join(_problems))
	quit(0 if _problems.is_empty() else 1)

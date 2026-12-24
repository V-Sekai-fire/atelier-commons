# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Pictures of an avatar's head and hair, for a person to look at: the "before" of hair transparency. Run with a
## window, in client/:
##   godot --path . --script res://tests/cube_sandbox/avatar_capture.gd -- --avatar=PATH --out=DIR
## Saves DIR/<model>_front.png and DIR/<model>_side.png, and says whether the engine has rendering/oit/enabled.

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const Puppet := preload("puppet_pose_source.gd")
const HEAD := Vector3(0.0, 1.6, 0.0)
## Where the camera stands for each picture, about the head. The person faces -Z.
const VIEWS := { "front": Vector3(0.12, 0.02, -0.75), "side": Vector3(0.7, 0.05, 0.25), "body": Vector3(0.9, -0.2, -1.5) }

var _path := ""
var _out := "."
var _avatar: Node3D
var _person: Node3D
var _camera := Camera3D.new()
var _frames := 0
var _shots: Array = []
var _wait := 0


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--avatar="):
			_path = argument.trim_prefix("--avatar=")
		elif argument.begins_with("--out="):
			_out = argument.trim_prefix("--out=")
	_skip_without_avatar()
	DirAccess.make_dir_recursive_absolute(_out)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("#6f86a8")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color.WHITE
	environment.environment.ambient_light_energy = 0.7
	root.add_child(environment)
	var light := DirectionalLight3D.new()
	root.add_child(light)
	light.look_at_from_position(Vector3.ZERO, Vector3(0.3, -1.0, 0.8))
	root.add_child(_camera)
	_shots = VIEWS.keys()


func _process(_delta: float) -> bool:
	if _skipped:
		return true
	_frames += 1
	if _frames == 1:
		_person = Puppet.new()
		root.add_child(_person)
		_avatar = Avatar.new()
		root.add_child(_avatar)
		if not _avatar.setup(_path):
			quit(1)
			return true
		print("AVATAR_CAPTURE rendering/oit/enabled: %s" % ("in this engine, turned on" if Avatar.use_order_independent_transparency()
				else "not in this engine"))
		return false
	_person.poses[0] = Transform3D(Basis.IDENTITY, HEAD)
	# The hands held out in front, as a person holding two controllers.
	_person.poses[1] = Transform3D(Basis.IDENTITY, HEAD + Vector3(-0.22, -0.38, -0.3))
	_person.poses[2] = Transform3D(Basis.IDENTITY, HEAD + Vector3(0.22, -0.2, -0.38))
	_person.sample(1.0 / 60.0, _frames)
	_avatar.follow(_person.parts)
	if _frames < 30:
		return false
	if _wait > 0:
		_wait -= 1
		if _wait == 0:
			var view: String = _shots.pop_front()
			root.get_texture().get_image().save_png("%s/%s_%s.png" % [_out, _path.get_file().get_basename(), view])
		return false
	if _shots.is_empty():
		print("AVATAR_CAPTURE saved to %s" % _out)
		return true
	_camera.look_at_from_position(HEAD + (VIEWS[_shots[0]] as Vector3), HEAD + Vector3(0.0, 0.02, 0.0))
	_wait = 8
	return false


## Without --avatar= the avatar is Mire from the cache outside the tree; when that has not been fetched there is
## nothing to check: said aloud, and not a failure.
func _skip_without_avatar() -> void:
	if _path.is_empty():
		_path = AvatarCache.default_avatar()
	if _path == "none":
		_skipped = true
		print("AVATAR_SKIPPED Mire has not been fetched (tools/fetch_mire_avatar.gd) and no --avatar=<path to a .vrm> is given")
		quit(0)


var _skipped := false

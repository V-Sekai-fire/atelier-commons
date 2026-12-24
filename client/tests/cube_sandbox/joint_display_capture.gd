# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Pictures of the joint display, for a person to look at. Run with a window, in client/:
##   godot --path . --script res://tests/cube_sandbox/joint_display_capture.gd -- --out=DIR
## A small posed skeleton (a spine, an arm with a twisted forearm, a swung hand with two fingers) and three loose
## joints, in the three modes, from the front and from three quarters: DIR/<mode>_<view>.png.

const JointDisplay := preload("res://cube_sandbox/joint_display.gd")
const MODES := { "bones": 1, "bones_and_axes": 2, "full": 3 }
const VIEWS := { "front": Vector3(0.1, 1.2, 1.25), "three_quarter": Vector3(0.95, 1.45, 0.95) }
const TARGET := Vector3(0.1, 1.2, 0.0)

var _display: Node3D
var _camera := Camera3D.new()
var _shots: Array = []
var _wait := 0
var _out := "."


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			_out = argument.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(_out)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("#0b1026")
	root.add_child(environment)
	root.add_child(_camera)
	var skeleton := Skeleton3D.new()
	# name, parent, rest place in the parent
	var bones := [["hips", -1, Vector3(0, 0.8, 0)], ["spine", 0, Vector3(0, 0.25, 0)], ["chest", 1, Vector3(0, 0.25, 0)],
			["upper_arm", 2, Vector3(0.18, 0.1, 0)], ["forearm", 3, Vector3(0.28, 0, 0)], ["hand", 4, Vector3(0.26, 0, 0)],
			["index", 5, Vector3(0.09, 0.0, 0.03)], ["index_tip", 6, Vector3(0.05, 0, 0)],
			["thumb", 5, Vector3(0.04, 0.0, 0.06)], ["thumb_tip", 8, Vector3(0.04, 0, 0.02)],
			["neck", 2, Vector3(0, 0.2, 0)], ["head", 10, Vector3(0, 0.12, 0)], ["head_top", 11, Vector3(0, 0.18, 0)]]
	for index in bones.size():
		skeleton.add_bone(bones[index][0])
		if bones[index][1] >= 0:
			skeleton.set_bone_parent(index, bones[index][1])
		skeleton.set_bone_rest(index, Transform3D(Basis.IDENTITY, bones[index][2]))
		skeleton.set_bone_pose(index, skeleton.get_bone_rest(index))
	# The pose: the upper arm swung down, the forearm twisted a quarter turn, the hand swung, the head turned.
	skeleton.set_bone_pose_rotation(3, Quaternion(Vector3.BACK, deg_to_rad(-35.0)))
	skeleton.set_bone_pose_rotation(4, Quaternion(Vector3.RIGHT, deg_to_rad(90.0)))
	skeleton.set_bone_pose_rotation(5, Quaternion(Vector3.UP, deg_to_rad(30.0)))
	skeleton.set_bone_pose_rotation(11, Quaternion(Vector3.UP, deg_to_rad(40.0)))
	root.add_child(skeleton)
	_display = JointDisplay.new()
	root.add_child(_display)
	var loose: Array[Transform3D] = [Transform3D(Basis(Vector3.UP, 0.6), Vector3(-0.45, 1.5, 0.0)),
			Transform3D(Basis(Vector3(1, 1, 0).normalized(), 0.9), Vector3(-0.65, 1.1, 0.1)),
			Transform3D(Basis(Vector3.BACK, -0.7), Vector3(-0.25, 1.1, 0.1))]
	_display.set_loose_joints(loose)
	for mode_name: String in MODES:
		for view_name: String in VIEWS:
			_shots.append([mode_name, view_name])


func _process(_delta: float) -> bool:
	if _wait > 0:
		_wait -= 1
		if _wait == 0:
			var shot: Array = _shots.pop_front()
			root.get_texture().get_image().save_png("%s/%s_%s.png" % [_out, shot[0], shot[1]])
		return false
	if _shots.is_empty():
		print("JOINT_DISPLAY_CAPTURE saved to %s" % _out)
		return true
	_display.mode = MODES[_shots[0][0]]
	_camera.look_at_from_position(VIEWS[_shots[0][1]], TARGET)
	_wait = 6
	return false

# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The twist constraints of a VRM 1.0 file against numbers worked out by hand: no file, no window. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/twist_constraints_test.gd
## An arm along X in the file, twisted by 80 degrees about itself and then swung by 40 about Z. A bone that follows its
## roll by half is twisted by 40 about X and not swung. The same must come out on a skeleton whose bones were given other
## axes when it was loaded.

const Constraint := preload("res://addons/vrm/node_constraint/bone_node_constraint.gd")
const LIMIT_DEGREES := 0.01

var _failed := false


func _process(_delta: float) -> bool:
	for turned: bool in [false, true]:
		var named := "axes changed on loading" if turned else "the file's axes"
		var half := _roll({ "rollAxis": "X", "source": 0, "weight": 0.5 }, turned)
		_check(_apart(half, 40.0) < LIMIT_DEGREES, "%s: half the roll of 80 degrees is 40, off by %.4f" % [named, _apart(half, 40.0)])
		var whole := _roll({ "rollAxis": "X", "source": 0 }, turned)
		_check(_apart(whole, 80.0) < LIMIT_DEGREES, "%s: the whole roll is 80, off by %.4f" % [named, _apart(whole, 80.0)])
		_check(_apart(whole, 40.0) > 1.0, "control: a weight that is not read is seen, %.1f degrees off" % _apart(whole, 40.0))
		var aimed := _aim(turned)
		_check(aimed < LIMIT_DEGREES, "%s: the axis that aims points at its source, off by %.4f" % [named, aimed])
	print("TWIST_CONSTRAINTS_%s" % ("FAIL" if _failed else "PASS"))
	quit(1 if _failed else 0)
	return true


## Degrees between a turn in the file's axes and a twist about X by p_degrees.
func _apart(p_turn: Quaternion, p_degrees: float) -> float:
	return rad_to_deg(p_turn.angle_to(Quaternion(Vector3.RIGHT, deg_to_rad(p_degrees))))


## Two bones under a root, the arm and what follows it. p_turned: each has axes of its own instead of the file's.
func _skeleton(p_turned: bool) -> Skeleton3D:
	var skeleton := Skeleton3D.new()
	root.add_child(skeleton)
	var turns: Array[Basis] = [Basis.IDENTITY, Basis.IDENTITY, Basis.IDENTITY]
	if p_turned:
		turns = [Basis(Vector3.UP, 0.7), Basis(Vector3.BACK, PI / 2.0), Basis(Vector3(1.0, 2.0, 3.0).normalized(), 1.1)]
	for bone in 3:
		skeleton.add_bone(["Root", "Arm", "Follower"][bone])
		if bone > 0:
			skeleton.set_bone_parent(bone, 0)
		var holds := turns[0] if bone > 0 else Basis.IDENTITY
		skeleton.set_bone_rest(bone, Transform3D(holds * turns[bone].inverse(), holds * Vector3(0.0, 0.3 * bone, 0.0)))
	skeleton.reset_bone_poses()
	skeleton.set_meta("vrm_pose_diffs", turns)
	return skeleton


func _constraint(p_skeleton: Skeleton3D, p_kind: String, p_parameters: Dictionary) -> Resource:
	var constraint: Resource = Constraint.from_dictionary({ "constraint": { p_kind: p_parameters } })
	constraint.source_bone_name = &"Arm"
	constraint.target_bone_name = &"Follower"
	constraint.source_node_path = root.get_path_to(p_skeleton)
	constraint.target_node_path = root.get_path_to(p_skeleton)
	constraint.set_node_references_from_paths(root)
	return constraint


func _in_file(p_skeleton: Skeleton3D, p_bone: int, p_turn: Quaternion) -> Quaternion:
	var turn := (p_skeleton.get_meta("vrm_pose_diffs")[p_bone] as Basis).get_rotation_quaternion()
	return turn.inverse() * p_turn * turn


func _roll(p_parameters: Dictionary, p_turned: bool) -> Quaternion:
	var skeleton := _skeleton(p_turned)
	var turn := (skeleton.get_meta("vrm_pose_diffs")[1] as Basis).get_rotation_quaternion()
	var arm := Quaternion(Vector3.BACK, deg_to_rad(40.0)) * Quaternion(Vector3.RIGHT, deg_to_rad(80.0))
	skeleton.set_bone_pose_rotation(1, skeleton.get_bone_rest(1).basis.get_rotation_quaternion() * turn * arm * turn.inverse())
	_constraint(skeleton, "roll", p_parameters).evaluate()
	var moved := skeleton.get_bone_rest(2).basis.get_rotation_quaternion().inverse() * skeleton.get_bone_pose_rotation(2)
	var result := _in_file(skeleton, 2, moved)
	skeleton.free()
	return result


func _aim(p_turned: bool) -> float:
	var skeleton := _skeleton(p_turned)
	skeleton.set_bone_pose_position(1, Vector3(0.5, 0.1, -0.4))
	_constraint(skeleton, "aim", { "aimAxis": "NegativeY", "source": 0 }).evaluate()
	var pose := skeleton.get_bone_global_pose(2)
	var axis := pose.basis * (skeleton.get_meta("vrm_pose_diffs")[2] as Basis) * Vector3.DOWN
	var off := rad_to_deg(axis.angle_to(skeleton.get_bone_global_pose(1).origin - pose.origin))
	skeleton.free()
	return off


func _check(p_good: bool, p_said: String) -> void:
	print("%s %s" % ["ok  " if p_good else "FAIL", p_said])
	_failed = _failed or not p_good

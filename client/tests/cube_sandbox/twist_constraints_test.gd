# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The constraints of a VRM 1.0 file, in each of the format's three forms, at the weights 0, 0.5 and 1. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/twist_constraints_test.gd [-- --avatar=PATH]
## First against numbers worked out by hand: an arm along X, twisted by 80 degrees about itself and then swung by 40
## about Z; once on bones with the file's axes and once on bones that were given others when they were loaded.
## Then on the twist sample's own bones, all posed at once, against the format's formulas worked on the file's nodes as
## they stand in its JSON, which know nothing of the importer. Without that file this part is said to be left out.
## The controls: the old faults, put back one at a time, must be seen.

const Constraint := preload("res://addons/vrm/node_constraint/bone_node_constraint.gd")
const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const WEIGHTS: Array[float] = [0.0, 0.5, 1.0]
const LIMIT_DEGREES := 0.01
## A file's rests are 32-bit numbers, down a chain of nodes.
const FILE_LIMIT_DEGREES := 0.05
## The turn of 40 about Z after 80 about X: (cos 20 sin 40, sin 20 sin 40, sin 20 cos 40, cos 20 cos 40), and half of it.
const WHOLE := Quaternion(0.604023, 0.219846, 0.262003, 0.719846)
const HALF := Quaternion(0.325682, 0.118538, 0.141269, 0.927320)
## Turns given to the sample's own bones, in the file's axes: about the axis (not of unit length), in degrees.
const POSES := {
	"leftUpperArm": [Vector3(0.6, 0.3, -0.9), 75.0], "leftLowerArm": [Vector3(0.2, -1.0, 0.1), 60.0], "leftHand": [Vector3(1.0, 0.4, 0.5), 70.0],
	"rightUpperArm": [Vector3(-0.8, 0.2, 0.7), 95.0], "rightLowerArm": [Vector3(0.3, 1.0, 0.2), 40.0], "rightHand": [Vector3(-1.0, 0.3, 0.6), 130.0],
	"leftUpperLeg": [Vector3(1.0, 0.2, 0.1), 50.0], "leftLowerLeg": [Vector3(-1.0, 0.0, 0.1), 65.0], "rightUpperLeg": [Vector3(-1.0, 0.3, 0.2), 25.0],
}

var _path := AvatarCache.twist_sample_path()
var _failed := false


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--avatar="):
			_path = argument.trim_prefix("--avatar=")


func _process(_delta: float) -> bool:
	for turned: bool in [false, true]:
		_by_hand(turned)
	if FileAccess.file_exists(_path):
		_on_the_file()
	else:
		print("left out: %s has not been fetched (tools/fetch_vrm1_samples.gd)" % _path.get_file())
	print("TWIST_CONSTRAINTS_%s" % ("FAIL" if _failed else "PASS"))
	quit(1 if _failed else 0)
	return true


func _by_hand(p_turned: bool) -> void:
	var up := Quaternion(Vector3.BACK, PI / 2.0)
	var none := Quaternion.IDENTITY
	var expected := {
		"roll": [none, Quaternion(Vector3.RIGHT, deg_to_rad(40.0)), Quaternion(Vector3.RIGHT, deg_to_rad(80.0))],
		"rotation": [none, HALF, WHOLE],
		# The source is straight above, a quarter turn about Z from X.
		"aim": [none, Quaternion(Vector3.BACK, PI / 4.0), up],
	}
	var axes := { "roll": { "rollAxis": "X" }, "rotation": {}, "aim": { "aimAxis": "PositiveX" } }
	for kind: String in expected:
		for index in WEIGHTS.size():
			var parameters := { "source": 0, "weight": WEIGHTS[index] }
			parameters.merge(axes[kind])
			var off := rad_to_deg(_turn_by_hand(kind, parameters, p_turned).angle_to((expected[kind][index] as Quaternion).normalized()))
			_check(off < LIMIT_DEGREES, "by hand, %s, %s at %.1f: off by %.4f degrees" % ["other axes" if p_turned else "the file's axes", kind, WEIGHTS[index], off])
	var unread := _turn_by_hand("roll", { "rollAxis": "X", "source": 0 }, p_turned)
	_check(rad_to_deg(unread.angle_to(expected.roll[1])) > 1.0, "control: a weight that is not read is seen")
	if p_turned:
		var deaf := _turn_by_hand("roll", { "rollAxis": "X", "source": 0, "weight": 0.5 }, true, true)
		_check(rad_to_deg(deaf.angle_to(expected.roll[1])) > 1.0, "control: an axis read in the wrong bone's axes is seen")


## How the follower is turned from its rest, in the file's axes. Its two bones are under a root that is turned too.
func _turn_by_hand(p_kind: String, p_parameters: Dictionary, p_turned: bool, p_forget := false) -> Quaternion:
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
		skeleton.set_bone_rest(bone, Transform3D(holds * turns[bone].inverse(), holds * Vector3(0.0, 0.6 - 0.3 * bone if bone > 0 else 0.0, 0.0)))
	skeleton.reset_bone_poses()
	if not p_forget:
		skeleton.set_meta("vrm_pose_diffs", turns)
	skeleton.set_bone_pose_rotation(0, Quaternion(Vector3(1.0, 1.0, 0.0).normalized(), 0.9) * skeleton.get_bone_pose_rotation(0))
	var arm := turns[1].get_rotation_quaternion()
	skeleton.set_bone_pose_rotation(1, skeleton.get_bone_rest(1).basis.get_rotation_quaternion() * arm * WHOLE.normalized() * arm.inverse())
	var constraint: Resource = Constraint.from_dictionary({ "constraint": { p_kind: p_parameters } })
	constraint.source_bone_name = &"Arm"
	constraint.target_bone_name = &"Follower"
	constraint.source_node_path = root.get_path_to(skeleton)
	constraint.target_node_path = root.get_path_to(skeleton)
	constraint.set_node_references_from_paths(root)
	constraint.evaluate()
	var moved := skeleton.get_bone_rest(2).basis.get_rotation_quaternion().inverse() * skeleton.get_bone_pose_rotation(2)
	var turn := turns[2].get_rotation_quaternion()
	skeleton.free()
	return (turn.inverse() * moved * turn).normalized()


func _on_the_file() -> void:
	var file := FileAccess.open(_path, FileAccess.READ)
	file.seek(12)
	var length := file.get_32()
	file.seek(20)
	var json: Dictionary = JSON.parse_string(file.get_buffer(length).get_string_from_utf8())
	var nodes: Array = json.nodes
	var above := PackedInt32Array()
	above.resize(nodes.size())
	above.fill(-1)
	for index in nodes.size():
		for child: float in nodes[index].get("children", []):
			above[int(child)] = index
	var rests: Array[Transform3D] = []
	for node: Dictionary in nodes:
		var r: Array = node.get("rotation", [0.0, 0.0, 0.0, 1.0])
		var t: Array = node.get("translation", [0.0, 0.0, 0.0])
		rests.append(Transform3D(Basis(Quaternion(r[0], r[1], r[2], r[3]).normalized()), Vector3(t[0], t[1], t[2])))
	var model := Avatar.load_model(_path)
	root.add_child(model)
	var skeleton := model.find_child("GeneralSkeleton", true, false) as Skeleton3D
	# The add-on leaves the bones as the file has them against rests that it has turned.
	skeleton.reset_bone_poses()
	var applier: Node = null
	for node: Node in model.find_children("*", "", true, false):
		if node.get("constraints") != null:
			applier = node
	_check(applier != null, "the file's constraints were read")
	if applier == null:
		return
	# The bone of each node, and the turn from the bone's axes in the file to those it has now, from the two rests.
	var humanoid := {}
	for bone: String in json.extensions.VRMC_vrm.humanoid.humanBones:
		humanoid[int(json.extensions.VRMC_vrm.humanoid.humanBones[bone].node)] = bone
	var bones := PackedInt32Array()
	var turns: Array[Quaternion] = []
	for index in nodes.size():
		var named: String = nodes[index].get("name", "")
		if humanoid.has(index):
			named = (humanoid[index] as String).left(1).to_upper() + (humanoid[index] as String).substr(1)
		var bone := skeleton.find_bone(named)
		bones.append(bone)
		turns.append(Quaternion.IDENTITY if bone < 0 else skeleton.get_bone_global_rest(bone).basis.get_rotation_quaternion().inverse()
				* _global(index, rests, above).basis.get_rotation_quaternion())
	var poses := rests.duplicate()
	for index: int in humanoid:
		if POSES.has(humanoid[index]):
			var turn := Quaternion((POSES[humanoid[index]][0] as Vector3).normalized(), deg_to_rad(POSES[humanoid[index]][1]))
			poses[index].basis = rests[index].basis * Basis(turn)
			skeleton.set_bone_pose_rotation(bones[index], skeleton.get_bone_rest(bones[index]).basis.get_rotation_quaternion() * turns[index] * turn * turns[index].inverse())
	for weight: float in [-1.0] + WEIGHTS:
		var worst := { "aim": 0.0, "roll": 0.0, "rotation": 0.0 }
		var counts := { "aim": 0, "roll": 0, "rotation": 0 }
		var expected := poses.duplicate()
		var kinds := {}
		for index in nodes.size():
			var held: Dictionary = nodes[index].get("extensions", {}).get("VRMC_node_constraint", {}).get("constraint", {})
			# The sample has no constraint of the third form: its rolls are read as rotations too.
			for kind: String in held:
				kinds[index] = kind
				expected[index].basis = Basis(_by_the_format(kind, held[kind], index, rests, poses, above, weight))
		for constraint: Resource in applier.constraints:
			if weight >= 0.0:
				constraint.weight = weight
		applier.call("do_process")
		for index: int in kinds:
			var off := _off(skeleton, bones[index], turns[index], _global(index, expected, above))
			worst[kinds[index]] = maxf(worst[kinds[index]], off)
			counts[kinds[index]] += 1
		var said := "the file's weights" if weight < 0.0 else "weight %.1f" % weight
		for kind: String in ["aim", "roll"]:
			_check(counts[kind] > 0 and worst[kind] < FILE_LIMIT_DEGREES, "the file's own bones, %s, %d of %s: off by at most %.4f degrees" % [said, counts[kind], kind, worst[kind]])
		if weight < 0.0:
			for constraint: Resource in applier.constraints:
				constraint.weight = 1.0
			applier.call("do_process")
			var seen := 0.0
			for index: int in kinds:
				seen = maxf(seen, _off(skeleton, bones[index], turns[index], _global(index, expected, above)))
			_check(seen > 1.0, "control: every weight taken as 1 is seen on the file, %.1f degrees" % seen)
			continue
		_rotations(skeleton, applier, nodes, rests, poses, above, bones, turns, weight)
	model.free()


## The sample's rolls, read as constraints of the third form.
func _rotations(p_skeleton: Skeleton3D, p_applier: Node, p_nodes: Array, p_rests: Array, p_poses: Array, p_above: PackedInt32Array,
		p_bones: PackedInt32Array, p_turns: Array[Quaternion], p_weight: float) -> void:
	var expected := p_poses.duplicate()
	var rolls := PackedInt32Array()
	for index in p_nodes.size():
		var held: Dictionary = p_nodes[index].get("extensions", {}).get("VRMC_node_constraint", {}).get("constraint", {})
		for kind: String in held:
			var as_kind := "rotation" if kind == "roll" else kind
			expected[index].basis = Basis(_by_the_format(as_kind, held[kind], index, p_rests, p_poses, p_above, p_weight))
			if kind == "roll":
				rolls.append(index)
	var changed: Array = p_applier.constraints.filter(func(p_constraint: Resource) -> bool: return p_constraint.constraint_type == Constraint.ConstraintType.ROLL)
	for form: int in [Constraint.ConstraintType.ROTATION, Constraint.ConstraintType.ROLL]:
		for constraint: Resource in changed:
			constraint.constraint_type = form
			constraint.set_node_references_from_paths(p_applier)
		if form == Constraint.ConstraintType.ROTATION:
			p_applier.call("do_process")
			var worst := 0.0
			for index in rolls:
				worst = maxf(worst, _off(p_skeleton, p_bones[index], p_turns[index], _global(index, expected, p_above)))
			_check(rolls.size() > 0 and worst < FILE_LIMIT_DEGREES, "the file's own bones, weight %.1f, %d as rotation: off by at most %.4f degrees" % [p_weight, rolls.size(), worst])


func _off(p_skeleton: Skeleton3D, p_bone: int, p_turn: Quaternion, p_expected: Transform3D) -> float:
	var is_now := p_skeleton.get_bone_global_pose(p_bone).basis.get_rotation_quaternion() * p_turn
	return rad_to_deg(is_now.normalized().angle_to(p_expected.basis.get_rotation_quaternion()))


## VRMC_node_constraint 1.0, on the file's nodes: the local turn of node p_index.
func _by_the_format(p_kind: String, p_parameters: Dictionary, p_index: int, p_rests: Array, p_poses: Array, p_above: PackedInt32Array, p_weight: float) -> Quaternion:
	var source := int(p_parameters.source)
	var weight: float = p_weight if p_weight >= 0.0 else p_parameters.get("weight", 1.0)
	var rest: Quaternion = p_rests[p_index].basis.get_rotation_quaternion()
	var source_rest: Quaternion = p_rests[source].basis.get_rotation_quaternion()
	var moved: Quaternion = source_rest.inverse() * p_poses[source].basis.get_rotation_quaternion()
	match p_kind:
		"rotation":
			return rest.slerp(rest * moved, weight)
		"roll":
			var axis: Vector3 = { "X": Vector3.RIGHT, "Y": Vector3.UP, "Z": Vector3.BACK }[p_parameters.rollAxis]
			var in_parent := source_rest * moved * source_rest.inverse()
			var in_target := rest.inverse() * in_parent * rest
			return rest.slerp(rest * Quaternion(axis, (in_target * axis).normalized()).inverse() * in_target, weight)
	var aim: String = p_parameters.aimAxis
	var along: Vector3 = { "X": Vector3.RIGHT, "Y": Vector3.UP, "Z": Vector3.BACK }[aim.right(1)] * (1.0 if aim.begins_with("Positive") else -1.0)
	var parent := _global(p_above[p_index], p_poses, p_above)
	var holds := parent.basis.get_rotation_quaternion()
	var to: Vector3 = (_global(source, p_poses, p_above).origin - parent * p_poses[p_index].origin).normalized()
	return rest.slerp(holds.inverse() * Quaternion((holds * rest * along).normalized(), to) * holds * rest, weight)


static func _global(p_index: int, p_locals: Array, p_above: PackedInt32Array) -> Transform3D:
	var place := Transform3D.IDENTITY
	while p_index >= 0:
		place = p_locals[p_index] * place
		p_index = p_above[p_index]
	return place


func _check(p_good: bool, p_said: String) -> void:
	print("%s %s" % ["ok  " if p_good else "FAIL", p_said])
	_failed = _failed or not p_good

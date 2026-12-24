# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The joint display's geometry, read back. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/joint_display_test.gd
## A chain of three joints; the middle one is rolled 90 degrees about its bone and swung 30 degrees. From the
## generated geometry: the octahedron's marked corner turned 90 degrees, the twist arc spans 90 degrees, the swing
## arc spans 30 degrees, and the tripod's arms are the joint's own axes. Two planted defects must fail: a bone that
## ignores roll, and a tripod in the parent's frame. Then the cost of a 55-bone skeleton, display off and on.

const JointDisplay := preload("res://cube_sandbox/joint_display.gd")
const TOLERANCE_RADIANS := deg_to_rad(0.5)
const ROLL := deg_to_rad(90.0)
const SWING := deg_to_rad(30.0)

var _problems := PackedStringArray()
var _checks := 0


func _expect(p_condition: bool, p_what: String) -> bool:
	_checks += 1
	if not p_condition:
		_problems.append(p_what)
	return p_condition


func _chain() -> Skeleton3D:
	var skeleton := Skeleton3D.new()
	for index in 3:
		skeleton.add_bone("joint_%d" % index)
		if index > 0:
			skeleton.set_bone_parent(index, index - 1)
		# The bones run along a slanted line, so no axis of the joints is the bone by luck.
		skeleton.set_bone_rest(index, Transform3D(Basis(Vector3(0.0, 0.0, 1.0), 0.3), Vector3(0.1, 0.3, 0.05)))
		skeleton.set_bone_pose(index, skeleton.get_bone_rest(index))
	root.add_child(skeleton)
	return skeleton


## A bone's pose in the skeleton, from the poses set: the skeleton itself brings its own up to date only once a
## frame.
static func _global(p_skeleton: Skeleton3D, p_bone: int) -> Transform3D:
	var pose := p_skeleton.get_bone_pose(p_bone)
	var parent := p_skeleton.get_bone_parent(p_bone)
	return pose if parent < 0 else _global(p_skeleton, parent) * pose


## The angle from p_from to p_to about p_axis.
static func _angle_about(p_from: Vector3, p_to: Vector3, p_axis: Vector3) -> float:
	var from := (p_from - p_axis * p_from.dot(p_axis)).normalized()
	var to := (p_to - p_axis * p_to.dot(p_axis)).normalized()
	return from.signed_angle_to(to, p_axis)


## The middle joint's marks. p_follow_roll and p_parent_frame plant the two defects.
func _measure(p_skeleton: Skeleton3D, p_follow_roll: bool, p_parent_frame: bool) -> Dictionary:
	var child: Vector3 = p_skeleton.get_bone_rest(2).origin
	var axis_local := child.normalized()
	var rest := p_skeleton.get_bone_rest(1)
	# At rest, then rolled only, then rolled and swung.
	p_skeleton.set_bone_pose(1, rest)
	p_skeleton.force_update_all_bone_transforms()
	var rest_shape: Dictionary = JointDisplay.bone_shape(_global(p_skeleton, 1), child, p_follow_roll)
	p_skeleton.set_bone_pose_rotation(1, rest.basis.get_rotation_quaternion() * Quaternion(axis_local, ROLL))
	p_skeleton.force_update_all_bone_transforms()
	var rolled_shape: Dictionary = JointDisplay.bone_shape(_global(p_skeleton, 1), child, p_follow_roll)
	var swing_axis: Vector3 = JointDisplay.secondary_axis(axis_local)
	p_skeleton.set_bone_pose_rotation(1, rest.basis.get_rotation_quaternion() * Quaternion(swing_axis, SWING)
			* Quaternion(axis_local, ROLL))
	p_skeleton.force_update_all_bone_transforms()
	var joint := _global(p_skeleton, 1)
	var parent := _global(p_skeleton, 0)
	var marks: Dictionary = JointDisplay.joint_marks(joint, parent, rest, child)
	var twist_arc: PackedVector3Array = marks.twist_arc
	var swing_arc: PackedVector3Array = marks.swing_arc
	var centre: Vector3 = marks.shape.root + marks.shape.axis * marks.shape.length * JointDisplay.RING_ALONG
	return {
		roll_turn = _angle_about(rest_shape.marked - rest_shape.root, rolled_shape.marked - rolled_shape.root, rest_shape.axis),
		twist_span = 0.0 if twist_arc.size() < 2 else _angle_about(twist_arc[0] - centre,
				twist_arc[twist_arc.size() - 1] - centre, marks.shape.axis),
		twist_ends_at_mark = twist_arc.size() >= 2 and (twist_arc[twist_arc.size() - 1] - centre).normalized().dot(
				((marks.shape.marked as Vector3) - centre).normalized()) > 0.9999,
		swing_span = 0.0 if swing_arc.size() < 2 else (swing_arc[0] - joint.origin).angle_to(
				swing_arc[swing_arc.size() - 1] - joint.origin),
		swing_ends_on_bone = swing_arc.size() >= 2 and (swing_arc[swing_arc.size() - 1] - joint.origin).normalized().dot(
				marks.shape.axis) > 0.9999,
		arms = JointDisplay.tripod(joint, parent, 0.1, p_parent_frame),
		basis = joint.basis.orthonormalized(),
	}


func _roll_is_right(p_measure: Dictionary) -> bool:
	return absf(p_measure.roll_turn - ROLL) <= TOLERANCE_RADIANS


func _axes_are_right(p_measure: Dictionary) -> bool:
	var basis: Basis = p_measure.basis
	for index in 3:
		if ((p_measure.arms[index] as Vector3) / 0.1).distance_to(basis[index]) > 1e-6:
			return false
	return true


var _frames := 0


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 1:
		_cost_skeleton = _humanoid()
	if _frames < 4:
		return false
	_run()
	return true


func _run() -> void:
	var skeleton := _chain()
	var measure := _measure(skeleton, true, false)
	_expect(_roll_is_right(measure), "the marked corner turned %.2f degrees, not 90" % rad_to_deg(measure.roll_turn))
	_expect(absf(measure.twist_span - ROLL) <= TOLERANCE_RADIANS, "the twist arc spans %.2f degrees, not 90" % rad_to_deg(measure.twist_span))
	_expect(measure.twist_ends_at_mark, "the twist arc does not end at the bone's mark")
	_expect(absf(measure.swing_span - SWING) <= TOLERANCE_RADIANS, "the swing arc spans %.2f degrees, not 30" % rad_to_deg(measure.swing_span))
	_expect(measure.swing_ends_on_bone, "the swing arc does not end on the bone")
	_expect(_axes_are_right(measure), "the tripod's arms are not the joint's own axes")
	# At rest it is quiet: no arcs.
	skeleton.set_bone_pose(1, skeleton.get_bone_rest(1))
	skeleton.force_update_all_bone_transforms()
	var quiet: Dictionary = JointDisplay.joint_marks(_global(skeleton, 1), _global(skeleton, 0),
			skeleton.get_bone_rest(1), skeleton.get_bone_rest(2).origin)
	_expect((quiet.twist_arc as PackedVector3Array).is_empty() and (quiet.swing_arc as PackedVector3Array).is_empty(),
			"a joint at rest has an arc")
	print("JOINT_DISPLAY roll %.2f, twist arc %.2f, swing arc %.2f degrees" % [rad_to_deg(measure.roll_turn),
			rad_to_deg(measure.twist_span), rad_to_deg(measure.swing_span)])
	# The label: the joint pointed at is named, and a pointer aimed away names none (the control).
	var places: Array = []
	for bone in 3:
		places.append([skeleton.get_bone_name(bone), _global(skeleton, bone).origin])
	var hand := Vector3(0.4, 0.5, 1.0)
	var at_middle: Array = JointDisplay.pointed_joint(places, Transform3D(Basis.IDENTITY, hand).looking_at(places[1][1], Vector3.UP)
			* Transform3D(Basis(Vector3.UP, deg_to_rad(2.0)), Vector3.ZERO))
	_expect(not at_middle.is_empty() and at_middle[0] == "joint_1", "the joint pointed at is not named joint_1: %s" % [at_middle])
	var away: Array = JointDisplay.pointed_joint(places, Transform3D(Basis.IDENTITY, hand).looking_at(places[1][1], Vector3.UP)
			* Transform3D(Basis(Vector3.UP, deg_to_rad(30.0)), Vector3.ZERO))
	_expect(away.is_empty(), "a pointer aimed 30 degrees away names a joint")
	# The planted defects: each must fail its own assertion, or the check sees nothing.
	var round_bone := _measure(skeleton, false, false)
	var roll_caught := not _roll_is_right(round_bone)
	print("JOINT_DISPLAY planted \"a bone that ignores roll\": %s (it turned %.2f degrees)" % [
			"caught" if roll_caught else "NOT CAUGHT", rad_to_deg(round_bone.roll_turn)])
	var parent_frame := _measure(skeleton, true, true)
	var axes_caught := not _axes_are_right(parent_frame)
	print("JOINT_DISPLAY planted \"the tripod in the parent's frame\": %s" % ("caught" if axes_caught else "NOT CAUGHT"))
	_expect(roll_caught, "the roll assertion passes on a bone that ignores roll")
	_expect(axes_caught, "the axis assertion passes on a tripod in the parent's frame")
	skeleton.queue_free()
	_measure_cost()
	if _problems.is_empty():
		print("JOINT_DISPLAY_PASS %d checks" % _checks)
	else:
		print("JOINT_DISPLAY_FAIL %s" % "; ".join(_problems))
	quit(0 if _problems.is_empty() else 1)


## Building the geometry of a 55-bone skeleton, every frame, with every mark on. Headless: no drawing is timed.
var _cost_skeleton: Skeleton3D


func _humanoid() -> Skeleton3D:
	var skeleton := Skeleton3D.new()
	for index in 55:
		skeleton.add_bone("bone_%d" % index)
		if index > 0:
			skeleton.set_bone_parent(index, (index - 1) / 2)
		skeleton.set_bone_rest(index, Transform3D(Basis.IDENTITY, Vector3(0.03 * (index % 3 - 1), 0.12, 0.02)))
		skeleton.set_bone_pose_rotation(index, Quaternion(Vector3(0.3, 0.8, 0.5).normalized(), 0.5))
		skeleton.set_bone_pose_position(index, skeleton.get_bone_rest(index).origin)
	root.add_child(skeleton)
	return skeleton


func _measure_cost() -> void:
	var skeleton := _cost_skeleton
	var display := JointDisplay.new()
	root.add_child(display)
	display._on_node_added(skeleton)
	var costs := {}
	for mode: int in [JointDisplay.Mode.OFF, JointDisplay.Mode.BONES, JointDisplay.Mode.FULL]:
		display.mode = mode
		var primitives := 0
		var started := Time.get_ticks_usec()
		for frame in 200:
			primitives = display.rebuild()
		costs[mode] = [(Time.get_ticks_usec() - started) / 200.0 / 1000.0, primitives]
	print("JOINT_DISPLAY 55 bones, ms a frame to build: off %.3f, bones %.3f (%d lines and triangles), full %.3f (%d)" % [
			costs[0][0], costs[1][0], costs[1][1], costs[3][0], costs[3][1]])

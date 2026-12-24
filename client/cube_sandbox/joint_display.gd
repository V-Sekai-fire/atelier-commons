# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends Node3D
## Joints drawn so that a bone's roll and a joint's rotation can be read at a glance, in the form riggers know:
## each bone an octahedron from its joint to the child joint, with a square cross-section that visibly turns when
## the bone rolls, and each joint's own axes as a small tripod, X red, Y green, Z blue. Past a small threshold, the
## joint's rotation away from rest is shown as twist (an arc around the bone, from where its mark would be at rest
## to where it is) and swing (a ghost of the bone at rest and an arc from it to the bone).
##
## The bone's primary axis is the direction to the child, not an assumed convention: glTF and VRM skeletons fix
## none. Its secondary axis, which the tinted face marks, is the joint's own axis least along the bone.
##
## It draws every Skeleton3D that enters the tree, and the joints handed to set_loose_joints (a tracked head and
## hands have no bones between them: they get tripods alone).

const Pointing := preload("pointing.gd")

enum Mode { OFF, BONES, BONES_AND_AXES, FULL }

## The octahedron's widest ring, as fractions of the bone's length: where along it, and how far out.
const RING_ALONG := 0.1
const RING_OUT := 0.1
## A tripod's arm as a fraction of the bone's length, and its least length, so a short bone's still reads.
const AXES_ALONG_BONE := 0.35
const AXES_LEAST_METRES := 0.04
const LOOSE_AXES_METRES := 0.12
## A tripod's arm is never shorter than this fraction of its distance from the camera, so it reads across a room.
const AXES_LEAST_OF_DISTANCE := 0.025
## The twist arc's radius: this many times the bone's half width, and never less than the floor.
const TWIST_RADIUS_WIDTHS := 3.0
const TWIST_RADIUS_LEAST_METRES := 0.035
## Twist and swing are drawn only past this, so a skeleton at rest is bones and tripods.
const QUIET_RADIANS := deg_to_rad(5.0)
const ARC_STEP_RADIANS := deg_to_rad(7.5)
## Fixed, whatever the scheme: X red, Y green, Z blue, in shades that hold on a dark and on a light background.
## The ends differ too, for an eye that cannot tell red from green: X ends in a cone, Y in a cube, Z in a ball.
const AXIS_COLORS: Array[Color] = [Color("#e5484d"), Color("#3fa34d"), Color("#3e7bfa")]
## A joint is the one pointed at when it is the nearest the pointer's ray by angle, within this cone.
const POINTED_RADIANS := deg_to_rad(4.0)

var mode := Mode.OFF:
	set(p_mode):
		mode = p_mode
		visible = mode != Mode.OFF
## Draws over everything, so a body does not hide its own bones.
var in_front := true:
	set(p_in_front):
		in_front = p_in_front
		_material.no_depth_test = in_front
## From the design system's scheme: the bones, the tinted roll mark, and the twist and swing marks.
var bone_color := Color("#efe6d2")
var mark_color := Color("#5fc2b6")
## The pointer (a hand's pose, aiming along its -Z), or null: the joint it points at shows its bone's name.
var pointer: Variant
var _label := Label3D.new()
## Joints with no skeleton: Array of Transform3D, in the world.
var _loose_joints: Array[Transform3D] = []
var _skeletons: Array[Skeleton3D] = []
## skeleton -> its bones' poses as of its last update, modifiers included.
var _updated_poses := {}
var _mesh := ImmediateMesh.new()
var _material := StandardMaterial3D.new()
var _instance := MeshInstance3D.new()
## The geometry of one frame: line ends and triangle corners with their colours.
var _lines := PackedVector3Array()
var _line_colors := PackedColorArray()
var _triangles := PackedVector3Array()
var _triangle_colors := PackedColorArray()


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.vertex_color_use_as_albedo = true
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.no_depth_test = in_front
	_material.render_priority = 10
	_instance.mesh = _mesh
	_instance.material_override = _material
	_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_instance)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.fixed_size = true
	_label.pixel_size = 0.0012
	_label.visible = false
	add_child(_label)
	visible = mode != Mode.OFF
	get_tree().node_added.connect(_on_node_added)
	for node in get_tree().root.find_children("*", "Skeleton3D", true, false):
		_on_node_added(node)


func _on_node_added(p_node: Node) -> void:
	if p_node is Skeleton3D and not _skeletons.has(p_node):
		_skeletons.append(p_node)
		(p_node as Skeleton3D).skeleton_updated.connect(_on_skeleton_updated.bind(p_node))


## What skeleton modifiers do to the bones (arms solved, springs swung) lasts only while the skeleton updates, so
## the poses are taken then: read later, the bones are as they were before the modifiers.
func _on_skeleton_updated(p_skeleton: Skeleton3D) -> void:
	if mode == Mode.OFF:
		return
	var poses: Array[Transform3D] = []
	for bone in p_skeleton.get_bone_count():
		poses.append(p_skeleton.get_bone_global_pose(bone))
	_updated_poses[p_skeleton.get_instance_id()] = poses


func _bone_pose(p_skeleton: Skeleton3D, p_bone: int) -> Transform3D:
	var poses: Array = _updated_poses.get(p_skeleton.get_instance_id(), [])
	return poses[p_bone] if p_bone < poses.size() else p_skeleton.get_bone_global_pose(p_bone)


func cycle_mode() -> void:
	mode = ((mode + 1) % Mode.size()) as Mode
	print("cube sandbox: joint display %s" % (Mode.keys()[mode] as String).to_lower())


func set_loose_joints(p_joints: Array[Transform3D]) -> void:
	_loose_joints = p_joints


# ---- the geometry, as plain functions a check can read -----------------------------------------------------

## Of p_joints, each [name, place in the world], the one p_pointer points at, or [] when it points at none: the
## client's cone pick (pointing.gd), with the joints' own, narrower cone.
static func pointed_joint(p_joints: Array, p_pointer: Transform3D) -> Array:
	var places: Array = []
	for joint: Array in p_joints:
		places.append(joint[1])
	var picked: int = Pointing.cone_pick(p_pointer, places, POINTED_RADIANS)
	return [] if picked < 0 else p_joints[picked]


## The joint's own axis least along the bone, squared to it: the bone's secondary axis, in the joint's frame.
static func secondary_axis(p_bone_axis: Vector3) -> Vector3:
	var best := Vector3.RIGHT
	for candidate: Vector3 in [Vector3.RIGHT, Vector3.BACK, Vector3.UP]:
		if absf(candidate.dot(p_bone_axis)) < absf(best.dot(p_bone_axis)) - 1e-6:
			best = candidate
	return (best - p_bone_axis * best.dot(p_bone_axis)).normalized()


## The octahedron of the bone from a joint to one child: { root, tip, ring: the four corners of its square
## section, marked: the corner on the secondary axis's side }. p_child: the child's place in the joint's frame.
## p_follow_roll false draws a bone that ignores the joint's roll, as a round or stick bone does.
static func bone_shape(p_joint: Transform3D, p_child: Vector3, p_follow_roll := true) -> Dictionary:
	var joint := p_joint.orthonormalized()
	var axis_local := p_child.normalized()
	var length := (p_joint * p_child).distance_to(p_joint.origin)
	var axis := (joint.basis * axis_local).normalized()
	var side := joint.basis * secondary_axis(axis_local)
	if not p_follow_roll:
		var up := Vector3.UP if absf(axis.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
		side = (up - axis * up.dot(axis)).normalized()
	var other := axis.cross(side)
	var centre := joint.origin + axis * length * RING_ALONG
	var out := length * RING_OUT
	var ring: Array[Vector3] = [centre + side * out, centre + other * out, centre - side * out, centre - other * out]
	return { root = joint.origin, tip = joint.origin + axis * length, ring = ring, marked = ring[0], axis = axis,
			length = length }


## The three arms of a joint's tripod, each a vector from the joint: its own X, Y and Z. p_in_parent_frame draws
## the parent's axes instead, which is wrong and is what a check plants.
static func tripod(p_joint: Transform3D, p_parent: Transform3D, p_length: float, p_in_parent_frame := false) -> Array[Vector3]:
	var basis := (p_parent if p_in_parent_frame else p_joint).basis.orthonormalized()
	return [basis.x * p_length, basis.y * p_length, basis.z * p_length]


## A joint's rotation away from rest as a twist about the bone, then a swing of the bone: { twist: radians,
## swing: radians, swing_rotation: Quaternion }, with p_rest and p_pose the joint's rest and present rotations in
## its parent's frame, and p_bone_axis the bone's direction in the joint's own frame.
static func twist_and_swing(p_rest: Basis, p_pose: Basis, p_bone_axis: Vector3) -> Dictionary:
	var turned := (p_rest.orthonormalized().inverse() * p_pose.orthonormalized()).get_rotation_quaternion()
	var along := Vector3(turned.x, turned.y, turned.z).dot(p_bone_axis)
	var twist_angle := wrapf(2.0 * atan2(along, turned.w), -PI, PI)
	var swing := (turned * Quaternion(p_bone_axis, twist_angle).inverse()).normalized()
	return { twist = twist_angle, swing = swing.get_angle(), swing_rotation = swing }


## The points of an arc about p_axis through p_centre, from p_from (a vector out from the centre) over p_angle.
static func arc(p_centre: Vector3, p_axis: Vector3, p_from: Vector3, p_angle: float) -> PackedVector3Array:
	var points := PackedVector3Array()
	var steps := maxi(int(ceil(absf(p_angle) / ARC_STEP_RADIANS)), 1)
	for step in steps + 1:
		points.append(p_centre + p_from.rotated(p_axis, p_angle * step / steps))
	return points


## Everything drawn for one joint and one of its children, as data: the bone, the twist arc (empty when quiet),
## the rest bone's tip and the swing arc (empty when quiet).
static func joint_marks(p_joint: Transform3D, p_parent: Transform3D, p_rest: Transform3D, p_child: Vector3) -> Dictionary:
	var shape := bone_shape(p_joint, p_child)
	var axis_local := p_child.normalized()
	var local := p_parent.orthonormalized().affine_inverse() * p_joint.orthonormalized()
	var turn := twist_and_swing(p_rest.basis, local.basis, axis_local)
	var marks := { shape = shape, turn = turn, twist_arc = PackedVector3Array(), swing_arc = PackedVector3Array(),
			rest_tip = shape.tip }
	var axis: Vector3 = shape.axis
	var length: float = shape.length
	var out: Vector3 = (shape.marked as Vector3) - ((shape.root as Vector3) + axis * length * RING_ALONG)
	if absf(turn.twist) > QUIET_RADIANS:
		# From where the mark would be with the twist taken out, round the bone to where it is.
		var radius := maxf(out.length() * TWIST_RADIUS_WIDTHS, TWIST_RADIUS_LEAST_METRES)
		marks.twist_arc = arc((shape.root as Vector3) + axis * length * RING_ALONG, axis,
				out.normalized().rotated(axis, -turn.twist) * radius, turn.twist)
	var rest_axis := (p_parent.basis.orthonormalized() * p_rest.basis.orthonormalized() * axis_local).normalized()
	marks.rest_tip = (shape.root as Vector3) + rest_axis * length
	if turn.swing > QUIET_RADIANS:
		var about := rest_axis.cross(axis)
		if about.length() > 1e-6:
			marks.swing_arc = arc(shape.root, about.normalized(), rest_axis * length * 0.6, rest_axis.angle_to(axis))
	return marks


# ---- the drawing ---------------------------------------------------------------------------------------------

func _line(p_from: Vector3, p_to: Vector3, p_color: Color) -> void:
	_lines.append(p_from)
	_lines.append(p_to)
	_line_colors.append(p_color)
	_line_colors.append(p_color)


func _triangle(p_a: Vector3, p_b: Vector3, p_c: Vector3, p_color: Color) -> void:
	for corner: Vector3 in [p_a, p_b, p_c]:
		_triangles.append(corner)
		_triangle_colors.append(p_color)


func _polyline(p_points: PackedVector3Array, p_color: Color) -> void:
	for index in range(1, p_points.size()):
		_line(p_points[index - 1], p_points[index], p_color)


func _draw_bone(p_marks: Dictionary) -> void:
	var shape: Dictionary = p_marks.shape
	var ring: Array[Vector3] = shape.ring
	for index in 4:
		var next := ring[(index + 1) % 4]
		_line(shape.root, ring[index], bone_color)
		_line(ring[index], shape.tip, bone_color)
		_line(ring[index], next, bone_color)
		_triangle(shape.root, ring[index], next, Color(bone_color, 0.18))
		_triangle(shape.tip, ring[index], next, Color(bone_color, 0.18))
	# The roll mark: one long face beside the secondary axis's corner, and that corner's edge. A quarter turn of
	# roll puts the tinted face where a plain one was.
	_triangle(shape.tip, ring[0], ring[1], Color(mark_color, 0.85))
	_triangle(shape.root, ring[0], ring[1], Color(mark_color, 0.85))
	_line(ring[0], shape.tip, mark_color)
	if mode != Mode.FULL:
		return
	if not (p_marks.twist_arc as PackedVector3Array).is_empty():
		# A filled sector from the rest mark round to the mark, with a tick where rest is.
		var arc_points: PackedVector3Array = p_marks.twist_arc
		var centre: Vector3 = shape.root + shape.axis * shape.length * RING_ALONG
		for index in range(1, arc_points.size()):
			_triangle(centre, arc_points[index - 1], arc_points[index], Color(mark_color, 0.45))
		_polyline(arc_points, mark_color)
		_line(centre, arc_points[arc_points.size() - 1], mark_color)
		_line(centre, centre + (arc_points[0] - centre) * 1.25, bone_color)
	if not (p_marks.swing_arc as PackedVector3Array).is_empty():
		_line(shape.root, p_marks.rest_tip, Color(bone_color, 0.35))
		_polyline(p_marks.swing_arc, Color(bone_color, 0.7))


## An arm's length at p_origin: what was asked, or more when the camera is far.
func _arm_length(p_origin: Vector3, p_wanted: float) -> float:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null:
		return p_wanted
	return maxf(p_wanted, camera.global_position.distance_to(p_origin) * AXES_LEAST_OF_DISTANCE)


## A tripod with its three different ends: a cone on X, a cube on Y, a ball on Z.
func _draw_tripod(p_origin: Vector3, p_arms: Array[Vector3]) -> void:
	for index in 3:
		var arm := p_arms[index]
		var color := AXIS_COLORS[index]
		var end := p_origin + arm
		var size := arm.length() * 0.16
		var a := p_arms[(index + 1) % 3].normalized() * size
		var b := p_arms[(index + 2) % 3].normalized() * size
		var along := arm.normalized() * size
		_line(p_origin, end, color)
		match index:
			0:
				for corner: Array in [[a, b], [b, -a], [-a, -b], [-b, a]]:
					_triangle(end + along * 2.0, end + corner[0], end + corner[1], color)
			1:
				for sign: float in [-1.0, 1.0]:
					_triangle(end + along * sign + a + b, end + along * sign - a + b, end + along * sign - a - b, color)
					_triangle(end + along * sign + a + b, end + along * sign - a - b, end + along * sign + a - b, color)
					_triangle(end + a * sign + along + b, end + a * sign - along + b, end + a * sign - along - b, color)
					_triangle(end + a * sign + along + b, end + a * sign - along - b, end + a * sign + along - b, color)
					_triangle(end + b * sign + along + a, end + b * sign - along + a, end + b * sign - along - a, color)
					_triangle(end + b * sign + along + a, end + b * sign - along - a, end + b * sign + along - a, color)
			2:
				for top: Vector3 in [along * 1.4, -along * 1.4]:
					for corner: Array in [[a, b], [b, -a], [-a, -b], [-b, a]]:
						_triangle(end + top, end + corner[0] * 1.4, end + corner[1] * 1.4, color)


func _draw_skeleton(p_skeleton: Skeleton3D) -> void:
	var world := p_skeleton.global_transform
	for bone in p_skeleton.get_bone_count():
		var joint := world * _bone_pose(p_skeleton, bone)
		var parent_bone := p_skeleton.get_bone_parent(bone)
		var parent := world if parent_bone < 0 else world * _bone_pose(p_skeleton, parent_bone)
		var longest := 0.0
		for child in p_skeleton.get_bone_children(bone):
			var child_place := p_skeleton.get_bone_rest(child).origin
			if child_place.length() < 1e-6:
				continue
			longest = maxf(longest, (joint * child_place).distance_to(joint.origin))
			_draw_bone(joint_marks(joint, parent, p_skeleton.get_bone_rest(bone), child_place))
		if mode >= Mode.BONES_AND_AXES:
			_draw_tripod(joint.origin, tripod(joint, parent,
					_arm_length(joint.origin, maxf(longest * AXES_ALONG_BONE, AXES_LEAST_METRES))))


## Rebuilds the frame's geometry. Returns how many lines and triangles it drew.
func rebuild() -> int:
	_lines.clear()
	_line_colors.clear()
	_triangles.clear()
	_triangle_colors.clear()
	_mesh.clear_surfaces()
	if mode == Mode.OFF:
		_label.visible = false
		return 0
	for index in range(_skeletons.size() - 1, -1, -1):
		if not is_instance_valid(_skeletons[index]):
			_skeletons.remove_at(index)
	for skeleton in _skeletons:
		if skeleton.is_inside_tree() and skeleton.is_visible_in_tree():
			_draw_skeleton(skeleton)
	# The name of the bone whose joint is pointed at, and of no other.
	var named: Array = []
	if pointer != null:
		var candidates: Array = []
		for skeleton in _skeletons:
			if skeleton.is_inside_tree() and skeleton.is_visible_in_tree():
				for bone in skeleton.get_bone_count():
					candidates.append([skeleton.get_bone_name(bone), (skeleton.global_transform * _bone_pose(skeleton, bone)).origin])
		named = pointed_joint(candidates, pointer)
	_label.visible = not named.is_empty()
	if not named.is_empty():
		_label.text = named[0]
		_label.global_position = named[1]
		_label.modulate = bone_color
	# Loose joints have no bone to roll, so their axes are shown in every mode but off.
	for joint in _loose_joints:
		_draw_tripod(joint.origin, tripod(joint, joint, _arm_length(joint.origin, LOOSE_AXES_METRES)))
	if not _lines.is_empty():
		_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
		for index in _lines.size():
			_mesh.surface_set_color(_line_colors[index])
			_mesh.surface_add_vertex(_lines[index])
		_mesh.surface_end()
	if not _triangles.is_empty():
		_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		for index in _triangles.size():
			_mesh.surface_set_color(_triangle_colors[index])
			_mesh.surface_add_vertex(_triangles[index])
		_mesh.surface_end()
	return _lines.size() / 2 + _triangles.size() / 3


func _process(_delta: float) -> void:
	rebuild()

# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SkeletonModifier3D
## Steps an avatar's spring bones with the numbers of its file, at one rate whatever the frame rate is, in place of the
## VRM add-on's stepper (avbd_hair/native/spring_chains.hpp says why and how). Switched off or faded out, the chains stay
## as the file has them.

const HangingHair := preload("res://avbd_hair/hanging_hair.gd")
const TwistConstraints := preload("res://cube_sandbox/twist_constraints.gd")
const CLASS := &"SpringChains"
## The add-on's length for a chain whose last joint has no bone after it.
const EXTENDS_METRES := 0.07

var _skeleton: Skeleton3D
var _secondary: Node
var _chains: RefCounted
## The bones that the chains and the colliders hang on, and the bone of each joint.
var _carriers := PackedInt32Array()
var _joints := PackedInt32Array()
var _poses := PackedFloat64Array()
## The time since the chains were last stepped: somebody may be posed only every few frames.
var _waited := 0.0
var _without_colliders := false


## Puts the stepper on p_avatar, after all that poses it. Null, with the add-on's own stepper left at work, where the
## library is not there, there are no springs, or a chain is of a kind that this does not hold.
static func on(p_avatar: Node3D) -> SkeletonModifier3D:
	if p_avatar.secondary == null or p_avatar.secondary.get("spring_bones") == null or not HangingHair.has_library(CLASS):
		return null
	var made: SkeletonModifier3D = (load("res://cube_sandbox/spring_chains.gd") as GDScript).new()
	made.name = "SpringChains"
	made._skeleton = p_avatar.skeleton
	made._secondary = p_avatar.secondary
	if not made.build():
		print("cube sandbox: the add-on steps the springs: a chain hangs on a node, or skips a bone")
		made.free()
		return null
	for node: Node in p_avatar.model.find_children("*", "", true, false):
		if node.get("constraints") != null:
			var twists: SkeletonModifier3D = TwistConstraints.new()
			twists.name = "TwistConstraints"
			twists.applier = node
			p_avatar.skeleton.add_child(twists, false, Node.INTERNAL_MODE_BACK)
	p_avatar.skeleton.add_child(made, false, Node.INTERNAL_MODE_BACK)
	return made


## Whether a file brings colliders for its own springs.
static func has_colliders(p_secondary: Node) -> bool:
	return p_secondary.get("spring_bones").any(func(p_spring: Resource) -> bool: return not p_spring.get("collider_groups").is_empty())


## The chains hang still at the next frame, as for somebody who was put somewhere else.
func reset() -> void:
	_waited = INF


## The add-on's own switch, on the model.
func _colliders_are_off() -> bool:
	return _secondary.get_parent() != null and _secondary.get_parent().get("disable_colliders") == true


## Reads the springs and their colliders again.
func build() -> bool:
	_without_colliders = _colliders_are_off()
	_carriers.clear()
	_joints.clear()
	var links := PackedInt32Array()
	var entries := PackedInt32Array()
	var reals := PackedFloat64Array()
	var known := {}
	var owners := PackedInt32Array()
	var shapes := PackedFloat64Array()
	for spring: Resource in _secondary.get("spring_bones"):
		var first := entries.size()
		for group: Resource in spring.collider_groups:
			for collider: Resource in ([] if _without_colliders else group.colliders):
				if not known.has(collider):
					var bone := _skeleton.find_bone(collider.bone)
					if bone < 0:
						return false
					known[collider] = owners.size()
					owners.append(_carrier(bone))
					var to: Vector3 = collider.tail if collider.is_capsule else collider.offset
					var tapered: Variant = collider.get("radius_tail")
					_append(shapes, collider.offset)
					_append(shapes, to)
					shapes.append(collider.radius)
					shapes.append(tapered if tapered != null and tapered >= 0.0 else collider.radius)
				entries.append(known[collider])
		if not _add_chain(spring, first, entries.size() - first, links, reals):
			return false
	var integers := PackedInt32Array([_joints.size(), owners.size(), entries.size(), _carriers.size()])
	integers.append_array(links)
	integers.append_array(owners)
	integers.append_array(entries)
	reals.append_array(shapes)
	_poses.resize(7 * _carriers.size())
	_chains = ClassDB.instantiate(CLASS)
	_chains.call("set_up", integers.to_byte_array(), reals.to_byte_array())
	return true


func _add_chain(p_spring: Resource, p_first: int, p_count: int, p_links: PackedInt32Array, p_reals: PackedFloat64Array) -> bool:
	if p_spring.center_node != NodePath():
		return false
	var center := -1 if p_spring.center_bone == "" else _carrier(_skeleton.find_bone(p_spring.center_bone))
	var names: PackedStringArray = p_spring.joint_nodes
	for index in names.size() - 1:
		var bone := _skeleton.find_bone(names[index])
		var parent := _skeleton.get_bone_parent(bone) if bone >= 0 else -1
		if parent < 0 or (index > 0 and _joints[-1] != parent):
			return false
		var rest := _skeleton.get_bone_rest(bone)
		var tail := rest.origin.normalized() * EXTENDS_METRES
		if names[index + 1] != "":
			var after := _skeleton.find_bone(names[index + 1])
			if after < 0 or _skeleton.get_bone_parent(after) != bone:
				return false
			tail = _skeleton.get_bone_rest(after).origin
		p_links.append_array([_joints.size() - 1 if index > 0 else -1, _carrier(parent) if index == 0 else -1, center, p_first, p_count])
		_joints.append(bone)
		var turn := rest.basis.get_rotation_quaternion()
		_append(p_reals, rest.origin)
		p_reals.append_array([turn.x, turn.y, turn.z, turn.w])
		_append(p_reals, tail)
		p_reals.append_array([_of(p_spring, "stiffness_scale", "stiffness_force", index), _of(p_spring, "drag_force_scale", "drag_force", index),
				_of(p_spring, "hit_radius_scale", "hit_radius", index)])
		var down: Vector3 = p_spring.gravity_dir[index] if index < p_spring.gravity_dir.size() else p_spring.gravity_dir_default
		_append(p_reals, down * _of(p_spring, "gravity_scale", "gravity_power", index))
	return true


## The add-on keeps a file's numbers as one scale and, where they differ along the chain, a share for each joint.
static func _of(p_spring: Resource, p_scale: String, p_shares: String, p_index: int) -> float:
	var shares: PackedFloat64Array = p_spring.get(p_shares)
	return p_spring.get(p_scale) * (1.0 if shares.is_empty() else shares[mini(p_index, shares.size() - 1)])


static func _append(p_reals: PackedFloat64Array, p_place: Vector3) -> void:
	p_reals.append_array([p_place.x, p_place.y, p_place.z])


func _carrier(p_bone: int) -> int:
	var at := _carriers.find(p_bone)
	if at < 0:
		at = _carriers.size()
		_carriers.append(p_bone)
	return at


func _process(p_delta: float) -> void:
	TwistConstraints.silence(_secondary)
	_waited += p_delta


func _process_modification_with_delta(p_delta: float) -> void:
	TwistConstraints.silence(_secondary)
	if _without_colliders != _colliders_are_off():
		build()
	var into_world := _skeleton.global_transform
	# In the lengths of the model's file, so that an avatar of any size moves as the file means it to.
	var size := into_world.basis.get_scale().x
	for index in _carriers.size():
		var pose := into_world * _skeleton.get_bone_global_pose(_carriers[index])
		var turn := pose.basis.get_rotation_quaternion()
		var place := pose.origin / size
		var at := 7 * index
		_poses[at] = turn.x
		_poses[at + 1] = turn.y
		_poses[at + 2] = turn.z
		_poses[at + 3] = turn.w
		_poses[at + 4] = place.x
		_poses[at + 5] = place.y
		_poses[at + 6] = place.z
	# Whoever was not posed for longer than spring_chains::LONGEST hangs still at once: whatever moved them is no swing.
	_chains.call("frame", _poses, PackedFloat64Array([maxf(p_delta, _waited)]))
	_waited = 0.0
	var turns: PackedFloat32Array = (_chains.call("turns") as PackedByteArray).to_float32_array()
	for index in turns.size() / 4:
		_skeleton.set_bone_pose_rotation(_joints[index], Quaternion(turns[4 * index], turns[4 * index + 1], turns[4 * index + 2], turns[4 * index + 3]).normalized())

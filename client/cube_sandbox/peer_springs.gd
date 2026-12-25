# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## The spring bones of another person's avatar, stepped by the engine's own SpringBoneSimulator3D in place of the VRM
## add-on's script, which steps the same motion at some twenty times the cost: 0.7 ms a person a frame. The wearer's
## own avatar keeps the add-on's, whose colliders may taper: a collider that does has the mean of its two radii here.

const SIMULATOR := &"SpringBoneSimulator3D"
const EXTENDS_METRES := 0.07 # the add-on's length for a chain that ends in no bone
const VALUES := { stiffness = "stiffness_force", drag = "drag_force", gravity = "gravity_power", radius = "hit_radius" }
const SCALES := { stiffness = "stiffness_scale", drag = "drag_force_scale", gravity = "gravity_scale", radius = "hit_radius_scale" }


## The simulator that now steps p_avatar's springs, or null where the add-on goes on doing it: no springs, no such
## class in this engine, or a chain the simulator cannot hold.
static func on(p_avatar: Node3D) -> SkeletonModifier3D:
	if p_avatar.secondary == null or p_avatar.secondary.get("spring_bones") == null or not ClassDB.class_exists(SIMULATOR):
		return null
	var skeleton: Skeleton3D = p_avatar.skeleton
	var springs: Array = p_avatar.secondary.get("spring_bones")
	for spring: Resource in springs:
		if not _is_plain(skeleton, spring):
			return null
	var simulator: SkeletonModifier3D = ClassDB.instantiate(SIMULATOR)
	simulator.name = "PeerSprings"
	# Where the add-on's stepper was: after the head, the arms and the legs.
	var replaced: Node = p_avatar.secondary.get("internal_modifier_node")
	skeleton.add_child(simulator)
	simulator.set("setting_count", springs.size())
	for index in springs.size():
		var spring: Resource = springs[index]
		var joints: PackedStringArray = spring.joint_nodes
		var last := joints.size() - (2 if joints[-1].is_empty() else 1)
		simulator.call("set_root_bone_name", index, joints[0])
		simulator.call("set_end_bone_name", index, joints[last])
		simulator.call("set_extend_end_bone", index, joints[-1].is_empty())
		if joints[-1].is_empty():
			simulator.call("set_end_bone_length", index, EXTENDS_METRES)
		if spring.center_bone != "":
			simulator.call("set_center_from", index, 2)
			simulator.call("set_center_bone_name", index, spring.center_bone)
		simulator.call("set_gravity_direction", index, spring.gravity_dir_default)
		simulator.call("set_enable_all_child_collisions", index, false)
		var alike: bool = spring.gravity_dir.is_empty()
		for value: String in VALUES:
			var each: PackedFloat64Array = spring.get(VALUES[value])
			alike = alike and (each.is_empty() or each.count(each[0]) == each.size())
			simulator.call("set_%s" % value, index, spring.get(SCALES[value]) * (1.0 if each.is_empty() else each[0]))
		if not alike:
			simulator.call("set_individual_config", index, true)
			for joint in mini(last + 1, int(simulator.call("get_joint_count", index))):
				for value: String in VALUES:
					var each: PackedFloat64Array = spring.get(VALUES[value])
					simulator.call("set_joint_%s" % value, index, joint, spring.get(SCALES[value]) * (1.0 if each.is_empty() else each[mini(joint, each.size() - 1)]))
				if joint < spring.gravity_dir.size():
					simulator.call("set_joint_gravity_direction", index, joint, spring.gravity_dir[joint])
	if replaced != null:
		replaced.set("active", false)
	collide(p_avatar, simulator, 1.0)
	return simulator


## Whether each joint is the next one's parent, which the simulator takes for granted, and nothing hangs from a node.
static func _is_plain(p_skeleton: Skeleton3D, p_spring: Resource) -> bool:
	var joints: PackedStringArray = p_spring.joint_nodes
	if joints.size() < 2 or p_spring.center_node != NodePath():
		return false
	for index in joints.size():
		var bone := p_skeleton.find_bone(joints[index])
		if bone < 0 and not (index == joints.size() - 1 and joints[index].is_empty()):
			return false
		if index > 0 and bone >= 0 and p_skeleton.get_bone_parent(bone) != p_skeleton.find_bone(joints[index - 1]):
			return false
	return true


## Gives p_simulator the colliders that p_avatar's springs meet now: the file's own, and the wearer's head and arms.
## p_size: the model's scale, which the simulator takes for a capsule's length and not for its place on the bone.
static func collide(p_avatar: Node3D, p_simulator: SkeletonModifier3D, p_size: float) -> void:
	for old in p_simulator.get_children():
		p_simulator.remove_child(old)
		old.queue_free()
	var made := {}
	var springs: Array = p_avatar.secondary.get("spring_bones")
	for index in springs.size():
		p_simulator.call("clear_collisions", index)
		var met: Array[NodePath] = []
		for group: Resource in springs[index].collider_groups:
			for collider: Resource in group.colliders:
				if not made.has(collider):
					made[collider] = _collision(collider)
					p_simulator.add_child(made[collider])
					if collider.bone != "":
						made[collider].set("bone_name", collider.bone)
						_place(collider, made[collider], p_size)
				met.append(p_simulator.get_path_to(made[collider]))
		p_simulator.call("set_collision_count", index, met.size())
		for at in met.size():
			p_simulator.call("set_collision_path", index, at, met[at])


static func _collision(p_collider: Resource) -> Node3D:
	var tail_radius: Variant = p_collider.get("radius_tail")
	var radius: float = p_collider.radius if tail_radius == null or tail_radius < 0.0 else (p_collider.radius + tail_radius) / 2.0
	var collision: Node3D = ClassDB.instantiate(&"SpringBoneCollisionCapsule3D" if p_collider.is_capsule else &"SpringBoneCollisionSphere3D")
	collision.set("radius", radius)
	if p_collider.is_capsule:
		collision.set("height", (p_collider.tail - p_collider.offset).length() + 2.0 * radius)
	return collision


static func _place(p_collider: Resource, p_collision: Node3D, p_size: float) -> void:
	if not p_collider.is_capsule:
		p_collision.set("position_offset", p_collider.offset * p_size)
		return
	p_collision.set("position_offset", (p_collider.offset + p_collider.tail) / 2.0 * p_size)
	var along: Vector3 = p_collider.tail - p_collider.offset
	if along.length() > 0.0001:
		p_collision.set("rotation_offset", Quaternion(Vector3.UP, along.normalized()) if along.normalized().dot(Vector3.UP) > -0.9999 else Quaternion(Vector3.RIGHT, PI))

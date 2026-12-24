# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends "res://addons/vrm/vrm_collider.gd"
## A spring bone collider the client makes itself, which may be a capsule with another radius at its tail. It is
## the VRM add-on's collider resource with that one thing more, kept here so that the add-on stays as it comes: the
## add-on asks a collider resource for its runtime collider, and this one answers with a tapered one. It is never
## read from a file or written to one: the tail radius is not a stored property, and a VRM file's capsule has one
## radius.

const TaperedCapsule := preload("tapered_capsule.gd")

## The radius at the tail of a capsule, where it differs from `radius`, which is then the radius at the offset.
## Below zero: the capsule has one radius, and is the add-on's own.
var radius_tail := -1.0:
	set(value):
		var kind_changed := (value >= 0.0) != (radius_tail >= 0.0)
		radius_tail = value
		if kind_changed:
			recreate_collider.emit()
		else:
			emit_changed()


func create_runtime(p_secondary_node: Node3D, p_skeleton: Skeleton3D) -> VrmRuntimeCollider:
	var ordinary := super(p_secondary_node, p_skeleton)
	if not is_capsule or radius_tail < 0.0:
		return ordinary
	return TaperedRuntime.new(self, ordinary.bone_idx, ordinary.node)


class TaperedRuntime:
	extends CapsuleCollider
	var radius_tail := 0.0

	func init() -> void:
		super()
		radius_tail = collider.get("radius_tail")

	func collision(p_bone_position: Vector3, p_bone_radius: float, p_bone_length: float, p_out: Vector3,
			p_position_offset: Vector3 = Vector3.ZERO) -> Vector3:
		var pushed := TaperedCapsule.push_out(position + p_position_offset, tail_position + p_position_offset, radius, radius_tail,
				p_out, p_bone_radius)
		if pushed == p_out:
			return p_out
		# As the add-on does after a push: back to the bone's length from its head.
		return p_bone_position + (pushed - p_bone_position).normalized() * p_bone_length

# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The VRM add-on's capsule collider (addons/vrm/vrm_collider.gd), with no model and no skeleton:
##   godot --headless --path . --script res://tests/cube_sandbox/vrm_capsule_test.gd
## A joint's tail that lies inside a capsule must be pushed out of it, wherever along the capsule it is and
## whatever the capsule's length. Two cases, each on capsules 0.2 m, 1 m and 2 m long:
##   share      the bone's head is beside a place six tenths along the capsule and its tail inside there. The add-on took how far
##              along the axis as a distance and compared it with 1, which is right only for a capsule 1 m long.
##   tail       the bone's head is beside the capsule's near end and its tail inside the far end. The add-on
##              chose the place along the axis from the bone's head, where the VRM specification collides the tail.
## The controls are the add-on's two earlier formulas, kept here: each must leave the tail inside on the capsules
## that are not 1 m long (share) or on every capsule (tail).

const Collider := preload("res://addons/vrm/vrm_collider.gd")
const RADIUS := 0.05
const JOINT_RADIUS := 0.01

enum Formula { ADD_ON, DISTANCE_AS_SHARE, FROM_THE_HEAD }


## The add-on's collision with one of its earlier formulas for the place along the axis.
static func _earlier(p_formula: Formula, p_capsule: Collider.CapsuleCollider, p_head: Vector3, p_length: float, p_tail: Vector3) -> Vector3:
	var axis: Vector3 = p_capsule.tail_position - p_capsule.position
	# The first formula also took the place from the head; the case it is judged on has head and tail level.
	var from: Vector3 = p_head - p_capsule.position
	var share := axis.dot(from) / (axis.length() if p_formula == Formula.DISTANCE_AS_SHARE else axis.length_squared())
	var sphere: Collider.SphereCollider = Collider.SphereCollider.new(p_capsule.collider, -1, null)
	sphere.radius = p_capsule.radius
	sphere.position = p_capsule.position + axis * clampf(share, 0.0, 1.0)
	return sphere.collision(p_head, JOINT_RADIUS, p_length, p_tail)


static func _from_axis(p_point: Vector3, p_length: float) -> float:
	return p_point.distance_to(Vector3(0.0, clampf(p_point.y, 0.0, p_length), 0.0))


## How far from the capsule's axis the tail is left: [share case, tail case].
static func _left(p_formula: Formula, p_capsule_length: float) -> Array[float]:
	var resource := Collider.new()
	resource.is_capsule = true
	resource.radius = RADIUS
	var capsule: Collider.CapsuleCollider = Collider.CapsuleCollider.new(resource, -1, null)
	capsule.position = Vector3.ZERO
	capsule.tail_position = Vector3(0.0, p_capsule_length, 0.0)
	var far := p_capsule_length - 0.01
	var along := 0.6 * p_capsule_length
	var left: Array[float] = []
	# [the bone's head, its length, where its tail would go]
	for bone: Array in [[Vector3(0.21, along, 0.0), 0.15, Vector3(0.03, along, 0.0)],
			[Vector3(0.21, 0.01, 0.0), Vector3(0.21, 0.01, 0.0).distance_to(Vector3(0.06, far, 0.0)), Vector3(0.03, far, 0.0)]]:
		var tail: Vector3 = (capsule.collision(bone[0], JOINT_RADIUS, bone[1], bone[2]) if p_formula == Formula.ADD_ON
				else _earlier(p_formula, capsule, bone[0], bone[1], bone[2]))
		left.append(_from_axis(tail, p_capsule_length))
	return left


func _initialize() -> void:
	var problems := PackedStringArray()
	var report := PackedStringArray()
	var outside := RADIUS + JOINT_RADIUS - 0.002
	for length: float in [0.2, 1.0, 2.0]:
		var now := _left(Formula.ADD_ON, length)
		var as_share := _left(Formula.DISTANCE_AS_SHARE, length)
		var from_head := _left(Formula.FROM_THE_HEAD, length)
		if now[0] < outside:
			problems.append("a %.1f m capsule leaves a tail %.0f mm from its axis six tenths along" % [length, now[0] * 1e3])
		if now[1] < outside:
			problems.append("a %.1f m capsule leaves the tail of a bone whose head is at the other end %.0f mm from its axis" % [length, now[1] * 1e3])
		if not is_equal_approx(length, 1.0) and as_share[0] >= outside:
			problems.append("the control: a distance taken as a share passes on a %.1f m capsule" % length)
		if from_head[1] >= outside:
			problems.append("the control: the place taken from the bone's head passes on a %.1f m capsule" % length)
		report.append("%.1f m: tail left %.0f and %.0f mm from the axis; distance as share %.0f mm; from the head %.0f mm" % [
				length, now[0] * 1e3, now[1] * 1e3, as_share[0] * 1e3, from_head[1] * 1e3])
	print("VRM_CAPSULE %s" % "; ".join(report))
	print("VRM_CAPSULE_PASS" if problems.is_empty() else "VRM_CAPSULE_FAIL %s" % "; ".join(problems))
	quit(0 if problems.is_empty() else 1)

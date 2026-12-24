# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Pointing, with no server. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/pointing_test.gd
## A pointer aimed 3 degrees off each of five close targets must pick that target; a panel's corners and centre must
## map to their pixels. Two things must fail, or the check sees nothing: the plain pick by angle alone must choose
## the far decoy that sits nearer the ray, and a panel with its vertical axis flipped must put a corner wrong.

const Pointing := preload("res://cube_sandbox/pointing.gd")
const OFF_AIM := deg_to_rad(3.0)
const POINTER := Vector3(0.0, 1.2, 0.0)

var _frames := 0
var _problems := PackedStringArray()
var _checks := 0


func _expect(p_condition: bool, p_what: String) -> bool:
	_checks += 1
	if not p_condition:
		_problems.append(p_what)
	return p_condition


func _target(p_database: RefCounted, p_name: String, p_place: Vector3, p_size: float) -> Node3D:
	var node := Node3D.new()
	node.name = p_name
	root.add_child(node)
	node.global_position = p_place
	var point := Pointing.PointOfInterest.new()
	point.size = p_size
	point.register_point(p_database, node)
	return node


## A pointer at POINTER aimed p_off radians to the side of p_at.
static func _aim(p_at: Vector3, p_off: float) -> Transform3D:
	var aimed := Transform3D.IDENTITY.translated(POINTER).looking_at(p_at, Vector3.UP)
	return aimed * Transform3D(Basis(Vector3.UP, p_off), Vector3.ZERO)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 2:
		return false
	var database: RefCounted = Pointing.new()
	# Five cubes within reach, half a metre apart, and one decoy far behind them.
	var targets: Array[Node3D] = []
	for index in 5:
		targets.append(_target(database, "cube_%d" % index, Vector3(-1.0 + 0.5 * index, 0.9, -1.5), 0.18))
	var picked := 0
	for index in 5:
		for side: float in [-1.0, 1.0]:
			var best: Array = database.calc_top_two_snapping_power(_aim(targets[index].global_position, OFF_AIM * side), null,
					0.0, 0.0, false, 0.0)
			if best[0] != null and best[0].origin == targets[index]:
				picked += 1
	_expect(picked == 10, "3 degrees off, %d of 10 aims picked the intended target" % picked)
	# The decoy: far behind the middle cube and 1 degree off the ray, while the cube is 3 degrees off it.
	var pointer := _aim(targets[2].global_position, OFF_AIM)
	var decoy := _target(database, "decoy", pointer * (Basis(Vector3.UP, deg_to_rad(1.0)) * Vector3(0.0, 0.0, -14.0)), 0.18)
	var scored: Array = database.calc_top_two_snapping_power(pointer, null, 0.0, 0.0, false, 0.0)
	_expect(scored[0] != null and scored[0].origin == targets[2], "with a far decoy on the ray the score did not keep the near cube")
	var plain: RefCounted = database.nearest_by_angle(pointer)
	var plain_wrong: bool = plain != null and plain.origin == decoy
	_expect(plain_wrong, "the control: the plain pick by angle did not choose the decoy")
	# A snapped target is kept through a small wobble toward its neighbour.
	var wobble := _aim((targets[2].global_position + targets[3].global_position) / 2.0 + Vector3(0.02, 0.0, 0.0), 0.0)
	var kept: Array = database.calc_top_two_snapping_power(wobble, targets[2], 1.0, 1.0, true, 0.0)
	_expect(kept[0] != null and kept[0].origin == targets[2], "a locked snap was not kept")
	# A panel 0.8 m by 0.45 m, 1280 by 720 pixels, facing the pointer and turned a little.
	var panel := Transform3D(Basis(Vector3.UP, 0.4), Vector3(0.6, 1.3, -1.2))
	var size := Vector2(0.8, 0.45)
	var pixels := Vector2i(1280, 720)
	var wanted := { Vector2(0.0, 0.0): Vector2(640, 360), Vector2(-0.5, 0.5): Vector2(0, 0), Vector2(0.5, 0.5): Vector2(1280, 0),
			Vector2(-0.5, -0.5): Vector2(0, 720), Vector2(0.5, -0.5): Vector2(1280, 720) }
	var right := 0
	var flipped_right := 0
	for corner: Vector2 in wanted:
		var at := panel * Vector3(corner.x * size.x, corner.y * size.y, 0.0)
		var source := Transform3D.IDENTITY.translated(POINTER).looking_at(at, Vector3.UP)
		var pixel: Variant = Pointing.panel_pixel(panel, size, pixels, source)
		if pixel != null and (pixel as Vector2).distance_to(wanted[corner]) < 0.01:
			right += 1
		var flipped: Variant = Pointing.panel_pixel(panel, size, pixels, source, true)
		if flipped != null and (flipped as Vector2).distance_to(wanted[corner]) < 0.01:
			flipped_right += 1
	_expect(right == 5, "%d of 5 panel points map to their pixels" % right)
	_expect(flipped_right < 5, "the control: a panel with its vertical axis flipped still maps every point")
	_expect(Pointing.panel_pixel(panel, size, pixels, Transform3D.IDENTITY.translated(POINTER).looking_at(
			panel * Vector3(0.6, 0.0, 0.0), Vector3.UP)) == null, "a ray past the panel's edge hit it")
	print("POINTING 3 degrees off: %d of 10 aims picked the target; plain pick chose the decoy: %s; panel points right: %d of 5, with the axis flipped: %d of 5" % [
			picked, plain_wrong, right, flipped_right])
	print("POINTING_PASS %d checks" % _checks if _problems.is_empty() else "POINTING_FAIL %s" % "; ".join(_problems))
	quit(0 if _problems.is_empty() else 1)
	return true

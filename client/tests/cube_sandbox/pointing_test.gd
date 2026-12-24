# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Pointing, with no server. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/pointing_test.gd
## The stand-in cone pick: aimed inside the cone at each of five separated cubes it picks that cube; aimed between
## two it picks the nearer in angle; of two on one ray it picks the nearer; outside the cone, beyond reach and
## behind the hand it picks nothing. Its planted control: a pick that ignores the cone picks the cube behind the
## hand, and must be caught. A panel's corners and centre map to their pixels; planted, a flipped vertical axis.
## The engine's lasso (LassoDB) is checked only where the engine has it; elsewhere those cases are skipped, aloud.

const Pointing := preload("res://cube_sandbox/pointing.gd")
const POINTER := Vector3(0.0, 1.2, 0.0)

var _frames := 0
var _problems := PackedStringArray()
var _checks := 0


func _expect(p_condition: bool, p_what: String) -> bool:
	_checks += 1
	if not p_condition:
		_problems.append(p_what)
	return p_condition


## A pointer at POINTER aimed p_off radians to the side of p_at.
static func _aim(p_at: Vector3, p_off: float) -> Transform3D:
	var aimed := Transform3D.IDENTITY.translated(POINTER).looking_at(p_at, Vector3.UP)
	return aimed * Transform3D(Basis(Vector3.UP, p_off), Vector3.ZERO)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 2:
		return false
	# Five cubes within reach, half a metre apart: about 18 degrees between neighbours, seen from the pointer.
	var places: Array = []
	for index in 5:
		places.append(Vector3(-1.0 + 0.5 * index, 0.9, -1.5))
	var picked := 0
	for index in 5:
		for side: float in [-1.0, 1.0]:
			if Pointing.cone_pick(_aim(places[index], deg_to_rad(3.0) * side), places) == index:
				picked += 1
	_expect(picked == 10, "3 degrees off, inside the cone, %d of 10 aims picked the intended cube" % picked)
	# Between two cubes that are both inside the cone, it takes the nearer in angle: that is what it is.
	var close: Array = [Vector3(-0.05, 0.9, -1.5), Vector3(0.08, 0.9, -1.5)]
	_expect(Pointing.cone_pick(_aim(Vector3(0.0, 0.9, -1.5), 0.0), close) == 0, "between two cubes it did not pick the nearer in angle")
	# Two on one ray: the nearer.
	var pointer := _aim(places[2], 0.0)
	var in_line: Array = [pointer * Vector3(0.0, 0.0, -3.0), pointer * Vector3(0.0, 0.0, -1.0)]
	_expect(Pointing.cone_pick(pointer, in_line) == 1, "of two cubes on one ray it did not pick the nearer")
	_expect(Pointing.cone_pick(_aim(places[2], deg_to_rad(8.0)), [places[2]]) == -1, "8 degrees off, outside the cone, it picked the cube")
	_expect(Pointing.cone_pick(pointer, [pointer * Vector3(0.0, 0.0, -(Pointing.REACH_METRES + 0.5))]) == -1, "it picked a cube beyond reach")
	# Behind the hand it picks nothing. Planted: a pick that ignores the cone does pick it.
	var behind: Array = [pointer * Vector3(0.0, 0.0, 1.0)]
	_expect(Pointing.cone_pick(pointer, behind) == -1, "it picked a cube behind the hand")
	var planted_caught: bool = Pointing.cone_pick(pointer, behind, PI) == 0
	_expect(planted_caught, "the control: a pick that ignores the cone did not pick the cube behind the hand")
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
	print("POINTING cone pick: %d of 10 aims 3 degrees off picked the cube; ignoring the cone picks the cube behind the hand: %s; panel points right: %d of 5, with the axis flipped: %d of 5" % [
			picked, planted_caught, right, flipped_right])
	# Where the engine has the lasso the client uses it, and the stand-in is not what chooses.
	var scene: Node = (load("res://cube_sandbox/cube_sandbox.tscn") as PackedScene).instantiate()
	scene.set("autostart", false)
	_expect((scene.get("lasso") != null) == Pointing.engine_has_lasso(), "the client's scene does not use the engine's lasso exactly when the engine has one")
	scene.free()
	if Pointing.engine_has_lasso():
		_check_engine_lasso(places)
	else:
		print("POINTING lasso cases SKIPPED: this engine has no LassoDB. With one they are: 3 degrees off among five close "
				+ "targets picks the intended one; the current target is kept under a small wobble; a locked target stays.")
	print("POINTING_PASS %d checks" % _checks if _problems.is_empty() else "POINTING_FAIL %s" % "; ".join(_problems))
	quit(0 if _problems.is_empty() else 1)
	return true


## The engine's own lasso, called as its header declares it. Runs only on an engine that has the module.
func _check_engine_lasso(p_places: Array) -> void:
	var database: RefCounted = Pointing.engine_database()
	var nodes: Array[Node3D] = []
	for place: Vector3 in p_places:
		var node := Node3D.new()
		root.add_child(node)
		node.global_position = place
		Pointing.engine_point(database, node, 0.18)
		nodes.append(node)
	var picked := 0
	for index in nodes.size():
		for side: float in [-1.0, 1.0]:
			if Pointing.engine_pick(database, _aim(p_places[index], deg_to_rad(3.0) * side), null, false) == nodes[index]:
				picked += 1
	_expect(picked == 10, "the engine's lasso: 3 degrees off, %d of 10 aims picked the intended target" % picked)
	var wobble := _aim(((p_places[2] as Vector3) + p_places[3]) / 2.0 + Vector3(0.02, 0.0, 0.0), 0.0)
	_expect(Pointing.engine_pick(database, wobble, nodes[2], false) == nodes[2], "the engine's lasso: the current target was not kept under a small wobble")
	_expect(Pointing.engine_pick(database, _aim(p_places[4], 0.0), nodes[2], true) == nodes[2], "the engine's lasso: a locked target did not stay")
	print("POINTING the engine's lasso: %d of 10 aims picked the intended target" % picked)

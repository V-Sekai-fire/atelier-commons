# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The tapered capsule collider (addons/vrm/vrm_tapered_capsule.gd and the collider that uses it), with no model:
##   godot --headless --path . --script res://tests/cube_sandbox/vrm_tapered_capsule_test.gd
## Each requirement with its planted control, which must fail:
##   nearest     the shape's nearest sphere gives the distance a slow search over 10,000 spheres along the axis
##               gives, to 0.01 mm, on seeded cases        control: the slope left out, which is an ordinary capsule
##   equal       with equal radii the collider moves a tail as the add-on's ordinary capsule does
##                                                          control: the capsule's earlier distance-as-share formula
##   outside     a pushed point is never inside the shape, and a point outside does not move
##                                                          control: a push by the smaller radius
##   round trip  a collider written as JSON and read again has the same radii and axis
##                                                          control: the extension dropped on writing
##   fallback    read without the extension it is a capsule of the larger radius
##                                                          control: a fallback of the smaller radius
##   height      a height that disagrees with offset and tail by more than 0.01 mm gives the ordinary capsule
##                                                          control: the disagreement accepted
## The seventh, a hair chain against a tapered collider on a model, is in avatar_test.gd.

const Tapered := preload("res://addons/vrm/vrm_tapered_capsule.gd")
const Collider := preload("res://addons/vrm/vrm_collider.gd")
const CASES := 2000
const SLOW_SPHERES := 10000
const TOLERANCE_METRES := 0.00001

var _problems := PackedStringArray()
var _report := PackedStringArray()


## The distance from p_point to the shape's surface (negative inside), by trying spheres along the axis.
static func _slow_distance(p_bottom: Vector3, p_top: Vector3, p_radius_bottom: float, p_radius_top: float, p_point: Vector3) -> float:
	var least := INF
	for index in SLOW_SPHERES + 1:
		var share := float(index) / SLOW_SPHERES
		least = minf(least, p_point.distance_to(p_bottom.lerp(p_top, share)) - lerpf(p_radius_bottom, p_radius_top, share))
	return least


static func _distance(p_sphere: Array, p_point: Vector3) -> float:
	return p_point.distance_to(p_sphere[0]) - float(p_sphere[1])


## The nearest sphere with the slope left out: the place along the axis an ordinary capsule takes.
static func _no_slope(p_bottom: Vector3, p_top: Vector3, p_radius_bottom: float, p_radius_top: float, p_point: Vector3) -> Array:
	var axis := p_top - p_bottom
	var share := clampf(axis.dot(p_point - p_bottom) / axis.length_squared(), 0.0, 1.0)
	return [p_bottom + axis * share, lerpf(p_radius_bottom, p_radius_top, share)]


func _control(p_caught: bool, p_what: String) -> void:
	if not p_caught:
		_problems.append("NOT CAUGHT: %s" % p_what)


func _initialize() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 20261224
	var worst := 0.0
	var no_slope_worst := 0.0
	var inside_after := 0.0
	var outside_moved := 0
	var smaller_inside := 0.0
	# Fewer cases for the slow search: it is 10,000 spheres a case.
	for index in CASES:
		var bottom := Vector3(random.randf_range(-0.2, 0.2), random.randf_range(-0.2, 0.2), random.randf_range(-0.2, 0.2))
		var top := bottom + Vector3(random.randf_range(-0.4, 0.4), random.randf_range(-0.4, 0.4), random.randf_range(-0.4, 0.4))
		var radius_bottom := random.randf_range(0.0, 0.12)
		var radius_top := random.randf_range(0.0, 0.12)
		var point := bottom.lerp(top, random.randf_range(-0.5, 1.5)) + Vector3(random.randf_range(-0.2, 0.2), random.randf_range(-0.2, 0.2), random.randf_range(-0.2, 0.2))
		var point_radius := random.randf_range(0.0, 0.03)
		if index < CASES / 10:
			var slow := _slow_distance(bottom, top, radius_bottom, radius_top, point)
			worst = maxf(worst, absf(_distance(Tapered.nearest_sphere(bottom, top, radius_bottom, radius_top, point), point) - slow))
			no_slope_worst = maxf(no_slope_worst, absf(_distance(_no_slope(bottom, top, radius_bottom, radius_top, point), point) - slow))
		var before := _distance(Tapered.nearest_sphere(bottom, top, radius_bottom, radius_top, point), point)
		var pushed := Tapered.push_out(bottom, top, radius_bottom, radius_top, point, point_radius)
		var after := _distance(Tapered.nearest_sphere(bottom, top, radius_bottom, radius_top, pushed), pushed)
		inside_after = maxf(inside_after, point_radius - after)
		if before > point_radius + 1e-9 and pushed != point:
			outside_moved += 1
		var least := minf(radius_bottom, radius_top)
		var by_smaller := Tapered.push_out(bottom, top, least, least, point, point_radius)
		smaller_inside = maxf(smaller_inside, point_radius - _distance(Tapered.nearest_sphere(bottom, top, radius_bottom, radius_top, by_smaller), by_smaller))
	if worst > TOLERANCE_METRES:
		_problems.append("nearest: %.4f mm from the slow search" % (worst * 1e3))
	_control(no_slope_worst > 100.0 * TOLERANCE_METRES, "nearest: the slope left out is %.4f mm from the slow search" % (no_slope_worst * 1e3))
	if inside_after > TOLERANCE_METRES or outside_moved > 0:
		_problems.append("outside: a pushed point is %.4f mm inside; %d points outside moved" % [inside_after * 1e3, outside_moved])
	_control(smaller_inside > 0.001, "outside: a push by the smaller radius leaves a point %.1f mm inside" % (smaller_inside * 1e3))
	_report.append("nearest %.5f mm from the slow search (slope left out: %.1f mm); a pushed point at most %.5f mm inside (by the smaller radius: %.1f mm)" % [
			worst * 1e3, no_slope_worst * 1e3, maxf(inside_after, 0.0) * 1e3, smaller_inside * 1e3])

	# Equal radii: the tapered collider against the add-on's ordinary capsule, on a capsule that is not 1 m long.
	var equal_worst := 0.0
	var earlier_worst := 0.0
	for index in 400:
		var resource := Collider.new()
		resource.is_capsule = true
		resource.radius = 0.05
		var ordinary: Collider.CapsuleCollider = Collider.CapsuleCollider.new(resource, -1, null)
		var tapered_resource := Collider.new()
		tapered_resource.is_capsule = true
		tapered_resource.radius = 0.05
		tapered_resource.radius_tail = 0.05
		var tapered: Collider.TaperedCapsuleCollider = Collider.TaperedCapsuleCollider.new(tapered_resource, -1, null)
		for capsule: Collider.CapsuleCollider in [ordinary, tapered]:
			capsule.position = Vector3.ZERO
			capsule.tail_position = Vector3(0.0, 0.3, 0.0)
		var head := Vector3(random.randf_range(0.1, 0.3), random.randf_range(-0.1, 0.4), random.randf_range(-0.1, 0.1))
		var tail := Vector3(random.randf_range(-0.06, 0.06), random.randf_range(-0.05, 0.35), random.randf_range(-0.06, 0.06))
		var length := head.distance_to(tail)
		var wanted: Vector3 = ordinary.collision(head, 0.01, length, tail)
		equal_worst = maxf(equal_worst, wanted.distance_to(tapered.collision(head, 0.01, length, tail)))
		# The earlier formula: the place along the axis as a distance.
		var axis: Vector3 = ordinary.tail_position
		var sphere: Collider.SphereCollider = Collider.SphereCollider.new(resource, -1, null)
		sphere.radius = 0.05
		sphere.position = axis * clampf(axis.dot(tail) / axis.length(), 0.0, 1.0)
		earlier_worst = maxf(earlier_worst, wanted.distance_to(sphere.collision(head, 0.01, length, tail)))
	if equal_worst > TOLERANCE_METRES:
		_problems.append("equal: %.4f mm from the ordinary capsule" % (equal_worst * 1e3))
	_control(earlier_worst > 0.001, "equal: the earlier formula is %.1f mm from the ordinary capsule" % (earlier_worst * 1e3))
	_report.append("equal radii %.5f mm from the ordinary capsule (its earlier formula: %.1f mm)" % [equal_worst * 1e3, earlier_worst * 1e3])

	# Written and read again.
	var offset := Vector3(0.01, -0.02, 0.03)
	var tail_end := Vector3(0.02, 0.24, 0.01)
	var written := Tapered.to_collider_shape(offset, tail_end, 0.066, 0.052)
	var read := Tapered.radii_from_collider(JSON.parse_string(JSON.stringify(written)))
	var capsule_json: Dictionary = written["shape"]["capsule"]
	if read != [0.066, 0.052] or capsule_json["offset"] != [offset.x, offset.y, offset.z] or capsule_json["tail"] != [tail_end.x, tail_end.y, tail_end.z]:
		_problems.append("round trip: read %s" % [read])
	var dropped: Dictionary = written.duplicate(true)
	dropped.erase("extensions")
	_control(Tapered.radii_from_collider(dropped) != [0.066, 0.052], "round trip: the extension dropped on writing")
	if not is_equal_approx(capsule_json["radius"], 0.066):
		_problems.append("fallback: the ordinary capsule's radius is %.3f" % capsule_json["radius"])
	_control(not is_equal_approx(capsule_json["radius"], 0.052), "fallback: the smaller radius")
	if Tapered.to_collider_shape(offset, tail_end, 0.05, 0.05).has("extensions"):
		_problems.append("a capsule of one radius is written with the extension")
	var off: Dictionary = written.duplicate(true)
	off["extensions"][Tapered.EXTENSION_NAME]["capsule"]["height"] += 0.0001
	var near: Dictionary = written.duplicate(true)
	near["extensions"][Tapered.EXTENSION_NAME]["capsule"]["height"] += 0.000001
	print("(the warning that follows is the check's: a height 0.1 mm off)")
	if not Tapered.radii_from_collider(off).is_empty() or Tapered.radii_from_collider(near) != [0.066, 0.052]:
		_problems.append("height: 0.1 mm off gave %s, 0.001 mm off gave %s" % [Tapered.radii_from_collider(off), Tapered.radii_from_collider(near)])
	_control(Tapered.radii_from_collider(written) == [0.066, 0.052] and Tapered.radii_from_collider(off) != [0.066, 0.052], "height: the disagreement accepted")
	_report.append("written and read again the same; without the extension a capsule of the larger radius; a height 0.1 mm off refused, 0.001 mm off taken")

	print("VRM_TAPERED_CAPSULE %s" % "; ".join(_report))
	print("VRM_TAPERED_CAPSULE_PASS" if _problems.is_empty() else "VRM_TAPERED_CAPSULE_FAIL %s" % "; ".join(_problems))
	quit(0 if _problems.is_empty() else 1)

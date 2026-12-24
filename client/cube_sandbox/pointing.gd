# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## What a pointer means: of the things that can be pointed at, the one a hand's ray is taken to aim at, and, on a
## flat panel in the world, the pixel under the ray. The interface is the lasso's (V-Sekai/interaction_system
## lassodb.gd, MIT): points of interest in a database, and calc_top_two_snapping_power over a pointer's transform,
## with the same score, so the engine's C++ LassoDB can stand in where a build has it (new_database). The score
## weighs how near the ray a point is by angle, how near it is by distance, and its size, so a near thing a few
## degrees off beats a far thing dead ahead.

const ENGINE_CLASS := "LassoDB"


class PointOfInterest extends RefCounted:
	var snapping_power := 1.0
	var snapping_enabled := true
	var snap_locked := true
	## Within this of the ray, in metres, the point counts as hit and scores ten times as well.
	var size := 0.3
	var last_snap_score := 0.0
	var db: WeakRef
	var origin: Node3D

	func register_point(p_db: RefCounted, p_origin: Node) -> void:
		origin = p_origin as Node3D
		if origin == null:
			return
		db = weakref(p_db)
		p_db.add_point(self)

	func unregister_point() -> void:
		var database: RefCounted = db.get_ref() if db != null else null
		if database != null:
			database.remove_point(self)

	func get_origin_pos() -> Vector3:
		return origin.global_position if origin != null else Vector3.ZERO

	func is_valid_origin() -> bool:
		return origin != null and is_instance_valid(origin) and origin.is_visible_in_tree() and snapping_enabled

	func is_matching_origin(p_origin: Node) -> bool:
		return origin == p_origin


var point_set := {}


## The engine's lasso database where this build has one, else this script's.
static func new_database() -> RefCounted:
	if ClassDB.class_exists(ENGINE_CLASS) and ClassDB.can_instantiate(ENGINE_CLASS):
		return ClassDB.instantiate(ENGINE_CLASS)
	return (load("res://cube_sandbox/pointing.gd") as GDScript).new()


func add_point(p_point: PointOfInterest) -> void:
	if p_point != null:
		point_set[p_point] = true


func remove_point(p_point: PointOfInterest) -> void:
	point_set.erase(p_point)


## A point's score for a pointer at p_source, which aims along its own -Z.
static func snapping_score(p_source: Transform3D, p_point: PointOfInterest) -> float:
	var local := p_source.affine_inverse() * p_point.get_origin_pos()
	var off_ray := Vector2(local.x, local.y).length()
	var angle := local.angle_to(Vector3.FORWARD)
	return p_point.snapping_power / (1.0 + local.length()) / ((0.01 if off_ray <= p_point.size else 0.1) + angle)


## The best and second best points for the pointer, as [first, second], either null. The point of p_current_snap
## scores more, by p_snap_increase_amount squared times p_snap_max_power_increase, and with p_snap_lock it is
## kept whatever else scores.
func calc_top_two_snapping_power(p_source: Transform3D, p_current_snap: Node, p_snap_max_power_increase: float,
		p_snap_increase_amount: float, p_snap_lock: bool, p_min_snap_score: float) -> Array:
	var first: PointOfInterest
	var second: PointOfInterest
	for point: PointOfInterest in point_set:
		if not point.is_valid_origin():
			continue
		var score := snapping_score(p_source, point)
		if point.is_matching_origin(p_current_snap):
			score += score * pow(p_snap_increase_amount, 2.0) * p_snap_max_power_increase
			if point.snap_locked and p_snap_lock:
				point.last_snap_score = score
				return [point, null]
		point.last_snap_score = score
		if score < p_min_snap_score:
			continue
		if first == null or first.last_snap_score < score:
			second = first
			first = point
		elif second == null or second.last_snap_score < score:
			second = point
	return [first, second]


## The point nearest the ray by angle alone: what a plain pick does, kept to show what the score is for.
func nearest_by_angle(p_source: Transform3D) -> PointOfInterest:
	var best: PointOfInterest
	var best_angle := INF
	for point: PointOfInterest in point_set:
		if not point.is_valid_origin():
			continue
		var angle := (p_source.affine_inverse() * point.get_origin_pos()).angle_to(Vector3.FORWARD)
		if angle < best_angle:
			best_angle = angle
			best = point
	return best


## The pixel of a flat panel under a pointer's ray, or null when the ray misses it. The panel is p_size metres,
## centred on p_panel's origin in its XY plane, X to the right and Y up; pixel (0, 0) is its top left corner.
## p_flip_vertical is the mistake of taking the panel's Y as the pixels' Y: a check plants it.
static func panel_pixel(p_panel: Transform3D, p_size: Vector2, p_pixels: Vector2i, p_source: Transform3D,
		p_flip_vertical := false) -> Variant:
	var local := p_panel.affine_inverse() * p_source
	var direction := -local.basis.z
	if absf(direction.z) < 1e-9:
		return null
	var along := -local.origin.z / direction.z
	if along <= 0.0:
		return null
	var hit := local.origin + direction * along
	if absf(hit.x) > p_size.x / 2.0 + 1e-9 or absf(hit.y) > p_size.y / 2.0 + 1e-9:
		return null
	var across := hit.x / p_size.x + 0.5
	var down := (0.5 + hit.y / p_size.y) if p_flip_vertical else (0.5 - hit.y / p_size.y)
	return Vector2(across * p_pixels.x, down * p_pixels.y)

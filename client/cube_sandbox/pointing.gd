# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## What a pointer means: of the things that can be pointed at, the one a hand's ray is taken to aim at, and, on a
## flat panel in the world, the pixel under the ray.
##
## The lasso is the engine's C++ module (LassoDB, LassoPoint). Where the engine has it, the client calls it as it
## is (engine_*, below) and does nothing of its own. Where the engine has none, cone_pick stands in: the target
## at the smallest angle from the ray, inside a narrow cone and within reach. It is a temporary stand-in and has
## none of the lasso's snapping: no score, no staying with a target, no locking. Aim must be more exact with it.

const ENGINE_DATABASE := "LassoDB"
const ENGINE_POINT := "LassoPoint"
## cone_pick: a target counts when it is within this angle of the ray and no farther than this.
const CONE_RADIANS := deg_to_rad(6.0)
const REACH_METRES := 6.0
## What the client passes the engine's lasso for snap_max_power_increase and snap_increase_amount. Not tuned: no
## engine with the module has run the client yet.
const ENGINE_SNAP_MAX_POWER_INCREASE := 1.0
const ENGINE_SNAP_INCREASE_AMOUNT := 1.0


## The index of the place in p_places that a pointer at p_source, aiming along its own -Z, points at: the one at
## the smallest angle from the ray among those inside the cone and within reach, the nearer one when two are at
## the same angle; -1 when there is none.
static func cone_pick(p_source: Transform3D, p_places: Array, p_cone_radians := CONE_RADIANS, p_reach_metres := REACH_METRES) -> int:
	var best := -1
	var best_angle := INF
	var best_distance := INF
	for index in p_places.size():
		var local: Vector3 = p_source.affine_inverse() * (p_places[index] as Vector3)
		var distance := local.length()
		var angle := local.angle_to(Vector3.FORWARD)
		if angle > p_cone_radians or distance > p_reach_metres:
			continue
		if angle < best_angle - 1e-9 or (absf(angle - best_angle) <= 1e-9 and distance < best_distance):
			best = index
			best_angle = angle
			best_distance = distance
	return best


static func engine_has_lasso() -> bool:
	return ClassDB.class_exists(ENGINE_DATABASE) and ClassDB.class_exists(ENGINE_POINT)


## A LassoDB of the engine.
static func engine_database() -> RefCounted:
	return ClassDB.instantiate(ENGINE_DATABASE)


## A LassoPoint of the engine on p_origin, registered in p_database.
static func engine_point(p_database: RefCounted, p_origin: Node3D, p_size: float) -> RefCounted:
	var point: RefCounted = ClassDB.instantiate(ENGINE_POINT)
	point.call("set_size", p_size)
	point.call("register_point", p_database, p_origin)
	return point


## The node the engine's lasso picks for a pointer at p_source, or null: the origin of the first of
## LassoDB.calc_top_two_snapping_power(source, current_snap, snap_max_power_increase, snap_increase_amount, snap_lock).
static func engine_pick(p_database: RefCounted, p_source: Transform3D, p_current_snap: Node, p_snap_lock: bool) -> Node:
	var top: Array = p_database.call("calc_top_two_snapping_power", p_source, p_current_snap, ENGINE_SNAP_MAX_POWER_INCREASE,
			ENGINE_SNAP_INCREASE_AMOUNT, p_snap_lock)
	if top.is_empty() or top[0] == null:
		return null
	return (top[0] as RefCounted).call("get_origin")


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

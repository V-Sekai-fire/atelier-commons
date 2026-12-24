# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## A capsule with a radius at each end: the convex hull of two spheres, which is every sphere whose centre is on
## the line between the two centres and whose radius is the straight-line blend of the two radii. Functions of
## numbers only. The client uses it for colliders it makes itself at run time; it is in no file, and a VRM file's
## capsule collider has one radius.


## The sphere of the shape nearest p_point: [its centre, its radius].
static func nearest_sphere(p_bottom: Vector3, p_top: Vector3, p_radius_bottom: float, p_radius_top: float, p_point: Vector3) -> Array:
	var axis := p_top - p_bottom
	var length := axis.length()
	# One sphere holds the other: the shape is the larger.
	if length <= absf(p_radius_bottom - p_radius_top):
		return [p_bottom, p_radius_bottom] if p_radius_bottom >= p_radius_top else [p_top, p_radius_top]
	var along := axis / length
	var slope := (p_radius_bottom - p_radius_top) / length
	var from_bottom := p_point - p_bottom
	var x := from_bottom.dot(along)
	var y := (from_bottom - along * x).length()
	var place := clampf(x - y * slope / sqrt(1.0 - slope * slope), 0.0, length)
	return [p_bottom + along * place, lerpf(p_radius_bottom, p_radius_top, place / length)]


## p_point, moved out of the shape when a sphere of p_point_radius about it touches the shape.
static func push_out(p_bottom: Vector3, p_top: Vector3, p_radius_bottom: float, p_radius_top: float, p_point: Vector3,
		p_point_radius: float) -> Vector3:
	var sphere := nearest_sphere(p_bottom, p_top, p_radius_bottom, p_radius_top, p_point)
	var centre: Vector3 = sphere[0]
	var reach: float = sphere[1] + p_point_radius
	var from_centre := p_point - centre
	if reach <= 0.0 or from_centre.length_squared() > reach * reach:
		return p_point
	if from_centre.is_zero_approx():
		# On the axis itself: out along a fixed direction across it.
		var axis := p_top - p_bottom
		var across := axis.cross(Vector3.RIGHT) if absf(axis.normalized().dot(Vector3.RIGHT)) < 0.9 else axis.cross(Vector3.UP)
		from_centre = across if not across.is_zero_approx() else Vector3.RIGHT
	return centre + from_centre.normalized() * reach

# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## A small mesh made of very few triangles: one point after another goes to a neighbour, always the one that changes the
## shape, the borders and the paint least (quadrics, after Garland and Heckbert). A corner keeps its own paint when its
## point goes, and where two materials meet they share points, so that neither draws back from the other.
## The engine's own simplifier stops far earlier, at the borders of materials.

## A change of paint from black to white counts as much as moving the same surface so far.
const PAINT_METRES := 0.03
const SAME_PLACE := 0.001
const NOT_AT_ALL := 1e30


## p_made: what crowd_bake.gd holds a mesh in. Changes places, corners and what comes with a vertex.
static func than(p_made: Dictionary, p_triangles: int) -> Dictionary:
	var known := {}
	var places := PackedVector3Array()
	var vertex_of := PackedInt32Array() # a point's first vertex, for its bones
	var point_of := PackedInt32Array()
	for index in p_made.places.size():
		var cell := Vector3i((p_made.places[index] / SAME_PLACE).round())
		if not known.has(cell):
			known[cell] = places.size()
			places.append(p_made.places[index])
			vertex_of.append(index)
		point_of.append(known[cell])
	var triangles: Array = [] # [points, vertices], or null
	var of_point: Array[Dictionary] = []
	var shapes: Array[PackedFloat64Array] = []
	for point in places.size():
		of_point.append({})
		shapes.append(PackedFloat64Array([0, 0, 0, 0, 0, 0, 0, 0, 0, 0]))
	var sides := {} # an edge -> how many triangles have it, and one's normal
	for at in range(0, p_made.indices.size(), 3):
		var vertices := PackedInt32Array([p_made.indices[at], p_made.indices[at + 1], p_made.indices[at + 2]])
		var points := PackedInt32Array([point_of[vertices[0]], point_of[vertices[1]], point_of[vertices[2]]])
		if points[0] == points[1] or points[1] == points[2] or points[2] == points[0]:
			continue
		var across := (places[points[1]] - places[points[0]]).cross(places[points[2]] - places[points[0]])
		var area := across.length() / 2.0
		if area < 1e-9:
			continue
		for k in 3:
			of_point[points[k]][triangles.size()] = true
			_add_plane(shapes[points[k]], across.normalized(), places[points[0]], area / 3.0)
			var edge := Vector2i(mini(points[k], points[(k + 1) % 3]), maxi(points[k], points[(k + 1) % 3]))
			var had: Array = sides.get(edge, [0, Vector3.ZERO])
			sides[edge] = [had[0] + 1, across.normalized()]
		triangles.append([points, vertices])
	var count := triangles.size()
	var costs := {} # [from, to] as Vector2i -> cost
	for edge: Vector2i in sides:
		if sides[edge][0] == 1:
			var way := places[edge.y] - places[edge.x]
			var wall: Vector3 = way.cross(sides[edge][1]).normalized()
			for point in [edge.x, edge.y]:
				_add_plane(shapes[point], wall, places[edge.x], way.length_squared())
	var cost := func(p_from: int, p_to: int) -> float: return _cost(p_from, p_to, places, shapes, of_point, triangles, p_made)
	for edge: Vector2i in sides:
		costs[edge] = cost.call(edge.x, edge.y)
		costs[Vector2i(edge.y, edge.x)] = cost.call(edge.y, edge.x)
	while count > p_triangles:
		var best := Vector2i.ZERO
		var least := NOT_AT_ALL
		for edge: Vector2i in costs:
			if costs[edge] < least:
				least = costs[edge]
				best = edge
		if least >= NOT_AT_ALL:
			break
		var gone := best.x
		var stays := best.y
		for index: int in of_point[gone].keys():
			var points: PackedInt32Array = triangles[index][0]
			if points.has(stays):
				for point in points:
					of_point[point].erase(index)
				triangles[index] = null
				count -= 1
			else:
				points[points.find(gone)] = stays
				triangles[index][0] = points
				of_point[stays][index] = true
		of_point[gone].clear()
		for k in 10:
			shapes[stays][k] += shapes[gone][k]
		# Whatever had to do with the two is worked out again, with those around them.
		var around := { stays: true }
		for index: int in of_point[stays]:
			for point: int in triangles[index][0]:
				around[point] = true
		for edge: Vector2i in costs.keys():
			if edge.x == gone or edge.y == gone:
				costs.erase(edge)
		for point: int in around:
			for index: int in of_point[point]:
				for other: int in triangles[index][0]:
					if other != point:
						costs[Vector2i(point, other)] = cost.call(point, other)
	return _written(p_made, triangles, places, vertex_of)


## p_shape: of the sum of squares of how far a place is from planes, the ten numbers.
static func _add_plane(p_shape: PackedFloat64Array, p_normal: Vector3, p_place: Vector3, p_weight: float) -> void:
	var far := -p_normal.dot(p_place)
	var four := [p_normal.x, p_normal.y, p_normal.z, far]
	var at := 0
	for row in 4:
		for column in range(row, 4):
			p_shape[at] += four[row] * four[column] * p_weight * (1.0 if row == column else 2.0)
			at += 1


static func _off(p_shape: PackedFloat64Array, p_place: Vector3) -> float:
	var four := [p_place.x, p_place.y, p_place.z, 1.0]
	var sum := 0.0
	var at := 0
	for row in 4:
		for column in range(row, 4):
			sum += p_shape[at] * four[row] * four[column]
			at += 1
	return maxf(sum, 0.0)


static func _cost(p_from: int, p_to: int, p_places: PackedVector3Array, p_shapes: Array[PackedFloat64Array], p_of_point: Array[Dictionary], p_triangles: Array, p_made: Dictionary) -> float:
	var sum := _off(p_shapes[p_from], p_places[p_to])
	var paint: Array[Color] = []
	for index: int in p_of_point[p_to]:
		paint.append(p_made.colours[p_triangles[index][1][p_triangles[index][0].find(p_to)]])
	for index: int in p_of_point[p_from]:
		var points: PackedInt32Array = p_triangles[index][0]
		var at := points.find(p_from)
		var one := p_places[points[(at + 1) % 3]]
		var other := p_places[points[(at + 2) % 3]]
		var before := (one - p_places[p_from]).cross(other - p_places[p_from])
		if not points.has(p_to):
			var after := (one - p_places[p_to]).cross(other - p_places[p_to])
			if after.dot(before) < 0.2 * after.length() * before.length():
				return NOT_AT_ALL # it would be turned over
		var own: Color = p_made.colours[p_triangles[index][1][at]]
		var least := 3.0
		for there in paint:
			least = minf(least, (own.r - there.r) ** 2.0 + (own.g - there.g) ** 2.0 + (own.b - there.b) ** 2.0)
		sum += before.length() / 2.0 * least / 3.0 * PAINT_METRES * PAINT_METRES
	return sum


static func _written(p_made: Dictionary, p_triangles: Array, p_places: PackedVector3Array, p_vertex_of: PackedInt32Array) -> Dictionary:
	var made := { places = PackedVector3Array(), normals = PackedVector3Array(), uvs = PackedVector2Array(), layers = PackedFloat32Array(),
		colours = PackedColorArray(), bones = PackedInt32Array(), weights = PackedFloat32Array(), indices = PackedInt32Array() }
	var known := {}
	for triangle: Variant in p_triangles:
		if triangle == null:
			continue
		for k in 3:
			var vertex: int = triangle[1][k]
			var point: int = triangle[0][k]
			var colour: Color = p_made.colours[vertex]
			var key := [point, p_made.layers[vertex], Vector3i((Vector3(colour.r, colour.g, colour.b) * 6.0).round())]
			if not known.has(key):
				known[key] = made.places.size()
				made.places.append(p_places[point])
				made.normals.append(p_made.normals[vertex])
				made.uvs.append(p_made.uvs[vertex])
				made.layers.append(p_made.layers[vertex])
				made.colours.append(colour)
				for at in 4:
					made.bones.append(p_made.bones[p_vertex_of[point] * 4 + at])
					made.weights.append(p_made.weights[p_vertex_of[point] * 4 + at])
			made.indices.append(known[key])
	return made

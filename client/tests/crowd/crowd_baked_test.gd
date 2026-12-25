# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Whether the simpler meshes of a baked avatar still are that avatar. It needs no graphics card:
##   godot --headless --path . --script res://tests/crowd/crowd_baked_test.gd -- --baked=FILE,FILE,...
## Points are spread over each mesh at rest. Of each simpler one:
##   whole      all but WHOLE_SHARE of what is seen of the first mesh from before, behind and the sides is within a
##              level's NEAR_METRES of it. Control: no ankles, as one avatar once had none.
##   face       all but FACE_SHARE of what is seen of the first mesh's skin and eyes in the face from before has its colour there too.
##              Control: one eye is painted over with skin, as one once was lost.
##   colours    all but COLOUR_SHARE of what is seen of it has a colour that is among or between those the first mesh has within
##              NEAR_METRES: paint runs from vertex to vertex, as a far picture's does. Control: the
##              vertices have each other's colours.
## Prints CROWD_BAKED_TEST_PASS or _FAIL.

const Bake := preload("res://crowd/crowd_bake.gd")
const NEAR_METRES: Array[float] = [0.0, 0.02, 0.025, 0.03, 0.045, 0.07]
const WHOLE_SHARE := 0.005
const COLOUR_SHARE := 0.01
const FACE_SHARE := 0.03
const COLOUR_OFF := 0.15
const FACE_METRES := 0.02
const SKIN := Color(0.88, 0.70, 0.64)
const SPACING_METRES := 0.01
const ONE_IN := 3 # points that are asked about

var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var files := PackedStringArray()
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--baked="):
			files = argument.trim_prefix("--baked=").split(",", false)
	for file in files:
		var bake := Bake.new()
		var problem: String = bake.read(file)
		_require(problem.is_empty(), "%s: %.1f MB, triangles %s %s" % [file.get_file(), FileAccess.get_file_as_bytes(file).size() / 1e6, bake.triangles, problem])
		if not problem.is_empty():
			continue
		var pictures: Array[Image] = bake.images
		var first := _points(bake, 0, pictures, 0.0, false)
		for level in range(1, Bake.LEVELS):
			var near := NEAR_METRES[level]
			var cells := _cells(first, near)
			var seen := _seen(first, 4)
			var face := _seen(first, 1, _tall(first[0]) * 0.86, 0)
			for control: bool in [false, true]:
				var lost := _far_from(seen[0], _cells(_points(bake, level, pictures, (0.05 + near) if control else 0.0, false), near), near)
				var mixed := _points(bake, level, pictures, 0.0, control)
				var looks := _points(bake, level, pictures, 0.0, false)
				if control:
					for index in looks[0].size():
						if looks[0][index].x > 0.0 and looks[2][index] == 0:
							looks[1][index] = SKIN
				var plain := _strange(face, looks, _cells(looks, FACE_METRES), FACE_METRES, 1)
				var off := _strange(_seen(mixed, 4), first, cells, near)
				var of := "%s level %d: " % [file.get_file().get_basename(), level]
				var whole := "%.2f%% of the avatar is more than %.0f mm from it (limit %.1f%%)" % [lost * 100.0, near * 1e3, WHOLE_SHARE * 100.0]
				var strange := "%.2f%% of it has a colour that is not there (limit %.0f%%)" % [off * 100.0, COLOUR_SHARE * 100.0]
				var features := "%.2f%% of the face has lost its colour (limit %.0f%%)" % [plain * 100.0, FACE_SHARE * 100.0]
				# In the last mesh an eye is smaller than a pixel.
				if level < Bake.LEVELS - 1:
					_require((plain > FACE_SHARE) == control, ("control, one eye painted over, " if control else "") + of + features)
				if control:
					_require(lost > WHOLE_SHARE, "control, no ankles, " + of + whole)
					_require(off > COLOUR_SHARE, "control, colours of others, " + of + strange)
				else:
					_require(lost <= WHOLE_SHARE, of + whole)
					_require(off <= COLOUR_SHARE, of + strange)
	print("CROWD_BAKED_TEST_PASS" if _failed == 0 and not files.is_empty() else "CROWD_BAKED_TEST_FAIL %d" % _failed)
	quit(0 if _failed == 0 and not files.is_empty() else 1)


func _require(p_is: bool, p_what: String) -> void:
	print(("ok   " if p_is else "FAIL ") + p_what)
	_failed += int(not p_is)


## Points all over a mesh, and their colours.
## With none within p_hole of the ankles' height.
static func _points(p_bake: RefCounted, p_level: int, p_pictures: Array[Image], p_hole: float, p_mixed: bool) -> Array:
	var arrays: Array = (p_bake.meshes[p_level] as ArrayMesh).surface_get_arrays(0)
	var places: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var corners: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var goes: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var paint: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var points := PackedVector3Array()
	var known := {}
	var colours := PackedColorArray()
	var kinds := PackedByteArray()
	for at in range(0, corners.size(), 3):
		var heights := Vector3(places[corners[at]].y, places[corners[at + 1]].y, places[corners[at + 2]].y)
		if heights[heights.min_axis_index()] < 0.17 + p_hole and heights[heights.max_axis_index()] > 0.17 - p_hole and p_hole > 0.0:
			continue
		var one := corners[at]
		var two := corners[at + 1]
		var three := corners[at + 2]
		var parts := clampi(ceili(maxf(places[one].distance_to(places[two]), maxf(places[two].distance_to(places[three]), places[three].distance_to(places[one]))) / SPACING_METRES), 1, 60)
		var layer := roundi(goes[one].y)
		var at_picture := (at + corners.size() / 6 * 3) % corners.size() if p_mixed else at
		for a in parts:
			for b in parts - a:
				var x := (a + 1.0 / 3.0) / parts
				var y := (b + 1.0 / 3.0) / parts
				var z := 1.0 - x - y
				var colour: Color
				if p_level >= 3:
					var other := places.size() / 2 if p_mixed else 0
					colour = (paint[(one + other) % places.size()] * x + paint[(two + other) % places.size()] * y + paint[(three + other) % places.size()] * z).linear_to_srgb()
				else:
					var texel := Bake._texel(p_pictures[layer], uvs[corners[at_picture]] * x + uvs[corners[at_picture + 1]] * y + uvs[corners[at_picture + 2]] * z)
					var tint: Vector4 = p_bake.colours[layer]
					if texel.a * tint.w < p_bake.edges[layer].z:
						continue
					colour = (texel.srgb_to_linear() * Color(tint.x, tint.y, tint.z)).linear_to_srgb()
				var place := places[one] * x + places[two] * y + places[three] * z
				# One in each few millimetres of a colour is enough.
				var key := [Vector3i((place / 0.006).round()), Vector3i((Vector3(colour.r, colour.g, colour.b) * 12.0).round())]
				if known.has(key):
					continue
				known[key] = true
				points.append(place)
				colours.append(colour)
				kinds.append(roundi(paint[one].a * 4.0))
	return [points, colours, kinds]


## The points that are the first to be met from p_ways sides, the first of which is before, above p_least metres,
## of one kind (0 skin and eyes) or of all.
static func _seen(p_points: Array, p_ways: int, p_least := 0.0, p_kind := -1) -> Array:
	var seen := [PackedVector3Array(), PackedColorArray()]
	for way in p_ways:
		var toward := Vector3.BACK.rotated(Vector3.UP, way * PI / 2.0)
		var across := Vector3.UP.cross(toward)
		var nearest := {}
		for index in p_points[0].size():
			var place: Vector3 = p_points[0][index]
			if place.y < p_least:
				continue
			var cell := Vector2i(roundi(place.dot(across) / SPACING_METRES), roundi(place.y / SPACING_METRES))
			if not nearest.has(cell) or place.dot(toward) > (p_points[0][nearest[cell]] as Vector3).dot(toward):
				nearest[cell] = index
		for index: int in nearest.values():
			if p_kind >= 0 and p_points[2][index] != p_kind:
				continue
			seen[0].append(p_points[0][index])
			seen[1].append(p_points[1][index])
	return seen


static func _cells(p_points: Array, p_metres: float) -> Dictionary:
	var cells := {}
	for index in p_points[0].size():
		var cell := Vector3i((p_points[0][index] / p_metres).floor())
		if not cells.has(cell):
			cells[cell] = [PackedVector3Array(), PackedInt32Array()]
		cells[cell][0].append(p_points[0][index])
		cells[cell][1].append(index)
	return cells


static func _tall(p_places: PackedVector3Array) -> float:
	var tall := 0.0
	for place in p_places:
		tall = maxf(tall, place.y)
	return tall


static func _far_from(p_places: PackedVector3Array, p_cells: Dictionary, p_metres: float) -> float:
	var far := 0
	for index in range(0, p_places.size(), ONE_IN):
		far += int(not _any_near(p_places[index], p_cells, p_metres, func(_other: int) -> bool: return true))
	return far * float(ONE_IN) / p_places.size()


static func _strange(p_points: Array, p_first: Array, p_cells: Dictionary, p_metres: float, p_one_in := ONE_IN) -> float:
	var strange := 0
	for index in range(0, p_points[0].size(), p_one_in):
		var colour: Color = p_points[1][index]
		var least := [Vector3.ONE * 9.0]
		var most := [Vector3.ONE * -9.0]
		var own := Vector3(colour.r, colour.g, colour.b)
		strange += int(not _any_near(p_points[0][index], p_cells, p_metres, func(p_other: int) -> bool:
			var other: Color = p_first[1][p_other]
			least[0] = Vector3(other.r, other.g, other.b).min(least[0])
			most[0] = Vector3(other.r, other.g, other.b).max(most[0])
			return own.clamp(least[0], most[0]).distance_to(own) < COLOUR_OFF))
	return strange * float(p_one_in) / p_points[0].size()


static func _any_near(p_place: Vector3, p_cells: Dictionary, p_metres: float, p_fits: Callable) -> bool:
	var middle := Vector3i((p_place / p_metres).floor())
	for x in [0, -1, 1]:
		for y in [0, -1, 1]:
			for z in [0, -1, 1]:
				var held: Array = p_cells.get(middle + Vector3i(x, y, z), [])
				if held.is_empty():
					continue
				for at in held[0].size():
					if p_place.distance_squared_to(held[0][at]) < p_metres * p_metres and p_fits.call(held[1][at]):
						return true
	return false

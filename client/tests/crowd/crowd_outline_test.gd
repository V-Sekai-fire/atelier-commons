# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## How much of somebody's outline moves when their mesh changes to the next, in the pixels of a headset's eye and as
## large as they are when it does. It needs no graphics card:
##   godot --headless --path . --script res://tests/crowd/crowd_outline_test.gd -- --baked=FILE,FILE,...
## Each of the two meshes is filled in black from VIEWS sides, standing and in a stride, and for every point of the one
## outline the nearest of the other is looked for. Half of the points may be PIXELS_MOST from it at most. Control:
## the next mesh is 2 pixels to the side.
## Prints CROWD_OUTLINE_TEST_PASS or _FAIL.

const Bake := preload("res://crowd/crowd_bake.gd")
const PIXELS_MOST := 1.0
const VIEWS := 6
const POSES: Array[int] = [0, 4, 12]
const FARTHEST_LOOKED := 24 # small pixels
const SIZE_METRES := Vector2(1.5, 2.0)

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
		if not problem.is_empty():
			_require(false, problem)
			continue
		for level in Bake.LEVELS - 1:
			for control: bool in [false, true]:
				var tall: float = Bake.PIXELS_TALL[level]
				# Smaller pixels for what is small, so that parts of one are seen.
				var parts := clampi(roundi(480.0 / tall), 1, 8)
				var pixels := tall / bake.tall * parts
				var apart := PackedFloat64Array()
				for pose: int in POSES if not control else [POSES[0]]:
					var one := _posed(bake, level, pose)
					var other := _posed(bake, level + 1, pose)
					for view in VIEWS if not control else 2:
						var turn := view * TAU / VIEWS + 0.2
						apart.append_array(_apart(_filled(bake, level, one, turn, pixels), _filled(bake, level + 1, other, turn, pixels, 2.0 * parts if control else 0.0)))
				apart.sort()
				var median := apart[apart.size() / 2] / parts
				var what := "%s mesh %d to %d at %.0f pixels tall: half of the outline moves at most %.2f pixels (limit %.0f), 95%% of it at most %.2f" % [
						file.get_file().get_basename(), level, level + 1, tall, median, PIXELS_MOST, apart[int(apart.size() * 0.95)] / parts]
				_require((median <= PIXELS_MOST) != control, ("control, 2 pixels aside: " if control else "") + what)
	print("CROWD_OUTLINE_TEST_PASS" if _failed == 0 and not files.is_empty() else "CROWD_OUTLINE_TEST_FAIL %d" % _failed)
	quit(0 if _failed == 0 and not files.is_empty() else 1)


func _require(p_is: bool, p_what: String) -> void:
	print(("ok   " if p_is else "FAIL ") + p_what)
	_failed += int(not p_is)


static func _posed(p_bake: RefCounted, p_level: int, p_pose: int) -> PackedVector3Array:
	var made: Array = p_bake.textures[p_level]
	var rest: PackedFloat32Array = (made[0] as PackedByteArray).to_float32_array()
	var bones: PackedFloat32Array = (made[1] as PackedByteArray).to_float32_array()
	var moments: Array[Transform3D] = []
	for bone in int(made[3]):
		var at := (p_pose * int(made[3]) + bone) * 16
		moments.append(Transform3D(Vector3(bones[at], bones[at + 1], bones[at + 2]), Vector3(bones[at + 4], bones[at + 5], bones[at + 6]),
				Vector3(bones[at + 8], bones[at + 9], bones[at + 10]), Vector3(bones[at + 12], bones[at + 13], bones[at + 14])))
	var places := PackedVector3Array()
	for index in int(made[2]):
		var at := index * 16
		var place := Vector3(rest[at], rest[at + 1], rest[at + 2])
		var posed := Vector3.ZERO
		for k in 4:
			if rest[at + 12 + k] > 0.0:
				posed += moments[int(rest[at + 8 + k])] * place * rest[at + 12 + k]
		places.append(posed)
	return places


## 1 where the body is, in rows of a picture that many pixels a metre, SIZE_METRES large.
static func _filled(p_bake: RefCounted, p_level: int, p_places: PackedVector3Array, p_turn: float, p_pixels: float, p_aside := 0.0) -> Array:
	var wide := ceili(SIZE_METRES.x * p_pixels)
	var high := ceili(SIZE_METRES.y * p_pixels)
	var filled := PackedByteArray()
	filled.resize(wide * high)
	var across := Vector3(cos(p_turn), 0.0, -sin(p_turn))
	var flat := PackedVector2Array()
	for place in p_places:
		flat.append(Vector2((place.dot(across) + SIZE_METRES.x / 2.0) * p_pixels + p_aside, (SIZE_METRES.y - 0.1 - place.y) * p_pixels))
	var arrays: Array = (p_bake.meshes[p_level] as ArrayMesh).surface_get_arrays(0)
	var corners: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var goes: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	for at in range(0, corners.size(), 3):
		var one := flat[corners[at]]
		var two := flat[corners[at + 1]]
		var three := flat[corners[at + 2]]
		var area := (two - one).cross(three - one)
		if absf(area) < 1e-6:
			continue
		if p_level < 3:
			var layer := roundi(goes[corners[at]].y)
			var uv := (uvs[corners[at]] + uvs[corners[at + 1]] + uvs[corners[at + 2]]) / 3.0
			if p_bake.edges[layer].z > 0.0 and Bake._texel(p_bake.images[layer], uv).a * p_bake.colours[layer].w < p_bake.edges[layer].z:
				continue
		var least := one.min(two).min(three)
		var most := one.max(two).max(three)
		for y in range(maxi(ceili(least.y - 0.5), 0), mini(floori(most.y - 0.5), high - 1) + 1):
			# The part of this row that is within all three sides.
			var from := least.x
			var to := most.x
			for side: Array in [[one, two], [two, three], [three, one]]:
				var start: Vector2 = side[0]
				var way: Vector2 = side[1] - side[0]
				var rise := (y + 0.5 - start.y) * way.x
				if absf(way.y) < 1e-9:
					continue
				var x := start.x + rise / way.y
				if (way.y < 0.0) == (area > 0.0):
					from = maxf(from, x)
				else:
					to = minf(to, x)
			for x in range(maxi(ceili(from - 0.5), 0), mini(floori(to - 0.5), wide - 1) + 1):
				filled[y * wide + x] = 1
	return [filled, wide, high]


static func _outline(p_filled: Array) -> PackedInt32Array:
	var filled: PackedByteArray = p_filled[0]
	var wide: int = p_filled[1]
	var found := PackedInt32Array()
	for y in range(1, int(p_filled[2]) - 1):
		for x in range(1, wide - 1):
			var at := y * wide + x
			if filled[at] == 1 and (filled[at - 1] & filled[at + 1] & filled[at - wide] & filled[at + wide]) == 0:
				found.append(at)
	return found


## For every point of either outline, how far the other is.
static func _apart(p_one: Array, p_other: Array) -> PackedFloat64Array:
	var wide: int = p_one[1]
	var outlines := [_outline(p_one), _outline(p_other)]
	var apart := PackedFloat64Array()
	for turn in 2:
		var there := PackedByteArray()
		there.resize(p_one[0].size())
		for at: int in outlines[1 - turn]:
			there[at] = 1
		for at: int in outlines[turn]:
			var best := FARTHEST_LOOKED * FARTHEST_LOOKED
			var reach := 0
			while reach * reach < best:
				for y in range(-reach, reach + 1):
					for x in range(-reach, reach + 1) if absi(y) == reach else ([-reach, reach] if reach > 0 else [0]):
						var place: int = at + y * wide + x
						if x * x + y * y < best and place >= 0 and place < there.size() and there[place] == 1:
							best = x * x + y * y
				reach += 1
			apart.append(sqrt(best))
	return apart

# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Mire's skirt goes with her hips and gives way to a thigh: no server, no window. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/skirt_test.gd [-- --avatar=PATH]
## Her thighs swing as in a walk, against each other, and every vertex is worked out as the engine would. The limits were
## written before the first run. Two controls must break them: the skirt as the file hangs it, on the thighs, whose hem
## tips, and a skirt on the hips that does not give, which the legs come through.

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const Recipe := preload("res://cube_sandbox/avatar_recipe.gd")
const SWING_RADIANS := 0.45
const FRAMES := 96
## No vertex of the hem is further from its place on the hips, unless a leg is behind the cloth less than BESIDE away.
const HEM_METRES := 0.015
const BESIDE_RADIANS := 0.55
## No skin is further outside the cloth. The cloth is looked at in cells of this size, which is as well as it is known.
const THROUGH_METRES := 0.008
const CELLS_AROUND := 96
const CELLS_DOWN := 40
const LOW := 0.70
const HIGH := 0.98
## The hem's vertices hang below this height, and the skin that may come through is between LOW and HIGH.
const HEM_HEIGHT := 0.80
const BEHIND := Vector3(0.0, 0.0, 0.035)


class Body extends RefCounted:
	## Of each vertex: [[bone, weight, place in the bone's frame], ...].
	var skirt: Array[Array] = []
	var skin: Array[Array] = []
	var triangles := PackedInt32Array()


var _failed := false


func _process(_delta: float) -> bool:
	var path := AvatarCache.default_avatar()
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--avatar="):
			path = argument.get_slice("=", 1)
	var avatar := Avatar.new()
	root.add_child(avatar)
	if not avatar.setup(path, Avatar.HEAD_WHOLE) or avatar.recipe.get("skirt", 0) == 0:
		print("AVATAR_SKIPPED Mire has not been fetched (tools/fetch_mire_avatar.gd), and only her skirt is hung by the client")
		quit(0)
		return true
	var skeleton: Skeleton3D = avatar.skeleton
	var skirt := skeleton.get_children(true).filter(func(p_node: Node) -> bool: return p_node.name == "Skirt")[0] as SkeletonModifier3D
	var body := _body_of(avatar.model, skeleton)
	var given := _walk(body, skeleton, skirt, true)
	_check(given[0] <= HEM_METRES, "away from the legs the hem is at most %.1f mm from its place on the hips" % (given[0] * 1e3))
	_check(given[1] <= THROUGH_METRES, "skin is at most %.1f mm outside the cloth" % (given[1] * 1e3))
	_check(given[2] == 0.0, "standing, the hem is where the file has it: %.3f mm" % (given[2] * 1e3))
	var stiff := _walk(body, skeleton, skirt, false)
	_check(stiff[1] > THROUGH_METRES, "control: a skirt that does not give lets the legs %.1f mm through" % (stiff[1] * 1e3))
	var own := _walk(_as_in_file(path, body), skeleton, skirt, false)
	_check(own[0] > HEM_METRES, "control: as the file hangs it the hem tips %.1f mm" % (own[0] * 1e3))
	print("SKIRT_%s" % ("FAIL" if _failed else "PASS"))
	quit(1 if _failed else 0)
	return true


func _check(p_good: bool, p_what: String) -> void:
	print("%s %s" % ["PASS" if p_good else "FAIL", p_what])
	_failed = _failed or not p_good


## The same vertices as the file has them, before the recipe.
func _as_in_file(p_path: String, p_body: Body) -> Body:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	document.append_from_file(p_path, state)
	var bare := document.generate_scene(state)
	var skeleton := bare.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var own := _body_of(bare, skeleton)
	# The file's own names of the bones; the avatar's are the humanoid's.
	var names := { "Upper_leg.L": "LeftUpperLeg", "Upper_leg.R": "RightUpperLeg" }
	var body := Body.new()
	body.skin = p_body.skin
	body.triangles = own.triangles
	var target: Skeleton3D = root.get_child(-1).skeleton
	for vertex in own.skirt:
		var held := []
		for link: Array in vertex:
			var bone_name := skeleton.get_bone_name(link[0])
			var bone := target.find_bone(names.get(bone_name, bone_name))
			held.append([bone, link[1], target.get_bone_global_rest(bone).affine_inverse() * _turned(skeleton, target) * skeleton.get_bone_global_rest(link[0]) * link[2]])
		body.skirt.append(held)
	bare.free()
	return body


## From the file's directions to the avatar's: the reader of VRM 0.x turns a model about.
func _turned(p_from: Skeleton3D, p_to: Skeleton3D) -> Transform3D:
	var one := p_from.get_bone_global_rest(p_from.find_bone("Upper_leg.L")).origin
	var other := p_to.get_bone_global_rest(p_to.find_bone("LeftUpperLeg")).origin
	return Transform3D(Basis(Vector3.UP, PI if one.x * other.x < 0.0 else 0.0), Vector3.ZERO)


func _body_of(p_model: Node, p_skeleton: Skeleton3D) -> Body:
	var body := Body.new()
	for instance: MeshInstance3D in p_model.find_children("*", "MeshInstance3D", true, false):
		var materials := range(instance.mesh.get_surface_count()).map(func(p_at: int) -> String: return instance.mesh.surface_get_material(p_at).resource_name)
		if not materials.has(Recipe.DRESS_MATERIAL):
			continue
		for surface in materials.size():
			var arrays := instance.mesh.surface_get_arrays(surface)
			var held: Array[Array] = []
			for vertex in (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size():
				held.append(_links(arrays, vertex, instance.skin, p_skeleton))
			if materials[surface] == Recipe.DRESS_MATERIAL:
				var piece := preload("res://cube_sandbox/skirt.gd")._lowest_piece(arrays)
				for corner: int in arrays[Mesh.ARRAY_INDEX]:
					if piece.has(corner):
						body.triangles.append(piece.bsearch(corner))
				for vertex in piece:
					body.skirt.append(held[vertex])
			else:
				for links in held:
					var place := _place(links, _rests(p_skeleton))
					if place.y > LOW and place.y < HIGH and absf(place.x) < 0.25:
						body.skin.append(links)
	return body


func _links(p_arrays: Array, p_vertex: int, p_skin: Skin, p_skeleton: Skeleton3D) -> Array:
	var each := (p_arrays[Mesh.ARRAY_BONES] as PackedInt32Array).size() / (p_arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var links := []
	for slot in range(p_vertex * each, (p_vertex + 1) * each):
		var weight: float = p_arrays[Mesh.ARRAY_WEIGHTS][slot]
		if weight > 0.0:
			var bind: int = p_arrays[Mesh.ARRAY_BONES][slot]
			var bone := p_skin.get_bind_bone(bind)
			links.append([bone if bone >= 0 else p_skeleton.find_bone(p_skin.get_bind_name(bind)), weight, p_skin.get_bind_pose(bind) * p_arrays[Mesh.ARRAY_VERTEX][p_vertex]])
	return links


var _known_rests := {}


func _rests(p_skeleton: Skeleton3D) -> Array:
	if not _known_rests.has(p_skeleton):
		_known_rests[p_skeleton] = range(p_skeleton.get_bone_count()).map(func(p_bone: int) -> Transform3D: return p_skeleton.get_bone_global_rest(p_bone))
	return _known_rests[p_skeleton]


static func _place(p_links: Array, p_poses: Array) -> Vector3:
	var place := Vector3.ZERO
	for link: Array in p_links:
		place += (p_poses[link[0]] * (link[2] as Vector3)) * link[1]
	return place


## [how far the hem goes with no leg near, how far skin is outside the cloth, how far the hem is off when standing].
func _walk(p_body: Body, p_skeleton: Skeleton3D, p_skirt: SkeletonModifier3D, p_gives: bool) -> Array[float]:
	var most: Array[float] = [0.0, 0.0, 0.0]
	var rests := _rests(p_skeleton)
	var at_rest: Array = p_body.skirt.map(func(p_links: Array) -> Vector3: return _place(p_links, rests))
	var cloth_at_rest := _cloth(at_rest, p_body.triangles)
	for frame in FRAMES + 1:
		p_skeleton.reset_bone_poses()
		var swing := SWING_RADIANS * sin(TAU * frame / FRAMES)
		for side in 2:
			var thigh := p_skeleton.find_bone(["LeftUpperLeg", "RightUpperLeg"][side])
			var turned: Transform3D = Transform3D(Basis(Vector3.RIGHT, swing if side == 0 else -swing), Vector3.ZERO) * Transform3D((rests[thigh] as Transform3D).basis, Vector3.ZERO)
			turned.origin = (rests[thigh] as Transform3D).origin
			p_skeleton.set_bone_global_pose(thigh, turned)
		if p_gives:
			p_skirt._process_modification_with_delta(1.0 / FRAMES)
		var poses := range(p_skeleton.get_bone_count()).map(func(p_bone: int) -> Transform3D: return p_skeleton.get_bone_global_pose(p_bone))
		var places: Array = p_body.skirt.map(func(p_links: Array) -> Vector3: return _place(p_links, poses))
		var cloth := _cloth(places, p_body.triangles)
		var pushes := PackedFloat32Array()
		for links in p_body.skin:
			var place := _place(links, poses)
			var cell := _cell(place)
			if cell < 0:
				continue
			var out := _out(place)
			if cloth_at_rest[cell] > 0.0 and out > cloth_at_rest[cell] - 0.01:
				pushes.append(_around(place))
			if cloth[cell] > 0.0:
				most[1] = maxf(most[1], out - cloth[cell])
		for vertex in places.size():
			if at_rest[vertex].y > HEM_HEIGHT:
				continue
			var off: float = places[vertex].distance_to(at_rest[vertex])
			if frame == 0:
				most[2] = maxf(most[2], off if off > 1e-5 else 0.0)
			var around := _around(at_rest[vertex])
			if off > most[0] and not Array(pushes).any(func(p_push: float) -> bool: return absf(angle_difference(p_push, around)) < BESIDE_RADIANS):
				most[0] = off
	return most


static func _around(p_place: Vector3) -> float:
	return atan2(p_place.x + BEHIND.x, p_place.z + BEHIND.z)


static func _out(p_place: Vector3) -> float:
	return Vector2(p_place.x + BEHIND.x, p_place.z + BEHIND.z).length()


static func _cell(p_place: Vector3) -> int:
	var down := floori((p_place.y - LOW) / (HIGH - LOW) * CELLS_DOWN)
	return posmod(floori(_around(p_place) / TAU * CELLS_AROUND), CELLS_AROUND) * CELLS_DOWN + down if down >= 0 and down < CELLS_DOWN else -1


## How far out the outermost cloth is, by the place round the body and the height.
static func _cloth(p_places: Array, p_triangles: PackedInt32Array) -> PackedFloat32Array:
	var cloth := PackedFloat32Array()
	cloth.resize(CELLS_AROUND * CELLS_DOWN)
	for corner in range(0, p_triangles.size(), 3):
		var one: Vector3 = p_places[p_triangles[corner]]
		var along: Vector3 = p_places[p_triangles[corner + 1]] - one
		var across: Vector3 = p_places[p_triangles[corner + 2]] - one
		var steps := ceili(maxf(along.length(), across.length()) / 0.006)
		for first in steps + 1:
			for second in steps + 1 - first:
				var place := one + along * (float(first) / steps) + across * (float(second) / steps)
				var cell := _cell(place)
				if cell >= 0:
					cloth[cell] = maxf(cloth[cell], _out(place))
	return cloth

# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SkeletonModifier3D
## A short skirt that goes with the hips and gives way only where a thigh pushes it. A file that hangs its skirt on the
## thighs has a hem that tips with every step; on the hips alone the thighs come through. So the skirt gets PANELS bones
## round the waist, in memory, and each frame every panel is turned out by the least that clears both thighs. There is
## no momentum in it, so nothing swings on: a panel goes out with the leg and comes back at its own pace.

const PANELS := 24
## The waist of the skirt, below which it hangs on its panels, and the height over which it goes over to them, as
## shares of the skirt's height from its hem.
const WAIST := 0.73
const OVER := 0.12
## The cloth is kept this far from the skin.
const CLEAR_METRES := 0.012
## How much of a panel's turn the panels beside it take, the next one first.
const BESIDE: Array[float] = [0.3]
## A thigh raised further than this, in radians, comes out in front of the cloth: a panel takes only LAP_SHARE of the rest,
## or a crouching person would wear an open umbrella.
const LAP := 0.5
const LAP_SHARE := 0.2
## The time in which a panel comes back by two thirds, once the leg is gone.
const BACK_SECONDS := 0.05
const THIGHS: Array[String] = ["LeftUpperLeg", "RightUpperLeg"]
const SHINS: Array[String] = ["LeftLowerLeg", "RightLowerLeg"]
## The skin of a thigh is known by its outermost vertex in each of so many places along it and round it.
const ALONG := 10
const AROUND := 12
## Skin this near to the waist is held by it and pushes nothing.
const HELD_METRES := 0.05
## Steps of the cloth's table round the waist and away from it.
const FOLDS := 96
const REACH := 16
const REACH_METRES := 0.4
const NONE := -9.0

var _material := ""
var _bones := PackedInt32Array()
## Of each panel, in the hips' own frame: how far out the waist is there, and how far it is turned out now.
var _waists := PackedFloat32Array()
var _turns := PackedFloat32Array()
var _sideways := PackedVector3Array()
var _waist := 0.0
## The cloth at rest: its angle from straight down as seen from the waist above it, by the place round the waist (folds
## included) and by the distance from the waist; NONE beyond the hem.
var _cloth := PackedFloat32Array()
var _hips := -1
var _thighs := PackedInt32Array()
## Of each thigh, in its bone's frame, and what each point would ask of the skirt at rest, where the cloth is right.
var _skin: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
var _at_rest: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]


## Puts the skirt on: the piece of p_material's surface that reaches lowest. How many vertices it has, or 0.
func wear(p_model: Node3D, p_skeleton: Skeleton3D, p_material: String) -> int:
	_material = p_material
	_hips = p_skeleton.find_bone("Hips")
	for side in 2:
		_thighs.append(p_skeleton.find_bone(THIGHS[side]))
	if _hips < 0 or _thighs.has(-1):
		return 0
	for instance: MeshInstance3D in p_model.find_children("*", "MeshInstance3D", true, false):
		var mesh := instance.mesh as ArrayMesh
		for surface in mesh.get_surface_count() if mesh != null and instance.skin != null else 0:
			var material := mesh.surface_get_material(surface)
			if material != null and material.resource_name == p_material:
				return _cut(instance, mesh, surface, p_skeleton)
	return 0


func _cut(p_instance: MeshInstance3D, p_mesh: ArrayMesh, p_surface: int, p_skeleton: Skeleton3D) -> int:
	var arrays := p_mesh.surface_get_arrays(p_surface)
	var to_hips := p_skeleton.get_bone_global_rest(_hips).affine_inverse()
	var binds: Array[Transform3D] = []
	var held := PackedInt32Array()
	for bind in p_instance.skin.get_bind_count():
		var bone := p_instance.skin.get_bind_bone(bind)
		held.append(bone if bone >= 0 else p_skeleton.find_bone(p_instance.skin.get_bind_name(bind)))
		binds.append(to_hips * p_skeleton.get_bone_global_rest(held[bind]) * p_instance.skin.get_bind_pose(bind))
	var skirt := _lowest_piece(arrays)
	var places := PackedVector3Array()
	places.resize(skirt.size())
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var each := bones.size() / vertices.size()
	var low := INF
	var high := -INF
	for index in skirt.size():
		places[index] = binds[bones[skirt[index] * each]] * vertices[skirt[index]]
		low = minf(low, places[index].y)
		high = maxf(high, places[index].y)
	var waist := lerpf(low, high, WAIST)
	_hang(places, waist, p_skeleton)
	_lay_out(places, skirt, arrays[Mesh.ARRAY_INDEX])
	_find_skin(p_mesh, binds, held, p_skeleton)

	var skin: Skin = p_instance.skin.duplicate()
	var first := skin.get_bind_count()
	for panel in PANELS:
		skin.add_bind(_bones[panel], Transform3D(Basis.IDENTITY, -_pivot(panel)) * to_hips * p_skeleton.get_bone_global_rest(held[0]) * p_instance.skin.get_bind_pose(0))
		skin.set_bind_name(first + panel, p_skeleton.get_bone_name(_bones[panel]))
	var hips := held.find(_hips)
	for index in skirt.size():
		_hold(bones, weights, skirt[index] * each, each, hips, first, held, places[index], smoothstep(waist + OVER * (high - low), waist, places[index].y))
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	p_instance.mesh = _with_surface(p_mesh, p_surface, arrays)
	p_instance.skin = skin
	return skirt.size()


## The vertices of the piece that has the lowest one; vertices at one place are one, or the seams would part it.
static func _lowest_piece(p_arrays: Array) -> PackedInt32Array:
	var vertices: PackedVector3Array = p_arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = p_arrays[Mesh.ARRAY_INDEX]
	var belongs := PackedInt32Array(range(vertices.size()))
	var known := {}
	var lowest := 0
	for vertex in vertices.size():
		var place := Vector3i((vertices[vertex] * 1e5).round())
		belongs[vertex] = known.get_or_add(place, vertex)
		if vertices[vertex].y < vertices[lowest].y:
			lowest = vertex
	for corner in indices.size():
		var one := _root(belongs, indices[corner])
		belongs[one] = _root(belongs, indices[corner - corner % 3])
	var piece := PackedInt32Array()
	for vertex in vertices.size():
		if _root(belongs, vertex) == _root(belongs, lowest):
			piece.append(vertex)
	return piece


static func _root(p_belongs: PackedInt32Array, p_vertex: int) -> int:
	while p_belongs[p_vertex] != p_vertex:
		p_belongs[p_vertex] = p_belongs[p_belongs[p_vertex]]
		p_vertex = p_belongs[p_vertex]
	return p_vertex


func _pivot(p_panel: int) -> Vector3:
	var around := TAU * p_panel / PANELS
	return Vector3(sin(around) * _waists[p_panel], _waist, cos(around) * _waists[p_panel])


func _hang(p_places: PackedVector3Array, p_waist: float, p_skeleton: Skeleton3D) -> void:
	_waist = p_waist
	for panel in PANELS:
		var around := TAU * panel / PANELS
		var out := Vector3(sin(around), 0.0, cos(around))
		var at_waist := 0.0
		for place in p_places:
			if absf(angle_difference(atan2(place.x, place.z), around)) < PI / PANELS:
				if absf(place.y - p_waist) < 0.03:
					at_waist = maxf(at_waist, place.dot(out))
		_sideways.append(Vector3.UP.cross(out))
		_waists.append(at_waist)
		_turns.append(0.0)
		var bone := p_skeleton.add_bone("Skirt.Panel.%d" % panel)
		p_skeleton.set_bone_parent(bone, _hips)
		p_skeleton.set_bone_rest(bone, Transform3D(Basis.IDENTITY, _pivot(panel)))
		p_skeleton.reset_bone_pose(bone)
		_bones.append(bone)


## Fills the table of the cloth from the skirt's triangles.
func _lay_out(p_places: PackedVector3Array, p_skirt: PackedInt32Array, p_indices: PackedInt32Array) -> void:
	_cloth.resize(FOLDS * REACH)
	_cloth.fill(NONE)
	var known := {}
	for index in p_skirt.size():
		known[p_skirt[index]] = p_places[index]
	for corner in range(0, p_indices.size(), 3):
		if not known.has(p_indices[corner]):
			continue
		var one: Vector3 = known[p_indices[corner]]
		var along: Vector3 = known[p_indices[corner + 1]] - one
		var across: Vector3 = known[p_indices[corner + 2]] - one
		var steps := ceili(maxf(along.length(), across.length()) / 0.006)
		for first in steps + 1:
			for second in steps + 1 - first:
				var from_waist := _from_waist(one + along * (float(first) / steps) + across * (float(second) / steps))
				var cell := _cell(from_waist)
				if from_waist.y >= HELD_METRES and cell >= 0:
					_cloth[cell] = maxf(_cloth[cell], from_waist.z)


## A place in the hips' frame as seen from the waist above it: how far round, in panels, how far off, and at which angle
## from straight down.
func _from_waist(p_place: Vector3) -> Vector3:
	var around := fposmod(atan2(p_place.x, p_place.z) / TAU, 1.0) * PANELS
	var panel := int(around) % PANELS
	var out := Vector2(p_place.x, p_place.z).length() - lerpf(_waists[panel], _waists[(panel + 1) % PANELS], around - floorf(around))
	var down := _waist - p_place.y
	return Vector3(around, sqrt(out * out + down * down), atan2(out, down))


func _cell(p_from_waist: Vector3) -> int:
	var off := int(p_from_waist.y / REACH_METRES * REACH)
	return (int(p_from_waist.x / PANELS * FOLDS) % FOLDS) * REACH + off if off < REACH else -1


## The points of both thighs, from every surface that is not the skirt's.
func _find_skin(p_mesh: ArrayMesh, p_binds: Array[Transform3D], p_held: PackedInt32Array, p_skeleton: Skeleton3D) -> void:
	var farthest := {}
	for surface in p_mesh.get_surface_count():
		var arrays := p_mesh.surface_get_arrays(surface)
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var each := bones.size() / vertices.size()
		for slot in bones.size():
			var side := _thighs.find(p_held[bones[slot]]) if weights[slot] > 0.5 else -1
			if side < 0 or p_mesh.surface_get_material(surface).resource_name == _material:
				continue
			var to_thigh := (p_skeleton.get_bone_global_rest(_hips).affine_inverse() * p_skeleton.get_bone_global_rest(_thighs[side])).affine_inverse()
			var place := to_thigh * p_binds[bones[slot]] * vertices[slot / each]
			var knee := p_skeleton.get_bone_rest(p_skeleton.find_bone(SHINS[side])).origin
			var axis := knee.normalized()
			var along := place.dot(axis) / knee.length()
			var away := place - axis * place.dot(axis)
			var across := axis.cross(Vector3.RIGHT).normalized()
			var around := atan2(away.dot(across), away.dot(axis.cross(across))) / TAU
			var where := Vector3i(side, floori(along * ALONG), floori(around * AROUND))
			if along < 1.0 and (not farthest.has(where) or away.length() > farthest[where][0]):
				farthest[where] = [away.length(), place]
	for where: Vector3i in farthest:
		_skin[where.x].append(farthest[where][1])
	for side in 2:
		var rest := p_skeleton.get_bone_global_rest(_hips).affine_inverse() * p_skeleton.get_bone_global_rest(_thighs[side])
		for point in _skin[side]:
			_at_rest[side].append(maxf(_ask(_from_waist(rest * point)), 0.0))


## Takes the thighs' weight from a vertex, and gives p_share of all of it to the two panels it hangs between.
func _hold(p_bones: PackedInt32Array, p_weights: PackedFloat32Array, p_first: int, p_each: int, p_hips: int, p_panels: int,
		p_held: PackedInt32Array, p_place: Vector3, p_share: float) -> void:
	var by := {}
	for slot in range(p_first, p_first + p_each):
		if p_weights[slot] > 0.0:
			var bind := p_hips if _thighs.has(p_held[p_bones[slot]]) else p_bones[slot]
			by[bind] = by.get(bind, 0.0) + p_weights[slot] * (1.0 - p_share)
	var around := fposmod(atan2(p_place.x, p_place.z) / TAU, 1.0) * PANELS
	var between := around - floorf(around)
	by[p_panels + int(around) % PANELS] = p_share * (1.0 - between)
	by[p_panels + (int(around) + 1) % PANELS] = p_share * between
	var most := by.keys()
	most.sort_custom(func(p_one: int, p_other: int) -> bool: return by[p_one] > by[p_other])
	var sum := 0.0
	for bind: int in most.slice(0, p_each):
		sum += by[bind]
	for slot in p_each:
		p_bones[p_first + slot] = most[slot] if slot < most.size() else 0
		p_weights[p_first + slot] = by[most[slot]] / sum if slot < most.size() else 0.0


static func _with_surface(p_mesh: ArrayMesh, p_surface: int, p_arrays: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.resource_name = p_mesh.resource_name
	mesh.blend_shape_mode = p_mesh.blend_shape_mode
	for shape in p_mesh.get_blend_shape_count():
		mesh.add_blend_shape(p_mesh.get_blend_shape_name(shape))
	for surface in p_mesh.get_surface_count():
		mesh.add_surface_from_arrays(p_mesh.surface_get_primitive_type(surface), p_arrays if surface == p_surface else p_mesh.surface_get_arrays(surface),
				p_mesh.surface_get_blend_shape_arrays(surface), {}, p_mesh.surface_get_format(surface) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
		mesh.surface_set_material(surface, p_mesh.surface_get_material(surface))
		mesh.surface_set_name(surface, p_mesh.surface_get_name(surface))
	return mesh


## How far the cloth has to turn out for a point of the skin that _from_waist saw.
func _ask(p_from_waist: Vector3) -> float:
	var cell := _cell(p_from_waist)
	if cell < 0 or p_from_waist.y < HELD_METRES or _cloth[cell] == NONE:
		return 0.0
	return p_from_waist.z + CLEAR_METRES / p_from_waist.y - _cloth[cell]


func _process_modification_with_delta(p_delta: float) -> void:
	var skeleton := get_skeleton()
	if _bones.is_empty() or skeleton == null:
		return
	var asked := PackedFloat32Array()
	asked.resize(PANELS)
	var to_hips := skeleton.get_bone_global_pose(_hips).affine_inverse()
	for side in 2:
		var pose := to_hips * skeleton.get_bone_global_pose(_thighs[side])
		for index in _skin[side].size():
			var seen := _from_waist(pose * _skin[side][index])
			var turn := _ask(seen) - _at_rest[side][index]
			if turn <= 0.0:
				continue
			# The least turns of the two panels that give this much between them.
			var panel := int(seen.x) % PANELS
			var next := (panel + 1) % PANELS
			var on := seen.x - floorf(seen.x)
			var share := turn / (on * on + (1.0 - on) * (1.0 - on))
			asked[panel] = maxf(asked[panel], share * (1.0 - on))
			asked[next] = maxf(asked[next], share * on)
	var back := exp(-p_delta / BACK_SECONDS)
	for panel in PANELS:
		var turn := asked[panel]
		if turn > LAP:
			turn = LAP + (turn - LAP) * LAP_SHARE
		for far in BESIDE.size():
			for other: int in [panel + far + 1, panel - far - 1]:
				turn = maxf(turn, minf(asked[posmod(other, PANELS)], LAP) * BESIDE[far])
		_turns[panel] = maxf(turn, lerpf(turn, _turns[panel], back))
		skeleton.set_bone_pose_rotation(_bones[panel], Quaternion(_sideways[panel], -_turns[panel]))

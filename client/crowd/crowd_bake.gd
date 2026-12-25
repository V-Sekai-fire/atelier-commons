# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## What a crowd is drawn from, made of an avatar, VRM 0.x or 1.0: six meshes, the first her own, and each coarser than
## the one before, and every vertex of them in every pose (crowd_bake.glsl), so that the graphics card
## needs no skeleton. The poses are strides.json's, by direction, on this avatar's own bones.

const Fewer := preload("crowd_fewer.gd")
const STRIDES := "res://crowd/strides.json"
const STANDING := 4
const PHASES := 32
const POSES := STANDING + 2 * PHASES
## To be changed with whatever changes what is made of an avatar.
const VERSION := 2
const KEPT: Array[StringName] = [&"mesh_arrays", &"textures", &"roughness", &"colours", &"shade_colours", &"edges", &"triangles", &"feet", &"strides", &"tall"]
const LEVELS := 6
## A person who is fewer pixels tall than this in an eye is drawn by the next mesh, and by it from there on.
const PIXELS_TALL: Array[float] = [600.0, 320.0, 140.0, 85.0, 60.0]
## Vertices in a row of the textures: crowd_bake.glsl and crowd_body.gdshader have the same.
const WIDE := 4096
const PICTURE_SIZE := 512
const SURFACES_MOST := 24 # as in crowd_body.gdshaderinc
## How far a surface may be from the avatar's own in each level: about a pixel of a headset where the level begins.
const OFF_METRES: Array[float] = [0.0, 0.0055, 0.0125, 0.012, 0.02]
## In two of them the vertices in a cell of this size are one, and paint comes with the vertex.
const JOINED_METRES: Array[float] = [0.0, 0.0, 0.0, 0.028, 0.07]
## The last mesh is of so many, made of the one before it.
const LAST_TRIANGLES := 550
## What makers call the parts of an avatar; VRoid's own names have CLOTH in them, for shoes too.
const NAMED: Array = [["shoe", "stocking", "boots", "socks"], ["hair", "sheep"], ["cloth", "dress", "spats", "tops", "bottoms", "skirt", "huku", "fuku", "wear"]]
const LEGS: Array = [["LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "LeftToes"], ["RightUpperLeg", "RightLowerLeg", "RightFoot", "RightToes"]]
const ARMS: Array = [["LeftUpperArm", "LeftLowerArm", "LeftHand"], ["RightUpperArm", "RightLowerArm", "RightHand"]]
## The knee bends this much of what the clip's does: people of a crowd do not kick their heels up.
const HEM_SHARE := 0.6
const CALM_KNEE := 0.86
## From so many sides it is asked whether a triangle can be seen.
const WAYS := 24
## Skin below the head that is seen from fewer of them is seen through a slit, which a coarse mesh would make a hole.
const SKIN_WAYS := 3
## Skin is this much simpler than clothes, for it has the eyes in it.
const SKIN_SHARE := 0.45
## The eyes are kept until they are smaller than a pixel.
const FACE_METRES: Array[float] = [0.0, 0.0, 0.0, 0.014, 0.014]
const ANKLE_METRES := 0.05
const SAME_PLACE_METRES := 0.0005
const COVER_METRES := 0.03
## The corners of a triangle, the middles of its sides and its own.
const SHARES: Array[Vector3] = [Vector3(1.0, 0.0, 0.0), Vector3(0.0, 1.0, 0.0), Vector3(0.0, 0.0, 1.0), Vector3(0.5, 0.5, 0.0), Vector3(0.0, 0.5, 0.5),
	Vector3(0.5, 0.0, 0.5), Vector3(1.0, 1.0, 1.0) / 3.0]
const ON_GROUND_METRES := [0.012, 0.03]

## Six ArrayMesh, and for each its places and normals as RenderingDevice textures.
var meshes: Array[ArrayMesh] = []
var mesh_arrays: Array = []
var images: Array[Image] = []
var textures: Array = []
var pictures: Texture2DArray
var roughness := PackedFloat32Array()
## For each surface, as MToon has them: colour, colour in the shade (alpha 1 with MToon, 0 without), and where the shade
## begins, how hard its edge is, and the alpha under which nothing is drawn.
var colours := PackedVector4Array()
var shade_colours := PackedVector4Array()
var edges := PackedVector3Array()
var triangles := PackedInt32Array()
## A pose, a foot: the ankle's x and z, whether it is on the ground, how far through its swing.
var feet := PackedFloat32Array()
## On the mesh: metres of a walked stride and of a jogged one, and how fast each goes.
var strides := PackedFloat32Array()
var tall := 0.0
var _skeleton: Skeleton3D
var _constraints: Array[Node] = [] # what turns the file's helper bones after the others
var _surfaces: Array = []
var _leg_bones := {} # bone -> 1 left, -1 right, with what hangs on them
var _hems := {} # bones that hang on the hips and that nothing in the file turns with the legs
var _hip_height := 1.0
var _ankle_height := 0.1
var _head_height := 1.3


## p_model: a whole-headed model that is in the tree and posed by nothing. The problem, or nothing.
func make(p_model: Node3D) -> String:
	_skeleton = p_model.find_child("GeneralSkeleton", true, false) as Skeleton3D
	if _skeleton == null:
		return "no humanoid skeleton"
	for names: Array in LEGS + ARMS:
		for bone: String in names:
			if not bone.ends_with("Toes") and _skeleton.find_bone(bone) < 0:
				return "no bone %s" % bone
	for side in 2:
		for bone: String in LEGS[side]:
			_leg_bones[_skeleton.find_bone(bone)] = 1.0 if side == 0 else -1.0
	_leg_bones.erase(-1)
	_constraints = p_model.find_children("*", "BoneNodeConstraintApplier", true, false)
	var turned_by_file := {}
	for applier in _constraints:
		for constraint: BoneNodeConstraint in applier.constraints:
			turned_by_file[constraint.target_bone] = true
	var profile := SkeletonProfileHumanoid.new()
	for bone in _skeleton.get_bone_count(): # a parent comes before its children in what the engine reads
		var parent := _skeleton.get_bone_parent(bone)
		if profile.find_bone(_skeleton.get_bone_name(bone)) >= 0:
			continue
		if _leg_bones.has(parent):
			_leg_bones[bone] = _leg_bones[parent]
		elif not turned_by_file.has(bone) and (parent == _skeleton.find_bone("Hips") or _hems.has(parent)):
			_hems[bone] = true
	_hip_height = _rest("LeftUpperLeg").y
	_ankle_height = _rest("LeftFoot").y
	_head_height = _rest("Head").y
	_read_surfaces(p_model)
	if _surfaces.is_empty() or _surfaces.size() > SURFACES_MOST:
		return "%d skinned surfaces" % _surfaces.size()
	_drop_covered()
	_find_outer()
	var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(STRIDES))
	var poses := _poses(table)
	var arrays := {}
	for level in LEVELS:
		arrays = Fewer.than(arrays, LAST_TRIANGLES) if level == LEVELS - 1 else _level(OFF_METRES[level]) if JOINED_METRES[level] == 0.0 else _joined(JOINED_METRES[level], OFF_METRES[level], FACE_METRES[level])
		triangles.append(arrays.indices.size() / 3)
		_finish(arrays)
		textures.append(_bake(arrays, poses))
	for surface: Dictionary in _surfaces:
		images.append(surface.picture)
		roughness.append(surface.roughness)
		colours.append(surface.colour)
		shade_colours.append(surface.shade)
		edges.append(surface.edge)
	_surfaces.clear()
	return ""


## Writes what make() made to p_file. False when it cannot be written.
func write(p_file: String) -> bool:
	var held := { version = VERSION, pictures = images.map(func(p_image: Image) -> PackedByteArray: return p_image.save_webp_to_buffer(true, 0.92)) }
	for what in KEPT:
		held[what] = get(what)
	var file := FileAccess.open_compressed(p_file, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if file == null:
		return false
	file.store_var(held)
	return file.get_error() == OK


## Takes what write() wrote. The problem, or nothing.
func read(p_file: String) -> String:
	var file := FileAccess.open_compressed(p_file, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	var held: Variant = file.get_var() if file != null else null
	if not held is Dictionary or held.get("version") != VERSION:
		return "%s is not a baked avatar of version %d" % [p_file, VERSION]
	for what in KEPT:
		set(what, held[what])
	images.clear()
	for bytes: PackedByteArray in held.pictures:
		var picture := Image.new()
		if picture.load_webp_from_buffer(bytes) != OK:
			return "%s has a picture that is not read" % p_file
		picture.convert(Image.FORMAT_RGBA8)
		picture.generate_mipmaps()
		images.append(picture)
	for arrays: Array in mesh_arrays:
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		meshes.append(mesh)
	mesh_arrays.clear()
	pictures = Texture2DArray.new()
	pictures.create_from_images(images)
	return ""


func _rest(p_bone: String) -> Vector3:
	return _skeleton.get_bone_global_rest(_skeleton.find_bone(p_bone)).origin


## 0 skin, eyes and what is not known, 1 hair, 2 clothes, 3 what is on the feet. Only clothes are tinted.
static func _kind_of(p_name: String) -> int:
	var lower := p_name.to_lower()
	for kind in NAMED.size():
		for part: String in NAMED[kind]:
			if lower.contains(part):
				return [3, 1, 2][kind]
	return 0


## A surface with no vertex that no triangle uses.
static func _used(p_arrays: Array) -> Array:
	var known := {}
	var corners := PackedInt32Array()
	for index: int in p_arrays[Mesh.ARRAY_INDEX]:
		if not known.has(index):
			known[index] = known.size()
		corners.append(known[index])
	var count: int = p_arrays[Mesh.ARRAY_VERTEX].size()
	var made := []
	made.resize(Mesh.ARRAY_MAX)
	made[Mesh.ARRAY_INDEX] = corners
	for what: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]:
		var each: int = p_arrays[what].size() / count
		var values: Variant = p_arrays[what].duplicate()
		values.resize(known.size() * each)
		for index: int in known:
			for at in each:
				values[known[index] * each + at] = p_arrays[what][index * each + at]
		made[what] = values
	return made


static func _append(p_surface: Dictionary, p_arrays: Array, p_bones: PackedInt32Array, p_weights: PackedFloat32Array) -> void:
	var from: int = p_surface.arrays[Mesh.ARRAY_VERTEX].size()
	for what: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV]:
		p_surface.arrays[what].append_array(p_arrays[what])
	var corners: PackedInt32Array = p_surface.arrays[Mesh.ARRAY_INDEX]
	for index: int in p_arrays[Mesh.ARRAY_INDEX]:
		corners.append(from + index)
	p_surface.arrays[Mesh.ARRAY_INDEX] = corners
	p_surface.bones.append_array(p_bones)
	p_surface.weights.append_array(p_weights)


## What a material looks like, of the engine's own kind or MToon's.
static func _look_of(p_material: Material) -> Dictionary:
	var look := { texture = null, colour = Vector4.ONE, shade = Vector4.ZERO, edge = Vector3(0.0, 0.9, 0.0), roughness = 1.0, clear = false,
		name = p_material.resource_name if p_material != null else "" }
	var plain := p_material as BaseMaterial3D
	var toon := p_material as ShaderMaterial
	if plain != null:
		look.texture = plain.albedo_texture
		look.colour = _linear(plain.albedo_color)
		look.roughness = plain.roughness
		look.clear = plain.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED
	elif toon != null and toon.shader != null:
		look.texture = toon.get_shader_parameter(&"_MainTex")
		look.colour = _linear(_or(toon.get_shader_parameter(&"_Color"), Color.WHITE))
		look.shade = _linear(_or(toon.get_shader_parameter(&"_ShadeColor"), Color(0.97, 0.81, 0.86)))
		look.shade.w = 1.0
		look.edge.x = _or(toon.get_shader_parameter(&"_ShadeShift"), 0.0)
		look.edge.y = _or(toon.get_shader_parameter(&"_ShadeToony"), 0.9)
		look.clear = toon.shader.resource_path.contains("_trans") or toon.shader.resource_path.contains("_cutout")
	if look.clear:
		look.edge.z = 0.5
	return look


static func _or(p_value: Variant, p_default: Variant) -> Variant:
	return p_default if p_value == null else p_value


static func _linear(p_colour: Variant) -> Vector4:
	var colour: Color = p_colour if p_colour is Color else Color(p_colour.x, p_colour.y, p_colour.z, p_colour.w)
	var linear := colour.srgb_to_linear()
	return Vector4(linear.r, linear.g, linear.b, colour.a)


## Nothing here swings. What hangs on the hips goes partly with the leg beside it, or the leg would come through.
func _hang(p_bones: PackedInt32Array, p_weights: PackedFloat32Array, p_from: int, p_place: Vector3) -> void:
	var share := HEM_SHARE * smoothstep(_hip_height, _hip_height * 0.75, p_place.y) * smoothstep(0.0, 0.08, absf(p_place.x))
	if share <= 0.0:
		return
	var hangs := 0.0
	var least := p_from
	for at in range(p_from, p_from + 4):
		if _hems.has(p_bones[at]):
			hangs += p_weights[at]
		if p_weights[at] < p_weights[least]:
			least = at
	if hangs <= 0.0 or p_weights[least] > 0.05:
		return
	hangs -= p_weights[least] if _hems.has(p_bones[least]) else 0.0
	for at in range(p_from, p_from + 4):
		if at != least and _hems.has(p_bones[at]):
			p_weights[at] *= 1.0 - share
	p_bones[least] = _skeleton.find_bone(LEGS[0 if p_place.x > 0.0 else 1][0])
	p_weights[least] += hangs * share


func _read_surfaces(p_model: Node3D) -> void:
	var of_material := {} # a material -> its surface: some files have one in dozens of pieces
	for instance: MeshInstance3D in p_model.find_children("*", "MeshInstance3D", true, false):
		if instance.mesh == null or instance.skin == null:
			continue
		var bone_of := PackedInt32Array()
		var at_rest: Array[Transform3D] = []
		for bind in instance.skin.get_bind_count():
			var bone_name := instance.skin.get_bind_name(bind)
			var bone := _skeleton.find_bone(bone_name) if bone_name != &"" else instance.skin.get_bind_bone(bind)
			bone_of.append(maxi(bone, 0))
			at_rest.append(_skeleton.get_bone_global_rest(maxi(bone, 0)) * instance.skin.get_bind_pose(bind))
		for surface in instance.mesh.get_surface_count():
			var arrays := instance.mesh.surface_get_arrays(surface)
			if arrays[Mesh.ARRAY_BONES] == null or arrays[Mesh.ARRAY_INDEX] == null or arrays[Mesh.ARRAY_TEX_UV] == null:
				continue
			arrays = _used(arrays)
			var material := instance.get_active_material(surface)
			var look := _look_of(material)
			var picture: Image = null
			if of_material.has(material):
				picture = of_material[material].picture
			elif look.texture != null:
				picture = (look.texture as Texture2D).get_image()
				if picture.is_compressed():
					picture.decompress()
			else:
				picture = Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
				picture.fill(Color.WHITE)
			if not of_material.has(material):
				picture.convert(Image.FORMAT_RGBA8)
				picture.resize(PICTURE_SIZE, PICTURE_SIZE, Image.INTERPOLATE_LANCZOS)
				picture.generate_mipmaps()
			# Everything in the skeleton's space at rest, so that one set of bones moves every surface.
			var places: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var held := bones.size() / places.size()
			var moved := at_rest.any(func(p_place: Transform3D) -> bool: return p_place.origin.length() > 1e-5 or not p_place.basis.is_equal_approx(Basis.IDENTITY))
			var held_bones := PackedInt32Array()
			var held_weights := PackedFloat32Array()
			for index in places.size():
				var place := Vector3.ZERO
				var normal := Vector3.ZERO
				var whole := 0.0
				for at in range(index * held, (index + 1) * held):
					whole += weights[at]
					if moved:
						place += at_rest[bones[at]] * places[index] * weights[at]
						normal += at_rest[bones[at]].basis * normals[index] * weights[at]
				if moved:
					places[index] = place / maxf(whole, 0.001)
					normals[index] = normal.normalized()
				for at in range(index * held, index * held + 4):
					held_bones.append(bone_of[bones[at]])
					held_weights.append(weights[at] / maxf(whole, 0.001))
				_hang(held_bones, held_weights, index * 4, places[index])
			arrays[Mesh.ARRAY_VERTEX] = places
			arrays[Mesh.ARRAY_NORMAL] = normals
			if of_material.has(material):
				_append(of_material[material], arrays, held_bones, held_weights)
				continue
			_surfaces.append({ arrays = arrays, bones = held_bones, weights = held_weights, picture = picture, roughness = look.roughness, colour = look.colour, shade = look.shade,
				edge = look.edge, clear = look.clear, kind = _kind_of(look.name), under = PackedInt32Array() })
			of_material[material] = _surfaces[-1]


## Skin under clothes is never seen, and shows through where both are made simpler: a triangle of it goes when at every
## corner clothes lie over it within COVER_METRES. Where their picture is clear there are no clothes.
func _drop_covered() -> void:
	var over := {}
	for surface: Dictionary in _surfaces:
		if surface.kind < 2:
			continue
		var places: PackedVector3Array = surface.arrays[Mesh.ARRAY_VERTEX]
		var corners: PackedInt32Array = surface.arrays[Mesh.ARRAY_INDEX]
		var uvs: PackedVector2Array = surface.arrays[Mesh.ARRAY_TEX_UV]
		for at in range(0, corners.size(), 3):
			for share: Vector3 in SHARES:
				var uv := uvs[corners[at]] * share.x + uvs[corners[at + 1]] * share.y + uvs[corners[at + 2]] * share.z
				if surface.clear and _texel(surface.picture, uv).a * surface.colour.w < surface.edge.z:
					continue
				var place := places[corners[at]] * share.x + places[corners[at + 1]] * share.y + places[corners[at + 2]] * share.z
				var cell := Vector3i((place / COVER_METRES).floor())
				if not over.has(cell):
					over[cell] = PackedVector3Array()
				over[cell].append(place)
	for surface: Dictionary in _surfaces:
		if surface.kind != 0:
			continue
		var places: PackedVector3Array = surface.arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = surface.arrays[Mesh.ARRAY_NORMAL]
		var covered := PackedByteArray()
		for index in places.size():
			covered.append(1 if _is_covered(over, places[index], normals[index]) else 0)
		var kept := PackedInt32Array()
		var corners: PackedInt32Array = surface.arrays[Mesh.ARRAY_INDEX]
		for at in range(0, corners.size(), 3):
			var one := [corners[at], corners[at + 1], corners[at + 2]]
			if covered[corners[at]] + covered[corners[at + 1]] + covered[corners[at + 2]] < 3:
				kept.append_array(one)
			else:
				surface.under.append_array(one)
		surface.arrays[Mesh.ARRAY_INDEX] = kept


## What somebody sees from anywhere: without the inside of the hair, the back of the eyes, and cloth under cloth. The
## levels whose vertices are joined are made of it, or what is hidden would be in their paint.
func _find_outer() -> void:
	var faces := PackedVector3Array()
	var solid := PackedVector3Array()
	for surface: Dictionary in _surfaces:
		var places: PackedVector3Array = surface.arrays[Mesh.ARRAY_VERTEX]
		for index: int in surface.arrays[Mesh.ARRAY_INDEX]:
			faces.append(places[index])
			if not surface.clear:
				solid.append(places[index])
	var all := TriangleMesh.new()
	all.create_from_faces(solid)
	var ways := PackedVector3Array()
	for index in WAYS:
		var up := 1.0 - (index + 0.5) / (WAYS / 2.0)
		ways.append(Vector3(cos(index * 2.399963) * sqrt(1.0 - up * up), up, sin(index * 2.399963) * sqrt(1.0 - up * up)))
	var at := 0
	for surface: Dictionary in _surfaces:
		var kept := PackedInt32Array()
		var corners: PackedInt32Array = surface.arrays[Mesh.ARRAY_INDEX]
		var last := 0
		for corner in range(0, corners.size(), 3):
			var middle := (faces[at] + faces[at + 1] + faces[at + 2]) / 3.0
			at += 3
			var wanted := SKIN_WAYS if surface.kind == 0 and middle.y < _head_height else 1
			for turn in ways.size():
				var way := ways[(last + turn) % ways.size()]
				if all.intersect_ray(middle + way * 0.002, way).is_empty():
					wanted -= 1
					if wanted > 0:
						continue
					kept.append_array([corners[corner], corners[corner + 1], corners[corner + 2]])
					last = (last + turn) % ways.size() # its neighbour is likely seen from there too
					break
			if kept.is_empty() or kept[-1] != corners[corner + 2] or kept[-2] != corners[corner + 1]:
				surface.under.append_array([corners[corner], corners[corner + 1], corners[corner + 2]])
		surface.outer = kept


static func _is_covered(p_over: Dictionary, p_place: Vector3, p_normal: Vector3) -> bool:
	var middle := Vector3i((p_place / COVER_METRES).floor())
	for x in [-1, 0, 1]:
		for y in [-1, 0, 1]:
			for z in [-1, 0, 1]:
				for cloth: Vector3 in p_over.get(middle + Vector3i(x, y, z), PackedVector3Array()):
					var from := cloth - p_place
					var out := from.dot(p_normal)
					if out > -0.004 and out < COVER_METRES and from.length_squared() - out * out < 0.012 * 0.012:
						return true
	return false


## The fewest triangles that are nowhere farther than p_off metres from the mesh.
static func _simpler(p_arrays: Array, p_off: float) -> PackedInt32Array:
	if p_off <= 0.0:
		return p_arrays[Mesh.ARRAY_INDEX]
	var plain := []
	plain.resize(Mesh.ARRAY_MAX)
	for index: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_INDEX]:
		plain[index] = p_arrays[index]
	var importer := ImporterMesh.new()
	importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, plain)
	importer.generate_lods(60.0, 60.0, [])
	var best: PackedInt32Array = p_arrays[Mesh.ARRAY_INDEX]
	for lod in importer.get_surface_lod_count(0):
		if importer.get_surface_lod_size(0, lod) <= p_off:
			best = importer.get_surface_lod_indices(0, lod)
	return best


## The first levels keep the pictures.
func _level(p_off: float) -> Dictionary:
	var made := _empty()
	for layer in _surfaces.size():
		var surface: Dictionary = _surfaces[layer]
		var arrays: Array = surface.arrays
		var indices := _simpler(arrays, p_off * (SKIN_SHARE if surface.kind == 0 else 1.0))
		var known := {}
		for index in indices:
			if not known.has(index):
				known[index] = made.places.size()
				made.places.append(arrays[Mesh.ARRAY_VERTEX][index])
				made.normals.append(arrays[Mesh.ARRAY_NORMAL][index])
				made.uvs.append(arrays[Mesh.ARRAY_TEX_UV][index])
				made.layers.append(layer)
				made.colours.append(Color(1.0, 1.0, 1.0, surface.kind / 4.0))
				for at in range(index * 4, index * 4 + 4):
					made.bones.append(surface.bones[at])
					made.weights.append(surface.weights[at])
			made.indices.append(known[index])
	return made


static func _empty() -> Dictionary:
	return { places = PackedVector3Array(), normals = PackedVector3Array(), uvs = PackedVector2Array(), layers = PackedFloat32Array(),
		colours = PackedColorArray(), bones = PackedInt32Array(), weights = PackedFloat32Array(), indices = PackedInt32Array() }


## The last ones are painted by vertex: the vertices of a material in a cell are one. Materials are never mixed, or an eye
## would run into the face; where two of them meet they have the same places, so that no gap opens between them, and skin
## and stockings go on a cell's width under what covers them, a little deeper.
func _joined(p_metres: float, p_off: float, p_face: float) -> Dictionary:
	var cell_of := {}
	var made := _empty()
	var counts := PackedInt32Array()
	var met := {} # a place -> the cell of a vertex there
	var joined_to := PackedInt32Array()
	for layer in _surfaces.size():
		var surface: Dictionary = _surfaces[layer]
		var arrays: Array = surface.arrays
		var places: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		# From what the picture is at a texel for about each cell.
		var picture: Image = surface.picture.duplicate()
		picture.clear_mipmaps()
		picture.resize(256, 256, Image.INTERPOLATE_BILINEAR)
		var seen := PackedByteArray()
		seen.resize(places.size())
		for index: int in surface.outer:
			seen[index] = 1
		var corners: PackedInt32Array = surface.outer.duplicate()
		if surface.kind == 0 or surface.kind == 3:
			var edge := _edge_under(surface, p_metres)
			for index in edge:
				if seen[index] == 0:
					seen[index] = 2
			corners.append_array(edge)
		var known := PackedInt32Array()
		for index in places.size():
			var texel := _texel(picture, uvs[index])
			if seen[index] == 0 or texel.a * surface.colour.w < surface.edge.z:
				known.append(-1)
				continue
			var colour := texel.srgb_to_linear() * Color(surface.colour.x, surface.colour.y, surface.colour.z)
			# A face is looked at from farther than anything else.
			var cell_metres := minf(p_metres * 0.5, p_face) if surface.kind == 0 and places[index].y > _head_height else p_metres
			var cell_at := Vector3i((places[index] / cell_metres).floor())
			# Teeth and the white of an eye are not to run into the skin around them.
			var white: bool = surface.kind == 0 and maxf(colour.r, maxf(colour.g, colour.b)) - minf(colour.r, minf(colour.g, colour.b)) < 0.12
			# A shoe and the stocking in it, of one colour, are one where a cell is as large as an ankle.
			var part := layer
			if surface.kind == 3 and p_metres > ANKLE_METRES:
				var shown := colour.linear_to_srgb()
				part = SURFACES_MOST + roundi(shown.r * 3.0) * 16 + roundi(shown.g * 3.0) * 4 + roundi(shown.b * 3.0)
			var key := Vector4i(cell_at.x, cell_at.y, cell_at.z, (((part * 2 + int(colour.g > 0.15)) * 2 + int(white)) * 2 + int(cell_metres < p_metres)) * 2 + int(seen[index] == 2))
			if not cell_of.has(key):
				cell_of[key] = made.places.size()
				made.places.append(Vector3.ZERO)
				made.normals.append(Vector3.ZERO)
				made.uvs.append(Vector2.ZERO)
				made.layers.append(layer)
				made.colours.append(Color(0.0, 0.0, 0.0, 0.0))
				counts.append(0)
				joined_to.append(cell_of[key])
				for at in range(index * 4, index * 4 + 4):
					made.bones.append(surface.bones[at])
					made.weights.append(surface.weights[at])
			var cell: int = cell_of[key]
			known.append(cell)
			var point := Vector3i((places[index] / SAME_PLACE_METRES).round())
			if seen[index] == 2:
				pass
			elif not met.has(point):
				met[point] = cell
			elif met[point] != cell:
				var one := _first_of(joined_to, met[point])
				var other := _first_of(joined_to, cell)
				joined_to[maxi(one, other)] = mini(one, other)
			made.places[cell] += places[index] - (normals[index] * p_metres * 0.2 if seen[index] == 2 else Vector3.ZERO)
			# The two sides of one cloth would leave nothing of each other; the shader turns a normal to the eye.
			made.normals[cell] += normals[index] if made.normals[cell].dot(normals[index]) >= 0.0 else -normals[index]
			made.uvs[cell] += Vector2(surface.roughness, 0.0)
			made.colours[cell] += Color(colour.r, colour.g, colour.b, surface.kind / 4.0)
			counts[cell] += 1
		for at in range(0, corners.size(), 3):
			var one := known[corners[at]]
			var two := known[corners[at + 1]]
			var three := known[corners[at + 2]]
			if one >= 0 and two >= 0 and three >= 0 and one != two and two != three and three != one:
				made.indices.append_array([one, two, three])
	var sums := {}
	for cell in counts.size():
		var first := _first_of(joined_to, cell)
		var sum: Array = sums.get(first, [Vector3.ZERO, 0])
		sums[first] = [sum[0] + made.places[cell], sum[1] + counts[cell]]
	for cell in counts.size():
		# Only cells side by side share a place: a chain of them along a whole border must not end in one point.
		var together: Array = sums[_first_of(joined_to, cell)]
		var shared: Vector3 = together[0] / together[1]
		var own: Vector3 = made.places[cell] / counts[cell]
		made.places[cell] = shared if shared.distance_to(own) < p_metres else own
		made.uvs[cell] /= counts[cell]
		made.normals[cell] = made.normals[cell].normalized() if made.normals[cell].length() > 0.01 else Vector3.UP
		made.colours[cell] = made.colours[cell] / counts[cell]
	made.indices = _once(made.indices)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = made.places
	arrays[Mesh.ARRAY_NORMAL] = made.normals
	arrays[Mesh.ARRAY_TEX_UV] = made.uvs
	arrays[Mesh.ARRAY_INDEX] = made.indices
	made.indices = _simpler(arrays, p_off)
	return _only_used(made)


## The covered triangles of a surface, below the head, within p_metres of what is seen of it.
func _edge_under(p_surface: Dictionary, p_metres: float) -> PackedInt32Array:
	var places: PackedVector3Array = p_surface.arrays[Mesh.ARRAY_VERTEX]
	var near := {}
	for index: int in p_surface.outer:
		var cell := Vector3i((places[index] / p_metres).floor())
		if near.get(cell, false):
			continue
		for x in [-1, 0, 1]:
			for y in [-1, 0, 1]:
				for z in [-1, 0, 1]:
					near[cell + Vector3i(x, y, z)] = near.get(cell + Vector3i(x, y, z), false)
		near[cell] = true
	var kept := PackedInt32Array()
	for at in range(0, p_surface.under.size(), 3):
		var middle: Vector3 = (places[p_surface.under[at]] + places[p_surface.under[at + 1]] + places[p_surface.under[at + 2]]) / 3.0
		if middle.y < _head_height and near.has(Vector3i((middle / p_metres).floor())):
			kept.append_array([p_surface.under[at], p_surface.under[at + 1], p_surface.under[at + 2]])
	return kept


static func _texel(p_picture: Image, p_uv: Vector2) -> Color:
	return p_picture.get_pixel(posmod(floori(p_uv.x * p_picture.get_width()), p_picture.get_width()), posmod(floori(p_uv.y * p_picture.get_height()), p_picture.get_height()))


static func _first_of(p_joined_to: PackedInt32Array, p_cell: int) -> int:
	while p_joined_to[p_cell] != p_cell:
		p_cell = p_joined_to[p_cell]
	return p_cell


static func _once(p_indices: PackedInt32Array) -> PackedInt32Array:
	var seen := {}
	var kept := PackedInt32Array()
	for at in range(0, p_indices.size(), 3):
		var corners := [p_indices[at], p_indices[at + 1], p_indices[at + 2]]
		corners.sort()
		var key := Vector3i(corners[0], corners[1], corners[2])
		if not seen.has(key):
			seen[key] = true
			kept.append_array([p_indices[at], p_indices[at + 1], p_indices[at + 2]])
	return kept


static func _only_used(p_made: Dictionary) -> Dictionary:
	var made := _empty()
	var known := {}
	for index: int in p_made.indices:
		if not known.has(index):
			known[index] = made.places.size()
			for what: String in ["places", "normals", "uvs", "layers", "colours"]:
				made[what].append(p_made[what][index])
			for at in range(index * 4, index * 4 + 4):
				made.bones.append(p_made.bones[at])
				made.weights.append(p_made.weights[at])
		made.indices.append(known[index])
	return made


## The mesh as the engine holds it, standing; UV2 is how much a vertex goes with a foot, left above 0, and its picture.
func _finish(p_made: Dictionary) -> void:
	var goes := PackedVector2Array()
	for index in p_made.places.size():
		var side := 0.0
		for at in range(index * 4, index * 4 + 4):
			side += _leg_bones.get(p_made.bones[at], 0.0) * p_made.weights[at]
		var down := clampf((_hip_height - p_made.places[index].y) / (_hip_height - _ankle_height), 0.0, 1.0)
		goes.append(Vector2(side * down, p_made.layers[index]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = p_made.places
	arrays[Mesh.ARRAY_NORMAL] = p_made.normals
	arrays[Mesh.ARRAY_COLOR] = p_made.colours
	arrays[Mesh.ARRAY_TEX_UV] = p_made.uvs
	arrays[Mesh.ARRAY_TEX_UV2] = goes
	arrays[Mesh.ARRAY_INDEX] = p_made.indices
	for place: Vector3 in p_made.places:
		tall = maxf(tall, place.y)
	mesh_arrays.append(arrays)


## Every bone's motion from rest in every pose, and what the feet do in each.
func _poses(p_table: Dictionary) -> Array:
	var rows: Array = []
	for pose: Array in p_table.stand.poses:
		rows.append(pose)
	rows.append_array(p_table.walk.poses)
	rows.append_array(p_table.jog.poses)
	var stand_height: float = p_table.stand.poses[0][19]
	var leg := _rest("LeftUpperLeg").distance_to(_rest("LeftLowerLeg")) + _rest("LeftLowerLeg").distance_to(_rest("LeftFoot"))
	for cycle: Dictionary in [p_table.walk, p_table.jog]:
		strides.append(cycle.metres * leg / cycle.leg_metres)
	strides.append(strides[0] / p_table.walk.seconds)
	strides.append(strides[1] / p_table.jog.seconds)
	var clip_flat := 0.0 # the pitch of a foot on the ground, in the clip
	for row in STANDING:
		clip_flat += atan2(-rows[row][7], Vector2(rows[row][6], rows[row][8]).length()) / STANDING
	var poses: Array = []
	for row in POSES:
		var cycle: Dictionary = p_table.stand if row < STANDING else p_table.walk if row < STANDING + PHASES else p_table.jog
		_pose(rows[row], stand_height, leg / cycle.leg_metres, clip_flat, row < STANDING)
		var moments: Array[Transform3D] = []
		for bone in _skeleton.get_bone_count():
			moments.append(_skeleton.get_bone_global_pose(bone) * _skeleton.get_bone_global_rest(bone).affine_inverse())
		poses.append(moments)
	for bone in _skeleton.get_bone_count():
		_skeleton.reset_bone_pose(bone)
	_plant(poses)
	return poses


## Where p_bone is at rest. An avatar need not have toes: then they are where a foot has them.
func _end(p_bone: String) -> Vector3:
	if _skeleton.find_bone(p_bone) >= 0:
		return _rest(p_bone)
	var foot := _rest(p_bone.replace("Toes", "Foot"))
	return Vector3(foot.x, foot.y * 0.25, foot.z + foot.y * 1.2)


## Points p_bone, whose end is p_next's joint, along p_toward, with no twist of its own.
func _point(p_bone: String, p_next: String, p_toward: Vector3) -> void:
	var bone := _skeleton.find_bone(p_bone)
	var place := _skeleton.get_bone_global_pose(bone)
	var along := (place * (_skeleton.get_bone_global_rest(bone).affine_inverse() * _end(p_next)) - place.origin).normalized()
	_turn(bone, Basis(Quaternion(along, p_toward.normalized())))


func _turn(p_bone: int, p_turn: Basis) -> void:
	var parent := _skeleton.get_bone_global_pose(_skeleton.get_bone_parent(p_bone)).basis.orthonormalized() if _skeleton.get_bone_parent(p_bone) >= 0 else Basis.IDENTITY
	_skeleton.set_bone_pose_rotation(p_bone, (parent.inverse() * p_turn * _skeleton.get_bone_global_pose(p_bone).basis.orthonormalized()).get_rotation_quaternion())


func _pose(p_row: Array, p_stand_height: float, p_size: float, p_clip_flat: float, p_stands: bool) -> void:
	for bone in _skeleton.get_bone_count():
		_skeleton.reset_bone_pose(bone)
	var hips := _skeleton.find_bone("Hips")
	_skeleton.set_bone_pose_position(hips, _skeleton.get_bone_rest(hips).origin
			+ Vector3(p_row[18], p_row[19] - p_stand_height, 0.0 if p_stands else p_row[20]) * p_size)
	if not p_stands:
		_turn(hips, Basis.from_euler(Vector3(0.0, p_row[22] * 0.8, p_row[23] * 0.4)))
		var chest := _skeleton.find_bone("Chest")
		if chest >= 0:
			_turn(chest, Basis.from_euler(Vector3(0.03, -p_row[22] * 1.5, -p_row[23] * 0.4)))
		var head := _skeleton.find_bone("Head")
		_turn(head, _skeleton.get_bone_global_pose(head).basis.orthonormalized().inverse()
				* _skeleton.get_bone_global_rest(head).basis.orthonormalized())
	for side in 2:
		var at := side * 9
		var away := 1.0 if side == 0 else -1.0
		var thigh := Vector3(p_row[at], p_row[at + 1], p_row[at + 2]).normalized()
		_point(LEGS[side][0], LEGS[side][1], thigh)
		_point(LEGS[side][1], LEGS[side][2], thigh.slerp(Vector3(p_row[at + 3], p_row[at + 4], p_row[at + 5]).normalized(), CALM_KNEE))
		var rest_foot := _end(LEGS[side][3]) - _rest(LEGS[side][2])
		var pitch := atan2(-rest_foot.y, rest_foot.z)
		if not p_stands:
			pitch += atan2(-p_row[at + 7], p_row[at + 8]) - p_clip_flat
		var out := asin(clampf(p_row[at + 6], -0.35, 0.35))
		_point(LEGS[side][2], LEGS[side][3], Vector3(sin(out) * cos(pitch), -sin(pitch), cos(out) * cos(pitch)))
		var swing := 0.0 if p_stands else clampf(-0.6 * thigh.z + 0.03, -0.4, 0.4)
		_point(ARMS[side][0], ARMS[side][1], Vector3(0.36 * away, -1.0, swing - 0.05))
		_point(ARMS[side][1], ARMS[side][2], Vector3(0.20 * away, -1.0, swing + (0.10 if p_stands else 0.24)))
	for constraint in _constraints:
		constraint.do_process()


## Puts each pose on the ground by its lowest vertex of a foot, and follows what touches it: while a foot is down, its
## place in `feet` goes as the part of the sole that touches does, through the roll from heel to toe.
func _plant(p_poses: Array) -> void:
	var soles: Array = [[], []] # places at rest with their bones and weights
	for surface: Dictionary in _surfaces:
		var places: PackedVector3Array = surface.arrays[Mesh.ARRAY_VERTEX]
		for index in places.size():
			if places[index].y > _ankle_height:
				continue
			var side := 0.0
			for at in range(index * 4, index * 4 + 4):
				side += _leg_bones.get(surface.bones[at], 0.0) * surface.weights[at]
			if absf(side) > 0.9:
				soles[0 if side > 0.0 else 1].append([places[index], surface.bones.slice(index * 4, index * 4 + 4), surface.weights.slice(index * 4, index * 4 + 4)])
	var posed: Array = []
	for row in POSES:
		var moments: Array = p_poses[row]
		posed.append([_soles_at(soles[0], moments), _soles_at(soles[1], moments)])
	for group: Array in [[0, STANDING], [STANDING, PHASES], [STANDING + PHASES, PHASES]]:
		var lowest_of_all := INF
		var lowest := PackedFloat32Array()
		for row in range(group[0], group[0] + group[1]):
			var low := INF
			for side in 2:
				for place: Vector3 in posed[row][side]:
					low = minf(low, place.y)
			lowest.append(low)
			lowest_of_all = minf(lowest_of_all, low)
		for row in group[1]:
			# Somebody who jogs is off the ground for a moment; one who walks never is.
			var drop := lowest[row] if group[0] < STANDING + PHASES else minf(lowest[row], lowest_of_all + 0.03)
			for bone in p_poses[group[0] + row].size():
				p_poses[group[0] + row][bone].origin.y -= drop
			for side in 2:
				for index in posed[group[0] + row][side].size():
					posed[group[0] + row][side][index].y -= drop
	var ankles: Array = []
	for row in POSES:
		var one := []
		for side in 2:
			var bone := _skeleton.find_bone(LEGS[side][2])
			var place: Vector3 = p_poses[row][bone] * _skeleton.get_bone_global_rest(bone).origin
			one.append(Vector2(place.x, place.z))
		ankles.append(one)
	feet.resize(POSES * 2 * 4)
	for row in STANDING:
		for side in 2:
			_set_foot(row, side, ankles[row][side], 1.0, 0.0)
	for cycle in 2:
		for side in 2:
			_follow(STANDING + cycle * PHASES, side, posed, ankles, ON_GROUND_METRES[cycle])


func _set_foot(p_row: int, p_side: int, p_place: Vector2, p_down: float, p_swing: float) -> void:
	var at := (p_row * 2 + p_side) * 4
	feet[at] = p_place.x
	feet[at + 1] = p_place.y
	feet[at + 2] = p_down
	feet[at + 3] = p_swing


static func _soles_at(p_sole: Array, p_moments: Array) -> PackedVector3Array:
	var places := PackedVector3Array()
	for vertex: Array in p_sole:
		var place := Vector3.ZERO
		for k in 4:
			if vertex[2][k] > 0.0:
				place += (p_moments[vertex[1][k]] as Transform3D) * (vertex[0] as Vector3) * (vertex[2][k] as float)
		places.append(place)
	return places


func _follow(p_from: int, p_side: int, p_posed: Array, p_ankles: Array, p_height: float) -> void:
	var down := PackedByteArray()
	var land := -1
	for phase in PHASES:
		var low := INF
		for place: Vector3 in p_posed[p_from + phase][p_side]:
			low = minf(low, place.y)
		down.append(1 if low < p_height else 0)
	# The longest time down is the stance; a sole that brushes by on its way forward is not.
	var best := 0
	for start in PHASES:
		var length := 0
		while length < PHASES and down[(start + length) % PHASES] == 1:
			length += 1
		if length > best:
			best = length
			land = start
	if best == 0 or best == PHASES:
		best = PHASES / 2
		land = maxi(land, 0)
	var place: Vector2 = p_ankles[p_from + land][p_side]
	var off := Vector2.ZERO
	for step in PHASES:
		var row := p_from + (land + step) % PHASES
		var ankle: Vector2 = p_ankles[row][p_side]
		if step < best:
			_set_foot(row, p_side, place, 1.0, 0.0)
			off = place - ankle
			var here: PackedVector3Array = p_posed[row][p_side]
			var next: PackedVector3Array = p_posed[p_from + (land + step + 1) % PHASES][p_side]
			var low := INF
			for one in here:
				low = minf(low, one.y)
			var moved := Vector2.ZERO
			var count := 0
			for index in here.size():
				if here[index].y < low + 0.006:
					moved += Vector2(next[index].x - here[index].x, next[index].z - here[index].z)
					count += 1
			place += moved / count
		else:
			var share := (step - best + 0.0) / (PHASES - best)
			_set_foot(row, p_side, ankle + off * (1.0 - smoothstep(0.0, 1.0, share)), 0.0, maxf(share, 0.001))


func _bake(p_made: Dictionary, p_poses: Array) -> Array:
	var vertices: int = p_made.places.size()
	var rest := PackedFloat32Array()
	for index in vertices:
		var place: Vector3 = p_made.places[index]
		var normal: Vector3 = p_made.normals[index]
		rest.append_array([place.x, place.y, place.z, 1.0, normal.x, normal.y, normal.z, 0.0])
		for at in range(index * 4, index * 4 + 4):
			rest.append(p_made.bones[at])
		for at in range(index * 4, index * 4 + 4):
			rest.append(p_made.weights[at])
	var bones := PackedFloat32Array()
	for moments: Array in p_poses:
		for moment: Transform3D in moments:
			for column in 3:
				bones.append_array([moment.basis[column].x, moment.basis[column].y, moment.basis[column].z, 0.0])
			bones.append_array([moment.origin.x, moment.origin.y, moment.origin.z, 1.0])
	return [rest.to_byte_array(), bones.to_byte_array(), vertices, _skeleton.get_bone_count()]

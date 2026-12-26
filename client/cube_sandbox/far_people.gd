# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends MultiMeshInstance3D
## The people who are far away, all in one drawing: one coarse mesh made here from the same avatar the near ones wear,
## so that a person keeps their shape and colours when they come nearer, and walking. The mesh has its places in a
## texture, for standing and for PHASES moments of a stride, and the shader goes between them; what a person costs the
## main thread is twenty numbers in a buffer.
##
## Made by joining the vertices that share a cell of CELL_METRES at rest, which needs nothing the engine has only in
## its editor. Posed by turning thighs, shins and arms about the model's own axes; nothing here is tracked.

const Avatar := preload("avatar.gd")
const Looks := preload("person_looks.gd")
const PHASES := 16
const CELL_METRES := 0.035
const FLOATS := 20 # the engine's order: a transform, a colour, four of our own
const THIGH_SWING := deg_to_rad(24.0)
const KNEE_BEND := deg_to_rad(48.0)
const ARM_SWING := deg_to_rad(20.0)
const ARM_DOWN := deg_to_rad(72.0)
const ELBOW_BEND := deg_to_rad(14.0)
## Of a surface with holes, a triangle whose corners are all less solid than this is left out.
const SOLID_LEAST := 0.3
const SHADER := "
shader_type spatial;
render_mode cull_disabled, specular_disabled;
uniform sampler2D places : filter_nearest, repeat_disable;
varying float share;
varying vec3 colour;
void vertex() {
	// What light a vertex has of hair and of clothes is apart from the rest, for only those are dyed. The dyes are in the
	// instance's colour, and what does not go into it is in the fourth of its own numbers.
	int rest = int(INSTANCE_CUSTOM.w + 0.5);
	colour = CUSTOM0.rgb + CUSTOM1.rgb * COLOR.rgb + CUSTOM2.rgb * vec3(COLOR.a, vec2(float(rest >> 10), float(rest & 1023)) / STEPS);
	float at = fract(INSTANCE_CUSTOM.x) * float(PHASES);
	int phase = int(at);
	vec3 walking = mix(texelFetch(places, ivec2(VERTEX_ID, 1 + phase), 0).xyz,
			texelFetch(places, ivec2(VERTEX_ID, 1 + (phase + 1) % PHASES), 0).xyz, fract(at));
	VERTEX = mix(texelFetch(places, ivec2(VERTEX_ID, 0), 0).xyz, walking, INSTANCE_CUSTOM.y);
	share = INSTANCE_CUSTOM.z;
}
void fragment() {
	if (share <= fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715))))) {
		discard;
	}
	ALBEDO = colour;
	ROUGHNESS = 1.0;
}
"

## How high the head bone is, how far a stride goes at a walk, and how high the whole is, on the mesh.
var head_height := 0.0
var stride_metres := 1.0
var tall_metres := 0.0
var triangles := 0
var _buffer := PackedFloat32Array()
var _free: Array[int] = []
var _changed := false


func _init() -> void:
	name = "FarPeople"
	# People stand anywhere, and the engine would work the box out again from all of them.
	custom_aabb = AABB(Vector3.ONE * -1e5, Vector3.ONE * 2e5)


## Makes the mesh from p_model, a whole-headed model that is in the tree and has been posed by nothing. False when it
## has no humanoid legs and arms.
func make(p_model: Node3D) -> bool:
	var skeleton := p_model.find_child("GeneralSkeleton", true, false) as Skeleton3D
	if skeleton == null:
		return false
	for bone: String in ["Head", "Hips", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "LeftUpperArm",
			"RightUpperArm", "LeftLowerArm", "RightLowerArm"]:
		if skeleton.find_bone(bone) < 0:
			return false
	var cells := _joined(p_model, skeleton)
	if cells.indices.is_empty():
		return false
	var count: int = cells.places.size()
	var image := Image.create_empty(count, 1 + PHASES, false, Image.FORMAT_RGBAF)
	var standing := PackedVector3Array()
	for row in 1 + PHASES:
		var moments := _bones_at(skeleton, (row - 1) / float(PHASES) if row > 0 else -1.0)
		var posed := PackedVector3Array()
		var lowest := INF
		for index in count:
			var place := Vector3.ZERO
			for influence: Array in cells.influences[index]:
				place += (moments[influence[0]] as Transform3D) * (cells.places[index] as Vector3) * (influence[1] as float)
			posed.append(place)
			lowest = minf(lowest, place.y)
		for index in count:
			var place := posed[index] - Vector3.UP * lowest
			image.set_pixel(index, row, Color(place.x, place.y, place.z))
			tall_metres = maxf(tall_metres, place.y if row == 0 else 0.0)
			if row == 0:
				standing.append(place)
	for bone in skeleton.get_bone_count():
		skeleton.reset_bone_pose(bone)
	head_height = skeleton.get_bone_global_rest(skeleton.find_bone("Head")).origin.y
	var leg := skeleton.get_bone_global_rest(skeleton.find_bone("LeftUpperLeg")).origin.distance_to(
			skeleton.get_bone_global_rest(skeleton.find_bone("LeftFoot")).origin)
	stride_metres = 4.0 * leg * sin(THIGH_SWING)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = standing
	arrays[Mesh.ARRAY_NORMAL] = _normals(standing, cells.indices)
	arrays[Mesh.ARRAY_CUSTOM0] = cells.colours[Looks.Part.OTHER].to_byte_array().to_float32_array()
	arrays[Mesh.ARRAY_CUSTOM1] = cells.colours[Looks.Part.HAIR].to_byte_array().to_float32_array()
	arrays[Mesh.ARRAY_CUSTOM2] = cells.colours[Looks.Part.CLOTHES].to_byte_array().to_float32_array()
	arrays[Mesh.ARRAY_INDEX] = cells.indices
	triangles = cells.indices.size() / 3
	var mesh := ArrayMesh.new()
	var format := 0
	for shift: int in [Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT, Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT, Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT]:
		format |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << shift
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, format)
	var shader := Shader.new()
	shader.code = SHADER.replace("PHASES", str(PHASES)).replace("STEPS", str(Looks.STEPS))
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter(&"places", ImageTexture.create_from_image(image))
	mesh.surface_set_material(0, material)
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.mesh = mesh
	return true


## The model's meshes with near vertices made one: places at rest, colours by what is dyed as what, what bones each hangs from, triangles.
static func _joined(p_model: Node3D, p_skeleton: Skeleton3D) -> Dictionary:
	var cell_of := {}
	var places: Array[Vector3] = []
	var counts := PackedInt32Array()
	var colours: Array[PackedColorArray] = [PackedColorArray(), PackedColorArray(), PackedColorArray()]
	var influences: Array = []
	var indices := PackedInt32Array()
	for instance: MeshInstance3D in p_model.find_children("*", "MeshInstance3D", true, false):
		if instance.mesh == null or instance.skin == null:
			continue
		var bone_of := PackedInt32Array()
		var bind_of: Array[Transform3D] = []
		for bind in instance.skin.get_bind_count():
			var bone_name := instance.skin.get_bind_name(bind)
			bone_of.append(p_skeleton.find_bone(bone_name) if bone_name != &"" else instance.skin.get_bind_bone(bind))
			bind_of.append(instance.skin.get_bind_pose(bind))
		for surface in instance.mesh.get_surface_count():
			var arrays := instance.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			if arrays[Mesh.ARRAY_BONES] == null or arrays[Mesh.ARRAY_INDEX] == null:
				continue
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var held := bones.size() / vertices.size()
			var uvs: Variant = arrays[Mesh.ARRAY_TEX_UV]
			var material := instance.get_active_material(surface)
			var paint := _paint_of(material)
			var part := Looks.part_of(material.resource_name) if material is ShaderMaterial else Looks.Part.OTHER
			var picture: Image = paint[0]
			var cells := PackedInt32Array()
			var solid := PackedByteArray()
			for index in vertices.size():
				var by_bone: Array = []
				var place := Vector3.ZERO
				for at in range(index * held, (index + 1) * held):
					if weights[at] > 0.05 and bone_of[bones[at]] >= 0:
						by_bone.append([bone_of[bones[at]], weights[at]])
						place += p_skeleton.get_bone_global_rest(bone_of[bones[at]]) * bind_of[bones[at]] * vertices[index] * weights[at]
				var whole := 0.0
				for influence: Array in by_bone:
					whole += influence[1]
				if whole <= 0.0:
					cells.append(-1)
					solid.append(0)
					continue
				place /= whole
				var colour: Color = paint[1]
				if picture != null and uvs != null:
					var uv: Vector2 = (uvs as PackedVector2Array)[index]
					colour *= picture.get_pixel(posmod(int(uv.x * picture.get_width()), picture.get_width()),
							posmod(int(uv.y * picture.get_height()), picture.get_height()))
				solid.append(1 if colour.a >= SOLID_LEAST else 0)
				var key := Vector3i((place / CELL_METRES).floor())
				if not cell_of.has(key):
					cell_of[key] = places.size()
					places.append(Vector3.ZERO)
					for kind in colours.size():
						colours[kind].append(Color(0, 0, 0, 0))
					counts.append(0)
					for influence: Array in by_bone:
						influence[1] /= whole
					influences.append(by_bone)
				var cell: int = cell_of[key]
				cells.append(cell)
				places[cell] += place
				var linear := colour.srgb_to_linear()
				var dyed := Looks.dyed_share(part, linear)
				if dyed > 0.0:
					colours[part][cell] += linear * dyed
				colours[Looks.Part.OTHER][cell] += linear * (1.0 - dyed)
				counts[cell] += 1
			var corners: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			for at in range(0, corners.size(), 3):
				var one := cells[corners[at]]
				var two := cells[corners[at + 1]]
				var three := cells[corners[at + 2]]
				if one < 0 or two < 0 or three < 0 or one == two or two == three or one == three \
						or solid[corners[at]] + solid[corners[at + 1]] + solid[corners[at + 2]] == 0:
					continue
				indices.append_array([one, two, three])
	for cell in places.size():
		places[cell] /= counts[cell]
		for kind in colours.size():
			colours[kind][cell] /= counts[cell]
	return { places = places, colours = colours, influences = influences, indices = _once(indices) }


## Each triangle once: joining vertices lays many onto each other.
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


## [the picture a material paints with, or null, and the colour it is multiplied by].
static func _paint_of(p_material: Material) -> Array:
	var texture: Texture2D = null
	var colour := Color.WHITE
	if p_material is BaseMaterial3D:
		texture = p_material.albedo_texture
		colour = p_material.albedo_color
	elif p_material is ShaderMaterial:
		texture = p_material.get_shader_parameter(&"_MainTex")
		var said: Variant = p_material.get_shader_parameter(&"_Color")
		if said is Color:
			colour = said
		elif said is Vector4:
			colour = Color(said.x, said.y, said.z, said.w)
	var picture := texture.get_image() if texture != null else null
	if picture != null and picture.is_compressed():
		picture.decompress()
	return [picture, colour]


static func _normals(p_places: PackedVector3Array, p_indices: PackedInt32Array) -> PackedVector3Array:
	var normals := PackedVector3Array()
	normals.resize(p_places.size())
	for at in range(0, p_indices.size(), 3):
		var from := p_places[p_indices[at]]
		var across := (p_places[p_indices[at + 2]] - from).cross(p_places[p_indices[at + 1]] - from)
		for corner in 3:
			normals[p_indices[at + corner]] += across
	for index in normals.size():
		normals[index] = normals[index].normalized() if normals[index].length() > 0.0 else Vector3.UP
	return normals


## Every bone's motion from rest, in the skeleton's space, at p_phase of a stride, or standing when it is below 0.
static func _bones_at(p_skeleton: Skeleton3D, p_phase: float) -> Array:
	for bone in p_skeleton.get_bone_count():
		p_skeleton.reset_bone_pose(bone)
	for side in 2:
		var name_of_side: String = ["Left", "Right"][side]
		var away := 1.0 if side == 0 else -1.0
		var swing := sin((p_phase + 0.5 * side) * TAU) if p_phase >= 0.0 else 0.0
		# The knee is bent while the leg comes forward, most when it passes the other.
		var bend := maxf(cos((p_phase + 0.5 * side) * TAU), 0.0) if p_phase >= 0.0 else 0.0
		_turn(p_skeleton, name_of_side + "UpperLeg", Basis(Vector3.RIGHT, -THIGH_SWING * (swing + 0.35 * bend)))
		_turn(p_skeleton, name_of_side + "LowerLeg", Basis(Vector3.RIGHT, KNEE_BEND * bend))
		_turn(p_skeleton, name_of_side + "UpperArm", Basis(Vector3.RIGHT, ARM_SWING * swing) * Basis(Vector3.BACK, -ARM_DOWN * away))
		_turn(p_skeleton, name_of_side + "LowerArm", Basis(Vector3.RIGHT, -ELBOW_BEND))
	var motions := []
	for bone in p_skeleton.get_bone_count():
		motions.append(p_skeleton.get_bone_global_pose(bone) * p_skeleton.get_bone_global_rest(bone).affine_inverse())
	return motions


static func _turn(p_skeleton: Skeleton3D, p_bone: String, p_turn: Basis) -> void:
	var bone := p_skeleton.find_bone(p_bone)
	var parent := p_skeleton.get_bone_global_pose(p_skeleton.get_bone_parent(bone)).basis.orthonormalized()
	p_skeleton.set_bone_pose_rotation(bone,
			(parent.inverse() * p_turn * p_skeleton.get_bone_global_pose(bone).basis.orthonormalized()).get_rotation_quaternion())


## A place in the drawing for one more person, p_player.
func take_slot(p_player := 0) -> int:
	if _free.is_empty():
		var had := _buffer.size() / FLOATS
		_buffer.resize(maxi(had * 2, 16) * FLOATS)
		for slot in range(_buffer.size() / FLOATS - 1, had - 1, -1):
			_free.append(slot)
		multimesh.instance_count = _buffer.size() / FLOATS
	var taken: int = _free.pop_back()
	dye(taken, Looks.dyes_of(p_player))
	return taken


## p_dyes as dyes_of() has them.
func dye(p_slot: int, p_dyes: PackedInt32Array) -> void:
	var hair := Looks.unpacked(p_dyes[0])
	var at := p_slot * FLOATS + 12
	_buffer[at] = hair.x
	_buffer[at + 1] = hair.y
	_buffer[at + 2] = hair.z
	_buffer[at + 3] = Looks.unpacked(p_dyes[1]).x
	_buffer[at + 7] = (p_dyes[1] >> 10 & 1023) << 10 | p_dyes[1] >> 20 & 1023
	_changed = true


func give_back(p_slot: int) -> void:
	for index in FLOATS:
		_buffer[p_slot * FLOATS + index] = 0.0
	_free.append(p_slot)
	_changed = true


## Puts the person of p_slot at p_root, turned p_turn about +Y (0 faces -Z) and p_scale as large as the mesh, p_phase
## of the way through a stride, walking by p_walk from 0 to 1, and p_share there.
func put(p_slot: int, p_root: Vector3, p_turn: float, p_scale: float, p_phase: float, p_walk: float, p_share: float) -> void:
	var at := p_slot * FLOATS
	var along := -cos(p_turn) * p_scale
	var across := -sin(p_turn) * p_scale
	_buffer[at] = along
	_buffer[at + 2] = across
	_buffer[at + 3] = p_root.x
	_buffer[at + 5] = p_scale
	_buffer[at + 7] = p_root.y
	_buffer[at + 8] = -across
	_buffer[at + 10] = along
	_buffer[at + 11] = p_root.z
	_buffer[at + 16] = p_phase
	_buffer[at + 17] = p_walk
	_buffer[at + 18] = p_share
	_changed = true


func show_all() -> void:
	if _changed:
		_changed = false
		multimesh.buffer = _buffer

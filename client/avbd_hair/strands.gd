# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends MultiMeshInstance3D
## Draws a hairstyle of the editor as strands: one draw of one instance a strand, in the order the editor made them.
## The file's lengths are metres in the space of the head at rest; put this node where that space is.

const SHADER := preload("strands.gdshader")
const KNOTS := 24
const PER_ROW := 40
## The strands come in the order they are to be blended in. The engine's order-independent transparency blends them
## another way, which makes them grey, so it is off as long as any strand hair is in the tree.
const TRANSPARENCY_SETTING := "rendering/oit/enabled"

var guides := 0
## Each guide's knots at rest, x y z.
var guide_rest: PackedFloat32Array
## What `move` was last given.
var moved: PackedByteArray
var _motion_image: Image
var _motion: ImageTexture
static var _worn := 0
## What the setting goes back to when the last strand hair leaves.
static var _wanted := false


func _enter_tree() -> void:
	if _worn == 0:
		_wanted = false
	_worn += 1
	_keep_order()


func _exit_tree() -> void:
	_worn -= 1
	if _worn == 0 and _wanted:
		ProjectSettings.set_setting(TRANSPARENCY_SETTING, true)


## An avatar that is loaded later turns the setting on.
func _process(_delta: float) -> void:
	_keep_order()


func _keep_order() -> void:
	if ProjectSettings.get_setting(TRANSPARENCY_SETTING, false):
		_wanted = true
		ProjectSettings.set_setting(TRANSPARENCY_SETTING, false)


## p_file: an array_file.gd. Its arrays: `fibers` (x y z a knot), `ids` (the guide of each strand), `shade`, `guides`,
## `skin` and, where a body is near, `field`.
func setup(p_file: RefCounted) -> void:
	var settings: Dictionary = p_file.settings
	var places: PackedFloat32Array = p_file.floats("fibers")
	var count := places.size() / (3 * KNOTS)
	var rows := ceili(float(count) / PER_ROW)
	var centers := PackedFloat32Array()
	centers.resize(rows * PER_ROW * KNOTS * 4)
	for knot in count * KNOTS:
		for axis in 3:
			centers[4 * knot + axis] = places[3 * knot + axis]
		centers[4 * knot + 3] = 1.0
	var ids: PackedByteArray = p_file.bytes("ids")
	var shade: PackedFloat32Array = p_file.floats("shade")
	var fiber_rows := ceili(count / 1024.0)
	var fibers := PackedFloat32Array()
	fibers.resize(fiber_rows * 1024 * 4)
	for strand in count:
		fibers[4 * strand] = ids.decode_u16(2 * strand)
		fibers[4 * strand + 1] = shade[strand]
		fibers[4 * strand + 3] = 1.0
	guide_rest = p_file.floats("guides")
	guides = guide_rest.size() / (3 * KNOTS)
	_motion_image = Image.create_empty(KNOTS, guides, false, Image.FORMAT_RGBAF)
	_motion = ImageTexture.create_from_image(_motion_image)

	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("centers", _texture(PER_ROW * KNOTS, rows, Image.FORMAT_RGBAF, centers.to_byte_array()))
	material.set_shader_parameter("fibers", _texture(1024, fiber_rows, Image.FORMAT_RGBAF, fibers.to_byte_array()))
	material.set_shader_parameter("motion", _motion)
	material.set_shader_parameter("per_row", PER_ROW)
	material.set_shader_parameter("skin_radius", _texture(int(settings.skin_size[0]), int(settings.skin_size[1]), Image.FORMAT_R8, p_file.bytes("skin")))
	if p_file.has("field"):
		var size: Array = settings.field_size
		var plane := int(size[0]) * int(size[1])
		var field: PackedByteArray = p_file.bytes("field")
		var layers: Array[Image] = []
		for layer in int(size[2]):
			layers.append(Image.create_from_data(int(size[0]), int(size[1]), false, Image.FORMAT_R8, field.slice(layer * plane, (layer + 1) * plane)))
		var volume := ImageTexture3D.new()
		volume.create(Image.FORMAT_R8, int(size[0]), int(size[1]), int(size[2]), false, layers)
		material.set_shader_parameter("body_field", volume)
		material.set_shader_parameter("has_field", true)
		material.set_shader_parameter("field_origin", _vector(settings.field_origin))
		material.set_shader_parameter("field_size", _vector(size))
		material.set_shader_parameter("field_cell", settings.field_cell)
	for colour: String in ["tint", "accent", "sun", "skull"]:
		material.set_shader_parameter(colour, _vector(settings[colour]))
	material.set_shader_parameter("finish", Vector4(settings.finish[0], settings.finish[1], settings.finish[2], settings.finish[3]))
	material.set_shader_parameter("power", settings.power)
	material_override = material

	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = _ribbon()
	multimesh.instance_count = count
	for strand in count:
		multimesh.set_instance_transform(strand, Transform3D.IDENTITY)
	var whole := AABB(Vector3(guide_rest[0], guide_rest[1], guide_rest[2]), Vector3.ZERO)
	for knot in guides * KNOTS:
		whole = whole.expand(Vector3(guide_rest[3 * knot], guide_rest[3 * knot + 1], guide_rest[3 * knot + 2]))
	# Hair can swing as far as it is long.
	custom_aabb = whole.grow(whole.get_longest_axis_size())
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## p_moved: for each guide's knot how far it is from its rest, x y z and an unused fourth.
func move(p_moved: PackedByteArray) -> void:
	moved = p_moved
	_motion_image.set_data(KNOTS, guides, false, Image.FORMAT_RGBAF, p_moved)
	_motion.update(_motion_image)
	(material_override as ShaderMaterial).set_shader_parameter("moving", true)


## Two vertices a knot; the shader places them.
func _ribbon() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var points := PackedVector3Array()
	points.resize(2 * KNOTS)
	var indices := PackedInt32Array()
	for knot in KNOTS - 1:
		var a := 2 * knot
		indices.append_array([a, a + 1, a + 2, a + 1, a + 3, a + 2])
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _texture(p_width: int, p_height: int, p_format: Image.Format, p_data: PackedByteArray) -> ImageTexture:
	return ImageTexture.create_from_image(Image.create_from_data(p_width, p_height, false, p_format, p_data))


func _vector(p_values: Array) -> Vector3:
	return Vector3(p_values[0], p_values[1], p_values[2])

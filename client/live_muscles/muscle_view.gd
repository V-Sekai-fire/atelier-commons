# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends MeshInstance3D
## A diagram of the 700 muscles beside the body: a spindle each, as thick as the muscle is strong, on one ramp of colour
## from calm to active, with the ramp's legend and a line of text over it. One mesh, made once; the muscles' points are a
## small picture that the shader reads, two of them, the tick before and the last, so that a frame between two ticks
## sends nothing but a share.

const POINTS := 8
const SIDES := 6
## Square metres of muscle for a newton, as physiology books have it: 35 newtons a square centimetre.
const AREA_FOR_FORCE := 1.0 / 350000.0
const THINNEST := 0.004
const THICKEST := 0.024
const CALM_SECONDS := 0.5
const LEGEND := Vector2(1.0, 0.06)
const LEGEND_MARKS: PackedFloat32Array = [0.0, 0.05, 0.25, 1.0]

## From the point the person stands over, z ahead of them and x to their left.
var beside := Vector3(-0.5, 0.0, 1.6)
var text := "":
	set(p_text):
		if text != p_text:
			text = p_text
			_words.text = p_text
var _native: RefCounted
var _material := ShaderMaterial.new()
var _pictures: Array[ImageTexture] = []
var _last := 0
var _image: Image
var _words := Label3D.new()
var _work := 0.0
var _faced := 0.0


## p_size: the wearer's height as a share of the skeleton's, for the thickness.
func prepare(p_native: RefCounted, p_size: float) -> void:
	_native = p_native
	var forces: PackedStringArray = (p_native.muscles() as String).split("\n", false)
	var vertices := PackedVector3Array()
	var places := PackedVector2Array()
	var rings := PackedVector2Array()
	var indices := PackedInt32Array()
	for muscle in forces.size():
		var thick := clampf(sqrt(float(forces[muscle].get_slice(" ", 1)) * AREA_FOR_FORCE / PI), THINNEST, THICKEST)
		for point in POINTS:
			for side in SIDES:
				var angle := TAU * side / SIDES
				var at := vertices.size()
				vertices.append(Vector3.ZERO)
				places.append(Vector2(point, muscle))
				rings.append(Vector2(cos(angle), sin(angle)) * thick)
				if point < POINTS - 1:
					var next := at - side + (side + 1) % SIDES
					indices.append_array([at, next, at + SIDES, next, next + SIDES, at + SIDES])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = places
	arrays[Mesh.ARRAY_TEX_UV2] = rings
	arrays[Mesh.ARRAY_INDEX] = indices
	var spindles := ArrayMesh.new()
	spindles.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh = spindles
	custom_aabb = AABB(Vector3(-1.2, -0.3, -1.2), Vector3(2.4, 2.6, 2.4))
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_material.shader = load("res://live_muscles/muscle_view.gdshader")
	_material.set_shader_parameter("size", p_size)
	material_override = _material
	_image = Image.create(POINTS, forces.size(), false, Image.FORMAT_RGBAF)
	for index in 2:
		_pictures.append(ImageTexture.create_from_image(_image))
	_add_legend()
	visible = false


func _add_legend() -> void:
	var quad := QuadMesh.new()
	quad.size = LEGEND
	var ramp := ShaderMaterial.new()
	ramp.shader = load("res://live_muscles/muscle_legend.gdshader")
	var legend := MeshInstance3D.new()
	legend.mesh = quad
	legend.material_override = ramp
	legend.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	legend.position = Vector3(0.0, 1.95, 0.0)
	add_child(legend)
	# The shader turns the legend to the eye; its marks are moved in their own plane to go with it.
	for mark in LEGEND_MARKS:
		var number := _label("calm" if mark == 0.0 else ("all of it" if mark == 1.0 else "%d%%" % roundi(mark * 100.0)), 30)
		number.position = legend.position
		number.offset = Vector2((sqrt(mark) - 0.5) * LEGEND.x, -0.065) / number.pixel_size
	_words = _label(text, 34)
	_words.position = legend.position
	_words.offset = Vector2(0.0, 0.09) / _words.pixel_size


func _label(p_text: String, p_font_size: int) -> Label3D:
	var label := Label3D.new()
	label.text = p_text
	label.font_size = p_font_size
	label.pixel_size = 0.0022
	label.outline_size = 10
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(label)
	return label


## p_moves: the muscles are those of the pose shown. If not, the last ones stay as they are and grow calm.
func draw_new(p_origin: Vector3, p_facing: float, p_clock: float, p_delta: float, p_moves: bool) -> void:
	var points: PackedFloat32Array = _native.points() if p_moves else PackedFloat32Array()
	if not points.is_empty():
		_image.set_data(POINTS, _image.get_height(), false, Image.FORMAT_RGBAF, points.to_byte_array())
		_last = 1 - _last
		_pictures[_last].update(_image)
		if not visible:
			_pictures[1 - _last].update(_image)
			visible = true
		_material.set_shader_parameter("before", _pictures[1 - _last])
		_material.set_shader_parameter("last", _pictures[_last])
	_work = move_toward(_work, float(p_moves), p_delta / CALM_SECONDS)
	_material.set_shader_parameter("work", smoothstep(0.0, 1.0, _work))
	if p_moves:
		_material.set_shader_parameter("share", _native.share(p_clock))
	# The points are in the world's turn. Muscles at rest are of a while ago, and turn on with the person.
	if p_moves:
		_faced = p_facing
	global_transform = Transform3D(Basis(Vector3.UP, p_facing - _faced), p_origin + Basis(Vector3.UP, p_facing) * beside)

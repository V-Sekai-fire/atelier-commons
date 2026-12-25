# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends MeshInstance3D
## A diagram of the 700 muscles beside the body: a soft tube each, one colour for the legs, one for the trunk and one
## for the arms, bright where a muscle works. One mesh, made once; the muscles' points are a small picture that the
## shader reads, two of them, the tick before and the last, so that a frame between two ticks sends nothing but a share.

const POINTS := 8
const SIDES := 5
const COLOURS: Array[Color] = [Color("#46b3a8"), Color("#e3a64f"), Color("#9a8ae0")]

## From the point the person stands over, along the world's axes turned to the body.
var beside := Vector3(1.0, 0.0, 0.0)
var _native: RefCounted
var _material := ShaderMaterial.new()
var _pictures: Array[ImageTexture] = []
var _last := 0
var _image: Image


func prepare(p_native: RefCounted) -> void:
	_native = p_native
	var lines: PackedStringArray = (p_native.names() as String).split("\n", false)
	var vertices := PackedVector3Array()
	var places := PackedVector2Array()
	var rings := PackedVector2Array()
	var colours := PackedColorArray()
	var indices := PackedInt32Array()
	for muscle in lines.size():
		var colour := COLOURS[int(lines[muscle].get_slice(" ", 1))]
		for point in POINTS:
			for side in SIDES:
				var angle := TAU * side / SIDES
				var at := vertices.size()
				vertices.append(Vector3.ZERO)
				places.append(Vector2(point, muscle))
				rings.append(Vector2(cos(angle), sin(angle)))
				colours.append(colour)
				if point < POINTS - 1:
					var next := at - side + (side + 1) % SIDES
					indices.append_array([at, next, at + SIDES, next, next + SIDES, at + SIDES])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = places
	arrays[Mesh.ARRAY_TEX_UV2] = rings
	arrays[Mesh.ARRAY_COLOR] = colours
	arrays[Mesh.ARRAY_INDEX] = indices
	var tubes := ArrayMesh.new()
	tubes.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh = tubes
	custom_aabb = AABB(Vector3(-1.2, -0.3, -1.2), Vector3(2.4, 2.6, 2.4))
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_material.shader = load("res://live_muscles/muscle_view.gdshader")
	material_override = _material
	_image = Image.create(POINTS, lines.size(), false, Image.FORMAT_RGBAF)
	for index in 2:
		_pictures.append(ImageTexture.create_from_image(_image))
	visible = false


func draw_new(p_origin: Vector3, p_size: float, p_clock: float) -> void:
	var points: PackedFloat32Array = _native.points()
	if not points.is_empty():
		_image.set_data(POINTS, _image.get_height(), false, Image.FORMAT_RGBAF, points.to_byte_array())
		_last = 1 - _last
		_pictures[_last].update(_image)
		if not visible:
			_pictures[1 - _last].update(_image)
			visible = true
		_material.set_shader_parameter("before", _pictures[1 - _last])
		_material.set_shader_parameter("last", _pictures[_last])
	_material.set_shader_parameter("share", _native.share(p_clock))
	transform = Transform3D(Basis.from_scale(Vector3.ONE * p_size), p_origin + beside)

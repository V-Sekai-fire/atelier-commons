# SPDX-License-Identifier: MIT
## The 3D preview of the intern string category.
##
## Reads the intern fields from the companion and draws one cube per field:
## a numeric's size is its value against its bounds, a category's colour is
## its option's place, a freeform string's cube is solid when set and flat
## when empty. The TUI edits the same store over REST; the preview follows.
extends Node3D

const CompanionClient := preload("res://cube_sandbox/companion_client.gd")

var _client: CompanionClient
var _cubes: Array[MeshInstance3D] = []
var _poll := 0.0
var _picked: MeshInstance3D


static func normalized(p_field: Dictionary) -> float:
	var kind := str(p_field.get("kind", ""))
	if kind == "numeric":
		var span := float(p_field.get("max", 1)) - float(p_field.get("min", 0))
		if span <= 0.0:
			return 0.0
		return clampf((float(p_field.get("value", 0)) - float(p_field.get("min", 0))) / span, 0.0, 1.0)
	if kind == "category":
		var options: Array = p_field.get("options", [])
		if options.is_empty():
			return 0.0
		for i in options.size():
			if str(options[i][0]) == str(p_field.get("value", "")):
				return float(i) / float(maxi(options.size() - 1, 1))
		return 0.0
	if kind == "freeform":
		return 1.0 if str(p_field.get("value", "")) != "" else 0.0
	return 0.0


static func cube_color(p_field: Dictionary) -> Color:
	match str(p_field.get("kind", "")):
		"numeric":
			return Color(0.2, 0.85, 1.0)
		"category":
			return Color(0.35, 1.0, 0.45)
		"freeform":
			return Color(1.0, 0.45, 0.9)
	return Color(0.8, 0.8, 0.8)


static func preview_title(p_field: Dictionary) -> String:
	return "%s %s = %s" % [str(p_field.get("kind", "")), str(p_field.get("label", "")),
		str(p_field.get("value", ""))]


## The picked image as a plane, largest side 2 metres, aspect kept.
static func picked_plane_size(p_pixels: Vector2i) -> Vector2:
	if p_pixels.x <= 0 or p_pixels.y <= 0:
		return Vector2(2.0, 2.0)
	var scale := 2.0 / maxf(float(p_pixels.x), float(p_pixels.y))
	return Vector2(float(p_pixels.x) * scale, float(p_pixels.y) * scale)


static func picked_image_kind(p_content_type: String) -> int:
	match p_content_type:
		"image/png":
			return 1
		"image/jpeg":
			return 2
		"image/webp":
			return 3
	return 1


func _ready() -> void:
	_client = CompanionClient.new()
	add_child(_client)
	_client.completed.connect(_on_completed)
	_client.pair()


func _process(p_delta: float) -> void:
	_poll += p_delta
	if _poll >= 2.0:
		_poll = 0.0
		_client.intern_fields()
		_client.picked_image()


func _show_picked(p_body: PackedByteArray, p_headers: PackedStringArray) -> void:
	var kind := 1
	for header in p_headers:
		if header.begins_with("Content-Type:"):
			kind = picked_image_kind(header.trim_prefix("Content-Type:").strip_edges())
	var image := Image.new()
	var loaded := false
	match kind:
		1:
			loaded = image.load_png_from_buffer(p_body) == OK
		2:
			loaded = image.load_jpeg_from_buffer(p_body) == OK
		3:
			loaded = image.load_webp_from_buffer(p_body) == OK
	if not loaded:
		return
	if _picked != null:
		_picked.queue_free()
	var plane := MeshInstance3D.new()
	var quad := QuadMesh.new()
	var size := picked_plane_size(Vector2i(image.get_width(), image.get_height()))
	quad.size = size
	plane.mesh = quad
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(image)
	plane.material_override = material
	plane.position = Vector3(0.0, 3.0, -0.5)
	add_child(plane)
	_picked = plane


func _on_completed(p_path: String, p_code: int, p_body: PackedByteArray, p_headers: PackedStringArray) -> void:
	if p_path == "/api/vis/picked-image":
		if p_code == 200:
			_show_picked(p_body, p_headers)
		return
	if p_path != "/api/intern" or p_code != 200:
		return
	var reply: Dictionary = JSON.parse_string(p_body.get_string_from_utf8()) as Dictionary
	for cube in _cubes:
		cube.queue_free()
	_cubes.clear()
	var fields: Array = reply.get("fields", [])
	for i in fields.size():
		var field: Dictionary = fields[i]
		var cube := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3.ONE
		cube.mesh = box
		var material := StandardMaterial3D.new()
		material.albedo_color = cube_color(field)
		cube.material_override = material
		var t := normalized(field)
		cube.scale = Vector3(0.5 + t, 0.5 + t, 0.5 + t)
		cube.position = Vector3(float(i % 8) - 3.5, float(i / 8) * 1.2, 0.0)
		add_child(cube)
		_cubes.append(cube)

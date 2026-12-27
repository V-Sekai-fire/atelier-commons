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
var _schedule_group: Node3D
var _schedule_markers: Array[Dictionary] = []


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


## The editor's tab order (frame.js), left to right. Intern fields belong
## to a tab by their label, as in editor/src/app/custom-intern.js.
const TABS: Array[String] = ["Body", "Face", "Eyes", "Hair", "Hands", "Feet", "Style", "Clothing", "Pose", "Dynamics", "Animation"]


static func tab_of(p_label: String) -> String:
	if p_label.begins_with("body:"):
		return "Body"
	if p_label.begins_with("face:"):
		return "Face"
	if p_label.begins_with("refinement:"):
		return "Pose"
	return "Body"
static func schedule_value(p_start: float, p_end: float, p_curve: int, p_t: float) -> float:
	if p_curve == 0:
		return p_start
	if p_curve == 3 and p_start > 0.0 and p_end > 0.0:
		return p_start * pow(p_end / p_start, p_t)
	return p_start + (p_end - p_start) * (t*t if p_curve == 2 else p_t)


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
	_schedule_group = Node3D.new()
	_schedule_group.position = Vector3(0.0, 4.0, 0.0)
	add_child(_schedule_group)
	_client.completed.connect(_on_completed)
	_client.pair()


## Draws one curve per schedule key from the intern fields, with a marker
## that sweeps the intermediate values. The cubes mirror the generated UI;
## the curves are what the solver computes between the numerics.
func _draw_schedules(p_fields: Array) -> void:
	for child in _schedule_group.get_children():
		child.queue_free()
	_schedule_markers.clear()
	_draw_schedule_group(p_fields, "body:", 0)
	_draw_schedule_group(p_fields, "face:", 1)


func _draw_schedule_group(p_fields: Array, p_prefix: String, p_zone: int) -> void:
	var keys: Array[String] = ["icp", "icpTol", "normalCompat", "keypoint", "modelRegularization", "patchSmoothness"] if p_prefix == "face:" else ["icp", "icpTol", "normalCompat", "keypoint", "regGlobal", "regLocal", "regProportions", "regPose"]
	for key in keys:
		var start := 0.0
		var end := 0.0
		var curve := 0
		var found := false
		for field in p_fields:
			if field.get("label", "") == p_prefix + key:
				start = float(field.get("value", 0))
				found = true
			elif field.get("label", "") == p_prefix + key + "End":
				end = float(field.get("value", 0))
			elif field.get("label", "") == key + "Curve":
				curve = int(field.get("value", 0))
		if not found:
			continue
		var max_value := maxf(maxf(absf(start), absf(end)), 1.0)
		var points := PackedVector3Array()
		for i in range(33):
			var t := float(i) / 32.0
			points.append(Vector3((float(i) - 16.0) * 0.15, schedule_value(start, end, curve, t) / max_value * 1.5, 0.3 * sin(t * PI)))
		var mesh := ArrayMesh.new()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = points
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINE_STRIP, arrays)
		var line := MeshInstance3D.new()
		line.mesh = mesh
		line.position = Vector3(float(p_zone) * 3.0 - 15.0, 4.0, 0.0)
		_schedule_group.add_child(line)
		var marker := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 0.09
		sphere.height = 0.18
		marker.mesh = sphere
		marker.position = Vector3(float(p_zone) * 3.0 - 15.0 - 2.4, 4.0, 0.0)
		_schedule_group.add_child(marker)
		_schedule_markers.append({"marker": marker, "start": start, "end": end, "curve": curve, "max": max_value, "zoneX": float(p_zone) * 3.0 - 15.0})


func _process(p_delta: float) -> void:
	_poll += p_delta
	if _poll >= 2.0:
		_poll = 0.0
		_client.intern_fields()
		_client.picked_image()
	var t := fmod(Time.get_ticks_msec() / 3000.0, 1.0)
	for entry in _schedule_markers:
		var marker: MeshInstance3D = entry["marker"]
		marker.position = Vector3(entry["zoneX"] + (t * 32.0 - 16.0) * 0.15,
			4.0 + schedule_value(entry["start"], entry["end"], entry["curve"], t) / entry["max"] * 1.5,
			0.3 * sin(t * PI))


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
	_draw_schedules(reply.get("fields", []))
	for cube in _cubes:
		cube.queue_free()
	_cubes.clear()
	var fields: Array = reply.get("fields", [])
	var counts := {}
	for field_v in fields:
		var field: Dictionary = field_v
		var zone := TABS.find(tab_of(str(field.get("label", ""))))
		var slot := int(counts.get(tab_of(str(field.get("label", ""))), 0)) + 1
		counts[tab_of(str(field.get("label", "")))] = slot
		var cube := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3.ONE
		cube.mesh = box
		var material := StandardMaterial3D.new()
		material.albedo_color = cube_color(field)
		cube.material_override = material
		var t := normalized(field)
		cube.scale = Vector3(0.5 + t, 0.5 + t, 0.5 + t)
		cube.position = Vector3(float(zone) * 3.0 - 15.0, float(slot - 1) * 0.9, 0.0)
		add_child(cube)
		_cubes.append(cube)

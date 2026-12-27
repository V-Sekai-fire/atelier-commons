# SPDX-License-Identifier: MIT
## The intern preview's pure mapping: a field's value to a cube's size and
## colour, with no engine, no network.
##   godot --headless --path . --script res://tests/cube_sandbox/intern_preview_test.gd
extends SceneTree

const InternPreview := preload("res://cube_sandbox/intern_preview.gd")

var _problems := PackedStringArray()


func _expect(p_holds: bool, p_problem: String) -> void:
	if not p_holds:
		_problems.append(p_problem)


func _initialize() -> void:
	var numeric := {"kind": "numeric", "label": "body:iterations", "value": 50, "min": 0, "max": 100}
	_expect(is_equal_approx(InternPreview.normalized(numeric), 0.5), "a numeric at half its bounds does not draw at half size")
	numeric["value"] = 150
	_expect(is_equal_approx(InternPreview.normalized(numeric), 1.0), "an over-range numeric does not clamp to full size")
	var category := {"kind": "category", "label": "icpCurve", "value": "2", "options": [["0", "Fixed"], ["1", "Linear"], ["2", "Quadratic"], ["3", "Log"]]}
	_expect(is_equal_approx(InternPreview.normalized(category), 2.0 / 3.0), "a category does not draw by its option's place")
	category["value"] = "9"
	_expect(is_equal_approx(InternPreview.normalized(category), 0.0), "an unknown category does not draw at zero")
	var freeform := {"kind": "freeform", "label": "note", "value": "keep this fit"}
	_expect(is_equal_approx(InternPreview.normalized(freeform), 1.0), "a set freeform string does not draw solid")
	freeform["value"] = ""
	_expect(is_equal_approx(InternPreview.normalized(freeform), 0.0), "an empty freeform string does not draw flat")
	_expect(InternPreview.cube_color(numeric) != InternPreview.cube_color(category), "kinds do not draw in distinct colours")
	_expect(InternPreview.preview_title(numeric).begins_with("numeric body:iterations"), "a preview title does not name the field")
	_expect(is_equal_approx(InternPreview.picked_plane_size(Vector2i(400, 200)).x, 2.0), "a picked image does not draw at its largest side")
	_expect(is_equal_approx(InternPreview.picked_plane_size(Vector2i(400, 200)).y, 1.0), "a picked image does not keep its aspect")
	_expect(InternPreview.picked_image_kind("image/jpeg") != InternPreview.picked_image_kind("image/png"), "picked image kinds do not differ")
	_expect(is_equal_approx(InternPreview.schedule_value(10.0, 20.0, 0, 0.5), 10.0), "a fixed schedule does not stay at its start")
	_expect(is_equal_approx(InternPreview.schedule_value(10.0, 20.0, 1, 0.5), 15.0), "a linear schedule does not interpolate")
	_expect(is_equal_approx(InternPreview.schedule_value(10.0, 20.0, 2, 0.5), 12.5), "a quadratic schedule does not ease in")
	_expect(absf(InternPreview.schedule_value(10.0, 20.0, 3, 0.5) - sqrt(200.0)) < 0.001, "a log schedule does not grow exponentially")
func _process(_delta: float) -> bool:
	for problem in _problems:
		printerr("FAIL " + problem)
	if _problems.is_empty():
		print("INTERN_PREVIEW_PASS")
	else:
		print("INTERN_PREVIEW_FAIL %d problems" % _problems.size())
	return true

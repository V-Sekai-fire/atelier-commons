# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The desktop pose source, driven as a person drives it: key and mouse events through the engine's input, with no
## window and no server. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/desktop_source_test.gd
## W walks the head forward, a right-button drag turns it, Q raises the left hand, B is the joint-display step.
## Controls: a mouse move with no button held must not turn the head, and E must not raise the left hand.

const Desktop := preload("res://cube_sandbox/pose_source_desktop.gd")
const FRAME_SECONDS := 1.0 / 60.0

var _source: Node3D
var _frames := 0
var _problems := PackedStringArray()
var _actions: Array = []
var _checks := 0


func _expect(p_condition: bool, p_what: String) -> void:
	_checks += 1
	if not p_condition:
		_problems.append(p_what)


func _key(p_key: Key, p_pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = p_key
	event.physical_keycode = p_key
	event.pressed = p_pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _drag(p_pixels: Vector2, p_right_button: bool) -> void:
	var event := InputEventMouseMotion.new()
	event.relative = p_pixels
	event.button_mask = MOUSE_BUTTON_MASK_RIGHT if p_right_button else 0
	_source._unhandled_input(event)


## Advances the source by p_seconds of frames.
func _run(p_seconds: float) -> void:
	for frame in int(round(p_seconds / FRAME_SECONDS)):
		_source.sample(FRAME_SECONDS, frame)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 1:
		_source = Desktop.new()
		root.add_child(_source)
		_source.begin()
		_source.action_changed.connect(func(p_action: StringName, p_pressed: bool) -> void: _actions.append([p_action, p_pressed]))
		return false
	if _frames < 3:
		return false
	_run(0.1)
	var head: Vector3 = _source.parts[0].pose.origin
	var left: Vector3 = _source.parts[1].pose.origin
	_expect(_source.parts[0].valid and _source.parts[1].valid and _source.parts[2].valid, "a part is not tracked")
	_expect(is_equal_approx(head.y, Desktop.HEAD_HEIGHT), "the head is not at standing height")
	# W for a second: the head goes forward, -Z, at the walking speed.
	_key(KEY_W, true)
	_run(1.0)
	_key(KEY_W, false)
	var walked: Vector3 = _source.parts[0].pose.origin - head
	_expect(absf(walked.z + Desktop.WALK_METRES_PER_SECOND) < 0.05 and absf(walked.x) < 1e-6, "W walked %s, not 1.5 m forward" % walked)
	# The control: a mouse move with no button does not turn the head.
	var facing: Vector3 = -_source.parts[0].pose.basis.z
	_drag(Vector2(100.0, 0.0), false)
	_run(0.1)
	_expect((-_source.parts[0].pose.basis.z).is_equal_approx(facing), "a mouse move with no button turned the head")
	# A right-button drag of 100 pixels to the right turns the head right by 100 pixels' worth.
	_drag(Vector2(100.0, 0.0), true)
	_run(0.1)
	var turned := facing.signed_angle_to(-_source.parts[0].pose.basis.z, Vector3.UP)
	_expect(absf(turned + 100.0 * Desktop.LOOK_RADIANS_PER_PIXEL) < 1e-4, "the drag turned the head %.3f radians" % turned)
	# Q raises the left hand, and only the left; E (the control) does not raise it.
	var left_before: float = _source.parts[1].pose.origin.y
	var right_before: float = _source.parts[2].pose.origin.y
	_key(KEY_E, true)
	_run(0.1)
	_expect(is_equal_approx(_source.parts[1].pose.origin.y, left_before), "E raised the left hand")
	_key(KEY_E, false)
	_key(KEY_Q, true)
	_run(0.1)
	_expect(absf(_source.parts[1].pose.origin.y - left_before - Desktop.RAISED_METRES) < 1e-6, "Q did not raise the left hand")
	_expect(is_equal_approx(_source.parts[2].pose.origin.y, right_before), "Q raised the right hand")
	_key(KEY_Q, false)
	# B is the joint-display step: down once, up once.
	_actions.clear()
	_key(KEY_B, true)
	_run(0.2)
	_key(KEY_B, false)
	_run(0.1)
	_expect(_actions == [[&"joint_step", true], [&"joint_step", false]], "B gave the actions %s" % [_actions])
	_expect(left.distance_to(_source.parts[1].pose.origin) > 1.0, "the hands did not come along with the head")
	if _problems.is_empty():
		print("DESKTOP_SOURCE_PASS %d checks" % _checks)
	else:
		print("DESKTOP_SOURCE_FAIL %s" % "; ".join(_problems))
	quit(0 if _problems.is_empty() else 1)
	return true

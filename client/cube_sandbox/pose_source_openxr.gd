# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends "pose_source.gd"
## A person in a headset. The only script of the client that touches OpenXR: nothing else finds, asks or starts
## the interface, so a run on any other source cannot start a runtime or raise its alert. The engine must have
## been run with --xr-mode on.

const XrRig := preload("xr_rig.gd")
## The controller buttons behind the client's actions, as the engine's default action map names them.
const BUTTONS := {
	&"by_button": [LEFT_HAND, ACTION_JOINT_STEP], &"grip_click": [-1, ACTION_GRAB], &"ax_button": [RIGHT_HAND, ACTION_LIKE],
}

var rig: XROrigin3D


func begin() -> bool:
	name = "Person"
	rig = XrRig.new()
	add_child(rig)
	if not rig.start_openxr():
		return false
	for hand in 2:
		rig.hands[hand].button_pressed.connect(_on_button.bind(hand + 1, true))
		rig.hands[hand].button_released.connect(_on_button.bind(hand + 1, false))
	return true


func _on_button(p_name: String, p_part: int, p_pressed: bool) -> void:
	var bound: Array = BUTTONS.get(StringName(p_name), [])
	if not bound.is_empty() and (bound[0] < 0 or bound[0] == p_part):
		_set_action(bound[1], p_pressed)


func eye_camera() -> Camera3D:
	return rig.head if rig != null else null


func sample(p_delta: float, p_tick: int) -> void:
	super(p_delta, p_tick)
	for part in PART_NAMES.size():
		parts[part].valid = rig.is_tracked(part)
		parts[part].tick = p_tick
		if parts[part].valid:
			parts[part].pose = rig.part_transform(part)


func haptic(p_part: int, p_amplitude: float, p_seconds: float) -> void:
	super(p_part, p_amplitude, p_seconds)
	if p_part >= 1:
		rig.hands[p_part - 1].trigger_haptic_pulse(&"haptic", 0.0, p_amplitude, p_seconds, 0.0)

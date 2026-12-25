# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends Node3D
## Where the person's head and hands are and what they press: the one thing the client reads for a tracked person,
## whatever tracks them. A headset (pose_source_openxr.gd), a pose file or a generator (pose_source_scripted.gd) and
## a mouse and keyboard (pose_source_desktop.gd) all fill it the same way, so everything built on a person's body
## is developed and checked with no OpenXR runtime. This node stands where the person's floor is.

## An action went down or came up.
signal action_changed(p_action: StringName, p_pressed: bool)

const HEAD := 0
const LEFT_HAND := 1
const RIGHT_HAND := 2
const PART_NAMES: Array[String] = ["head", "left_hand", "right_hand"]
## The actions the client uses.
const ACTION_GRAB := &"grab"
const ACTION_JOINT_STEP := &"joint_step"
const ACTION_LIKE := &"like"

## An arm raised this near the eyes is cut open by the near plane. The wearer's own head needs no distance: their eyes
## do not draw it (avatar.gd).
const EYE_NEAR_METRES := 0.05


class Part extends RefCounted:
	## In the world. When not valid it is the last valid pose, never the origin.
	var pose := Transform3D.IDENTITY
	var valid := false
	## The client's tick at which the pose was read.
	var tick := 0


var parts: Array[Part] = [Part.new(), Part.new(), Part.new()]
## action -> whether it is down.
var actions := {}
## Which way the person walks by a stick or keys, along the world's X and Z, as a share of the authority's full speed.
var walk := Vector2.ZERO
## Whether the authority walks them (player_on_tick.gd). Then a source says which way in `walk` and moves nothing.
var walked_by_authority := false
## The haptic pulses asked for, as [part, amplitude, seconds, tick]; a source with a device also plays them.
var haptics: Array = []
var _tick := 0


## Starts the source. False, with the reason printed, when it cannot track anybody.
func begin() -> bool:
	return true


## Reads the poses and the actions for this frame.
func sample(_p_delta: float, p_tick: int) -> void:
	_tick = p_tick


## The camera at the person's eyes, or null when the source has none.
func eye_camera() -> Camera3D:
	return null


func is_down(p_action: StringName) -> bool:
	return actions.get(p_action, false)


func haptic(p_part: int, p_amplitude: float, p_seconds: float) -> void:
	haptics.append([p_part, p_amplitude, p_seconds, _tick])


## A part's pose in this node's space (the person's floor at the origin), or not valid.
func _set_part(p_part: int, p_pose: Transform3D, p_valid: bool) -> void:
	parts[p_part].valid = p_valid
	parts[p_part].tick = _tick
	if p_valid:
		parts[p_part].pose = global_transform * p_pose


func _set_action(p_action: StringName, p_pressed: bool) -> void:
	if actions.get(p_action, false) == p_pressed:
		return
	actions[p_action] = p_pressed
	action_changed.emit(p_action, p_pressed)

# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends "pose_source.gd"
## A person at a desk: the mouse and keyboard move a head and two hands, so everything a headset does can be used
## flat, and a flat participant has a body. Hold the right mouse button and move to look; W A S D walk; Q and E
## raise the left and the right hand; R and F push both hands forward and back; G grabs; B steps the joint display.

const HEAD_HEIGHT := 1.6
const WALK_METRES_PER_SECOND := 1.5
const LOOK_RADIANS_PER_PIXEL := 0.004
const HAND_REST: Array[Vector3] = [Vector3(-0.25, -0.45, -0.4), Vector3(0.25, -0.45, -0.4)]
const RAISED_METRES := 0.4

var camera := Camera3D.new()
var _place := Vector3.ZERO
var _yaw := 0.0
var _pitch := 0.0
var _reach := 0.0


func begin() -> bool:
	name = "Person"
	add_child(camera)
	# Near enough to see the hands, far enough that the avatar's own head is not in the view.
	camera.near = 0.15
	camera.current = true
	return true


func _unhandled_input(p_event: InputEvent) -> void:
	var motion := p_event as InputEventMouseMotion
	if motion != null and motion.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		_yaw -= motion.relative.x * LOOK_RADIANS_PER_PIXEL
		_pitch = clampf(_pitch - motion.relative.y * LOOK_RADIANS_PER_PIXEL, -1.4, 1.4)


func eye_camera() -> Camera3D:
	return camera


func sample(p_delta: float, p_tick: int) -> void:
	super(p_delta, p_tick)
	var turn := Basis(Vector3.UP, _yaw)
	var walk := Vector3(float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A)), 0.0,
			float(Input.is_key_pressed(KEY_S)) - float(Input.is_key_pressed(KEY_W)))
	_place += turn * walk * WALK_METRES_PER_SECOND * p_delta
	_reach = clampf(_reach + (float(Input.is_key_pressed(KEY_R)) - float(Input.is_key_pressed(KEY_F))) * p_delta, 0.0, 0.5)
	var head := Transform3D(turn * Basis(Vector3.RIGHT, _pitch), _place + Vector3.UP * HEAD_HEIGHT)
	_set_part(HEAD, head, true)
	for hand in 2:
		var raised := Input.is_key_pressed(KEY_Q if hand == 0 else KEY_E)
		var offset := HAND_REST[hand] + Vector3(0.0, RAISED_METRES if raised else 0.0, -_reach)
		_set_part(hand + 1, Transform3D(turn, head.origin + turn * offset), true)
	_set_action(ACTION_GRAB, Input.is_key_pressed(KEY_G))
	_set_action(ACTION_JOINT_STEP, Input.is_key_pressed(KEY_B))
	_set_action(ACTION_LIKE, Input.is_key_pressed(KEY_L))
	camera.global_transform = parts[HEAD].pose

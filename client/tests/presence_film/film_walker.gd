# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends "res://tests/cube_sandbox/walking_pose_source.gd"
## Somebody who looks where they walk, with their hands at their sides.

const HEAD_PLACE := Vector3(0.0, 1.6, 0.0)
const HAND_PLACE := Vector3(0.23, 0.86, -0.06)
const SWING_METRES := 0.09
const SWINGS_A_SECOND := 1.4
const TURN_SECONDS := 0.25

var facing := 0.0
var _swing := 0.0


func sample(p_delta: float, p_tick: int) -> void:
	super(p_delta, p_tick)
	var walks := walk_wanted.length() > 0.05
	if walks:
		facing = lerp_angle(facing, atan2(-walk_wanted.x, -walk_wanted.y), 1.0 - exp(-p_delta / TURN_SECONDS))
	_swing = move_toward(_swing, SWING_METRES * minf(walk_wanted.length(), 1.0), p_delta * SWING_METRES * 4.0)
	var turn := Basis(Vector3.UP, facing)
	_set_part(HEAD, Transform3D(turn, HEAD_PLACE), true)
	for side: int in [-1, 1]:
		var place := Vector3(HAND_PLACE.x * side, HAND_PLACE.y, HAND_PLACE.z + side * _swing * sin(seconds * TAU * SWINGS_A_SECOND))
		_set_part(LEFT_HAND if side < 0 else RIGHT_HAND, Transform3D(turn * Basis(Vector3.RIGHT, -PI / 2.0), turn * place), true)

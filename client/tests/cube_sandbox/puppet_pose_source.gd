# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends "res://cube_sandbox/pose_source.gd"
## A person a check moves by hand: it sets the poses, in the person's own space, and which are tracked.

var poses: Array[Transform3D] = [Transform3D.IDENTITY, Transform3D.IDENTITY, Transform3D.IDENTITY]
var tracked: Array[bool] = [true, true, true]


func sample(p_delta: float, p_tick: int) -> void:
	super(p_delta, p_tick)
	for part in 3:
		_set_part(part, poses[part], tracked[part])

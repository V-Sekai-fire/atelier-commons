# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends "res://cube_sandbox/pose_source_scripted.gd"
## A scripted person whom a check makes walk.

var walk_wanted := Vector2.ZERO


func sample(p_delta: float, p_tick: int) -> void:
	super(p_delta, p_tick)
	walk = walk_wanted

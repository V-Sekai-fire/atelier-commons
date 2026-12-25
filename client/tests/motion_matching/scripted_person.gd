# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## A person who walks about, as a script: where their head is at any moment, with no headset. They stand, walk ahead,
## stop, step to the side, walk back, turn on the spot, crouch and walk so, look about and lean. The path is a function
## of the time alone, so it is the same at every frame rate.

const HEAD_HEIGHT := 1.5
const RAMP_SECONDS := 0.45
## name, seconds, speed ahead, speed to the right, turn (radians to the left over the part), height at its end as a share.
const PARTS: Array = [
	["stand", 1.5, 0.0, 0.0, 0.0, 1.0],
	["walk", 4.0, 1.3, 0.0, 0.0, 1.0],
	["stop", 1.5, 0.0, 0.0, 0.0, 1.0],
	["small_side_step", 0.9, 0.0, 0.6, 0.0, 1.0],
	["stop_1", 1.5, 0.0, 0.0, 0.0, 1.0],
	["side_step", 3.0, 0.0, 0.7, 0.0, 1.0],
	["stop_2", 1.5, 0.0, 0.0, 0.0, 1.0],
	["walk_back", 3.0, -0.8, 0.0, 0.0, 1.0],
	["stop_3", 1.5, 0.0, 0.0, 0.0, 1.0],
	["turn_on_the_spot", 2.5, 0.0, 0.0, PI, 1.0],
	["stand_2", 1.5, 0.0, 0.0, 0.0, 1.0],
	["walk_a_curve", 4.0, 1.2, 0.0, -PI / 2.0, 1.0],
	["stop_4", 1.0, 0.0, 0.0, 0.0, 1.0],
	["crouch", 2.0, 0.0, 0.0, 0.0, 0.66],
	["crouch_walk", 3.0, 0.7, 0.0, 0.0, 0.66],
	["stand_up", 2.0, 0.0, 0.0, 0.0, 1.0],
	["look_and_lean", 4.0, 0.0, 0.0, 0.0, 1.0],
	["jog", 3.0, 2.6, 0.0, 0.0, 1.0],
	["stop_5", 1.5, 0.0, 0.0, 0.0, 1.0],
]
const STEP := 1.0 / 240.0

var seconds := 0.0
var _poses: Array[Transform3D] = []


func _init() -> void:
	var place := Vector3.ZERO
	var speed := Vector2.ZERO
	var turn := 0.0
	var height := 1.0
	var stride := 0.0
	for part: Array in PARTS:
		var count := roundi(part[1] / STEP)
		var turned := turn
		var from_height := height
		for index in count:
			var along := float(index) / count
			speed = speed.move_toward(Vector2(part[2], part[3]), 2.6 / RAMP_SECONDS * STEP * maxf(0.5, Vector2(part[2], part[3]).distance_to(speed)))
			turn = turned + part[4] * smoothstep(0.0, 1.0, along)
			height = lerpf(from_height, part[5], smoothstep(0.0, 0.8, along))
			place += Basis(Vector3.UP, turn) * Vector3(speed.y, 0.0, -speed.x) * STEP
			# A walking head goes down with every step, and not up over the height it stands at.
			stride += speed.length() * STEP / 0.7
			var pose := Transform3D(Basis(Vector3.UP, turn), place + Vector3.UP * HEAD_HEIGHT * height)
			pose.origin.y -= minf(speed.length(), 1.4) * 0.012 * (1.0 - cos(stride * TAU))
			if part[0] == "look_and_lean":
				pose.basis = pose.basis * Basis(Vector3.UP, 0.6 * sin(along * TAU)) * Basis(Vector3.RIGHT, -0.4 * sin(along * PI))
				pose.origin += Basis(Vector3.UP, turn) * Vector3(0.0, -0.02, -0.11) * sin(along * PI)
			_poses.append(pose)
	seconds = _poses.size() * STEP


func at(p_seconds: float) -> Transform3D:
	var where := clampf(p_seconds / STEP, 0.0, _poses.size() - 1.001)
	return _poses[int(where)].interpolate_with(_poses[int(where) + 1], where - int(where))


func part_at(p_seconds: float) -> String:
	var until := 0.0
	for part: Array in PARTS:
		until += part[1]
		if p_seconds < until:
			return part[0]
	return PARTS[-1][0]


static func part_from(p_name: String) -> float:
	var from := 0.0
	for part: Array in PARTS:
		if part[0] == p_name:
			return from
		from += part[1]
	return -1.0

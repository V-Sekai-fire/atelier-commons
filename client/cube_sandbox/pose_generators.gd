# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## Scripted people: each generator gives, for a time, the head and hands in the person's own space (the floor
## under them at the origin, -Z ahead) and the actions held down. A part that is missing has lost tracking.

const NAMES: Array[String] = ["still", "slow_head_turn", "fast_head_turn", "hands_crossing", "hand_reaching_far",
		"tracking_lost", "button_held", "tracking_jump"]
const HEAD_REST := Vector3(0.0, 1.6, 0.0)
const LEFT_REST := Vector3(-0.3, 1.1, -0.4)
const RIGHT_REST := Vector3(0.3, 1.1, -0.4)
## hand_reaching_far: how far the left hand goes, and how long it takes each way.
const REACH_METRES := 10.0
const REACH_SECONDS := 10.0
## tracking_lost: the left hand is lost from LOST_FROM to LOST_TO seconds.
const LOST_FROM_SECONDS := 3.0
const LOST_TO_SECONDS := 6.0
## button_held: the joint-display button is down from PRESS_FROM to PRESS_TO seconds.
const PRESS_FROM_SECONDS := 2.0
const PRESS_TO_SECONDS := 4.0
## tracking_jump: at JUMP_SECONDS the right hand is JUMP_METRES from where it was.
const JUMP_SECONDS := 3.0
const JUMP_METRES := Vector3(0.0, 0.25, -0.35)


## { head, left_hand, right_hand: Transform3D (absent when lost), actions: { name: bool } }.
static func sample(p_name: String, p_seconds: float) -> Dictionary:
	var head := Transform3D(Basis.IDENTITY, HEAD_REST)
	var left := Transform3D(Basis.IDENTITY, LEFT_REST)
	var right := Transform3D(Basis.IDENTITY, RIGHT_REST)
	var poses := { actions = {} }
	# Hands that are held never rest quite still.
	var sway := Vector3(sin(p_seconds * 2.1), cos(p_seconds * 1.7), sin(p_seconds * 1.3)) * 0.02
	match p_name:
		"still":
			sway = Vector3.ZERO
		"slow_head_turn":
			head.basis = Basis(Vector3.UP, deg_to_rad(35.0) * sin(p_seconds * TAU / 16.0))
			left.origin.y += 0.25 + 0.25 * sin(p_seconds * TAU / 8.0)
			right.origin.z -= 0.2 + 0.2 * sin(p_seconds * TAU / 8.0)
		"fast_head_turn":
			head.basis = Basis(Vector3.UP, deg_to_rad(70.0) * sin(p_seconds * TAU / 1.5))
		"hands_crossing":
			var across := 0.45 * sin(p_seconds * TAU / 3.0)
			left.origin.x = across
			right.origin.x = -across
		"hand_reaching_far":
			var phase := fposmod(p_seconds, 2.0 * REACH_SECONDS) / REACH_SECONDS
			left.origin.x += REACH_METRES * (phase if phase < 1.0 else 2.0 - phase)
		"tracking_lost":
			left.origin.y += 0.3 * sin(p_seconds * TAU / 4.0)
		"button_held":
			poses.actions[&"joint_step"] = p_seconds >= PRESS_FROM_SECONDS and p_seconds < PRESS_TO_SECONDS
		"tracking_jump":
			if p_seconds >= JUMP_SECONDS:
				right.origin += JUMP_METRES
	left.origin += sway
	right.origin += Vector3(sway.z, sway.x, sway.y)
	poses.head = head
	if not (p_name == "tracking_lost" and p_seconds >= LOST_FROM_SECONDS and p_seconds < LOST_TO_SECONDS):
		poses.left_hand = left
	poses.right_hand = right
	return poses

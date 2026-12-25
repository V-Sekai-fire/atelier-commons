# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## Scripted people: each generator gives, for a time, the head and hands in the person's own space (the floor
## under them at the origin, -Z ahead) and the actions held down. A part that is missing has lost tracking.

const NAMES: Array[String] = ["still", "slow_head_turn", "fast_head_turn", "hands_crossing", "hand_reaching_far",
		"tracking_lost", "button_held", "tracking_jump", "walk_about", "walk_far"]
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
## walk_about: round a circle in this time, at this share of the authority's full speed, a wave of the right hand for
## the first WAVE_SECONDS of each round. At 4 m/s full it is 1.2 m/s round a circle of 1.9 m.
const ROUND_SECONDS := 10.0
const WALK_SHARE := 0.3
const WAVE_SECONDS := 3.0
const STEPS_A_SECOND := 1.8
## walk_far: along +X at the full 4 m/s for this long, 58 m, a wait there, and back, over and over: past the 52 m at
## which an authority lets go of a person.
const FAR_WALK_SECONDS := 14.5
const FAR_WAIT_SECONDS := 4.0


## { head, left_hand, right_hand: Transform3D (absent when lost), actions: { name: bool }, walk: Vector2 when walking }.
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
		"walk_about":
			var angle := p_seconds * TAU / ROUND_SECONDS
			var ahead := Vector2(sin(angle), -cos(angle))
			poses.walk = ahead * WALK_SHARE
			var turn := Basis(Vector3.UP, -angle)
			var swing := 0.18 * sin(p_seconds * PI * STEPS_A_SECOND)
			head = Transform3D(turn, HEAD_REST + Vector3.UP * 0.015 * cos(p_seconds * TAU * STEPS_A_SECOND))
			left = Transform3D(turn, turn * Vector3(-0.24, 0.9, -0.08 + swing))
			right = Transform3D(turn, turn * Vector3(0.24, 0.9, -0.08 - swing))
			if fposmod(p_seconds, ROUND_SECONDS) < WAVE_SECONDS:
				right.origin = turn * Vector3(0.34 + 0.12 * sin(p_seconds * 9.0), 1.65, -0.25)
		"walk_far":
			var leg := FAR_WALK_SECONDS + FAR_WAIT_SECONDS
			var along := fposmod(p_seconds, 2.0 * leg)
			var outward := along < leg
			var walks := fposmod(along, leg) >= FAR_WAIT_SECONDS
			poses.walk = Vector2(1.0 if outward else -1.0, 0.0) if walks else Vector2.ZERO
			var turn := Basis(Vector3.UP, -PI / 2.0 if outward else PI / 2.0)
			var swing := 0.25 * sin(p_seconds * TAU * STEPS_A_SECOND) if walks else 0.0
			head = Transform3D(turn, HEAD_REST)
			left = Transform3D(turn, turn * Vector3(-0.24, 0.95, -0.1 + swing))
			right = Transform3D(turn, turn * Vector3(0.24, 0.95, -0.1 - swing))
	left.origin += sway
	right.origin += Vector3(sway.z, sway.x, sway.y)
	poses.head = head
	if not (p_name == "tracking_lost" and p_seconds >= LOST_FROM_SECONDS and p_seconds < LOST_TO_SECONDS):
		poses.left_hand = left
	poses.right_hand = right
	return poses

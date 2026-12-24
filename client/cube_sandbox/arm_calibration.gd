# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## How long a person's arms are, found from a head and two hands while they do whatever they are doing: nobody is
## asked to hold a pose. The person's shoulders are placed under the head from their stature; each arm's length
## starts from the stature too and is then taken from how far the hand gets from the shoulder. With it a hand is
## carried over to an avatar of other proportions, so that the avatar's arm is straight when the person's is.
##
## The proportions are those of Figure 4.1 of D. A. Winter, Biomechanics and Motor Control of Human Movement,
## fourth edition (Wiley, 2009), "Body segment lengths expressed as a fraction of body height H", which the book
## gives as prepared by Drillis and Contini (1966): eyes at 0.936 H, shoulders at 0.818 H, a shoulder 0.129 H from
## the middle, upper arm 0.186 H and forearm 0.146 H. They are averages of adults and a start, no more.
##
## What a head and two hands cannot tell: hips, legs and spine; which way the chest faces, beyond a slow following
## of the head; a shrugged shoulder; where the elbow swings. Arm length and shoulder width trade against each other
## unless the person reaches both sideways and forward. A controller is not a wrist: the offset between them is a
## constant of the controller and is not found here.

const EYE_HEIGHT := 0.936
const SHOULDER_HEIGHT := 0.818
const HALF_SHOULDER_WIDTH := 0.129
const SHOULDER_TO_WRIST := 0.186 + 0.146
## The arm's length is the most this percentile of the last WINDOW distances from shoulder to hand has been: the
## percentile so that one wild sample of a hand is not an arm, the most so that a reach is not forgotten.
const PERCENTILE := 0.98
const WINDOW := 600
## Nothing is taken from the hands until one has been this far out, as a share of the length from stature.
const ACCEPT_SHARE := 0.9
## The length found stays within these shares of the length from stature, and changes no faster than this.
const LEAST_SHARE := 0.85
const MOST_SHARE := 1.15
const CHANGE_METRES_PER_SECOND := 0.02

## How slowly the chest follows the head's turn, in seconds: it does not follow a quick look aside. Zero, a control,
## turns the chest with the head.
var yaw_follow_seconds := 0.6
var stature := 0.0
## The person's shoulders, left then right, in the world.
var shoulders: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
## Each arm, shoulder to wrist: the length in use, and whether the hand has been far enough out to find it.
var arm_lengths: Array[float] = [0.0, 0.0]
var converged: Array[bool] = [false, false]
var _yaw := 0.0
var _seen := false
var _reaches: Array = [[], []]
var _next: Array[int] = [0, 0]
var _farthest: Array[float] = [0.0, 0.0]


func seed_length() -> float:
	return SHOULDER_TO_WRIST * stature


## p_head: the head's pose (the eyes); p_hands: each hand's place, or null while it is not tracked.
func update(p_delta_seconds: float, p_head: Transform3D, p_hands: Array, p_floor_height := 0.0) -> void:
	# Stature from the highest the eyes have been: a person who crouches has not shrunk.
	var standing := (p_head.origin.y - p_floor_height) / EYE_HEIGHT
	if standing > stature:
		stature = standing
		for arm in 2:
			if not converged[arm]:
				arm_lengths[arm] = seed_length()
	var facing := -p_head.basis.z
	var head_yaw := atan2(-facing.x, -facing.z)
	if not _seen or yaw_follow_seconds <= 0.0:
		_yaw = head_yaw
	else:
		_yaw = lerp_angle(_yaw, head_yaw, 1.0 - exp(-p_delta_seconds / yaw_follow_seconds))
	_seen = true
	var middle := Vector3(p_head.origin.x, p_floor_height + SHOULDER_HEIGHT * stature, p_head.origin.z)
	var right := Basis(Vector3.UP, _yaw) * Vector3.RIGHT
	shoulders[0] = middle - right * HALF_SHOULDER_WIDTH * stature
	shoulders[1] = middle + right * HALF_SHOULDER_WIDTH * stature
	for arm in 2:
		if p_hands[arm] == null:
			continue
		var reach: float = (p_hands[arm] as Vector3).distance_to(shoulders[arm])
		var reaches: Array = _reaches[arm]
		if reaches.size() < WINDOW:
			reaches.append(reach)
		else:
			reaches[_next[arm]] = reach
			_next[arm] = (_next[arm] + 1) % WINDOW
		if reach > ACCEPT_SHARE * seed_length():
			converged[arm] = true
		if not converged[arm]:
			continue
		var sorted := reaches.duplicate()
		sorted.sort()
		var found: float = sorted[mini(int(PERCENTILE * sorted.size()), sorted.size() - 1)]
		# An arm does not get shorter: the farthest the window has shown stands after the reach has left the window.
		_farthest[arm] = maxf(_farthest[arm], found)
		found = clampf(_farthest[arm], LEAST_SHARE * seed_length(), MOST_SHARE * seed_length())
		arm_lengths[arm] = move_toward(arm_lengths[arm], found, CHANGE_METRES_PER_SECOND * p_delta_seconds)


## Where an avatar's hand goes for the person's hand at p_hand: as far along its own arm, from its own shoulder.
func carried_over(p_arm: int, p_hand: Vector3, p_avatar_shoulder: Vector3, p_avatar_arm_length: float) -> Vector3:
	if arm_lengths[p_arm] <= 0.0:
		return p_hand
	return p_avatar_shoulder + (p_hand - shoulders[p_arm]) * (p_avatar_arm_length / arm_lengths[p_arm])

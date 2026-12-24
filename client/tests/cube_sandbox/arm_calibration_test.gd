# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Arm length found passively (cube_sandbox/arm_calibration.gd), with no server, no avatar and no OpenXR:
##   godot --headless --path . --script res://tests/cube_sandbox/arm_calibration_test.gd
## A scripted person 1.70 m tall, built from the same published proportions but with an arm of their own, moves a
## hand about with the elbow bent, straightens the arm once, and goes on. Required: before the arm is straightened
## the length is the one from stature; after it the length is the person's to LENGTH_METRES; it never changes
## faster than the stated rate; and an avatar with an arm of another length has its hand at exactly its own full
## reach when the person's arm is straight. Quick looks aside do not move the shoulders by more than
## SHOULDER_SWAY_METRES. Controls: a person with an arm 10 cm longer gets an answer at least 7 cm different; an
## elbow that never opens past 120 degrees is reported as not converged and stays on the length from stature; with
## the carrying over left out, the avatar's arm is short of or past its full reach by the difference in
## proportions; with the chest turning as fast as the head, the shoulders sway.

const ArmCalibration := preload("res://cube_sandbox/arm_calibration.gd")
const STATURE := 1.70
const FRAME_SECONDS := 1.0 / 60.0
const LENGTH_METRES := 0.03
const SHOULDER_SWAY_METRES := 0.03
## An avatar of other proportions: its shoulder and its arm.
const AVATAR_SHOULDER := Vector3(0.21, 1.31, 0.02)
const AVATAR_ARM := 0.47

var _problems := PackedStringArray()


## Plays the person for p_seconds: [the calibration, the fastest the length changed (m/s), the most the right
## shoulder swayed from its true place, the length before the arm was first straightened].
## p_elbow_most_degrees: how far the elbow opens when the arm is "straightened".
static func _play(p_arm: float, p_elbow_most_degrees: float, p_yaw_follow_seconds: float, p_seconds := 30.0) -> Array:
	var calibration := ArmCalibration.new()
	calibration.yaw_follow_seconds = p_yaw_follow_seconds
	var upper := p_arm * 0.186 / 0.332
	var fore := p_arm * 0.146 / 0.332
	var true_shoulder := Vector3(ArmCalibration.HALF_SHOULDER_WIDTH * STATURE, ArmCalibration.SHOULDER_HEIGHT * STATURE, 0.0)
	var fastest := 0.0
	var sway := 0.0
	var before := 0.0
	var frames := int(p_seconds / FRAME_SECONDS)
	for frame in frames:
		var at := frame * FRAME_SECONDS
		# Looks aside, 35 degrees each way, twice a second.
		var head := Transform3D(Basis(Vector3.UP, deg_to_rad(35.0) * sin(TAU * 2.0 * at)), Vector3(0.0, ArmCalibration.EYE_HEIGHT * STATURE, 0.0))
		# The elbow works between 60 and 100 degrees, and from 10 s to 12 s opens as far as it goes and closes again.
		var elbow := deg_to_rad(80.0 + 20.0 * sin(TAU * 0.5 * at))
		if at >= 10.0 and at < 12.0:
			elbow = lerpf(elbow, deg_to_rad(p_elbow_most_degrees), sin(PI * (at - 10.0) / 2.0))
		var reach := sqrt(upper * upper + fore * fore - 2.0 * upper * fore * cos(elbow))
		var direction := Vector3(0.3 * sin(at), -0.2 + 0.3 * sin(0.7 * at), -1.0).normalized()
		var hand := true_shoulder + direction * reach
		var length_before: float = calibration.arm_lengths[1]
		calibration.update(FRAME_SECONDS, head, [null, hand])
		if frame > 0:
			fastest = maxf(fastest, absf(calibration.arm_lengths[1] - length_before) / FRAME_SECONDS)
		sway = maxf(sway, calibration.shoulders[1].distance_to(true_shoulder))
		if at < 10.0:
			before = calibration.arm_lengths[1]
	return [calibration, fastest, sway, before]


func _initialize() -> void:
	var seed_length := ArmCalibration.SHOULDER_TO_WRIST * STATURE
	var played := _play(0.56, 180.0, 0.6)
	var person: RefCounted = played[0]
	if absf(person.stature - STATURE) > 0.001:
		_problems.append("the stature is %.3f m" % person.stature)
	if not is_equal_approx(played[3], seed_length):
		_problems.append("before the arm was straightened the length was %.3f m, not the %.3f m from stature" % [played[3], seed_length])
	if not person.converged[1] or absf(person.arm_lengths[1] - 0.56) > LENGTH_METRES:
		_problems.append("the arm is found as %.3f m, converged %s" % [person.arm_lengths[1], person.converged[1]])
	if played[1] > ArmCalibration.CHANGE_METRES_PER_SECOND + 1e-6:
		_problems.append("the length changed at %.3f m/s" % played[1])
	if played[2] > SHOULDER_SWAY_METRES:
		_problems.append("the shoulder swayed %.3f m with the looks aside" % played[2])
	if person.converged[0] or not is_equal_approx(person.arm_lengths[0], seed_length):
		_problems.append("the arm whose hand was never tracked is not on the length from stature")
	# The person's arm straight, in three directions: the avatar's hand at its own full reach.
	var carried_worst := 0.0
	var plain_worst := 0.0
	for direction: Vector3 in [Vector3.FORWARD, Vector3.RIGHT, Vector3(0.5, 0.6, -0.6).normalized()]:
		var hand: Vector3 = person.shoulders[1] + direction * person.arm_lengths[1]
		carried_worst = maxf(carried_worst, absf(person.carried_over(1, hand, AVATAR_SHOULDER, AVATAR_ARM).distance_to(AVATAR_SHOULDER) - AVATAR_ARM))
		plain_worst = maxf(plain_worst, absf(hand.distance_to(AVATAR_SHOULDER) - AVATAR_ARM))
	if carried_worst > 0.001:
		_problems.append("at the person's full reach the avatar's hand is %.3f m from its own" % carried_worst)

	var longer: RefCounted = _play(0.66, 180.0, 0.6)[0]
	var bent: RefCounted = _play(0.56, 120.0, 0.6)[0]
	var chest_with_head: Array = _play(0.56, 180.0, 0.0)
	var caught := PackedStringArray()
	for control: Array in [
			["an arm of 0.66 m is found as %.3f m" % longer.arm_lengths[1], absf(longer.arm_lengths[1] - person.arm_lengths[1]) >= 0.07],
			["an elbow never past 120 degrees: %s, %.3f m" % ["converged" if bent.converged[1] else "not converged", bent.arm_lengths[1]],
					not bent.converged[1] and is_equal_approx(bent.arm_lengths[1], seed_length)],
			["with no carrying over the avatar's hand is %.3f m off its full reach" % plain_worst, plain_worst > 0.05],
			["with the chest turning as the head does the shoulder sways %.3f m" % chest_with_head[2], chest_with_head[2] > 2.0 * SHOULDER_SWAY_METRES]]:
		if control[1]:
			caught.append(control[0])
		else:
			_problems.append("NOT CAUGHT: %s" % control[0])
	if _problems.is_empty():
		print("ARM_CALIBRATION_PASS stature %.3f m; from stature %.3f m; found %.3f m for an arm of 0.560 m, changing at most %.3f m/s; shoulder sway %.3f m; at full reach the avatar's hand is %.4f m off its own. Caught: %s" % [
				person.stature, seed_length, person.arm_lengths[1], played[1], played[2], carried_worst, "; ".join(caught)])
	else:
		print("ARM_CALIBRATION_FAIL %s" % "; ".join(_problems))
	quit(0 if _problems.is_empty() else 1)

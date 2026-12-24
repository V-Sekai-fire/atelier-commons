# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## A thing held by a person whose arms are not the avatar's length, with no server and no OpenXR. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/held_in_hand_test.gd [-- --avatar=PATH]
## The person's hands are carried over to the avatar's own arms (arm_calibration.gd), so the avatar's hand is not
## where the person's is. A thing held 10 cm in front of the right hand must be drawn as far from the avatar's hand
## bone as it truly is from the person's hand, to HELD_METRES, with the arm bent and with it straight. What the
## authority is sent is not looked at here: it is the true place, which the drawing does not touch, and the live
## play-through and placement checks are what hold it. The control: drawn at its true
## place, the thing is away from the avatar's hand by the difference of the arms, more than APART_METRES at full
## reach.

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const SkeletonProbe := preload("res://cube_sandbox/skeleton_probe.gd")
const Puppet := preload("puppet_pose_source.gd")
const HEAD := Vector3(0.0, 1.6, 0.0)
const IN_HAND := Vector3(0.0, 0.0, -0.1)
const HELD_METRES := 0.015
const APART_METRES := 0.03
## The person's arm as a share of the length their stature gives: longer than the proportions the avatar is sized
## by, so that the two hands part.
const ARM_SHARE := 1.12

var _path := ""
var _avatar: Node3D
var _probe: SkeletonModifier3D
var _person: Node3D
var _frames := 0
var _updated: Array[Transform3D] = []
var _worst_in_hand := 0.0
var _most_apart := 0.0


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--avatar="):
			_path = argument.trim_prefix("--avatar=")
	if _path.is_empty():
		_path = AvatarCache.default_avatar()
	if _path == "none":
		print("AVATAR_SKIPPED Mire has not been fetched (tools/fetch_mire_avatar.gd) and no --avatar=<path to a .vrm> is given")
		quit(0)


func _on_read() -> void:
	_updated.clear()
	for pose: Transform3D in _probe.poses:
		_updated.append(_avatar.skeleton.global_transform * pose)


func _process(_delta: float) -> bool:
	if _path == "none":
		return true
	_frames += 1
	if _frames == 1:
		_person = Puppet.new()
		root.add_child(_person)
		_avatar = Avatar.new()
		root.add_child(_avatar)
		if not _avatar.setup(_path):
			print("HELD_IN_HAND_FAIL the model did not load")
			quit(1)
			return true
		_probe = SkeletonProbe.on(_avatar.skeleton)
		_probe.read.connect(_on_read)
		return false
	# The right arm reaches forward and out: bent, then straight from frame 200 on, at ARM_SHARE of the seed.
	var calibration: RefCounted = _avatar.calibration
	var stature := HEAD.y / 0.936
	var shoulder := Vector3(0.129 * stature, 0.818 * stature, 0.0)
	var reach := 0.332 * stature * ARM_SHARE * (0.6 if _frames < 200 else 1.0)
	var hand := shoulder + Vector3(0.3, -0.2, -1.0).normalized() * reach
	_person.poses[0] = Transform3D(Basis.IDENTITY, HEAD)
	_person.poses[1] = Transform3D(Basis.IDENTITY, HEAD + Vector3(-0.2, -0.5, -0.2))
	_person.poses[2] = Transform3D(Basis.IDENTITY, hand)
	_person.sample(1.0 / 60.0, _frames)
	# The arm's length settles at 2 cm a second of the clock; the check has no time for that and sets it.
	if _frames >= 200:
		calibration.arm_lengths[1] = reach
	_avatar.follow(_person.parts)
	var judged := (_frames > 120 and _frames < 200) or _frames > 320
	if judged and not _updated.is_empty():
		var true_place := hand + IN_HAND
		var drawn: Vector3 = _avatar.in_avatar_hand(1, true_place)
		var avatar_hand: Vector3 = _updated[_avatar.skeleton.find_bone("RightHand")].origin
		_worst_in_hand = maxf(_worst_in_hand, (drawn - avatar_hand).distance_to(IN_HAND))
		_most_apart = maxf(_most_apart, (true_place - avatar_hand).distance_to(IN_HAND))
	if _frames < 400:
		return false
	var problems := PackedStringArray()
	if _worst_in_hand > HELD_METRES:
		problems.append("the held thing is drawn %.1f mm from its place in the avatar's hand" % (_worst_in_hand * 1000.0))
	if _most_apart <= APART_METRES:
		problems.append("the control: drawn at its true place the thing is only %.1f mm from its place in the avatar's hand" % (_most_apart * 1000.0))
	print("HELD_IN_HAND drawn at most %.1f mm from its place in the avatar's hand; drawn at its true place, the control, %.1f mm -> %s" % [
			_worst_in_hand * 1000.0, _most_apart * 1000.0, "caught" if _most_apart > APART_METRES else "NOT CAUGHT"])
	print("HELD_IN_HAND_PASS" if problems.is_empty() else "HELD_IN_HAND_FAIL %s" % "; ".join(problems))
	quit(0 if problems.is_empty() else 1)
	return true

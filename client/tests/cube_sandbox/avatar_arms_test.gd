# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The avatar's arms against the person's hands, with no server, no window and no OpenXR. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/avatar_arms_test.gd [-- --avatar=PATH]
## The person is played by each of the eight pose generators in turn. In every frame, for each arm: when the hand
## is within the arm's reach of the shoulder, the hand bone is within REACHED_METRES of it; when it is out of
## reach, the arm is straight (its length to STRAIGHT_FRACTION) and points at the hand to POINTING_RADIANS, which
## a flipped arm would not. The control: with the left and right targets swapped, the reached check must fail.

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const SkeletonProbe := preload("res://cube_sandbox/skeleton_probe.gd")
const Scripted := preload("res://cube_sandbox/pose_source_scripted.gd")
const PoseGenerators := preload("res://cube_sandbox/pose_generators.gd")
const REACHED_METRES := 0.01
const STRAIGHT_FRACTION := 0.97
const POINTING_RADIANS := deg_to_rad(3.0)
## A hand this near the end of the arm's reach is judged by neither rule.
const REACH_MARGIN := 0.03
const SECONDS_A_GENERATOR := 6.0
const FRAME_SECONDS := 1.0 / 60.0

var _path := ""
var _avatar: Node3D
var _probe: SkeletonModifier3D
var _person: Node3D
var _frames := 0
var _generator := -1
var _generator_frame := 0
var _swapped := false
var _updated: Array[Transform3D] = []
## Per run: the worst miss of a hand in reach, the worst angle and shortest stretch of an arm out of reach, and
## how many arm-frames were judged each way.
var _worst_reached := 0.0
var _worst_angle := 0.0
var _least_stretch := 1.0
var _in_reach := 0
var _out_of_reach := 0
var _results := {}
var _problems := PackedStringArray()
var _wanted: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _judging := false


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--avatar="):
			_path = argument.trim_prefix("--avatar=")
	_skip_without_avatar()


func _on_skeleton_updated() -> void:
	_updated.clear()
	for pose: Transform3D in _probe.poses:
		_updated.append(_avatar.skeleton.global_transform * pose)
	# Judged here, while the solved arms are in the bones, against the hands the avatar was last given.
	if _judging:
		_judge_frame()


func _place(p_bone_name: String) -> Vector3:
	return _updated[_avatar.skeleton.find_bone(p_bone_name)].origin


func _start(p_generator: int) -> void:
	_generator = p_generator
	_generator_frame = 0
	_person.generator = PoseGenerators.NAMES[p_generator]
	_person.seconds = 0.0


func _judge_frame() -> void:
	for arm in 2:
		var bones: Array = Avatar.ARM_BONES[arm]
		var shoulder := _place(bones[0])
		var hand := _place(bones[2])
		var length := shoulder.distance_to(_place(bones[1])) + _place(bones[1]).distance_to(hand)
		# What the arm was asked to reach: the avatar's own target, so that the control's swap is what is judged.
		var wanted: Vector3 = _wanted[arm]
		var reach := shoulder.distance_to(wanted)
		var full := _arm_length(arm)
		if reach < full * (1.0 - REACH_MARGIN):
			_in_reach += 1
			_worst_reached = maxf(_worst_reached, hand.distance_to(wanted))
		elif reach > full * (1.0 + REACH_MARGIN):
			_out_of_reach += 1
			_worst_angle = maxf(_worst_angle, (hand - shoulder).angle_to(wanted - shoulder))
			_least_stretch = minf(_least_stretch, shoulder.distance_to(hand) / length)


## The arm's length as the model is now sized: the two bones' rest lengths, scaled.
func _arm_length(p_arm: int) -> float:
	var skeleton: Skeleton3D = _avatar.skeleton
	var bones: Array = Avatar.ARM_BONES[p_arm]
	var size: float = skeleton.global_transform.basis.get_scale().x
	# Between the joints as they stand at rest, and not each bone's offset from its parent: a model may have a twist
	# bone between the lower arm and the hand, and the hand's offset is then from that.
	var upper := skeleton.get_bone_global_rest(skeleton.find_bone(bones[0])).origin
	var lower := skeleton.get_bone_global_rest(skeleton.find_bone(bones[1])).origin
	var hand := skeleton.get_bone_global_rest(skeleton.find_bone(bones[2])).origin
	return (upper.distance_to(lower) + lower.distance_to(hand)) * size


func _process(_delta: float) -> bool:
	if _skipped:
		return true
	_frames += 1
	if _frames == 1:
		_person = Scripted.new()
		_person.setup("generator:still")
		root.add_child(_person)
		_person.begin()
		_avatar = Avatar.new()
		root.add_child(_avatar)
		# This check is of the arm solve: the hand bone against the hand it was given. Carrying hands over to the
		# avatar's own arm length (arm_calibration_test.gd) is left out of it.
		_avatar.calibrate_arms = false
		if not _avatar.setup(_path):
			print("AVATAR_ARMS_FAIL the model did not load")
			quit(1)
			return true
		_probe = SkeletonProbe.on(_avatar.skeleton)
		_probe.read.connect(_on_skeleton_updated)
		_start(0)
		return false
	_person.sample(FRAME_SECONDS, _frames)
	if _swapped:
		# The planted defect: each arm is sent to the other hand.
		var parts: Array = [_person.parts[0], _person.parts[2], _person.parts[1]]
		_avatar.follow(parts)
	else:
		_avatar.follow(_person.parts)
	_generator_frame += 1
	for arm in 2:
		_wanted[arm] = _person.parts[arm + 1].pose.origin
	# The first half second lets the arm come to the pose from where the last generator left it.
	_judging = _generator_frame > 30
	if _generator_frame < int(SECONDS_A_GENERATOR / FRAME_SECONDS):
		return false
	if _generator + 1 < PoseGenerators.NAMES.size():
		_start(_generator + 1)
		return false
	_results["swapped" if _swapped else "plain"] = [_worst_reached, _worst_angle, _least_stretch, _in_reach, _out_of_reach]
	if not _swapped:
		_swapped = true
		_worst_reached = 0.0
		_worst_angle = 0.0
		_least_stretch = 1.0
		_in_reach = 0
		_out_of_reach = 0
		_start(0)
		return false
	return _finish()


func _finish() -> bool:
	var plain: Array = _results["plain"]
	var swapped: Array = _results["swapped"]
	if plain[3] == 0 or plain[4] == 0:
		_problems.append("the generators did not put a hand both in reach (%d) and out of reach (%d)" % [plain[3], plain[4]])
	if plain[0] > REACHED_METRES:
		_problems.append("a hand in reach is %.1f mm from its target" % (plain[0] * 1000.0))
	if plain[1] > POINTING_RADIANS:
		_problems.append("an arm out of reach points %.1f degrees off its hand" % rad_to_deg(plain[1]))
	if plain[2] < STRAIGHT_FRACTION:
		_problems.append("an arm out of reach is stretched to %.0f%% of its length" % (plain[2] * 100.0))
	var control_caught: bool = swapped[0] > REACHED_METRES
	if not control_caught:
		_problems.append("the control: with the hands swapped every hand in reach is still within %.0f mm" % (REACHED_METRES * 1000.0))
	print("AVATAR_ARMS %s over %d generators: in reach (%d arm-frames) the hand is at most %.1f mm off; out of reach (%d) the arm points at most %.2f degrees off and is stretched to at least %.1f%%; hands swapped: %.0f mm off -> %s" % [
			_path.get_file(), PoseGenerators.NAMES.size(), plain[3], plain[0] * 1000.0, plain[4], rad_to_deg(plain[1]), plain[2] * 100.0,
			swapped[0] * 1000.0, "caught" if control_caught else "NOT CAUGHT"])
	print("AVATAR_ARMS_PASS" if _problems.is_empty() else "AVATAR_ARMS_FAIL %s" % "; ".join(_problems))
	quit(0 if _problems.is_empty() else 1)
	return true


## Without --avatar= the avatar is Mire from the cache outside the tree; when that has not been fetched there is
## nothing to check: said aloud, and not a failure.
func _skip_without_avatar() -> void:
	if _path.is_empty():
		_path = AvatarCache.default_avatar()
	if _path == "none":
		_skipped = true
		print("AVATAR_SKIPPED Mire has not been fetched (tools/fetch_mire_avatar.gd) and no --avatar=<path to a .vrm> is given")
		quit(0)


var _skipped := false

# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The avatar on a person, with no server, no window and no OpenXR. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/avatar_test.gd [-- --avatar=PATH]
## The model loads at run time and has its head and both hand bones; the head bone is at the person's head; the
## joint display draws its skeleton; a spring's tail swings when the person is shaken and is still when they stand.
## The control: with the springs not stepped, the shaken tail does not swing, so the swing check must fail.

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const SkeletonProbe := preload("res://cube_sandbox/skeleton_probe.gd")
const Puppet := preload("puppet_pose_source.gd")
const JointDisplay := preload("res://cube_sandbox/joint_display.gd")
const HEAD := Vector3(0.0, 1.6, 0.0)
const SWING_LEAST_METRES := 0.01
const STILL_MOST_METRES := 0.002

var _path := ""
var _avatar: Node3D
var _probe: SkeletonModifier3D
var _person: Node3D
var _display: Node3D
var _frames := 0
var _phase_frame := 0
var _phase := "settle"
var _problems := PackedStringArray()
var _no_springs := false
var _tail_bone := -1
var _tail_rest_in_head := Vector3.ZERO
## The most the tail moved in the head's frame: standing, shaken, and shaken with the springs not stepped.
var _moved := { "still": 0.0, "shake": 0.0, "shake, springs off": 0.0 }
## The bones as the skeleton last updated them, with its modifiers' work, which is undone once the update is over.
var _updated: Array[Transform3D] = []


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--avatar="):
			_path = argument.trim_prefix("--avatar=")
	_skip_without_avatar()


func _expect(p_condition: bool, p_what: String) -> void:
	if not p_condition:
		_problems.append(p_what)


func _on_skeleton_updated() -> void:
	_updated.clear()
	for pose: Transform3D in _probe.poses:
		_updated.append(_avatar.skeleton.global_transform * pose)


func _bone_place(p_bone: int) -> Vector3:
	return _updated[p_bone].origin if p_bone < _updated.size() else Vector3.ZERO


## The tail's place in the head bone's frame: what a spring changes and a walk does not.
func _tail_in_head() -> Vector3:
	return _updated[_avatar.skeleton.find_bone("Head")].affine_inverse() * _bone_place(_tail_bone)


func _pose(p_head: Vector3) -> void:
	_person.poses[0] = Transform3D(Basis.IDENTITY, p_head)
	_person.sample(1.0 / 60.0, _frames)
	_avatar.follow(_person.parts)


func _next(p_phase: String) -> void:
	_phase = p_phase
	_phase_frame = 0


func _process(_delta: float) -> bool:
	if _skipped:
		return true
	_frames += 1
	if _frames == 1:
		_person = Puppet.new()
		root.add_child(_person)
		_display = JointDisplay.new()
		root.add_child(_display)
		_display.mode = JointDisplay.Mode.FULL
		_avatar = Avatar.new()
		root.add_child(_avatar)
		if not _avatar.setup(_path):
			print("AVATAR_FAIL the model did not load")
			quit(1)
			return true
		_probe = SkeletonProbe.on(_avatar.skeleton)
		_probe.read.connect(_on_skeleton_updated)
		return false
	_phase_frame += 1
	var shaken := HEAD + Vector3(0.25 * sin(_phase_frame * TAU / 20.0), 0.0, 0.0)
	match _phase:
		"settle":
			_pose(HEAD)
			if _phase_frame == 90:
				_judge_rig()
				if _no_springs:
					print("AVATAR_FAIL %s" % "; ".join(_problems))
					quit(1)
					return true
				_next("still")
		"still", "calm":
			_pose(HEAD)
			if _phase == "still":
				_moved[_phase] = maxf(_moved[_phase], _tail_in_head().distance_to(_tail_rest_in_head))
			if _phase_frame == 90:
				if _phase == "calm":
					_avatar.set_springs_enabled(false)
				_next("shake" if _phase == "still" else "shake, springs off")
		"shake", "shake, springs off":
			_pose(shaken)
			_moved[_phase] = maxf(_moved[_phase], _tail_in_head().distance_to(_tail_rest_in_head))
			if _phase_frame == 120:
				if _phase == "shake":
					_next("calm")
				else:
					return _finish()
	return false


func _judge_rig() -> void:
	var skeleton: Skeleton3D = _avatar.skeleton
	_expect(skeleton.find_bone("Head") >= 0 and skeleton.find_bone("LeftHand") >= 0 and skeleton.find_bone("RightHand") >= 0,
			"the model has no Head, LeftHand and RightHand bones")
	var head_off := _bone_place(skeleton.find_bone("Head")).distance_to(_person.parts[0].pose.origin)
	_expect(head_off < 0.001, "the head bone is %.1f mm from the person's head" % (head_off * 1000.0))
	var drawn: int = _display.rebuild()
	_expect(drawn > skeleton.get_bone_count(), "the joint display drew %d lines and triangles for %d bones" % [drawn,
			skeleton.get_bone_count()])
	var springs: Array = []
	if _avatar.secondary != null and _avatar.secondary.get("spring_bones") != null:
		springs = _avatar.secondary.get("spring_bones")
	if springs.is_empty():
		# Nothing to swing: said, and the run ends here.
		_problems.append("the model has no spring bones")
		_no_springs = true
	# The tail watched: the last joint of the first spring. A spring names its joints root first; "" ends the list.
	for spring: Resource in springs:
		var joints: PackedStringArray = spring.get("joint_nodes")
		var last := ""
		for joint in joints:
			if not joint.is_empty():
				last = joint
		if _tail_bone < 0 and not last.is_empty() and last != joints[0]:
			_tail_bone = skeleton.find_bone(last)
	_expect(_tail_bone >= 0, "no spring has a tail to watch")
	if _tail_bone >= 0:
		_tail_rest_in_head = _tail_in_head()
	print("AVATAR %s: %d bones, %d springs; the head bone is %.1f mm from the person's head; the joint display drew %d lines and triangles; watching the tail %s" % [
			_path.get_file(), skeleton.get_bone_count(), springs.size(), head_off * 1000.0, drawn,
			skeleton.get_bone_name(_tail_bone) if _tail_bone >= 0 else "none"])
	var kinds := {}
	for blend: Array in _avatar.material_blends():
		kinds[blend[1]] = kinds.get(blend[1], PackedStringArray()) + PackedStringArray([blend[0]])
	print("AVATAR materials: %s" % [kinds])
	if not (_avatar.recipe as Dictionary).is_empty():
		print("AVATAR added on loading: springs on %d chains; hair texture %.1f%% soft alpha -> %s" % [(_avatar.recipe.springs as PackedStringArray).size(),
				_avatar.recipe.hair_soft_alpha * 100.0, "alpha-blended" if _avatar.recipe.hair_blended else "left opaque"])


func _finish() -> bool:
	_expect(_moved["shake"] > SWING_LEAST_METRES, "shaken, the spring's tail swung %.1f mm" % (_moved["shake"] * 1000.0))
	_expect(_moved["still"] < STILL_MOST_METRES, "standing still, the spring's tail moved %.1f mm" % (_moved["still"] * 1000.0))
	var control_caught: bool = _moved["shake, springs off"] <= SWING_LEAST_METRES
	_expect(control_caught, "the control: with the springs not stepped the tail still swung %.1f mm" % (_moved["shake, springs off"] * 1000.0))
	print("AVATAR the tail swung %.1f mm when shaken and %.1f mm standing still; with the springs not stepped, %.1f mm -> %s" % [
			_moved["shake"] * 1000.0, _moved["still"] * 1000.0, _moved["shake, springs off"] * 1000.0,
			"caught" if control_caught else "NOT CAUGHT"])
	print("AVATAR_PASS" if _problems.is_empty() else "AVATAR_FAIL %s" % "; ".join(_problems))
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

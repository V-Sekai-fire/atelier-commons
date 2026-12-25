# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The avatar on a person, with no server, no window and no OpenXR. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/avatar_test.gd [-- --avatar=PATH]
## The model loads at run time and has its head and both hand bones; the head bone is at the person's head; the
## joint display draws its skeleton; a spring's tail swings when the person is shaken and is still when they stand.
## The control: with the springs not stepped, the shaken tail does not swing, so the swing check must fail.
## Then the wearer's own colliders: the left hand's is made tapered, narrow at the wrist and wide at its far end, and
## held so that the watched tail lies inside the wide end. With the colliders off the tail is inside it; with them
## on it is kept out; and with the narrow radius at both ends, the control, it is inside again.

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const SkeletonProbe := preload("res://cube_sandbox/skeleton_probe.gd")
const Puppet := preload("puppet_pose_source.gd")
const JointDisplay := preload("res://cube_sandbox/joint_display.gd")
const HEAD := Vector3(0.0, 1.6, 0.0)
const SWING_LEAST_METRES := 0.01
const STILL_MOST_METRES := 0.002
## A long spring under its own weight takes this long to come to rest before it can be called still.
const SETTLE_FRAMES := 360
const Tapered := preload("res://cube_sandbox/tapered_capsule.gd")
## For the collider check the left hand's collider is made tapered: this wide at the wrist and this wide at its far
## end, in metres; and the hand is moved until the collider's far end is this far from where the watched tail rests, so
## that the tail is inside the wide end and would be outside a capsule of the narrow radius.
const WRIST_RADIUS_METRES := 0.01
const FAR_RADIUS_METRES := 0.09
const FAR_END_FROM_TAIL := Vector3(0.04, 0.0, 0.0)
## A tail this near the collider's surface or beyond is out of it.
const OUTSIDE_METRES := -0.003
## In the skeleton's own units, from the left shoulder at rest.
const REACH_METRES := 0.5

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
## The tail the collider check holds a hand's collider over: of the springs' tails within the left hand's reach, the
## one on the longest bone. A tail on a bone shorter than the collider is wide cannot be pushed out of it, since it
## stays at its bone's length from a head that is inside too.
var _reach_bone := -1
## The joint that tail hangs from: the spring bone whose turning moves it.
var _reach_joint := -1
var _tail_rest_in_head := Vector3.ZERO
## The most the tail moved in the head's frame: standing, shaken, and shaken with the springs not stepped.
var _moved := { "still": 0.0, "shake": 0.0, "shake, springs off": 0.0 }
## The bones as the skeleton last updated them, with its modifiers' work, which is undone once the update is over.
var _updated: Array[Transform3D] = []
var _tail_rest_place := Vector3.ZERO
var _left_hand := Vector3.ZERO
## How far the watched tail is from the surface of the left hand's tapered collider, metres, inside being negative:
## with the colliders off, with them on, and with the collider given the narrow radius at both ends.
var _from_collider := { "taper, colliders off": 0.0, "taper": 0.0, "taper, one radius": 0.0 }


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


func _pose(p_head: Vector3, p_left_hand := Vector3.INF) -> void:
	_person.poses[0] = Transform3D(Basis.IDENTITY, p_head)
	_person.poses[1] = Transform3D(Basis.IDENTITY, p_head + Vector3(-0.2, -0.5, -0.2) if p_left_hand == Vector3.INF else p_left_hand)
	_person.poses[2] = Transform3D(Basis.IDENTITY, p_head + Vector3(0.2, -0.5, -0.2))
	_person.sample(1.0 / 60.0, _frames)
	# A frame of the test is a sixtieth of a second to the body, however long this desk took for it.
	_avatar.follow(_person.parts, 0.0, 1.0 / 60.0)


## The left hand's collider: WRIST_RADIUS_METRES at the wrist, and p_far_metres at its far end, or one radius when
## that is below zero.
func _taper_left_hand(p_far_metres: float) -> void:
	var scale: float = _avatar.skeleton.global_transform.basis.get_scale().x
	var hand: Resource = _avatar.colliders[3]
	hand.set("radius", WRIST_RADIUS_METRES / scale)
	hand.set("radius_tail", p_far_metres / scale if p_far_metres >= 0.0 else -1.0)


## The held-over tail against the left hand's collider as tapered, whatever the collider is at the moment, in
## metres. Read where the springs are stepped: the add-on's own record of the tail and of the collider's two ends,
## in the frame it steps them in. Read from the finished skeleton instead, the tail and the hand are those of the
## end of the frame, and on a model whose constraints turn bones the two readings are not of one moment.
func _tail_from_left_hand() -> float:
	var scale: float = _avatar.skeleton.global_transform.basis.get_scale().x
	var ends: Array = []
	for runtime: RefCounted in _avatar.secondary.get("colliders_internal"):
		if runtime.get("collider") == _avatar.colliders[3] and ends.is_empty():
			ends = [runtime.get("position"), runtime.get("tail_position")]
	for spring: RefCounted in _avatar.secondary.get("spring_bones_internal"):
		for verlet: RefCounted in spring.get("verlets"):
			if int(verlet.get("bone_idx")) == _reach_joint and not ends.is_empty():
				var tail: Vector3 = verlet.get("current_tail")
				var sphere: Array = Tapered.nearest_sphere(ends[0], ends[1], WRIST_RADIUS_METRES / scale, FAR_RADIUS_METRES / scale, tail)
				return (tail.distance_to(sphere[0]) - float(sphere[1])) * scale
	return -INF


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
		# The hands go where they are put: this check places a hand's collider.
		_avatar.calibrate_arms = false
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
			if _phase_frame == SETTLE_FRAMES:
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
					_tail_rest_place = _bone_place(_reach_bone)
					_avatar.set_springs_enabled(false)
				_next("shake" if _phase == "still" else "shake, springs off")
		"shake", "shake, springs off":
			_pose(shaken)
			_moved[_phase] = maxf(_moved[_phase], _tail_in_head().distance_to(_tail_rest_in_head))
			if _phase_frame == 120:
				if _phase == "shake":
					_next("calm")
				else:
					_avatar.set_springs_enabled(true)
					_taper_left_hand(FAR_RADIUS_METRES)
					_avatar.model.set("disable_colliders", true)
					_next("taper, colliders off")
		"taper, colliders off", "taper", "taper, one radius":
			if _phase == "taper, colliders off":
				# The hand is steered until its collider's far end is where it is wanted, and then stays. The trunk turns
				# with the hand, and may take the tail along: the hand goes after the tail, and not where it once was.
				_tail_rest_place = _bone_place(_reach_bone)
				var bone: Transform3D = _updated[_avatar.skeleton.find_bone("LeftHand")]
				var far_end: Vector3 = bone * (_avatar.colliders[3].get("tail") as Vector3)
				if _phase_frame == 1:
					_left_hand = _tail_rest_place + Vector3(0.0, -0.1, 0.0)
				else:
					_left_hand += (_tail_rest_place + FAR_END_FROM_TAIL - far_end) * 0.2
			_pose(HEAD, _left_hand)
			if _phase_frame == 90:
				_from_collider[_phase] = _tail_from_left_hand()
				if _phase == "taper, colliders off":
					_avatar.model.set("disable_colliders", false)
					_next("taper")
				elif _phase == "taper":
					_taper_left_hand(-1.0)
					_next("taper, one radius")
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
	# The tail watched: the last joint of the first spring that has no centre, or of the first spring when all have
	# one. A spring with a centre swings against that node and not against the world, so shaking the whole person,
	# centre and all, rightly leaves it still. A spring names its joints root first; "" ends the list.
	var watched: Array = springs.filter(func(spring: Resource) -> bool:
		return String(spring.get("center_bone")).is_empty() and (spring.get("center_node") as NodePath).is_empty())
	for spring: Resource in watched if not watched.is_empty() else springs:
		var joints: PackedStringArray = spring.get("joint_nodes")
		var last := ""
		for joint in joints:
			if not joint.is_empty():
				last = joint
		if _tail_bone < 0 and not last.is_empty() and last != joints[0]:
			_tail_bone = skeleton.find_bone(last)
	var shoulder := skeleton.get_bone_global_rest(skeleton.find_bone("LeftUpperArm")).origin
	var longest := 0.0
	for spring: Resource in springs:
		var joints: PackedStringArray = spring.get("joint_nodes")
		for index in range(1, joints.size()):
			var bone := skeleton.find_bone(joints[index])
			var before := skeleton.find_bone(joints[index - 1])
			if bone < 0 or before < 0 or skeleton.get_bone_global_rest(bone).origin.distance_to(shoulder) > REACH_METRES:
				continue
			var length := skeleton.get_bone_global_rest(bone).origin.distance_to(skeleton.get_bone_global_rest(before).origin)
			if length > longest:
				longest = length
				_reach_bone = bone
				_reach_joint = before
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
	var inside: float = _from_collider["taper, colliders off"]
	var kept_out: float = _from_collider["taper"]
	var one_radius: float = _from_collider["taper, one radius"]
	_expect(inside < -0.01, "the collider check did not put the tail inside the tapered collider (%.1f mm)" % (inside * 1000.0))
	_expect(kept_out > OUTSIDE_METRES, "the tapered collider left the tail %.1f mm inside it" % (-kept_out * 1000.0))
	_expect(one_radius < -0.01, "the control: a collider of the narrow radius at both ends kept the tail out of the wide end (%.1f mm)" % (one_radius * 1000.0))
	print("AVATAR the tail against the left hand's tapered collider: %.1f mm with the colliders off, %.1f mm with them on; with the narrow radius at both ends %.1f mm -> %s" % [
			inside * 1000.0, kept_out * 1000.0, one_radius * 1000.0, "caught" if one_radius < -0.01 else "NOT CAUGHT"])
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

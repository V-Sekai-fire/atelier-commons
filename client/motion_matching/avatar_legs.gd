# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends Node3D
## The hips and legs of an avatar, of which nothing is tracked but the head: the wearer's own and everybody else's
## alike. Three steps, with plain data between them:
##   1. A motion matcher chooses a clip and a time in it (MatchedWalk) from where the head goes, which way it faces and
##      how low it is.
##   2. That is a body's pose (BodyPose): the clip's own, or what `body` makes of it.
##   3. The pose goes onto the avatar's bones: the feet are planted on the floor, the knees are solved for the avatar's
##      own legs, and the spine takes up what is between the hips and the neck. The neck, and all above it, stays.
## The matcher is V-Sekai-fire/interactor-motion-matching-guest, and it and the third step are native (native/); the
## library and the clips are built by `nix run .#client_motion_matching_write`. Without them the legs hang as they are.

const PoseModifier := preload("res://cube_sandbox/avatar_pose_modifier.gd")
const MatchedWalk := preload("matched_walk.gd")
const BodyPose := preload("body_pose.gd")
const LIBRARY := "res://motion_matching/built/motion_matching.gdextension"
const CLIPS := "res://motion_matching/built/walk.clips"
const DRIVE := "res://motion_matching/drive.yamlld"
const RANGES := "res://motion_matching/joint_ranges.yamlld"
## native/walking_legs.hpp Bone: a bone of the spine by its name, a bone of the legs by the part that drives it.
const BONES: PackedStringArray = ["Hips", "Spine", "Chest", "UpperChest", "Neck", "LeftLeg", "LeftShin", "LeftFoot", "LeftToeBase",
		"RightLeg", "RightShin", "RightFoot", "RightToeBase"]
enum { NEAR, MIDDLE, FAR }
## What the scoring weighs: the way to come and where it faces, the joints and their speeds, and how much better a pose
## has to be than the one that plays. The guest has 1, 1, 1, 1, 0.2; with that the feet jump at two thirds of the switches.
const WEIGHTS: PackedFloat64Array = [1.0, 1.0, 2.0, 2.0, 0.5]
const SPINE_FROM := 1
const SPINE_TO := 4
const NECK := 4
## Of the ankle's height: the part of a sole that is this near to its lowest point stands on the floor.
const SOLE_FLAT := 0.08
const FAULTS: PackedStringArray = ["hips without support", "legs cross", "hip out of range", "jump at a switch", "foot out of reach", "stepped sideways"]
const OPTIONAL: PackedStringArray = ["Chest", "UpperChest", "LeftToeBase", "RightToeBase"]


class Foot extends RefCounted:
	## The ankle, in the world.
	var place := Vector3.ZERO
	var turn := 0.0
	var planted := false
	## The part of the sole it stands on, or would.
	var sole := Vector3.ZERO
	## The step in which it last came down or let go, of the 64 a second that are counted from the world's moment 0.
	var turned_at := 0


static var _clip_names := PackedStringArray()

## Off, the feet are where the pose has them: a control.
var planting := true
## The person's number in the world, so that every viewer searches for them in the same steps; -1 when it is not known.
var number := -1
## Called with the MatchedWalk and the BodyFrame, it gives the BodyPose that the avatar takes instead of the clip's own,
## or null for the clip's.
var body := Callable()
var matched := MatchedWalk.new()
var feet: Array[Foot] = [Foot.new(), Foot.new()]
## By a knee that bends no further.
var pelvis_lift := 0.0
## The plain stand or its short steps are shown, for a person who stands still or a matched pose that was at fault.
var plain := true
## Seconds stood still, seconds matched, seconds plain while moving; how often that began, in all and by its FAULTS.
var counts := PackedFloat64Array()
## How long the last frame's steps took, but for the bones.
var microseconds := 0
## And how long the bones took.
var bones_microseconds := 0
var _hands: Array = [null, null]
var _avatar: Node3D
var _matcher: RefCounted
var _bones := PackedInt32Array()
var _fitted := PackedFloat64Array()


## Legs for p_avatar, or null when its model has none or the library is not there.
static func on(p_avatar: Node3D) -> Node3D:
	var legs: Node3D = (load("res://motion_matching/avatar_legs.gd") as GDScript).new()
	legs.name = "Legs"
	var problem: String = legs._rig(p_avatar)
	if not problem.is_empty():
		print("cube sandbox: the avatar's legs hang: %s" % problem)
		legs.free()
		return null
	p_avatar.add_child(legs)
	return legs


## Loads the library, and the clips once for the program. The problem, or nothing.
static func load_matcher() -> String:
	if not ClassDB.class_exists(&"MotionMatching"):
		if not FileAccess.file_exists(LIBRARY) and not ResourceLoader.exists(LIBRARY):
			return "%s is not built (nix run .#client_motion_matching_write)" % LIBRARY
		var loaded := GDExtensionManager.load_extension(LIBRARY)
		if loaded != GDExtensionManager.LOAD_STATUS_OK and loaded != GDExtensionManager.LOAD_STATUS_ALREADY_LOADED:
			return "%s does not load" % LIBRARY
	if not _clip_names.is_empty():
		return ""
	var matcher: RefCounted = ClassDB.instantiate(&"MotionMatching")
	var said: String = matcher.mm_load_clips(FileAccess.get_file_as_bytes(CLIPS))
	if said.begins_with("LOADED"):
		matcher.legs_weights(WEIGHTS[0], WEIGHTS[1], WEIGHTS[2], WEIGHTS[3], WEIGHTS[4])
		said = matcher.mm_bake()
	if not said.begins_with("BAKED"):
		return "%s: %s" % [CLIPS, said]
	for line: String in (matcher.mm_clips() as String).split("\n", false):
		_clip_names.append(line.get_slice(" ", 0))
	return ""


static func _rows(p_path: String) -> Array:
	return (JSON.parse_string(FileAccess.get_file_as_string(p_path)) as Dictionary).rows


static func _append_place(p_to: PackedFloat64Array, p_place: Transform3D) -> void:
	var turn := p_place.basis.orthonormalized()
	p_to.append_array([turn.x.x, turn.y.x, turn.z.x, turn.x.y, turn.y.y, turn.z.y, turn.x.z, turn.y.z, turn.z.z,
			p_place.origin.x, p_place.origin.y, p_place.origin.z])


## The vertices of p_avatar's feet and shoes, at rest in its skeleton: for each foot, by the bone that moves them.
static func shoe_points(p_avatar: Node3D) -> Array[Dictionary]:
	var skeleton: Skeleton3D = p_avatar.skeleton
	var points: Array[Dictionary] = [{}, {}]
	var side_of := {}
	for side in 2:
		var foot := skeleton.find_bone(["LeftFoot", "RightFoot"][side])
		for bone in skeleton.get_bone_count():
			var above := bone
			while above >= 0 and above != foot:
				above = skeleton.get_bone_parent(above)
			if above >= 0:
				side_of[bone] = side
	var reader: RefCounted = ClassDB.instantiate(&"MotionMatching")
	for shown: MeshInstance3D in p_avatar.model.find_children("*", "MeshInstance3D", true, false):
		if shown.skin == null or shown.mesh == null or shown.get_node_or_null(shown.skeleton) != skeleton:
			continue
		var bones := PackedInt32Array()
		var binds := PackedFloat64Array()
		for bind in shown.skin.get_bind_count():
			var bone := shown.skin.get_bind_bone(bind)
			if bone < 0 or not shown.skin.get_bind_name(bind).is_empty():
				bone = skeleton.find_bone(shown.skin.get_bind_name(bind))
			bones.append(bone)
			binds.append(float(side_of.has(bone)))
			var to := skeleton.get_bone_global_rest(bone) * shown.skin.get_bind_pose(bind) if bone >= 0 else Transform3D.IDENTITY
			binds.append_array([to.basis.x.x, to.basis.y.x, to.basis.z.x, to.basis.x.y, to.basis.y.y, to.basis.z.y, to.basis.x.z, to.basis.y.z, to.basis.z.z,
					to.origin.x, to.origin.y, to.origin.z])
		if not Array(bones).any(func(p_bone: int) -> bool: return side_of.has(p_bone)):
			continue
		for surface in shown.mesh.get_surface_count():
			var arrays := shown.mesh.surface_get_arrays(surface)
			if arrays[Mesh.ARRAY_BONES] == null or arrays[Mesh.ARRAY_WEIGHTS] == null:
				continue
			var found: PackedFloat64Array = reader.shoe_points((arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).to_byte_array(),
					PackedInt32Array(arrays[Mesh.ARRAY_BONES]), PackedFloat32Array(arrays[Mesh.ARRAY_WEIGHTS]), binds)
			for at in range(0, found.size(), 4):
				var bone := bones[int(found[at])]
				var of_side: Dictionary = points[side_of[bone]]
				if not of_side.has(bone):
					of_side[bone] = PackedVector3Array()
				of_side[bone].append(Vector3(found[at + 1], found[at + 2], found[at + 3]))
	return points


## For each foot, how far its ankle is over the sole and before the heel, how far the tip is before the toe joint, and 1 when
## the toes do not move the tip, by the mesh; all 0 when no mesh shows it.
func _soles() -> PackedFloat64Array:
	var skeleton: Skeleton3D = _avatar.skeleton
	var soles := PackedFloat64Array()
	var points := shoe_points(_avatar)
	for side in 2:
		var ankle := skeleton.get_bone_global_rest(skeleton.find_bone(["LeftFoot", "RightFoot"][side])).origin
		var low := INF
		for bone: int in points[side]:
			for point: Vector3 in points[side][bone]:
				low = minf(low, point.y)
		var back := INF
		var front := -INF
		var front_bone := -1
		for bone: int in points[side]:
			for point: Vector3 in points[side][bone]:
				if point.y < low + SOLE_FLAT * ankle.y:
					back = minf(back, point.z)
					if point.z > front:
						front = point.z
						front_bone = bone
		var known := low < ankle.y and back < ankle.z
		soles.append_array([ankle.y - low if known else 0.0, ankle.z - back if known else 0.0])
		var toe := skeleton.find_bone(["LeftToes", "RightToes"][side])
		var tipped := known and toe >= 0 and front > skeleton.get_bone_global_rest(toe).origin.z
		soles.append_array([front - skeleton.get_bone_global_rest(toe).origin.z if tipped else 0.0,
				float(tipped and front_bone != toe and skeleton.get_bone_parent(front_bone) != toe)])
	return soles


## p_rows: the drive table, or a control's.
func _rig(p_avatar: Node3D, p_rows: Array = []) -> String:
	var problem := load_matcher()
	if not problem.is_empty():
		return problem
	_avatar = p_avatar
	var skeleton: Skeleton3D = p_avatar.skeleton
	var driven := {}
	for row: Dictionary in (_rows(DRIVE) if p_rows.is_empty() else p_rows):
		driven[row.part] = row.bone
	var rest := PackedFloat64Array()
	_bones.clear()
	for index in BONES.size():
		var bone := skeleton.find_bone(BONES[index] if index >= SPINE_FROM and index <= SPINE_TO else driven.get(BONES[index], ""))
		if bone < 0 and not OPTIONAL.has(BONES[index]):
			return "the model has no bone for %s" % BONES[index]
		var parent := skeleton.get_bone_parent(bone) if bone >= 0 else -1
		var above := parent
		while above >= 0 and not _bones.has(above):
			above = skeleton.get_bone_parent(above)
		_bones.append(bone)
		rest.append(float(bone >= 0))
		_append_place(rest, skeleton.get_bone_global_rest(bone) if bone >= 0 else Transform3D.IDENTITY)
		rest.append(_bones.find(above) if above >= 0 else -1)
		_append_place(rest, skeleton.get_bone_global_rest(parent) if parent >= 0 else Transform3D.IDENTITY)
	var ranges := {}
	for row: Dictionary in _rows(RANGES):
		ranges[row.joint] = row
	rest.append_array([ranges.knee_angle.most, ranges.ankle_angle.most, -ranges.ankle_angle.least, ranges.mtp_angle.most])
	rest.append_array(_soles())
	for arm in 2:
		var side: String = ["Left", "Right"][arm]
		var joints: Array = ["UpperArm", "LowerArm", "Hand"].map(func(p_name: String) -> int: return skeleton.find_bone(side + p_name))
		if joints.min() < 0:
			rest.append_array([0.0, 0.0, 0.0, 0.0])
			continue
		var at: Array = joints.map(func(p_bone: int) -> Vector3: return skeleton.get_bone_global_rest(p_bone).origin)
		rest.append_array([at[0].x, at[0].y, at[0].z, at[0].distance_to(at[1]) + at[1].distance_to(at[2])])
	_matcher = ClassDB.instantiate(&"MotionMatching")
	var said: String = _matcher.legs_rest(rest)
	if said != "LEGS":
		return said
	# After the head is posed; the arms are solved on the spine as it then is, and the springs are stepped last.
	if skeleton.get_node_or_null("HipsAndLegs") == null:
		var poser: SkeletonModifier3D = PoseModifier.new()
		poser.name = "HipsAndLegs"
		poser.set("pose", _pose_bones)
		skeleton.add_child(poser)
		skeleton.move_child(poser, 1)
	return ""


## After avatar.gd follow() has put the body in its place: this frame's hips and legs. p_level: how much is done for them.
## NEAR searches ten times a second; MIDDLE every 0.4 s, and plays the clip on between; FAR never, everybody walks with
## one clip at their own speed. The feet are planted at each, and the stride goes on from one to another.
func step(p_frame: RefCounted, p_level := NEAR) -> void:
	var started := Time.get_ticks_usec()
	var skeleton: Skeleton3D = _avatar.skeleton
	var place := skeleton.global_transform
	var size := place.basis.get_scale().y
	var turn := place.basis * (1.0 / size)
	var head: Vector3 = p_frame.head.origin
	var shifted: Vector3 = p_frame.shifted if "shifted" in p_frame else Vector3.ZERO
	var moment: float = p_frame.moment if "moment" in p_frame else -1.0
	var answer: PackedFloat64Array = _matcher.legs_match(PackedFloat64Array([p_frame.delta, head.x, head.y, head.z, p_frame.facing + PI, p_frame.floor_height, float(p_frame.jumped),
			turn.x.x, turn.y.x, turn.z.x, turn.x.y, turn.y.y, turn.z.y, turn.x.z, turn.y.z, turn.z.z,
			place.origin.x, place.origin.y, place.origin.z, size, float(planting), float(p_level), shifted.x, shifted.y, shifted.z, moment, float(number)]))
	if answer.is_empty():
		return
	matched.clip = int(answer[0])
	matched.clip_seconds = answer[1]
	matched.switched = answer[2] != 0.0
	matched.origin = Vector3(answer[16], answer[17], answer[18])
	matched.yaw = answer[19]
	matched.mode = int(answer[20])
	matched.moving = answer[21] != 0.0
	matched.step_share = answer[23]
	var parts := PackedFloat64Array()
	# The pose is asked for as often as the legs take a step, 64 times a second, and not in every drawn frame.
	if body.is_valid() and answer[22] != 0.0:
		matched.clip_name = _clip_names[matched.clip]
		matched.size = answer[12]
		matched.clip_place = Transform3D(Basis(Vector3(answer[3], answer[6], answer[9]), Vector3(answer[4], answer[7], answer[10]),
				Vector3(answer[5], answer[8], answer[11])) * answer[12], Vector3(answer[13], answer[14], answer[15]))
		var made: RefCounted = body.call(matched, p_frame)
		if made != null:
			parts = made.numbers()
	_fitted = _matcher.legs_fit(parts)
	var at := BONES.size() * 12
	for foot in feet:
		foot.place = Vector3(_fitted[at], _fitted[at + 1], _fitted[at + 2])
		foot.turn = _fitted[at + 3]
		foot.planted = _fitted[at + 4] != 0.0
		foot.sole = Vector3(_fitted[at + 5], _fitted[at + 6], _fitted[at + 7])
		foot.turned_at = int(_fitted[at + 8])
		at += 9
	for arm in 2:
		_hands[arm] = null if _fitted[at] == 0.0 else Transform3D(Basis(Vector3(_fitted[at + 1], _fitted[at + 4], _fitted[at + 7]),
				Vector3(_fitted[at + 2], _fitted[at + 5], _fitted[at + 8]), Vector3(_fitted[at + 3], _fitted[at + 6], _fitted[at + 9])),
				Vector3(_fitted[at + 10], _fitted[at + 11], _fitted[at + 12]))
		at += 13
	pelvis_lift = _fitted[at]
	plain = _fitted[at + 1] != 0.0
	counts = _fitted.slice(at + 2)
	microseconds = Time.get_ticks_usec() - started


## Where a hand hangs that nobody tracks, 0 the left and 1 the right: beside the thigh, and ahead with the foot of the other
## side, by where the feet are drawn. The wrist, as this avatar's own arm reaches it, about the floor under the head, turned as
## the head faces with -Z ahead. A hand that hangs has its own -Z down and its thumb, +Y, ahead. Null without arms.
func hand_of_walk(p_arm: int) -> Variant:
	return _hands[p_arm]


## The clip's name, for a line of text.
func clip_name() -> String:
	return "" if matched.clip < 0 else _clip_names[matched.clip]


func _pose_bones() -> void:
	if _fitted.is_empty():
		return
	var started := Time.get_ticks_usec()
	var skeleton: Skeleton3D = _avatar.skeleton
	for index in _bones.size():
		if _bones[index] < 0:
			continue
		var at := index * 12
		skeleton.set_bone_pose(_bones[index], Transform3D(Basis(Vector3(_fitted[at], _fitted[at + 3], _fitted[at + 6]),
				Vector3(_fitted[at + 1], _fitted[at + 4], _fitted[at + 7]), Vector3(_fitted[at + 2], _fitted[at + 5], _fitted[at + 8])),
				Vector3(_fitted[at + 9], _fitted[at + 10], _fitted[at + 11])))
	bones_microseconds = Time.get_ticks_usec() - started

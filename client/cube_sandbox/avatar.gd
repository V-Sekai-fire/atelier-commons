# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends Node3D
## One VRM on the person, loaded from a file when the client runs (V-Sekai-fire/godot-vrm, addons/vrm, with its
## MToon shaders at addons/Godot-MToon-Shader, whose path the materials name). The avatar is sized to the person,
## stands under their head and turns its head with theirs, and the model's spring bones are stepped by the addon.
## Each arm reaches for its tracked hand through the engine's two-bone solver, and the feet stay on the floor
## (foot_planting.gd). It is made here from the parts tracked: nothing about it is sent.

## The add-on's readers: of VRM 0.x, and of VRM 1.0 in the order the add-on's own editor plugin registers them. The
## client only reads VRM. The scene a file becomes is where everything the client adds lives (springs, the wearer's
## colliders, the layers that hide the wearer's head), and no scene is written back to VRM.
const VRM_EXTENSION := "res://addons/vrm/vrm_extension.gd"
const VRM_1_EXTENSIONS: Array[String] = [
	"res://addons/vrm/1.0/VRMC_vrm.gd", "res://addons/vrm/1.0/VRMC_node_constraint.gd", "res://addons/vrm/1.0/VRMC_springBone.gd",
	"res://addons/vrm/1.0/VRMC_materials_hdr_emissiveMultiplier.gd", "res://addons/vrm/1.0/VRMC_materials_mtoon.gd",
]
## EditorSceneFormatImporter's flags, which the add-on's editor importer passes and a run outside the editor cannot
## name: generate tangents, which meshes with blend shapes need, and named skin binds.
const IMPORT_GENERATE_TANGENTS := 8
const IMPORT_USE_NAMED_SKIN_BINDS := 16
const AvatarCache := preload("avatar_cache.gd")
const AvatarRecipe := preload("avatar_recipe.gd")
const ArmCalibration := preload("arm_calibration.gd")
const BodyFrame := preload("body_frame.gd")
## What moves the pelvis and the legs: static on(avatar) -> Node3D or null, and step(BodyFrame).
const Legs := preload("foot_planting.gd")
const PeerSprings := preload("peer_springs.gd")
const HANGING_HAIR := "res://avbd_hair/hanging_hair.gd"
const HEAD_BONE := "Head"
const HAND_BONES: Array[String] = ["LeftHand", "RightHand"]
const ARM_BONES: Array = [["LeftUpperArm", "LeftLowerArm", "LeftHand"], ["RightUpperArm", "RightLowerArm", "RightHand"]]
## Where each elbow is drawn toward, from its shoulder, in the model's own frame (it faces +Z): down and back.
const ELBOW_POLE := Vector3(0.0, -0.35, -0.45)
## A VRM faces +Z and a person faces -Z.
const FACING := Basis(Vector3.UP, PI)
## The wearer's own avatar is made twice over by the addon: its meshes as they are, for anyone looking at the
## wearer, and copies with the head, face and hair taken out, for the wearer's own eyes, plus a copy that only
## casts the head's shadow (the addon's BothLayersWithShadow, 4). The two are told apart by render layer: layer 11
## for the wearer's eyes and layer 12 for everyone else's. The client draws everything else on layer 1.
const HEAD_WHOLE := 0
const HEAD_HIDDEN_FROM_WEARER := 4
const FIRST_PERSON_LAYERS := 1 << 10
const THIRD_PERSON_LAYERS := 1 << 11
## SkeletonModifier3D.SECONDARY_DIRECTION_CUSTOM.
const SECONDARY_DIRECTION_CUSTOM := 7
## The radius of the collider on each part, as a share of the person's stature. They are the means of the radii of
## the head, upper arm, forearm and hand in the sample output of a generator of capsules for a parametric body 1.99 m
## tall (commit e03107aeb429fd7e3558a2423585a6290fe56c13 of its repository). That output tapers each bone by 5 mm one
## way in one of its segments and the other way in the next, on every bone alike, so no direction of taper can be
## read from it and each collider here has one radius.
const COLLIDER_RADII := { head = 0.0515, upper_arm = 0.033, forearm = 0.026, hand = 0.019 }
## The head's collider runs this far up from the head bone, and a hand's this far on from the wrist, as shares of
## stature.
const HEAD_COLLIDER_FROM := 0.03
const HEAD_COLLIDER_TO := 0.07
const HAND_COLLIDER_LENGTH := 0.06
## The trunk is not turned by a head that looks aside: it stays with the hands, and the head turns it only past
## NECK_TURN_MOST. Hands this far before the head say which way the trunk faces; without them it comes round to where
## the head looks, slowly for somebody who stands and sooner for one who walks.
const NECK_TURN_MOST := deg_to_rad(40.0)
const HANDS_BEFORE_METRES := 0.12
const TRUNK_WITH_HANDS_SECONDS := 0.25
const TRUNK_WALKING_SECONDS := 0.4
const TRUNK_STANDING_SECONDS := 1.5
const TRUNK_WALKS := 0.4
const FINGERS: Array[String] = ["Index", "Middle", "Ring", "Little"]
const FINGER_JOINTS: Array[String] = ["Proximal", "Intermediate", "Distal"]
const FINGER_CLOSED := deg_to_rad(22.0)
const FINGER_CLOSED_MORE := deg_to_rad(5.0)
const FINGERS_CLOSE_SECONDS := 0.4
const TaperedCollider := preload("tapered_collider.gd")
const SpringChains := preload("spring_chains.gd")
const VRM_COLLIDER_GROUP := "res://addons/vrm/vrm_collider_group.gd"
## The engine setting that blends overlapping alpha-blended surfaces (hair cards) whatever their order. A later
## engine build has it; the client turns it on where it exists.
const TRANSPARENCY_SETTING := "rendering/oit/enabled"

var model: Node3D
var skeleton: Skeleton3D
## The addon's spring bone node (vrm_secondary.gd), or null for a model with no springs.
var secondary: Node3D
## The stepper of its springs: spring_chains.gd; on other people's avatars where that is missing the engine's own
## (peer_springs.gd); or null where the addon's is at work.
var springs: SkeletonModifier3D
## Off, spring_chains.gd is left out: for the checks of the steppers that take its place.
static var own_stepper := true
## What the recipe added to the model on loading, or empty.
var recipe := {}
## Nodes at the tracked hands, which the arms reach for: left, right.
var hand_targets: Array[Node3D] = []
## The person's arm lengths, found as they move (arm_calibration.gd), and whether hands are carried over by them to
## this avatar's own arms. Off, the avatar's hand goes where the person's is, and its arm is straight too early or
## too late when their proportions differ.
var calibration := ArmCalibration.new()
var calibrate_arms := true
## The colliders the model's springs meet on the wearer's own head and arms, as the add-on's collider resources:
## the head, then the upper arm, the forearm and the hand of the left arm and of the right.
var colliders: Array[Resource] = []
## How far the one who looks at this avatar is, or 0 for the wearer's own: set by whoever draws it, before follow().
var viewer_metres := 0.0
## How far a correction moved the head since the last follow(): set likewise (body_frame.gd shifted).
var shifted := Vector3.ZERO
## Which hands nobody tracks, left and right: set likewise. Their fingers close loosely.
var hands_at_rest: Array = [false, false]
var _closed: Array[float] = [0.0, 0.0]
var _fingers: Array = [[], []] # for each hand, [bone, its rest, the axis it closes about in its own frame, how far]
## The pelvis and the legs, or null for a model without legs.
var legs: Node3D
var frame := BodyFrame.new()
var _followed_usec := 0
## Where each tracked hand really is, as of the last follow; null while it is not tracked.
var _real_hands: Array = [null, null]
var _head_rest := Vector3.ZERO
var _size := 0.0
var _head_turn := Basis.IDENTITY
var _head_seen := false
var _stands_anew := false
var _trunk := 0.0
var _trunk_known := false


## The scene of a .vrm file, VRM 0.x or VRM 1.0, or null. p_head_hiding is the addon's vrm_constants.HeadHidingSetting;
## without it the addon makes the whole model, for a third person to look at. p_readers: the readers of VRM 1.0 to
## use; none is how the client read files before, a control.
static func load_model(p_path: String, p_head_hiding := HEAD_WHOLE, p_readers := VRM_1_EXTENSIONS) -> Node3D:
	var document := GLTFDocument.new()
	# The add-on's readers work on the meshes as the engine first makes them. Outside the editor the engine has a
	# reader of its own that turns those into the meshes a scene is drawn from, and every reader after it finds the
	# first kind gone. So each of these is put first, ahead of it: the last put first runs first, hence the order.
	var readers: Array[GLTFDocumentExtension] = []
	for index in range(p_readers.size() - 1, -1, -1):
		readers.append((load(p_readers[index]) as GDScript).new())
		document.register_gltf_document_extension(readers[readers.size() - 1], true)
	var extension: GLTFDocumentExtension = (load(VRM_EXTENSION) as GDScript).new()
	document.register_gltf_document_extension(extension, true)
	var state := GLTFState.new()
	if p_head_hiding != HEAD_WHOLE:
		state.set_additional_data(&"vrm/head_hiding_method", p_head_hiding)
		state.set_additional_data(&"vrm/first_person_layers", FIRST_PERSON_LAYERS)
		state.set_additional_data(&"vrm/third_person_layers", THIRD_PERSON_LAYERS)
	var scene: Node3D = null
	if document.append_from_file(p_path, state, IMPORT_GENERATE_TANGENTS | IMPORT_USE_NAMED_SKIN_BINDS) == OK:
		scene = document.generate_scene(state) as Node3D
	document.unregister_gltf_document_extension(extension)
	for reader in readers:
		document.unregister_gltf_document_extension(reader)
	return scene


## path -> the scene of a file, for bodies made more than once. Reading a file takes seconds, in which nothing is
## drawn, and people come while somebody is in a headset.
static var _kept := {}


## Reads p_path now, so that the next whole-headed body of it is made in a few milliseconds.
static func keep_model(p_path: String) -> void:
	if _kept.has(p_path):
		return
	var scene := load_model(p_path)
	if scene == null:
		return
	for node in scene.find_children("*", "", true, false):
		node.owner = scene
	# The springs and their colliders are changed for each body, so each body has its own.
	var secondary := scene.find_child("secondary", true, false)
	var springs: Variant = secondary.get("spring_bones") if secondary != null else null
	for spring: Resource in (springs if springs != null else []):
		spring.resource_local_to_scene = true
		for group: Resource in spring.get("collider_groups"):
			group.resource_local_to_scene = true
			for collider: Resource in group.get("colliders"):
				collider.resource_local_to_scene = true
	var packed := PackedScene.new()
	if packed.pack(scene) == OK:
		_kept[p_path] = packed
	scene.free()


## One more whole-headed body of a kept file, posed and followed by nothing, or null.
static func kept(p_path: String) -> Node3D:
	return (_kept[p_path] as PackedScene).instantiate() if _kept.has(p_path) else null


## What a camera at the wearer's eyes draws: everything but the meshes made for others to look at.
static func eye_cull_mask(p_mask: int) -> int:
	return p_mask & ~THIRD_PERSON_LAYERS


## What any other camera draws (a spectator's, a mirror's): everything but the meshes made for the wearer's eyes.
static func spectator_cull_mask(p_mask: int) -> int:
	return p_mask & ~FIRST_PERSON_LAYERS


## Turns order-independent transparency on where the engine has it. False where it has not.
static func use_order_independent_transparency() -> bool:
	if not ProjectSettings.has_setting(TRANSPARENCY_SETTING):
		return false
	ProjectSettings.set_setting(TRANSPARENCY_SETTING, true)
	return true


## Loads the avatar and rigs it to follow a person. False, with the reason printed, when the file is no humanoid.
## p_head_hiding: HEAD_HIDDEN_FROM_WEARER for the avatar the person at this client wears.
## p_engine_springs: step the springs by the engine's simulator.
func setup(p_path: String, p_head_hiding := HEAD_HIDDEN_FROM_WEARER, p_engine_springs := false) -> bool:
	model = (_kept[p_path] as PackedScene).instantiate() if p_head_hiding == HEAD_WHOLE and _kept.has(p_path) \
			else load_model(p_path, p_head_hiding)
	if model == null:
		print("cube sandbox: cannot load the avatar %s" % p_path)
		return false
	name = "Avatar"
	use_order_independent_transparency()
	skeleton = model.find_child("GeneralSkeleton", true, false) as Skeleton3D
	secondary = model.find_child("secondary", true, false) as Node3D
	# Mire's own file has chains and no springs: the client adds them as it loads it (avatar_recipe.gd).
	if skeleton != null and p_path == AvatarCache.mire_path():
		recipe = AvatarRecipe.apply(model, skeleton, secondary)
	add_child(model)
	if skeleton == null or skeleton.find_bone(HEAD_BONE) < 0 or skeleton.find_bone(HAND_BONES[0]) < 0 \
			or skeleton.find_bone(HAND_BONES[1]) < 0:
		print("cube sandbox: the avatar %s has no humanoid head and hands" % p_path)
		model.queue_free()
		model = null
		return false
	# The importer leaves the skeleton's bones in place but its record of where they are in the skeleton out of date
	# (every bone turned as if it had no rest), and a bone posed later is then placed from a wrong parent. Setting
	# each pose again makes the skeleton work them out afresh.
	for bone in skeleton.get_bone_count():
		skeleton.set_bone_pose(bone, skeleton.get_bone_pose(bone))
	skeleton.force_update_all_bone_transforms()
	_head_rest = skeleton.get_bone_global_rest(skeleton.find_bone(HEAD_BONE)).origin
	# The head is posed by the skeleton's first modifier: before the springs are stepped, and when bone poses hold.
	var poser: SkeletonModifier3D = (load("res://cube_sandbox/avatar_pose_modifier.gd") as GDScript).new()
	poser.name = "PersonPose"
	poser.set("pose", _pose_skeleton)
	skeleton.add_child(poser)
	skeleton.move_child(poser, 0)
	_reach_with_arms()
	_find_fingers()
	frame.skeleton = skeleton
	legs = Legs.on(self)
	# Hair of strands, where the client carries it. It goes after all that poses the skeleton but the springs.
	if ResourceLoader.exists(HANGING_HAIR):
		(load(HANGING_HAIR) as GDScript).call("wear", self, p_path, p_head_hiding != HEAD_WHOLE)
	if own_stepper:
		springs = SpringChains.on(self)
	if springs == null and p_engine_springs:
		springs = PeerSprings.on(self)
	return true


## Where the left hand of somebody who stands at ease is, from the head, over the head's height from the floor: below the
## shoulder and a little out, the elbow bent by some twenty degrees. Of a body that looks along -Z.
func hand_at_side() -> Vector3:
	var upper := skeleton.get_bone_global_rest(skeleton.find_bone(ARM_BONES[0][0])).origin
	var lower := skeleton.get_bone_global_rest(skeleton.find_bone(ARM_BONES[0][1])).origin
	var hand := skeleton.get_bone_global_rest(skeleton.find_bone(ARM_BONES[0][2])).origin
	var arm := upper.distance_to(lower) + lower.distance_to(hand)
	return Vector3(-absf(upper.x - _head_rest.x) - 0.12 * arm, upper.y - 0.98 * arm - _head_rest.y, -0.08 * arm) / _head_rest.y


## The engine's TwoBoneIK3D solves each arm, from the upper arm to the hand, so that the hand is at its target. It
## does nothing for a chain that has no pole node, so each arm has one: a node the elbow is drawn toward.
func _reach_with_arms() -> void:
	if not ClassDB.class_exists(&"TwoBoneIK3D"):
		print("cube sandbox: this engine has no TwoBoneIK3D; the avatar's arms stay at rest")
		return
	var solver: SkeletonModifier3D = ClassDB.instantiate(&"TwoBoneIK3D")
	solver.name = "Arms"
	skeleton.add_child(solver)
	# After the head is posed, before the springs are stepped.
	skeleton.move_child(solver, 1)
	solver.call("set_setting_count", 2)
	for arm in 2:
		var target := Node3D.new()
		target.name = "%sTarget" % HAND_BONES[arm]
		target.top_level = true
		add_child(target)
		hand_targets.append(target)
		var pole := Node3D.new()
		pole.name = "%sElbowPole" % HAND_BONES[arm]
		skeleton.add_child(pole)
		var upper := skeleton.find_bone(ARM_BONES[arm][0])
		var lower := skeleton.find_bone(ARM_BONES[arm][1])
		pole.position = skeleton.get_bone_global_rest(upper).origin + ELBOW_POLE
		solver.call("set_root_bone_name", arm, ARM_BONES[arm][0])
		solver.call("set_middle_bone_name", arm, ARM_BONES[arm][1])
		solver.call("set_end_bone_name", arm, ARM_BONES[arm][2])
		solver.call("set_target_node", arm, solver.get_path_to(target))
		solver.call("set_pole_node", arm, solver.get_path_to(pole))
		# The side of the forearm that faces the pole: the model's back, in the forearm's own frame, squared to the
		# bone. Taken from the skeleton, since models do not agree on their bones' axes.
		var forearm := skeleton.get_bone_global_rest(lower).basis.orthonormalized()
		var along := (forearm.inverse() * (skeleton.get_bone_global_rest(skeleton.find_bone(ARM_BONES[arm][2])).origin
				- skeleton.get_bone_global_rest(lower).origin)).normalized()
		var back := forearm.inverse() * Vector3.FORWARD
		back = (back - along * back.dot(along)).normalized()
		solver.call("set_pole_direction", arm, SECONDARY_DIRECTION_CUSTOM)
		solver.call("set_pole_direction_vector", arm, back)


## The head bone takes the head's turn: run by the skeleton's first modifier.
func _pose_skeleton() -> void:
	if not _head_seen:
		return
	var bone := skeleton.find_bone(HEAD_BONE)
	var parent_turn := (skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.get_bone_parent(bone))).basis.orthonormalized()
	skeleton.set_bone_pose_rotation(bone, (parent_turn.inverse() * _head_turn).get_rotation_quaternion())


## One capsule on a bone, from p_from to p_to in the skeleton's space at rest, of p_radius_metres.
func _capsule_on(p_bone: String, p_from: Vector3, p_to: Vector3, p_radius_metres: float) -> Resource:
	var into_bone := skeleton.get_bone_global_rest(skeleton.find_bone(p_bone)).affine_inverse()
	var capsule: Resource = TaperedCollider.new()
	capsule.resource_name = p_bone
	capsule.set("bone", p_bone)
	capsule.set("is_capsule", true)
	capsule.set("offset", into_bone * p_from)
	capsule.set("tail", into_bone * p_to)
	# The skeleton is scaled with the model: a length in it is a length in the world over the avatar's size.
	capsule.set("radius", p_radius_metres / _size)
	return capsule


## Gives every spring of the model the wearer's head and arms to collide with: capsules sized from the person's
## stature (COLLIDER_RADII), in one group. Called once, when the stature is first known. A file that brings colliders of
## its own says with them what its springs meet, and gets none.
func _add_colliders() -> void:
	if secondary == null or secondary.get("spring_bones") == null or skeleton.find_bone(HEAD_BONE) < 0 or SpringChains.has_colliders(secondary):
		return
	var stature: float = calibration.stature
	var head := skeleton.get_bone_global_rest(skeleton.find_bone(HEAD_BONE)).origin
	colliders.append(_capsule_on(HEAD_BONE, head + Vector3.UP * HEAD_COLLIDER_FROM * stature / _size,
			head + Vector3.UP * HEAD_COLLIDER_TO * stature / _size, COLLIDER_RADII.head * stature))
	for arm in 2:
		var upper := skeleton.get_bone_global_rest(skeleton.find_bone(ARM_BONES[arm][0])).origin
		var lower := skeleton.get_bone_global_rest(skeleton.find_bone(ARM_BONES[arm][1])).origin
		var hand := skeleton.get_bone_global_rest(skeleton.find_bone(ARM_BONES[arm][2])).origin
		colliders.append(_capsule_on(ARM_BONES[arm][0], upper, lower, COLLIDER_RADII.upper_arm * stature))
		colliders.append(_capsule_on(ARM_BONES[arm][1], lower, hand, COLLIDER_RADII.forearm * stature))
		colliders.append(_capsule_on(ARM_BONES[arm][2], hand,
				hand + (hand - lower).normalized() * HAND_COLLIDER_LENGTH * stature / _size, COLLIDER_RADII.hand * stature))
	var group: Resource = (load(VRM_COLLIDER_GROUP) as GDScript).new()
	group.resource_name = "Wearer"
	var listed: Array = group.get("colliders")
	for capsule in colliders:
		listed.append(capsule)
	for spring: Resource in secondary.get("spring_bones"):
		var groups: Array = spring.get("collider_groups")
		groups.append(group)
	springs_changed()


## Makes this avatar ready for another person: it is sized to them when their head is first seen.
func renew() -> void:
	_size = 0.0
	_head_seen = false
	_followed_usec = 0
	_real_hands = [null, null]
	calibration = ArmCalibration.new()
	_trunk_known = false
	if springs != null and springs.has_method(&"reset"):
		springs.call("reset")


## To be called when a spring or a collider of the model was changed: it is read again.
func springs_changed() -> void:
	if springs == null:
		if secondary != null:
			# The add-on builds its colliders again, and with them its skeleton modifier.
			secondary.set("colliders_changed", true)
	elif springs.has_method(&"build"):
		springs.call("build")
	else:
		if springs.get("setting_count") != secondary.get("spring_bones").size():
			springs.free()
			springs = PeerSprings.on(self)
		if springs != null:
			PeerSprings.collide(self, springs, _size if _size > 0.0 else 1.0)


## Steps the model's spring bones, or leaves them where they are.
func set_springs_enabled(p_enabled: bool) -> void:
	if springs != null:
		springs.active = p_enabled
		return
	var stepper: Node = secondary.get("internal_modifier_node") if secondary != null else null
	if stepper != null:
		stepper.set("active", p_enabled)


## Puts the avatar on the person: p_parts are the head, the left hand and the right hand (pose_source.gd Part), and
## p_floor_height is where the person's floor is. p_delta: the seconds since the last time, or by the clock.
func follow(p_parts: Array, p_floor_height := 0.0, p_delta := -1.0) -> void:
	if model == null:
		return
	var head: RefCounted = p_parts[0]
	if not head.valid:
		return
	# The avatar is sized once, to the person: its head at rest is as high as theirs when first seen.
	if _size == 0.0:
		_size = clampf((head.pose.origin.y - p_floor_height) / _head_rest.y, 0.25, 4.0)
		_stands_anew = true
		if springs != null:
			springs_changed()
	var now := Time.get_ticks_usec()
	var passed := p_delta if p_delta >= 0.0 else (0.0 if _followed_usec == 0 else (now - _followed_usec) / 1e6)
	# The body stands under the head; the head bone takes the head's whole turn.
	_turn_trunk(p_parts, passed)
	var turn := Basis(Vector3.UP, _trunk) * FACING
	model.global_transform = Transform3D(turn.scaled(Vector3.ONE * _size), head.pose.origin - turn * (_head_rest * _size))
	_head_turn = head.pose.basis.orthonormalized() * FACING
	_head_seen = true
	var hands: Array = [null, null]
	for arm in 2:
		if p_parts[arm + 1].valid:
			hands[arm] = (p_parts[arm + 1].pose as Transform3D).origin
	calibration.update(passed, head.pose, hands, p_floor_height)
	_followed_usec = now
	frame.advance(passed, Vector3(head.pose.origin.x, p_floor_height, head.pose.origin.z), head.pose, shifted)
	shifted = Vector3.ZERO
	_close_fingers(passed)
	frame.facing = _trunk
	if legs != null:
		legs.step(frame)
	if colliders.is_empty() and calibration.stature > 0.0:
		_add_colliders()
		_stands_anew = true
	# Somebody who is new here, or was moved, stood somewhere else before: the springs do not swing over from there.
	if springs != null and (_stands_anew or frame.jumped):
		springs.call("reset")
	_stands_anew = false
	for arm in hand_targets.size():
		if not p_parts[arm + 1].valid:
			continue
		var target: Transform3D = p_parts[arm + 1].pose
		if calibrate_arms:
			var upper := skeleton.get_bone_global_rest(skeleton.find_bone(ARM_BONES[arm][0])).origin
			var lower := skeleton.get_bone_global_rest(skeleton.find_bone(ARM_BONES[arm][1])).origin
			var hand := skeleton.get_bone_global_rest(skeleton.find_bone(ARM_BONES[arm][2])).origin
			target.origin = calibration.carried_over(arm, target.origin, skeleton.global_transform * upper,
					(upper.distance_to(lower) + lower.distance_to(hand)) * _size)
		hand_targets[arm].global_transform = target
		_real_hands[arm] = (p_parts[arm + 1].pose as Transform3D).origin


## The fingers of a hand that hangs are half closed, the little one most. Every finger's axis is taken from the skeleton
## at rest, where the palms look down, since models do not agree on their bones' axes.
func _find_fingers() -> void:
	for arm in 2:
		for finger in FINGERS.size():
			for joint in FINGER_JOINTS.size():
				var bone := skeleton.find_bone(["Left", "Right"][arm] + FINGERS[finger] + FINGER_JOINTS[joint])
				var tip := skeleton.find_bone(["Left", "Right"][arm] + FINGERS[finger] + FINGER_JOINTS[mini(joint + 1, 2)])
				if joint == 2:
					bone = tip
					tip = skeleton.get_bone_parent(bone) if bone >= 0 else -1
				if bone < 0 or tip < 0:
					continue
				var rest := skeleton.get_bone_global_rest(bone)
				var along := (skeleton.get_bone_global_rest(tip).origin - rest.origin) * (-1.0 if joint == 2 else 1.0)
				var axis := along.cross(Vector3.DOWN)
				if axis.length() < 1e-5:
					continue
				_fingers[arm].append([bone, skeleton.get_bone_rest(bone).basis.get_rotation_quaternion(),
						(rest.basis.orthonormalized().inverse() * axis).normalized(), FINGER_CLOSED + finger * FINGER_CLOSED_MORE])


func _close_fingers(p_passed: float) -> void:
	for arm in 2:
		var toward := 1.0 if hands_at_rest[arm] else 0.0
		if _closed[arm] == toward:
			continue
		_closed[arm] = toward if p_passed <= 0.0 else move_toward(_closed[arm], toward, p_passed / FINGERS_CLOSE_SECONDS)
		for finger: Array in _fingers[arm]:
			skeleton.set_bone_pose_rotation(finger[0], finger[1] * Quaternion(finger[2], finger[3] * smoothstep(0.0, 1.0, _closed[arm])))


## Which way the trunk faces, about +Y, p_passed seconds on.
func _turn_trunk(p_parts: Array, p_passed: float) -> void:
	var head: Transform3D = p_parts[0].pose
	var looks := atan2(head.basis.z.x, head.basis.z.z)
	if _stands_anew or frame.jumped or not _trunk_known:
		_trunk = looks
		_trunk_known = true
	var toward := looks
	var seconds := TRUNK_WALKING_SECONDS if Vector2(frame.velocity.x, frame.velocity.z).length() > TRUNK_WALKS else TRUNK_STANDING_SECONDS
	if p_parts[1].valid and p_parts[2].valid:
		var between: Vector3 = ((p_parts[1].pose as Transform3D).origin + (p_parts[2].pose as Transform3D).origin) / 2.0 - head.origin
		if Vector2(between.x, between.z).length() > HANDS_BEFORE_METRES:
			toward = looks + clampf(angle_difference(looks, atan2(-between.x, -between.z)), -NECK_TURN_MOST, NECK_TURN_MOST)
			seconds = TRUNK_WITH_HANDS_SECONDS
	_trunk = lerp_angle(_trunk, toward, 1.0 - exp(-p_passed / seconds))
	_trunk = looks + clampf(angle_difference(looks, _trunk), -NECK_TURN_MOST, NECK_TURN_MOST)


## Where a thing held in a hand is drawn for the wearer. The avatar's hand is not where the person's is when their
## arms are of other lengths (calibrate_arms), and a thing drawn at its true place would float beside the avatar's
## hand. So it is drawn as far from the avatar's hand as it truly is from the person's. Only the drawing moves:
## what is sent to the authority, and so what everyone else sees and where the thing is put down, is the true place.
func in_avatar_hand(p_arm: int, p_place: Vector3) -> Vector3:
	if model == null or not calibrate_arms or p_arm >= hand_targets.size() or _real_hands[p_arm] == null:
		return p_place
	return p_place + hand_targets[p_arm].global_position - (_real_hands[p_arm] as Vector3)


## The avatar's materials and how each is blended: "mix" materials are the ones order-independent transparency
## takes; "scissor" and "opaque" ones are not blended at all. As [name, kind].
func material_blends() -> Array:
	var blends: Array = []
	if model == null:
		return blends
	for instance: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for surface in instance.mesh.get_surface_count():
			var material := instance.get_active_material(surface)
			var kind := "opaque"
			if material is ShaderMaterial and (material as ShaderMaterial).shader != null:
				var shader := (material as ShaderMaterial).shader.resource_path.get_file()
				kind = "scissor" if shader.contains("cutout") else ("mix" if shader.contains("trans") else "opaque")
			elif material is BaseMaterial3D:
				var base := material as BaseMaterial3D
				if base.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA:
					kind = "mix" if base.blend_mode == BaseMaterial3D.BLEND_MODE_MIX else "other blend"
				elif base.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
					kind = "scissor"
			blends.append([material.resource_name if material != null else "", kind])
	return blends

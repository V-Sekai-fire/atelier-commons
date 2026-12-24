# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## A standard VRM 1.0 file becomes a scene, outside the editor, with no server, no window and no OpenXR. Run, in
## client/:  godot --headless --path . --script res://tests/cube_sandbox/avatar_vrm1_ingest.gd [-- --avatar=PATH]
## The file is Seed-san, the VRM consortium's sample (tools/fetch_vrm1_samples.gd), or the one named. What the
## scene must hold is taken from the file's own JSON, read here without the add-on:
##   structure     the model's name; a skeleton with the humanoid's head, hips and hands; as many spring bones as
##                 the file's springs that have joints; as many colliders as the file's, as many of them capsules,
##                 and the same radii
##   expressions   an animation for every expression the file presets; and for blink, aa and happy, played to its
##                 end, each blend shape the file binds is at the file's weight on the mesh, where it was 0 before
##   constraints   as many as the file's; and the first rotation or roll constraint acts: its source bone turned
##                 by half a radian (about the roll's axis, for a roll), its target bone turns by the constraint's
##                 weight of that
##   first person  loaded for the wearer, every mesh the file marks thirdPersonOnly is off the wearer's layers and
##                 on a spectator's, and every mesh it marks both is on both
##   colliders     one of the file's own colliders, moved in the scene onto the resting tail of a spring that
##                 collides with it, pushes the tail out to its radius
## Controls: read as the client read files before, with the add-on's VRM 0.x reader alone, the same file gives
## none of the structure; read with the VRM 1.0 readers after the engine's own, as they are registered without
## care, it gets fewer animations for the expressions, or animations with fewer tracks; with the constraints' weights at zero the target does not turn;
## with the add-on's colliders disabled the tail stays where it rests.
## Nothing is written: the collider is moved in the scene, and the scene is thrown away.

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const SkeletonProbe := preload("res://cube_sandbox/skeleton_probe.gd")
const CHECKED_EXPRESSIONS: Array[String] = ["blink", "aa", "happy"]
const TURN_RADIANS := 0.5
const COLLIDER_RADIUS_METRES := 0.05
## The add-on's BoneNodeConstraint.ConstraintType.ROLL and ROTATION.
const ROLL_CONSTRAINT := 2
const ROTATION_CONSTRAINT := 3

var _path := ""
var _json := {}
var _wanted := {}
var _scene: Node3D
var _skeleton: Skeleton3D
var _probe: SkeletonModifier3D
var _poses: Array[Transform3D] = []
var _frames := 0
var _problems := PackedStringArray()
var _report := PackedStringArray()
var _constraint: Resource
var _target_turned := 0.0
var _spring: Resource
var _collider: Resource
var _tail_bone := -1
var _tail_rest := Vector3.ZERO
var _collider_centre := Vector3.ZERO
var _from_collider := {}


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--avatar="):
			_path = argument.trim_prefix("--avatar=")
	if _path.is_empty():
		_path = AvatarCache.seed_san_path()
	if not FileAccess.file_exists(_path):
		print("AVATAR_SKIPPED Seed-san has not been fetched (tools/fetch_vrm1_samples.gd) and no --avatar=<path to a VRM 1.0 file> is given")
		_path = ""
		quit(0)
		return
	_json = _file_json(_path)
	_wanted = _wanted_of(_json)
	_problems.append_array(_structure_problems(_found(Avatar.load_model(_path)), _wanted))
	var earlier := _structure_problems(_found(Avatar.load_model(_path, Avatar.HEAD_WHOLE, [] as Array[String])), _wanted)
	if earlier.is_empty():
		_problems.append("the control: the VRM 0.x reader alone reads the VRM 1.0 file as well")
	_report.append("\"%s\", %d springs, %d colliders of which %d capsules" % [_wanted.name, _wanted.springs, _wanted.radii.size(), _wanted.capsules])
	_first_person()
	_scene = Avatar.load_model(_path)
	root.add_child(_scene)
	_skeleton = _scene.find_child("GeneralSkeleton", true, false) as Skeleton3D
	_expressions()
	_probe = SkeletonProbe.on(_skeleton)
	_probe.read.connect(func() -> void: _poses = _probe.poses.duplicate())


static func _file_json(p_path: String) -> Dictionary:
	var file := FileAccess.open(p_path, FileAccess.READ)
	file.seek(12)
	var length := file.get_32()
	file.get_32()
	return JSON.parse_string(file.get_buffer(length).get_string_from_utf8())


## What the file says it holds.
static func _wanted_of(p_json: Dictionary) -> Dictionary:
	var vrm: Dictionary = p_json["extensions"]["VRMC_vrm"]
	var spring_bone: Dictionary = p_json["extensions"].get("VRMC_springBone", {})
	var radii: Array[float] = []
	var capsules := 0
	for collider: Dictionary in spring_bone.get("colliders", []):
		for shape: String in collider["shape"]:
			radii.append(float(collider["shape"][shape]["radius"]))
			if shape == "capsule":
				capsules += 1
	radii.sort()
	var springs := 0
	for spring: Dictionary in spring_bone.get("springs", []):
		if not (spring.get("joints", []) as Array).is_empty():
			springs += 1
	var constraints := 0
	for node: Dictionary in p_json["nodes"]:
		if (node.get("extensions", {}) as Dictionary).has("VRMC_node_constraint"):
			constraints += 1
	return { name = vrm["meta"]["name"], springs = springs, radii = radii, capsules = capsules, constraints = constraints,
			expressions = (vrm.get("expressions", {}).get("preset", {}) as Dictionary).keys() }


## What a scene holds, in the same terms; empty where it holds nothing. The scene is freed.
static func _found(p_scene: Node3D) -> Dictionary:
	var found := { name = "", bones = PackedStringArray(), springs = 0, radii = [] as Array[float], capsules = 0, animations = PackedStringArray() }
	if p_scene == null:
		return found
	var meta: Variant = p_scene.get("vrm_meta")
	if meta is Resource:
		found.name = str((meta as Resource).get("title"))
	var skeleton := p_scene.find_child("GeneralSkeleton", true, false) as Skeleton3D
	if skeleton != null:
		for bone: String in ["Hips", "Head", "LeftHand", "RightHand"]:
			if skeleton.find_bone(bone) >= 0:
				found.bones.append(bone)
	var secondary := p_scene.find_child("secondary", true, false)
	var seen := {}
	if secondary != null and secondary.get("spring_bones") != null:
		for spring: Resource in secondary.get("spring_bones"):
			found.springs += 1
			for group: Resource in spring.get("collider_groups"):
				for collider: Resource in group.get("colliders"):
					seen[collider] = true
	for collider: Resource in seen:
		found.radii.append(float(collider.get("radius")))
		if collider.get("is_capsule"):
			found.capsules += 1
	(found.radii as Array).sort()
	var player := p_scene.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if player != null:
		found.animations = player.get_animation_list()
	p_scene.free()
	return found


static func _structure_problems(p_found: Dictionary, p_wanted: Dictionary) -> PackedStringArray:
	var problems := PackedStringArray()
	if p_found.name != p_wanted.name:
		problems.append("the model's name is \"%s\"" % p_found.name)
	if p_found.bones.size() != 4:
		problems.append("the humanoid skeleton has %s of hips, head and hands" % [p_found.bones])
	if p_found.springs != p_wanted.springs:
		problems.append("%d spring bones, not %d" % [p_found.springs, p_wanted.springs])
	var radii_agree: bool = p_found.radii.size() == p_wanted.radii.size()
	if radii_agree:
		for index in p_wanted.radii.size():
			radii_agree = radii_agree and is_equal_approx(p_found.radii[index], p_wanted.radii[index])
	if not radii_agree or p_found.capsules != p_wanted.capsules:
		problems.append("%d colliders of which %d capsules, radii %s" % [p_found.radii.size(), p_found.capsules, p_found.radii])
	return problems


## The tracks of all a player's animations: what the expressions move.
static func _tracks(p_player: AnimationPlayer) -> int:
	var tracks := 0
	for animation in p_player.get_animation_list():
		tracks += p_player.get_animation(animation).get_track_count()
	return tracks


static func _animated(p_animations: PackedStringArray, p_expressions: Array) -> int:
	var animated := 0
	for expression: String in p_expressions:
		if p_animations.has(expression) or p_animations.has(expression + "Raw"):
			animated += 1
	return animated


## Every preset expression has its animation, and the checked ones move the blend shapes the file binds.
func _expressions() -> void:
	var player := _scene.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var animated := _animated(player.get_animation_list(), _wanted.expressions)
	if animated != _wanted.expressions.size():
		_problems.append("%d of the file's %d expressions have an animation" % [animated, _wanted.expressions.size()])
	# The control: the VRM 1.0 readers registered after the engine's own reader, which has by then replaced the
	# meshes they work on.
	var late := GLTFDocument.new()
	var late_readers: Array[GLTFDocumentExtension] = []
	for script in Avatar.VRM_1_EXTENSIONS:
		late_readers.append((load(script) as GDScript).new())
		GLTFDocument.register_gltf_document_extension(late_readers[late_readers.size() - 1])
	var late_state := GLTFState.new()
	print("(the script errors that follow are the control's: the VRM 1.0 readers registered after the engine's own)")
	var late_animated := -1
	var late_tracks := 0
	if late.append_from_file(_path, late_state, Avatar.IMPORT_GENERATE_TANGENTS | Avatar.IMPORT_USE_NAMED_SKIN_BINDS) == OK:
		var late_scene := late.generate_scene(late_state)
		var late_player := late_scene.find_child("AnimationPlayer", true, false) as AnimationPlayer if late_scene != null else null
		late_animated = _animated(late_player.get_animation_list(), _wanted.expressions) if late_player != null else 0
		late_tracks = _tracks(late_player) if late_player != null else 0
		if late_scene != null:
			late_scene.free()
	for reader in late_readers:
		GLTFDocument.unregister_gltf_document_extension(reader)
	if late_animated == _wanted.expressions.size() and late_tracks >= _tracks(player):
		_problems.append("the control: readers registered after the engine's own animate every expression, with every track, too")
	var presets: Dictionary = _json["extensions"]["VRMC_vrm"]["expressions"]["preset"]
	var shapes_checked := 0
	for expression in CHECKED_EXPRESSIONS:
		if not presets.has(expression) or not player.has_animation(expression):
			_problems.append("the expression %s is not in the file or has no animation" % expression)
			continue
		var before := {}
		for bind: Dictionary in presets[expression].get("morphTargetBinds", []):
			before[bind] = _shape_value(bind)
		player.play(expression)
		player.advance(player.get_animation(expression).length + 0.01)
		for bind: Dictionary in presets[expression].get("morphTargetBinds", []):
			var after := _shape_value(bind)
			shapes_checked += 1
			if absf(before[bind]) > 0.01 or absf(after - float(bind["weight"])) > 0.01:
				_problems.append("%s: blend shape %d of %s went from %.2f to %.2f, not to %.2f" % [expression, bind["index"],
						_json["nodes"][int(bind["node"])]["name"], before[bind], after, bind["weight"]])
		player.play(&"RESET")
		player.advance(0.01)
		player.stop()
	_report.append("%d of %d expressions animated with %d tracks (readers registered late: %d, with %d tracks); %d blend shapes of %s reach the file's weights" % [
			animated, _wanted.expressions.size(), _tracks(player), late_animated, late_tracks, shapes_checked, ", ".join(CHECKED_EXPRESSIONS)])


## The value on the scene's mesh of the blend shape a file's morphTargetBind names.
func _shape_value(p_bind: Dictionary) -> float:
	var node: Dictionary = _json["nodes"][int(p_bind["node"])]
	var names: Array = _json["meshes"][int(node["mesh"])].get("extras", {}).get("targetNames", [])
	var instance := _scene.find_child(node["name"], true, false) as MeshInstance3D
	if instance == null or int(p_bind["index"]) >= names.size():
		return -1.0
	var shape := instance.find_blend_shape_by_name(names[int(p_bind["index"])])
	return instance.get_blend_shape_value(shape) if shape >= 0 else -1.0


## For the wearer, the file's own firstPerson annotations decide which meshes their eyes draw.
func _first_person() -> void:
	var worn := Avatar.load_model(_path, Avatar.HEAD_HIDDEN_FROM_WEARER)
	var eyes := Avatar.eye_cull_mask(0xfffff)
	var spectator := Avatar.spectator_cull_mask(0xfffff)
	var kinds := {}
	for annotation: Dictionary in _json["extensions"]["VRMC_vrm"].get("firstPerson", {}).get("meshAnnotations", []):
		var name: String = _json["nodes"][int(annotation["node"])]["name"]
		kinds[annotation["type"]] = int(kinds.get(annotation["type"], 0)) + 1
		var seen_by_eyes := false
		var seen_by_spectator := false
		for instance: MeshInstance3D in worn.find_children("*", "MeshInstance3D", true, false):
			if not String(instance.name).begins_with(name) or instance.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
				continue
			# hair_tail begins with hair: only the mesh of this very node, or the copies the add-on makes of it.
			if String(instance.name) != name and not String(instance.name).trim_prefix(name).begins_with(" ") \
					and not String(instance.name).trim_prefix(name).begins_with("_") and not String(instance.name).trim_prefix(name).is_valid_int():
				continue
			seen_by_eyes = seen_by_eyes or (instance.layers & eyes) != 0
			seen_by_spectator = seen_by_spectator or (instance.layers & spectator) != 0
		var wanted_eyes: bool = annotation["type"] in ["both", "firstPersonOnly"]
		var wanted_spectator: bool = annotation["type"] in ["both", "thirdPersonOnly"]
		if annotation["type"] != "auto" and (seen_by_eyes != wanted_eyes or seen_by_spectator != wanted_spectator):
			_problems.append("first person: %s is marked %s and is %s by the wearer's eyes and %s by a spectator" % [name, annotation["type"],
					"drawn" if seen_by_eyes else "not drawn", "drawn" if seen_by_spectator else "not drawn"])
	worn.free()
	_report.append("first person annotations %s kept" % [kinds])


func _local_rotation(p_bone: int) -> Quaternion:
	var parent := _skeleton.get_bone_parent(p_bone)
	var parent_pose := _poses[parent] if parent >= 0 else Transform3D.IDENTITY
	return (parent_pose.affine_inverse() * _poses[p_bone]).basis.get_rotation_quaternion()


func _process(_delta: float) -> bool:
	if _path.is_empty():
		return true
	_frames += 1
	var applier := _scene.find_child("BoneNodeConstraintApplier", true, false)
	var secondary := _scene.find_child("secondary", true, false)
	match _frames:
		5:
			var constraints: Array = applier.get("constraints") if applier != null else []
			if constraints.size() != _wanted.constraints:
				_problems.append("%d node constraints, not %d" % [constraints.size(), _wanted.constraints])
			for constraint: Resource in constraints:
				if _constraint == null and int(constraint.get("constraint_type")) in [ROLL_CONSTRAINT, ROTATION_CONSTRAINT] and _skeleton.find_bone(constraint.get("source_bone_name")) >= 0 \
						and _skeleton.find_bone(constraint.get("target_bone_name")) >= 0:
					_constraint = constraint
			if _constraint == null:
				_problems.append("no rotation or roll constraint between two bones to try")
			else:
				var source := _skeleton.find_bone(_constraint.get("source_bone_name"))
				# A rotation constraint passes any turn on; a roll constraint the turn about its own axis.
				var axis := Vector3.RIGHT
				if int(_constraint.get("constraint_type")) == ROLL_CONSTRAINT:
					axis = Vector3.ZERO
					axis[int(_constraint.get("aim_or_roll_axis")) - 1] = 1.0
				_skeleton.set_bone_pose_rotation(source, _skeleton.get_bone_pose_rotation(source) * Quaternion(axis, TURN_RADIANS))
		10:
			if _constraint != null:
				var target := _skeleton.find_bone(_constraint.get("target_bone_name"))
				_target_turned = _skeleton.get_bone_rest(target).basis.get_rotation_quaternion().angle_to(_local_rotation(target))
				var wanted_turn: float = TURN_RADIANS * float(_constraint.get("weight"))
				if absf(_target_turned - wanted_turn) > 0.02:
					_problems.append("constraint: %s turned %.3f rad for %.3f of %s" % [_constraint.get("target_bone_name"), _target_turned,
							TURN_RADIANS, _constraint.get("source_bone_name")])
				for constraint: Resource in applier.get("constraints"):
					constraint.set("weight", 0.0)
		15:
			if _constraint != null:
				var target := _skeleton.find_bone(_constraint.get("target_bone_name"))
				var unweighted := _skeleton.get_bone_rest(target).basis.get_rotation_quaternion().angle_to(_local_rotation(target))
				if unweighted > 0.02:
					_problems.append("the control: with the constraints' weights at zero the target still turned %.3f rad" % unweighted)
				_report.append("%d constraints; %s turns %.3f rad when %s is turned %.1f (weights at zero: %.3f)" % [_wanted.constraints,
						_constraint.get("target_bone_name"), _target_turned, _constraint.get("source_bone_name"), TURN_RADIANS, unweighted])
				var source := _skeleton.find_bone(_constraint.get("source_bone_name"))
				_skeleton.set_bone_pose_rotation(source, _skeleton.get_bone_rest(source).basis.get_rotation_quaternion())
		60:
			# A spring that collides with one of the file's colliders, at rest: the collider goes onto its tail.
			for spring: Resource in secondary.get("spring_bones"):
				var groups: Array = spring.get("collider_groups")
				var joints: PackedStringArray = spring.get("joint_nodes")
				if _spring == null and not groups.is_empty() and not (groups[0].get("colliders") as Array).is_empty() and joints.size() >= 3:
					_spring = spring
					_collider = (groups[0].get("colliders") as Array)[0]
					_tail_bone = _skeleton.find_bone(joints[joints.size() - 2])
			if _spring == null or _tail_bone < 0:
				_problems.append("no spring of the file collides with a collider of the file")
			else:
				_tail_rest = _poses[_tail_bone].origin
				_scene.set("disable_colliders", true)
				_move_collider()
		120:
			if _spring != null:
				_from_collider["disabled"] = _poses[_tail_bone].origin.distance_to(_collider_centre)
				_scene.set("disable_colliders", false)
		180:
			if _spring != null:
				_from_collider["acting"] = _poses[_tail_bone].origin.distance_to(_collider_centre)
				if _from_collider["acting"] < COLLIDER_RADIUS_METRES - 0.003:
					_problems.append("colliders: the tail is %.1f mm from the centre of a collider of %.0f mm" % [_from_collider["acting"] * 1e3,
							COLLIDER_RADIUS_METRES * 1e3])
				if _from_collider["disabled"] > COLLIDER_RADIUS_METRES / 2.0:
					_problems.append("the control: with the colliders disabled the tail is %.1f mm from the collider's centre" % (_from_collider["disabled"] * 1e3))
				_report.append("the file's collider \"%s\" put on the tail of \"%s\": the tail %.1f mm from its centre, %.1f mm with the colliders disabled" % [
						_collider.resource_name, _spring.get("comment"), _from_collider["acting"] * 1e3, _from_collider["disabled"] * 1e3])
			print("AVATAR_VRM1_INGEST %s: %s" % [_path.get_file(), "; ".join(_report)])
			print("AVATAR_VRM1_INGEST_PASS" if _problems.is_empty() else "AVATAR_VRM1_INGEST_FAIL %s" % "; ".join(_problems))
			quit(0 if _problems.is_empty() else 1)
			return true
	return false


## Puts the chosen collider, as a sphere of COLLIDER_RADIUS_METRES, a third of its radius to the side of where the
## spring's tail rests: in the scene only.
func _move_collider() -> void:
	var bone := _skeleton.find_bone(_collider.get("bone"))
	var scale := _skeleton.global_transform.basis.get_scale().x
	_collider_centre = _tail_rest + Vector3(COLLIDER_RADIUS_METRES / 3.0 / scale, 0.0, 0.0)
	var place := (_poses[bone].affine_inverse() * _collider_centre) if bone >= 0 else _collider_centre
	_collider.set("is_capsule", false)
	_collider.set("offset", place)
	_collider.set("tail", place)
	_collider.set("radius", COLLIDER_RADIUS_METRES / scale)

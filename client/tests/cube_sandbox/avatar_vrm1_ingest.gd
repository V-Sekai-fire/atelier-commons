# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## A standard VRM 1.0 file becomes a scene, outside the editor, with no server, no window and no OpenXR. Run, in
## client/:  godot --headless --path . --script res://tests/cube_sandbox/avatar_vrm1_ingest.gd [-- --avatar=PATH]
## The file is Seed-san, the VRM consortium's sample (tools/fetch_seed_san_avatar.gd), or the one named. What the
## scene must hold is counted from the file's own JSON, read here without the add-on: the model's name; a skeleton
## with the humanoid's head, hips and hands; as many spring bones as the file's springs that have joints; as many
## colliders as the file's, as many of them capsules, and the same radii. The control: read as the client read files before, with the add-on's VRM 0.x reader alone, the same
## file gives none of this.
## Not judged, and printed: the animations of the file's expressions. On these engines the add-on's reader does not
## make them outside the editor: it asks the engine for the scene node of each skinned mesh while the scene is being
## made, gets none, and stops there with a script error (VRMC_vrm.gd, _create_animation_player), and its node
## constraints then meet a node that has been freed. That is the add-on's to mend, and is left as it is.

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")

var _path := ""


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--avatar="):
			_path = argument.trim_prefix("--avatar=")
	if _path.is_empty():
		_path = AvatarCache.seed_san_path()
	if not FileAccess.file_exists(_path):
		print("AVATAR_SKIPPED Seed-san has not been fetched (tools/fetch_seed_san_avatar.gd) and no --avatar=<path to a VRM 1.0 file> is given")
		quit(0)
		return
	var wanted := _wanted(_path)
	print("(the script errors that follow are the add-on's reader's, on the expressions: see the head of this check)")
	var found := _found(Avatar.load_model(_path))
	var problems := _problems(found, wanted)
	var animated := 0
	for expression: String in wanted.expressions:
		if (found.animations as PackedStringArray).has(expression) or (found.animations as PackedStringArray).has(expression + "Raw"):
			animated += 1
	var earlier := _problems(_found(Avatar.load_model(_path, Avatar.HEAD_WHOLE, [] as Array[String])), wanted)
	if earlier.is_empty():
		problems.append("the control: the VRM 0.x reader alone reads the VRM 1.0 file as well")
	print("AVATAR_VRM1_INGEST %s: \"%s\", %d springs, %d colliders of which %d capsules; of its %d expressions %d have an animation (not judged); the VRM 0.x reader alone: %s" % [
			_path.get_file(), wanted.name, wanted.springs, wanted.radii.size(), wanted.capsules, wanted.expressions.size(), animated,
			"; ".join(earlier).left(160)])
	print("AVATAR_VRM1_INGEST_PASS" if problems.is_empty() else "AVATAR_VRM1_INGEST_FAIL %s" % "; ".join(problems))
	quit(0 if problems.is_empty() else 1)


## What the file says it holds, from the JSON chunk of the binary glTF.
static func _wanted(p_path: String) -> Dictionary:
	var file := FileAccess.open(p_path, FileAccess.READ)
	file.seek(12)
	var length := file.get_32()
	file.get_32()
	var json: Dictionary = JSON.parse_string(file.get_buffer(length).get_string_from_utf8())
	var vrm: Dictionary = json["extensions"]["VRMC_vrm"]
	var spring_bone: Dictionary = json["extensions"].get("VRMC_springBone", {})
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
	return { name = vrm["meta"]["name"], springs = springs, radii = radii, capsules = capsules,
			expressions = (vrm.get("expressions", {}).get("preset", {}) as Dictionary).keys() }


## What the scene holds, in the same terms; empty where it holds nothing.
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


static func _problems(p_found: Dictionary, p_wanted: Dictionary) -> PackedStringArray:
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

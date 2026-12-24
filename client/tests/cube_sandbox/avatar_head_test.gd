# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The wearer does not see their own head. With no server, no window and no OpenXR; run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/avatar_head_test.gd [-- --avatar=PATH]
## Counted from the avatar's meshes and their render layers: a camera with the wearer's cull mask draws no
## triangle above the head bone, and still draws the body below it. Where the file itself marks a mesh for a view
## (its first person annotations), the file is followed: a mesh marked for the third person only is off the
## wearer's layers, one marked for both or for the first person only is on them and its triangles are the wearer's
## to see wherever they are, and only the rest is counted for a head. Further: a spectator's camera draws the head; a mesh
## that only casts shadows holds the head for the wearer's layer; and every mesh follows the avatar's one skeleton,
## the headless copies included. The controls, which must show head triangles to the wearer: the avatar loaded
## whole, and the wearer's camera with its cull mask not set.

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const VrmFile := preload("vrm_file.gd")
## Above the head bone by this much, a triangle is the head's (face, scalp, hair on top, ears).
const ABOVE_HEAD_METRES := 0.03
const ALL_LAYERS := 0xfffff

var _path := ""
var _frames := 0
var _hidden: Node3D
var _whole: Node3D
var _problems := PackedStringArray()


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--avatar="):
			_path = argument.trim_prefix("--avatar=")
	if _path.is_empty():
		_path = AvatarCache.default_avatar()
	if _path == "none":
		print("AVATAR_SKIPPED Mire has not been fetched (tools/fetch_mire_avatar.gd) and no --avatar=<path to a .vrm> is given")
		quit(0)


## Triangles a camera with p_mask draws: [above the head bone, below it]. p_shadows: count the meshes that only
## cast shadows, and no others. p_left_out: mesh nodes of the file whose meshes are not counted.
static func _triangles(p_avatar: Node3D, p_mask: int, p_shadows := false, p_left_out: Array[String] = []) -> Array[int]:
	var skeleton: Skeleton3D = p_avatar.skeleton
	var head_height := skeleton.get_bone_global_rest(skeleton.find_bone(Avatar.HEAD_BONE)).origin.y + ABOVE_HEAD_METRES
	var counts: Array[int] = [0, 0]
	for instance: MeshInstance3D in p_avatar.model.find_children("*", "MeshInstance3D", true, false):
		var shadow_only := instance.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		if instance.layers & p_mask == 0 or shadow_only != p_shadows or instance.mesh == null:
			continue
		if p_left_out.any(func(name: String) -> bool: return VrmFile.is_of_node(instance.name, name)):
			continue
		for surface in instance.mesh.get_surface_count():
			var arrays := instance.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			var corners := indices.size() if not indices.is_empty() else vertices.size()
			for corner in range(0, corners - 2, 3):
				var above := 0
				for offset in 3:
					var index := indices[corner + offset] if not indices.is_empty() else corner + offset
					if vertices[index].y > head_height:
						above += 1
				counts[0 if above == 3 else 1] += 1
	return counts


func _expect(p_condition: bool, p_what: String) -> void:
	if not p_condition:
		_problems.append(p_what)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 1 and _path != "none":
		_hidden = Avatar.new()
		root.add_child(_hidden)
		_whole = Avatar.new()
		root.add_child(_whole)
		if not _hidden.setup(_path, Avatar.HEAD_HIDDEN_FROM_WEARER) or not _whole.setup(_path, Avatar.HEAD_WHOLE):
			print("AVATAR_HEAD_FAIL the model did not load")
			quit(1)
			return true
	if _frames < 4:
		return _path == "none"
	# What the file itself says of each mesh. A mesh it marks for both views or for the first person only is the
	# wearer's to see, head or not, so its triangles are not counted as a head the wearer must not see; and each
	# mesh it marks is held to its mark.
	var marks := VrmFile.first_person(VrmFile.json(_path))
	var shown: Array[String] = []
	var marked := 0
	for node_name: String in marks:
		if marks[node_name] == "auto":
			continue
		marked += 1
		if marks[node_name] in ["both", "firstPersonOnly"]:
			shown.append(node_name)
		var by_eyes := false
		var by_spectator := false
		for instance: MeshInstance3D in _hidden.model.find_children("*", "MeshInstance3D", true, false):
			if VrmFile.is_of_node(instance.name, node_name) and instance.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
				by_eyes = by_eyes or (instance.layers & Avatar.eye_cull_mask(ALL_LAYERS)) != 0
				by_spectator = by_spectator or (instance.layers & Avatar.spectator_cull_mask(ALL_LAYERS)) != 0
		_expect(by_eyes == (marks[node_name] in ["both", "firstPersonOnly"]) and by_spectator == (marks[node_name] in ["both", "thirdPersonOnly"]),
				"the file marks %s %s, and it is %s by the wearer's eyes and %s by a spectator" % [node_name, marks[node_name],
				"drawn" if by_eyes else "not drawn", "drawn" if by_spectator else "not drawn"])
	var eyes := _triangles(_hidden, Avatar.eye_cull_mask(ALL_LAYERS), false, shown)
	eyes[1] = _triangles(_hidden, Avatar.eye_cull_mask(ALL_LAYERS))[1]
	var spectator := _triangles(_hidden, Avatar.spectator_cull_mask(ALL_LAYERS))
	var shadow := _triangles(_hidden, Avatar.FIRST_PERSON_LAYERS, true)
	_expect(eyes[0] == 0, "the wearer's eyes draw %d triangles of their own head" % eyes[0])
	_expect(eyes[1] > 0, "the wearer's eyes draw none of their own body")
	_expect(spectator[0] > 0, "a spectator's camera draws no head")
	_expect(shadow[0] > 0, "no shadow-only mesh holds the head for the wearer's layer")
	var strays := 0
	for instance: MeshInstance3D in _hidden.model.find_children("*", "MeshInstance3D", true, false):
		if instance.skin != null and instance.get_node_or_null(instance.skeleton) != _hidden.skeleton:
			strays += 1
	_expect(strays == 0, "%d skinned meshes do not follow the avatar's skeleton" % strays)
	# The controls: each must show the wearer their own head.
	var whole := _triangles(_whole, Avatar.eye_cull_mask(ALL_LAYERS), false, shown)
	var unmasked := _triangles(_hidden, ALL_LAYERS, false, shown)
	_expect(whole[0] > 0, "the control: an avatar loaded whole shows the wearer no head")
	_expect(unmasked[0] > 0, "the control: a camera with no cull mask set shows the wearer no head")
	print("AVATAR_HEAD %s: the file marks %d meshes for a view, each kept; the wearer's eyes draw %d head triangles and %d of the body; a spectator draws %d head triangles; the head's shadow mesh has %d; controls: loaded whole %d head triangles, cull mask not set %d -> %s" % [
			_path.get_file(), marked, eyes[0], eyes[1], spectator[0], shadow[0], whole[0], unmasked[0],
			"caught" if whole[0] > 0 and unmasked[0] > 0 else "NOT CAUGHT"])
	print("AVATAR_HEAD_PASS" if _problems.is_empty() else "AVATAR_HEAD_FAIL %s" % "; ".join(_problems))
	quit(0 if _problems.is_empty() else 1)
	return true

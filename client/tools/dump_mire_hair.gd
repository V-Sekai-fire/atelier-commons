# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Step 1 of Mire's moving hair: writes her hair, head and body as this client loads them, at rest in the space of her
## skeleton, for make_mire_hair.mjs.
##   godot --headless --path . --script res://tools/dump_mire_hair.gd -- OUT.arrays.json
## Source: VRM_mire.vrm by Mohka Noir - Café Mohka, at the address and sum in cube_sandbox/avatar_cache.gd. Its own
## record names the Apache License 2.0 (otherLicenseUrl) and allows everyone to use it, also commercially; this stops
## when the file says anything else.

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const LICENSE_URL := "https://www.apache.org/licenses/LICENSE-2.0"
const HAIR := "Mire.Mt.Hair"
const SKIN := ["Mire.Mt.Face", "Mire.Mt.Body"]


func _process(_delta: float) -> bool:
	var path := AvatarCache.mire_path()
	if FileAccess.get_sha256(path) != AvatarCache.MIRE_SHA256:
		print("FAIL %s is not the file of avatar_cache.gd (tools/fetch_mire_avatar.gd fetches it)" % path)
		quit(1)
		return true
	var bytes := FileAccess.get_file_as_bytes(path)
	var meta: Dictionary = JSON.parse_string(bytes.slice(20, 20 + bytes.decode_u32(12)).get_string_from_utf8()).extensions.VRM.meta
	if meta.otherLicenseUrl != LICENSE_URL or meta.allowedUserName != "Everyone" or meta.commercialUssageName != "Allow":
		print("FAIL the file no longer says it is under the Apache License 2.0")
		quit(1)
		return true
	var avatar: Node3D = Avatar.new()
	root.add_child(avatar)
	avatar.setup(path, Avatar.HEAD_WHOLE)
	var skeleton: Skeleton3D = avatar.skeleton
	var rests := {}
	for bone in skeleton.get_bone_count():
		var rest := skeleton.get_bone_global_rest(bone).origin
		rests[skeleton.get_bone_name(bone)] = [rest.x, rest.y, rest.z]
	var hair := {}
	var skin := []
	for instance: MeshInstance3D in avatar.model.find_children("*", "MeshInstance3D", true, false):
		for surface in instance.mesh.get_surface_count():
			var material_name := instance.mesh.surface_get_material(surface).resource_name
			if material_name == HAIR:
				hair = _at_rest(skeleton, instance, surface)
			elif material_name in SKIN:
				skin.append(_at_rest(skeleton, instance, surface))
	FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE).store_string(JSON.stringify({ license = meta.otherLicenseUrl,
			author = meta.author, source = AvatarCache.MIRE_URL, rests = rests, hair = hair, skin = skin }, "", true, true))
	print("PASS %s, %s, wrote %d vertices of hair" % [meta.author, meta.otherLicenseUrl, hair.places.size() / 3])
	return true


## One surface as numbers, each vertex where its bones have it at rest.
static func _at_rest(p_skeleton: Skeleton3D, p_instance: MeshInstance3D, p_surface: int) -> Dictionary:
	var arrays := p_instance.mesh.surface_get_arrays(p_surface)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var each := bones.size() / points.size()
	var poses: Array[Transform3D] = []
	for bind in p_instance.skin.get_bind_count():
		var bone := p_skeleton.find_bone(p_instance.skin.get_bind_name(bind))
		poses.append(p_skeleton.get_bone_global_rest(bone if bone >= 0 else p_instance.skin.get_bind_bone(bind)) * p_instance.skin.get_bind_pose(bind))
	var places := PackedFloat32Array()
	var turned := PackedFloat32Array()
	for vertex in points.size():
		var place := Vector3.ZERO
		var normal := Vector3.ZERO
		for at in range(each * vertex, each * (vertex + 1)):
			if weights[at] > 0.0:
				place += poses[bones[at]] * points[vertex] * weights[at]
				normal += poses[bones[at]].basis * normals[vertex] * weights[at]
		places.append_array([place.x, place.y, place.z])
		turned.append_array([normal.x, normal.y, normal.z])
	var uv := PackedFloat32Array()
	for point: Vector2 in arrays[Mesh.ARRAY_TEX_UV]:
		uv.append_array([point.x, point.y])
	return { places = places, normals = turned, uv = uv, indices = arrays[Mesh.ARRAY_INDEX] }

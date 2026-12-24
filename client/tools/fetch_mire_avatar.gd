# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Fetches Mire's own VRM, by commit, into the avatar cache outside the tree, and checks its sha256. Run, in
## client/:  godot --headless --path . --script res://tools/fetch_mire_avatar.gd
## The file is not changed. tools/MIRE_NOTICE.txt says whose the model is and under what terms.
## Prints FETCH_MIRE_PASS with the model's own metadata, or FETCH_MIRE_FAIL.

const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const Avatar := preload("res://cube_sandbox/avatar.gd")


func _initialize() -> void:
	var problem := _fetch()
	if not problem.is_empty():
		print("FETCH_MIRE_FAIL %s" % problem)
	quit(0 if problem.is_empty() else 1)


func _fetch() -> String:
	DirAccess.make_dir_recursive_absolute(AvatarCache.directory())
	var path := AvatarCache.mire_path()
	if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != AvatarCache.MIRE_SHA256:
		var output: Array = []
		if OS.execute("curl", ["-sSfL", "-o", path, AvatarCache.MIRE_URL], output, true) != 0:
			return "the file could not be fetched: %s" % " ".join(output)
	if FileAccess.get_sha256(path) != AvatarCache.MIRE_SHA256:
		return "the file's sha256 is %s, not %s" % [FileAccess.get_sha256(path), AvatarCache.MIRE_SHA256]
	var model := Avatar.load_model(path)
	if model == null:
		return "the file does not load"
	var meta: Resource = model.get("vrm_meta")
	print("FETCH_MIRE title \"%s\", authors %s, licence \"%s\" %s, allowed user \"%s\", commercial use \"%s\"" % [meta.get("title"),
			meta.get("authors"), meta.get("license_name"), meta.get("other_license_url"), meta.get("allowed_user_name"),
			meta.get("commercial_usage_type")])
	model.free()
	print("FETCH_MIRE_PASS %s (%d bytes, sha256 %s)" % [path, FileAccess.open(path, FileAccess.READ).get_length(), AvatarCache.MIRE_SHA256])
	return ""

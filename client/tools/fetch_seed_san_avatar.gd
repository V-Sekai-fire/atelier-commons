# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Fetches Seed-san, the VRM consortium's sample VRM 1.0 model, by commit, into the avatar cache outside the tree,
## and checks its sha256. Run, in client/:  godot --headless --path . --script res://tools/fetch_seed_san_avatar.gd
## The file is not changed. tools/SEED_SAN_NOTICE.txt says whose the model is and under what terms. It is for the
## check that a standard VRM 1.0 file is read (tests/cube_sandbox/avatar_vrm1_ingest.gd), not an avatar to wear.
## Prints FETCH_SEED_SAN_PASS or FETCH_SEED_SAN_FAIL.

const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(AvatarCache.directory())
	var path := AvatarCache.seed_san_path()
	var problem := ""
	if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != AvatarCache.SEED_SAN_SHA256:
		var output: Array = []
		if OS.execute("curl", ["-sSfL", "-o", path, AvatarCache.SEED_SAN_URL], output, true) != 0:
			problem = "the file could not be fetched: %s" % " ".join(output)
	if problem.is_empty() and FileAccess.get_sha256(path) != AvatarCache.SEED_SAN_SHA256:
		problem = "the file's sha256 is %s, not %s" % [FileAccess.get_sha256(path), AvatarCache.SEED_SAN_SHA256]
	print("FETCH_SEED_SAN_PASS %s" % path if problem.is_empty() else "FETCH_SEED_SAN_FAIL %s" % problem)
	quit(0 if problem.is_empty() else 1)

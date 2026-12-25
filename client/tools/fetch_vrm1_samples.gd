# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Fetches two of the VRM consortium's sample VRM 1.0 models, by commit, into the avatar cache outside the tree, and
## checks their sha256. Run, in client/:  godot --headless --path . --script res://tools/fetch_vrm1_samples.gd
## The files are not changed. tools/VRM1_SAMPLES_NOTICE.txt says whose the models are and under what terms. The
## checks read both; the second, the twist sample, is also what the client wears when no avatar is named.
## Prints the cache's directory and FETCH_VRM1_SAMPLES_PASS, or FETCH_VRM1_SAMPLES_FAIL.

const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(AvatarCache.directory())
	var problems := PackedStringArray()
	for sample: Array in AvatarCache.VRM1_SAMPLES:
		var path := AvatarCache.directory().path_join(sample[0])
		if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != sample[2]:
			var output: Array = []
			if OS.execute("curl", ["-sSfL", "-o", path, sample[1]], output, true) != 0:
				problems.append("%s could not be fetched: %s" % [sample[0], " ".join(output)])
				continue
		if FileAccess.get_sha256(path) != sample[2]:
			problems.append("the sha256 of %s is %s, not %s" % [sample[0], FileAccess.get_sha256(path), sample[2]])
	print("FETCH_VRM1_SAMPLES_PASS %s" % AvatarCache.directory() if problems.is_empty() else "FETCH_VRM1_SAMPLES_FAIL %s" % "; ".join(problems))
	quit(0 if problems.is_empty() else 1)

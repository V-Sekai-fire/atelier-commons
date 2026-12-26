# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Makes of avatars, VRM 0.x or 1.0, what crowd/crowd.gd draws a crowd in: NAME.crowd in DIR of each NAME.vrm. It needs no
## graphics card. The flake runs it (.#client-crowd-kinds); no player's machine does:
##   godot --headless --path . --script res://tools/bake_crowd_kinds.gd -- --out=DIR FILE.vrm ...
## Prints how large each is, and BAKE_CROWD_KINDS_PASS or _FAIL.

## Mire as she was before her file had springs and a skirt's weights of its own: the client adds them as it loads her.
const MIRE_WITHOUT_SPRINGS := "f55383a06b98bdd5f9858fd5eaf562d0e393badfe50744c7be991e2b911dd485"
const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarRecipe := preload("res://cube_sandbox/avatar_recipe.gd")
const Bake := preload("res://crowd/crowd_bake.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var directory := ""
	var files := PackedStringArray()
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			directory = argument.trim_prefix("--out=")
		else:
			files.append(argument)
	var problems := PackedStringArray()
	if directory.is_empty() or files.is_empty():
		problems.append("nothing to do")
	for file in files:
		var before := Time.get_ticks_msec()
		var model := Avatar.load_model(file)
		if model == null:
			problems.append("%s is not read" % file)
			continue
		root.add_child(model)
		var skeleton := model.find_child("GeneralSkeleton", true, false) as Skeleton3D
		if skeleton != null and FileAccess.get_sha256(file) == MIRE_WITHOUT_SPRINGS:
			AvatarRecipe.apply(model, skeleton, model.find_child("secondary", true, false))
		var bake := Bake.new()
		var problem: String = bake.make(model)
		model.free()
		var baked := directory.path_join(file.get_file().get_basename() + ".crowd")
		if problem.is_empty() and not bake.write(baked):
			problem = "%s is not written" % baked
		if not problem.is_empty():
			problems.append("%s: %s" % [file, problem])
			continue
		print("%s: %.1f MB in %.1f s, triangles %s" % [baked.get_file(), FileAccess.open(baked, FileAccess.READ).get_length() / 1e6, (Time.get_ticks_msec() - before) / 1e3, bake.triangles])
	print("BAKE_CROWD_KINDS_PASS" if problems.is_empty() else "BAKE_CROWD_KINDS_FAIL " + "; ".join(problems))
	quit(0 if problems.is_empty() else 1)

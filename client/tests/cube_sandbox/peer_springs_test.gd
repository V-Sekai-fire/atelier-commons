# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Another person's springs, stepped by the engine, move as the VRM add-on steps them. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/peer_springs_test.gd [-- --avatar=PATH]
## Two avatars of one file follow one person who walks, turns and waves, one with each stepper; every spring's joint
## must stay within APART_MOST_METRES of its twin's in the frame of the head, and must itself have swung. The controls:
## the engine's springs not stepped, and stepped without colliders while a hand is at the head, are both further apart.

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const SkeletonProbe := preload("res://cube_sandbox/skeleton_probe.gd")
## Both step the same rule, in other precisions, and a tail at the edge of a collider leaves it a little sooner or later.
const APART_MOST_METRES := 0.03
const SWING_LEAST_METRES := 0.01
const SETTLE_SECONDS := 1.5
const RUN_SECONDS := 6.0


class Part extends RefCounted:
	var pose := Transform3D.IDENTITY
	var valid := true


var _path := AvatarCache.default_avatar()


func _initialize() -> void:
	Avatar.own_stepper = false # what is compared is what takes its place where the library is missing
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--avatar="):
			_path = argument.trim_prefix("--avatar=")
	_run.call_deferred()


func _run() -> void:
	if _path == "none" or not FileAccess.file_exists(_path):
		print("PEER_SPRINGS_SKIPPED no avatar file here")
		quit(0)
		return
	var problems := PackedStringArray()
	for control: String in ["", "not stepped", "no colliders"]:
		var found: Vector2 = await _compare(control)
		if found.x < 0.0:
			print("PEER_SPRINGS_SKIPPED this avatar or engine has no springs the engine can step")
			quit(0)
			return
		var same := found.x <= APART_MOST_METRES and found.y >= SWING_LEAST_METRES
		print("PEER_SPRINGS %-22s apart by at most %.1f mm, swung by %.1f mm -> %s" % [
				"control: " + control if control != "" else "engine against add-on", found.x * 1e3, found.y * 1e3, "same" if same else "not the same"])
		if same != (control == ""):
			problems.append("%s: apart by %.1f mm" % [control if control != "" else "the engine's springs", found.x * 1e3])
	print("PEER_SPRINGS_PASS" if problems.is_empty() else "PEER_SPRINGS_FAIL " + ", ".join(problems))
	quit(0 if problems.is_empty() else 1)


## The most the two are apart, and the most a joint left its place in the head's frame.
func _compare(p_control: String) -> Vector2:
	var avatars: Array[Node3D] = []
	var probes: Array[SkeletonModifier3D] = []
	for engine in [false, true]:
		var avatar: Node3D = Avatar.new()
		root.add_child(avatar)
		if not avatar.setup(_path, Avatar.HEAD_WHOLE, engine) or engine and avatar.springs == null:
			return Vector2(-1.0, 0.0)
		avatar.calibrate_arms = false
		avatars.append(avatar)
		probes.append(SkeletonProbe.on(avatar.skeleton))
	var skeleton: Skeleton3D = avatars[0].skeleton
	var head := skeleton.find_bone("Head")
	var tails := PackedInt32Array()
	for spring: Resource in avatars[0].secondary.get("spring_bones"):
		tails.append(skeleton.find_bone(spring.joint_nodes[-1] if spring.joint_nodes[-1] != "" else spring.joint_nodes[-2]))
	var apart := 0.0
	var swing := 0.0
	var rest: Array[Transform3D] = []
	var parts: Array = [Part.new(), Part.new(), Part.new()]
	var seconds := 0.0
	var frames := 0
	while seconds < RUN_SECONDS:
		if frames == 3 and p_control == "not stepped":
			avatars[1].set_springs_enabled(false)
		if frames == 3 and p_control == "no colliders":
			for index in tails.size():
				avatars[1].springs.call("clear_collisions", index)
		var moving := maxf(seconds - SETTLE_SECONDS, 0.0)
		var turn := Basis(Vector3.UP, 0.7 * sin(moving * 2.2)) * Basis(Vector3.RIGHT, 0.25 * sin(moving * 3.1))
		parts[0].pose = Transform3D(turn, Vector3(0.3 * sin(moving * 2.0), 1.6 + 0.02 * sin(moving * 9.0), 0.0))
		# The left hand goes through the hair at the back of the head and the right one hangs.
		parts[1].pose = Transform3D(turn, parts[0].pose * Vector3(-0.05 + 0.1 * sin(moving * 2.6), -0.05, 0.14))
		parts[2].pose = Transform3D(Basis.IDENTITY, parts[0].pose.origin + Vector3(0.25, -0.75, 0.0))
		var delta: float = await _frame()
		seconds += delta
		frames += 1
		for avatar in avatars:
			avatar.follow(parts, 0.0, delta)
		if probes[0].poses.is_empty() or probes[1].poses.is_empty():
			continue
		for index in tails.size():
			var places: Array[Vector3] = []
			for probe in probes:
				places.append((probe.poses[head] as Transform3D).affine_inverse() * (probe.poses[tails[index]] as Transform3D).origin)
			if seconds > 0.5:
				apart = maxf(apart, places[0].distance_to(places[1]))
			if seconds > SETTLE_SECONDS:
				if rest.size() < tails.size():
					rest.append(Transform3D(Basis.IDENTITY, places[1]))
				else:
					swing = maxf(swing, places[1].distance_to(rest[index].origin))
	for avatar in avatars:
		avatar.free()
	return Vector2(apart, swing)


func _frame() -> float:
	await process_frame
	return root.get_process_delta_time()

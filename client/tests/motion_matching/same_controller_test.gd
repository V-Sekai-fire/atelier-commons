# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The matcher in the engine extension is the pinned repository's own: on the same clips and the same wishes it ends each
## case where that repository's test (mm_core_test) does, by the TRACE lines of both. The cases are those of its
## tests/run_mm.gd. Run in client/:
##   godot --headless --path . --script res://tests/motion_matching/same_controller_test.gd -- --clips=DIR --against=FILE [--shuffled]
## DIR is unpacked/ of the package client_motion_matching, FILE what mm_core_test printed for it. --shuffled gives each
## clip the motion of the next one, and is to end in FAIL.

const AvatarLegs := preload("res://motion_matching/avatar_legs.gd")
const SECONDS := 8
const CASES: Array = [["stand", 0.0, -1.0, 0.0, 0, -1.0], ["walk", 1.3, -1.0, 0.0, 0, -1.0], ["run", 3.5, -1.0, 0.0, 0, -1.0],
		["turn", 1.3, 3.0, PI / 2.0, 0, -1.0], ["crouch", 0.8, -1.0, 0.0, 1, -1.0], ["crawl", 0.4, -1.0, 0.0, 2, -1.0],
		["jump", 1.3, -1.0, 0.0, 0, 3.0]]


func _add_clips(p_matcher: RefCounted, p_directory: String, p_shuffled: bool) -> int:
	var names := DirAccess.get_directories_at(p_directory)
	names.sort()
	for index in names.size():
		var from := p_directory.path_join(names[index])
		var motion := p_directory.path_join(names[(index + 1) % names.size()] if p_shuffled else names[index])
		var frames_a_second := 30.0
		var joints := PackedStringArray()
		for line in FileAccess.get_file_as_string(from.path_join("skeleton.txt")).split("\n", false):
			if line.begins_with("frames "):
				frames_a_second = float(line.split(" ")[3])
			elif not line.begins_with("model ") and not line.begins_with("prompt "):
				joints.append(line)
		var parents := PackedInt32Array()
		for parent in FileAccess.get_file_as_string(from.path_join("parents.txt")).split("\n", false):
			parents.append(int(parent))
		p_matcher.mm_add_clip(names[index], "\n".join(joints), parents, FileAccess.get_file_as_bytes(motion.path_join("transforms.f32")).to_float32_array(),
				frames_a_second, int(FileAccess.file_exists(from.path_join("loop.txt"))))
	return names.size()


func _initialize() -> void:
	var options := {}
	for argument in OS.get_cmdline_user_args():
		options[argument.get_slice("=", 0)] = argument.get_slice("=", 1)
	var loaded := AvatarLegs.load_matcher()
	if not loaded.is_empty():
		print("SAME_CONTROLLER_FAIL %s" % loaded)
		quit(1)
		return
	var matcher: RefCounted = ClassDB.instantiate(&"MotionMatching")
	matcher.mm_clear()
	var clips := _add_clips(matcher, options.get("--clips", ""), options.has("--shuffled"))
	matcher.legs_weights(1.0, 1.0, 1.0, 1.0, 0.2)
	print("%d clips, %s" % [clips, matcher.mm_bake()])
	var expected := {}
	for line in FileAccess.get_file_as_string(options.get("--against", "")).split("\n", false):
		if line.begins_with("TRACE "):
			expected[line.get_slice(" ", 1)] = line.strip_edges()
	var off := 0
	var same := 0
	for case: Array in CASES:
		if not expected.has(case[0]):
			continue
		matcher.mm_reset(0.0, 0.0, 0.0, 0)
		var jumped := false
		var heading := 0.0
		var switches := 0
		var answer := PackedFloat32Array()
		for frame in 60 * SECONDS:
			var now := frame / 60.0
			if case[2] >= 0.0 and now >= case[2]:
				heading = case[3]
			var press := int(case[5] >= 0.0 and not jumped and now >= case[5])
			jumped = jumped or press == 1
			answer = matcher.mm_step(1.0 / 60.0, sin(heading) * case[1], cos(heading) * case[1], NAN, case[4], press)
			switches += int(answer[8])
		var line := "TRACE %s clip=%d time=%.6f x=%.6f z=%.6f yaw=%.6f switches=%d" % [case[0], int(answer[0]), answer[1], answer[2], answer[3], answer[4], switches]
		if line == expected[case[0]]:
			same += 1
			print("  same  %s" % line)
		else:
			off += 1
			print("  OFF   %s\n  not   %s" % [line, expected[case[0]]])
	var passed := off == 0 and same >= 5
	print("SAME_CONTROLLER_%s %d cases the same, %d not" % ["PASS" if passed else "FAIL", same, off])
	quit(0 if passed else 1)

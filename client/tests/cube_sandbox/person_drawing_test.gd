# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Where other people are drawn, against the known answers that gates/scripts/player_vectors.py writes
## (layers/vsekaiCommons/design/player_vectors.json: motions, draws and depths). Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/person_drawing_test.gd [-- --vectors=DIR]
## The draws are also asked for eight times between two of their moments: nothing may go faster than FASTEST_METRES a
## second there, news or not. Controls, each of which must be caught in some vector: a line that is taken without its
## correction; a twist that does not go round; a depth that does not follow.

const Drawing := preload("res://cube_sandbox/person_drawing.gd")
const Reader := preload("res://tests/cube_sandbox/player_packets_test.gd")
const FASTEST_METRES := 8.0
const CONTROLS: Array[String] = ["", "no correction", "a twist that does not go round", "a depth that stays"]


func _initialize() -> void:
	var directory := ProjectSettings.globalize_path("res://").path_join("../layers/vsekaiCommons/design")
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--vectors="):
			directory = argument.trim_prefix("--vectors=")
	var vectors: Variant = JSON.parse_string(FileAccess.get_file_as_string(directory.path_join("player_vectors.json")))
	if not vectors is Dictionary or vectors.get("motions", []).is_empty() or vectors.get("draws", []).is_empty() or vectors.get("depths", []).is_empty():
		print("PERSON_DRAWING_FAIL no vectors in ", directory)
		quit(1)
		return
	var failed := false
	for vector: Dictionary in vectors.motions:
		var line := [int(vector.tick), Reader._whole(vector.position_um), Drawing.Packets.step_root([0, 0, 0], Reader._whole(vector.velocity)),
				Reader._whole(vector.rotation), Reader._whole(vector.turning)]
		var there := Drawing.Packets.motion_at(line, int(vector.at))
		if there[0] != Reader._whole(vector.after_um) or there[1] != Reader._whole(vector.after_rotation):
			failed = true
			print("PERSON_DRAWING problem: %s gives %s" % [vector, there])
	print("PERSON_DRAWING %d motions" % vectors.motions.size())
	for control in CONTROLS:
		var wrong := PackedStringArray()
		for vector: Dictionary in vectors.draws:
			wrong.append_array(_draws(vector, control))
		for vector: Dictionary in vectors.depths:
			wrong.append_array(_depths(vector, control))
		failed = failed or wrong.is_empty() != control.is_empty()
		print("PERSON_DRAWING %-32s %s" % ["%d draws, %d depths" % [vectors.draws.size(), vectors.depths.size()] if control.is_empty() else "control: " + control,
				"ok" if wrong.is_empty() else ("" if control.is_empty() else "caught: ") + wrong[0]])
	print("PERSON_DRAWING_FAIL" if failed else "PERSON_DRAWING_PASS")
	quit(1 if failed else 0)


static func _numbers(p_drawn: Array) -> Array[float]:
	return [p_drawn[0].x, p_drawn[0].y, p_drawn[0].z, p_drawn[1].x, p_drawn[1].y, p_drawn[1].z]


## The first thing that is wrong, or nothing.
static func _draws(p_vector: Dictionary, p_control: String) -> PackedStringArray:
	var drawer := Drawing.Drawer.new()
	var waiting: Array = p_vector.lines.duplicate()
	var last := -1.0
	for row: Array in p_vector.drawn:
		var at: float = row[0]
		while not waiting.is_empty() and waiting[0][1] <= at:
			var line: Array = waiting.pop_front()
			var whole: Array[int] = Reader._whole(line.slice(2))
			drawer.take([int(line[0]), whole.slice(0, 3), Drawing.Packets.step_root([0, 0, 0], whole.slice(3, 6)), whole.slice(6, 9), whole.slice(9, 12)], line[1])
			if p_control == "no correction":
				drawer._takes = 0
			last = -1.0
		var drawn := _numbers(drawer.draw(at))
		if p_control == "a twist that does not go round":
			drawn[5] = wrapf(drawn[5], -32768.0, 32768.0)
		for axis in 6:
			var wanted: float = row[1 + axis]
			if absf(drawn[axis] - wanted) > 1.0 + absf(wanted) * 1e-5:
				return ["%s: number %d is %.1f at %.2f, and not %.1f" % [p_vector.name, axis, drawn[axis], at, wanted]]
		if last >= 0.0:
			for eighth in 8:
				var from := lerpf(last, at, eighth / 8.0)
				var to := lerpf(last, at, (eighth + 1) / 8.0)
				var speed := (drawer.place(to) - drawer.place(from)).length() / 1e6 / (to - from) * Drawing.Packets.TICK_HZ
				if speed > FASTEST_METRES:
					return ["%s: %.1f m/s at %.2f" % [p_vector.name, speed, from]]
		last = at
	return []


static func _depths(p_vector: Dictionary, p_control: String) -> PackedStringArray:
	var depth := Drawing.Depth.new()
	var late := {}
	for pair: Array in p_vector.late:
		if pair[0] > 0:
			late[int(pair[0])] = int(pair[1])
	var wanted := {}
	for pair: Array in p_vector.behind:
		wanted[int(pair[0])] = pair[1]
	for tick in range(1, int(p_vector.ticks) + 1):
		depth.heard(1000 + tick)
		if late.has(tick) and p_control != "a depth that stays":
			depth.came(1000 + tick - late[tick])
		for line in int(p_vector.in_time):
			depth.came(1000 + tick)
		var behind := depth.advance(1.0)
		if wanted.has(tick) and absf(behind - wanted[tick]) > 2e-6:
			return ["%s: %.6f behind at tick %d, and not %.6f" % [p_vector.name, behind, tick, wanted[tick]]]
	return []

# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## Poses played from a file: the stand-in for a person's head and hands. Each line of the file is
##   seconds,part,x,y,z,yaw_degrees,pitch_degrees,roll_degrees
## with part one of head, left_hand, right_hand; metres in the tracking space (the floor under the person at the
## origin, -Z ahead, Y up). A part moves in a straight line between its lines, and the track starts again after
## its last line. Lines that start with # are skipped.

## part -> Array of [seconds, Vector3, Quaternion], in time order.
var keys := {}
var length_seconds := 0.0


func load_file(p_path: String) -> Error:
	var file := FileAccess.open(p_path, FileAccess.READ)
	if file == null:
		return FileAccess.get_open_error()
	keys.clear()
	length_seconds = 0.0
	while not file.eof_reached():
		var line := file.get_line().strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var cells := line.split(",")
		if cells.size() != 8 or not cells[0].is_valid_float():
			continue
		var seconds := cells[0].to_float()
		var rotation := Quaternion.from_euler(Vector3(deg_to_rad(cells[6].to_float()), deg_to_rad(cells[5].to_float()),
				deg_to_rad(cells[7].to_float())))
		var part := cells[1].strip_edges()
		if not keys.has(part):
			keys[part] = []
		keys[part].append([seconds, Vector3(cells[2].to_float(), cells[3].to_float(), cells[4].to_float()), rotation])
		length_seconds = maxf(length_seconds, seconds)
	for part: String in keys:
		keys[part].sort_custom(func(p_left: Array, p_right: Array) -> bool: return p_left[0] < p_right[0])
	return OK if not keys.is_empty() else ERR_FILE_CORRUPT


## Every part's pose p_seconds into the track, in the tracking space.
func sample(p_seconds: float) -> Dictionary:
	var poses := {}
	var at := fposmod(p_seconds, length_seconds) if length_seconds > 0.0 else 0.0
	for part: String in keys:
		var list: Array = keys[part]
		var after := 0
		while after < list.size() and list[after][0] <= at:
			after += 1
		var from: Array = list[maxi(after - 1, 0)]
		var to: Array = list[mini(after, list.size() - 1)]
		var span: float = to[0] - from[0]
		var weight: float = 0.0 if span <= 0.0 else clampf((at - from[0]) / span, 0.0, 1.0)
		poses[part] = Transform3D(Basis((from[2] as Quaternion).slerp(to[2], weight)),
				(from[1] as Vector3).lerp(to[1], weight))
	return poses

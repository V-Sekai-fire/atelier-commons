# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Writes crowd/strides.json: one stride at a walk, one at a jog, and moments of standing, for a crowd's baked poses
## (crowd/crowd_bake.gd). Each is taken from the clips that walk everybody's legs (motion_matching/native, walk.clips),
## as directions of thighs, shins and feet, so that it fits any humanoid:
##   godot --headless --path . --script res://tools/make_crowd_strides.gd -- --clips=<walk.clips> --out=res://crowd/strides.json
## A stride is the one whose end is most like its beginning; what is left between the two is spread over it.

const JOINTS := 12
const PARENTS: PackedInt32Array = [-1, 0, 0, 0, 0, 4, 5, 6, 0, 8, 9, 10]
const TURNING: PackedInt32Array = [0, 4, 5, 6, 7, 8, 9, 10, 11]
const FRAME_BYTES := 138
const LEGS: Array = [[4, 5, 6, 7], [8, 9, 10, 11]]
const PHASES := 32
const STANDING := 4


func _initialize() -> void:
	var clips := {}
	var out := "res://crowd/strides.json"
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--clips="):
			clips = _read(FileAccess.get_file_as_bytes(argument.trim_prefix("--clips=")))
		elif argument.begins_with("--out="):
			out = argument.trim_prefix("--out=")
	if clips.is_empty():
		print("no clips")
		quit(1)
		return
	var table := { source = "walk, jog and idle of interactor-motion-matching-guest 2ec81273 (kimodo-locomotion), see LICENSES_OF_THE_STRIDES.md",
		walk = _stride(clips["walk"], 0.7, 1.5), jog = _stride(clips["jog"], 0.4, 1.0), stand = _standing(clips["idle"]) }
	FileAccess.open(out, FileAccess.WRITE).store_string(JSON.stringify(table, "", true) + "\n")
	quit()


## name -> { rate, frames: [[Transform3D of every joint in the clip's space]] }
static func _read(p_bytes: PackedByteArray) -> Dictionary:
	var clips := {}
	var at := 16
	for index in p_bytes.decode_s32(8):
		var clip_name := p_bytes.slice(at, at + 32).get_string_from_ascii()
		var count := p_bytes.decode_s32(at + 32)
		var rate := p_bytes.decode_float(at + 36)
		at += 52
		if clip_name in ["walk", "jog", "idle"]:
			var offsets := at + count * FRAME_BYTES
			var frames := []
			for frame in count:
				var from := at + frame * FRAME_BYTES
				var joints: Array[Transform3D] = []
				for joint in JOINTS:
					var local := Transform3D.IDENTITY
					var turning := TURNING.find(joint)
					if turning >= 0:
						var row := []
						for number in 6:
							row.append(p_bytes.decode_s16(from + 30 + turning * 12 + number * 2) / 32767.0)
						var x := Vector3(row[0], row[1], row[2]).normalized()
						var y := Vector3(row[3], row[4], row[5])
						y = (y - x * x.dot(y)).normalized()
						local.basis = Basis(x, y, x.cross(y)).transposed()
					if joint == 0:
						local.origin = _place(p_bytes, from)
					elif joint < 4:
						local.origin = Vector3(p_bytes.decode_s16(from + 12 + (joint - 1) * 6), p_bytes.decode_s16(from + 14 + (joint - 1) * 6),
								p_bytes.decode_s16(from + 16 + (joint - 1) * 6)) / 8192.0
					else:
						local.origin = _place(p_bytes, offsets + (joint - 4) * 12)
					joints.append(local if joint == 0 else joints[PARENTS[joint]] * local)
				frames.append(joints)
			clips[clip_name] = { rate = rate, frames = frames }
		at += count * FRAME_BYTES + 8 * 12
	return clips


static func _place(p_bytes: PackedByteArray, p_at: int) -> Vector3:
	return Vector3(p_bytes.decode_float(p_at), p_bytes.decode_float(p_at + 4), p_bytes.decode_float(p_at + 8))


## A frame seen from a root under the hips that faces +Z: directions of thigh, shin and foot for each leg, and the hips.
static func _pose(p_joints: Array, p_root: Transform3D) -> PackedFloat64Array:
	var into := p_root.affine_inverse()
	var pose := PackedFloat64Array()
	for leg: Array in LEGS:
		for part in 3:
			var along: Vector3 = (into.basis * (p_joints[leg[part + 1]].origin - p_joints[leg[part]].origin)).normalized()
			pose.append_array([along.x, along.y, along.z])
	var hips := into * (p_joints[0] as Transform3D)
	var turn := hips.basis.get_euler()
	pose.append_array([hips.origin.x, hips.origin.y, hips.origin.z, turn.x, turn.y, turn.z])
	return pose


static func _stride(p_clip: Dictionary, p_least_seconds: float, p_most_seconds: float) -> Dictionary:
	var frames: Array = p_clip.frames
	var best := INF
	var from := 0
	var to := 0
	for start in frames.size():
		# A stride starts where the left foot is farthest before the hips.
		var ahead := _ahead(frames[start])
		if start == 0 or start == frames.size() - 1 or ahead < _ahead(frames[start - 1]) or ahead < _ahead(frames[start + 1]):
			continue
		for end in range(start + int(p_least_seconds * p_clip.rate), mini(start + int(p_most_seconds * p_clip.rate), frames.size() - 1)):
			var off := 0.0
			for step: int in [0, -1, 1]:
				var one := _pose(frames[start + step], _under(frames[start + step], frames, start))
				var other := _pose(frames[end + step], _under(frames[end + step], frames, start))
				for number in 18:
					off += (one[number] - other[number]) ** 2
			if off < best:
				best = off
				from = start
				to = end
	var first: Transform3D = frames[from][0]
	var travel: Vector3 = (frames[to][0] as Transform3D).origin - first.origin
	travel.y = 0.0
	var heading := Basis(Vector3.UP, atan2(travel.x, travel.z))
	var poses := []
	for phase in PHASES + 1:
		var at := lerpf(from, to, phase / float(PHASES))
		var one := _pose(frames[int(at)], Transform3D(heading, _flat(first.origin) + travel * (int(at) - from) / float(to - from)))
		var next := mini(int(at) + 1, frames.size() - 1)
		var other := _pose(frames[next], Transform3D(heading, _flat(first.origin) + travel * (next - from) / float(to - from)))
		for number in one.size():
			one[number] = lerpf(one[number], other[number], at - int(at))
		poses.append(one)
	var written := []
	for phase in PHASES:
		var numbers := []
		for number in poses[phase].size():
			numbers.append(snappedf(poses[phase][number] - (poses[PHASES][number] - poses[0][number]) * (phase / float(PHASES) - 0.5), 0.0001))
		written.append(numbers)
	var leg := _leg(frames[from])
	print("a stride of %.3f m in %.3f s, legs of %.3f m, ends %.4f apart" % [travel.length(), (to - from) / p_clip.rate, leg, best])
	return { metres = snappedf(travel.length(), 0.0001), seconds = snappedf((to - from) / p_clip.rate, 0.0001), leg_metres = snappedf(leg, 0.0001), poses = written }


static func _flat(p_place: Vector3) -> Vector3:
	return Vector3(p_place.x, 0.0, p_place.z)


static func _leg(p_joints: Array) -> float:
	return p_joints[4].origin.distance_to(p_joints[5].origin) + p_joints[5].origin.distance_to(p_joints[6].origin)


static func _ahead(p_joints: Array) -> float:
	return ((p_joints[0] as Transform3D).affine_inverse() * p_joints[6].origin).z


static func _under(p_joints: Array, p_frames: Array, p_start: int) -> Transform3D:
	var travel: Vector3 = p_frames[p_frames.size() - 1][0].origin - p_frames[p_start][0].origin
	return Transform3D(Basis(Vector3.UP, atan2(travel.x, travel.z)), _flat(p_joints[0].origin))


static func _standing(p_clip: Dictionary) -> Dictionary:
	var poses := []
	for moment in STANDING:
		var joints: Array = p_clip.frames[60 + moment * 140]
		var facing: Vector3 = (joints[0] as Transform3D).basis.z
		var numbers := []
		for number in _pose(joints, Transform3D(Basis(Vector3.UP, atan2(facing.x, facing.z)), _flat(joints[0].origin))):
			numbers.append(snappedf(number, 0.0001))
		poses.append(numbers)
	return { leg_metres = snappedf(_leg(p_clip.frames[0]), 0.0001), poses = poses }

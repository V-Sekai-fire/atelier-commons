# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The figure of the muscles against the avatar beside it: while she walks, turning as she goes, its ankles are where her
## ankles are, from the hips. The figure turned about and the figure with its legs exchanged must fail. Nothing is
## computed while the figure is off, and while her steps are plain. The limit was written before the first measurement.
## Run in client/:
##   godot --headless --path . --script res://tests/live_muscles/muscles_test.gd -- [--avatar=PATH]

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const LiveMuscles := preload("res://live_muscles/live_muscles.gd")
const MuscleView := preload("res://live_muscles/muscle_view.gd")
const ANKLE_METRES := 0.15
const STEP := 1.0 / 60.0
const AT_THE_ANKLE: Array = [["soleus_l", "tibant_l"], ["soleus_r", "tibant_r"]]
const FEET: PackedStringArray = ["LeftFoot", "RightFoot"]


class Part extends RefCounted:
	var pose := Transform3D.IDENTITY
	var valid := true


var _failed := false


func _check(p_held: bool, p_text: String) -> void:
	print("%s %s" % ["ok  " if p_held else "FAIL", p_text])
	_failed = _failed or not p_held


func _initialize() -> void:
	var path := AvatarCache.default_avatar()
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--avatar="):
			path = argument.get_slice("=", 1)
	_run.call_deferred(path)


func _run(p_path: String) -> void:
	var avatar: Node3D = Avatar.new()
	root.add_child(avatar)
	if not avatar.setup(p_path, Avatar.HEAD_WHOLE):
		quit(1)
		return
	var muscles := LiveMuscles.on(avatar)
	if muscles == null:
		quit(1)
		return
	muscles.finish_opening()
	muscles.native.setting("threaded", 0.0)
	muscles.native.setting("budget_seconds", 0.0)
	var names := PackedStringArray()
	for line: String in (muscles.native.muscles() as String).split("\n", false):
		names.append(line.get_slice(" ", 0))
	var parts: Array = [Part.new(), Part.new(), Part.new()]
	var head := Transform3D(Basis.IDENTITY, Vector3(0.0, 1.5, 0.0))
	var skeleton: Skeleton3D = avatar.skeleton
	var off := PackedFloat64Array([0.0, 0.0, 0.0])
	var counted := 0
	var ticks_off := 0
	var ticks_plain := 0
	for frame in roundi(12.0 / STEP):
		var now := frame * STEP
		if now >= 2.0 and muscles.view == null:
			ticks_off = int(muscles.status()[LiveMuscles.TICKS])
			muscles.show_view(true)
		var walks := now > 1.0 and now < 10.0
		if walks:
			head.basis = Basis(Vector3.UP, -0.25 * (now - 1.0))
			head.origin += head.basis * Vector3(0.0, 0.0, -1.2 * STEP)
		parts[0].pose = head
		parts[1].pose = head * Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(-0.24, -0.66, 0.0))
		parts[2].pose = head * Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(0.24, -0.66, 0.0))
		muscles.clock = 1.0 + now
		var ticks := int(muscles.status()[LiveMuscles.TICKS])
		avatar.follow(parts, 0.0, STEP)
		var plain: bool = muscles._plain
		if plain:
			ticks_plain += int(muscles.status()[LiveMuscles.TICKS]) - ticks
		await process_frame
		if muscles.view == null or plain or muscles.view._image == null or not muscles.view.visible:
			continue
		counted += 1
		var place: Transform3D = muscles.view.global_transform.translated_local(
				-(muscles.view.global_transform.basis.inverse() * (Basis(Vector3.UP, head.basis.get_euler().y + PI) * muscles.view.beside)))
		var hips := (skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("Hips"))).origin
		for side in 2:
			var ankle := (skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(FEET[side]))).origin - hips
			var figure: Array[Vector3] = []
			for whose in [side, 1 - side]:
				var middle := Vector3.ZERO
				for muscle: String in AT_THE_ANKLE[whose]:
					var pixel: Color = muscles.view._image.get_pixel(MuscleView.POINTS - 1, names.find(muscle))
					middle += Vector3(pixel.r, pixel.g, pixel.b) * 0.5
				figure.append(place * middle - Vector3(place.origin.x, hips.y, place.origin.z))
			var about := Vector3(-figure[0].x, figure[0].y, -figure[0].z)
			off[0] += figure[0].distance_to(ankle) * 0.5
			off[1] += about.distance_to(ankle) * 0.5
			off[2] += figure[1].distance_to(ankle) * 0.5
	_check(ticks_off == 0, "nothing is computed while the figure is off: %d ticks" % ticks_off)
	_check(ticks_plain == 0, "nothing is computed for plain steps: %d ticks" % ticks_plain)
	_check(counted > 300, "%d of 600 frames of the walk have muscles" % counted)
	var count := maxi(counted, 1)
	_check(off[0] / count < ANKLE_METRES, "the figure's ankles are %.0f mm from hers, limit %.0f" % [off[0] / count * 1e3, ANKLE_METRES * 1e3])
	_check(off[1] / count > ANKLE_METRES, "control, the figure turned about: %.0f mm" % (off[1] / count * 1e3))
	_check(off[2] / count > ANKLE_METRES, "control, its legs exchanged: %.0f mm" % (off[2] / count * 1e3))
	print("FAIL" if _failed else "PASS")
	quit(int(_failed))

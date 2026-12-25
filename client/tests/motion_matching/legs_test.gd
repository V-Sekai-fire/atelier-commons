# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The hips and legs of an avatar against limits, measured on its skeleton while the scripted person walks about, with
## frames of uneven length. Run in client/:
##   godot --headless --path . --script res://tests/motion_matching/legs_test.gd -- [--avatar=PATH] [--rate=144]
##         [--control=planting|floor|swapped|stretch] [--trace=FILE]
## Prints the numbers and PASS or FAIL. With --control the defect is planted, and the run is to end in FAIL.

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const SkeletonProbe := preload("res://cube_sandbox/skeleton_probe.gd")
const AvatarLegs := preload("res://motion_matching/avatar_legs.gd")
const ScriptedPerson := preload("scripted_person.gd")

const PLANTED_SLIDE_MOST := 0.005
const SOLE_OFF_FLOOR_MOST := 0.010
const KNEE_BACK_MOST_DEGREES := 0.5
const HEAD_OFF_MOST := 0.0005
## Of its length at rest, for every bone and for the trunk from the hips to the neck.
const BONE_STRETCH_MOST := 0.005
## Frames are so much shorter or longer than the mean, over and over.
const UNEVEN: Array[float] = [1.0, 0.6, 1.4, 1.0, 0.8, 1.9, 0.3, 1.0]
const RAISED := 0.05
const LEGS: Array = [["LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "LeftToes"], ["RightUpperLeg", "RightLowerLeg", "RightFoot", "RightToes"]]


class Part extends RefCounted:
	var pose := Transform3D.IDENTITY
	var valid := true


var _person := ScriptedPerson.new()
var _avatar: Node3D
var _probe: SkeletonModifier3D
var _parts: Array = [Part.new(), Part.new(), Part.new()]
var _rate := 144.0
var _control := ""
var _path := ""
var _trace: FileAccess
var _now := 0.0
var _frame := 0
var _delta := 0.0
var _slide := 0.0
var _slide_at := ""
var _off_floor := 0.0
var _off_floor_at := ""
var _under_floor := 0.0
var _under_floor_at := ""
var _knee_back := 0.0
var _knee_back_at := ""
var _head_off := 0.0
var _stretch := 0.0
var _stretch_at := ""
var _heights: Array = []
var _heights_before: Array = []
var _rise_most: Array = [0.0, 0.0, 0.0]
var _touch: Array = [{}, {}]
var _planted_frames := 0
## For each foot, the vertices of its lowest 3 cm at rest, in the space of the bone that moves them.
var _shoes: Array = [{}, {}]
var _shoe_over := 0.0
var _shoe_over_at := ""
var _shoe_under := 0.0
var _shoe_under_at := ""
## For each foot, the heel, the ball and the tip of its sole, each as [bone, the place in the space of that bone].
var _soles: Array = [[], []]
var _glides := 0
var _sole_before: Array = [null, null]
var _before: Array = []
var _switch_steps: Array = []
var _steps: Array = []
var _turns: Array = []
var _switch_turns: Array = []
var _knee_speeds: Array = []


func _initialize() -> void:
	_path = AvatarCache.default_avatar()
	for argument in OS.get_cmdline_user_args():
		var value := argument.get_slice("=", 1)
		match argument.get_slice("=", 0):
			"--avatar": _path = value
			"--rate": _rate = float(value)
			"--control": _control = value
			"--trace": _trace = FileAccess.open(value, FileAccess.WRITE)


func _begin() -> bool:
	_avatar = Avatar.new()
	root.add_child(_avatar)
	if not _avatar.setup(_path) or _avatar.legs == null:
		print("FAIL no avatar with legs at %s" % _path)
		return false
	var legs: Node3D = _avatar.legs
	legs.planting = _control != "planting"
	if _control == "swapped":
		var rows: Array = AvatarLegs._rows(AvatarLegs.DRIVE)
		for row: Dictionary in rows:
			if row.part.begins_with("Left"):
				row.part = "Right" + row.part.trim_prefix("Left")
			elif row.part.begins_with("Right"):
				row.part = "Left" + row.part.trim_prefix("Right")
		legs._rig(_avatar, rows)
	if _control == "stretch":
		var stretcher: SkeletonModifier3D = preload("res://cube_sandbox/avatar_pose_modifier.gd").new()
		stretcher.set("pose", _stretch_chest)
		_avatar.skeleton.add_child(stretcher)
	var points: Array[Dictionary] = AvatarLegs.shoe_points(_avatar)
	for side in 2:
		var low := INF
		for bone: int in points[side]:
			for point: Vector3 in points[side][bone]:
				low = minf(low, point.y)
		for bone: int in points[side]:
			var from: Transform3D = _avatar.skeleton.get_bone_global_rest(bone).affine_inverse()
			_shoes[side][bone] = Array(points[side][bone]).filter(func(p_point: Vector3) -> bool: return p_point.y < low + 0.03).map(
					func(p_point: Vector3) -> Vector3: return from * p_point)
	var soles: PackedFloat64Array = legs._soles()
	for side in 2:
		var foot: int = _avatar.skeleton.find_bone(LEGS[side][2])
		var toe: int = _avatar.skeleton.find_bone(LEGS[side][3])
		var ankle: Vector3 = _avatar.skeleton.get_bone_global_rest(foot).origin
		var joint: Vector3 = _avatar.skeleton.get_bone_global_rest(toe).origin
		var floor_at: float = ankle.y - (soles[4 * side] if soles[4 * side] > 0.0 else ankle.y)
		print("  the %s sole: ankle %.3f m over it, heel %.3f m behind, tip %.3f m before the toe joint%s" % [["left", "right"][side], soles[4 * side],
				soles[4 * side + 1], soles[4 * side + 2], ", stiff" if soles[4 * side + 3] != 0.0 else ""])
		for point: Array in [[foot, Vector3(ankle.x, floor_at, ankle.z - soles[4 * side + 1])], [toe, Vector3(joint.x, floor_at, joint.z)],
				[toe, Vector3(joint.x, floor_at, joint.z + soles[4 * side + 2])]]:
			_soles[side].append([point[0], _avatar.skeleton.get_bone_global_rest(point[0]).affine_inverse() * point[1]])
	# A frame here is as short as this machine makes it: the matcher gets the time it has in a real one.
	legs._matcher.legs_wait()
	_probe = SkeletonProbe.on(_avatar.skeleton)
	_probe.read.connect(_measure)
	return true


## What the spine did while it gave way to the legs.
func _stretch_chest() -> void:
	var skeleton: Skeleton3D = _avatar.skeleton
	var chest := skeleton.find_bone("Chest")
	skeleton.set_bone_pose_position(chest, skeleton.get_bone_pose_position(chest) * 1.16)


func _process(_p_delta: float) -> bool:
	if _avatar == null:
		if not _begin():
			quit(1)
			return true
		return false
	if _now >= _person.seconds:
		quit(_report())
		return true
	_delta = UNEVEN[_frame % UNEVEN.size()] / _rate
	_frame += 1
	_now += _delta
	var head := _person.at(_now)
	_parts[0].pose = head
	var body := Transform3D(Basis(Vector3.UP, head.basis.get_euler().y), head.origin)
	_parts[1].pose = body * Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(-0.24, -0.66, -0.06))
	_parts[2].pose = body * Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(0.24, -0.66, -0.06))
	_avatar.frame.moment = _now
	_avatar.follow(_parts, RAISED if _control == "floor" else 0.0, _delta)
	return false


## The lowest of the shoes' own vertices in this frame, for each foot: the picture's sole, not the one the legs reckon with.
func _measure_shoes(p_place: Transform3D) -> void:
	for side in 2:
		var lowest := INF
		for bone: int in _shoes[side]:
			var to: Transform3D = p_place * _probe.poses[bone]
			for point: Vector3 in _shoes[side][bone]:
				lowest = minf(lowest, (to * point).y)
		if -lowest > _shoe_under:
			_shoe_under = -lowest
			_shoe_under_at = "%s %.2f s, %s" % [_person.part_at(_now), _now, "planted" if _avatar.legs.feet[side].planted else "in the air"]
		if _avatar.legs.feet[side].planted and lowest > _shoe_over:
			_shoe_over = lowest
			_shoe_over_at = "%s %.2f s" % [_person.part_at(_now), _now]


func _measure() -> void:
	if _frame == 0:
		return
	var skeleton: Skeleton3D = _avatar.skeleton
	var legs: Node3D = _avatar.legs
	var place := skeleton.global_transform
	var part := _person.part_at(_now)
	var switched: bool = legs.matched.switched and not legs.plain
	_measure_shoes(place)
	var line := [_now, part, legs.clip_name(), legs.matched.clip_seconds, int(legs.matched.switched), int(legs.plain), legs.pelvis_drop]
	var head := skeleton.find_bone("Head")
	_head_off = maxf(_head_off, (place * _probe.poses[head].origin).distance_to(place * skeleton.get_bone_global_rest(head).origin))
	var hips := skeleton.find_bone("Hips")
	var neck := skeleton.find_bone("Neck")
	var stretch: float = absf(_probe.poses[hips].origin.distance_to(_probe.poses[neck].origin)
			/ skeleton.get_bone_global_rest(hips).origin.distance_to(skeleton.get_bone_global_rest(neck).origin) - 1.0)
	if stretch > _stretch:
		_stretch = stretch
		_stretch_at = "trunk, %s %.2f s" % [part, _now]
	for bone in skeleton.get_bone_count():
		var parent := skeleton.get_bone_parent(bone)
		var length := skeleton.get_bone_rest(bone).origin.length()
		if bone == hips or parent < 0 or length < 0.005:
			continue
		stretch = absf(_probe.poses[bone].origin.distance_to(_probe.poses[parent].origin) / length - 1.0)
		if stretch > _stretch:
			_stretch = stretch
			_stretch_at = "%s, %s %.2f s" % [skeleton.get_bone_name(bone), part, _now]
	var now: Array = [(place * _probe.poses[hips]).basis.orthonormalized()]
	for side in 2:
		var bones: Array = LEGS[side].map(func(p_name: String) -> int: return skeleton.find_bone(p_name))
		var at: Array = bones.map(func(p_bone: int) -> Vector3: return place * _probe.poses[p_bone].origin)
		var sole: Array = _soles[side].map(func(p_point: Array) -> Vector3: return place * _probe.poses[p_point[0]] * (p_point[1] as Vector3))
		var lower := 0
		for index in 3:
			if sole[index].y < sole[lower].y - 1e-5:
				lower = index
		if sole[lower].y < _under_floor:
			_under_floor = sole[lower].y
			_under_floor_at = "%s %.2f s" % [part, _now]
		var foot: RefCounted = legs.feet[side]
		# With planting off nothing is locked, and a foot counts as down where it is low, as a person sees it.
		var down: bool = foot.planted if _control != "planting" else sole[lower].y < 0.02
		# A foot that glides along the floor without being planted slides too.
		if not down and sole[lower].y < 0.004 and _sole_before[side] != null:
			var before: Vector3 = _sole_before[side]
			if Vector2(sole[lower].x - before.x, sole[lower].z - before.z).length() / _delta > 0.25:
				_glides += 1
		_sole_before[side] = sole[lower]
		if down:
			_planted_frames += 1
			if absf(sole[lower].y) > absf(_off_floor):
				_off_floor = sole[lower].y
				_off_floor_at = "%s %.2f s" % [part, _now]
			if not _touch[side].has(lower):
				_touch[side] = {lower: sole[lower]}
			var from: Vector3 = _touch[side][lower]
			var slide := Vector2(sole[lower].x - from.x, sole[lower].z - from.z).length()
			if slide > _slide:
				_slide = slide
				_slide_at = "%s %.2f s" % [part, _now]
		else:
			_touch[side] = {}
		# A knee bends one way: seen along its hinge, the shin turns back from the thigh.
		var thigh: Vector3 = at[1] - at[0]
		var shin: Vector3 = at[2] - at[1]
		var hinge: Vector3 = ((place * _probe.poses[bones[0]]).basis * skeleton.get_bone_global_rest(bones[0]).basis.inverse() * Vector3.RIGHT).normalized()
		var bend := rad_to_deg(atan2(thigh.cross(shin).dot(hinge), thigh.dot(shin)))
		if -bend > _knee_back:
			_knee_back = -bend
			_knee_back_at = "%s %.2f s" % [part, _now]
		now.append(at[2])
		now.append(bend)
		line.append_array([int(foot.planted), at[2].x, at[2].y, at[2].z, bend, at[0].x, at[0].z])
	var origin: Vector3 = legs.matched.origin
	line.append_array([origin.x, origin.z, legs.matched.yaw, _delta])
	var heights: Array = [(place * _probe.poses[hips].origin).y, (place * _probe.poses[skeleton.find_bone("Chest")].origin).y,
			(place * _probe.poses[head].origin).y]
	if part == "walk" and _now > 2.5:
		_heights.append(heights)
	if _heights_before.size() == 3:
		for index in 3:
			_rise_most[index] = maxf(_rise_most[index], absf(heights[index] - _heights_before[index]) * 1e3)
	_heights_before = heights
	if not _before.is_empty():
		var turned: float = rad_to_deg((_before[0] as Basis).get_rotation_quaternion().angle_to((now[0] as Basis).get_rotation_quaternion()))
		var moved := maxf((now[1] as Vector3).distance_to(_before[1]), (now[3] as Vector3).distance_to(_before[3])) * 1e3
		(_switch_steps if switched else _steps).append(moved)
		(_switch_turns if switched else _turns).append(turned)
		line.append_array([moved, turned, heights[0], heights[1], heights[2]])
	_before = now
	if _trace != null:
		_trace.store_line(",".join(line.map(func(p_value: Variant) -> String: return "%.5f" % p_value if p_value is float else str(p_value))))


static func _spread(p_values: Array) -> String:
	if p_values.is_empty():
		return "none"
	var sorted := p_values.duplicate()
	sorted.sort()
	return "median %.1f, 95 in 100 under %.1f, most %.1f" % [sorted[sorted.size() / 2], sorted[int(sorted.size() * 0.95)], sorted[-1]]


func _report() -> int:
	var legs: Node3D = _avatar.legs
	var counts: PackedFloat64Array = legs.counts
	print("%s: %d frames of a mean %.2f ms, uneven" % [_path.get_file(), _frame, _now / _frame * 1e3])
	var failed := 0
	for check: Array in [
		["a planted foot slides", _slide, PLANTED_SLIDE_MOST, "m", _slide_at],
		["a planted sole is off the floor", absf(_off_floor), SOLE_OFF_FLOOR_MOST, "m", _off_floor_at],
		["any sole is under the floor", -_under_floor, SOLE_OFF_FLOOR_MOST, "m", _under_floor_at],
		["the shoe's mesh is over the floor under a planted foot", _shoe_over, SOLE_OFF_FLOOR_MOST, "m", _shoe_over_at],
		["the shoe's mesh is under the floor", _shoe_under, SOLE_OFF_FLOOR_MOST, "m", _shoe_under_at],
		["a knee bends backwards", _knee_back, KNEE_BACK_MOST_DEGREES, "degrees", _knee_back_at],
		["the head is off its place", _head_off, HEAD_OFF_MOST, "m", ""],
		["a bone is longer or shorter than at rest", _stretch, BONE_STRETCH_MOST, "of it", _stretch_at],
	]:
		var holds: bool = check[1] <= check[2]
		failed += int(not holds)
		print("  %s  %s by at most %.5f %s (limit %s) %s" % ["ok  " if holds else "FAIL", check[0], check[1], check[3], check[2], check[4]])
	print("  a foot is on the floor and not planted in %.1f of 100 frames, planted in %.1f" % [_glides * 50.0 / _frame, _planted_frames * 50.0 / _frame])
	if _planted_frames < _frame / 2:
		failed += 1
		print("  FAIL no foot is planted in most frames")
	print("  an ankle goes, mm in a frame: at a switch of clips %s (%d); else %s" % [_spread(_switch_steps), _switch_steps.size(), _spread(_steps)])
	print("  the pelvis turns, degrees in a frame: at a switch %s; else %s" % [_spread(_switch_turns), _spread(_turns)])
	for index in 3:
		var all: Array = _heights.map(func(p_heights: Array) -> float: return p_heights[index])
		print("  in the steady walk the %s goes up and down by %.1f mm; at most %.1f mm in a frame of the whole script" % [
				["pelvis", "chest", "head"][index], (all.max() - all.min()) * 1e3, _rise_most[index]])
	if counts.size() > 4:
		print("  stood still %.1f s; moved with the matched pose %.1f s and with plain steps %.1f s, which began %d times:" % [counts[0], counts[1], counts[2], counts[3]])
		for index in AvatarLegs.FAULTS.size():
			print("    %s: %d (found in %d frames)" % [AvatarLegs.FAULTS[index], counts[4 + index], counts[4 + AvatarLegs.FAULTS.size() + index]])
	print("FAIL" if failed > 0 else "PASS")
	return 1 if failed > 0 else 0

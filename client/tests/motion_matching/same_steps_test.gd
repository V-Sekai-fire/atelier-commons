# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Whoever draws a person, how often and from which moment on, sees the same foot come down and let go in the same steps
## of the world, 64 a second. One whose steps lie off the world's is the control, and is to be caught.
##   godot --headless --path . --script res://tests/motion_matching/same_steps_test.gd -- [--avatar=PATH]

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const ScriptedPerson := preload("scripted_person.gd")
const UNEVEN: Array[float] = [1.0, 0.6, 1.4, 1.0, 0.8, 1.9, 0.3, 1.0]
const STEP_SECONDS := 1.0 / 64.0
## Frames a second, the moment of the first, how far its clock is off the world's (steps).
const VIEWERS: Array[Array] = [[144.0, 1.0 / 144.0, 0.0], [90.0, 1.0 / 90.0, 0.0], [72.0, 1.0 / 72.0, 0.0], [72.0, 0.31, 0.0], [90.0, 0.7, 0.0], [144.0, 1.2, 0.0], [90.0, 1.0 / 90.0, 0.4]]
## Before this somebody who comes into view comes down on both feet, whenever that is.
const STANDS_SECONDS := 1.45


class Part extends RefCounted:
	var pose := Transform3D.IDENTITY
	var valid := true


var _person := ScriptedPerson.new()
var _path := ""


func _initialize() -> void:
	_path = AvatarCache.default_avatar()
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--avatar="):
			_path = argument.get_slice("=", 1)


## Every plant and lift as [the step, the side], or null without legs.
func _watch(p_rate: float, p_start: float, p_off: float) -> Variant:
	var avatar: Node3D = Avatar.new()
	root.add_child(avatar)
	if not avatar.setup(_path) or avatar.legs == null:
		return null
	avatar.set_springs_enabled(false)
	avatar.legs.number = 7
	avatar.legs._matcher.legs_wait()
	var parts: Array = [Part.new(), Part.new(), Part.new()]
	parts[1].valid = false
	parts[2].valid = false
	var events: Array = []
	var turned: Array[int] = [0, 0]
	var now := p_start
	var index := 0
	while now < _person.seconds:
		var delta := UNEVEN[index % UNEVEN.size()] / p_rate
		parts[0].pose = _person.at(now)
		avatar.frame.moment = now + p_off * STEP_SECONDS
		avatar.follow(parts, 0.0, delta)
		for side in 2:
			var at: int = avatar.legs.feet[side].turned_at
			if at != turned[side]:
				turned[side] = at
				if at * STEP_SECONDS > STANDS_SECONDS:
					events.append([at, side])
		index += 1
		now += UNEVEN[index % UNEVEN.size()] / p_rate
	avatar.free()
	events.sort()
	return events


func _process(_p_delta: float) -> bool:
	var failed := 0
	var first: Array = []
	for viewer: Array in VIEWERS:
		var said: Variant = _watch(viewer[0], viewer[1], viewer[2])
		if said == null:
			print("FAIL no avatar with legs at %s" % _path)
			quit(1)
			return true
		var events: Array = said
		if first.is_empty():
			first = events
		var same := 0
		var apart := 0
		while same < mini(first.size(), events.size()) and first[same][1] == events[same][1] and absi(first[same][0] - events[same][0]) <= 1:
			apart = maxi(apart, absi(first[same][0] - events[same][0]))
			same += 1
		var all := same == first.size() and same == events.size() and not events.is_empty()
		var wanted: bool = viewer[2] == 0.0
		failed += int(all != wanted)
		print("  %s  %3.0f frames a second from %.3f s, clock off by %.1f steps: %d plants and lifts, %d as the first has them, at most %d steps apart%s" % [
				"ok  " if all == wanted else "FAIL", viewer[0], viewer[1], viewer[2], events.size(), same, apart,
				"" if all else "; the first other one at %.2f s, %s" % [events[mini(same, events.size() - 1)][0] * STEP_SECONDS,
				_person.part_at(events[mini(same, events.size() - 1)][0] * STEP_SECONDS)]])
	print("SAME_STEPS_%s" % ("FAIL" if failed > 0 else "PASS"))
	quit(1 if failed > 0 else 0)
	return true

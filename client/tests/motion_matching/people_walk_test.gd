# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## What the legs of eight people cost the main thread, in frames of the real rate, and what a change of level looks
## like. Run in client/:
##   godot --headless --path . --script res://tests/motion_matching/people_walk_test.gd -- [--avatar=PATH] [--people=8]
##         [--rate=144] [--seconds=20] [--limit=MILLISECONDS]
## Prints the cost at each level and PASS or FAIL.

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const AvatarLegs := preload("res://motion_matching/avatar_legs.gd")
const ScriptedPerson := preload("scripted_person.gd")
const LEVELS: PackedStringArray = ["near", "middle", "far"]
## An ankle goes no farther in a frame where the level changes than a running one does.
const LEVEL_JUMP_MOST := 0.06


class Part extends RefCounted:
	var pose := Transform3D.IDENTITY
	var valid := true


var _person := ScriptedPerson.new()
var _avatars: Array[Node3D] = []
var _legs: Array[Node3D] = []
var _people := 8
var _rate := 144.0
var _seconds := 20.0
var _limit := 0.5
var _path := ""
var _now := 0.0
var _frame := 0
var _spent: Array = [[], [], []]
var _native: Array = [[], [], []]
var _bones_spent := 0
var _jump := 0.0
var _before: Array = []


func _initialize() -> void:
	_path = AvatarCache.default_avatar()
	for argument in OS.get_cmdline_user_args():
		var value := argument.get_slice("=", 1)
		match argument.get_slice("=", 0):
			"--avatar": _path = value
			"--people": _people = int(value)
			"--rate": _rate = float(value)
			"--seconds": _seconds = float(value)
			"--limit": _limit = float(value)
	Engine.max_fps = int(_rate)


func _process(p_delta: float) -> bool:
	if _avatars.is_empty():
		for index in _people:
			var avatar: Node3D = Avatar.new()
			root.add_child(avatar)
			if not avatar.setup(_path, Avatar.HEAD_WHOLE) or avatar.legs == null:
				print("FAIL no avatar with legs at %s" % _path)
				quit(1)
				return true
			avatar.set_springs_enabled(false)
			# Stepped here, and not by follow(), to be timed alone.
			_legs.append(avatar.legs)
			avatar.legs = null
			_avatars.append(avatar)
		return false
	var level := int(_now / (_seconds / 6.0)) % 3
	if _now >= _seconds:
		quit(_report())
		return true
	_now += p_delta
	_frame += 1
	var microseconds := 0
	for index in _people:
		var parts: Array = [Part.new(), Part.new(), Part.new()]
		var head := _person.at(fposmod(1.5 + _now + index * 4.7, _person.seconds))
		head.origin.x += index * 2.0
		parts[0].pose = head
		parts[1].valid = false
		parts[2].valid = false
		_avatars[index].follow(parts, 0.0, p_delta)
		var began := Time.get_ticks_usec()
		_legs[index].step(_avatars[index].frame, level)
		microseconds += Time.get_ticks_usec() - began
	var ankles: Array = []
	for legs in _legs:
		for foot: RefCounted in legs.feet:
			ankles.append(foot.place)
	if _frame > 30:
		_spent[level].append(microseconds)
		_native[level].append(_bones())
		if level != int((_now - p_delta) / (_seconds / 6.0)) % 3:
			for index in ankles.size():
				_jump = maxf(_jump, (ankles[index] as Vector3).distance_to(_before[index]))
	_before = ankles
	return false


## What setting the bones took, in the frame before.
func _bones() -> int:
	var sum := 0
	for legs in _legs:
		sum += legs.bones_microseconds
	return sum


static func _at(p_values: Array, p_share: float) -> float:
	var sorted := p_values.duplicate()
	sorted.sort()
	return sorted[int((sorted.size() - 1) * p_share)] / 1e3


func _report() -> int:
	var failed := 0
	print("%d people, %d frames, %.2f ms a frame asked for" % [_people, _frame, 1e3 / _rate])
	for level in 3:
		var all: Array = []
		for index in _spent[level].size():
			all.append(_spent[level][index] + _native[level][index])
		var p95 := _at(all, 0.95)
		var holds := p95 < _limit
		failed += int(not holds)
		print("  %s  %-6s all of them take the main thread %.3f ms (median), %.3f ms (95 in 100), %.3f ms (most); limit %.2f; of it the bones %.3f ms; a person %.1f us" % [
				"ok  " if holds else "FAIL", LEVELS[level], _at(all, 0.5), p95, _at(all, 1.0), _limit, _at(_native[level], 0.5), _at(all, 0.5) / _people * 1e3])
	var smooth := _jump < LEVEL_JUMP_MOST
	failed += int(not smooth)
	print("  %s  an ankle goes at most %.1f mm in a frame that changes the level (limit %.0f)" % ["ok  " if smooth else "FAIL", _jump * 1e3, LEVEL_JUMP_MOST * 1e3])
	print("FAIL" if failed > 0 else "PASS")
	return 1 if failed > 0 else 0

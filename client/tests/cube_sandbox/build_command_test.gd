# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The build command (cube_sandbox/build_command.gd):
##   godot --headless --path . --script res://tests/cube_sandbox/build_command_test.gd
## encode_build then decode_build returns the same fields, the sub_index
## carries type 2 and 76 bytes, and a heartbeat packet is not a build.

const BuildCommand := preload("res://cube_sandbox/build_command.gd")
const ProvisionalCommands := preload("res://cube_sandbox/provisional_commands.gd")

var _problems := PackedStringArray()


func _initialize() -> void:
	var addr := PackedByteArray()
	addr.resize(32)
	for index in 32:
		addr[index] = 3 + index
	var build := {
		zone = 1, gid = 7, player = 42, circle = 9, creator = 13, addr = addr,
		pos_um = [-250000, 1000000, 0],
	}
	var bytes := BuildCommand.encode_build(build)
	if bytes.size() != 100:
		_problems.append("packet size %d != 100" % bytes.size())
	if bytes.decode_u32(48) >> 24 != 128:
		_problems.append("class byte is not COMMAND")
	if bytes.decode_u32(52) != ((76 << 16) | 2):
		_problems.append("sub_index is not (76 << 16) | 2")
	var decoded := BuildCommand.decode_build(bytes)
	for key in ["zone", "gid", "player", "circle", "creator"]:
		if decoded.get(key) != build[key]:
			_problems.append("%s decoded %s != %s" % [key, decoded.get(key), build[key]])
	if decoded.get("pos_um") != build.pos_um:
		_problems.append("pos_um decoded %s != %s" % [decoded.get("pos_um"), build.pos_um])
	if decoded.get("addr") != build.addr:
		_problems.append("addr did not round-trip")
	var party := ProvisionalCommands.encode_party({
		zone = 1, seed = 1, period = 1920, x_micrometres = 0, z_micrometres = 0,
		radius_millimetres = 50000, ticks_to_next_move = 1920,
	})
	if not BuildCommand.decode_build(party).is_empty():
		_problems.append("a party packet decoded as a build")
	if _problems.is_empty():
		print("build_command: all checks passed")
	else:
		for problem in _problems:
			push_error("build_command: " + problem)
	quit(0 if _problems.is_empty() else 1)


func _process(_delta: float) -> bool:
	return true

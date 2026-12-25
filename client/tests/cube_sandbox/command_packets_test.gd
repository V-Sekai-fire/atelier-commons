# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The party, the Like, LAYER, the session's commands, requests and answers, against the known answers that
## gates/scripts/command_vectors.py writes (layers/vsekaiCommons/design/command_vectors.json). Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/command_packets_test.gd [-- --vectors=DIR]
## Each packet decodes to the fields beside it and encodes back; each refused packet is refused; a request is the
## bytes this client sends; the feed takes none of them for a cube. The control: a changed byte in each packet.

const Commands := preload("res://cube_sandbox/command_packets.gd")
const CubeFeed := preload("res://cube_sandbox/cube_feed.gd")
const CubeHold := preload("res://cube_sandbox/cube_hold.gd")
const TYPES := {
	party = Commands.TYPE_PARTY, like = Commands.TYPE_LIKE, layer = Commands.TYPE_LAYER, hello = Commands.TYPE_HELLO,
	welcome = Commands.TYPE_WELCOME, redirect = Commands.TYPE_REDIRECT, bye = Commands.TYPE_BYE,
}
const OPERATIONS := { grab = CubeHold.OP_GRAB, state = CubeHold.OP_STATE, release = CubeHold.OP_RELEASE, reset = CubeHold.OP_RESET }

var _checks := 0
var _problems := PackedStringArray()


func _require(p_holds: bool, p_what: String) -> void:
	_checks += 1
	if not p_holds:
		_problems.append(p_what)


## The whole number of a decimal text of up to 64 bits, as the script holds it.
static func _bits(p_text: String) -> int:
	var value := 0
	for digit in p_text.trim_prefix("-"):
		value = value * 10 + int(digit)
	return -value if p_text.begins_with("-") else value


static func _agrees(p_vector: Dictionary, p_bytes: PackedByteArray) -> bool:
	var read := Commands.decode(TYPES[p_vector.command], p_bytes)
	if read.size() != p_vector.fields.size():
		return false
	for field: String in p_vector.fields:
		var wanted: Variant = p_vector.fields[field]
		if read[field] is PackedByteArray:
			wanted = String(wanted).hex_decode()
		else:
			wanted = _bits(wanted) if wanted is String else int(wanted)
		if read[field] != wanted:
			return false
	return Commands.encode(TYPES[p_vector.command], read) == p_bytes


func _initialize() -> void:
	var directory := ProjectSettings.globalize_path("res://").path_join("../layers/vsekaiCommons/design")
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--vectors="):
			directory = argument.trim_prefix("--vectors=")
	var vectors: Variant = JSON.parse_string(FileAccess.get_file_as_string(directory.path_join("command_vectors.json")))
	if not vectors is Dictionary:
		print("COMMAND_PACKETS_FAIL no vectors in ", directory)
		quit(1)
		return
	var feed := CubeFeed.new()
	var caught := 0
	for vector: Dictionary in vectors.packets:
		var bytes := String(vector.hex).hex_decode()
		_require(_agrees(vector, bytes), "%s, %s" % [vector.command, vector.name])
		_require((TYPES[vector.command] in Commands.FROM_AUTHORITY) == (vector.from == "authority"), "%s is from the other side" % vector.command)
		for type: int in Commands.RUNS:
			_require(type == TYPES[vector.command] or Commands.decode(type, bytes).is_empty(), "%s is also taken as %d" % [vector.command, type])
		feed.receive_datagram(bytes)
		var changed := bytes.duplicate()
		changed[4] ^= 1
		caught += int(not _agrees(vector, changed))
	_require(caught == vectors.packets.size(), "control: a changed byte was caught in %d of %d" % [caught, vectors.packets.size()])
	_require(feed.cubes.is_empty() and feed.last_heartbeat.is_empty(), "the feed took a command for a cube or a heartbeat")
	for vector: Dictionary in vectors.refused:
		for type: int in Commands.RUNS:
			if (type in Commands.FROM_AUTHORITY) == (vector.from == "authority"):
				_require(Commands.decode(type, String(vector.hex).hex_decode()).is_empty(), "taken, and it must be refused: %s" % vector.name)
	var asked := 0
	for vector: Dictionary in vectors.requests:
		if vector.identity == null:
			asked += 1
			_require(CubeHold.request(OPERATIONS[vector.operation], int(vector.zone), int(vector.gid), int(vector.player))
					== String(vector.hex).hex_decode(), "another request to %s" % vector.operation)
	for vector: Dictionary in vectors.answers:
		var read := CubeHold.reply(String(vector.hex).hex_decode())
		if vector.identity == null:
			_require(read.get("gid") == int(vector.gid), "an answer of another cube: %s" % vector.answer)
			_require((read.get("outcome") == CubeHold.OUTCOME_BUSY) == (vector.answer == "busy")
					and (read.get("outcome") == CubeHold.OUTCOME_PENDING) == (vector.answer == "pending")
					and (read.get("outcome") == CubeHold.OUTCOME_COMMITTED) == (vector.answer == "committed"), "%s is read as another answer" % vector.answer)
	_require(asked > 0 and not vectors.answers.is_empty() and not vectors.refused.is_empty(), "an empty list")
	print("%d checks, %d problems; a changed byte was caught in %d of %d packets" % [_checks, _problems.size(), caught, vectors.packets.size()])
	print("COMMAND_PACKETS_PASS" if _problems.is_empty() else "COMMAND_PACKETS_FAIL %s" % "; ".join(_problems))
	quit(0 if _problems.is_empty() else 1)

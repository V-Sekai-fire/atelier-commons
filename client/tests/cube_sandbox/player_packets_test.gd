# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The packets and the arithmetic of a person on the tick against the known answers that gates/scripts/
## player_vectors.py writes (layers/vsekaiCommons/design/player_vectors.json). Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/player_packets_test.gd [-- --vectors=DIR]
## Each packet decodes to the fields written beside it and encodes back to its bytes; each refused packet is refused;
## each step and each part that is taken up comes out as written, and a step goes as far as the contract's dead reckoning says
## (motion_predict.gd). Control: with one byte of a packet changed, every packet must be reported.

const Packets := preload("res://cube_sandbox/player_packets.gd")
const EntityPacket := preload("res://cube_sandbox/entity_packet.gd")
const MotionPredict := preload("res://cube_sandbox/motion_predict.gd")

var _checks := 0
var _problems := 0


func _require(p_holds: bool, p_what: String) -> void:
	_checks += 1
	if not p_holds:
		_problems += 1
		print("PLAYER_PACKETS problem: ", p_what)


## A u64 written in decimal, as the int that holds its bits.
static func _bits(p_text: String) -> int:
	var value := 0
	for index in p_text.length():
		value = value * 10 + p_text.unicode_at(index) - 48
	return value


static func _whole(p_list: Array) -> Array[int]:
	var read: Array[int] = []
	for value: Variant in p_list:
		if value is String and value == "-9223372036854775808":
			read.append(Packets.INT64_LEAST) # to_int stops at the largest positive number on its way there
		else:
			read.append((value as String).to_int() if value is String else int(value))
	return read


## Whether the packet says what is written beside it, and is made of it again.
static func _agrees(p_vector: Dictionary, p_bytes: PackedByteArray) -> bool:
	var wanted := { zone = int(p_vector.zone), player = int(p_vector.player), tick = _bits(p_vector.tick) }
	var read := {}
	var again := PackedByteArray()
	if p_vector.kind == "move":
		wanted.direction = Vector2i(int(p_vector.direction[0]), int(p_vector.direction[1]))
		wanted.parts = int(p_vector.parts)
		var earlier: Array[Vector2i] = []
		for index in p_vector.earlier.size() / 2:
			earlier.append(Vector2i(int(p_vector.earlier[2 * index]), int(p_vector.earlier[2 * index + 1])))
		wanted.earlier = earlier
		wanted.crossed = int(p_vector.crossed)
		wanted.tick_there = _bits(p_vector.tick_there)
		wanted.zone_there = int(p_vector.zone_there)
		read = Packets.decode_move(p_bytes)
		again = Packets.encode_move(wanted.zone, wanted.player, wanted.tick, wanted.direction, wanted.parts, earlier, wanted.crossed, wanted.tick_there,
				wanted.zone_there)
	else:
		wanted.position_micrometres = _whole(p_vector.position_um)
		wanted.velocity_codes = _whole(p_vector.velocity)
		if p_vector.has("hlc"):
			wanted.hlc = _bits(p_vector.hlc)
		if p_vector.kind == "avatar":
			wanted.parts = int(p_vector.parts)
			wanted.input_tick = _bits(p_vector.input_tick)
			wanted.crossings = int(p_vector.crossings)
			read = Packets.decode_avatar(p_bytes)
			again = Packets.encode_avatar(wanted)
		else:
			wanted.part = int(p_vector.part)
			wanted.rotation_codes = _whole(p_vector.rotation)
			if p_vector.from == "client":
				wanted.root_micrometres = _whole(p_vector.root_um)
				read = Packets.decode_client_part(p_bytes)
				again = Packets.encode_client_part(wanted)
			else:
				wanted.turning = _whole(p_vector.turning)
				read = Packets.decode_part(p_bytes)
				again = Packets.encode_part(wanted)
	for field: String in wanted:
		if read.get(field) != wanted[field]:
			return false
	return again == p_bytes


func _initialize() -> void:
	var directory := ProjectSettings.globalize_path("res://").path_join("../layers/vsekaiCommons/design")
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--vectors="):
			directory = argument.trim_prefix("--vectors=")
	var vectors: Variant = JSON.parse_string(FileAccess.get_file_as_string(directory.path_join("player_vectors.json")))
	if not vectors is Dictionary:
		print("PLAYER_PACKETS_FAIL no vectors in ", directory)
		quit(1)
		return
	var caught := 0
	for vector: Dictionary in vectors.packets:
		var bytes := String(vector.hex).hex_decode()
		_require(_agrees(vector, bytes), "%s, %s" % [vector.kind, vector.name])
		var changed := bytes.duplicate()
		changed[13] ^= 1
		caught += int(not _agrees(vector, changed))
	_require(caught == vectors.packets.size(), "control: a changed byte was caught in %d of %d" % [caught, vectors.packets.size()])
	for vector: Dictionary in vectors.refused:
		var bytes := String(vector.hex).hex_decode()
		var read := Packets.decode_client_part(bytes) if vector.from == "client" else Packets.decode_part(bytes)
		read.merge(Packets.decode_move(bytes) if vector.from == "client" else Packets.decode_avatar(bytes))
		_require(read.is_empty(), "taken, and it must be refused: %s" % vector.name)
	for vector: Dictionary in vectors.steps:
		var velocity := Packets.velocity_of(Vector2i(int(vector.direction[0]), int(vector.direction[1])))
		var root := _whole(vector.root_um)
		var after := Packets.step_root(root, velocity)
		_require(velocity == _whole(vector.velocity) and after == _whole(vector.after_um), "step %s" % [vector])
		for axis in 3:
			if absi(root[axis]) < 1 << 60:
				_require(after[axis] - root[axis] == MotionPredict.displacement_micrometres(velocity[axis], velocity[axis],
						velocity[axis], velocity[axis], 2), "a step is not dead reckoning's: %s" % [vector])
	for vector: Dictionary in vectors.parts:
		var relayed := Packets.take_up_part(_whole(vector.root_um), _whole(vector.root_velocity), _whole(vector.client_root_um),
				_whole(vector.client_um), _whole(vector.client_velocity))
		_require(relayed[0] == _whole(vector.position_um) and relayed[1] == _whole(vector.velocity), "part %s" % [vector])
	_require(not vectors.refused.is_empty() and not vectors.steps.is_empty() and not vectors.parts.is_empty(), "an empty list")
	print("%d checks, %d problems; a changed byte was caught in %d of %d packets" % [_checks, _problems, caught, vectors.packets.size()])
	print("PLAYER_PACKETS_PASS" if _problems == 0 else "PLAYER_PACKETS_FAIL")
	quit(0 if _problems == 0 else 1)

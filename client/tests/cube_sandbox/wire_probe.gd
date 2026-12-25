# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Prints the wire as this client's codecs have it, one fact to a line that starts with "WIRE ", for
## gates/scripts/wire_contract.py. A field is where the bytes change when it alone is set, or, for what the client only
## reads, the bytes that change it; a number is listed when the decoder takes it. The authority's side prints the same
## lines (gates/scripts/entity_wire_probe.cpp). Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/wire_probe.gd

const EntityPacket := preload("res://cube_sandbox/entity_packet.gd")
const Packets := preload("res://cube_sandbox/player_packets.gd")
const Commands := preload("res://cube_sandbox/command_packets.gd")
const CubeHold := preload("res://cube_sandbox/cube_hold.gd")

const NAMES := {
	position_micrometres = "pos", velocity_codes = "vel", acceleration_codes = "accel", rotation_codes = "rot", part = "sub_index",
	angular_velocity_codes = "ang_vel", outcome = "answer",
}


func _say(p_text: String) -> void:
	print("WIRE ", p_text)


static func _runs(p_places: Array) -> String:
	var runs := PackedStringArray()
	var index := 0
	while index < p_places.size():
		var first: int = p_places[index]
		while index + 1 < p_places.size() and p_places[index + 1] == p_places[index] + 1:
			index += 1
		runs.append("%d-%d" % [first, p_places[index]])
		index += 1
	return ",".join(runs) if not runs.is_empty() else "nowhere"


static func _changed(p_one: PackedByteArray, p_other: PackedByteArray) -> String:
	return _runs(range(p_one.size()).filter(func(p_at: int) -> bool: return p_one[p_at] != p_other[p_at]))


func _message(p_name: String, p_bytes: PackedByteArray) -> void:
	var text := "message %s %d" % [p_name, p_bytes.size()]
	if p_bytes.size() == EntityPacket.SIZE:
		text += " class %d sub_index 0x%08x" % [p_bytes[51], p_bytes.decode_u32(EntityPacket.OFFSET_SUB_INDEX)]
	_say(text)
	for at in p_bytes.size():
		var says_which := p_bytes.size() == EntityPacket.SIZE and at >= 51 and at < 56
		if p_bytes[at] != 0 and not says_which:
			_say("constant %s %d %d" % [p_name, at, p_bytes[at]])


## Each field of p_empty set alone: every number of it to -1, or to 24 bits for a player who is also the owner. p_used is
## what is set beside each, for a field that is only written when another says so.
func _by_writing(p_name: String, p_empty: Dictionary, p_encode: Callable, p_owner := false, p_used := {}) -> void:
	_message(p_name, p_encode.call(p_empty))
	var beside := p_empty.merged(p_used, true)
	var empty: PackedByteArray = p_encode.call(beside)
	for field: Variant in p_empty:
		var written := beside.duplicate(true)
		if p_empty[field] is Array:
			written[field] = [-1, -1, -1]
		elif p_empty[field] is PackedByteArray:
			var filled: PackedByteArray = p_empty[field].duplicate()
			filled.fill(0xff)
			written[field] = filled
		else:
			written[field] = 0xffffff if p_owner and field == "player" else -1
		_say("field %s %s - %s" % [p_name, _changed(empty, p_encode.call(written)), NAMES.get(String(field), String(field))])


## For what the client only reads: each byte changed alone, and the fields that then read differently. A byte whose
## change is refused is one that says which message this is.
func _by_reading(p_name: String, p_bytes: PackedByteArray, p_decode: Callable) -> void:
	_message(p_name, p_bytes)
	var before: Dictionary = p_decode.call(p_bytes)
	var places := {}
	for field: Variant in before:
		places[field] = []
	for at in p_bytes.size():
		var bytes := p_bytes.duplicate()
		bytes[at] ^= 0xff
		var after: Dictionary = p_decode.call(bytes)
		for field: Variant in after:
			if after[field] != before[field]:
				places[field].append(at)
	for field: Variant in places:
		_say("field %s %s - %s" % [p_name, _runs(places[field]), NAMES.get(String(field), String(field))])


static func _command(p_class: int, p_sub_index: int) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(EntityPacket.SIZE)
	bytes.encode_u32(EntityPacket.OFFSET_CLASS_OWNER, p_class << 24)
	bytes.encode_u32(EntityPacket.OFFSET_SUB_INDEX, p_sub_index)
	return bytes


func _initialize() -> void:
	const THREE: Array = [0, 0, 0]
	_by_writing("packet", { gid = 0, position_micrometres = THREE, velocity_codes = THREE, acceleration_codes = THREE, hlc = 0,
			class_owner = 0, sub_index = 0, rotation_codes = THREE }, EntityPacket.encode)
	_by_writing("avatar", { player = 0, position_micrometres = THREE, velocity_codes = THREE, hlc = 0, tick = 0, zone = 0, parts = 0,
			input_tick = 0, crossings = 0 }, Packets.encode_avatar, true)
	_by_writing("trackedPart", { player = 0, position_micrometres = THREE, velocity_codes = THREE, hlc = 0, part = 0,
			rotation_codes = THREE, tick = 0, zone = 0, turning = THREE }, Packets.encode_part, true)
	_by_writing("clientPart", { player = 0, position_micrometres = THREE, velocity_codes = THREE, part = 0, rotation_codes = THREE,
			tick = 0, zone = 0, root_x = 0, root_y = 0, root_z = 0 }, func(p_part: Dictionary) -> PackedByteArray:
				return Packets.encode_client_part(p_part.merged({ root_micrometres = [p_part.root_x, p_part.root_y, p_part.root_z] })), true)
	_by_writing("move", { zone = 0, player = 0, tick = 0, direction_x = 0, direction_z = 0, parts = 0,
			earlier_count = 0, crossed = 0, earlier = 0, tick_there = 0, zone_there = 0 },
			func(p_move: Dictionary) -> PackedByteArray:
				var earlier: Array[Vector2i] = []
				earlier.resize(p_move.earlier_count if p_move.earlier_count >= 0 else Packets.EARLIER_MOST + 1)
				earlier.fill(Vector2i(p_move.earlier, p_move.earlier))
				return Packets.encode_move(p_move.zone, p_move.player, p_move.tick, Vector2i(p_move.direction_x, p_move.direction_z), p_move.parts,
						earlier, p_move.crossed, p_move.tick_there, p_move.zone_there),
			false, { earlier_count = Packets.EARLIER_MOST, crossed = 1 })
	for type: int in Commands.RUNS:
		var fields := {}
		for field: Array in Commands.RUNS[type]:
			var bytes := PackedByteArray()
			bytes.resize(field[1])
			fields[field[0]] = bytes if field[1] > 8 else 0
		_by_writing("command:%d" % type, fields, func(p_fields: Dictionary) -> PackedByteArray:
				return Commands.encode(type, p_fields))
	_by_reading("heartbeat", _command(EntityPacket.CLASS_COMMAND, EntityPacket.HEARTBEAT_SUB_INDEX), EntityPacket.decode_island_heartbeat)
	_by_reading("prop", _command(EntityPacket.CLASS_PROP, 0), EntityPacket.decode_prop_payload)
	_by_writing("request", { operation = 0, zone = 0, gid = 0, player = 0 }, func(p_request: Dictionary) -> PackedByteArray:
			return CubeHold.request(p_request.operation, p_request.zone, p_request.gid, p_request.player))
	var reply := PackedByteArray()
	reply.resize(EntityPacket.REPLY_SIZE)
	_by_reading("answer", reply, CubeHold.reply)
	_numbers()
	quit(0)


func _numbers() -> void:
	for number in 256:
		if EntityPacket.class_of(number << 24) == number:
			_say("class %d" % number)
		var part := { player = 1, position_micrometres = [0, 0, 0], velocity_codes = [0, 0, 0], hlc = 0, part = number,
				rotation_codes = [0, 0, 0], tick = 0, zone = 0 }
		if not Packets.decode_part(Packets.encode_part(part)).is_empty():
			_say("part %d" % number)
	for bit in 16:
		var avatar := { player = 1, position_micrometres = [0, 0, 0], velocity_codes = [0, 0, 0], hlc = 0, tick = 0, zone = 0,
				parts = 1 << bit, input_tick = 0 }
		if not Packets.decode_avatar(Packets.encode_avatar(avatar)).is_empty():
			_say("bit avatar %d" % bit)
		if not Packets.decode_move(Packets.encode_move(0, 1, 0, Vector2i.ZERO, 1 << bit)).is_empty():
			_say("bit move %d" % bit)
	# The client takes any number as an answer. The constants are the numbers it knows by name.
	var constants: Dictionary = CubeHold.new().get_script().get_script_constant_map()
	for constant: String in constants:
		if constant.begins_with("OP_"):
			_say("operation %d" % constants[constant])
		elif constant.begins_with("OUTCOME_"):
			_say("answer %d" % constants[constant])

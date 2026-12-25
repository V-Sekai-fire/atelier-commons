# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## The party, the Like, LAYER and the session's commands, as layers/vsekaiCommons/design/commands.md has them. A
## command's data is one run of 78 bytes, which is bytes 4-39 of the packet and then 56-97; sub_index holds the type in
## its low 16 bits and the bytes used in its high 16. A field is read as a signed whole number where it has 64 bits,
## because the script has no wider one. The client sends none of these yet: no authority on main takes them.

const EntityPacket := preload("entity_packet.gd")
const TYPE_PARTY := 4
const TYPE_LIKE := 5
const TYPE_LAYER := 6
const TYPE_HELLO := 7
const TYPE_WELCOME := 8
const TYPE_REDIRECT := 9
const TYPE_BYE := 10
const RUN_BYTES := 78
const RUN_FIRST_PART_BYTES := 36
const RUN_FIRST_OFFSET := 4
const RUN_SECOND_OFFSET := 56
const PLAYER_MOST := 0xffffff
const SESSION: Array = [[&"zone", 4], [&"player", 4], [&"token", 8]]
## type -> its fields in order, each with its bytes. A field of more than 8 bytes is kept as bytes.
const RUNS := {
	TYPE_PARTY: [[&"zone", 4], [&"seed", 8], [&"period", 8], [&"x", 8], [&"z", 8], [&"radius_millimeters", 4], [&"ticks_to_next_move", 4]],
	TYPE_LIKE: [[&"zone", 4], [&"gid", 4], [&"commit_counter", 8], [&"player", 4]],
	TYPE_LAYER: [[&"zone", 4], [&"player", 4], [&"overlay", 4], [&"identity", 4]],
	TYPE_HELLO: SESSION,
	TYPE_WELCOME: SESSION,
	TYPE_REDIRECT: [[&"zone", 4], [&"owner", 8], [&"address", 16], [&"port", 2], [&"discovery_port", 2], [&"certificate_hash", 32]],
	TYPE_BYE: SESSION,
}
const FROM_AUTHORITY: Array[int] = [TYPE_PARTY, TYPE_WELCOME, TYPE_REDIRECT]


static func encode(p_type: int, p_fields: Dictionary) -> PackedByteArray:
	var run := PackedByteArray()
	for field: Array in RUNS[p_type]:
		if field[1] > 8:
			run.append_array(p_fields[field[0]])
			continue
		for index in int(field[1]):
			run.append((int(p_fields[field[0]]) >> (8 * index)) & 0xff)
	var used := run.size()
	run.resize(RUN_BYTES)
	var bytes := PackedByteArray()
	bytes.resize(RUN_FIRST_OFFSET)
	bytes.append_array(run.slice(0, RUN_FIRST_PART_BYTES))
	bytes.resize(RUN_SECOND_OFFSET)
	bytes.append_array(run.slice(RUN_FIRST_PART_BYTES))
	bytes.resize(EntityPacket.SIZE)
	bytes.encode_u32(EntityPacket.OFFSET_CLASS_OWNER, EntityPacket.CLASS_COMMAND << 24)
	bytes.encode_u32(EntityPacket.OFFSET_SUB_INDEX, (used << 16) | p_type)
	return bytes


## The fields of a command of p_type, or {} when the bytes are not one that a receiver takes.
static func decode(p_type: int, p_bytes: PackedByteArray) -> Dictionary:
	if p_bytes.size() != EntityPacket.SIZE:
		return {}
	var run := p_bytes.slice(RUN_FIRST_OFFSET, RUN_FIRST_OFFSET + RUN_FIRST_PART_BYTES)
	run.append_array(p_bytes.slice(RUN_SECOND_OFFSET, RUN_SECOND_OFFSET + RUN_BYTES - RUN_FIRST_PART_BYTES))
	var fields := {}
	var at := 0
	for field: Array in RUNS[p_type]:
		if field[1] > 8:
			fields[field[0]] = run.slice(at, at + int(field[1]))
		else:
			var value := 0
			for index in int(field[1]):
				value |= run[at + index] << (8 * index)
			fields[field[0]] = value
		at += int(field[1])
	# The fields give back every byte that a command may hold, so another length, or a byte outside the run, does not.
	if encode(p_type, fields) != p_bytes or fields.has(&"player") and (fields.player == 0 or fields.player > PLAYER_MOST):
		return {}
	return fields

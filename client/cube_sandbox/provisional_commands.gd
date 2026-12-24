# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## Two commands that are not in the contract yet, laid out as layers/vsekaiCommons/design/commands.md lays a
## command out, so that the client has something exact to read when an authority sends them. PROVISIONAL: neither
## number is reserved, no authority sends or takes either, and this client sends neither (today's authority would
## take any 100 bytes it does not know for a pushed pose). The types are taken from the top of the range to stay
## clear of the ones the contract will assign.
##
## A command's data is bytes 4-39 then bytes 56-97, one run of 78 bytes; sub_index holds the type in its low 16
## bits and the bytes used in its high 16. Offsets below are into the run.
##   party (type 0x7F01, 44 bytes): zone u32 at 0, seed u64 at 4, period u64 at 12, x i64 at 20 and z i64 at 28 in
##     micrometres, radius u32 at 36 in millimetres, ticks to the next move u32 at 40
##   like (type 0x7F02, 20 bytes): zone u32 at 0, gid u32 at 4, the build's commit counter u64 at 8, the giver's
##     player u32 at 16

const EntityPacket := preload("entity_packet.gd")
const TYPE_PARTY := 0x7f01
const TYPE_LIKE := 0x7f02
const PARTY_BYTES := 44
const LIKE_BYTES := 20
const RUN_BYTES := 78
const RUN_FIRST_PART_BYTES := 36
const RUN_FIRST_OFFSET := 4
const RUN_SECOND_OFFSET := 56


static func _packet(p_type: int, p_used: int, p_run: PackedByteArray) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(EntityPacket.SIZE)
	bytes.encode_u32(EntityPacket.OFFSET_CLASS_OWNER, EntityPacket.CLASS_COMMAND << 24)
	bytes.encode_u32(EntityPacket.OFFSET_SUB_INDEX, (p_used << 16) | p_type)
	for index in RUN_BYTES:
		bytes[_offset(index)] = p_run[index]
	return bytes


static func _offset(p_run_index: int) -> int:
	return RUN_FIRST_OFFSET + p_run_index if p_run_index < RUN_FIRST_PART_BYTES else RUN_SECOND_OFFSET + p_run_index - RUN_FIRST_PART_BYTES


## The run of a command of p_type using p_used bytes, or empty when the bytes are not that command.
static func _run(p_bytes: PackedByteArray, p_type: int, p_used: int) -> PackedByteArray:
	if p_bytes.size() != EntityPacket.SIZE or EntityPacket.class_of(p_bytes.decode_u32(EntityPacket.OFFSET_CLASS_OWNER)) != EntityPacket.CLASS_COMMAND:
		return PackedByteArray()
	if p_bytes.decode_u32(EntityPacket.OFFSET_SUB_INDEX) != ((p_used << 16) | p_type):
		return PackedByteArray()
	var run := PackedByteArray()
	run.resize(RUN_BYTES)
	for index in RUN_BYTES:
		run[index] = p_bytes[_offset(index)]
	return run


static func encode_party(p_party: Dictionary) -> PackedByteArray:
	var run := PackedByteArray()
	run.resize(RUN_BYTES)
	run.encode_u32(0, p_party.zone)
	run.encode_s64(4, p_party.seed)
	run.encode_s64(12, p_party.period)
	run.encode_s64(20, p_party.x_micrometres)
	run.encode_s64(28, p_party.z_micrometres)
	run.encode_u32(36, p_party.radius_millimetres)
	run.encode_u32(40, p_party.ticks_to_next_move)
	return _packet(TYPE_PARTY, PARTY_BYTES, run)


static func decode_party(p_bytes: PackedByteArray) -> Dictionary:
	var run := _run(p_bytes, TYPE_PARTY, PARTY_BYTES)
	if run.is_empty():
		return {}
	return {
		zone = run.decode_u32(0), seed = run.decode_s64(4), period = run.decode_s64(12),
		x_micrometres = run.decode_s64(20), z_micrometres = run.decode_s64(28),
		radius_millimetres = run.decode_u32(36), ticks_to_next_move = run.decode_u32(40),
	}


static func encode_like(p_like: Dictionary) -> PackedByteArray:
	var run := PackedByteArray()
	run.resize(RUN_BYTES)
	run.encode_u32(0, p_like.zone)
	run.encode_u32(4, p_like.gid)
	run.encode_s64(8, p_like.commit_counter)
	run.encode_u32(16, p_like.giver)
	return _packet(TYPE_LIKE, LIKE_BYTES, run)


static func decode_like(p_bytes: PackedByteArray) -> Dictionary:
	var run := _run(p_bytes, TYPE_LIKE, LIKE_BYTES)
	if run.is_empty():
		return {}
	return { zone = run.decode_u32(0), gid = run.decode_u32(4), commit_counter = run.decode_s64(8), giver = run.decode_u32(16) }

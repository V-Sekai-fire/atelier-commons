# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## The build command (design/commands.md, type 2, reserved): place one piece
## in a zone under a circle. The run is 76 bytes: zone u32 at 0, gid u32 at 4,
## player u32 at 8, circle u32 at 12, creator u32 at 16, the content address
## (32 bytes) at 20, and the position as 3 x i64 micrometres at 52. The run
## is laid out exactly as provisional_commands.gd lays a command out (run
## bytes 0..35 to packet bytes 4..39, bytes 36..77 to 56..97), so the
## authority's decodeBuild reads it back field for field.

const EntityPacket := preload("entity_packet.gd")
const TYPE_BUILD := 2
const BUILD_BYTES := 76


static func encode_build(p_build: Dictionary) -> PackedByteArray:
	var run := PackedByteArray()
	run.resize(78)
	run.encode_u32(0, p_build.zone)
	run.encode_u32(4, p_build.gid)
	run.encode_u32(8, p_build.player)
	run.encode_u32(12, p_build.circle)
	run.encode_u32(16, p_build.creator)
	for index in 32:
		run[20 + index] = p_build.addr[index]
	run.encode_s64(52, p_build.pos_um[0])
	run.encode_s64(60, p_build.pos_um[1])
	run.encode_s64(68, p_build.pos_um[2])
	var bytes := PackedByteArray()
	bytes.resize(EntityPacket.SIZE)
	bytes.encode_u32(EntityPacket.OFFSET_CLASS_OWNER, EntityPacket.CLASS_COMMAND << 24)
	bytes.encode_u32(EntityPacket.OFFSET_SUB_INDEX, (BUILD_BYTES << 16) | TYPE_BUILD)
	for index in BUILD_BYTES:
		bytes[_offset(index)] = run[index]
	return bytes


static func decode_build(p_bytes: PackedByteArray) -> Dictionary:
	if p_bytes.size() != EntityPacket.SIZE or EntityPacket.class_of(p_bytes.decode_u32(EntityPacket.OFFSET_CLASS_OWNER)) != EntityPacket.CLASS_COMMAND:
		return {}
	if p_bytes.decode_u32(EntityPacket.OFFSET_SUB_INDEX) != ((BUILD_BYTES << 16) | TYPE_BUILD):
		return {}
	var run := PackedByteArray()
	run.resize(78)
	for index in BUILD_BYTES:
		run[index] = p_bytes[_offset(index)]
	var addr := PackedByteArray()
	addr.resize(32)
	for index in 32:
		addr[index] = run[20 + index]
	return {
		zone = run.decode_u32(0), gid = run.decode_u32(4), player = run.decode_u32(8),
		circle = run.decode_u32(12), creator = run.decode_u32(16), addr = addr,
		pos_um = [run.decode_s64(52), run.decode_s64(60), run.decode_s64(68)],
	}


static func _offset(p_run_index: int) -> int:
	return 4 + p_run_index if p_run_index < 36 else 56 + p_run_index - 36

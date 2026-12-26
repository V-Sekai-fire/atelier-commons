# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## The commands of a build (layers/vsekaiCommons/design/commands.md, The build commands), read and written byte for
## byte as the authority does (fdbserver/netphys/NetphysBuild.h). fdbserver/netphys/tools/build_golden.csv holds
## both to one table.
##
## A piece is a Dictionary: zone, player, number, circle, creator, op, colour [r, g, b] 0-255, sizes [3] and
## position_micrometres [3] in micrometres, turn [3] swing-twist codes (entity_packet.gd), from_zone, from_gid. In a
## BUILD number is the builder's own number for the request; in a BUILT it is the piece's gid.

const EntityPacket := preload("entity_packet.gd")

const BUILD := 2
const BUILT := 3
const REMOVE := 4
const ANSWER := 5
const STANDING := 6
const MAKER := 7
const PIECE_BYTES := 74
const REMOVE_BYTES := 16
const ANSWER_BYTES := 20
const STANDING_BYTES := 4
const MAKER_BYTES := 78
const NAME_BYTES := 35
const ISLAND_HEARTBEAT := 1
const RUN_FIRST_PART_BYTES := 36

const SPHERE := 0x01
const BOX := 0x02
const CAPSULE := 0x04
const TORUS := 0x07
## How many of the three sizes a primitive has; the rest are zero.
const SIZE_COUNTS := { SPHERE: 1, BOX: 3, CAPSULE: 2, TORUS: 2 }
const SIZE_LEAST := 10_000
const SIZE_MOST := 10_000_000

const COMMITTED := 0
## What an answer that is not a commit means, in words for the person who asked.
const REFUSALS := {
	1: "you may not build here",
	2: "the world was busy: try again",
	3: "the server could not save it: try again",
	4: "this place is moving to another server: try again",
	5: "that size or place is out of range",
	6: "this place holds as many pieces as it can",
}


static func _offset(p_index: int) -> int:
	return EntityPacket.OFFSET_POSITION + p_index if p_index < RUN_FIRST_PART_BYTES else EntityPacket.OFFSET_ROTATION + p_index - RUN_FIRST_PART_BYTES


static func _packet(p_type: int, p_run: PackedByteArray) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(EntityPacket.SIZE)
	bytes.encode_u32(EntityPacket.OFFSET_CLASS_OWNER, EntityPacket.CLASS_COMMAND << 24)
	bytes.encode_u32(EntityPacket.OFFSET_SUB_INDEX, (p_run.size() << 16) | p_type)
	for index in p_run.size():
		bytes[_offset(index)] = p_run[index]
	return bytes


## The type of a command, or 0 when the bytes are not one.
static func type_of(p_bytes: PackedByteArray) -> int:
	if p_bytes.size() != EntityPacket.SIZE or p_bytes[EntityPacket.OFFSET_CLASS_OWNER + 3] != EntityPacket.CLASS_COMMAND:
		return 0
	return p_bytes.decode_u16(EntityPacket.OFFSET_SUB_INDEX)


## The run of a command of this type and length, or empty. A byte the command does not define must be zero.
static func _run(p_bytes: PackedByteArray, p_type: int, p_used: int) -> PackedByteArray:
	if type_of(p_bytes) != p_type or p_bytes.decode_u16(EntityPacket.OFFSET_SUB_INDEX + 2) != p_used:
		return PackedByteArray()
	var run := PackedByteArray()
	run.resize(p_used)
	for index in p_used:
		run[index] = p_bytes[_offset(index)]
	return run if _packet(p_type, run) == p_bytes else PackedByteArray()


static func encode_piece(p_type: int, p_piece: Dictionary) -> PackedByteArray:
	var run := PackedByteArray()
	run.resize(PIECE_BYTES)
	run.encode_u32(0, p_piece.zone)
	run.encode_u32(4, p_piece.player)
	run.encode_u32(8, p_piece.number)
	run.encode_u32(12, p_piece.circle)
	run.encode_u32(16, p_piece.creator)
	run[20] = p_piece.op
	for index in 3:
		run[21 + index] = p_piece.colour[index]
		run.encode_u32(24 + 4 * index, p_piece.sizes[index])
		run.encode_s64(36 + 8 * index, p_piece.position_micrometres[index])
		run.encode_s16(60 + 2 * index, p_piece.turn[index])
	run.encode_u32(66, p_piece.from_zone)
	run.encode_u32(70, p_piece.from_gid)
	return _packet(p_type, run)


## The piece a BUILD or a BUILT carries, or {}.
static func decode_piece(p_type: int, p_bytes: PackedByteArray) -> Dictionary:
	var run := _run(p_bytes, p_type, PIECE_BYTES)
	if run.is_empty():
		return {}
	var piece := {
		zone = run.decode_u32(0), player = run.decode_u32(4), number = run.decode_u32(8),
		circle = run.decode_u32(12), creator = run.decode_u32(16), op = run[20],
		colour = [], sizes = [], position_micrometres = [], turn = [],
		from_zone = run.decode_u32(66), from_gid = run.decode_u32(70),
	}
	for index in 3:
		piece.colour.append(run[21 + index])
		piece.sizes.append(run.decode_u32(24 + 4 * index))
		piece.position_micrometres.append(run.decode_s64(36 + 8 * index))
		piece.turn.append(run.decode_s16(60 + 2 * index))
	return piece


static func encode_removal(p_removal: Dictionary) -> PackedByteArray:
	var run := PackedByteArray()
	run.resize(REMOVE_BYTES)
	run.encode_u32(0, p_removal.zone)
	run.encode_u32(4, p_removal.player)
	run.encode_u32(8, p_removal.gid)
	run.encode_u32(12, p_removal.number)
	return _packet(REMOVE, run)


static func decode_removal(p_bytes: PackedByteArray) -> Dictionary:
	var run := _run(p_bytes, REMOVE, REMOVE_BYTES)
	if run.is_empty():
		return {}
	return { zone = run.decode_u32(0), player = run.decode_u32(4), gid = run.decode_u32(8), number = run.decode_u32(12) }


## That a newcomer has now been told of all that stands in a zone.
static func encode_standing(p_standing: Dictionary) -> PackedByteArray:
	var run := PackedByteArray()
	run.resize(STANDING_BYTES)
	run.encode_u32(0, p_standing.zone)
	return _packet(STANDING, run)


static func decode_standing(p_bytes: PackedByteArray) -> Dictionary:
	var run := _run(p_bytes, STANDING, STANDING_BYTES)
	return {} if run.is_empty() else { zone = run.decode_u32(0) }


## The name as it may be sent: what fits, without control characters or ones that turn the text around it.
static func fit_name(p_name: String) -> String:
	var fitted := ""
	for index in p_name.length():
		var letter := p_name.unicode_at(index)
		if letter < 0x20 or (letter >= 0x7f and letter <= 0x9f) or (letter >= 0x200e and letter <= 0x200f) \
				or (letter >= 0x2028 and letter <= 0x202e) or (letter >= 0x2066 and letter <= 0x2069):
			continue
		if (fitted + p_name[index]).to_utf8_buffer().size() > NAME_BYTES:
			break
		fitted += p_name[index]
	return fitted.strip_edges()


static func encode_maker(p_maker: Dictionary) -> PackedByteArray:
	var run := PackedByteArray()
	run.resize(MAKER_BYTES)
	run.encode_u32(0, p_maker.zone)
	run.encode_u32(4, p_maker.player)
	for field: Array in [[8, p_maker.circle], [8 + NAME_BYTES, p_maker.creator_name]]:
		var text: PackedByteArray = (field[1] as String).to_utf8_buffer()
		for index in mini(text.size(), NAME_BYTES):
			run[field[0] + index] = text[index]
	return _packet(MAKER, run)


## Whose name is shown on a player's pieces, or {}.
static func decode_maker(p_bytes: PackedByteArray) -> Dictionary:
	var run := _run(p_bytes, MAKER, MAKER_BYTES)
	if run.is_empty():
		return {}
	var names := PackedStringArray()
	for first: int in [8, 8 + NAME_BYTES]:
		var text := run.slice(first, first + NAME_BYTES)
		var end := text.find(0)
		names.append((text if end < 0 else text.slice(0, end)).get_string_from_utf8())
	var maker := { zone = run.decode_u32(0), player = run.decode_u32(4), circle = names[0], creator_name = names[1] }
	var fits := not names[1].is_empty() and fit_name(names[0]) == names[0] and fit_name(names[1]) == names[1]
	return maker if fits and encode_maker(maker) == p_bytes else {}


static func encode_answer(p_answer: Dictionary) -> PackedByteArray:
	var run := PackedByteArray()
	run.resize(ANSWER_BYTES)
	run.encode_u32(0, p_answer.zone)
	run.encode_u32(4, p_answer.player)
	run.encode_u32(8, p_answer.number)
	run.encode_u32(12, p_answer.gid)
	run.encode_u32(16, p_answer.code)
	return _packet(ANSWER, run)


static func decode_answer(p_bytes: PackedByteArray) -> Dictionary:
	var run := _run(p_bytes, ANSWER, ANSWER_BYTES)
	if run.is_empty():
		return {}
	return {
		zone = run.decode_u32(0), player = run.decode_u32(4), number = run.decode_u32(8), gid = run.decode_u32(12),
		code = run.decode_u32(16),
	}

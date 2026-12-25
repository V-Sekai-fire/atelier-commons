# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## A person on the tick, as layers/vsekaiCommons/design lays them out (entity_packet.md, The avatar and its parts;
## commands.md, MOVE; moving.md, The step). A client sends MOVE, which is a direction and never a position, and its
## tracked parts as offsets from the avatar's root; the authority moves the root, and sends the root as an avatar
## packet and the parts as places in the world. Everything here is whole numbers. The numbers are core.json's, and
## tests/cube_sandbox/player_packets_test.gd holds all of it to player_vectors.json there.

const EntityPacket := preload("entity_packet.gd")

const PART_HEAD := 1
const PART_LEFT_HAND := 2
const PART_RIGHT_HAND := 3
const PART_HIPS := 4
## The parts a set of parts can name: bit n is part n.
const PARTS_LISTED := (1 << PART_HEAD) | (1 << PART_LEFT_HAND) | (1 << PART_RIGHT_HAND) | (1 << PART_HIPS)

const COMMAND_MOVE := 3
const MOVE_RUN_BYTES := 22
const MOVE_SPEED_CODE_MAX := 4096
const MOVE_HELD_TICKS := 8
const PART_REACH_UM := 3000000
const AVATAR_GONE_AFTER_TICKS := 100
## In place of the parts, the authority's word that the person left. No tracked person has it.
const PARTS_LEFT := 0x8000

const DIRECTION_FULL := 32767
## Two physics substeps of 500000 micrometres at full scale: one island tick.
const TICK_FULL_SCALE_MICROMETRES := 1000000
## The island's tick in the contract (world.tick_hz).
const TICK_HZ := 32

const MOVE_OFFSET_ZONE := 4
const MOVE_OFFSET_PLAYER := 8
const MOVE_OFFSET_TICK := 12
const MOVE_OFFSET_DIRECTION_X := 20
const MOVE_OFFSET_DIRECTION_Z := 22
const MOVE_OFFSET_PARTS := 24
const OFFSET_TICK := 68
const OFFSET_ZONE := 76
const OFFSET_PARTS := 80
const OFFSET_INPUT_TICK := 84

const INT64_MOST := 0x7fffffffffffffff
const INT64_LEAST := -INT64_MOST - 1


static func encode_move(p_zone: int, p_player: int, p_tick: int, p_direction: Vector2i, p_parts: int) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(EntityPacket.SIZE)
	bytes.encode_u32(MOVE_OFFSET_ZONE, p_zone)
	bytes.encode_u32(MOVE_OFFSET_PLAYER, p_player)
	bytes.encode_u64(MOVE_OFFSET_TICK, p_tick)
	bytes.encode_s16(MOVE_OFFSET_DIRECTION_X, p_direction.x)
	bytes.encode_s16(MOVE_OFFSET_DIRECTION_Z, p_direction.y)
	bytes.encode_u16(MOVE_OFFSET_PARTS, p_parts)
	bytes.encode_u32(EntityPacket.OFFSET_CLASS_OWNER, EntityPacket.CLASS_COMMAND << 24)
	bytes.encode_u32(EntityPacket.OFFSET_SUB_INDEX, (MOVE_RUN_BYTES << 16) | COMMAND_MOVE)
	return bytes


## { zone, player, tick, direction, parts }, or {} when the bytes are not exactly a MOVE that a player could have sent.
static func decode_move(p_bytes: PackedByteArray) -> Dictionary:
	if p_bytes.size() != EntityPacket.SIZE:
		return {}
	var move := {
		zone = p_bytes.decode_u32(MOVE_OFFSET_ZONE),
		player = p_bytes.decode_u32(MOVE_OFFSET_PLAYER),
		tick = p_bytes.decode_u64(MOVE_OFFSET_TICK),
		direction = Vector2i(p_bytes.decode_s16(MOVE_OFFSET_DIRECTION_X), p_bytes.decode_s16(MOVE_OFFSET_DIRECTION_Z)),
		parts = p_bytes.decode_u16(MOVE_OFFSET_PARTS),
	}
	if move.player < 1 or move.player > 0xffffff or move.parts & ~PARTS_LISTED:
		return {}
	# What encodes to other bytes has a byte set that a MOVE has not: its class, its length, its gid or its rest.
	return move if encode_move(move.zone, move.player, move.tick, move.direction, move.parts) == p_bytes else {}


## The packet of a player's avatar, as an authority sends it.
static func encode_avatar(p_avatar: Dictionary) -> PackedByteArray:
	var bytes := EntityPacket.encode({
		gid = p_avatar.player, position_micrometres = p_avatar.position_micrometres, velocity_codes = p_avatar.velocity_codes,
		acceleration_codes = [0, 0, 0], hlc = p_avatar.hlc, rotation_codes = [0, 0, 0],
		class_owner = (EntityPacket.CLASS_AVATAR << 24) | int(p_avatar.player), sub_index = 0,
	})
	bytes.encode_u64(OFFSET_TICK, p_avatar.tick)
	bytes.encode_u32(OFFSET_ZONE, p_avatar.zone)
	bytes.encode_u16(OFFSET_PARTS, p_avatar.parts)
	bytes.encode_u64(OFFSET_INPUT_TICK, p_avatar.input_tick)
	return bytes


## The packet of a tracked part: its offset from the root when a client sends it, its place in the world when an
## authority does.
static func encode_part(p_part: Dictionary) -> PackedByteArray:
	var bytes := EntityPacket.encode({
		gid = p_part.player, position_micrometres = p_part.position_micrometres, velocity_codes = p_part.velocity_codes,
		acceleration_codes = [0, 0, 0], hlc = p_part.hlc, rotation_codes = p_part.rotation_codes,
		class_owner = (EntityPacket.CLASS_TRACKED_PART << 24) | int(p_part.player), sub_index = p_part.part,
	})
	bytes.encode_u64(OFFSET_TICK, p_part.tick)
	bytes.encode_u32(OFFSET_ZONE, p_part.zone)
	return bytes


## What both classes have, or {}: the class asked for, and a gid that is the owner and names a player.
static func _decode_player(p_bytes: PackedByteArray, p_class: int) -> Dictionary:
	if p_bytes.size() != EntityPacket.SIZE:
		return {}
	var packet := EntityPacket.decode(p_bytes)
	if EntityPacket.class_of(packet.class_owner) != p_class or packet.gid == 0 or packet.gid != EntityPacket.owner_of(packet.class_owner):
		return {}
	packet.player = packet.gid
	packet.tick = p_bytes.decode_u64(OFFSET_TICK)
	packet.zone = p_bytes.decode_u32(OFFSET_ZONE)
	return packet


## An avatar from the authority, or {}.
static func decode_avatar(p_bytes: PackedByteArray) -> Dictionary:
	var avatar := _decode_player(p_bytes, EntityPacket.CLASS_AVATAR)
	if avatar.is_empty() or avatar.sub_index != 0:
		return {}
	avatar.parts = p_bytes.decode_u16(OFFSET_PARTS)
	avatar.input_tick = p_bytes.decode_u64(OFFSET_INPUT_TICK)
	return {} if avatar.parts != PARTS_LEFT and avatar.parts & ~PARTS_LISTED else avatar


## A tracked part, or {}.
static func decode_part(p_bytes: PackedByteArray) -> Dictionary:
	var part := _decode_player(p_bytes, EntityPacket.CLASS_TRACKED_PART)
	if part.is_empty() or part.sub_index < PART_HEAD or part.sub_index > PART_HIPS:
		return {}
	part.part = part.sub_index
	return part


## To the nearest, and a half away from zero.
static func _divide_rounded(p_numerator: int, p_denominator: int) -> int:
	var whole := (2 * absi(p_numerator) + p_denominator) / (2 * p_denominator)
	return whole if p_numerator >= 0 else -whole


static func _add_saturated(p_one: int, p_other: int) -> int:
	if p_other > 0 and p_one > INT64_MOST - p_other:
		return INT64_MOST
	if p_other < 0 and p_one < INT64_LEAST - p_other:
		return INT64_LEAST
	return p_one + p_other


## The velocity codes of a direction (moving.md, The step, 2 and 3).
static func velocity_of(p_direction: Vector2i) -> Array[int]:
	var x := p_direction.x
	var z := p_direction.y
	var squares := x * x + z * z
	if squares > DIRECTION_FULL * DIRECTION_FULL:
		# Under 2^32, where the double square root of a whole number never reaches the next whole number.
		var length := int(sqrt(float(squares)))
		x = x * DIRECTION_FULL / length
		z = z * DIRECTION_FULL / length
	return [_divide_rounded(x * MOVE_SPEED_CODE_MAX, DIRECTION_FULL), 0, _divide_rounded(z * MOVE_SPEED_CODE_MAX, DIRECTION_FULL)]


## How far a tick takes one axis at a velocity code, in whole micrometres: the same in every tick, so that n ticks go n
## times as far.
static func tick_micrometres(p_velocity_code: int) -> int:
	return _divide_rounded(p_velocity_code * TICK_FULL_SCALE_MICROMETRES, DIRECTION_FULL)


## The root one island tick later at these velocity codes (4).
static func step_root(p_root: Array, p_velocity_codes: Array) -> Array[int]:
	var after: Array[int] = []
	for axis in 3:
		after.append(_add_saturated(p_root[axis], tick_micrometres(p_velocity_codes[axis])))
	return after


## A client's part as an authority relays it: [its place in the world, its velocity codes there].
static func relayed_part(p_root: Array, p_root_velocity_codes: Array, p_offset: Array, p_velocity_codes: Array) -> Array:
	var place: Array[int] = []
	var velocity: Array[int] = []
	for axis in 3:
		var offset := clampi(p_offset[axis], -PART_REACH_UM, PART_REACH_UM)
		var own: int = p_velocity_codes[axis] if offset == p_offset[axis] else 0
		place.append(_add_saturated(p_root[axis], offset))
		velocity.append(clampi(p_root_velocity_codes[axis] + own, -32768, 32767))
	return [place, velocity]

# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## A person on the tick, as layers/vsekaiCommons/design lays them out (entity_packet.md, The avatar and its parts;
## commands.md, MOVE; moving.md, The step). A client sends MOVE, which is a direction and never a position, and its
## tracked parts as places in the world, each with the root that it had them by; the authority moves the root, and sends
## the root as an avatar packet and the parts as places in the world. Everything here is whole numbers. The numbers are core.json's, and
## tests/cube_sandbox/player_packets_test.gd holds all of it to player_vectors.json there.

const EntityPacket := preload("entity_packet.gd")

const PART_HEAD := 1
const PART_LEFT_HAND := 2
const PART_RIGHT_HAND := 3
const PART_HIPS := 4
## The parts a set of parts can name: bit n is part n.
const PARTS_LISTED := (1 << PART_HEAD) | (1 << PART_LEFT_HAND) | (1 << PART_RIGHT_HAND) | (1 << PART_HIPS)

const COMMAND_MOVE := 3
const MOVE_RUN_BYTES := 64
## The directions of the ticks before that go along with one, so that no lost packet loses a tick.
const EARLIER_MOST := 7
const MOVE_SPEED_CODE_MAX := 4096
const MOVE_HELD_TICKS := 8
const PART_REACH_UM := 3000000
const AVATAR_GONE_AFTER_TICKS := 100
## In place of the parts, the authority's word that the person left. No tracked person has it.
const PARTS_LEFT := 0x8000

const DIRECTION_FULL := 32767
## An eighth of a rotation code a tick is the unit of a part's `turning`.
const TURNING_PARTS := 8
const SWING_CODES_MOST := 32767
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
const MOVE_OFFSET_EARLIER_COUNT := 26
const MOVE_OFFSET_CROSSED := 27
## A run goes on behind the class and the sub-index.
const MOVE_OFFSETS_EARLIER: Array[int] = [28, 32, 36, 56, 60, 64, 68]
const MOVE_OFFSET_TICK_THERE := 72
const MOVE_OFFSET_ZONE_THERE := 80
const OFFSET_TICK := 68
const OFFSET_ZONE := 76
const OFFSET_PARTS := 80
const OFFSET_INPUT_TICK := 84
const OFFSET_CROSSINGS := 92
const OFFSET_TURNING := 82
## A client's part: the layout, and the root that it had the part by, whose X stands where an authority has the hlc.
const PART_LAYOUT := 1
const OFFSET_LAYOUT := 80
const OFFSET_CLIENT_ROOT_X := 40
const OFFSET_CLIENT_ROOT_Y := 82
const OFFSET_CLIENT_ROOT_Z := 90

const INT64_MOST := 0x7fffffffffffffff
const INT64_LEAST := -INT64_MOST - 1


## p_earlier: the directions of the ticks before p_tick, the nearest first. When the person crossed into this island in
## one of these ticks, p_crossed is how many ticks they have been in it, this one counted, and p_tick_there and
## p_zone_there are the last tick in the island before and that island; otherwise all three are 0.
static func encode_move(p_zone: int, p_player: int, p_tick: int, p_direction: Vector2i, p_parts: int, p_earlier: Array[Vector2i] = [],
		p_crossed := 0, p_tick_there := 0, p_zone_there := 0) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(EntityPacket.SIZE)
	bytes.encode_u32(MOVE_OFFSET_ZONE, p_zone)
	bytes.encode_u32(MOVE_OFFSET_PLAYER, p_player)
	bytes.encode_u64(MOVE_OFFSET_TICK, p_tick)
	bytes.encode_s16(MOVE_OFFSET_DIRECTION_X, p_direction.x)
	bytes.encode_s16(MOVE_OFFSET_DIRECTION_Z, p_direction.y)
	bytes.encode_u16(MOVE_OFFSET_PARTS, p_parts)
	bytes.encode_u8(MOVE_OFFSET_EARLIER_COUNT, p_earlier.size())
	bytes.encode_u8(MOVE_OFFSET_CROSSED, p_crossed)
	for index in mini(p_earlier.size(), EARLIER_MOST):
		bytes.encode_s16(MOVE_OFFSETS_EARLIER[index], p_earlier[index].x)
		bytes.encode_s16(MOVE_OFFSETS_EARLIER[index] + 2, p_earlier[index].y)
	bytes.encode_u64(MOVE_OFFSET_TICK_THERE, p_tick_there)
	bytes.encode_u32(MOVE_OFFSET_ZONE_THERE, p_zone_there)
	bytes.encode_u32(EntityPacket.OFFSET_CLASS_OWNER, EntityPacket.CLASS_COMMAND << 24)
	bytes.encode_u32(EntityPacket.OFFSET_SUB_INDEX, (MOVE_RUN_BYTES << 16) | COMMAND_MOVE)
	return bytes


## { zone, player, tick, direction, parts, earlier, crossed, tick_there, zone_there }, or {} when the bytes are not exactly a MOVE that a player could have sent.
static func decode_move(p_bytes: PackedByteArray) -> Dictionary:
	if p_bytes.size() != EntityPacket.SIZE:
		return {}
	var move := {
		zone = p_bytes.decode_u32(MOVE_OFFSET_ZONE),
		player = p_bytes.decode_u32(MOVE_OFFSET_PLAYER),
		tick = p_bytes.decode_u64(MOVE_OFFSET_TICK),
		direction = Vector2i(p_bytes.decode_s16(MOVE_OFFSET_DIRECTION_X), p_bytes.decode_s16(MOVE_OFFSET_DIRECTION_Z)),
		parts = p_bytes.decode_u16(MOVE_OFFSET_PARTS),
		crossed = p_bytes.decode_u8(MOVE_OFFSET_CROSSED),
		tick_there = p_bytes.decode_u64(MOVE_OFFSET_TICK_THERE),
		zone_there = p_bytes.decode_u32(MOVE_OFFSET_ZONE_THERE),
	}
	var count := p_bytes.decode_u8(MOVE_OFFSET_EARLIER_COUNT)
	if move.player < 1 or move.player > 0xffffff or move.parts & ~PARTS_LISTED or count > EARLIER_MOST or move.crossed > EARLIER_MOST + 1:
		return {}
	if move.crossed == 0 and (move.tick_there != 0 or move.zone_there != 0) or move.tick >= 0 and move.tick < move.crossed:
		return {}
	var earlier: Array[Vector2i] = []
	for index in count:
		earlier.append(Vector2i(p_bytes.decode_s16(MOVE_OFFSETS_EARLIER[index]), p_bytes.decode_s16(MOVE_OFFSETS_EARLIER[index] + 2)))
	move.earlier = earlier
	# What encodes to other bytes has a byte set that a MOVE has not: its class, its length, its gid or its rest.
	return move if encode_move(move.zone, move.player, move.tick, move.direction, move.parts, earlier, move.crossed,
			move.tick_there, move.zone_there) == p_bytes else {}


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
	bytes.encode_u32(OFFSET_CROSSINGS, p_avatar.get("crossings", 0))
	return bytes


## The packet of a tracked part as an authority sends it.
static func encode_part(p_part: Dictionary) -> PackedByteArray:
	var bytes := EntityPacket.encode({
		gid = p_part.player, position_micrometres = p_part.position_micrometres, velocity_codes = p_part.velocity_codes,
		acceleration_codes = [0, 0, 0], hlc = p_part.hlc, rotation_codes = p_part.rotation_codes,
		class_owner = (EntityPacket.CLASS_TRACKED_PART << 24) | int(p_part.player), sub_index = p_part.part,
	})
	bytes.encode_u64(OFFSET_TICK, p_part.tick)
	bytes.encode_u32(OFFSET_ZONE, p_part.zone)
	var turning: Array = p_part.get("turning", [0, 0, 0])
	for axis in 3:
		bytes.encode_s16(OFFSET_TURNING + 2 * axis, turning[axis])
	return bytes


## The packet of a tracked part as its client sends it: p_part has no hlc and no turning, and has root_micrometres.
static func encode_client_part(p_part: Dictionary) -> PackedByteArray:
	var bytes := encode_part(p_part.merged({ hlc = 0, turning = [0, 0, 0] }, true))
	bytes.encode_s64(OFFSET_CLIENT_ROOT_X, p_part.root_micrometres[0])
	bytes.encode_u8(OFFSET_LAYOUT, PART_LAYOUT)
	bytes.encode_s64(OFFSET_CLIENT_ROOT_Y, p_part.root_micrometres[1])
	bytes.encode_s64(OFFSET_CLIENT_ROOT_Z, p_part.root_micrometres[2])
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
	avatar.crossings = p_bytes.decode_u32(OFFSET_CROSSINGS)
	return {} if avatar.parts != PARTS_LEFT and avatar.parts & ~PARTS_LISTED else avatar


## A tracked part from the authority, or {}.
static func decode_part(p_bytes: PackedByteArray) -> Dictionary:
	var part := _decode_player(p_bytes, EntityPacket.CLASS_TRACKED_PART)
	if part.is_empty() or part.sub_index < PART_HEAD or part.sub_index > PART_HIPS:
		return {}
	part.part = part.sub_index
	var turning: Array[int] = []
	for axis in 3:
		turning.append(p_bytes.decode_s16(OFFSET_TURNING + 2 * axis))
	part.turning = turning
	return part


## A tracked part from its client, or {} when the bytes are not exactly one.
static func decode_client_part(p_bytes: PackedByteArray) -> Dictionary:
	var part := decode_part(p_bytes)
	if part.is_empty():
		return {}
	var client_root: Array[int] = [p_bytes.decode_s64(OFFSET_CLIENT_ROOT_X), p_bytes.decode_s64(OFFSET_CLIENT_ROOT_Y), p_bytes.decode_s64(OFFSET_CLIENT_ROOT_Z)]
	part.root_micrometres = client_root
	part.erase("turning")
	part.erase("hlc")
	return part if encode_client_part(part) == p_bytes else {}


## To the nearest, and a half away from zero.
static func divide_rounded(p_numerator: int, p_denominator: int) -> int:
	var whole := (2 * absi(p_numerator) + p_denominator) / (2 * p_denominator)
	return whole if p_numerator >= 0 else -whole


static func add_saturated(p_one: int, p_other: int) -> int:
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
	return [divide_rounded(x * MOVE_SPEED_CODE_MAX, DIRECTION_FULL), 0, divide_rounded(z * MOVE_SPEED_CODE_MAX, DIRECTION_FULL)]


## The root one island tick later at these velocity codes (4).
static func step_root(p_root: Array, p_velocity_codes: Array) -> Array[int]:
	var after: Array[int] = []
	for axis in 3:
		after.append(add_saturated(p_root[axis], divide_rounded(p_velocity_codes[axis] * TICK_FULL_SCALE_MICROMETRES, DIRECTION_FULL)))
	return after


static func _subtract_saturated(p_one: int, p_other: int) -> int:
	if p_other == INT64_LEAST:
		return add_saturated(add_saturated(p_one, INT64_MOST), 1)
	return add_saturated(p_one, -p_other)


## A client's part as the authority sends it in the step that takes it up: [its place in the world, its velocity codes].
static func take_up_part(p_root: Array, p_root_velocity_codes: Array, p_client_root: Array, p_client_place: Array, p_client_velocity_codes: Array) -> Array:
	var place: Array[int] = []
	var velocity: Array[int] = []
	for axis in 3:
		var by_root := add_saturated(p_root[axis], _subtract_saturated(p_client_place[axis], p_client_root[axis]))
		var near := clampi(by_root, add_saturated(p_root[axis], -PART_REACH_UM), add_saturated(p_root[axis], PART_REACH_UM))
		place.append(near)
		velocity.append(p_client_velocity_codes[axis] if near == by_root else p_root_velocity_codes[axis])
	return [place, velocity]


## [the place, the turn] that a line of person_drawing.gd gives at p_tick, in whole numbers.
static func motion_at(p_line: Array, p_tick: int) -> Array:
	var since: int = p_tick - p_line[0]
	var place: Array[int] = []
	var turn: Array[int] = []
	for axis in 3:
		place.append(add_saturated(p_line[1][axis], p_line[2][axis] * since))
		turn.append(p_line[3][axis] + divide_rounded(p_line[4][axis] * since, TURNING_PARTS))
	for axis in 2:
		turn[axis] = clampi(turn[axis], -SWING_CODES_MOST, SWING_CODES_MOST)
	turn[2] = posmod(turn[2] + 32768, 65536) - 32768
	return [place, turn]

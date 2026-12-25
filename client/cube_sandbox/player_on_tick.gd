# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## This person on the tick: MOVE once a tick, which says which way they walk and never where they are, and their
## tracked parts as offsets from the avatar's root, once the authority has sent them their own avatar. Until it does
## the authority may be one that knows no players, and the person is three held cubes (body_cubes.gd).
##
## Where they stand is the authority's to say. So that walking does not wait a round trip, the person is drawn where
## their own steps take them from the newest root the authority gave: it says which MOVE that root includes, and the
## steps after it are taken again by the authority's own rule (player_packets.gd). When the two then differ, the
## difference runs out over BLEND_SECONDS.

const EntityPacket := preload("entity_packet.gd")
const Packets := preload("player_packets.gd")
const CubeHold := preload("cube_hold.gd")
const TICK_USEC := 1000000 / Packets.TICK_HZ
## Further behind than this, the ticks missed are not sent.
const TICKS_BEHIND_MOST := 4
const STEPS_KEPT := 64
const BLEND_SECONDS := 0.2
const BLEND_MOST_METRES := 1.0
## Everybody else is told of a walk only when it changes, so a hand that trembles on a stick and a head that sways are not
## to change it: a walk has one of so many directions and speeds, and leaves one for another only when it is this share
## of a step from it. Under WALK_LEAST it is none.
const WALK_DIRECTIONS := 64
const WALK_SPEEDS := 8
const WALK_LEAVES := 0.75
const WALK_LEAST := 0.12

## Whether the authority has sent this person their avatar, and so knows players.
var up := false
var tick := 0
## MOVE and part packets sent.
var moves_sent := 0
var parts_sent := 0
var _walk := Vector2.ZERO
var _next_usec := -1
var _confirmed_tick := 0
var _root: Array[int] = [0, 0, 0]
var _previous := Vector3.ZERO
var _steps: Array = [] # [tick, velocity codes] of each MOVE sent, oldest first
var _correction := Vector3.ZERO
var _correction_usec := 0
var _offsets := {} # part -> [its last offset in micrometres, the tick it was sent at]


## A new session: the authority says again whether it knows players, and counts this client's ticks from the start.
func reset() -> void:
	up = false
	tick = 0
	_next_usec = -1
	_confirmed_tick = 0
	_steps.clear()
	_offsets.clear()
	_correction = Vector3.ZERO


## Takes the person's own avatar as the feed has it (player_feed.gd players), or {} when it has none.
func confirm(p_avatar: Dictionary, p_now_usec: int) -> void:
	if p_avatar.is_empty():
		up = false
		_confirmed_tick = 0
		return
	if up and p_avatar.tick == _confirmed_tick:
		return
	_confirmed_tick = p_avatar.tick
	while not _steps.is_empty() and _steps[0][0] <= p_avatar.input_tick:
		_steps.pop_front()
	var before := _root
	_root = p_avatar.position_micrometres
	for step: Array in _steps:
		_previous = EntityPacket.position_metres(_root)
		_root = Packets.step_root(_root, step[1])
	if _steps.is_empty():
		_previous = EntityPacket.position_metres(_root)
	var moved := Vector3(before[0] - _root[0], before[1] - _root[1], before[2] - _root[2]) / EntityPacket.MICROMETRES_PER_METRE
	if not up or moved.length() > BLEND_MOST_METRES:
		_correction = Vector3.ZERO
	elif moved != Vector3.ZERO:
		_correction = _correction_left(p_now_usec) + moved
		_correction_usec = p_now_usec
	up = true


func _correction_left(p_now_usec: int) -> Vector3:
	return _correction * clampf(1.0 - (p_now_usec - _correction_usec) / (BLEND_SECONDS * 1e6), 0.0, 1.0)


## Where the person's floor is drawn: on the way from one step to the next.
func shown_root(p_now_usec: int) -> Vector3:
	var along := clampf(1.0 - float(_next_usec - p_now_usec) / TICK_USEC, 0.0, 1.0)
	return _previous.lerp(EntityPacket.position_metres(_root), along) + _correction_left(p_now_usec)


## The walk that p_wanted is, for somebody who was walking by p_was: both a share of full speed along X and Z.
static func steady(p_was: Vector2, p_wanted: Vector2) -> Vector2:
	var length := minf(p_wanted.length(), 1.0)
	if length < WALK_LEAST:
		return Vector2.ZERO
	if p_was != Vector2.ZERO and absf(length - p_was.length()) * WALK_SPEEDS < WALK_LEAVES \
			and absf(p_was.angle_to(p_wanted)) * WALK_DIRECTIONS / TAU < WALK_LEAVES:
		return p_was
	return Vector2.from_angle(roundf(p_wanted.angle() * WALK_DIRECTIONS / TAU) * TAU / WALK_DIRECTIONS) * maxf(roundf(length * WALK_SPEEDS), 1.0) / WALK_SPEEDS


## The datagrams due at p_now_usec: none between ticks. p_person is the pose source, sampled where p_floor is its floor,
## or null when nobody is tracked: a client stands somewhere from its first MOVE, and is sent what is near it.
func due(p_now_usec: int, p_zone: int, p_player: int, p_person: Node3D, p_floor: Vector3) -> Array[PackedByteArray]:
	var datagrams: Array[PackedByteArray] = []
	if _next_usec < 0 or p_now_usec - _next_usec > TICKS_BEHIND_MOST * TICK_USEC:
		_next_usec = p_now_usec
	if p_now_usec < _next_usec:
		return datagrams
	_next_usec += TICK_USEC
	tick += 1
	_walk = steady(_walk, Vector2.ZERO if p_person == null else p_person.walk)
	var direction := Vector2i((_walk * Packets.DIRECTION_FULL).round())
	var parts: Array = [] if p_person == null else p_person.parts
	var tracked := 0
	for index in parts.size():
		if parts[index].valid:
			tracked |= 1 << (index + 1)
	datagrams.append(Packets.encode_move(p_zone, p_player, tick, direction, tracked))
	moves_sent += 1
	if not up:
		return datagrams
	var velocity := Packets.velocity_of(direction)
	_steps.append([tick, velocity])
	if _steps.size() > STEPS_KEPT:
		_steps.pop_front()
	_previous = EntityPacket.position_metres(_root)
	_root = Packets.step_root(_root, velocity)
	for index in parts.size():
		var part := index + 1
		if not parts[index].valid:
			_offsets.erase(part)
			continue
		datagrams.append(_part(part, p_zone, p_player, parts[index].pose, p_floor))
		parts_sent += 1
	return datagrams


func _part(p_part: int, p_zone: int, p_player: int, p_pose: Transform3D, p_floor: Vector3) -> PackedByteArray:
	var from_floor := p_pose.origin - p_floor
	var offset: Array[int] = []
	var velocity: Array[int] = []
	var last: Array = _offsets.get(p_part, [])
	for axis in 3:
		offset.append(roundi(from_floor[axis] * EntityPacket.MICROMETRES_PER_METRE))
		velocity.append(0 if last.is_empty() else CubeHold.velocity_code(
				(offset[axis] - last[0][axis]) / EntityPacket.MICROMETRES_PER_METRE * Packets.TICK_HZ / (tick - last[1])))
	_offsets[p_part] = [offset, tick]
	return Packets.encode_part({ player = p_player, zone = p_zone, part = p_part, position_micrometres = offset,
			velocity_codes = velocity, rotation_codes = EntityPacket.rotation_codes(p_pose.basis.orthonormalized()), hlc = 0, tick = tick })

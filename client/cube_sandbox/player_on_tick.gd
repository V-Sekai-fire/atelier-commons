# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## This person on the tick: MOVE once a tick, which says which way they walk and never where they are, and their
## tracked parts, once the authority has sent them their own avatar. Until it does the authority may be one that knows
## no players, and the person is three held cubes (body_cubes.gd).
##
## Where they stand is the authority's to say. So that walking does not wait a round trip, the person is drawn where
## their own steps take them from the newest root the authority gave: it is of a tick, and the steps of the ticks after
## it are taken again by the authority's own rule (player_packets.gd). When the two then differ, the difference runs
## out over BLEND_SECONDS. Which tick a MOVE names is tick_lead.gd's.

const EntityPacket := preload("entity_packet.gd")
const Packets := preload("player_packets.gd")
const CubeHold := preload("cube_hold.gd")
const TickLead := preload("tick_lead.gd")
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
## The newest tick named.
var tick := 0
var lead := TickLead.new()
## MOVE and part packets sent.
var moves_sent := 0
var parts_sent := 0
var _walk := Vector2.ZERO
var _advanced_usec := -1
var _confirmed_tick := 0
var _root: Array[int] = [0, 0, 0]
var _previous := Vector3.ZERO
var _steps: Array = [] # [tick, velocity codes] of the ticks after the newest root the authority gave, oldest first
var _said: Array = [] # [tick, direction] of the newest ticks named, newest first
## The island that the ticks are of, how many of its ticks were named since the person crossed into it, up to 8, or 0,
## and the last one on the island before, and that island.
var _zone := 0
var _crossed := 0
var _tick_there := 0
var _zone_there := 0
var _correction := Vector3.ZERO
var _correction_usec := 0
var _offsets := {} # part -> [its last offset in micrometres, the tick it was sent at]


## A new session: the authority says again whether it knows players, and counts this client's ticks from the start.
func reset() -> void:
	up = false
	tick = 0
	lead = TickLead.new()
	_advanced_usec = -1
	_said.clear()
	_crossed = 0
	_zone = 0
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
	_advance(p_now_usec)
	if lead.hear(p_avatar.tick, p_avatar.input_tick):
		tick = floori(lead.now) - 1
		_steps.clear()
		_said.clear()
		_crossed = 0
	while not _steps.is_empty() and _steps[0][0] <= p_avatar.tick:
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
	var since := 0.0 if _advanced_usec < 0 else (p_now_usec - _advanced_usec) / 1e6 * Packets.TICK_HZ
	var along := clampf(lead.now + since - tick, 0.0, 1.0)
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
	_advance(p_now_usec)
	if tick == 0:
		lead.now = maxf(lead.now, 1.0)
	var missed := floori(lead.now) - tick
	if missed <= 0:
		return datagrams
	if p_zone != _zone:
		if _zone != 0 and up:
			_crossed = 1
			_tick_there = tick
			_zone_there = _zone
			missed = 1 # the count goes on over the line, and the frame after this names the rest
		_zone = p_zone
	elif _crossed > 0:
		_crossed = _crossed + missed if _crossed + missed <= Packets.EARLIER_MOST + 1 else 0
	_walk = steady(_walk, Vector2.ZERO if p_person == null else p_person.walk)
	var direction := Vector2i((_walk * Packets.DIRECTION_FULL).round())
	var velocity := Packets.velocity_of(direction)
	var earlier: Array[Vector2i] = []
	# A frame that was longer than a tick names all the ticks that went by, in one MOVE.
	if missed > Packets.EARLIER_MOST + 1:
		missed = Packets.EARLIER_MOST + 1
		tick = floori(lead.now) - missed
	for index in missed:
		tick += 1
		earlier = _earlier_of(tick)
		_said.push_front([tick, direction])
		if up:
			_steps.append([tick, velocity])
			_previous = EntityPacket.position_metres(_root)
			_root = Packets.step_root(_root, velocity)
	while _said.size() > Packets.EARLIER_MOST:
		_said.pop_back()
	while _steps.size() > STEPS_KEPT:
		_steps.pop_front()
	var parts: Array = [] if p_person == null else p_person.parts
	var tracked := 0
	for index in parts.size():
		if parts[index].valid:
			tracked |= 1 << (index + 1)
	datagrams.append(Packets.encode_move(p_zone, p_player, tick, direction, tracked, earlier, _crossed, _tick_there if _crossed > 0 else 0,
			_zone_there if _crossed > 0 else 0))
	moves_sent += 1
	if not up:
		return datagrams
	for index in parts.size():
		var part := index + 1
		if not parts[index].valid:
			_offsets.erase(part)
			continue
		datagrams.append(_part(part, p_zone, p_player, parts[index].pose, p_floor, velocity))
		parts_sent += 1
	return datagrams


func _part(p_part: int, p_zone: int, p_player: int, p_pose: Transform3D, p_floor: Vector3, p_root_velocity: Array[int]) -> PackedByteArray:
	var from_floor := p_pose.origin - p_floor
	var offset: Array[int] = []
	var place: Array[int] = []
	var velocity: Array[int] = []
	var last: Array = _offsets.get(p_part, [])
	for axis in 3:
		offset.append(roundi(from_floor[axis] * EntityPacket.MICROMETRES_PER_METRE))
		place.append(_root[axis] + offset[axis])
		var own := 0 if last.is_empty() or last[1] >= tick else CubeHold.velocity_code(
				(offset[axis] - last[0][axis]) / EntityPacket.MICROMETRES_PER_METRE * Packets.TICK_HZ / (tick - last[1]))
		velocity.append(clampi(p_root_velocity[axis] + own, -32768, 32767))
	_offsets[p_part] = [offset, tick]
	return Packets.encode_client_part({ player = p_player, zone = p_zone, part = p_part, position_micrometres = place, velocity_codes = velocity,
			rotation_codes = EntityPacket.rotation_codes(p_pose.basis.orthonormalized()), tick = tick, root_micrometres = _root })


func _advance(p_now_usec: int) -> void:
	if _advanced_usec >= 0:
		lead.advance((p_now_usec - _advanced_usec) / 1e6)
	_advanced_usec = p_now_usec


## The directions of the ticks just before p_tick, the nearest first, as far as they were named without a gap.
func _earlier_of(p_tick: int) -> Array[Vector2i]:
	var earlier: Array[Vector2i] = []
	for said: Array in _said:
		if said[0] != p_tick - 1 - earlier.size() or earlier.size() == Packets.EARLIER_MOST:
			break
		earlier.append(said[1])
	return earlier

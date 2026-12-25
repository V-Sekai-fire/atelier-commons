# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## The people the authority sends: for each player the newest avatar packet, and the history of the root and of each
## tracked part. cube_feed.gd holds one, routes the two classes here, and draws the histories as it draws a held
## cube's: between two samples a short time back, and by dead reckoning past the newest. What is different is the
## time a sample is at. These packets carry the island's tick, so a sample is at its tick's place in the island's
## time and not at the moment it arrived, and an uneven arrival does not bend the motion.

const EntityPacket := preload("entity_packet.gd")
const Packets := preload("player_packets.gd")
const JitterBuffer := preload("jitter_buffer.gd")
const TICK_USEC := 1000000 / Packets.TICK_HZ
const HISTORY_SIZE := 32
## The island's clock is where its earliest packets put it. A packet later than that moves it this much of the way,
## so that it follows an island that runs slow.
const CLOCK_CREEP := 1.0 / 16.0
## A packet this far from the clock is from an island that stopped or started again: the clock starts at it.
const CLOCK_RESTART_USEC := 500000
## The root's place in the history, beside the parts, which are from 1.
const ROOT := 0

## player -> {zone, player, tick, parts, input_tick, position_micrometres, velocity_codes, hlc}
var players := {}
## How far behind the island's clock people are drawn.
var buffer := JitterBuffer.new()
## Off, a sample is at the moment it arrived, as a held cube's is: a control.
var by_tick := true
## zone -> [the clock: the arrival of the island's tick 0, in microseconds; the same as it is drawn by]
var _clocks := {}


static func history_key(p_zone: int, p_player: int, p_part: int) -> String:
	return "%d:%d:%d" % [p_zone, p_player, p_part]


## Takes a datagram of either class. p_feed is the cube_feed.gd that keeps the histories.
func receive(p_feed: RefCounted, p_bytes: PackedByteArray, p_arrival_usec: int) -> void:
	var avatar := Packets.decode_avatar(p_bytes)
	if not avatar.is_empty():
		_receive_avatar(p_feed, avatar, p_arrival_usec)
		return
	var part := Packets.decode_part(p_bytes)
	if part.is_empty():
		return
	# A part that comes before its avatar waits for the next: whose floor it stands on is not known yet.
	var known: Dictionary = players.get(part.player, {})
	if known.is_empty() or known.zone != part.zone or not known.parts & (1 << part.part):
		return
	_keep(p_feed, part, part.part, p_arrival_usec)


func _receive_avatar(p_feed: RefCounted, p_avatar: Dictionary, p_arrival_usec: int) -> void:
	var known: Dictionary = players.get(p_avatar.player, {})
	if not known.is_empty() and known.zone != p_avatar.zone:
		remove(p_feed, p_avatar.player) # another island speaks for them now, on a clock of its own
		known = {}
	var late := _note_clock(p_avatar.zone, p_avatar.tick, p_arrival_usec)
	if not known.is_empty():
		if not EntityPacket.unsigned_less(known.tick, p_avatar.tick):
			return
		buffer.note_wait(((p_avatar.tick - known.tick) * TICK_USEC + late) / 1e6)
	for part in range(Packets.PART_HEAD, Packets.PART_HIPS + 1):
		if not p_avatar.parts & (1 << part):
			# Lost: when it is tracked again it is somewhere else, and nothing is drawn between the two places.
			p_feed.history.erase(history_key(p_avatar.zone, p_avatar.player, part))
	players[p_avatar.player] = p_avatar
	_keep(p_feed, p_avatar, ROOT, p_arrival_usec)


## Where the packet puts the island's clock; how late it is by the clock, in microseconds.
func _note_clock(p_zone: int, p_tick: int, p_arrival_usec: int) -> int:
	var start := p_arrival_usec - p_tick * TICK_USEC
	var clock: Array = _clocks.get(p_zone, [])
	if clock.is_empty() or absi(start - int(clock[0])) > CLOCK_RESTART_USEC:
		_clocks[p_zone] = [float(start), float(start)]
		return 0
	var late := start - float(clock[0])
	clock[0] += late if late < 0.0 else late * CLOCK_CREEP
	return maxi(int(late), 0)


func _keep(p_feed: RefCounted, p_packet: Dictionary, p_part: int, p_arrival_usec: int) -> void:
	var key := history_key(p_packet.zone, p_packet.player, p_part)
	var at: int = p_packet.tick * TICK_USEC if by_tick else p_arrival_usec
	var poses: Array = p_feed.history.get(key, [])
	var index := poses.size()
	while index > 0 and poses[index - 1][0] >= at:
		if poses[index - 1][0] == at:
			return # the same tick twice
		index -= 1
	poses.insert(index, [at, EntityPacket.position_metres(p_packet.position_micrometres),
			EntityPacket.rotation_basis(p_packet.rotation_codes).get_rotation_quaternion(), p_packet.velocity_codes])
	if poses.size() > HISTORY_SIZE:
		poses.pop_front()
	p_feed.history[key] = poses


## The buffer and the clocks p_delta_seconds later. A clock that was moved is followed as the buffer's delay is, so
## drawn time runs a little fast or slow and never jumps.
func advance(p_delta_seconds: float) -> void:
	buffer.advance(p_delta_seconds)
	for clock: Array in _clocks.values():
		clock[1] = move_toward(clock[1], clock[0], JitterBuffer.SLEW * p_delta_seconds * 1e6)


## The island's time in microseconds since its tick 0, by its clock as drawn.
func island_usec(p_zone: int, p_now_usec: int) -> int:
	return p_now_usec - int(_clocks[p_zone][1]) if by_tick and _clocks.has(p_zone) else p_now_usec


## Where a player's root (ROOT) or part is drawn at p_now_usec, or null when it is not tracked.
func drawn(p_feed: RefCounted, p_player: int, p_part: int, p_now_usec: int) -> Variant:
	var known: Dictionary = players.get(p_player, {})
	if known.is_empty():
		return null
	return p_feed.smoothed_pose(history_key(known.zone, p_player, p_part), island_usec(known.zone, p_now_usec), buffer.delay_seconds)


func remove(p_feed: RefCounted, p_player: int) -> void:
	var known: Dictionary = players.get(p_player, {})
	if known.is_empty():
		return
	for part in range(ROOT, Packets.PART_HIPS + 1):
		p_feed.history.erase(history_key(known.zone, p_player, part))
	players.erase(p_player)


## An island's heartbeat has stated p_tick: a player it has not sent for AVATAR_GONE_AFTER_TICKS has left, or is out
## of sight. An island that has stopped states no later tick, and nobody leaves it.
func note_heartbeat(p_feed: RefCounted, p_zone: int, p_tick: int) -> void:
	for player: int in players.keys():
		var known: Dictionary = players[player]
		if known.zone == p_zone and EntityPacket.unsigned_less(known.tick + Packets.AVATAR_GONE_AFTER_TICKS, p_tick):
			remove(p_feed, player)


## The holder of an island has changed, and the new one goes on from the last committed tick: what was shown after it
## is not what happened. Everybody there is taken afresh.
func forget_zone(p_feed: RefCounted, p_zone: int) -> void:
	_clocks.erase(p_zone)
	for player: int in players.keys():
		if players[player].zone == p_zone:
			remove(p_feed, player)


func forget(p_feed: RefCounted) -> void:
	for player: int in players.keys():
		remove(p_feed, player)
	_clocks.clear()

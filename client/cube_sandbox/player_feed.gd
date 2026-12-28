# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## The people the authority sends: for each player the newest avatar packet, and the history of the root and of each
## tracked part. cube_feed.gd holds one, routes the two classes here, and draws the histories as it draws a held
## cube's: between two samples a short time back, and by dead reckoning past the newest. What is different is the
## time a sample is at. These packets carry the island's tick, so a sample is where its tick falls on the island's
## clock and not at the moment it arrived, and an uneven arrival does not bend the motion. How long a tick lasts is
## learned from the packets: an authority may count another number a second than the contract's, or run behind.

const EntityPacket := preload("entity_packet.gd")
const Packets := preload("player_packets.gd")
const JitterBuffer := preload("jitter_buffer.gd")
const TICK_USEC := 1000000.0 / Packets.TICK_HZ
const TICK_USEC_FEWEST := 1000000.0 / 128.0
const TICK_USEC_MOST := 1000000.0 / 8.0
## The length of a tick is that of the last so many packets, once there are the fewest.
const TICKS_LEARNED_FROM := 64
const TICKS_LEARNED_FROM_FEWEST := 8
const HISTORY_SIZE := 32
## The island's clock is where its earliest packets put it. A packet later than that moves it this much of the way,
## so that it follows an island that runs slow.
const CLOCK_CREEP := 1.0 / 16.0
## A packet this far from the clock is from an island that stopped or started again: the clock starts at it.
const CLOCK_RESTART_USEC := 500000
## When neither a heartbeat nor an avatar has come for this long, the feed itself has stopped, and with it everybody.
const SILENT_SECONDS_MOST := 1.5
## Somebody not heard of for this many ticks, two missed keyframes and a little, begins to fade, and is gone at
## Packets.AVATAR_GONE_AFTER_TICKS.
const FADES_AFTER_TICKS := 68
## Some authorities step people with the island, and give an avatar the heartbeat's tick; both kinds are drawn the same.
## After this many avatars that all had it, the client says which kind it has met.
const ISLAND_TICKS_TO_TELL := 96
const ISLAND_TICK_APART_MOST := 1
## Of a frame no more than this counts as silence: a client that stood still did not listen.
const SILENT_FRAME_SECONDS := 0.1
## The root's place in the history, beside the parts, which are from 1.
const ROOT := 0

## player -> {zone, player, tick, parts, input_tick, position_micrometres, velocity_codes, hlc}
var players := {}
## zone -> [the newest tick of anybody's avatar, how many ticks have had one that came], and player -> that number when
## their own last came. Ticks that never came count for nobody: what the network loses, it loses of everybody.
var _ticks_heard := {}
var _last_heard := {}
var _silent_seconds := 0.0
var _avatars_on_heartbeat := 0
var _kind_said := false
## How far behind the island's clock people are drawn.
var buffer := JitterBuffer.new()
## Off, a sample is at the moment it arrived, as a held cube's is: a control.
var by_tick := true
## zone -> [the newest tick, when it was, how long a tick lasts, the last arrivals as [tick, when]], in microseconds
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
	if not known.is_empty() and not EntityPacket.unsigned_less(known.tick, p_avatar.tick):
		return
	var late := _note_clock(p_avatar.zone, p_avatar.tick, p_arrival_usec)
	if not known.is_empty():
		buffer.note_wait(((p_avatar.tick - known.tick) * float(_clocks[p_avatar.zone][2]) + late) / 1e6)
	for part in range(Packets.PART_HEAD, Packets.PART_HIPS + 1):
		if not p_avatar.parts & (1 << part):
			# Lost: when it is tracked again it is somewhere else, and nothing is drawn between the two places.
			p_feed.history.erase(history_key(p_avatar.zone, p_avatar.player, part))
	if not _ticks_heard.has(p_avatar.zone) or EntityPacket.unsigned_less(_ticks_heard[p_avatar.zone][0], p_avatar.tick):
		_ticks_heard[p_avatar.zone] = [p_avatar.tick, _ticks_heard.get(p_avatar.zone, [0, 0])[1] + 1]
	_last_heard[p_avatar.player] = _ticks_heard[p_avatar.zone][1]
	players[p_avatar.player] = p_avatar
	_silent_seconds = 0.0
	_note_kind(p_feed, p_avatar)
	_keep(p_feed, p_avatar, ROOT, p_arrival_usec)


## Sets the island's clock by a packet; how late the packet is by it, in microseconds.
func _note_clock(p_zone: int, p_tick: int, p_arrival_usec: int) -> float:
	var clock: Array = _clocks.get(p_zone, [])
	if clock.is_empty() or absf(p_arrival_usec - _usec_of(clock, p_tick)) > CLOCK_RESTART_USEC:
		_clocks[p_zone] = [p_tick, float(p_arrival_usec), TICK_USEC, [[p_tick, p_arrival_usec]]]
		return 0.0
	if p_tick <= clock[0]:
		return maxf(p_arrival_usec - _usec_of(clock, p_tick), 0.0)
	var late := p_arrival_usec - _usec_of(clock, p_tick)
	clock[1] = _usec_of(clock, p_tick) + (late if late < 0.0 else late * CLOCK_CREEP)
	clock[0] = p_tick
	var arrivals: Array = clock[3]
	arrivals.append([p_tick, p_arrival_usec])
	if arrivals.size() > TICKS_LEARNED_FROM:
		arrivals.pop_front()
	if arrivals.size() >= TICKS_LEARNED_FROM_FEWEST:
		clock[2] = _tick_length(arrivals)
	return maxf(late, 0.0)


static func _usec_of(p_clock: Array, p_tick: int) -> float:
	return p_clock[1] + (p_tick - p_clock[0]) * p_clock[2]


## The slope of the line nearest to the arrivals.
static func _tick_length(p_arrivals: Array) -> float:
	var ticks := 0.0
	var times := 0.0
	for arrival: Array in p_arrivals:
		ticks += float(arrival[0] - p_arrivals[0][0]) / p_arrivals.size()
		times += float(arrival[1] - p_arrivals[0][1]) / p_arrivals.size()
	var across := 0.0
	var along := 0.0
	for arrival: Array in p_arrivals:
		var tick: float = arrival[0] - p_arrivals[0][0] - ticks
		across += tick * (arrival[1] - p_arrivals[0][1] - times)
		along += tick * tick
	return clampf(across / along, TICK_USEC_FEWEST, TICK_USEC_MOST)


func _keep(p_feed: RefCounted, p_packet: Dictionary, p_part: int, p_arrival_usec: int) -> void:
	var key := history_key(p_packet.zone, p_packet.player, p_part)
	var at := int(_usec_of(_clocks[p_packet.zone], p_packet.tick)) if by_tick else p_arrival_usec
	var poses: Array = p_feed.history.get(key, [])
	var index := poses.size()
	while index > 0 and poses[index - 1][4] >= p_packet.tick:
		if poses[index - 1][4] == p_packet.tick:
			return # the same tick twice
		index -= 1
	# The clock is moved between two packets, and the samples stay in the order of their ticks.
	if index > 0:
		at = maxi(at, poses[index - 1][0] + 1)
	if index < poses.size():
		at = mini(at, poses[index][0] - 1)
	poses.insert(index, [at, EntityPacket.position_metres(p_packet.position_micrometres),
			EntityPacket.rotation_basis(p_packet.rotation_codes).get_rotation_quaternion(), p_packet.velocity_codes, p_packet.tick])
	if poses.size() > HISTORY_SIZE:
		poses.pop_front()
	p_feed.history[key] = poses


func advance(p_feed: RefCounted, p_delta_seconds: float) -> void:
	buffer.advance(p_delta_seconds)
	_silent_seconds += minf(p_delta_seconds, SILENT_FRAME_SECONDS)
	for player: int in players.keys():
		# Once a frame, when all that has arrived is taken. A session that stands somewhere is always sent its own avatar,
		# so the island's ticks go on being heard when somebody else leaves or walks out of sight.
		if _silent_seconds > SILENT_SECONDS_MOST or _missed(player) >= Packets.AVATAR_GONE_AFTER_TICKS:
			remove(p_feed, player)


func _missed(p_player: int) -> int:
	return _ticks_heard[players[p_player].zone][1] - _last_heard[p_player]


## How much of a player is still there: 1, and less to 0 while others are heard of and they are not.
func presence(p_player: int) -> float:
	return 1.0 - clampf(float(_missed(p_player) - FADES_AFTER_TICKS) / (Packets.AVATAR_GONE_AFTER_TICKS - FADES_AFTER_TICKS), 0.0, 1.0)


func note_heartbeat() -> void:
	_silent_seconds = 0.0


func _note_kind(p_feed: RefCounted, p_avatar: Dictionary) -> void:
	if _kind_said or p_feed.last_heartbeat.is_empty() or p_feed.last_heartbeat.zone != p_avatar.zone:
		return
	if absi(p_avatar.tick - p_feed.last_heartbeat.tick) > ISLAND_TICK_APART_MOST:
		_kind_said = true
		return
	_avatars_on_heartbeat += 1
	if _avatars_on_heartbeat >= ISLAND_TICKS_TO_TELL:
		_kind_said = true
		print("cube sandbox: this authority steps people on the island's own tick, not on one of their own: when the island is late, so are they")


## How long a tick of a zone lasts, by its packets, or 0.
func tick_seconds(p_zone: int) -> float:
	return _clocks[p_zone][2] / 1e6 if _clocks.has(p_zone) else 0.0


## The tick of a player's root as drawn at p_now_usec, with its fraction, or -1 when there is none.
func shown_tick(p_feed: RefCounted, p_player: int, p_now_usec: int) -> float:
	var known: Dictionary = players.get(p_player, {})
	var poses: Array = [] if known.is_empty() else p_feed.history.get(history_key(known.zone, p_player, ROOT), [])
	var at := p_now_usec - buffer.delay_seconds * 1e6
	if poses.is_empty() or at < poses[0][0]:
		return -1.0
	for index in range(1, poses.size()):
		if at < poses[index][0]:
			return lerpf(poses[index - 1][4], poses[index][4], (at - poses[index - 1][0]) / float(poses[index][0] - poses[index - 1][0]))
	return poses[-1][4] + (at - poses[-1][0]) / _clocks[known.zone][2]


## Where a player's root (ROOT) or part is drawn at p_now_usec, or null when it is not tracked.
func drawn(p_feed: RefCounted, p_player: int, p_part: int, p_now_usec: int) -> Variant:
	var known: Dictionary = players.get(p_player, {})
	if known.is_empty():
		return null
	return p_feed.smoothed_pose(history_key(known.zone, p_player, p_part), p_now_usec, buffer.delay_seconds)


func remove(p_feed: RefCounted, p_player: int) -> void:
	var known: Dictionary = players.get(p_player, {})
	if known.is_empty():
		return
	for part in range(ROOT, Packets.PART_HIPS + 1):
		p_feed.history.erase(history_key(known.zone, p_player, part))
	players.erase(p_player)


## The holder of an island has changed, and the new one goes on from the last committed tick: what was shown after it
## is not what happened. Everybody there is taken afresh.
func forget_zone(p_feed: RefCounted, p_zone: int) -> void:
	_clocks.erase(p_zone)
	_ticks_heard.erase(p_zone)
	for player: int in players.keys():
		if players[player].zone == p_zone:
			remove(p_feed, player)


func forget(p_feed: RefCounted) -> void:
	for player: int in players.keys():
		remove(p_feed, player)
	_ticks_heard.clear()
	_kind_said = false
	_avatars_on_heartbeat = 0
	_clocks.clear()

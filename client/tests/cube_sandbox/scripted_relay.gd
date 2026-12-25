# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## Stands in for the authority's half of a person on the tick, in the process of a check: it takes MOVE and tracked
## parts, steps each root, and gives back the avatar and part packets and the heartbeat, in the contract's own bytes
## (player_packets.gd, held to player_vectors.json). Whoever drives it says when a tick is and carries the datagrams.
## It is a test's: it has no lease, no commit, no interest and no session of its own.

const EntityPacket := preload("res://cube_sandbox/entity_packet.gd")
const Packets := preload("res://cube_sandbox/player_packets.gd")
const Commands := preload("res://cube_sandbox/command_packets.gd")


class Person extends RefCounted:
	var root: Array[int] = [0, 0, 0]
	var velocity: Array[int] = [0, 0, 0]
	var move := {} # the newest MOVE taken
	var move_age := 0 # island ticks since it was
	var parts := {} # part -> the newest packet of it
	## Island tick -> [the root in micrometres after it, part -> the client's tick of what was sent of it].
	var record := {}


const LEAVES_SAID := 3
var _leaving := {} # player -> their last root
var _said_left := {} # player -> how often
var zone := 7777
var tick := 0
var epoch := 1
var people := {} # player -> Person
## Where a person starts, by player; the origin when not said.
var starts := {}
## An authority that knows no players: it takes none of these packets and sends heartbeats only.
var knows_players := true
## A planted miss: the player nobody is sent.
var withheld := 0
## What it took and dropped, by reason.
var dropped := {}
## The HELLOs of this zone. None is answered, as netphysd answers none.
var hellos := 0


func _drop(p_why: String) -> void:
	dropped[p_why] = dropped.get(p_why, 0) + 1


## A datagram from the session of p_player.
func take(p_player: int, p_bytes: PackedByteArray) -> void:
	if not knows_players or p_bytes.size() != EntityPacket.SIZE:
		return
	var packet_class := EntityPacket.class_of(p_bytes.decode_u32(EntityPacket.OFFSET_CLASS_OWNER))
	if packet_class == EntityPacket.CLASS_AVATAR:
		_drop("a position sent by a client")
		return
	var hello := Commands.decode(Commands.TYPE_HELLO, p_bytes)
	if not hello.is_empty() and hello.zone == zone and hello.player == p_player:
		hellos += 1
		return
	var move := Packets.decode_move(p_bytes)
	var part := Packets.decode_part(p_bytes)
	if not move.is_empty() and move.player == p_player and move.zone == zone:
		if not people.has(p_player):
			people[p_player] = Person.new()
			people[p_player].root.assign(starts.get(p_player, [0, 0, 0]))
		var person: Person = people[p_player]
		if person.move.is_empty() or person.move.tick < move.tick:
			person.move = move
			person.move_age = 0
	elif not part.is_empty() and part.player == p_player and part.zone == zone and people.has(p_player):
		var person: Person = people[p_player]
		if not person.parts.has(part.part) or person.parts[part.part].tick < part.tick:
			person.parts[part.part] = part
	elif packet_class != EntityPacket.CLASS_PROP:
		_drop("not this session's")


## One island tick: the datagrams for each viewer in p_viewers, by player.
func step(p_viewers: Array) -> Dictionary:
	tick += 1
	var sent := {}
	for viewer: int in p_viewers:
		sent[viewer] = [_heartbeat()] as Array[PackedByteArray]
	if not knows_players:
		return sent
	for player: int in _leaving.keys():
		_says_left(sent, player, _leaving[player])
		if _said_left[player] >= LEAVES_SAID:
			_leaving.erase(player)
	for player: int in people:
		var person: Person = people[player]
		person.move_age += 1
		person.velocity = Packets.velocity_of(person.move.direction if person.move_age <= Packets.MOVE_HELD_TICKS else Vector2i.ZERO)
		person.root = Packets.step_root(person.root, person.velocity)
		if player == withheld:
			_says_left(sent, player, person.root)
			continue
		_said_left.erase(player)
		var tracked := 0
		var packets: Array[PackedByteArray] = []
		var sampled := {}
		for part: int in person.parts:
			if not person.move.parts & (1 << part):
				continue
			tracked |= 1 << part
			var from: Dictionary = person.parts[part]
			sampled[part] = from.tick
			var relayed := Packets.relayed_part(person.root, person.velocity, from.position_micrometres, from.velocity_codes)
			packets.append(Packets.encode_part({ player = player, zone = zone, part = part, position_micrometres = relayed[0],
					velocity_codes = relayed[1], rotation_codes = from.rotation_codes, hlc = tick << 16, tick = tick }))
		var avatar := Packets.encode_avatar({ player = player, zone = zone, position_micrometres = person.root,
				velocity_codes = person.velocity, hlc = tick << 16, tick = tick, parts = tracked, input_tick = person.move.tick })
		person.record[tick] = [person.root, sampled]
		for viewer: int in p_viewers:
			sent[viewer].append(avatar)
			if viewer != player:
				sent[viewer].append_array(packets)
	return sent


func leave(p_player: int) -> void:
	if people.has(p_player):
		_leaving[p_player] = people[p_player].root
	people.erase(p_player)


## Three times, that p_player left.
func _says_left(p_sent: Dictionary, p_player: int, p_root: Array[int]) -> void:
	_said_left[p_player] = _said_left.get(p_player, 0) + 1
	if _said_left[p_player] > LEAVES_SAID:
		return
	for viewer: int in p_sent:
		p_sent[viewer].append(Packets.encode_avatar({ player = p_player, zone = zone, position_micrometres = p_root, velocity_codes = [0, 0, 0] as Array[int],
				hlc = tick << 16, tick = tick, parts = Packets.PARTS_LEFT, input_tick = 0 }))


func _heartbeat() -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(EntityPacket.SIZE)
	bytes.encode_u32(EntityPacket.OFFSET_CLASS_OWNER, EntityPacket.CLASS_COMMAND << 24)
	bytes.encode_u32(EntityPacket.OFFSET_SUB_INDEX, EntityPacket.HEARTBEAT_SUB_INDEX)
	bytes.encode_u32(EntityPacket.HEARTBEAT_OFFSET_ZONE, zone)
	bytes.encode_u64(EntityPacket.HEARTBEAT_OFFSET_OWNER, 1)
	bytes.encode_u64(EntityPacket.HEARTBEAT_OFFSET_EPOCH, epoch)
	bytes.encode_u64(EntityPacket.HEARTBEAT_OFFSET_TICK, tick)
	bytes.encode_u64(EntityPacket.HEARTBEAT_OFFSET_DURABLE_TICK, tick)
	return bytes

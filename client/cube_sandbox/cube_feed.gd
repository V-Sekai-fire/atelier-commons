# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## The authoritative STATE feed: the latest pose of every cube, keyed by (island zone, gid) because gids
## repeat across islands. Datagrams are routed as hidama's net/transport.mjs routes them: by exact size,
## then by class. Poses are drawn as received; the page's Makima dead reckoning is not ported yet.

const EntityPacket := preload("entity_packet.gd")

const HISTORY_SIZE := 32

## "zone:gid" -> {zone, gid, position_micrometres, rotation_codes, owner, tick, hlc}
var cubes := {}
## "zone:gid" -> the last HISTORY_SIZE poses of a cube a player holds, oldest first: [arrival usec, Vector3, Quaternion].
## A held cube's packets carry no tick (it is 0) and arrive unevenly, so they are drawn a short time behind the
## newest one, between the two around that time (smoothed_pose).
var history := {}
var last_heartbeat := {}
var _arrival_usec := 0


static func key(p_zone: int, p_gid: int) -> String:
	return "%d:%d" % [p_zone, p_gid]


## p_at_usec: when the datagram arrived; the clock, unless a check plays packets at times of its own.
func receive_datagram(p_bytes: PackedByteArray, p_at_usec := -1) -> void:
	_arrival_usec = Time.get_ticks_usec() if p_at_usec < 0 else p_at_usec
	match p_bytes.size():
		EntityPacket.SIZE:
			_receive_packet(p_bytes)
		EntityPacket.REPLY_SIZE:
			pass # grab replies come with grab and drag
		_:
			pass # no other size is on the wire


func _receive_packet(p_bytes: PackedByteArray) -> void:
	match EntityPacket.class_of(p_bytes.decode_u32(EntityPacket.OFFSET_CLASS_OWNER)):
		EntityPacket.CLASS_UNLISTED:
			pass
		EntityPacket.CLASS_COMMAND:
			# A command reuses the pose bytes as data; of the commands only the heartbeat is read.
			var heartbeat := EntityPacket.decode_island_heartbeat(p_bytes)
			if not heartbeat.is_empty():
				last_heartbeat = heartbeat
		_:
			_receive_state(p_bytes)


func _receive_state(p_bytes: PackedByteArray) -> void:
	var packet := EntityPacket.decode(p_bytes)
	if packet.gid == 0:
		return # gid 0 names no cube
	var prop := EntityPacket.decode_prop_payload(p_bytes)
	var tick: int = prop.get("tick", 0)
	var cube_key := key(packet.sub_index, packet.gid)
	var known: Dictionary = cubes.get(cube_key, {})
	# Datagrams reorder: a frame strictly behind the newest island tick taken for this cube is stale.
	if not known.is_empty() and EntityPacket.unsigned_less(tick, known.tick):
		return
	# A held cube carries no tick; its hlc counts the authority's commits on it, so a held packet behind the newest
	# one is a reordered datagram.
	if EntityPacket.owner_of(packet.class_owner) != 0 and _is_stale(known, packet):
		return
	cubes[cube_key] = {
		zone = packet.sub_index,
		gid = packet.gid,
		position_micrometres = packet.position_micrometres,
		rotation_codes = packet.rotation_codes,
		owner = EntityPacket.owner_of(packet.class_owner),
		tick = tick,
		hlc = packet.hlc,
	}
	if EntityPacket.owner_of(packet.class_owner) == 0:
		history.erase(cube_key)
		return
	var poses: Array = history.get(cube_key, [])
	poses.append([_arrival_usec, EntityPacket.position_metres(packet.position_micrometres),
			EntityPacket.rotation_basis(packet.rotation_codes).get_rotation_quaternion()])
	if poses.size() > HISTORY_SIZE:
		poses.pop_front()
	history[cube_key] = poses


func _is_stale(p_known: Dictionary, p_packet: Dictionary) -> bool:
	return not p_known.is_empty() and p_known.owner != 0 and EntityPacket.unsigned_less(p_packet.hlc, p_known.hlc)


## A held cube's pose p_delay_seconds before p_now_usec: between the two packets around that time, the oldest kept
## before them, and the newest after them. It never runs ahead of the authority: when packets stop the cube goes
## on to the newest pose and holds there. null for a cube nobody holds.
func smoothed_pose(p_cube_key: String, p_now_usec: int, p_delay_seconds: float) -> Variant:
	var poses: Array = history.get(p_cube_key, [])
	if poses.is_empty():
		return null
	var at := p_now_usec - int(p_delay_seconds * 1e6)
	var after := poses.size() - 1
	while after > 0 and poses[after - 1][0] > at:
		after -= 1
	var to: Array = poses[after]
	if after == 0 or to[0] <= at:
		return Transform3D(Basis(to[2] as Quaternion), to[1])
	var from: Array = poses[after - 1]
	var weight := clampf(float(at - from[0]) / float(to[0] - from[0]), 0.0, 1.0)
	return Transform3D(Basis((from[2] as Quaternion).slerp(to[2], weight)), (from[1] as Vector3).lerp(to[1], weight))


## After a reconnect the island's ticks may have started again, so every cube takes its next frame.
func forget_ticks() -> void:
	for cube: Dictionary in cubes.values():
		cube.tick = 0
		cube.hlc = 0
	history.clear()

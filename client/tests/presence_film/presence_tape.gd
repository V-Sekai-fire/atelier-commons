# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## A tape of a live run, in the format of the judge's recorder:
##   PREFIX.packets  a record of 112 bytes for each packet, as it was received: u64 microseconds, u32 session, 100 bytes
##   PREFIX.events   "microseconds session player what"; the last line is "finished"
##   PREFIX.moves    "microseconds session player tick x z": each MOVE sent, and the tick it carried
##   PREFIX.live     "microseconds delta session who places", the delta as the bits of a double: each frame of a watched client, and whom it drew
## All times are of the one clock of the one process that ran every walker.

const RECORD := 112
const Packets := preload("res://cube_sandbox/player_packets.gd")

## session -> player
const TICKS_BRIDGED := 3.0

var players := {}
## session -> [[microseconds, offset of the packet in _data]], in the order they came
var packets := {}
## session -> [[microseconds, seconds, who, places]]
var frames := {}
## player -> { tick: [x, y, z] in micrometres }, by the word of their own session
var own_places := {}
## [microseconds, tick] of each tick of the people when the first packet of it, or of a later one, came to any session.
## All sessions are of one process and one clock.
var first_heard: Array = []
## case -> [begins, ends], in microseconds
var cases := {}
## "player line" -> the moments at which that player began that line of the script
var lines := {}
## The time of the first event, from which the judge counts its cells.
var begin := -1
var finished := false
var _data := PackedByteArray()


func load_from(p_prefix: String) -> bool:
	for line in FileAccess.get_file_as_string(p_prefix + ".events").split("\n", false):
		var fields := line.split(" ", true, 3)
		if fields.size() < 4:
			continue
		finished = fields[3] == "finished"
		if fields[3] == "connect":
			players[int(fields[1])] = int(fields[2])
		if begin < 0:
			begin = int(fields[0])
		if fields[3].begins_with("line "):
			lines.get_or_add("%s %s" % [fields[2], fields[3].trim_prefix("line ")], []).append(int(fields[0]))
		elif fields[3].begins_with("case "):
			cases[fields[3].trim_prefix("case ")] = [int(fields[0]), 0x7fffffffffffffff]
		elif fields[3].begins_with("end "):
			cases[fields[3].trim_prefix("end ")][1] = int(fields[0])
	_data = FileAccess.get_file_as_bytes(p_prefix + ".packets")
	for session: int in players:
		packets[session] = []
		own_places[players[session]] = {}
	for offset in range(0, _data.size() - RECORD + 1, RECORD):
		var session := _data.decode_u32(offset + 8)
		packets[session].append([_data.decode_u64(offset), offset + 12])
		var player: int = players[session]
		if _data[offset + 12 + 51] == 1 and (first_heard.is_empty() or _data.decode_u64(offset + 12 + 68) > first_heard[-1][1]):
			first_heard.append([_data.decode_u64(offset), _data.decode_u64(offset + 12 + 68)])
		if _data[offset + 12 + 51] == 1 and _data.decode_u32(offset + 12) == player:
			var avatar := Packets.decode_avatar(_data.slice(offset + 12, offset + RECORD))
			if not avatar.is_empty():
				own_places[player][avatar.tick] = avatar.position_micrometres
	if FileAccess.file_exists(p_prefix + ".live"):
		for line in FileAccess.get_file_as_string(p_prefix + ".live").split("\n", false):
			var fields := line.split(" ")
			var session := int(fields[2])
			if not frames.has(session):
				frames[session] = []
			frames[session].append([int(fields[0]), _number(int(fields[1])), fields[3], int(fields[4])])
	_make_frames()
	return not packets.is_empty()


## A session that was not watched drew nothing, so its tape has no frames: then a client of 60 frames a second is played,
## and "?" says that there is no live run to hold it to.
func _make_frames() -> void:
	for session: int in packets:
		if frames.has(session):
			continue
		frames[session] = []
		if packets[session].is_empty():
			continue
		for at in range(packets[session][0][0], packets[session][-1][0] + 2000000, 16667):
			frames[session].append([at, 1.0 / 60.0, "?", 0])


static func _number(p_bits: int) -> float:
	var bytes := PackedByteArray()
	bytes.resize(8)
	bytes.encode_s64(0, p_bits)
	return bytes.decode_double(0)


## The newest tick of which any session had heard, or -1.
func newest_tick_at(p_usec: int) -> int:
	var after := first_heard.bsearch_custom(p_usec, func(p_entry: Array, p_at: int) -> bool: return p_entry[0] <= p_at)
	return first_heard[after - 1][1] if after > 0 else -1


func bytes_at(p_offset: int) -> PackedByteArray:
	return _data.slice(p_offset, p_offset + 100)


func session_of(p_player: int) -> int:
	for session: int in players:
		if players[session] == p_player:
			return session
	return -1


## Where the server had a player at a tick with its fraction, in metres, or null. A late server skips a tick, and between
## two that it sent a person walked straight.
func place_at(p_player: int, p_tick: float) -> Variant:
	var places: Dictionary = own_places.get(p_player, {})
	var before := floori(p_tick)
	var after := before + 1
	while before > p_tick - TICKS_BRIDGED and not places.has(before):
		before -= 1
	while after < p_tick + TICKS_BRIDGED and not places.has(after):
		after += 1
	if not places.has(before) or not places.has(after):
		return null
	var one := Vector3(places[before][0], places[before][1], places[before][2]) / 1e6
	return one.lerp(Vector3(places[after][0], places[after][1], places[after][2]) / 1e6, (p_tick - before) / (after - before))


## Exact: the squares of 120 m in micrometres are under 2^54.
static func metres(p_one: Array, p_other: Array) -> float:
	var square := 0
	for axis in 3:
		square += (int(p_one[axis]) - int(p_other[axis])) * (int(p_one[axis]) - int(p_other[axis]))
	return sqrt(float(square)) / 1e6

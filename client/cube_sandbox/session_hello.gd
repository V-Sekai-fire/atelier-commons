# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## The commands of a session, as fdbserver/netphys/session_wire.h lays them out. A connection says HELLO: the zone it
## asks for, its player, and the token of a session it goes on with, or 0. The island authority hands a connection
## nothing until it has answered WELCOME, or REDIRECT when another instance holds the zone. netphysd knows none of
## these: it feeds a connection at once, and drops them.
##   hello (0x7F04) and welcome (0x7F05), 16 bytes: zone u32 at 0, player u32 at 4, token u64 at 8
##   redirect (0x7F06), 13 bytes and the row: zone u32 at 0, the holder's id u64 at 4, the row's length u8 at 12, and
##     the row at 13: host:udp port:discovery port:certificate hash, the hash left out when it does not fit

const Commands := preload("provisional_commands.gd")
const EntityPacket := preload("entity_packet.gd")
const TYPE_HELLO := 0x7f04
const TYPE_WELCOME := 0x7f05
const TYPE_REDIRECT := 0x7f06
const SESSION_BYTES := 16
const REDIRECT_BYTES := 13
## How long a HELLO waits for its answer before it is said again.
const REPEAT_SECONDS := 0.25

## The session's token, or 0 before a welcome. It is kept over a lost connection, so that the next one goes on with it.
var token := 0
var welcomed := false
## Set when a cube comes before any welcome: this authority asks for no HELLO.
var unasked := false
var _wait_seconds := 0.0


func connected() -> void:
	welcomed = false
	unasked = false
	_wait_seconds = 0.0


## The HELLO to send now, or empty.
func due(p_delta: float, p_zone: int, p_player: int) -> PackedByteArray:
	if welcomed or unasked:
		return PackedByteArray()
	_wait_seconds -= p_delta
	if _wait_seconds > 0.0:
		return PackedByteArray()
	_wait_seconds = REPEAT_SECONDS
	return encode(TYPE_HELLO, p_zone, p_player, token)


## Reads one datagram. Returns the redirect it is, {zone, owner, endpoint}, or an empty dictionary.
func receive(p_bytes: PackedByteArray, p_zone: int) -> Dictionary:
	if p_bytes.size() == EntityPacket.REPLY_SIZE:
		if not welcomed and p_bytes[0] == 1 and p_bytes.slice(1) == PackedByteArray([0, 0, 0, 0]):
			token = 0 # the token names no session of this zone: a new one is asked for
		return {}
	if p_bytes.size() != EntityPacket.SIZE:
		return {}
	if EntityPacket.class_of(p_bytes.decode_u32(EntityPacket.OFFSET_CLASS_OWNER)) == EntityPacket.CLASS_PROP:
		unasked = unasked or not welcomed
		return {}
	var run := Commands._run(p_bytes, TYPE_WELCOME, SESSION_BYTES)
	if not run.is_empty():
		if run.decode_u32(0) == p_zone and run.decode_s64(8) != 0:
			token = run.decode_s64(8)
			welcomed = true
		return {}
	var used := p_bytes.decode_u32(EntityPacket.OFFSET_SUB_INDEX) >> 16
	run = Commands._run(p_bytes, TYPE_REDIRECT, used)
	if run.is_empty() or used < REDIRECT_BYTES or used != REDIRECT_BYTES + run[12] or used > Commands.RUN_BYTES:
		return {}
	return { zone = run.decode_u32(0), owner = run.decode_s64(4), endpoint = run.slice(REDIRECT_BYTES, used).get_string_from_ascii() }


static func encode(p_type: int, p_zone: int, p_player: int, p_token: int) -> PackedByteArray:
	var run := PackedByteArray()
	run.resize(Commands.RUN_BYTES)
	run.encode_u32(0, p_zone)
	run.encode_u32(4, p_player)
	run.encode_s64(8, p_token)
	return Commands._packet(p_type, SESSION_BYTES, run)

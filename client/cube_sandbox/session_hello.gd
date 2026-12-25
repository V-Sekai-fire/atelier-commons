# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## The commands of a session (commands.md, HELLO, WELCOME, and BYE). A connection says HELLO: the zone it asks for, its
## player, and the token of a session it goes on with, or 0. The island authority hands a connection nothing until it
## has answered WELCOME, or REDIRECT when another instance holds the zone. netphysd knows none of these: it feeds a
## connection at once, and drops them.

const Commands := preload("command_packets.gd")
const EntityPacket := preload("entity_packet.gd")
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
	return Commands.encode(Commands.TYPE_HELLO, { zone = p_zone, player = p_player, token = token })


## Whether the authority says that a later connection has taken the player: a BYE that names no session.
func is_taken(p_bytes: PackedByteArray, p_zone: int, p_player: int) -> bool:
	var bye := Commands.decode(Commands.TYPE_BYE, p_bytes)
	return not bye.is_empty() and bye.zone == p_zone and bye.player == p_player and bye.token == 0


## Reads one datagram. Returns the redirect it is, with the fields of Commands.RUNS, or an empty dictionary.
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
	var welcome := Commands.decode(Commands.TYPE_WELCOME, p_bytes)
	if not welcome.is_empty():
		if welcome.zone == p_zone and welcome.token != 0:
			token = welcome.token
			welcomed = true
		return {}
	return Commands.decode(Commands.TYPE_REDIRECT, p_bytes)

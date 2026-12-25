# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## What a session must not lose: HELLO, and the requests for a cube with their answers. They go on one stream that the
## client opens for the whole session, so none is asked twice and nothing waits for a time to pass. A message has its
## length before it, two bytes, the higher first. A request has a number after it, from 1, and what the authority says
## of it has the same number: first the answer, and of a release later once that the cube rests, or that somebody took it.
##
## When the authority refuses the stream or ends it, everything that was asked has failed, and `failed` says so.

const CubeHold := preload("cube_hold.gd")
const EntityPacket := preload("entity_packet.gd")
const LENGTH_BYTES := 2
const NUMBER_BYTES := 4
const ANSWER_BYTES := EntityPacket.REPLY_SIZE + NUMBER_BYTES
const OUTCOME_RESTS := 7
const OUTCOME_TAKEN := 8

var failed := false
var _peer: Object
var _stream := -1
var _last_number := 0
var _coming := PackedByteArray()
var _waiting := {} # number -> [action, gid] of what the authority has still to speak of


## p_peer has the stream's methods of the engine's WebTransportPeer. False when it opens none.
func open(p_peer: Object) -> bool:
	_peer = p_peer
	_stream = int(p_peer.call("open_bidirectional_stream"))
	failed = _stream < 0
	return not failed


func hello(p_packet: PackedByteArray) -> void:
	_write(p_packet)


## The number of the request, or 0 when it could not be asked.
func ask(p_action: int, p_zone: int, p_gid: int, p_player: int) -> int:
	if failed or _stream < 0:
		return 0
	_last_number += 1
	var message := CubeHold.request(p_action, p_zone, p_gid, p_player)
	message.resize(CubeHold.REQUEST_SIZE + NUMBER_BYTES)
	for index in NUMBER_BYTES:
		message[CubeHold.REQUEST_SIZE + index] = (_last_number >> (24 - 8 * index)) & 0xff
	_waiting[_last_number] = [p_action, p_gid]
	_write(message)
	return 0 if failed else _last_number


func is_waiting(p_number: int) -> bool:
	return _waiting.has(p_number)


## What the authority has said since, as { number, action, gid, outcome }, in its order. Once after the stream has failed,
## it also has each request that is still open, with the outcome -1.
func take() -> Array[Dictionary]:
	var said: Array[Dictionary] = []
	if _stream < 0:
		return said
	var available := int(_peer.call("stream_get_available_bytes", _stream))
	if available > 0:
		_coming.append_array(_peer.call("stream_read", _stream, available))
	var at := 0
	while _coming.size() - at >= LENGTH_BYTES:
		if (_coming[at] << 8 | _coming[at + 1]) != ANSWER_BYTES:
			failed = true # nothing after it can be read either
			break
		if _coming.size() - at < LENGTH_BYTES + ANSWER_BYTES:
			break
		_hear(_coming.slice(at + LENGTH_BYTES, at + LENGTH_BYTES + ANSWER_BYTES), said)
		at += LENGTH_BYTES + ANSWER_BYTES
	_coming = _coming.slice(at)
	if failed or _peer.call("stream_is_finished", _stream):
		failed = true
		_peer.call("stream_close", _stream)
		_stream = -1
		for number: int in _waiting:
			said.append({ number = number, action = _waiting[number][0], gid = _waiting[number][1], outcome = -1 })
		_waiting.clear()
	return said


func _hear(p_answer: PackedByteArray, p_said: Array[Dictionary]) -> void:
	var reply := CubeHold.reply(p_answer.slice(0, EntityPacket.REPLY_SIZE))
	var number := 0
	for index in NUMBER_BYTES:
		number = number << 8 | p_answer[EntityPacket.REPLY_SIZE + index]
	var asked: Array = _waiting.get(number, [])
	if asked.is_empty():
		return
	# Of a cube that was put down there is more to come.
	if reply.outcome != CubeHold.OUTCOME_PENDING and not (asked[0] == CubeHold.OP_RELEASE and reply.outcome == CubeHold.OUTCOME_COMMITTED):
		_waiting.erase(number)
	p_said.append({ number = number, action = asked[0], gid = reply.gid, outcome = reply.outcome })


func _write(p_message: PackedByteArray) -> void:
	if failed or _stream < 0:
		return
	var framed := PackedByteArray([p_message.size() >> 8, p_message.size() & 0xff])
	framed.append_array(p_message)
	if int(_peer.call("stream_write", _stream, framed)) != OK:
		failed = true

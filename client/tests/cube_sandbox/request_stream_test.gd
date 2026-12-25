# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The stream of requests against a peer made here, which speaks netphysd's side of it (fdbserver/netphys/NetphysFeed.h).
## Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/request_stream_test.gd
## Answers come in whole, byte by byte and several at once, and out of the order that was asked. Controls: an answer with
## another request's number must not be taken for this one's, and a message of another length must end the stream.

const RequestStream := preload("res://cube_sandbox/request_stream.gd")
const CubeHold := preload("res://cube_sandbox/cube_hold.gd")


class Peer extends RefCounted:
	var refuses := false
	var ended := false
	var closed := false
	var written := PackedByteArray()
	var coming := PackedByteArray()

	func open_bidirectional_stream() -> int:
		return -1 if refuses else 4

	func stream_write(_p_stream: int, p_bytes: PackedByteArray) -> Error:
		written.append_array(p_bytes)
		return ERR_UNAVAILABLE if ended else OK

	func stream_get_available_bytes(_p_stream: int) -> int:
		return coming.size()

	func stream_read(_p_stream: int, p_count: int) -> PackedByteArray:
		var read := coming.slice(0, p_count)
		coming = coming.slice(p_count)
		return read

	func stream_is_finished(_p_stream: int) -> bool:
		return ended

	func stream_close(_p_stream: int) -> void:
		closed = true


var _checks := 0
var _problems := 0


func _require(p_holds: bool, p_what: String) -> void:
	_checks += 1
	if not p_holds:
		_problems += 1
		print("REQUEST_STREAM problem: ", p_what)


static func _answer(p_outcome: int, p_gid: int, p_number: int) -> PackedByteArray:
	return PackedByteArray([0, 9, p_outcome, 0, 0, p_gid >> 8, p_gid & 0xff, 0, 0, p_number >> 8, p_number & 0xff])


func _initialize() -> void:
	var peer := Peer.new()
	var stream := RequestStream.new()
	_require(stream.open(peer), "a stream opens")
	var greeting := PackedByteArray()
	greeting.resize(100)
	greeting[7] = 9
	stream.hello(greeting)
	_require(peer.written.size() == 102 and peer.written[0] == 0 and peer.written[1] == 100 and peer.written.slice(2) == greeting, "HELLO is not first, whole")
	peer.written.clear()
	var grab := stream.ask(CubeHold.OP_GRAB, 1, 300, 201)
	_require(grab == 1 and peer.written.hex_encode() == "0011" + CubeHold.request(CubeHold.OP_GRAB, 1, 300, 201).hex_encode() + "00000001",
			"a grab is written as %s" % peer.written.hex_encode())
	var release := stream.ask(CubeHold.OP_RELEASE, 1, 301, 201)
	_require(stream.take().is_empty() and stream.is_waiting(grab) and stream.is_waiting(release), "an answer that nobody gave")

	peer.coming = _answer(CubeHold.OUTCOME_COMMITTED, 301, release) + _answer(CubeHold.OUTCOME_PENDING, 300, grab)
	var said := stream.take()
	_require(said.size() == 2 and said[0].number == release and said[0].gid == 301 and said[1].number == grab, "two at once, the later asked first: %s" % [said])
	_require(stream.is_waiting(grab) and stream.is_waiting(release), "after pending, and after a release is committed, more is to come")
	var heard := 0
	for byte in _answer(CubeHold.OUTCOME_COMMITTED, 300, grab):
		peer.coming.append(byte)
		heard += stream.take().size()
	_require(heard == 1 and not stream.is_waiting(grab), "byte by byte, %d answers" % heard)
	peer.coming = _answer(RequestStream.OUTCOME_RESTS, 301, release)
	said = stream.take()
	_require(said.size() == 1 and said[0].outcome == RequestStream.OUTCOME_RESTS and not stream.is_waiting(release), "that the cube rests")

	var again := stream.ask(CubeHold.OP_GRAB, 1, 300, 201)
	peer.coming = _answer(1, 300, grab)
	_require(stream.take().is_empty() and stream.is_waiting(again), "control: the late word on an earlier grab of the cube was taken for this one's")
	peer.ended = true
	said = stream.take()
	_require(stream.failed and peer.closed and said.size() == 1 and said[0].number == again and said[0].outcome == -1, "an ended stream fails what is open: %s" % [said])
	_require(stream.take().is_empty() and stream.ask(CubeHold.OP_GRAB, 1, 300, 201) == 0, "a failed stream is used")

	var other := Peer.new()
	stream = RequestStream.new()
	stream.open(other)
	other.coming = PackedByteArray([0, 8, 0, 0, 0, 0, 0, 0, 0, 0, 0])
	stream.take()
	_require(stream.failed, "control: a message of another length was read")
	other = Peer.new()
	other.refuses = true
	_require(not RequestStream.new().open(other), "a refused stream opens")
	print("REQUEST_STREAM %d checks, %d problems" % [_checks, _problems])
	print("REQUEST_STREAM_PASS" if _problems == 0 else "REQUEST_STREAM_FAIL")
	quit(0 if _problems == 0 else 1)

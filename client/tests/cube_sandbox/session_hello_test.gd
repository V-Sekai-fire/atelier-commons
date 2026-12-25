# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The client's side of a session (cube_sandbox/session_hello.gd), with no server:
##   godot --headless --path . --script res://tests/cube_sandbox/session_hello_test.gd
## The bytes are those of fdbserver/netphys/session_wire.h, printed by a program that includes it. The scene says
## HELLO until it is welcomed, stops for an authority that feeds it unasked, keeps its token over a lost connection,
## and connects to the instance a redirect names. A packet with one byte changed must not be taken.

const SessionHello := preload("res://cube_sandbox/session_hello.gd")
const FakeTransport := preload("res://tests/cube_sandbox/fake_transport.gd")
const SCENE_PATH := "res://cube_sandbox/cube_sandbox.tscn"
const HELLO := "00000000611e0000c900000008070605040302010000000000000000000000000000000000000000000000000000000000000080047f1000"
const REDIRECT := "00000000611e00008877665544332211143132372e302e302e313a373538333a373538343a000000000000000000000000000080067f2100"
const TOKEN := 0x0102030405060708
const PACKET_BYTES := 100

var _problems := PackedStringArray()
var _scene: Node
var _frame := 0


static func _packet(p_hexadecimal: String) -> PackedByteArray:
	var bytes := p_hexadecimal.hex_decode()
	bytes.resize(PACKET_BYTES)
	return bytes


func _expect(p_holds: bool, p_problem: String) -> void:
	if not p_holds:
		_problems.append(p_problem)


func _initialize() -> void:
	_expect(SessionHello.encode(SessionHello.TYPE_HELLO, 7777, 201, TOKEN) == _packet(HELLO), "a HELLO is not the bytes of session_wire.h")

	var session := SessionHello.new()
	_expect(not session.due(0.0, 7777, 201).is_empty(), "a connection does not say HELLO at once")
	_expect(session.due(0.1, 7777, 201).is_empty(), "the HELLO is said again before its time")
	_expect(not session.due(0.2, 7777, 201).is_empty(), "an unanswered HELLO is not said again")
	_expect(session.receive(SessionHello.encode(SessionHello.TYPE_WELCOME, 7778, 201, TOKEN), 7777).is_empty() and not session.welcomed,
			"a welcome of another zone was taken")
	session.receive(SessionHello.encode(SessionHello.TYPE_WELCOME, 7777, 201, TOKEN), 7777)
	_expect(session.welcomed and session.token == TOKEN, "the welcome was not taken")
	_expect(session.due(1.0, 7777, 201).is_empty(), "a welcomed connection says HELLO")
	session.connected()
	_expect(session.due(0.0, 7777, 201) == _packet(HELLO), "a new connection does not go on with its session's token")
	session.receive(PackedByteArray([1, 0, 0, 0, 0]), 7777)
	_expect(session.token == 0, "a token that names no session is kept")

	var redirect := session.receive(_packet(REDIRECT), 7777)
	_expect(redirect.get("zone", 0) == 7777 and redirect.get("owner", 0) == 0x1122334455667788
			and redirect.get("endpoint", "") == "127.0.0.1:7583:7584:", "the redirect was read as %s" % redirect)
	for offset in [12 + 4, 52, 54, 51]:
		var changed := _packet(REDIRECT)
		changed[offset] += 1
		_expect(session.receive(changed, 7777).is_empty(), "control: a redirect with byte %d changed was taken" % offset)

	_scene = (load(SCENE_PATH) as PackedScene).instantiate()
	_scene.autostart = false
	root.add_child(_scene)


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame == 2:
		_scene.start_with_transport(FakeTransport.new(), "https://127.0.0.1:9000/zone", PackedStringArray())
		_scene.configuration.zone = 7777
		_scene.player = 201
	elif _frame == 6:
		var sent: Array[PackedByteArray] = _scene.transport.sent_datagrams
		_expect(sent.size() > 0 and sent[0] == SessionHello.encode(SessionHello.TYPE_HELLO, 7777, 201, 0), "the scene did not say HELLO first")
		_scene.transport.pending_datagrams.append(_packet(REDIRECT))
	elif _frame == 8:
		_expect(_scene.configuration.url == "https://127.0.0.1:7583/zone", "the scene did not go to the holder: %s" % _scene.configuration.url)
		_expect(_scene.configuration.discovery_url == "http://127.0.0.1:7584/cert-hash", "nor to its discovery")
		if _problems.is_empty():
			print("SESSION_HELLO_PASS")
		else:
			print("SESSION_HELLO_FAIL ", "; ".join(_problems))
		quit(0 if _problems.is_empty() else 1)
	return false

# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The client's side of a session (cube_sandbox/session_hello.gd), with no server:
##   godot --headless --path . --script res://tests/cube_sandbox/session_hello_test.gd
## The scene says
## HELLO until it is welcomed, stops for an authority that feeds it unasked, keeps its token over a lost connection,
## and connects to the instance a redirect names. When a later connection has taken the player it closes, and comes back
## only when the person asks. A packet with one byte changed must not be taken.

const SessionHello := preload("res://cube_sandbox/session_hello.gd")
const PoseSource := preload("res://tests/cube_sandbox/walking_pose_source.gd")
const FakeTransport := preload("res://tests/cube_sandbox/fake_transport.gd")
const Commands := preload("res://cube_sandbox/command_packets.gd")
const SCENE_PATH := "res://cube_sandbox/cube_sandbox.tscn"
const TOKEN := 0x0102030405060708

var _problems := PackedStringArray()
var _scene: Node
var _frame := 0
var _since_usec := 0
var _connected_usec := 0


static func _session(p_type: int, p_zone: int, p_token: int) -> PackedByteArray:
	return Commands.encode(p_type, { zone = p_zone, player = 201, token = p_token })


static func _redirect() -> PackedByteArray:
	var hash := PackedByteArray()
	hash.resize(32)
	return Commands.encode(Commands.TYPE_REDIRECT, { zone = 7777, owner = 0x1122334455667788,
			address = PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff, 127, 0, 0, 1]), port = 7583,
			discovery_port = 7584, certificate_hash = hash })


func _expect(p_holds: bool, p_problem: String) -> void:
	if not p_holds:
		_problems.append(p_problem)


func _initialize() -> void:
	var session := SessionHello.new()
	_expect(not session.due(0.0, 7777, 201).is_empty(), "a connection does not say HELLO at once")
	_expect(session.due(0.1, 7777, 201).is_empty(), "the HELLO is said again before its time")
	_expect(not session.due(0.2, 7777, 201).is_empty(), "an unanswered HELLO is not said again")
	_expect(session.receive(_session(Commands.TYPE_WELCOME, 7778, TOKEN), 7777).is_empty() and not session.welcomed,
			"a welcome of another zone was taken")
	session.receive(_session(Commands.TYPE_WELCOME, 7777, TOKEN), 7777)
	_expect(session.welcomed and session.token == TOKEN, "the welcome was not taken")
	_expect(session.due(1.0, 7777, 201).is_empty(), "a welcomed connection says HELLO")
	session.connected()
	_expect(session.due(0.0, 7777, 201) == _session(Commands.TYPE_HELLO, 7777, TOKEN), "a new connection does not go on with its session's token")
	session.receive(PackedByteArray([1, 0, 0, 0, 0]), 7777)
	_expect(session.token == 0, "a token that names no session is kept")

	var redirect := session.receive(_redirect(), 7777)
	_expect(redirect.get("zone", 0) == 7777 and redirect.get("owner", 0) == 0x1122334455667788
			and redirect.get("port", 0) == 7583, "the redirect was read as %s" % redirect)
	for offset in [0, 51, 52, 54, 97]:
		var changed := _redirect()
		changed[offset] += 1
		_expect(session.receive(changed, 7777).is_empty(), "control: a redirect with byte %d changed was taken" % offset)

	_scene = (load(SCENE_PATH) as PackedScene).instantiate()
	_scene.autostart = false
	root.add_child(_scene)


func _process(_delta: float) -> bool:
	# The connection to the holder comes after a wait in seconds, not frames.
	if _frame == 8 and _scene.transport.status != FakeTransport.Status.UP and Time.get_ticks_usec() - _connected_usec < 3_000_000:
		return false
	_frame += 1
	if _frame == 8:
		_connected_usec = Time.get_ticks_usec()
	if _frame == 2:
		_scene.start_with_transport(FakeTransport.new(), "https://127.0.0.1:9000/zone", PackedStringArray())
		_scene.configuration.zone = 7777
		_scene.player = 201
	elif _frame == 6:
		var sent: Array[PackedByteArray] = _scene.transport.sent_datagrams
		_expect(sent.size() > 0 and sent[0] == _session(Commands.TYPE_HELLO, 7777, 0), "the scene did not say HELLO first")
		_scene.transport.pending_datagrams.append(_redirect())
	elif _frame == 8:
		_expect(_scene.configuration.url == "https://127.0.0.1:7583/zone", "the scene did not go to the holder: %s" % _scene.configuration.url)
		_expect(_scene.configuration.discovery_url == "http://127.0.0.1:7584/cert-hash", "nor to its discovery")
	elif _frame == 90: # past the time to connect again
		_expect(_scene.transport.status == FakeTransport.Status.UP, "the scene did not connect to the holder")
		# Not this one's: another zone's, another player's, and one that names a session.
		for bye: Array in [[7778, 201, 0], [7777, 202, 0], [7777, 201, TOKEN]]:
			_scene.transport.pending_datagrams.append(Commands.encode(Commands.TYPE_BYE, { zone = bye[0], player = bye[1], token = bye[2] }))
	elif _frame == 92:
		_expect(_scene.transport.status == FakeTransport.Status.UP, "control: a BYE that is not for this player was taken")
		_scene.transport.pending_datagrams.append(_session(Commands.TYPE_BYE, 7777, 0))
	elif _frame == 94:
		_expect(_scene.transport.status == FakeTransport.Status.DOWN, "a player taken elsewhere is still connected")
		var source: Node3D = PoseSource.new()
		source.setup("generator:slow_head_turn")
		_scene.wear_avatar = false
		_scene.set_person(source)
		_since_usec = Time.get_ticks_usec()
	elif _frame > 94 and _since_usec > 0 and Time.get_ticks_usec() - _since_usec > 2_000_000:
		_since_usec = 0
		_expect(_scene.transport.status == FakeTransport.Status.DOWN, "a player taken elsewhere came back by themselves")
		# What a person in a headset can read: in front of them, turned to them.
		var notice: Label3D = _scene.get_node("Notice")
		var eyes: Transform3D = _scene._view_camera().global_transform
		_expect(notice.visible and notice.text.contains("in use elsewhere"), "nothing in the world says why it closed, but '%s'" % notice.text)
		_expect((-eyes.basis.z).angle_to(notice.global_position - eyes.origin) < deg_to_rad(40.0) and notice.global_position.distance_to(eyes.origin) < 3.0
				and notice.global_basis.z.dot(eyes.origin - notice.global_position) > 0.0, "the notice is not in front of the person")
		_scene._on_person_action(&"grab", true)
		_expect(_scene.transport.status == FakeTransport.Status.UP, "the person cannot take their player back")
		if _problems.is_empty():
			print("SESSION_HELLO_PASS")
		else:
			print("SESSION_HELLO_FAIL ", "; ".join(_problems))
		quit(0 if _problems.is_empty() else 1)
	return false

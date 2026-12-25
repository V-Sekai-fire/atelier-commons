# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Two whole clients in one process, with a scripted relay between them and no server. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/people_session_test.gd
## Each client is the scene as it runs (cube_sandbox.tscn) with a transport that is not one. It requires:
##   people: with an authority that knows players, each client sends MOVE once a tick and no part before it is sent
##     its own avatar; it then pushes no cube, and lets go of a body cube it held; each draws the other, and draws
##     nobody twice; and a client that walks is where the authority has it once it stops;
##   cubes: with an authority that knows none (as netphysd does not), a client sends MOVE and no part, grabs its three
##     cubes as before, and draws the other's held cubes and no body;
##   lost: when a session is opened again to an authority that knows no players, the person is cubes again;
##   labels: the holders' labels are over the cubes in the person's own view;
##   nothing a client sends in any of these is an avatar, which would be a position.
## Controls: a relay that withholds a peer leaves the other client with nobody, and that must be reported.

const SCENE := "res://cube_sandbox/cube_sandbox.tscn"
const EntityPacket := preload("res://cube_sandbox/entity_packet.gd")
const Packets := preload("res://cube_sandbox/player_packets.gd")
const CubeHold := preload("res://cube_sandbox/cube_hold.gd")
const Walking := preload("walking_pose_source.gd")
const FakeTransport := preload("fake_transport.gd")
const ScriptedRelay := preload("scripted_relay.gd")
const PLAYERS: Array[int] = [201, 202]
const BODIES := { 201: "1,2,3", 202: "4,5,6" }
const TICK_USEC := 31250
const SETTLE_SECONDS := 1.5
const WALK_SECONDS := 1.0
const APART_METRES := 0.01

var _problems := PackedStringArray()
var _checks := 0
var _relay: RefCounted
var _clients := {} # player -> {scene, transport, counts}
var _holders := {} # gid -> [player, its last pushed packet]
var _found_busy := {} # gid -> true
var _next_usec := 0
var _part_before_avatar := false
var _avatars_sent_by_clients := 0


func _require(p_holds: bool, p_what: String) -> void:
	_checks += 1
	if not p_holds:
		_problems.append(p_what)


## A script error stops a check where it is: the run then ends here, and fails.
func _process(_delta: float) -> bool:
	if Time.get_ticks_msec() > 120000:
		print("PEOPLE_SESSION_FAIL no verdict in 120 s")
		quit(1)
	return false


func _initialize() -> void:
	await process_frame
	_nobody_tracked()
	await _people()
	await _cubes()
	print("PEOPLE_SESSION %d checks, %d problems" % [_checks, _problems.size()])
	print("PEOPLE_SESSION_PASS" if _problems.is_empty() else "PEOPLE_SESSION_FAIL %s" % "; ".join(_problems))
	quit(0 if _problems.is_empty() else 1)


func _open(p_knows_players: bool) -> void:
	_relay = ScriptedRelay.new()
	_relay.knows_players = p_knows_players
	_holders.clear()
	_next_usec = Time.get_ticks_usec()
	for index in PLAYERS.size():
		var player := PLAYERS[index]
		_relay.starts[player] = [2_000_000 * index, 0, 1_600_000]
		var scene: Node3D = (load(SCENE) as PackedScene).instantiate()
		scene.autostart = false
		scene.wear_avatar = false
		scene.player = player
		root.add_child(scene)
		var transport := FakeTransport.new()
		_clients[player] = { scene = scene, transport = transport, counts = _no_counts() }
		await scene.start_with_transport(transport, "https://relay.invalid/zone", PackedStringArray())
		scene.configuration.body = BODIES[player]
		var source := Walking.new()
		source.setup("generator:slow_head_turn")
		scene.set_person(source)


func _no_counts() -> Dictionary:
	return { moves = 0, parts = 0, pushes = 0, grabs = 0, releases = 0 }


func _close() -> void:
	for player in PLAYERS:
		_clients[player].scene.queue_free()
	_clients.clear()
	await process_frame


## Runs both clients and the relay for a time.
func _run(p_seconds: float) -> void:
	var until := Time.get_ticks_usec() + int(p_seconds * 1e6)
	while Time.get_ticks_usec() < until:
		await process_frame
		for player in PLAYERS:
			for bytes: PackedByteArray in _clients[player].transport.sent_datagrams:
				_take(player, bytes)
			_clients[player].transport.sent_datagrams.clear()
		while _next_usec <= Time.get_ticks_usec():
			_next_usec += TICK_USEC
			var sent: Dictionary = _relay.step(PLAYERS)
			for player in PLAYERS:
				_clients[player].transport.pending_datagrams.append_array(sent[player])
				for gid: int in _holders:
					_clients[player].transport.pending_datagrams.append(_holders[gid][1])


## What an authority does with a datagram: cubes here, people in the relay.
func _take(p_player: int, p_bytes: PackedByteArray) -> void:
	var counts: Dictionary = _clients[p_player].counts
	if p_bytes.size() == CubeHold.REQUEST_SIZE:
		var gid := (p_bytes[5] << 24) | (p_bytes[6] << 16) | (p_bytes[7] << 8) | p_bytes[8]
		counts.grabs += int(p_bytes[0] == CubeHold.OP_GRAB)
		counts.releases += int(p_bytes[0] == CubeHold.OP_RELEASE)
		# Each request is first said to be pending, and the first release of each cube finds the authority busy.
		var outcome := CubeHold.OUTCOME_COMMITTED
		if p_bytes[0] == CubeHold.OP_RELEASE and not _found_busy.has(gid):
			_found_busy[gid] = true
			outcome = CubeHold.OUTCOME_BUSY
		elif p_bytes[0] == CubeHold.OP_RELEASE:
			_holders.erase(gid)
		_clients[p_player].transport.pending_datagrams.append(PackedByteArray([CubeHold.OUTCOME_PENDING, p_bytes[5], p_bytes[6], p_bytes[7], p_bytes[8]]))
		var reply := PackedByteArray([outcome, p_bytes[5], p_bytes[6], p_bytes[7], p_bytes[8]])
		_clients[p_player].transport.pending_datagrams.append(reply)
		return
	match EntityPacket.class_of(p_bytes.decode_u32(EntityPacket.OFFSET_CLASS_OWNER)):
		EntityPacket.CLASS_PROP:
			counts.pushes += 1
			var relayed := p_bytes.duplicate()
			relayed.encode_u64(EntityPacket.OFFSET_HLC, _relay.tick)
			relayed.encode_u64(EntityPacket.PROP_OFFSET_TICK, 0)
			_holders[p_bytes.decode_u32(EntityPacket.OFFSET_GID)] = [p_player, relayed]
		EntityPacket.CLASS_COMMAND:
			counts.moves += 1
		EntityPacket.CLASS_TRACKED_PART:
			counts.parts += 1
			_part_before_avatar = _part_before_avatar or not _relay.people.has(p_player) or not _relay.knows_players
		EntityPacket.CLASS_AVATAR:
			_avatars_sent_by_clients += 1
	_relay.take(p_player, p_bytes)


## A client at a flat screen stands somewhere too: MOVE with no direction and no parts, once a tick.
func _nobody_tracked() -> void:
	var standing: RefCounted = load("res://cube_sandbox/player_on_tick.gd").new()
	for step in 5:
		var datagrams: Array = standing.due(1_000_000 + step * TICK_USEC, 7777, 203, null, Vector3.ZERO)
		var move: Dictionary = {} if datagrams.size() != 1 else load("res://cube_sandbox/player_packets.gd").decode_move(datagrams[0])
		_require(not move.is_empty() and move.direction == Vector2i.ZERO and move.parts == 0 and move.tick == step + 1,
				"nobody tracked: tick %d sent %d datagrams, %s" % [step + 1, datagrams.size(), move])
		standing.confirm({ tick = step + 1, input_tick = step + 1, position_micrometres = [0, 0, 1_600_000] as Array[int] }, 1_000_000)


func _people() -> void:
	await _open(true)
	await _run(SETTLE_SECONDS)
	for player in PLAYERS:
		_clients[player].counts = _no_counts()
	await _run(1.0)
	for index in PLAYERS.size():
		var player := PLAYERS[index]
		var other := PLAYERS[1 - index]
		var scene: Node3D = _clients[player].scene
		var counts: Dictionary = _clients[player].counts
		_require(scene.on_tick.up, "people: %d is not on the tick" % player)
		_require(counts.moves >= 28 and counts.moves <= 36, "people: %d sent %d MOVE in a second" % [player, counts.moves])
		_require(counts.parts == 3 * counts.moves, "people: %d sent %d parts with %d MOVE" % [player, counts.parts, counts.moves])
		_require(counts.pushes == 0 and counts.grabs == 0, "people: %d still pushes cubes" % player)
		_require(scene.peers.bodies.keys() == [other], "people: %d draws %s and not %d alone" % [player, scene.peers.bodies.keys(), other])
		if scene.peers.bodies.has(other):
			var drawn: Vector3 = scene.peers.bodies[other].parts[0].pose.origin
			var there: Vector3 = _clients[other].scene.person.parts[0].pose.origin
			_require(drawn.distance_to(there) <= APART_METRES, "people: %d draws %d %.0f mm off" % [player, other, drawn.distance_to(there) * 1000.0])
	_require(_holders.is_empty(), "people: the cubes %s are still held" % [_holders.keys()])
	_require(not _part_before_avatar, "people: a part was sent before the authority had said it knows the player")
	# One walks, and stops: where they see themselves is where the authority has them.
	var walker: Node3D = _clients[201].scene
	var from: Vector3 = walker.person.global_position
	walker.person.walk_wanted = Vector2(0.0, -0.5)
	await _run(WALK_SECONDS)
	var walking := walker.person.global_position as Vector3
	walker.person.walk_wanted = Vector2.ZERO
	await _run(1.0)
	var at: Vector3 = walker.person.global_position
	var authority := EntityPacket.position_metres(_relay.people[201].root)
	_require(from.distance_to(walking) > 1.0, "people: the walker went %.2f m" % from.distance_to(walking))
	_require(at.distance_to(authority) <= 0.001, "people: the walker is %.1f mm from where the authority has them" % (at.distance_to(authority) * 1000.0))
	# The control: a withheld peer, whom the check above would report.
	_relay.withheld = 202
	await _run(1.5)
	_require(walker.peers.bodies.is_empty(), "control: a withheld peer is still drawn")
	_relay.withheld = 0
	await _run(0.5)
	_require(walker.peers.bodies.has(202), "people: a peer who came back is not drawn")
	# The authority no longer knows players.
	_relay.knows_players = false
	await _run(0.3) # what is on its way of the old session comes to no new one
	for player in PLAYERS:
		_clients[player].counts = _no_counts()
		# What the scene does when a session is up.
		_clients[player].scene.on_tick.reset()
		_clients[player].scene.feed.forget_ticks()
	await _run(2.0)
	_require(not walker.on_tick.up and _clients[201].counts.pushes > 0, "lost: the person is not cubes again")
	_require(_relay.dropped.is_empty(), "people: the relay dropped %s" % [_relay.dropped])
	await _close()


## The holders' labels are over the cubes as the person sees them. The control: by the overview camera they are not.
func _labels(p_scene: Node3D) -> void:
	var eyes: Camera3D = p_scene.person.eye_camera()
	var overview: Camera3D = p_scene.get_node("Camera")
	var tags: Dictionary = p_scene._hud._tag_nodes
	var off := 0.0
	var off_by_overview := 0.0
	for key: String in tags:
		var top: Vector3 = (p_scene.cube_nodes()[key] as Node3D).global_position + Vector3.UP * p_scene.CUBE_SIZE_METRES
		var label: Control = tags[key]
		var at := label.position + Vector2(label.size.x / 2.0, label.size.y)
		off = maxf(off, at.distance_to(eyes.unproject_position(top)))
		off_by_overview = maxf(off_by_overview, at.distance_to(overview.unproject_position(top)))
	_require(not tags.is_empty(), "labels: none is in the person's view")
	_require(off <= 2.0, "labels: one is %.0f pixels from its cube" % off)
	_require(off_by_overview > 20.0, "control: the overview camera's labels are not told apart, %.0f pixels" % off_by_overview)


func _cubes() -> void:
	await _open(false)
	await _run(SETTLE_SECONDS)
	for index in PLAYERS.size():
		var player := PLAYERS[index]
		var scene: Node3D = _clients[player].scene
		var counts: Dictionary = _clients[player].counts
		_require(counts.grabs >= 3 and counts.pushes > 60, "cubes: %d sent %d grabs and %d pushes" % [player, counts.grabs, counts.pushes])
		_require(counts.moves > 30 and counts.parts == 0, "cubes: %d sent %d MOVE and %d parts" % [player, counts.moves, counts.parts])
		_require(not scene.on_tick.up and scene.peers.bodies.is_empty(), "cubes: %d draws a body no authority sent" % player)
		_require(scene.cube_nodes().size() == 6, "cubes: %d draws %d cubes of 6" % [player, scene.cube_nodes().size()])
	_labels(_clients[PLAYERS[1]].scene)
	_require(_avatars_sent_by_clients == 0, "a client sent an avatar, which is a position")
	await _close()

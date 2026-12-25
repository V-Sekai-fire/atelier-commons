# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## People who walk by a script on a running authority, each a session of its own through the client's own transport,
## MOVE and receiving code, and a tape of every packet each of them is sent (presence_tape.gd has the format). It
## judges nothing. In client/:
##   godot --headless --path . --script res://tests/presence_film/tape_walkers.gd -- --gw=URL (--disc=URL or --cert=HASH) --zone=N
##     --walks=FILE --out=PREFIX --watch=201,202 [--first=COUNT: only the first COUNT players of the walks]
## A line of the walks is "player command arguments"; each player does its lines in order.
##   enter              the first MOVE                | wait S            stand still
##   go X Z [M/S]       walk there and stop           | pass X Z          walk through at full speed
##   meet NAME COUNT    until COUNT players, or all there are, are there | case NAME / end NAME  a mark in the events
## The sessions in --watch also draw whom they see, and the tape says whom, frame by frame.
## Before the end each session's event "datagrams TAKEN SIZE=COUNT ..." tells the sizes that are not an entity packet's:
## the tape does not hold those.

const Config := preload("res://cube_sandbox/cube_sandbox_config.gd")
const Discovery := preload("res://cube_sandbox/cube_sandbox_discovery.gd")
const Transport := preload("res://cube_sandbox/cube_sandbox_transport.gd")
const PlayerOnTick := preload("res://cube_sandbox/player_on_tick.gd")
const Packets := preload("res://cube_sandbox/player_packets.gd")
const EntityPacket := preload("res://cube_sandbox/entity_packet.gd")
const FilmWalker := preload("film_walker.gd")
const ReplayedClient := preload("replayed_client.gd")
const FULL_METRES_A_SECOND := 4.0
const SLOWS_WITHIN_METRES := 1.0
const STOPPED_WITHIN_METRES := 0.01
const PASSED_WITHIN_METRES := 0.4
const STALL_USEC := 31250
const GIVE_UP_SECONDS := 600.0


class Walker extends RefCounted:
	var player := 0
	var session := 0
	var lines: Array[PackedStringArray] = []
	var line := 0
	var line_began := -1
	var transport := Transport.new()
	var on_tick := PlayerOnTick.new()
	var person: Node3D
	var client: RefCounted # replayed_client.gd, when watched
	var own := {}
	var was_up := false
	var datagrams := 0
	var other_sizes := {}
	var entered := false


var _walkers: Array[Walker] = []
var _meetings := {}
var _discovery := Discovery.new()
var _connected := false
var _configuration := {}
var _packets: FileAccess
var _events: FileAccess
var _moves: FileAccess
var _live: FileAccess
var _began := 0
var _last := 0
var _header := PackedByteArray()


func _initialize() -> void:
	_configuration = Config.from_page()
	var options := {}
	for argument in OS.get_cmdline_user_args():
		options[argument.get_slice("=", 0)] = argument.substr(argument.find("=") + 1)
	var prefix: String = options["--out"]
	_packets = FileAccess.open(prefix + ".packets", FileAccess.WRITE)
	_events = FileAccess.open(prefix + ".events", FileAccess.WRITE)
	_moves = FileAccess.open(prefix + ".moves", FileAccess.WRITE)
	_live = FileAccess.open(prefix + ".live", FileAccess.WRITE)
	_header.resize(12)
	var watched := String(options.get("--watch", "")).split(",", false)
	var by_player := {}
	var first := int(options.get("--first", "0"))
	for text in FileAccess.get_file_as_string(options["--walks"]).split("\n", false):
		var words := text.strip_edges().split(" ", false)
		if words.is_empty() or words[0].begins_with("#"):
			continue
		var player := int(words[0])
		if not by_player.has(player):
			if first > 0 and _walkers.size() >= first:
				continue
			var walker := Walker.new()
			walker.player = player
			walker.session = _walkers.size() + 1
			walker.person = FilmWalker.new().setup("generator:still")
			root.add_child(walker.person)
			walker.person.begin()
			if watched.has(words[0]):
				walker.client = ReplayedClient.new(player)
				root.add_child(walker.client.peers)
			by_player[player] = walker
			_walkers.append(walker)
		by_player[player].lines.append(words.slice(1))
	Engine.max_fps = 240
	_began = Time.get_ticks_usec()
	_last = _began
	if _configuration.certificate_hash.is_empty():
		_discovery.start(_configuration.discovery_url)
	else:
		_connect(PackedStringArray([_configuration.certificate_hash]))


## A delta goes on the tape to the last bit, or the replay would drift from the run.
static func _bits(p_number: float) -> int:
	var bytes := PackedByteArray()
	bytes.resize(8)
	bytes.encode_double(0, p_number)
	return bytes.decode_s64(0)


func _event(p_walker: Walker, p_what: String) -> void:
	_events.store_line("%d %d %d %s" % [Time.get_ticks_usec(), p_walker.session if p_walker != null else 0,
			p_walker.player if p_walker != null else 0, p_what])
	_events.flush()


func _connect(p_hashes: PackedStringArray) -> void:
	for walker in _walkers:
		_event(walker, "connect")
		walker.transport.connect_to_url(_configuration.url, p_hashes)
	_connected = true


func _process(p_delta: float) -> bool:
	var now := Time.get_ticks_usec()
	if not _connected:
		if _discovery.poll():
			if _discovery.response_code != 200:
				return _end("failed: nobody answers for the certificate", 1)
			var hashes := Config.certificate_hashes_from_discovery(_discovery.body.get_string_from_utf8())
			_discovery.close()
			_connect(hashes)
		return _end("failed: no certificate", 1) if now - _began > 10000000 else false
	if now - _last > STALL_USEC:
		_event(null, "stall %d" % (now - _last))
	_last = now
	var going := false
	for walker in _walkers:
		if walker.client != null:
			walker.client.begin_frame(p_delta)
		walker.transport.poll()
		var status: int = walker.transport.get_status()
		if status == Transport.Status.UP and not walker.was_up:
			walker.was_up = true
			_event(walker, "up")
		elif status == Transport.Status.DOWN:
			return _end("failed: the session of %d is down" % walker.player, 1)
		_take(walker)
		if walker.client != null:
			var drawn_at := Time.get_ticks_usec()
			walker.client.draw(drawn_at, p_delta)
			_live.store_line("%d %s %d %s %d" % [drawn_at, str(_bits(p_delta)), walker.session, walker.client.who(), walker.client.places()])
		if walker.was_up:
			_act(walker, now)
			_say(walker, p_delta)
		going = going or walker.line < walker.lines.size()
	if now - _began > GIVE_UP_SECONDS * 1e6:
		return _end("failed: the walks did not end", 1)
	return false if going else _end("finished", 0)


func _take(p_walker: Walker) -> void:
	var taken: Array[PackedByteArray] = p_walker.transport.take_datagrams()
	if taken.is_empty():
		return
	var at := Time.get_ticks_usec()
	_header.encode_u64(0, at)
	_header.encode_u32(8, p_walker.session)
	for bytes in taken:
		p_walker.datagrams += 1
		if bytes.size() != EntityPacket.SIZE:
			p_walker.other_sizes[bytes.size()] = int(p_walker.other_sizes.get(bytes.size(), 0)) + 1
			continue
		_packets.store_buffer(_header)
		_packets.store_buffer(bytes)
		if p_walker.client != null:
			p_walker.client.receive(bytes, at)
		if bytes[EntityPacket.OFFSET_CLASS_OWNER + 3] == EntityPacket.CLASS_AVATAR and bytes.decode_u32(0) == p_walker.player:
			var own := Packets.decode_avatar(bytes)
			if not own.is_empty() and (p_walker.own.is_empty() or own.tick > p_walker.own.tick):
				p_walker.own = own


func _say(p_walker: Walker, p_delta: float) -> void:
	p_walker.on_tick.confirm(p_walker.own, Time.get_ticks_usec())
	if not p_walker.entered:
		return
	p_walker.person.walked_by_authority = p_walker.on_tick.up
	if p_walker.on_tick.up:
		p_walker.person.global_position = p_walker.on_tick.shown_root(Time.get_ticks_usec())
	p_walker.person.sample(p_delta, p_walker.on_tick.tick)
	var walk: Vector2 = p_walker.person.walk_wanted
	for datagram: PackedByteArray in p_walker.on_tick.due(Time.get_ticks_usec(), int(_configuration.zone), p_walker.player,
			p_walker.person, p_walker.person.global_position):
		p_walker.transport.send_datagram(datagram)
		var move := Packets.decode_move(datagram)
		if not move.is_empty():
			_moves.store_line("%d %d %d %d %d %d" % [Time.get_ticks_usec(), p_walker.session, p_walker.player, move.tick, move.direction.x, move.direction.y])


## Does as many of the walker's lines as are done now.
func _act(p_walker: Walker, p_now: int) -> void:
	while p_walker.line < p_walker.lines.size():
		if p_walker.line_began < 0:
			p_walker.line_began = p_now
			# The judge counts a person from their "line enter".
			_event(p_walker, "line " + " ".join(p_walker.lines[p_walker.line]))
		p_walker.person.walk_wanted = Vector2.ZERO
		if not _line_done(p_walker, p_walker.lines[p_walker.line], (p_now - p_walker.line_began) / 1e6):
			return
		p_walker.line += 1
		p_walker.line_began = -1


func _line_done(p_walker: Walker, p_line: PackedStringArray, p_seconds: float) -> bool:
	match p_line[0]:
		"enter":
			p_walker.entered = true
			return true
		"wait":
			return p_seconds >= float(p_line[1])
		"meet":
			if not _meetings.has(p_line[1]):
				_meetings[p_line[1]] = {}
			_meetings[p_line[1]][p_walker.player] = true
			return _meetings[p_line[1]].size() >= mini(int(p_line[2]), _walkers.size())
		"case", "end":
			_event(p_walker, " ".join(p_line))
			return true
		"go", "pass":
			if p_walker.own.is_empty():
				return false
			var way := Vector2(float(p_line[1]) - p_walker.own.position_micrometres[0] / 1e6, float(p_line[2]) - p_walker.own.position_micrometres[2] / 1e6)
			var stops := p_line[0] == "go"
			if way.length() <= (STOPPED_WITHIN_METRES if stops else PASSED_WITHIN_METRES):
				return true
			var pace := float(p_line[3]) / FULL_METRES_A_SECOND if p_line.size() > 3 else 1.0
			p_walker.person.walk_wanted = way.normalized() * (minf(pace, way.length() / SLOWS_WITHIN_METRES) if stops else pace)
			return false
	push_error("no such line: %s" % " ".join(p_line))
	quit(1)
	return true


func _end(p_what: String, p_status: int) -> bool:
	for walker in _walkers:
		var words := "datagrams %d" % walker.datagrams
		for size: int in walker.other_sizes:
			words += " %d=%d" % [size, walker.other_sizes[size]]
		_event(walker, words)
	_event(null, p_what)
	for file: FileAccess in [_packets, _events, _moves, _live]:
		file.close()
	for walker in _walkers:
		walker.transport.close()
	print("TAPE ", p_what)
	quit(p_status)
	return true

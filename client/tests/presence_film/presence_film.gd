# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Draws tapes of a live run as a film, at the tape's own clock, for Movie Maker. Whom each client sees goes through
## the client's receiving and avatar code (replayed_client.gd); how far each is drawn from the server's place is told
## from the tape, and read again from pictures of the floor by read_floor.py (floor.tsv). Nothing is shown
## that is in none of them. make_film.ps1 runs it. In client/:
##   godot --path . --write-movie DIR/f.png --fixed-fps 60 --script res://tests/presence_film/presence_film.gd
##     -- --film=film.json [--run=DIR, which is {run} in the film; {server} is what its server.txt says] [--feet=DIR] [--client=old] [--only=CASE] [--still=DIR]
## --feet saves the pictures of the floor under the walkers, one for each tick, for read_floor.py.

const PresenceTape := preload("presence_tape.gd")
const ReplayedClient := preload("replayed_client.gd")
const PuzzleFloor := preload("puzzle_floor.gd")
const FilmPicture := preload("film_picture.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const RECOLOURED: Array[String] = ["Mt.Hair", "Dress"]
const OTHER_COLOUR := Color("f0b98a")
const PlayerFeed := preload("res://cube_sandbox/player_feed.gd")

const EntityPacket := preload("res://cube_sandbox/entity_packet.gd")
const STANDING: Array[Vector3] = [Vector3(0.0, 1.5, 0.0), Vector3(-0.22, 0.82, -0.04), Vector3(0.22, 0.82, -0.04)]
const FRAMES_A_SECOND := 60
const EYES_METRES := 1.6
const BLANK_FRAMES := 3
const BLANK_MOST := 600
const FOOT_SQUARES := 11
## The boards of read_floor.py: the size of a square and the master corner at the origin of the world.
const BOARDS := { "short": [0.25, Vector2(250, 250)], "long": [0.5, Vector2(70, 250)] }
## [to how many metres, how far a client may have somebody from the server's place, at the tick that it shows]. People are
## sent as what they mean to do, and the client steps them as the server does, so that near ones are nearly exact.
const RINGS: Array = [[52.0, 0.05], [208.0, 0.25], [INF, 0.5]]
## A client may show somebody as they were this many ticks ago, a quarter of a second. Three are normal.
const AGE_MOST_TICKS := 8.0
const PICTURES_EVERY := 3 # frames, of the floor
const MARK_LAYER := 1 << 19
const MARK_SQUARES := 0.36
const LETTERS := "ABCDEFGHIJKLMNOPQRSTUVWXYZ23456789"
const COLOURS: Array[Color] = [Color("1d4ed8"), Color("b45309"), Color("7c3aed"), Color("0f766e")]
const CROWD_COLOUR := Color("475569")
const SKY := Color("c9d6e4")
const ZOOM_METRES := 4.4


class World extends RefCounted:
	var view := SubViewport.new()
	var camera := Camera3D.new()
	var client: RefCounted
	var session := 0
	var next_packet := 0
	var next_frame := 0
	var heard := -1 # the newest tick of the people that came to this client
	## player -> [[microseconds, whether tracked parts came with it]]
	var offs := {} # player -> of the last seconds { usec, metres off or -1 when not drawn, limit, ring, server, drawn, late, wrong }
	var arrivals := {}
	var parts_at := {} # player -> the tick of the newest part


var _film := {}
var _tapes := {}
var _seconds_read := {} # "case:picture" -> [metres off, metres from the viewer], read from the floor
var _segments: Array = []
var _segment := -1
var _frame := 0 # of the segment
var _speed := 1 # how many times as fast as it was
var _picture := FilmPicture.new()
var _worlds: Array[World] = []
var _zoom := SubViewport.new()
var _zoom_camera := Camera3D.new()
var _map := SubViewport.new()
var _map_camera := Camera3D.new()
var _feet: Array[SubViewport] = []
var _feet_cameras: Array[Camera3D] = []
var _floor_material := PuzzleFloor.pattern_material()
var _clock := 0 # the tape's, in microseconds
var _ends := 0
var _feet_directory := ""
var _still_directory := ""
var _feet_pending: Array = []
var _drawn_differences := 0
var _frames_compared := 0
var _shown: FileAccess
var _holding := {}
var _facing := {}
var _mark_planted := 0.0 # metres that the discs are put wrongly: the control of the reading
var _ticks_planted := 0.0 # that the walker's body is older than the tick it is said to be of: the control of the distances
var _age_planted := 0.0 # ticks that the walker is shown late, as the client itself says: the control of the age
var _cut_planted := false # nothing comes to the viewer for a second in which nobody moves: the control of the silence
var _cut_from := -1
var _planted_seen := { due = 0, flagged = 0 }
var _blank := 0 # pictures of the floor in which nothing was drawn
var _finished := false
var _truth: FileAccess # what the server says of the pictures of the floor
var _posts := {} # number -> where it stands
var _totals := {}
var _verdicts := {}
var _ticks_from := {}


func _initialize() -> void:
	var only := ""
	var generation := "new"
	var run := ""
	var film_text := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--film="):
			film_text = FileAccess.get_file_as_string(argument.trim_prefix("--film="))
		elif argument.begins_with("--run="):
			run = argument.trim_prefix("--run=")
		elif argument.begins_with("--feet="):
			_feet_directory = argument.trim_prefix("--feet=")
			_truth = FileAccess.open(_feet_directory.path_join("truth.tsv"), FileAccess.WRITE)
			_truth.store_line("picture\tboard\tviewer_x\tviewer_z\tserver_x\tserver_z\tclient_x\tclient_z")
		elif argument.begins_with("--mark-planted="):
			_mark_planted = float(argument.trim_prefix("--mark-planted="))
		elif argument.begins_with("--ticks-planted="):
			_ticks_planted = float(argument.trim_prefix("--ticks-planted="))
		elif argument.begins_with("--age-planted="):
			_age_planted = float(argument.trim_prefix("--age-planted="))
		elif argument == "--cut-planted":
			_cut_planted = true
		elif argument.begins_with("--still="):
			_still_directory = argument.trim_prefix("--still=")
		elif argument.begins_with("--client="):
			generation = argument.trim_prefix("--client=")
		elif argument.begins_with("--only="):
			only = argument.trim_prefix("--only=")
	_film = JSON.parse_string(film_text.replace("{run}", run).replace("{real}", FileAccess.get_file_as_string(run.path_join("real_clients.txt")).strip_edges()).replace("{pair}", FileAccess.get_file_as_string(run.path_join("pair.txt")).strip_edges() if FileAccess.file_exists(run.path_join("pair.txt")) else "not counted").replace("{server}", FileAccess.get_file_as_string(run.path_join("server.txt")).strip_edges()))
	if int(_ticks_planted > 0.0) + int(_age_planted > 0.0) + int(_cut_planted) > 1:
		push_error("plant one fault at a time")
		quit(1)
	if _ticks_planted > 0.0 or _age_planted > 0.0 or _cut_planted:
		_film.stamp = "PLANTED FAULT, NOT A RESULT"
	if FileAccess.file_exists(run.path_join("TRIAL")) and String(_film.stamp).is_empty():
		_film.stamp = "TRIAL, NOT A RESULT"
	root.size = Vector2i(1920, 1080)
	if _feet_directory.is_empty() and FileAccess.file_exists(run.path_join("floor_%s.tsv" % generation)):
		for line in FileAccess.get_file_as_string(run.path_join("floor_%s.tsv" % generation)).split("\n", false).slice(1):
			var fields := line.split("\t")
			_seconds_read[fields[0]] = [float(fields[1]), float(fields[2])]
	RenderingServer.set_default_clear_color(FilmPicture.PAPER)
	_segments = _film.segments.filter(func(p_segment: Dictionary) -> bool: return p_segment.get("client", "new") == generation and (only.is_empty() or p_segment.get("case", "") == only))
	_shown = FileAccess.open(run.path_join("shown_%s%s.tsv" % [generation, "_planted" if _ticks_planted > 0.0 or _age_planted > 0.0 or _cut_planted else ""]), FileAccess.WRITE)
	if FileAccess.file_exists(run.path_join("verdicts.tsv")):
		for line in FileAccess.get_file_as_string(run.path_join("verdicts.tsv")).split("\n", false):
			_verdicts[line.get_slice("\t", 0)] = line.get_slice("\t", 1).strip_edges()
	for tape: String in _film.tapes:
		if _segments.any(func(p_segment: Dictionary) -> bool: return p_segment.get("tape", "") == tape):
			_load_tape(tape, _film.tapes[tape])
	root.add_child(_picture)
	_picture.size = Vector2(1920, 1080)
	_picture.z_index = 1


func _load_tape(p_name: String, p_tape: Dictionary) -> void:
	var tape := PresenceTape.new()
	if not tape.load_from(p_tape.prefix) or not tape.finished:
		push_error("the tape %s is not whole" % p_name)
		quit(1)
		return
	_tapes[p_name] = tape
	if tape.players.is_empty():
		push_error("nobody is on the tape %s" % p_name)


func _viewport(p_box: Rect2, p_view: SubViewport, p_camera: Camera3D) -> void:
	p_view.size = Vector2i(p_box.size)
	p_view.msaa_3d = Viewport.MSAA_4X
	p_view.anisotropic_filtering_level = Viewport.ANISOTROPY_16X
	p_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	p_view.add_child(p_camera)
	p_camera.current = true
	root.add_child(p_view)
	var shown := TextureRect.new()
	shown.texture = p_view.get_texture()
	shown.position = p_box.position
	shown.size = p_box.size
	shown.add_to_group(&"pictures")
	root.add_child(shown)


func _clear_segment() -> void:
	for node in get_nodes_in_group(&"pictures"):
		node.free()
	for world in _worlds:
		world.view.free()
	if not _worlds.is_empty():
		for view: SubViewport in [_zoom, _map] + _feet:
			view.free()
	_worlds.clear()
	_feet.clear()
	_feet_cameras.clear()


func _next_segment() -> void:
	_segment += 1
	_frame = 0
	if _segment >= _segments.size():
		return
	_clear_segment()
	var segment: Dictionary = _segments[_segment]
	if segment.has("card"):
		return
	var tape: RefCounted = _tapes[segment.tape]
	_clock = _beginning(tape, segment)
	if _cut_planted and _cut_from < 0:
		_cut_from = _all_stand(tape, segment)
	_ends = _clock + int(segment.seconds * 1e6) if segment.has("seconds") else tape.cases[segment.case][1]
	_worlds = [_new_world(tape, segment.viewer, segment, FilmPicture.MAIN), _new_world(tape, segment.second, segment, FilmPicture.OTHER)]
	_zoom = SubViewport.new()
	_zoom_camera = Camera3D.new()
	_zoom.world_3d = _worlds[0].view.find_world_3d()
	_viewport(FilmPicture.ZOOM, _zoom, _zoom_camera)
	_zoom_camera.cull_mask &= ~MARK_LAYER
	_map = SubViewport.new()
	_map_camera = Camera3D.new()
	_map.world_3d = _worlds[0].view.find_world_3d()
	_viewport(FilmPicture.MAP, _map, _map_camera)
	_look_down(_map_camera, segment.get("map_metres", 160.0) * FilmPicture.MAP.size.y / FilmPicture.MAP.size.x)
	_map_camera.position = Vector3(segment.get("map_middle", 0.0), 80.0, 0.0)
	if segment.get("feet", false):
		for index in 2:
			_feet.append(SubViewport.new())
			_feet_cameras.append(Camera3D.new())
			_feet[index].world_3d = _worlds[0].view.find_world_3d()
			_viewport(FilmPicture.FEET[index], _feet[index], _feet_cameras[index])
			_look_down(_feet_cameras[index], FOOT_SQUARES * _board(segment)[0])


## Where a case begins: at its mark in the events, or some seconds from the moment a walker began a line of its script.
func _beginning(p_tape: RefCounted, p_segment: Dictionary) -> int:
	if not p_segment.has("from_line"):
		return p_tape.cases[p_segment.case][0]
	var times: Array = p_tape.lines.get(p_segment.from_line, [])
	if times.is_empty():
		push_error("nobody began the line: %s" % p_segment.from_line)
		quit(1)
		return 0
	return times[0] + int(p_segment.get("from_seconds", 0.0) * 1e6)


static func _board(p_segment: Dictionary) -> Array:
	return BOARDS[p_segment.get("board", "short")]


func _look_down(p_camera: Camera3D, p_metres: float) -> void:
	p_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	p_camera.size = p_metres
	p_camera.rotation = Vector3(-PI / 2.0, 0.0, 0.0)
	p_camera.near = 0.1
	p_camera.far = 200.0
	p_camera.cull_mask = PuzzleFloor.FLOOR_LAYER | MARK_LAYER


func _new_world(p_tape: RefCounted, p_player: int, p_segment: Dictionary, p_box: Rect2) -> World:
	var world := World.new()
	world.view.own_world_3d = true
	_viewport(p_box, world.view, world.camera)
	world.camera.fov = 50.0
	world.camera.far = 400.0
	world.camera.cull_mask &= ~MARK_LAYER
	var air := WorldEnvironment.new()
	air.environment = Environment.new()
	air.environment.background_mode = Environment.BG_COLOR
	air.environment.background_color = SKY
	air.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.environment.ambient_light_color = Color.WHITE
	air.environment.ambient_light_energy = 0.55
	world.view.add_child(air)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, 35.0, 0.0)
	world.view.add_child(sun)
	var ground: Node3D = PuzzleFloor.new().setup(_floor_material, int(_film.get("floor_shift", 0)), _film.get("floor_mirrored", false),
			_board(p_segment)[0], _board(p_segment)[1])
	world.view.add_child(ground)
	_stand_posts(ground, p_segment)
	world.session = p_tape.session_of(p_player)
	# A client draws everybody else in one avatar. A is Mire, and B in A's eyes is Maro, or Mire in another colour as long
	# as the film names no file of Maro.
	var sees_b: bool = p_player == int(p_segment.viewer) and not p_segment.get("crowd", false)
	var maro: String = _film.get("maro", "")
	world.client = ReplayedClient.new(p_player, maro if sees_b and not maro.is_empty() else AvatarCache.default_avatar())
	world.view.add_child(world.client.peers)
	world.client.peers.prepare()
	if sees_b and maro.is_empty() and _recolour(world.client.peers) == 0:
		push_error("no hair or dress to colour")
		quit(1)
	return world


## Hair and dress alone: never the skin or the face. How many surfaces it coloured.
static func _recolour(p_avatars: Node) -> int:
	var coloured := 0
	for mesh: MeshInstance3D in p_avatars.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null:
			continue
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(surface)
			if material == null or not RECOLOURED.any(func(p_name: String) -> bool: return material.resource_name.contains(p_name)):
				continue
			var own: Material = material.duplicate()
			if own is ShaderMaterial:
				for parameter: String in ["_Color", "_ShadeColor"]:
					var before: Variant = own.get_shader_parameter(parameter)
					own.set_shader_parameter(parameter, (before if before is Color else Color.WHITE) * OTHER_COLOUR)
			elif own is BaseMaterial3D:
				own.albedo_color *= OTHER_COLOUR
			else:
				continue
			mesh.set_surface_override_material(surface, own)
			coloured += 1
	return coloured


## When the viewer and the walker of a case begin to stand still for over a second, or -1.
func _all_stand(p_tape: RefCounted, p_segment: Dictionary) -> int:
	var since := -1
	var places: Array = []
	for heard: Array in p_tape.first_heard:
		if heard[0] < _clock + 500000 or heard[0] > p_tape.cases[p_segment.case][1]:
			continue
		var now: Array = [p_segment.viewer, p_segment.walker].map(func(p_player: float) -> Variant: return p_tape.place_at(int(p_player), float(heard[1])))
		if now != places or now.has(null):
			since = heard[0]
			places = now
		elif heard[0] - since > 1300000:
			return since + 200000
	return -1


## At 50 and 52 m of the world's origin, where the viewer of these cases stands: a gate on +X, or all round.
func _stand_posts(p_ground: Node3D, p_segment: Dictionary) -> void:
	var number := 0
	_posts.clear()
	var which: String = p_segment.get("posts", "")
	if which == "gate":
		for post in PuzzleFloor.GATE.size():
			if PuzzleFloor.GATE[post][0] > p_segment.get("farthest_post", 52.0):
				continue
			_stand_post(p_ground, PuzzleFloor.gate_place(post, p_segment.get("gate_middle", 0.0)), post)
	elif which == "round":
		for turn in 7:
			for far in 2:
				var angle := TAU * (turn + 0.5) / 7.0 + (0.03 if far == 1 else -0.03)
				_stand_post(p_ground, Vector3(cos(angle), 0.0, sin(angle)) * (52.0 if far == 1 else 50.0), number)
				number += 1


func _stand_post(p_ground: Node3D, p_place: Vector3, p_number: int) -> void:
	p_ground.add_post(p_place, p_number)
	_posts[p_number] = p_place


## The tape's frames up to p_usec, as the live client went through them. True when there was one, and `shown` is it.
func _step(p_tape: RefCounted, r_world: World, p_usec: int, p_stands: bool) -> Array:
	var packets: Array = p_tape.packets[r_world.session]
	var frames: Array = p_tape.frames[r_world.session]
	var shown: Array = []
	while r_world.next_frame < frames.size() and frames[r_world.next_frame][0] <= p_usec:
		shown = frames[r_world.next_frame]
		r_world.client.begin_frame(shown[1])
		while r_world.next_packet < packets.size() and packets[r_world.next_packet][0] <= shown[0]:
			if _cut_from >= 0 and r_world == _worlds[0] and packets[r_world.next_packet][0] >= _cut_from and packets[r_world.next_packet][0] < _cut_from + 1000000:
				r_world.next_packet += 1
				continue
			var bytes: PackedByteArray = p_tape.bytes_at(packets[r_world.next_packet][1])
			if bytes[51] == 1:
				r_world.heard = maxi(r_world.heard, bytes.decode_u64(68))
			if p_stands and bytes[51] == 2:
				bytes = _standing(p_tape, bytes)
			_note_arrival(r_world, bytes, packets[r_world.next_packet][0])
			r_world.client.receive(bytes, packets[r_world.next_packet][0])
			r_world.next_packet += 1
		r_world.next_frame += 1
	return shown


func _note_arrival(r_world: World, p_bytes: PackedByteArray, p_usec: int) -> void:
	var player := p_bytes.decode_u32(0)
	if player == r_world.client.player or p_bytes[51] != 1 and p_bytes[51] != 2:
		return
	var tick := p_bytes.decode_u64(68)
	var arrivals: Array = r_world.arrivals.get_or_add(player, [])
	if p_bytes[51] == 1:
		arrivals.append([p_usec, false, tick])
	else:
		for index in range(arrivals.size() - 1, maxi(arrivals.size() - 4, -1), -1):
			if arrivals[index][2] == tick:
				arrivals[index][1] = true


## The updates of the last second of one person: how many, and how many came with tracked parts.
func _updates(p_player: int, p_usec: int) -> Vector2i:
	var count := Vector2i.ZERO
	var arrivals: Array = _worlds[0].arrivals.get(p_player, [])
	for index in range(arrivals.size() - 1, -1, -1):
		if arrivals[index][0] <= p_usec - 1000000:
			break
		count += Vector2i(1, int(arrivals[index][1]))
	return count


## How far the viewer's client has each person from where the server has them, at the tick that the client shows.
func _note_offs(p_segment: Dictionary, p_tape: RefCounted, p_usec: int) -> void:
	var client: RefCounted = _worlds[0].client
	var viewer: int = p_segment.viewer
	var newest: Array = p_tape.own_places[viewer].keys().filter(func(p_tick: int) -> bool: return p_tick <= _tick_at(p_tape, p_usec))
	if newest.is_empty():
		return
	var total: Dictionary = _totals.get_or_add(p_segment.case, { looks = 0, missing = 0, unmeasured = 0, old = 0, over = 0, worst = 0.0, red = {} })
	for player: int in p_tape.own_places:
		var body: Variant = client.peers.bodies.get(player)
		# People far away are not moved at every frame, so a body's own tick is what is on the screen. Older clients move
		# everybody at every frame and have only the feed's.
		var on_screen: Variant = body.get("shown_tick") if body != null else null
		var tick: float = client.feed.players.shown_tick(client.feed, player, p_usec) if on_screen == null else float(on_screen)
		if body != null:
			_ticks_from["the feed" if on_screen == null else "the body"] = true
		var now: Variant = p_tape.place_at(player, float(_tick_at(p_tape, p_usec)))
		if player == viewer or now == null:
			continue
		var here: Variant = p_tape.place_at(viewer, float(_tick_at(p_tape, p_usec)))
		if here == null:
			total.looks += 1
			total.unmeasured += 1
			continue
		var ring := 0
		while Vector2(now.x - here.x, now.z - here.z).length() > RINGS[ring][0]:
			ring += 1
		var off := { usec = p_usec, limit = RINGS[ring][1], ring = ring, metres = -1.0, too_old = false, silent = (_tick_at(p_tape, p_usec) - _worlds[0].heard) / 32.0, drawn_at_all = body != null }
		var planted := _ticks_planted if player == int(p_segment.walker) else 0.0
		var place: Vector3 = body.root_place if body != null else Vector3.ZERO
		var aged := _age_planted > 0.0 and body != null and player == int(p_segment.walker)
		if aged:
			tick = _tick_at(p_tape, p_usec) - _age_planted
			var then: Variant = p_tape.place_at(player, tick) if tick >= 0.0 else null
			aged = then != null
			place = then if aged else place
		var server: Variant = p_tape.place_at(player, tick + planted) if body != null and tick >= 0.0 else null
		if server != null:
			off.metres = Vector2(place.x - server.x, place.z - server.z).length()
			off.server = server
			off.drawn = place
			off.late = (_tick_at(p_tape, p_usec) - tick) / 32.0
		# A client goes on by its own clock when nothing comes, and says so of no tick: what it has heard counts as well.
		off.too_old = body != null and (off.silent * 32.0 > AGE_MOST_TICKS or tick >= 0.0 and _tick_at(p_tape, p_usec) - tick > AGE_MOST_TICKS)
		off.wrong = body == null or off.metres > off.limit or off.too_old
		if aged:
			_planted_seen.due += 1
			_planted_seen.flagged += int(off.too_old and off.metres <= off.limit)
		if _cut_from >= 0 and player == int(p_segment.walker) and p_usec < _cut_from + 1000000 and p_usec > _cut_from + 1e6 / 32.0 * (AGE_MOST_TICKS + 3.0):
			_planted_seen.due += 1
			_planted_seen.flagged += int(off.too_old and off.metres <= off.limit)
		if planted > 0.0 and server != null:
			var true_place: Variant = p_tape.place_at(player, tick)
			# Whoever stood still, or walked less than the limit in those ticks, looks the same as before.
			if true_place != null and Vector2(server.x - true_place.x, server.z - true_place.z).length() \
					- Vector2(body.root_place.x - true_place.x, body.root_place.z - true_place.z).length() > off.limit:
				_planted_seen.due += 1
				_planted_seen.flagged += int(off.metres > off.limit)
		var log: Array = _worlds[0].offs.get_or_add(player, [])
		log.append(off)
		while log[0].usec < p_usec - FilmPicture.STRIP_SECONDS * 1e6:
			log.pop_front()
		total.looks += 1
		total.missing += int(body == null)
		total.unmeasured += int(body != null and off.metres < 0.0)
		total.old += int(off.too_old)
		total.over += int(off.metres > off.limit)
		total.worst = maxf(total.worst, off.metres)
		if off.wrong:
			total.red[player] = total.red.get(player, 0.0) + float(_speed) / FRAMES_A_SECOND


func _off_now(p_player: int) -> Dictionary:
	var log: Array = _worlds[0].offs.get(p_player, [])
	return log[-1] if not log.is_empty() and log[-1].usec == _clock else {}


func _strip(p_segment: Dictionary, p_people: Dictionary, p_usec: int) -> Array:
	var rows: Array = []
	var players: Array = p_people.keys() if p_segment.get("crowd", false) else p_segment.get("letters", []).map(func(p_player: float) -> int: return int(p_player))
	players.sort()
	for player: int in players:
		if player == int(p_segment.viewer):
			continue
		var person: Dictionary = p_people.get(player, {})
		var points: Array = _worlds[0].offs.get(player, []).map(func(p_off: Dictionary) -> Array: return [(p_usec - p_off.usec) / 1e6, p_off.metres, p_off.wrong])
		var packets: Array = _worlds[0].arrivals.get(player, []).filter(func(p_arrival: Array) -> bool: return p_usec - p_arrival[0] <= FilmPicture.STRIP_SECONDS * 1e6)
		rows.append({ letter = person.get("letter", ""), colour = person.get("colour", CROWD_COLOUR), points = points,
				packets = packets.map(func(p_arrival: Array) -> float: return (p_usec - p_arrival[0]) / 1e6) })
	return rows


## The walkers of the judge's recorder track no body: they send each part at one fixed offset, a head at the height of a
## knee. A film that uses such a tape says so, and has them stand: the part is put where a standing person's is, over
## the root that the packet itself implies, turned the way they walk. Who is sent, and where they are, is not touched.
func _standing(p_tape: RefCounted, p_bytes: PackedByteArray) -> PackedByteArray:
	var part := EntityPacket.decode(p_bytes)
	var index: int = part.sub_index
	var tick := p_bytes.decode_u64(68)
	var places: Dictionary = p_tape.own_places.get(part.gid, {})
	var now: Variant = places.get(tick)
	for before in range(tick - 1, tick - 12, -1):
		if now != null and places.has(before):
			var way := Vector2(now[0] - places[before][0], now[2] - places[before][2])
			if way.length() > 20000.0:
				_facing[part.gid] = atan2(-way.x, -way.y)
				break
	var turn := Basis(Vector3.UP, _facing.get(part.gid, 0.0))
	var offset: Vector3 = turn * STANDING[index - 1]
	for axis in 3:
		var root: int = p_bytes.decode_s64(4 + 8 * axis) - [index * 100000, index * 400000, 0][axis]
		p_bytes.encode_s64(4 + 8 * axis, root + roundi(offset[axis] * 1e6))
	var codes := EntityPacket.rotation_codes(turn if index == 1 else turn * Basis(Vector3.RIGHT, -PI / 2.0))
	for axis in 3:
		p_bytes.encode_u16(EntityPacket.OFFSET_ROTATION + 2 * axis, codes[axis] & 0xffff)
	return p_bytes


func _process(_p_delta: float) -> bool:
	if _segment < 0:
		_next_segment()
	if _finished:
		return true
	if not _save_feet():
		return false
	if _segment >= _segments.size():
		return _finish()
	var segment: Dictionary = _segments[_segment]
	if _frame >= roundi(segment.seconds * FRAMES_A_SECOND) if segment.has("card") else _clock >= _ends:
		_next_segment()
		if _segment >= _segments.size():
			return false
		segment = _segments[_segment]
	if segment.has("card"):
		_picture.state = { card = segment.card.map(func(p_line: Array) -> Array: return [_filled(p_line[0]), int(p_line[1]), Color(p_line[2])]),
				stamp = [_film.stamp, FilmPicture.WRONG], footer = _film.footer }
	else:
		_clock += roundi(1e6 / FRAMES_A_SECOND) * _speed
		_draw_case(segment, _clock)
	_picture.queue_redraw()
	_frame += 1
	return false


## What the judge said of a tape (verdicts.tsv: tape, PASS or FAIL or NO RESULT). Nothing else on the picture is a verdict.
func _stamp(p_tape: String) -> Array:
	if not _film.stamp.is_empty():
		return [_film.stamp, FilmPicture.WRONG]
	var word: String = _verdicts.get(p_tape, "NOT JUDGED")
	return ["Judge: " + word, FilmPicture.RIGHT if word == "PASS" else FilmPicture.WRONG]


## "{case still}" in a card is what was counted while that case was drawn.
func _filled(p_text: String) -> String:
	for tape: String in _film.tapes:
		p_text = p_text.replace("{judge %s}" % tape, _verdicts.get(tape, "NOT JUDGED"))
	for case: String in _totals:
		var total: Dictionary = _totals[case]
		p_text = p_text.replace("{case %s}" % case, "at most %s off, missing in %d of %d looks, too old in %d, not measured in %d" % [_centimetres(total.worst), total.missing, total.looks, total.old, total.unmeasured])
	return p_text


func _draw_case(p_segment: Dictionary, p_usec: int) -> void:
	var tape: RefCounted = _tapes[p_segment.tape]
	var stepped: Array = []
	for world in _worlds:
		stepped.append(_step(tape, world, p_usec, _film.tapes[p_segment.tape].get("stands", false)))
	var tick := _tick_at(tape, p_usec)
	var people := _people(p_segment, tape, tick)
	for index in _worlds.size():
		_place_eyes(_worlds[index], p_segment, tape, people, p_usec, index == 0)
		_worlds[index].client.draw(p_usec, float(_speed) / FRAMES_A_SECOND, _worlds[index].camera)
		_mark_bodies(_worlds[index])
		if not stepped[index].is_empty() and stepped[index][2] != "?":
			_frames_compared += 1
			_drawn_differences += int(_worlds[index].client.who() != stepped[index][2])
	# Only now is everybody where this frame shows them.
	_note_offs(p_segment, tape, p_usec)
	people = _people(p_segment, tape, tick)
	var walker: int = _followed(p_segment, tape, tick)
	var viewer: Dictionary = people.get(int(p_segment.viewer), {})
	var other: Dictionary = people.get(walker, {})
	var zoomed := not viewer.is_empty() and not other.is_empty()
	if zoomed:
		var from := _worlds[0].camera.global_position
		var at: Vector3 = _smooth(tape, walker, p_usec, other.place) + Vector3.UP * 1.25
		_zoom_camera.look_at_from_position(from, at)
		_zoom_camera.fov = clampf(rad_to_deg(2.0 * atan(ZOOM_METRES / 2.0 / from.distance_to(at))), 1.0, 60.0)
		_zoom_camera.far = 400.0
	_speed = 1
	for stretch: Array in p_segment.get("fast", []): # [metres from, metres to, how many times as fast]
		if zoomed and viewer.place.distance_to(other.place) >= stretch[0] and viewer.place.distance_to(other.place) < stretch[1]:
			_speed = int(stretch[2])
	var feet: Array = []
	for index in _feet.size():
		var person: Dictionary = [viewer, other][index]
		if not person.is_empty():
			var off: Dictionary = person.get("off", {})
			_feet_cameras[index].position = (off.server if off.has("server") else person.place) + Vector3.UP * 5.0
			feet.append({ letter = person.letter, colour = person.colour })
	_feet_pending = []
	var off_walker: Dictionary = other.get("off", {})
	if not _feet_directory.is_empty() and feet.size() == 2 and _frame % PICTURES_EVERY == 0 and off_walker.has("server"):
		_feet_pending = ["%s:%d" % [p_segment.case, _frame / PICTURES_EVERY], viewer.place, off_walker.server, off_walker.drawn, p_segment.get("board", "short")]
	_picture.state = {
		title = p_segment.title, planted = p_segment.get("planted", false), stamp = _stamp(p_segment.tape), footer = p_segment.get("footer", _film.footer),
		main_label = p_segment.main_label, other_label = p_segment.other_label, zoom = zoomed,
		zoom_label = "%s, from A, enlarged" % other.get("letter", ""), viewer = int(p_segment.viewer), people = people, feet = feet,
		large = "", lines = [], marks = [], arrivals = _strip(p_segment, people, p_usec), rings = p_segment.get("rings", [50.0, 52.0]),
		map_metres = p_segment.get("map_metres", 160.0), map_middle = p_segment.get("map_middle", 0.0),
	}
	_mark(_worlds[0], _worlds[0].camera, FilmPicture.MAIN, people)
	_mark(_worlds[1], _worlds[1].camera, FilmPicture.OTHER, people)
	if zoomed:
		_mark(_worlds[0], _zoom_camera, FilmPicture.ZOOM, people)
	_say(p_segment, tape, tick, walker, p_usec)
	_shown.store_line("%d\t%s\t%d\t%d\t%s\t%s" % [Engine.get_process_frames(), p_segment.case, _frame, tick, _picture.state.large, "|".join(_picture.state.lines.map(func(p_line: Array) -> String: return p_line[0]))])
	if not _still_directory.is_empty() and _frame % FRAMES_A_SECOND == FRAMES_A_SECOND / 2:
		_save_still.call_deferred("%s_%03d" % [p_segment.case, _frame / FRAMES_A_SECOND])


func _save_still(p_name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_still_directory.path_join(p_name + ".png"))


## The newest tick that anybody on the tape had heard of, so that a viewer cut off from everything does not stop the clock.
func _tick_at(p_tape: RefCounted, p_usec: int) -> int:
	return p_tape.newest_tick_at(p_usec)


## player -> { letter, colour, place, sent, wrong, large }: everybody of the tape who stands somewhere at the tick.
func _people(p_segment: Dictionary, p_tape: RefCounted, p_tick: int) -> Dictionary:
	var people := {}
	var letters: Array = p_segment.get("letters", [])
	for player: int in p_tape.own_places:
		var place: Variant = p_tape.own_places[player].get(p_tick)
		if place == null:
			continue
		var index := letters.find(float(player))
		people[player] = {
			letter = LETTERS[index] if index >= 0 else "", colour = COLOURS[index % COLOURS.size()] if index >= 0 and index < 4 else CROWD_COLOUR,
			place = Vector3(place[0], place[1], place[2]) / 1e6, large = index >= 0 and index < 4,
			sent = false, wrong = false,
		}
		var own: Variant = p_tape.own_places.get(int(p_segment.viewer), {}).get(p_tick)
		if own != null and player != int(p_segment.viewer):
			var off := _off_now(player)
			people[player].merge({ sent = not off.is_empty() and off.metres >= 0.0, wrong = not off.is_empty() and off.wrong, off = off }, true)
	return people


## A person's own place between two ticks, as this viewer's clock has it: for a camera, which must not step.
func _smooth(p_tape: RefCounted, p_player: int, p_usec: int, p_fallback: Vector3) -> Vector3:
	var clocks: Dictionary = _worlds[0].client.feed.players._clocks
	if clocks.is_empty():
		clocks = _worlds[1].client.feed.players._clocks
	if clocks.is_empty():
		return p_fallback
	var clock: Array = clocks.values()[0]
	var at: float = clock[0] + (p_usec - 125000 - clock[1]) / clock[2]
	var one: Variant = p_tape.own_places[p_player].get(floori(at))
	var next: Variant = p_tape.own_places[p_player].get(floori(at) + 1)
	if one == null or next == null:
		return p_fallback
	return (Vector3(one[0], one[1], one[2]) / 1e6).lerp(Vector3(next[0], next[1], next[2]) / 1e6, at - floorf(at))


func _place_eyes(p_world: World, p_segment: Dictionary, p_tape: RefCounted, p_people: Dictionary, p_usec: int, p_main: bool) -> void:
	var player: int = p_world.client.player
	var own: Dictionary = p_people.get(player, {})
	var from: Vector3 = _smooth(p_tape, player, p_usec, own.place) if not own.is_empty() else Vector3.ZERO
	var toward: Vector3 = Vector3(p_segment.look[0], 0.0, p_segment.look[1])
	var watched: int = p_segment.walker if p_main else p_segment.viewer
	if not p_segment.get("look_fixed", false) and p_people.has(watched):
		var way := _smooth(p_tape, watched, p_usec, p_people[watched].place) - from
		way.y = 0.0
		# Two who pass each other: the eyes do not swing round with the one who goes by.
		if way.length() > 3.0:
			p_world.set_meta(&"way", way.normalized())
		toward = p_world.get_meta(&"way", toward)
	elif not p_main:
		toward = -toward
	if p_segment.get("ahead", false):
		toward = Vector3(p_segment.look[0], 0.0, p_segment.look[1]) * (1.0 if p_main else -1.0)
	var eyes := from + Vector3.UP * EYES_METRES
	p_world.camera.look_at_from_position(eyes, eyes + toward.normalized() * 10.0 + Vector3.DOWN * 0.9)


## Over each body that is drawn its letter, and over each post its radius.
func _mark(p_world: World, p_camera: Camera3D, p_box: Rect2, p_people: Dictionary) -> void:
	for player: int in p_world.client.peers.bodies:
		var person: Dictionary = p_people.get(player, {})
		if not person.get("letter", "").is_empty():
			_mark_at(p_camera, p_box, p_world.client.peers.bodies[player].root_place + Vector3.UP * 1.95, person.letter, person.colour, true)
	for number: int in _posts:
		var top: Vector3 = _posts[number] + Vector3.UP * PuzzleFloor.POST_SQUARES_HIGH * PuzzleFloor.POST_SQUARE_METRES
		var near: bool = _posts[number].length() < 51.0
		_mark_at(p_camera, p_box, top, "%d m" % roundi(_posts[number].length()), FilmPicture.RING_SEEN if near else FilmPicture.RING_GONE, false)


func _mark_at(p_camera: Camera3D, p_box: Rect2, p_place: Vector3, p_word: String, p_colour: Color, p_large: bool) -> void:
	if p_camera.is_position_behind(p_place):
		return
	var at := p_camera.unproject_position(p_place)
	if Rect2(Vector2(20.0, 76.0), p_box.size - Vector2(40.0, 86.0)).has_point(at) and not (p_box == FilmPicture.MAIN and FilmPicture.ZOOM.grow(24.0).has_point(at + p_box.position)):
		_picture.state.marks.append([at + p_box.position, p_word, p_colour, p_large])


## A disc that only the cameras over the floor see, exactly where the client has the person: read_floor.py finds it.
func _new_mark() -> MeshInstance3D:
	var mark := MeshInstance3D.new()
	mark.name = "Mark"
	var disc := CylinderMesh.new()
	disc.top_radius = MARK_SQUARES * _board(_segments[_segment])[0]
	disc.bottom_radius = disc.top_radius
	disc.height = 0.01
	mark.mesh = disc
	var colour := StandardMaterial3D.new()
	colour.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	colour.albedo_color = COLOURS[1]
	mark.material_override = colour
	mark.layers = MARK_LAYER
	return mark


## Under each body a soft dark spot, since the floor takes no shadow.
func _mark_bodies(p_world: World) -> void:
	for player: int in p_world.client.peers.bodies:
		var body: Node3D = p_world.client.peers.bodies[player]
		body.nameplate.visible = false
		if not body.has_meta(&"marked"):
			body.set_meta(&"marked", true)
			var spot := MeshInstance3D.new()
			spot.name = "Spot"
			var disc := PlaneMesh.new()
			disc.size = Vector2(0.75, 0.75)
			spot.mesh = disc
			var soft := StandardMaterial3D.new()
			soft.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			soft.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			var fall := GradientTexture2D.new()
			fall.fill = GradientTexture2D.FILL_RADIAL
			fall.fill_from = Vector2(0.5, 0.5)
			fall.fill_to = Vector2(1.0, 0.5)
			fall.gradient = Gradient.new()
			fall.gradient.set_color(0, Color(0.0, 0.0, 0.0, 0.55))
			fall.gradient.set_color(1, Color(0.0, 0.0, 0.0, 0.0))
			soft.albedo_texture = fall
			spot.material_override = soft
			body.add_child(spot)
			body.add_child(_new_mark())
		(body.get_node("Spot") as Node3D).global_position = body.root_place + Vector3.UP * 0.015
		(body.get_node("Mark") as Node3D).global_position = body.root_place + Vector3(_mark_planted, 0.03, 0.0)


## Whom the words and the zoom are about: the walker, or in a crowd whoever is nearest to the edge, for a while.
func _followed(p_segment: Dictionary, p_tape: RefCounted, p_tick: int) -> int:
	if not p_segment.get("crowd", false):
		return int(p_segment.walker)
	if _holding.get("case") == p_segment.case and _frame < _holding.until and p_tape.own_places[_holding.player].has(p_tick):
		return _holding.player
	var nearest := int(p_segment.walker)
	var least := INF
	var here: Variant = p_tape.own_places[int(p_segment.viewer)].get(p_tick)
	for player: int in p_tape.own_places:
		if here == null or player == int(p_segment.viewer) or not p_tape.own_places[player].has(p_tick) or _holding.get("player") == player:
			continue
		var from_edge := absf(PresenceTape.metres(here, p_tape.own_places[player][p_tick]) - 51.0)
		if from_edge < least:
			least = from_edge
			nearest = player
	_holding = { case = p_segment.case, player = nearest, until = _frame + 3 * FRAMES_A_SECOND }
	return nearest


## Each tick of the case once, by the judge's table: every person this viewer could be sent.
func _say(p_segment: Dictionary, p_tape: RefCounted, p_tick: int, p_walker: int, p_usec: int) -> void:
	var state := _picture.state
	var ink := FilmPicture.INK
	var letter: String = state.people.get(p_walker, {}).get("letter", "")
	if letter.is_empty():
		letter = "this person"
	if not p_tape.own_places[int(p_segment.viewer)].has(p_tick):
		var sent := 0
		for entry: Array in p_tape.packets[p_tape.session_of(int(p_segment.viewer))]:
			if entry[0] > p_usec:
				break
			var kind: int = p_tape.bytes_at(entry[1])[51]
			sent += int(kind == 1 or kind == 2 or kind == 4)
		state.large = "A stands nowhere yet"
		state.lines = [["The rule wants: NOBODY sent", ink, 34], ["Sent of people or cubes: %d packets" % sent, FilmPicture.RIGHT if sent == 0 else FilmPicture.WRONG, 34]]
		return
	var other: Dictionary = state.people.get(p_walker, {})
	var off: Dictionary = other.get("off", {})
	if off.is_empty():
		state.large = "%s stands nowhere" % letter
		return
	var metres: float = state.people[int(p_segment.viewer)].place.distance_to(off.get("server", other.place))
	var updates := _updates(p_walker, p_usec)
	var colour := FilmPicture.WRONG if off.wrong else FilmPicture.RIGHT
	state.large = "A to %s: %.1f m" % [letter, metres]
	state.lines = [["%s is not drawn" % letter if not off.drawn_at_all else "%s is drawn, place not known" % letter if off.metres < 0.0 else _centimetres(off.metres) + (" off, too old" if off.too_old else " off"), colour, 54],
			["%ssent %d packets this second" % ["" if updates.x == 0 else "FULL DETAIL, " if updates.y > 0 else "LOWER DETAIL, " if off.ring < 2 else "FAR DETAIL, ", updates.x], ink, 34]]
	if p_segment.get("crowd", false):
		var everybody: Array = state.people.values().filter(func(p_person: Dictionary) -> bool: return not p_person.get("off", {}).is_empty())
		var worst := 0.0
		for person: Dictionary in everybody:
			worst = maxf(worst, person.off.metres)
		var wrong := everybody.filter(func(p_person: Dictionary) -> bool: return p_person.off.wrong).size()
		state.lines.append(["Of %d people %d are missing, too far off or too old; the worst %s" % [everybody.size(), wrong, _centimetres(worst)], FilmPicture.WRONG if wrong > 0 else ink, 28])
	else:
		var read: Variant = _seconds_read.get("%s:%d" % [p_segment.case, _frame / PICTURES_EVERY])
		state.lines.append(["Read from the floor: %s" % ("nobody there" if off.metres < 0.0 else "out of view" if read == null else "%.1f cm off, %.2f m away" % [read[0] * 100.0, read[1]]), ink, 28])
	var red: Dictionary = _totals[p_segment.case].red
	var seconds: float = red.values().reduce(func(p_sum: float, p_one: float) -> float: return p_sum + p_one, 0.0) if p_segment.get("crowd", false) else red.get(p_walker, 0.0)
	var late := "" if off.metres < 0.0 else "Drawn as the server had them %.2f s %s. " % [absf(off.late), "before" if off.late >= 0.0 else "later"]
	if off.silent * 32.0 > AGE_MOST_TICKS:
		late = "A has heard nothing for %.1f s. " % off.silent
	state.lines.append([late + "In red so far: %.1f s" % seconds, FilmPicture.WRONG if seconds > 0.0 else FilmPicture.QUIET, 24])
	if _speed > 1:
		state.stamp_speed = "Played %d times as fast" % _speed


static func _centimetres(p_metres: float) -> String:
	return "%.1f cm" % (p_metres * 100.0) if p_metres < 0.0995 else "%d cm" % roundi(p_metres * 100.0)


## The pictures drawn in the frame before, with the tick they were of.
## False while the pictures of this moment are still to come.
func _save_feet() -> bool:
	# A new viewport is blank until it has drawn; the same tick comes again in the next frame.
	if _feet_pending.is_empty() or _feet.size() < 2 or _frame < BLANK_FRAMES:
		_feet_pending = []
		if _feet.size() == 2 and _frame > BLANK_FRAMES and _feet_directory.is_empty() and _still_directory.is_empty():
			_blank += int(_feet.any(func(p_view: SubViewport) -> bool: return _is_blank(p_view.get_texture().get_image())))
		return true
	var pictures := _feet.map(func(p_view: SubViewport) -> Image: return p_view.get_texture().get_image())
	if pictures.any(func(p_picture: Image) -> bool: return _is_blank(p_picture)):
		_blank += 1
		return _blank > BLANK_MOST # the same moment once more
	for index in 2:
		pictures[index].save_png(_feet_directory.path_join("%s.%s.png" % [String(_feet_pending[0]).replace(":", "."), "viewer" if index == 0 else "walker"]))
	_truth.store_line("%s\t%s\t%.6f\t%.6f\t%.6f\t%.6f\t%.6f\t%.6f" % [_feet_pending[0], _feet_pending[4], _feet_pending[1].x, _feet_pending[1].z,
			_feet_pending[2].x, _feet_pending[2].z, _feet_pending[3].x, _feet_pending[3].z])
	_feet_pending = []
	return true


## One colour along a line right across: the floor was not drawn, which happens now and then.
static func _is_blank(p_picture: Image) -> bool:
	var first := p_picture.get_pixel(0, p_picture.get_height() / 2)
	for x in range(1, p_picture.get_width()):
		if not p_picture.get_pixel(x, p_picture.get_height() / 2).is_equal_approx(first):
			return false
	return true


func _finish() -> bool:
	print("FILM %d frames of clients compared with the live run, %d differ in who is drawn" % [_frames_compared, _drawn_differences])
	for case: String in _totals:
		print("FILM the tick on the screen is told by %s" % " and ".join(_ticks_from.keys()))
		print("FILM case %s: %d looks at a person, %d of them not drawn, %d too old, %d too far off, the farthest %.1f cm" % [case, _totals[case].looks, _totals[case].missing, _totals[case].old, _totals[case].over, _totals[case].worst * 100.0])
	var blind: bool = _ticks_planted > 0.0 and (_planted_seen.due == 0 or _planted_seen.flagged < _planted_seen.due)
	if _ticks_planted > 0.0:
		print("FILM planted: a body %.0f ticks older than it says, to be flagged in %d looks, flagged in %d: %s" % [_ticks_planted, _planted_seen.due, _planted_seen.flagged, "NOT CAUGHT" if blind else "CAUGHT"])
	if _age_planted > 0.0:
		# An age that is allowed must not be flagged at all.
		blind = _planted_seen.due == 0 or _planted_seen.flagged != (_planted_seen.due if _age_planted > AGE_MOST_TICKS else 0)
		print("FILM planted: shown %.0f ticks late, as the client says, in %d looks, flagged by the age alone in %d: %s" % [_age_planted, _planted_seen.due, _planted_seen.flagged, "WRONG" if blind else "RIGHT"])
	if _cut_planted:
		blind = _planted_seen.due == 0 or _planted_seen.flagged < _planted_seen.due
		print("FILM planted: nothing came to the viewer for a second and nobody moved, to be flagged by the age alone in %d looks, flagged in %d: %s" % [_planted_seen.due, _planted_seen.flagged, "NOT CAUGHT" if blind else "CAUGHT"])
	_shown.close()
	if _truth != null:
		_truth.close()
	print("FILM %d times a picture of the floor was blank" % _blank)
	_finished = true
	quit(int(blind or _drawn_differences > 0 and not _cut_planted or _blank > (BLANK_MOST if _truth != null else 0)))
	return true

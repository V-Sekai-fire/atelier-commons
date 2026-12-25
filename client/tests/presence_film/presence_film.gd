# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Draws tapes of a live run as a film, at the tape's own clock, for Movie Maker. Whom each client sees goes through
## the client's receiving and avatar code (replayed_client.gd); what the rule wants and what came is the judge's
## table (PREFIX.sight.tsv); the distance read from the floor is read_floor.py's (PREFIX.floor.tsv). Nothing is shown
## that is in none of them. make_film.ps1 runs it. In client/:
##   godot --path . --write-movie DIR/f.png --fixed-fps 60 --script res://tests/presence_film/presence_film.gd
##     -- --film=film.json [--run=DIR, which is {run} in the film] [--feet=DIR] [--only=CASE] [--still=DIR]
## --feet saves the pictures of the floor under the walkers, one for each tick, for read_floor.py.

const PresenceTape := preload("presence_tape.gd")
const ReplayedClient := preload("replayed_client.gd")
const PuzzleFloor := preload("puzzle_floor.gd")
const FilmPicture := preload("film_picture.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const PlayerFeed := preload("res://cube_sandbox/player_feed.gd")

const EntityPacket := preload("res://cube_sandbox/entity_packet.gd")
const STANDING: Array[Vector3] = [Vector3(0.0, 1.5, 0.0), Vector3(-0.22, 0.82, -0.04), Vector3(0.22, 0.82, -0.04)]
const FRAMES_A_SECOND := 60
const EYES_METRES := 1.6
const FOOT_METRES := 2.75 # eleven squares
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
	var shades := {}


var _film := {}
var _tapes := {}
var _sight := {} # tape -> { tick: { viewer: { person: [metres, wanted, came] } } }
var _floor_read := {} # tape -> { "tick:player": Vector2 }
var _segments: Array = []
var _segment := -1
var _frame := 0 # of the segment
var _picture := FilmPicture.new()
var _worlds: Array[World] = []
var _zoom := SubViewport.new()
var _zoom_camera := Camera3D.new()
var _map := SubViewport.new()
var _map_camera := Camera3D.new()
var _feet: Array[SubViewport] = []
var _feet_cameras: Array[Camera3D] = []
var _floor_material := PuzzleFloor.pattern_material()
var _begins := 0
var _feet_directory := ""
var _still_directory := ""
var _feet_saved := {}
var _feet_pending: Array = []
var _drawn_differences := 0
var _frames_compared := 0
var _shown: FileAccess
var _holding := {}
var _facing := {}
var _posts := {} # number -> where it stands
var _totals := {}


func _initialize() -> void:
	var only := ""
	var run := ""
	var film_text := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--film="):
			film_text = FileAccess.get_file_as_string(argument.trim_prefix("--film="))
		elif argument.begins_with("--run="):
			run = argument.trim_prefix("--run=")
		elif argument.begins_with("--feet="):
			_feet_directory = argument.trim_prefix("--feet=")
		elif argument.begins_with("--still="):
			_still_directory = argument.trim_prefix("--still=")
		elif argument.begins_with("--only="):
			only = argument.trim_prefix("--only=")
	_film = JSON.parse_string(film_text.replace("{run}", run))
	root.size = Vector2i(1920, 1080)
	RenderingServer.set_default_clear_color(FilmPicture.PAPER)
	_segments = _film.segments.filter(func(p_segment: Dictionary) -> bool: return only.is_empty() or p_segment.get("case", "") == only)
	_shown = FileAccess.open(_film.shown, FileAccess.WRITE)
	for prefix: String in _film.tapes:
		_load_tape(prefix, _film.tapes[prefix])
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
	_sight[p_name] = {}
	for line in FileAccess.get_file_as_string(p_tape.prefix + ".sight.tsv").split("\n", false).slice(1):
		var fields := line.split("\t")
		var by_viewer: Dictionary = _sight[p_name].get_or_add(int(fields[1]), {})
		by_viewer.get_or_add(int(fields[2]), {})[int(fields[3])] = [float(fields[4]), fields[5], fields[6]]
	_floor_read[p_name] = {}
	if FileAccess.file_exists(p_tape.prefix + ".floor.tsv"):
		for line in FileAccess.get_file_as_string(p_tape.prefix + ".floor.tsv").split("\n", false).slice(1):
			var fields := line.split("\t")
			if int(fields[4]) > 0:
				_floor_read[p_name]["%s:%s" % [fields[0], fields[1]]] = Vector2(float(fields[2]), float(fields[3]))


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
	_worlds.clear()
	for view: SubViewport in [_zoom, _map] + _feet:
		if is_instance_valid(view):
			view.free()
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
	_begins = _beginning(tape, segment)
	if not segment.has("seconds"):
		segment.seconds = (tape.cases[segment.case][1] - _begins) / 1e6
	_worlds = [_new_world(tape, segment.viewer, segment, FilmPicture.MAIN), _new_world(tape, segment.second, segment, FilmPicture.OTHER)]
	_zoom = SubViewport.new()
	_zoom_camera = Camera3D.new()
	_zoom.world_3d = _worlds[0].view.find_world_3d()
	_viewport(FilmPicture.ZOOM, _zoom, _zoom_camera)
	_map = SubViewport.new()
	_map_camera = Camera3D.new()
	_map.world_3d = _worlds[0].view.find_world_3d()
	_viewport(FilmPicture.MAP, _map, _map_camera)
	_look_down(_map_camera, FilmPicture.MAP_METRES)
	_map_camera.position = Vector3(0.0, 80.0, 0.0)
	if segment.get("feet", false):
		for index in 2:
			_feet.append(SubViewport.new())
			_feet_cameras.append(Camera3D.new())
			_feet[index].world_3d = _worlds[0].view.find_world_3d()
			_viewport(FilmPicture.FEET[index], _feet[index], _feet_cameras[index])
			_look_down(_feet_cameras[index], FOOT_METRES)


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


func _look_down(p_camera: Camera3D, p_metres: float) -> void:
	p_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	p_camera.size = p_metres
	p_camera.rotation = Vector3(-PI / 2.0, 0.0, 0.0)
	p_camera.near = 0.1
	p_camera.far = 200.0
	p_camera.cull_mask = PuzzleFloor.FLOOR_LAYER


func _new_world(p_tape: RefCounted, p_player: int, p_segment: Dictionary, p_box: Rect2) -> World:
	var world := World.new()
	world.view.own_world_3d = true
	_viewport(p_box, world.view, world.camera)
	world.camera.fov = 50.0
	world.camera.far = 400.0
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
	var ground: Node3D = PuzzleFloor.new().setup(_floor_material, int(_film.get("floor_shift", 0)), _film.get("floor_mirrored", false))
	world.view.add_child(ground)
	_stand_posts(ground, p_segment)
	world.session = p_tape.session_of(p_player)
	world.client = ReplayedClient.new(p_player, AvatarCache.default_avatar())
	world.view.add_child(world.client.peers)
	world.client.peers.prepare()
	return world


## At 50 and 52 m of the world's origin, where the viewer of these cases stands: a gate on +X, or all round.
func _stand_posts(p_ground: Node3D, p_segment: Dictionary) -> void:
	var number := 0
	_posts.clear()
	var which: String = p_segment.get("posts", "")
	if which == "gate":
		for post in PuzzleFloor.GATE.size():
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
			var bytes: PackedByteArray = p_tape.bytes_at(packets[r_world.next_packet][1])
			if p_stands and bytes[51] == 2:
				bytes = _standing(p_tape, bytes)
			r_world.client.receive(bytes, packets[r_world.next_packet][0])
			r_world.next_packet += 1
		r_world.next_frame += 1
	return shown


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
	_save_feet()
	if _segment >= _segments.size():
		return _finish()
	var segment: Dictionary = _segments[_segment]
	if _frame >= roundi(segment.seconds * FRAMES_A_SECOND):
		_next_segment()
		if _segment >= _segments.size():
			return false
		segment = _segments[_segment]
	if segment.has("card"):
		_picture.state = { card = segment.card.map(func(p_line: Array) -> Array: return [_filled(p_line[0]), int(p_line[1]), Color(p_line[2])]),
				stamp = _film.stamp, footer = _film.footer }
	else:
		_draw_case(segment, _begins + _frame * 1000000 / FRAMES_A_SECOND)
	_picture.queue_redraw()
	_frame += 1
	return false


## "{case still}" in a card is what was counted while that case was drawn.
func _filled(p_text: String) -> String:
	for case: String in _totals:
		var total: Array = _totals[case]
		p_text = p_text.replace("{case %s}" % case, "%d answers judged, %d wrong" % [total[0], total[1]])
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
		_worlds[index].client.draw(p_usec, 1.0 / FRAMES_A_SECOND, _worlds[index].camera)
		_mark_bodies(_worlds[index])
		if not stepped[index].is_empty() and stepped[index][2] != "?":
			_frames_compared += 1
			_drawn_differences += int(_worlds[index].client.who() != stepped[index][2])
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
	var row: Array = _sight[p_segment.tape].get(tick, {}).get(int(p_segment.viewer), {}).get(walker, [])
	_count(p_segment, tick)
	var feet: Array = []
	for index in _feet.size():
		var person: Dictionary = [viewer, other][index]
		if not person.is_empty():
			_feet_cameras[index].position = person.place + Vector3.UP * 5.0
			feet.append({ letter = person.letter, colour = person.colour })
	if not _feet_directory.is_empty() and feet.size() == 2:
		_feet_pending = [tick, int(p_segment.viewer), walker, p_segment.tape]
	_picture.state = {
		title = p_segment.title, planted = p_segment.get("planted", false), stamp = _film.stamp, footer = p_segment.get("footer", _film.footer),
		main_label = p_segment.main_label, other_label = p_segment.other_label, zoom = zoomed,
		zoom_label = "%s, from A, enlarged" % other.get("letter", ""), viewer = int(p_segment.viewer), people = people, feet = feet,
		large = "", lines = [], marks = [],
	}
	_mark(_worlds[0], _worlds[0].camera, FilmPicture.MAIN, people)
	_mark(_worlds[1], _worlds[1].camera, FilmPicture.OTHER, people)
	if zoomed:
		_mark(_worlds[0], _zoom_camera, FilmPicture.ZOOM, people)
	_say(p_segment, tape, tick, row, walker, p_usec)
	_shown.store_line("%d\t%s\t%d\t%d\t%s\t%s" % [Engine.get_process_frames(), p_segment.case, _frame, tick, _picture.state.large, "|".join(_picture.state.lines.map(func(p_line: Array) -> String: return p_line[0]))])
	if not _still_directory.is_empty() and _frame % FRAMES_A_SECOND == FRAMES_A_SECOND / 2:
		_save_still.call_deferred("%s_%03d" % [p_segment.case, _frame / FRAMES_A_SECOND])


func _save_still(p_name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_still_directory.path_join(p_name + ".png"))


## The newest tick of which anybody's own avatar had arrived.
func _tick_at(p_tape: RefCounted, p_usec: int) -> int:
	for world in _worlds:
		var newest := -1
		for known: Dictionary in world.client.feed.players.players.values():
			newest = maxi(newest, known.tick)
		if newest >= 0:
			return newest
	return -1


## player -> { letter, colour, place, sent, wrong, large }: everybody of the tape who stands somewhere at the tick.
func _people(p_segment: Dictionary, p_tape: RefCounted, p_tick: int) -> Dictionary:
	var people := {}
	var rows: Dictionary = _sight[p_segment.tape].get(p_tick, {}).get(int(p_segment.viewer), {})
	var letters: Array = p_segment.get("letters", [])
	for player: int in p_tape.own_places:
		var place: Variant = p_tape.own_places[player].get(p_tick)
		if place == null:
			continue
		var index := letters.find(float(player))
		var row: Array = rows.get(player, [])
		people[player] = {
			letter = LETTERS[index] if index >= 0 else "", colour = COLOURS[index % COLOURS.size()] if index >= 0 and index < 4 else CROWD_COLOUR,
			place = Vector3(place[0], place[1], place[2]) / 1e6, large = index >= 0 and index < 4,
			sent = not row.is_empty() and row[2] == "avatar", wrong = _is_wrong(row),
		}
	return people


static func _is_wrong(p_row: Array) -> bool:
	return not p_row.is_empty() and p_row[1] != "open" and (p_row[1] == "seen") != (p_row[2] == "avatar")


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
			_mark_at(p_camera, p_box, p_world.client.peers.bodies[player].root_place + Vector3.UP * 1.72, person.letter, person.colour, true)
	for number: int in _posts:
		var top: Vector3 = _posts[number] + Vector3.UP * PuzzleFloor.POST_SQUARES_HIGH * PuzzleFloor.POST_SQUARE_METRES
		var near: bool = _posts[number].length() < 51.0
		_mark_at(p_camera, p_box, top, "%d m" % roundi(_posts[number].length()), FilmPicture.RING_SEEN if near else FilmPicture.RING_GONE, false)


func _mark_at(p_camera: Camera3D, p_box: Rect2, p_place: Vector3, p_word: String, p_colour: Color, p_large: bool) -> void:
	if p_camera.is_position_behind(p_place):
		return
	var at := p_camera.unproject_position(p_place)
	if Rect2(Vector2(20.0, 50.0), p_box.size - Vector2(40.0, 60.0)).has_point(at) and not (p_box == FilmPicture.MAIN and FilmPicture.ZOOM.grow(24.0).has_point(at + p_box.position)):
		_picture.state.marks.append([at + p_box.position, p_word, p_colour, p_large])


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
		(body.get_node("Spot") as Node3D).global_position = body.root_place + Vector3.UP * 0.015


## Whom the words and the zoom are about: the walker, or in a crowd whoever is nearest to the edge, for a while.
func _followed(p_segment: Dictionary, p_tape: RefCounted, p_tick: int) -> int:
	if not p_segment.get("crowd", false):
		return int(p_segment.walker)
	if _holding.get("case") == p_segment.case and _frame < _holding.until and p_tape.own_places[_holding.player].has(p_tick):
		return _holding.player
	var nearest := int(p_segment.walker)
	var least := INF
	var rows: Dictionary = _sight[p_segment.tape].get(p_tick, {}).get(int(p_segment.viewer), {})
	for player: int in rows:
		if absf(rows[player][0] - 51.0) < least and _holding.get("player") != player:
			least = absf(rows[player][0] - 51.0)
			nearest = player
	_holding = { case = p_segment.case, player = nearest, until = _frame + 3 * FRAMES_A_SECOND }
	return nearest


## Each tick of the case once, by the judge's table: every person this viewer could be sent.
func _count(p_segment: Dictionary, p_tick: int) -> void:
	var total: Array = _totals.get_or_add(p_segment.case, [0, 0, -1])
	var rows: Dictionary = _sight[p_segment.tape]
	if total[2] < 0:
		total[2] = p_tick - 1
	for tick in range(total[2] + 1, p_tick + 1):
		for row: Array in rows.get(tick, {}).get(int(p_segment.viewer), {}).values():
			total[0] += 1
			total[1] += int(_is_wrong(row))
	total[2] = maxi(total[2], p_tick)


func _say(p_segment: Dictionary, p_tape: RefCounted, p_tick: int, p_row: Array, p_walker: int, p_usec: int) -> void:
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
	if p_row.is_empty():
		state.large = "no verdict at this tick"
		return
	var seen: bool = p_row[2] == "avatar"
	state.large = "A to %s: %.1f m   %s" % [letter, p_row[0], "SEEN" if seen else "NOT SEEN"]
	var wanted: String = { "seen": "SEEN", "unseen": "NOT SEEN" }.get(p_row[1], "open")
	var colour := FilmPicture.WRONG if _is_wrong(p_row) else FilmPicture.RIGHT
	state.lines = [["The rule wants %s: %s" % [wanted, "WRONG" if _is_wrong(p_row) else "as it should be"], colour, 34]]
	if p_segment.get("crowd", false):
		var rows: Dictionary = _sight[p_segment.tape][p_tick][int(p_segment.viewer)]
		var sent := 0
		var wrong := 0
		for row: Array in rows.values():
			sent += int(row[2] == "avatar")
			wrong += int(_is_wrong(row))
		state.lines.append(["Of %d people A is sent %d, %d wrongly" % [rows.size(), sent, wrong], FilmPicture.WRONG if wrong > 0 else ink, 30])
	else:
		var here: Variant = _floor_read[p_segment.tape].get("%d:%d" % [p_tick, int(p_segment.viewer)])
		var there: Variant = _floor_read[p_segment.tape].get("%d:%d" % [p_tick, p_walker])
		var by_floor := "%.2f m" % (here as Vector2).distance_to(there) if here != null and there != null else "not read"
		state.lines.append(["Server %.2f m, read from the floor %s" % [p_row[0], by_floor], ink, 28])
	state.lines.append(["Ticks sent in the last second: %d, the design wants 32" % _ticks_sent(p_tape, int(p_segment.viewer), p_usec), ink, 26])
	var total: Array = _totals[p_segment.case]
	state.lines.append(["Judged so far in this case: %d, wrong: %d" % [total[0], total[1]], FilmPicture.WRONG if total[1] > 0 else FilmPicture.QUIET, 26])
	if not seen and _worlds[0].client.peers.bodies.has(p_walker):
		state.lines.append(["A's client still draws the last packet, 1 s at most", FilmPicture.QUIET, 24])


## Of how many ticks the viewer was sent their own avatar in the second before.
func _ticks_sent(p_tape: RefCounted, p_viewer: int, p_usec: int) -> int:
	var packets: Array = p_tape.packets[_worlds[0].session]
	var index := _worlds[0].next_packet - 1
	var count := 0
	while index >= 0 and packets[index][0] > p_usec - 1000000:
		var bytes: PackedByteArray = p_tape.bytes_at(packets[index][1])
		count += int(bytes[51] == 1 and bytes.decode_u32(0) == p_viewer)
		index -= 1
	return count


## The pictures drawn in the frame before, with the tick they were of.
func _save_feet() -> void:
	if _feet_pending.is_empty() or _feet.size() < 2:
		_feet_pending = []
		return
	var tick: int = _feet_pending[0]
	for index in 2:
		var name := "%s.%d.%d.png" % [_feet_pending[3], tick, _feet_pending[1 + index]]
		if not _feet_saved.has(name):
			_feet_saved[name] = true
			_feet[index].get_texture().get_image().save_png(_feet_directory.path_join(name))
	_feet_pending = []


func _finish() -> bool:
	print("FILM %d frames of clients compared with the live run, %d differ in who is drawn" % [_frames_compared, _drawn_differences])
	for case: String in _totals:
		print("FILM case %s: %d answers judged, %d wrong" % [case, _totals[case][0], _totals[case][1]])
	_shown.close()
	quit(int(_drawn_differences > 0))
	return true

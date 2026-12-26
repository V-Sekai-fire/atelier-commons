# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## Whoever peer_bodies.gd gives no whole avatar, drawn by the crowd (../crowd/crowd.gd) and not by far_people.gd. That
## needs the avatars' baked files and a graphics card; without them there is no crowd and nothing changes.
##
## Everybody is in the crowd from their first packet, covered while a whole avatar draws them. Making a Body takes long, so
## only those get one who come near or have a tracked head, the nearest first, and the crowd draws them until then. Most are calm: the graphics
## card takes them on from their packets alone, and the main thread only looks now and then how far they are. Whoever
## stands under a tracked head is held where that is.

const Crowd := preload("res://crowd/crowd.gd")
const Nameplate := preload("nameplate.gd")
const FOLDER := "crowd"
const HEAD := 1
const REST_SECONDS := 0.2 # as in peer_bodies.gd, in which a head that is lost comes to rest
## All the calm are looked at once in so long, a few in each frame.
const LOOKED_AT_SECONDS := 0.5
const NAMED_METRES := Nameplate.FAR_GONE_METRES + 2.0
## Farther than this a name is placed in every fourth frame.
const EACH_FRAME_METRES := 9.0
const FRAMES := 4
## The packets of a tick come in one frame and are taken in as many as this, for none counts before its own tick, which
## is the buffer's delay away. Only those of newcomers and of people
## with a tracked head are taken at once, and that somebody left.
const NEWS_FRAMES := 4
const BODIES_A_FRAME := 1
const WALKS_CODES := 1500 # about 0.2 m/s

var crowd: Node3D
var calm := {} # player -> true
## Everybody else, whom peer_bodies.gd goes through in each frame; never all there are.
var busy := {}
## Of the calm, whoever is near enough to be thought of for a whole avatar.
var about := {}
## player -> which of the baked files they wear, when there are several
var kind_of := Callable()
## Whoever is to be held anew in this very frame, for a packet has just let go of them.
var due := {}
var _named := {} # of the calm, whoever is near enough for a name
## How many packets the last take_news() took.
var taken := 0
var _share := 0
var _bodiless := {} # player -> how far away: who is to get a Body
var _ways := {} # player -> the way they last walked, about +Y with 0 facing -Z
var _turn: Array = []
var _next := 0
var _frame := 0


## The baked files that come with the client, by commas: in the folder FOLDER beside the project or the program, or where
## the avatars are kept.
static func files_beside() -> String:
	for beside: String in [ProjectSettings.globalize_path("res://").path_join(".."), OS.get_executable_path().get_base_dir(),
			OS.get_data_dir().path_join("atelier-client")]:
		var folder := beside.path_join(FOLDER).simplify_path()
		var found := PackedStringArray()
		for file in DirAccess.get_files_at(folder) if DirAccess.dir_exists_absolute(folder) else PackedStringArray():
			if file.get_extension() == "crowd":
				found.append(folder.path_join(file))
		if not found.is_empty():
			return ",".join(found)
	return "none"


## False, and nothing is made, when the crowd cannot draw them.
func start(p_parent: Node, p_files: String, p_crowd: Node3D = null) -> bool:
	var files := PackedStringArray() if p_files == "none" else p_files.split(",", false)
	if files.is_empty():
		return false
	crowd = p_crowd if p_crowd != null else Crowd.new()
	p_parent.add_child(crowd)
	if crowd.prepare(files):
		return true
	crowd.free()
	crowd = null
	return false


## What the authority said since the last frame. p_bodies: player -> Body.
func take_news(p_people: RefCounted, p_bodies: Dictionary, p_self: int, p_left_out: int, p_eyes: Vector3, p_about_metres: float) -> void:
	_frame += 1
	due.clear()
	taken = 0
	_share = maxi(_share, ceili(p_people.came.size() / float(NEWS_FRAMES))) if not p_people.came.is_empty() else 0
	for player: int in p_people.came.keys():
		var said: Dictionary = p_people.players.get(player, {})
		if said.is_empty() or player == p_self or player == p_left_out:
			p_people.came.erase(player)
			continue
		if taken >= _share and crowd.is_there(player) and not said.parts & 1 << HEAD:
			continue
		taken += 1
		p_people.came.erase(player)
		if crowd.bakes.size() > 1 and not crowd.is_there(player):
			crowd.dress(player, kind_of.call(player))
		crowd.heard(player, said.position_micrometres, said.velocity_codes, said.tick, said.zone)
		if not calm.has(player) and not busy.has(player):
			var place := Vector3(said.position_micrometres[0], said.position_micrometres[1], said.position_micrometres[2]) / 1e6
			var metres := place.distance_to(p_eyes)
			if p_bodies.has(player) or not crowd.is_there(player):
				busy[player] = true
			elif metres < p_about_metres or said.parts & 1 << HEAD:
				_bodiless[player] = metres
			else:
				calm[player] = true
		if maxi(absi(said.velocity_codes[0]), absi(said.velocity_codes[2])) > WALKS_CODES:
			_ways[player] = atan2(-said.velocity_codes[0], -said.velocity_codes[2])
		if said.parts & 1 << HEAD and not _bodiless.has(player):
			wake(p_bodies.get(player), player)
			due[player] = true
	if not _bodiless.is_empty():
		var by_distance: Array = []
		for player: int in _bodiless:
			by_distance.append([_bodiless[player], player])
		by_distance.sort()
		for next: Array in by_distance.slice(0, BODIES_A_FRAME):
			_bodiless.erase(next[1])
			busy[next[1]] = true


func leave(p_player: int) -> void:
	crowd.leave(p_player)
	calm.erase(p_player)
	busy.erase(p_player)
	about.erase(p_player)
	_named.erase(p_player)
	_bodiless.erase(p_player)
	_ways.erase(p_player)


## Which way p_player faces while no packet says it.
func way_of(p_player: int) -> float:
	return _ways[p_player] if _ways.has(p_player) else crowd.first_turn_of(p_player)


## p_body is asked after in each frame again.
func wake(p_body: Node3D, p_player: int) -> void:
	_named.erase(p_player)
	about.erase(p_player)
	if not calm.erase(p_player):
		return
	if p_body == null:
		_bodiless[p_player] = 0.0 # the next of all, for nobody else is as near who has none
		return
	busy[p_player] = true
	p_body._last_root = Vector3.INF
	p_body.heading = way_of(p_player)


## p_body as peer_bodies.gd has just drawn it. Whether the crowd draws it, or is about to.
func draw(p_people: RefCounted, p_body: Node3D, p_whole: bool, p_size: float, p_now_usec: int) -> bool:
	var player: int = p_body.player
	if not crowd.is_there(player):
		return false # there was no room
	crowd.cover(player, p_whole)
	if p_body.measured:
		crowd.resize(player, p_size)
	if p_body.parts[0].valid or p_body.shown[0].valid and p_body._head_seconds < REST_SECONDS:
		var place: Vector3 = p_body.shown[0].pose.origin
		crowd.hold(player, Vector3(place.x, p_body.root_place.y, place.z), p_body.heading, p_people.tick_shown_of(p_people.players[player].zone, p_now_usec))
	elif crowd.is_held(player):
		var said: Dictionary = p_people.players[player]
		crowd.heard(player, said.position_micrometres, said.velocity_codes, said.tick, said.zone)
	elif p_body.avatar == null and p_body.share >= 1.0 and not p_body.ranked_near:
		calm[player] = true
		busy.erase(player)
	return true


## Goes on from what is known: the names, a few of those who may have come near, and then all in one step.
func step(p_people: RefCounted, p_bodies: Dictionary, p_viewer: Camera3D, p_now_usec: int, p_delta: float, p_about_metres: float) -> void:
	var eyes := p_viewer.global_position if p_viewer != null else Vector3.ZERO
	var ticks := {}
	for zone: int in p_people.zones():
		ticks[zone] = p_people.tick_shown_of(zone, p_now_usec)
	var looks := mini(ceili(calm.size() * p_delta / LOOKED_AT_SECONDS), calm.size())
	while looks > 0:
		looks -= 1
		if _next >= _turn.size():
			_turn = calm.keys()
			_next = 0
		var player: int = _turn[_next]
		_next += 1
		if not calm.has(player):
			continue
		var body: Node3D = p_bodies.get(player)
		var metres := eyes.distance_to(crowd.place_shown(player))
		if body == null:
			if metres < p_about_metres:
				wake(null, player)
			continue
		body.metres = metres
		if body.metres < p_about_metres:
			about[player] = true
		else:
			about.erase(player)
		if body.metres < NAMED_METRES:
			_named[player] = true
		elif _named.erase(player):
			body.nameplate.visible = false
	for player: int in _named:
		var body: Node3D = p_bodies.get(player)
		if body != null and (body.metres < EACH_FRAME_METRES or (_frame + player) % FRAMES == 0):
			body.root_place = crowd.place_shown(player)
			body.metres = eyes.distance_to(body.root_place)
			body.nameplate.place(body.root_place + Vector3.UP * body.standing, eyes, body.share)
	if p_viewer != null:
		crowd.pixels_high = int(p_viewer.get_viewport().get_visible_rect().size.y)
	crowd.step(eyes, ticks, p_delta, _seen_by(p_viewer))


## [transform, projection] of each eye that p_viewer is, or none, and then everybody is drawn wherever they are.
func _seen_by(p_viewer: Camera3D) -> Array:
	if p_viewer == null or DisplayServer.get_name() == "headless":
		return []
	var view := p_viewer.get_viewport()
	var size := view.get_visible_rect().size
	if not view.use_xr:
		return [[p_viewer.get_camera_transform(), p_viewer.get_camera_projection()]]
	var headset := XRServer.primary_interface
	if headset == null or not headset.is_initialized() or not p_viewer is XRCamera3D:
		return []
	size = headset.get_render_target_size()
	crowd.pixels_high = int(size.y)
	var origin := (p_viewer.get_parent() as Node3D).global_transform
	var found: Array = []
	for eye in headset.get_view_count():
		found.append([headset.get_transform_for_view(eye, origin), headset.get_projection_for_view(eye, size.x / size.y, p_viewer.near, p_viewer.far)])
	return found

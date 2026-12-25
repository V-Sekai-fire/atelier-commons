# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Pictures of other people as the client draws them, for a person to look at. Run by client/desk/people_look.sh, or in
## client/, with a window that may be off the screen:
##   godot --path . --script res://tests/cube_sandbox/people_pictures.gd -- --out=DIR [--avatar=FILE,FILE]
## By the relay's own packets, saved as DIR/NAME.png:
##   avatars    two people beside each other, each in the avatar of their number (see that they differ);
##   trunk      somebody whose hands stay before them while the head looks 70 degrees aside, from in front (the trunk faces
##              the hands and the neck is not wrung), and *_above the same from above;
##   at_rest    somebody with a head and no hands, from in front and from the side: arms hanging, palms in, fingers half closed;
##   walking    the same, walking past;
##   far_near   one person whole and one as from afar, at the same distance, side by side: height, colours, stance;
##   far_38, far_100   the far body where it is really seen;
##   notice     what stands before a person whose player is in use elsewhere, through their own eyes.
## Prints PEOPLE_PICTURES and what each picture must show; whether it does is for whoever looks.

const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const CubeFeed := preload("res://cube_sandbox/cube_feed.gd")
const EntityPacket := preload("res://cube_sandbox/entity_packet.gd")
const Packets := preload("res://cube_sandbox/player_packets.gd")
const PeerBodies := preload("res://cube_sandbox/peer_bodies.gd")
const PoseSource := preload("res://cube_sandbox/pose_source_scripted.gd")
const PuzzleFloor := preload("res://tests/presence_film/puzzle_floor.gd")
const FakeTransport := preload("fake_transport.gd")
const SCENE := "res://cube_sandbox/cube_sandbox.tscn"
const VIEWER := 201
const ZONE := 7777
const TICK_USEC := 31250
const FRAMES_A_TICK := 3
const SIZE := Vector2i(1600, 1200)
const SETTLE_SECONDS := 2.5
## name -> people, each [player or 0 for the next in line, where, velocity, how the head looks aside in degrees, hands],
## and where the camera is and looks. Of far_near the second is held to the far body.
const SHOTS := {
	"avatars": [[[1, Vector3(-0.5, 0, 0), 0.0, 0.0, true], [2, Vector3(0.5, 0, 0), 0.0, 0.0, true]], Vector3(0, 1.3, -2.6), Vector3(0, 0.95, 0)],
	"trunk": [[[1, Vector3.ZERO, 0.0, 70.0, true]], Vector3(0, 1.4, -1.9), Vector3(0, 1.1, 0)],
	"trunk_above": [[[1, Vector3.ZERO, 0.0, 70.0, true]], Vector3(0, 3.4, -0.3), Vector3(0, 1.0, 0)],
	"at_rest": [[[1, Vector3.ZERO, 0.0, 0.0, false]], Vector3(0.3, 1.2, -2.0), Vector3(0, 0.9, 0)],
	"at_rest_side": [[[1, Vector3.ZERO, 0.0, 0.0, false]], Vector3(2.0, 1.2, -0.3), Vector3(0, 0.9, 0)],
	"walking": [[[1, Vector3(0, 0, 3.0), 1.3, 0.0, false]], Vector3(2.4, 1.2, -0.4), Vector3(0, 0.9, -0.2)],
	"far_near": [[[1, Vector3(-0.6, 0, 0), 0.0, 0.0, false], [2, Vector3(0.6, 0, 0), 0.0, 0.0, false]], Vector3(0, 1.3, -3.0), Vector3(0, 0.9, 0)],
	"far_38": [[[1, Vector3(-0.8, 0, 38), 0.0, 0.0, false], [2, Vector3(0.8, 0, 38), 0.0, 0.0, false]], Vector3(0, 1.6, 0), Vector3(0, 1.0, 38)],
	"far_100": [[[1, Vector3(-1, 0, 100), 0.0, 0.0, false], [2, Vector3(1, 0, 100), 1.3, 0.0, false]], Vector3(0, 1.6, 0), Vector3(0, 1.0, 100)],
}

var _out := "."
var _avatars := ""


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			_out = argument.trim_prefix("--out=")
		elif argument.begins_with("--avatar="):
			_avatars = argument.trim_prefix("--avatar=")
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(_out)
	if _avatars.is_empty():
		var there := PackedStringArray()
		for path: String in [AvatarCache.default_avatar(), AvatarCache.seed_san_path()]:
			if path != "none" and FileAccess.file_exists(path):
				there.append(path)
		_avatars = ",".join(there)
	if _avatars.is_empty():
		print("PEOPLE_PICTURES_SKIPPED no avatar file; see client/tools")
		quit(3)
		return
	var view := SubViewport.new()
	view.size = SIZE
	view.msaa_3d = Viewport.MSAA_4X
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("#8fa3bf")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color.WHITE
	environment.environment.ambient_light_energy = 0.6
	view.add_child(environment)
	var light := DirectionalLight3D.new()
	light.shadow_enabled = true
	view.add_child(light)
	light.look_at_from_position(Vector3.ZERO, Vector3(0.4, -1.0, 0.7))
	view.add_child(PuzzleFloor.new().setup(PuzzleFloor.pattern_material()))
	var camera := Camera3D.new()
	camera.fov = 50.0
	view.add_child(camera)
	for name: String in SHOTS:
		var bodies: Node3D = PeerBodies.new()
		bodies.avatar_path = _avatars if name == "avatars" else _avatars.get_slice(",", 0)
		view.add_child(bodies)
		bodies.prepare()
		await _shoot(name, view, camera, bodies)
		bodies.queue_free()
	view.queue_free()
	await _notice()
	print("PEOPLE_PICTURES_DONE %d pictures in %s" % [SHOTS.size() + 1, _out])
	quit(0)


func _shoot(p_name: String, p_view: SubViewport, p_camera: Camera3D, p_bodies: Node3D) -> void:
	var shot: Array = SHOTS[p_name]
	p_camera.look_at_from_position(shot[1], shot[2])
	p_camera.current = true
	if p_name.begins_with("far_") and p_name != "far_near":
		p_camera.fov = 8.0 if p_name == "far_38" else 4.0 # drawn nearer, to be judged on a screen
	else:
		p_camera.fov = 50.0
	var players := _players_of(shot[0].size(), p_bodies)
	var feed: RefCounted = CubeFeed.new()
	var now := 1_000_000
	var ticks := int(SETTLE_SECONDS * 32.0)
	for tick in ticks:
		for index in players.size():
			_send(feed, players[index], shot[0][index], 100 + tick, now, (tick - ticks) / 32.0)
		for frame in FRAMES_A_TICK:
			now += TICK_USEC / FRAMES_A_TICK
			feed.players.advance(feed, TICK_USEC / 1e6 / FRAMES_A_TICK)
			if p_name == "far_near" and p_bodies.bodies.has(players[1]):
				p_bodies.bodies[players[1]].ranked_near = false
				p_bodies._ranked_seconds = 0.0
			p_bodies.draw(feed, VIEWER, now, p_camera, TICK_USEC / 1e6 / FRAMES_A_TICK)
			await process_frame
	await RenderingServer.frame_post_draw
	p_view.get_texture().get_image().save_png("%s/%s.png" % [_out, p_name])
	var said := PackedStringArray()
	for player in players:
		var body: Node3D = p_bodies.bodies.get(player)
		said.append("%d is not there" % player if body == null else "%s as %s, %s, at %.1f m" % [body.nameplate.text,
				body.look.path.get_file(), "whole" if body.near >= 1.0 else "from afar", body.metres])
	print("PEOPLE_PICTURES %-14s %s" % [p_name, "; ".join(said)])


## The first players from 202 on, as many as are asked for, that wear one avatar each until there are no more.
static func _players_of(p_count: int, p_bodies: Node3D) -> Array[int]:
	var players: Array[int] = []
	var worn := {}
	for player in range(202, 300):
		var path: String = p_bodies._look_of(player).path
		if players.size() < p_count and not (worn.has(path) and worn.size() < p_bodies._looks.size()):
			worn[path] = true
			players.append(player)
	return players


static func _send(p_feed: RefCounted, p_player: int, p_person: Array, p_tick: int, p_usec: int, p_seconds_left: float) -> void:
	var codes := Packets.velocity_of(Vector2i(0, -roundi(p_person[2] / 4.0 * Packets.DIRECTION_FULL)))
	var place: Vector3 = p_person[1] + Vector3(0.0, 0.0, -p_person[2] * (p_seconds_left + SETTLE_SECONDS))
	var root_place: Array[int] = [roundi(place.x * 1e6), 0, roundi(place.z * 1e6)]
	# Far away the authority sends no parts at all.
	var parts := 0 if p_person[1].length() > 30.0 else 0b1110 if p_person[4] else 0b10
	var said := { player = p_player, zone = ZONE, position_micrometres = root_place, velocity_codes = codes, hlc = p_tick << 16, tick = p_tick }
	p_feed.receive_datagram(Packets.encode_avatar(said.merged({ parts = parts, input_tick = 0 })), p_usec)
	var looks := Basis(Vector3.UP, deg_to_rad(p_person[3]) * smoothstep(-SETTLE_SECONDS, -1.0, p_seconds_left))
	for part: int in [1, 2, 3]:
		if not parts & (1 << part):
			continue
		var offset: Vector3 = [Vector3(0.0, 1.45, 0.0), Vector3(-0.2, 1.05, -0.35), Vector3(0.2, 1.05, -0.35)][part - 1]
		var there: Array[int] = []
		for axis in 3:
			there.append(root_place[axis] + roundi(offset[axis] * 1e6))
		p_feed.receive_datagram(Packets.encode_part(said.merged({ part = part, position_micrometres = there,
				rotation_codes = EntityPacket.rotation_codes(looks if part == 1 else Basis.IDENTITY) }, true)), p_usec)


## The client itself, told that somebody else has its player.
func _notice() -> void:
	var scene: Node3D = (load(SCENE) as PackedScene).instantiate()
	scene.autostart = false
	scene.wear_avatar = false
	scene.player = VIEWER
	root.size = SIZE
	root.add_child(scene)
	await scene.start_with_transport(FakeTransport.new(), "https://relay.invalid/zone", PackedStringArray())
	var source: Node3D = PoseSource.new().setup("generator:slow_head_turn")
	scene.set_person(source)
	for frame in 10:
		await process_frame
	scene._leave_taken()
	scene._hud.visible = false # what a headset doesn't show
	for frame in 10:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/notice.png" % _out)
	print("PEOPLE_PICTURES notice         '%s', %s" % [scene._notice.text, "shown" if scene._notice.visible else "NOT SHOWN"])
	scene.queue_free()
	await process_frame

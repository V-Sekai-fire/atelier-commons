# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends Node3D
## The cube sandbox: hidama's two-browser cube demo as a Godot client. Reads the server from the page
## address, pins the server's certificate from discovery, opens a WebTransport session, and draws every
## cube of the STATE feed at its authoritative pose. A left-button drag holds a cube (cube_hold.gd).

const EntityPacket := preload("entity_packet.gd")
const Config := preload("cube_sandbox_config.gd")
const Transport := preload("cube_sandbox_transport.gd")
const CubeFeed := preload("cube_feed.gd")
const CubeHold := preload("cube_hold.gd")
const RoundTrip := preload("round_trip.gd")
const PartyBeacon := preload("party_beacon.gd")
const PartySchedule := preload("party_schedule.gd")
const Likes := preload("likes.gd")
const Discovery := preload("cube_sandbox_discovery.gd")
const Schemes := preload("cube_sandbox_schemes.gd")
const BodyCubes := preload("body_cubes.gd")
const JointDisplay := preload("joint_display.gd")
const Pointing := preload("pointing.gd")
const Avatar := preload("avatar.gd")
const BuildCommand := preload("build_command.gd")
const BuildPieces := preload("build_pieces.gd")
const BuildTool := preload("build_tool.gd")
const BuildPanel := preload("build_panel.gd")
const BuildInventory := preload("build_inventory.gd")

const CUBE_SIZE_METRES := 0.18
const RECONNECT_INTERVAL_SECONDS := 0.5
## A hung discovery endpoint must not hold the connect on "connecting" for ever.
const DISCOVERY_TIMEOUT_SECONDS := 2.5
## The authority sends each island's heartbeat every tick, so a session this long without a datagram has lost it,
## whatever the transport still believes.
const FEED_SILENCE_SECONDS := 3.0
## How a cube this person let go of comes to the authority's place for it (_settled).
const RECONCILE_SECONDS := 0.25
const RECONCILE_SNAP_METRES := 0.5
## A cube grabbed here and not yet acknowledged is drawn this see-through.
const PENDING_ALPHA := 0.45
## Letting go with the hand slower than this is a placement: the cube is put down at rest where the hand is. Faster
## is a throw, and no placement.
const PLACE_SPEED_MOST_METRES_PER_SECOND := 0.25
## A placement is recorded once the authority has fed the cube in one place for this long.
const PLACE_REST_SECONDS := 0.25
## The authority at this desk counts 64 ticks a second where the contract counts 32 (layers/vsekaiCommons/design/
## tick.md), so the party's period is read off its heartbeat at two of its ticks to one.
const AUTHORITY_TICKS_PER_CONTRACT_TICK := 2
## The engine's lasso is taken at its word only this near the hand's aim.
const LASSO_ANGLE_MOST_DEGREES := 45.0
## The hand that points and grabs.
const POINTING_PART := 2
## The page's opening view and light, in the canonical frame (the page's Babylon values with Z negated).
const CAMERA_POSITION := Vector3(1.03, 3.01, 3.84)
const CAMERA_TARGET := Vector3(0, 0.9, 0)
const SUN_DIRECTION := Vector3(-0.5, -1.0, 0.4)
## Where a person in a headset stands: back from the cubes, facing them.
const PERSON_ORIGIN := Vector3(0.0, 0.0, 1.6)

enum Phase { IDLE, DISCOVERING, CONNECTING, UP, WAITING }

## False in tests, which hand over their own transport with start_with_transport().
@export var autostart := true
## Off, another player's held cubes jump to each packet as it comes: the control of the smoothness check.
@export var smoothing := true
## On, the cube this person holds is drawn where the authority last said it is, a round trip behind the hand: the
## control of the check that it is drawn at the hand.
@export var own_from_feed := false

var configuration := {}
var transport: Object
## The certificate-hash fetch over HTTP/3; tests swap in a fake with the same methods.
var discovery: Object = Discovery.new()
var _discovery_seconds := 0.0
var feed := CubeFeed.new()
var _phase := Phase.IDLE
## This client's 24-bit player id, the owner of its pushes.
var player := randi() & 0xffffff
## The person's head and hands as held cubes; no parts until a headset or a pose file tracks them.
var body := BodyCubes.new()
## Bones and joint axes (joint_display.gd): J steps through off, bones, bones and axes, full; K draws it in front.
var joints: Node3D = JointDisplay.new()
## What tracks the person (pose_source.gd), or null when nobody is tracked.
var person: Node3D
## The person's avatar (avatar.gd), or null: local, not seen by other participants.
var avatar: Node3D
## Off, a tracked person wears no avatar whatever is named: for checks that are not about avatars, where loading
## one only takes time.
@export var wear_avatar := true
## The action that steps the joint display.
var joint_step_action := &"joint_step"
## The engine's lasso and its point on each cube, where the engine has the module; else null and empty, and the
## stand-in cone pick chooses (pointing.gd).
var lasso: RefCounted = Pointing.engine_database() if Pointing.engine_has_lasso() else null
var _lasso_points := {}
## While the person's hand holds the cube: where the cube is in the hand's own frame.
var _held_by_hand := false
var _hand_offset := Vector3.ZERO
## The cube the pointer holds, or null.
var held: RefCounted
var _push_tick := -1
var _hand_at_last_push := Vector3.ZERO
## Holds let go whose RELEASE is not yet answered: gid -> [zone, retries left, seconds to the next].
var _releasing := {}
var _retry_seconds := 0.0
## How long the authority's answers take, and so how long to wait before asking again (round_trip.gd).
var round_trip := RoundTrip.new()
var _grab_retry_seconds := 0.0
var _grab_sent_usec := 0
var _grab_resends := 0
## gid -> until when a refusal is taken for the late answer to a release of that cube, not for the answer to a grab
## of it since: an answer names the cube and not the request, and the answer to a release sent twice can come after
## the next grab has gone. Set only when a release is sent again: the holder's first release is not refused. A grab that is truly refused is refused again when it is next asked.
var _release_answer_until_usec := {}
## Builds and their Likes, kept here while no authority keeps them (likes.gd).
var likes := Likes.new()
## cube key -> [where the hand left it, when], for cubes this person has just let go of.
var _settling := {}
## Placements the authority has confirmed, oldest first: {zone, gid, commit_counter, tick, position_micrometres,
## pending_milliseconds, answered_milliseconds, echoed_milliseconds, circle, creator_name}. A placement is confirmed
## when the authority has answered its release as committed and has fed the cube back as nobody's and at rest; until
## then it is pending, drawn see-through, and not here. Of the three times, answered is the authority's answer,
## echoed the first sight of the cube as nobody's, and pending the whole, the wait for rest included.
var placements: Array[Dictionary] = []
## cube key -> {started_usec, acknowledged}, for placements not yet confirmed.
var pending_placements := {}
## The pen-name a build is published under and the name of the one who made it: what is shown on a placement.
## The party's beacon, when a seed was given at launch (party-seed); null otherwise.
var party: PartyBeacon
var circle := ""
var creator_name := ""
## What people built, what this person builds with, and what they kept.
var pieces := BuildPieces.new()
var build_tool := BuildTool.new()
var build_panel := BuildPanel.new()
var inventory := BuildInventory.new()
## "zone:gid" of the piece this person clicked, or "".
var chosen_piece := ""
var _feed_silent_seconds := 0.0
var _frame_seconds := 0.0
var _cubes := {}
var _cube_mesh := BoxMesh.new()

@onready var _cube_parent: Node3D = $Cubes
@onready var _hud: Control = $Interface/Hud
var scheme: String = Schemes.DEFAULT
var _attempt := 0
var _stats_seconds := 0.0
var _last_outcome := ""
var _was_up := false


func _ready() -> void:
	_cube_mesh.size = Vector3.ONE * CUBE_SIZE_METRES
	$Camera.look_at_from_position(CAMERA_POSITION, CAMERA_TARGET)
	$Sun.look_at_from_position(Vector3.ZERO, SUN_DIRECTION)
	_hud.recenter_pressed.connect(recenter)
	_hud.reset_pressed.connect(reset_positions)
	_hud.scheme_chosen.connect(apply_scheme)
	add_child(joints)
	_start_building()
	apply_scheme(scheme)
	if not autostart:
		return
	configuration = Config.from_page()
	if configuration.player != 0:
		player = configuration.player
	smoothing = configuration.smooth
	own_from_feed = configuration.own_from_feed
	round_trip.fixed_seconds = configuration.resend_ms / 1000.0
	if not configuration.party_seed.is_empty():
		party = PartyBeacon.new()
		party.seed_value = configuration.party_seed.to_int()
		add_child(party)
	if not configuration.circle.is_empty():
		circle = configuration.circle
	if not configuration.creator_name.is_empty():
		creator_name = configuration.creator_name
		build_panel.show_name(creator_name)
	feed.buffer.fixed_seconds = configuration.buffer_ms / 1000.0
	feed.buffer.floor_ticks = configuration.buffer_floor_ticks
	feed.buffer.ceiling_ticks = configuration.buffer_ceiling_ticks
	feed.buffer.percentile = configuration.buffer_percentile / 100.0
	feed.dead_reckoning = configuration.dead_reckoning
	joints.mode = clampi(int(configuration.get("joints", 0)), 0, JointDisplay.Mode.size() - 1)
	transport = Transport.new()
	transport.delay_seconds = configuration.net_delay_ms / 1000.0
	transport.jitter_seconds = configuration.net_jitter_ms / 1000.0
	transport.loss = configuration.net_loss_percent / 100.0
	if configuration.url.is_empty():
		_show(Config.SERVER_MISSING_MESSAGE)
		return
	if not transport.is_supported():
		_show("This build has no WebTransport.")
		return
	_start_person()
	_begin_attempt()


## Puts the person in the scene, tracked by what --poses names: openxr (a headset; the engine must be run with
## --xr-mode on), file:<path>, generator:<name> or desktop. A bare path is a file. Nothing but openxr touches OpenXR.
func _start_person() -> void:
	var poses: String = configuration.get("poses", "")
	if poses.is_empty():
		return
	var source: Node3D
	match poses:
		"openxr":
			source = (load("res://cube_sandbox/pose_source_openxr.gd") as GDScript).new()
		"desktop":
			source = (load("res://cube_sandbox/pose_source_desktop.gd") as GDScript).new()
		_:
			source = (load("res://cube_sandbox/pose_source_scripted.gd") as GDScript).new().setup(poses)
	set_person(source)


## The person's head, hands and actions come from p_source (pose_source.gd) from now on. False when it cannot start.
func set_person(p_source: Node3D) -> bool:
	p_source.position = PERSON_ORIGIN
	add_child(p_source)
	if not p_source.begin():
		p_source.queue_free()
		return false
	person = p_source
	person.action_changed.connect(_on_person_action)
	var avatar_path: String = configuration.get("avatar", "none")
	if avatar == null and wear_avatar and avatar_path != "none":
		avatar = Avatar.new()
		add_child(avatar)
		if not avatar.setup(avatar_path):
			avatar.queue_free()
			avatar = null
	# The wearer's eyes do not draw their own head; every other camera does not draw the headless copy.
	var eyes: Camera3D = person.eye_camera()
	if eyes != null:
		eyes.cull_mask = Avatar.eye_cull_mask(eyes.cull_mask)
	($Camera as Camera3D).cull_mask = Avatar.spectator_cull_mask(($Camera as Camera3D).cull_mask)
	var gids: Array = []
	for gid_text in String(configuration.get("body", Config.DEFAULT_BODY)).split(",", false):
		gids.append(int(gid_text))
	body.setup(int(configuration.get("zone", Config.DEFAULT_ZONE)), gids)
	return true


func _on_person_action(p_action: StringName, p_pressed: bool) -> void:
	if p_pressed and p_action == joint_step_action:
		joints.cycle_mode()
	elif p_pressed and p_action == &"like":
		like_cube(pointed_cube())
	elif p_action == &"grab":
		if p_pressed:
			_grab_with_hand()
		elif _held_by_hand:
			_release()


## The cube the person's hand points at, or "" when it points at none: free cubes only, never the person's own body.
func pointed_cube() -> String:
	if person == null or not person.parts[POINTING_PART].valid:
		return ""
	var hand: Transform3D = person.parts[POINTING_PART].pose
	var keys: Array[String] = []
	var places: Array = []
	for cube_key: String in _cubes:
		var cube: Dictionary = feed.cubes.get(cube_key, {})
		var free: bool = not cube.is_empty() and _holder_of(cube_key) == 0 and body.part_of(cube.zone, cube.gid) == null
		if lasso != null:
			(_lasso_points[cube_key] as RefCounted).call("enable_snapping", free)
		elif free:
			keys.append(cube_key)
			places.append((_cubes[cube_key] as Node3D).global_position)
	if lasso != null:
		var node := Pointing.engine_pick(lasso, hand, null, false)
		# The lasso snaps to the strongest target however far off the aim it is, and a cube lying beside the hand is
		# strong: what is behind the hand is not pointed at.
		if node == null or (-hand.basis.z).angle_to((node as Node3D).global_position - hand.origin) > deg_to_rad(LASSO_ANGLE_MOST_DEGREES):
			return ""
		return String(node.get_meta("cube_key"))
	var picked := Pointing.cone_pick(hand, places)
	return "" if picked < 0 else keys[picked]


## Grabs the cube the hand points at; it then goes where the hand goes, as it lay in the hand at the grab.
func _grab_with_hand() -> void:
	if _phase != Phase.UP or held != null:
		return
	var cube_key := pointed_cube()
	if cube_key.is_empty():
		return
	var cube: Dictionary = feed.cubes[cube_key]
	var node: Node3D = _cubes[cube_key]
	var hand: Transform3D = person.parts[POINTING_PART].pose
	held = CubeHold.new().setup(cube.zone, cube.gid, node.global_position, node.global_position, -hand.basis.z,
			cube.rotation_codes)
	_held_by_hand = true
	_hand_offset = hand.affine_inverse() * node.global_position
	_releasing.erase(cube.gid)
	_hand_at_last_push = held.hand
	_push_tick = -1
	_grab_sent_usec = Time.get_ticks_usec()
	_grab_resends = 0
	_grab_retry_seconds = round_trip.resend_after(0)
	transport.send_datagram(CubeHold.request(CubeHold.OP_GRAB, held.zone, held.gid, player))
	_paint_cubes()


## Reads the person's poses and actions for this frame, whether or not a session is up.
func _sample_person(p_delta: float) -> void:
	if person == null:
		return
	person.sample(p_delta, _tick_now())
	for index in body.parts.size():
		body.set_pose(index, person.parts[index].pose, person.parts[index].valid)
	if avatar != null:
		avatar.follow(person.parts, person.global_position.y)
	joints.pointer = person.parts[POINTING_PART].pose if person.parts[POINTING_PART].valid else null
	if held != null and _held_by_hand and person.parts[POINTING_PART].valid:
		held.hand = person.parts[POINTING_PART].pose * _hand_offset


## One push a tick for each tracked part of the body.
func _push_body(p_delta: float) -> void:
	if person != null:
		body.process(p_delta, transport, player, _tick_now())


## Starts on a given transport, skipping discovery.
func start_with_transport(p_transport: Object, p_url: String, p_certificate_hashes: PackedStringArray) -> void:
	if not is_node_ready():
		await ready
	transport = p_transport
	configuration = Config.from_query("", "")
	configuration.url = p_url
	_open_session(p_certificate_hashes)


## "zone:gid" -> the cube's node.
func cube_nodes() -> Dictionary:
	return _cubes


func _show(p_text: String) -> void:
	if not p_text.is_empty():
		print("cube sandbox: ", p_text)
	match p_text:
		"":
			_hud.set_banner("", "")
		"Asking discovery for the certificate…", "Connecting…":
			# After a session was up, the banner keeps saying it was lost until the next one is.
			if _attempt <= 1 and not (_was_up and _attempt == 1):
				_hud.set_banner("connecting", "Connecting to the netphys server…")
		"Reconnecting…":
			_hud.set_banner("error", ("Server unreachable — the world lives on the netphys server, so the scene is frozen "
					+ "until it reconnects. Reconnecting… (attempt %d)") % _attempt)
		"This build has no WebTransport.":
			_hud.set_banner("error", "This build has no WebTransport, which the cube sandbox needs to reach the netphys server.")
		_:
			_hud.set_banner("error", p_text)


# A manual ?cert= pin wins; otherwise the leaf hash is fetched every attempt, since a redeploy rotates it.
func _begin_attempt() -> void:
	if not configuration.certificate_hash.is_empty():
		_open_session(PackedStringArray([configuration.certificate_hash]))
	elif configuration.discovery_url.is_empty():
		_open_session(PackedStringArray())
	else:
		_phase = Phase.DISCOVERING
		_show("Asking discovery for the certificate…")
		_discovery_seconds = DISCOVERY_TIMEOUT_SECONDS
		if discovery.start(configuration.discovery_url) != OK:
			_finish_discovery()


## The discovery fetch is done, failed or out of time: connect, pinned to the hashes it gave, if any.
func _finish_discovery() -> void:
	var hashes := PackedStringArray()
	if discovery.state == Discovery.State.DONE and discovery.response_code == 200:
		hashes = Config.certificate_hashes_from_discovery(discovery.body.get_string_from_utf8())
	discovery.close()
	# Discovery unreachable: connect unpinned and let the handshake decide, as the page does.
	_open_session(hashes)


func _poll_discovery(p_delta: float) -> void:
	_discovery_seconds -= p_delta
	if discovery.poll() or _discovery_seconds <= 0.0:
		_finish_discovery()


func _open_session(p_certificate_hashes: PackedStringArray) -> void:
	_phase = Phase.CONNECTING
	_show("Connecting…")
	if transport.connect_to_url(configuration.url, p_certificate_hashes) != OK:
		_wait_and_retry()


func _wait_and_retry() -> void:
	transport.close()
	_phase = Phase.WAITING
	_retry_seconds = RECONNECT_INTERVAL_SECONDS * (1.0 + randf() * 0.25)
	_attempt += 1
	_show("Reconnecting…")


func _process(p_delta: float) -> void:
	_frame_seconds = p_delta
	feed.buffer.advance(p_delta)
	_sample_person(p_delta)
	match _phase:
		Phase.DISCOVERING:
			_poll_discovery(p_delta)
		Phase.CONNECTING, Phase.UP:
			_feed_silent_seconds += p_delta
			_poll_session()
		Phase.WAITING:
			_retry_seconds -= p_delta
			if _retry_seconds <= 0.0:
				if autostart:
					_begin_attempt()
				else:
					_open_session(PackedStringArray())
	_retry_grab(p_delta)
	_retry_releases(p_delta)
	_confirm_placements()
	pieces.advance(_phase == Phase.UP)
	build_tool.settle(pieces)
	_aim_build()
	_draw_cubes()
	_show_loose_joints()
	_show_party()
	_update_interface(p_delta)


func _unhandled_input(p_event: InputEvent) -> void:
	var key := p_event as InputEventKey
	if key != null and key.pressed and not key.echo:
		if key.keycode == KEY_J:
			joints.cycle_mode()
		elif key.keycode == KEY_K:
			joints.in_front = not joints.in_front
	if button_pressed_left(p_event) and _click_build():
		return
	# The pointer holds a cube under the overview camera, which a tracked person is not looking through: with a
	# person the hand grabs, and a click is nobody's.
	if person != null:
		return
	var button := p_event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		if button.pressed:
			_grab_at(button.position)
		else:
			_release()
	elif p_event is InputEventMouseMotion and held != null:
		var camera: Camera3D = $Camera
		var motion := p_event as InputEventMouseMotion
		held.hand = held.hand_for(camera.project_ray_origin(motion.position), camera.project_ray_normal(motion.position))


## Grabs the nearest cube under the screen point: GRAB goes out, the hand starts at the cube.
func _grab_at(p_screen: Vector2) -> void:
	if _phase != Phase.UP or held != null:
		return
	var camera: Camera3D = $Camera
	var origin := camera.project_ray_origin(p_screen)
	var direction := camera.project_ray_normal(p_screen)
	var best_key := ""
	var best_distance := INF
	for cube_key: String in _cubes:
		var node: Node3D = _cubes[cube_key]
		var local := node.global_transform.affine_inverse()
		var box := AABB(Vector3.ONE * -CUBE_SIZE_METRES / 2.0, Vector3.ONE * CUBE_SIZE_METRES)
		var hit: Variant = box.intersects_ray(local * origin, local.basis * direction)
		if hit != null:
			var distance := origin.distance_to(node.global_transform * (hit as Vector3))
			if distance < best_distance:
				best_distance = distance
				best_key = cube_key
	if best_key.is_empty():
		return
	var cube: Dictionary = feed.cubes[best_key]
	var node: Node3D = _cubes[best_key]
	held = CubeHold.new().setup(cube.zone, cube.gid, node.global_position, origin + direction * best_distance,
			-camera.global_basis.z, cube.rotation_codes)
	_releasing.erase(cube.gid)
	_hand_at_last_push = held.hand
	_push_tick = -1
	_grab_sent_usec = Time.get_ticks_usec()
	_grab_resends = 0
	_grab_retry_seconds = round_trip.resend_after(0)
	transport.send_datagram(CubeHold.request(CubeHold.OP_GRAB, held.zone, held.gid, player))
	_paint_cubes()


## Lets go: the last pose and throw velocity, then RELEASE, sent again until the authority answers.
func _release() -> void:
	if held == null:
		return
	if held.committed and _phase == Phase.UP:
		if held.velocity.length() <= PLACE_SPEED_MOST_METRES_PER_SECOND:
			held.velocity = Vector3.ZERO
			pending_placements["%d:%d" % [held.zone, held.gid]] = { started_usec = Time.get_ticks_usec(), acknowledged = false }
		transport.send_datagram(held.push(player, _tick_now() + 1))
	transport.send_datagram(CubeHold.request(CubeHold.OP_RELEASE, held.zone, held.gid, player))
	_releasing[held.gid] = [held.zone, CubeHold.RELEASE_RETRIES, round_trip.resend_after(0), Time.get_ticks_usec(), 0]
	_settling["%d:%d" % [held.zone, held.gid]] = [_held_drawn(), Time.get_ticks_usec()]
	held = null
	_held_by_hand = false
	_paint_cubes()


func _receive_reply(p_reply: Dictionary) -> void:
	if p_reply.is_empty():
		return
	_last_outcome = "gid %d %s" % [p_reply.gid, "committed" if p_reply.outcome == CubeHold.OUTCOME_COMMITTED else "refused"]
	if held != null and p_reply.gid == held.gid and _releasing.get(p_reply.gid) == null:
		if p_reply.outcome != CubeHold.OUTCOME_COMMITTED and Time.get_ticks_usec() < int(_release_answer_until_usec.get(p_reply.gid, 0)):
			return
		if _grab_resends == 0:
			round_trip.note((Time.get_ticks_usec() - _grab_sent_usec) / 1e6)
		if p_reply.outcome == CubeHold.OUTCOME_COMMITTED:
			held.committed = true
			_paint_cubes()
		else:
			_settling["%d:%d" % [held.zone, held.gid]] = [_held_drawn(), Time.get_ticks_usec()]
			held = null # the authority did not give us the cube: back to the feed
			_held_by_hand = false
	elif _releasing.has(p_reply.gid):
		if _releasing[p_reply.gid][4] == 0:
			round_trip.note((Time.get_ticks_usec() - _releasing[p_reply.gid][3]) / 1e6)
		var cube_key := "%d:%d" % [_releasing[p_reply.gid][0], p_reply.gid]
		if pending_placements.has(cube_key):
			if p_reply.outcome == CubeHold.OUTCOME_COMMITTED:
				pending_placements[cube_key].acknowledged = true
				pending_placements[cube_key].answered_usec = Time.get_ticks_usec()
			else:
				pending_placements.erase(cube_key)
				_paint_cubes()
		_releasing.erase(p_reply.gid)


## The beacon follows the island's tick as its heartbeat states it; the arrow is at the left wrist of a tracked
## person, and low in front of the camera otherwise.
func _show_party() -> void:
	if party == null or feed.last_heartbeat.is_empty():
		return
	var camera: Camera3D = $Camera
	var wrist := camera.global_position - camera.global_basis.z * 0.6 - camera.global_basis.y * 0.2
	if person != null and person.parts[1].valid:
		wrist = (person.parts[1].pose as Transform3D).origin + Vector3.UP * 0.1
	party.featured_lines = likes.featured_lines(party.seed_value, party_period())
	party.update(int(feed.last_heartbeat.tick) / AUTHORITY_TICKS_PER_CONTRACT_TICK, wrist)


## Records each pending placement the authority has answered and fed back as nobody's cube. One that another player
## took first is no placement.
func _confirm_placements() -> void:
	for cube_key: String in pending_placements.keys():
		var cube: Dictionary = feed.cubes.get(cube_key, {})
		if cube.is_empty() or not pending_placements[cube_key].acknowledged:
			continue
		if cube.owner == player:
			continue
		if cube.owner == 0:
			# It is put down once it has stopped: the same place, to a millimetre, for PLACE_REST_SECONDS.
			var pending: Dictionary = pending_placements[cube_key]
			var at := EntityPacket.position_metres(cube.position_micrometres)
			if not pending.has("at") or at.distance_to(pending.at) > 0.001:
				if not pending.has("at"):
					pending.echoed_usec = Time.get_ticks_usec()
				pending.at = at
				pending.at_since_usec = Time.get_ticks_usec()
			if Time.get_ticks_usec() - int(pending.at_since_usec) < int(PLACE_REST_SECONDS * 1e6):
				continue
			placements.append({
				zone = cube.zone, gid = cube.gid, commit_counter = cube.hlc, tick = cube.tick,
				position_micrometres = cube.position_micrometres,
				pending_milliseconds = (Time.get_ticks_usec() - pending_placements[cube_key].started_usec) / 1e3,
				answered_milliseconds = (pending_placements[cube_key].answered_usec - pending_placements[cube_key].started_usec) / 1e3,
				echoed_milliseconds = (int(pending.echoed_usec) - int(pending.started_usec)) / 1e3,
				circle = circle, creator_name = creator_name,
			})
			likes.add_build(placements[placements.size() - 1], party_period())
		pending_placements.erase(cube_key)
		_paint_cubes()


## What is shown on a build: who made it, as "circle / creator name" and never an account, and its Likes. No message
## carries either yet, so a client shows only what its own likes.gd holds.
func _caption_build(p_cube_key: String, p_node: Node3D) -> void:
	var build_key := likes.build_on(p_cube_key)
	var label: Label3D = p_node.get_node_or_null("MadeBy")
	if build_key.is_empty():
		if label != null:
			label.free()
		return
	if label == null:
		label = Label3D.new()
		label.name = "MadeBy"
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.pixel_size = 0.0012
		label.position = Vector3.UP * CUBE_SIZE_METRES
		p_node.add_child(label)
	label.text = likes.caption(build_key)


## The building tool, its panel, and the pieces.
func _start_building() -> void:
	pieces.name = "Pieces"
	build_tool.name = "BuildTool"
	add_child(pieces)
	add_child(build_tool)
	build_tool.setup(round_trip)
	$Interface.add_child(build_panel)
	build_panel.setup(build_tool)
	build_tool.told.connect(build_panel.say)
	build_panel.build_toggled.connect(func(p_on: bool) -> void:
		build_tool.active = p_on
		_choose("")
		build_panel.refresh())
	build_panel.shape_chosen.connect(func(p_op: int) -> void:
		build_tool.begin_new(p_op)
		build_panel.refresh())
	build_panel.keep_pressed.connect(keep_chosen)
	build_panel.build_from_pressed.connect(func(p_piece: Dictionary) -> void:
		build_from(p_piece if not p_piece.is_empty() else pieces.pieces.get(chosen_piece, {})))
	build_panel.remove_pressed.connect(remove_chosen)
	build_panel.discard_pressed.connect(func(p_piece: Dictionary) -> void:
		inventory.discard(p_piece)
		_show_kept())
	build_panel.name_given.connect(_take_name)
	pieces.named.connect(_show_kept)
	pieces.all_told.connect(func(p_zone: int) -> void:
		if p_zone == _build_zone():
			_say_name())
	creator_name = inventory.my_name()
	build_panel.show_name(creator_name)
	_show_kept()


func _build_zone() -> int:
	return int(configuration.get("zone", Config.DEFAULT_ZONE))


func _take_name(p_name: String) -> void:
	if p_name == creator_name:
		return
	creator_name = p_name
	inventory.set_my_name(p_name)
	if _phase == Phase.UP:
		_say_name()


## Tell the authority this person's name, if they have one and it holds another.
func _say_name() -> void:
	var maker := { zone = _build_zone(), player = player, circle = BuildCommand.fit_name(circle), creator_name = BuildCommand.fit_name(creator_name) }
	if not maker.creator_name.is_empty() and pieces.makers.get(BuildPieces.key(maker.zone, player), {}) != maker:
		build_tool.say_name(transport, maker)


static func button_pressed_left(p_event: InputEvent) -> bool:
	var button := p_event as InputEventMouseButton
	return button != null and button.pressed and button.button_index == MOUSE_BUTTON_LEFT


## The ray a person builds along: their right hand's, or the pointer's under the overview camera.
func _build_ray() -> Array:
	if person != null:
		var hand: Transform3D = person.parts[POINTING_PART].pose
		return [hand.origin, -hand.basis.z]
	var camera: Camera3D = $Camera
	var pointer := get_viewport().get_mouse_position()
	return [camera.project_ray_origin(pointer), camera.project_ray_normal(pointer)]


## The ghost stands only where a click would build: not behind the panel, and not without a session.
func _aim_build() -> void:
	if _phase != Phase.UP or (person == null and get_viewport().gui_get_hovered_control() != null):
		build_tool.hide_ghost()
	elif build_tool.active:
		var ray := _build_ray()
		build_tool.aim(ray[0], ray[1], pieces)


## A click while building places the piece; otherwise it chooses the piece it meets, if that is nearer than any
## cube. False when the click was for neither.
func _click_build() -> bool:
	if _phase != Phase.UP or held != null:
		return false
	var ray := _build_ray()
	if build_tool.active:
		build_panel.take_name()
		build_tool.aim(ray[0], ray[1], pieces)
		build_tool.place(transport, _build_zone(), player)
		return true
	var hit := pieces.meet(ray[0], ray[1])
	for cube_key: String in _cubes if not hit.is_empty() else {}:
		var node: Node3D = _cubes[cube_key]
		var local := node.global_transform.affine_inverse()
		var met: Variant = AABB(Vector3.ONE * -CUBE_SIZE_METRES / 2.0, Vector3.ONE * CUBE_SIZE_METRES).intersects_ray(
				local * (ray[0] as Vector3), local.basis * (ray[1] as Vector3))
		if met != null and (ray[0] as Vector3).distance_to(node.global_transform * (met as Vector3)) < (ray[0] as Vector3).distance_to(hit.position):
			hit = {}
			break
	_choose(hit.get("piece_key", ""))
	return not hit.is_empty()


func _choose(p_piece_key: String) -> void:
	chosen_piece = p_piece_key if pieces.pieces.has(p_piece_key) else ""
	var piece: Dictionary = pieces.pieces.get(chosen_piece, {})
	build_panel.show_chosen("" if piece.is_empty() else describe_piece(piece), piece.get("player", -1) == player)


## A piece in words: what it is, who made it, and whose piece it was made from.
func describe_piece(p_piece: Dictionary) -> String:
	var shape := "Piece"
	for entry: Array in BuildPanel.SHAPES:
		if entry[0] == p_piece.op:
			shape = entry[1]
	# A kept piece carries its maker's name: it may be from a world where that person is not known.
	var text := "%s by %s" % [shape, maker_of(p_piece.player, p_piece.get("maker", {}))]
	var from: Dictionary = pieces.pieces.get(BuildPieces.key(p_piece.from_zone, p_piece.from_gid), {})
	if not from.is_empty():
		text += ", from one by %s" % maker_of(from.player)
	elif p_piece.from_gid != 0:
		text += ", from a piece no longer here"
	return text


func maker_of(p_player: int, p_maker := {}) -> String:
	if p_player == player:
		return "you"
	var maker: Dictionary = p_maker if not p_maker.is_empty() else pieces.makers.get(BuildPieces.key(_build_zone(), p_player), {})
	if maker.is_empty():
		return "player %d, who gave no name" % p_player
	return maker.creator_name if maker.circle.is_empty() else "%s / %s" % [maker.circle, maker.creator_name]


func keep_chosen() -> bool:
	var piece: Dictionary = pieces.pieces.get(chosen_piece, {})
	if piece.is_empty():
		return false
	var done := inventory.keep(piece, pieces.makers.get(BuildPieces.key(piece.zone, piece.player), {}))
	build_panel.say("Kept. It stays on this computer." if done else "Not kept: the file could not be written.")
	_show_kept()
	return done


func _show_kept() -> void:
	build_panel.show_kept(inventory.kept(), describe_piece)


func build_from(p_piece: Dictionary) -> void:
	if p_piece.is_empty():
		return
	build_tool.begin_from(p_piece)
	build_panel.set_from("Made from: %s" % describe_piece(p_piece))
	_choose("")
	build_panel.refresh()


func remove_chosen() -> void:
	var piece: Dictionary = pieces.pieces.get(chosen_piece, {})
	if not piece.is_empty():
		build_tool.remove(transport, piece, player)


## The party's period now, by the island's heartbeat; 0 before one has come.
func party_period() -> int:
	if feed.last_heartbeat.is_empty():
		return 0
	return PartySchedule.period_of_tick(int(feed.last_heartbeat.tick) / AUTHORITY_TICKS_PER_CONTRACT_TICK)


## This person gives a Like to the build standing on a cube. A cube with no confirmed build on it, a pending
## placement among them, has nothing to Like.
func like_cube(p_cube_key: String) -> Likes.Outcome:
	return likes.give(p_cube_key, player, party_period())


## A grab whose request or answer was lost is asked again, until the authority answers: after about the time an
## answer takes, and twice as long each time after. Asking twice is safe: the authority writes the same holder again
## and answers committed, and the hold starts again from where the cube then is.
func _retry_grab(p_delta: float) -> void:
	if held == null or held.committed or _phase != Phase.UP:
		return
	_grab_retry_seconds -= p_delta
	if _grab_retry_seconds <= 0.0:
		_grab_resends += 1
		_grab_retry_seconds = round_trip.resend_after(_grab_resends)
		transport.send_datagram(CubeHold.request(CubeHold.OP_GRAB, held.zone, held.gid, player))


func _retry_releases(p_delta: float) -> void:
	for gid: int in _releasing.keys():
		var entry: Array = _releasing[gid]
		entry[2] -= p_delta
		if entry[2] > 0.0:
			continue
		# A placement is asked for until the authority answers: it is pending for as long as that takes.
		if _phase == Phase.UP and pending_placements.has("%d:%d" % [entry[0], gid]):
			entry[1] = 1
		if entry[1] <= 0 or _phase != Phase.UP:
			_releasing.erase(gid)
			continue
		entry[1] -= 1
		entry[4] += 1
		entry[2] = round_trip.resend_after(entry[4])
		_release_answer_until_usec[gid] = Time.get_ticks_usec() + int(round_trip.resend_after(0) * 1e6)
		transport.send_datagram(CubeHold.request(CubeHold.OP_RELEASE, entry[0], gid, player))


static func _tick_now() -> int:
	return Time.get_ticks_msec() * CubeHold.TICK_HZ / 1000


## One push a tick while the authority holds the cube for us, with the hand's velocity over that tick.
func _push_held() -> void:
	if held == null or not held.committed:
		return
	var tick := _tick_now()
	if tick == _push_tick:
		return
	var ticks := 1 if _push_tick < 0 else tick - _push_tick
	held.velocity = (held.hand - _hand_at_last_push) * CubeHold.TICK_HZ / ticks
	_hand_at_last_push = held.hand
	_push_tick = tick
	transport.send_datagram(held.push(player, tick + 1))


func _poll_session() -> void:
	transport.poll()
	match transport.get_status():
		Transport.Status.UP:
			if _phase != Phase.UP:
				_phase = Phase.UP
				_attempt = 0
				_was_up = true
				pieces.begin_session()
				body.forget_holds()
				_feed_silent_seconds = 0.0
				feed.forget_ticks()
				_show("")
				_paint_cubes()
			for datagram in transport.take_datagrams():
				_feed_silent_seconds = 0.0
				if pieces.receive_datagram(datagram) or build_tool.receive_datagram(datagram, player):
					_choose(chosen_piece)
				elif datagram.size() == EntityPacket.REPLY_SIZE:
					var reply := CubeHold.reply(datagram)
					if not body.receive_reply(reply):
						_receive_reply(reply)
				else:
					feed.receive_datagram(datagram)
					if BuildCommand.type_of(datagram) == BuildCommand.ISLAND_HEARTBEAT and feed.last_heartbeat.get("zone", -1) == _build_zone():
						build_tool.beat(transport)
			_push_held()
			_push_body(_frame_seconds)
			if _feed_silent_seconds > FEED_SILENCE_SECONDS:
				_wait_and_retry()
		Transport.Status.CONNECTING:
			pass
		_:
			_wait_and_retry()


func _draw_cubes() -> void:
	for cube_key: String in feed.cubes:
		var cube: Dictionary = feed.cubes[cube_key]
		var node: MeshInstance3D = _cubes.get(cube_key)
		if node == null:
			node = _new_cube(cube)
			_cubes[cube_key] = node
		if cube.owner != 0:
			likes.taken_up(cube_key, cube.hlc) # taken up again: what was placed no longer stands here
		_caption_build(cube_key, node)
		var position := EntityPacket.position_metres(cube.position_micrometres)
		if held != null and held.gid == cube.gid and held.zone == cube.zone and not own_from_feed:
			# What this person holds is where their hand is, at once: it does not wait for the authority, whose
			# word comes back a round trip later.
			position = _held_drawn()
		elif _settling.has(cube_key):
			position = _settled(cube_key, position)
		var part := body.part_holding(cube.zone, cube.gid)
		if part != null:
			# This person's own body is drawn where it is tracked, not where the feed last said.
			node.transform = part.pose
			continue
		if smoothing and cube.owner != 0 and cube.owner != player:
			var smoothed: Variant = feed.smoothed_pose(cube_key, Time.get_ticks_usec(), feed.buffer.delay_seconds)
			if smoothed != null:
				node.transform = smoothed
				continue
		node.transform = Transform3D(EntityPacket.rotation_basis(cube.rotation_codes), position)


## The joints that have no skeleton yet: this person's tracked head and hands, and every cube another player
## holds, which today is all the wire says of another person's body.
func _show_loose_joints() -> void:
	var loose: Array[Transform3D] = []
	if joints.mode != JointDisplay.Mode.OFF:
		for part in body.parts:
			if part.tracked:
				loose.append(part.pose)
		for cube_key: String in _cubes:
			var holder := _holder_of(cube_key)
			if holder != 0 and holder != player:
				loose.append((_cubes[cube_key] as Node3D).global_transform)
	joints.set_loose_joints(loose)


## Where the held cube is drawn: at the hand, and for a person wearing an avatar at the avatar's hand, which is not
## where their own is when their arms are of other lengths (avatar.gd in_avatar_hand). held.hand stays the true
## place: it is what is pushed to the authority.
func _held_drawn() -> Vector3:
	if _held_by_hand and avatar != null:
		return avatar.in_avatar_hand(POINTING_PART - 1, held.hand)
	return held.hand


## A cube this person has just let go of is drawn from where the hand left it to where the authority says it is,
## over RECONCILE_SECONDS, and jumps there at once only when the two are more than RECONCILE_SNAP_METRES apart.
func _settled(p_cube_key: String, p_authority: Vector3) -> Vector3:
	var from: Vector3 = _settling[p_cube_key][0]
	var elapsed: float = (Time.get_ticks_usec() - _settling[p_cube_key][1]) / 1e6
	if elapsed >= RECONCILE_SECONDS or from.distance_to(p_authority) > RECONCILE_SNAP_METRES:
		_settling.erase(p_cube_key)
		return p_authority
	return from.lerp(p_authority, elapsed / RECONCILE_SECONDS)


func _new_cube(p_cube: Dictionary) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = "Cube_%d_%d" % [p_cube.zone, p_cube.gid]
	node.mesh = _cube_mesh
	node.material_override = StandardMaterial3D.new()
	node.set_meta("zone", p_cube.zone)
	node.set_meta("gid", p_cube.gid)
	node.set_meta("cube_key", CubeFeed.key(p_cube.zone, p_cube.gid))
	_cube_parent.add_child(node)
	if lasso != null:
		_lasso_points[CubeFeed.key(p_cube.zone, p_cube.gid)] = Pointing.engine_point(lasso, node, CUBE_SIZE_METRES)
	_paint_cubes()
	return node


## The page's applyScheme: the scheme's paper behind, its second paper on the ground, and each island its
## own cube colours. While the authority is gone the cubes grey out, so a dead link never looks live.
func apply_scheme(p_scheme: String) -> void:
	scheme = p_scheme
	var c: Dictionary = Schemes.SCHEMES[scheme]
	var environment: Environment = $Environment.environment
	environment.background_color = c.paper
	var ground: StandardMaterial3D = $Ground.get_surface_override_material(0)
	ground.albedo_color = c.paper_2
	_hud.set_scheme(scheme)
	build_panel.set_scheme(scheme)
	joints.bone_color = c.ink
	joints.mark_color = c.good
	_paint_cubes()


func _paint_cubes() -> void:
	var c: Dictionary = Schemes.SCHEMES[scheme]
	var zones := _zones_drawn()
	var frozen := _phase != Phase.UP and _was_up
	for cube_key: String in _cubes:
		var node: MeshInstance3D = _cubes[cube_key]
		var material: StandardMaterial3D = node.material_override
		var hue: int = int(node.get_meta("gid")) - 1 + 5 * zones.find(int(node.get_meta("zone")))
		var base: Color = Schemes.CUBE_COLORS[posmod(hue, Schemes.CUBE_COLORS.size())]
		material.emission_enabled = true
		if frozen:
			var grey := Color(0.25, 0.26, 0.28)
			material.albedo_color = Color(grey, 0.55)
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			material.emission = grey * 0.1
		elif pending_placements.has(cube_key) or (held != null and not held.committed and cube_key == "%d:%d" % [held.zone, held.gid]):
			# Pending: grabbed or placed here, not yet acknowledged by the authority.
			material.albedo_color = Color(base, PENDING_ALPHA)
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			material.emission = base * 0.14
			continue
		else:
			material.albedo_color = base
			material.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
			material.emission = c.good * 0.5 if _holder_of(cube_key) != 0 else base * 0.14


func _zones_drawn() -> Array[int]:
	var zones: Array[int] = []
	for cube_key: String in _cubes:
		var zone := int((_cubes[cube_key] as Node).get_meta("zone"))
		if not zones.has(zone):
			zones.append(zone)
	zones.sort()
	return zones


## Who holds a cube: this player while it holds it here, else the feed's owner (0 for nobody, and 0 when the
## feed still names this player for a cube it let go of), as net/holder-mark.mjs holderOf.
func _holder_of(p_cube_key: String) -> int:
	if held != null and p_cube_key == "%d:%d" % [held.zone, held.gid]:
		return player
	for part in body.parts:
		if part.hold.committed and p_cube_key == "%d:%d" % [part.hold.zone, part.hold.gid]:
			return player
	var owner: int = feed.cubes.get(p_cube_key, {}).get("owner", 0)
	return 0 if owner == player else owner


## The camera back where the page starts it.
func recenter() -> void:
	$Camera.look_at_from_position(CAMERA_POSITION, CAMERA_TARGET)


## RESET to every island drawn (or the configured one): the authority puts its cubes back.
func reset_positions() -> bool:
	if _phase != Phase.UP:
		return false
	var zones := _zones_drawn()
	if zones.is_empty():
		zones = [int(configuration.get("zone", 7777))]
	for zone in zones:
		transport.send_datagram(CubeHold.request(CubeHold.OP_RESET, zone, 0, player))
	return true


func _update_interface(p_delta: float) -> void:
	var camera: Camera3D = $Camera
	var tags := {}
	var frozen := _phase != Phase.UP and _was_up
	var holds := 0
	for cube_key: String in _cubes:
		var holder := _holder_of(cube_key)
		if holder == 0:
			continue
		holds += 1
		var top: Vector3 = (_cubes[cube_key] as Node3D).global_position + Vector3.UP * CUBE_SIZE_METRES
		if frozen or camera.is_position_behind(top):
			continue
		tags[cube_key] = {label = "you" if holder == player else "%x" % holder, holder = holder,
				screen = camera.unproject_position(top)}
	_hud.set_holder_tags(tags)
	_stats_seconds -= p_delta
	if _stats_seconds > 0.0:
		return
	_stats_seconds = 0.25
	_paint_cubes()
	var mode: String
	if String(configuration.get("url", "")).is_empty():
		mode = "<b>no server</b> · frozen"
	elif _phase == Phase.UP:
		mode = "authority <b>online</b> · you %x%s" % [player, (" · " + _last_outcome) if not _last_outcome.is_empty() else ""]
	elif _phase == Phase.WAITING:
		mode = "reconnecting… · attempt %d" % _attempt
	else:
		mode = "connecting to authority…"
	_hud.set_stats(_zones_drawn().size(), _cubes.size(), holds, Engine.get_frames_per_second(), mode)

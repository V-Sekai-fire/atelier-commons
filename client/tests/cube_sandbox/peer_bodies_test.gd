# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Other people drawn as bodies, against the script they were moved by. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/peer_bodies_test.gd [-- --avatar=PATH] [--pictures=DIR]
## Three people are scripted. Each one's own client code (player_on_tick.gd) makes their MOVE and parts, the scripted
## relay (scripted_relay.gd) steps and relays them, and a viewer's feed and bodies (cube_feed.gd, peer_bodies.gd) draw
## the other people. The bytes are the contract's, the network and the clock are scripted, so the verdict is the same on
## a busy machine. In every frame the head and hand bones of each peer's skeleton must be within DRAWN_METRES of where
## the script had that person's head and hands at the moment the viewer is shown, a hand out of the arm's reach
## excepted, whose arm must point at it; that moment is at most SHOWN_LATE_SECONDS ago; and nobody may be missing.
## Situations: an even network; uneven arrival, up to 20 ms late; one datagram in twenty lost; a hand that loses
## tracking; a peer who leaves. Controls, each of which must fail: a peer whom the relay withholds; a peer whom the
## viewer does not draw; the two hands of every peer swapped; samples placed by arrival and not by tick, on the
## uneven network. With no avatar file the same is asked of the markers.

const CubeFeed := preload("res://cube_sandbox/cube_feed.gd")
const PlayerOnTick := preload("res://cube_sandbox/player_on_tick.gd")
const PeerBodies := preload("res://cube_sandbox/peer_bodies.gd")
const EntityPacket := preload("res://cube_sandbox/entity_packet.gd")
const Packets := preload("res://cube_sandbox/player_packets.gd")
const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const SkeletonProbe := preload("res://cube_sandbox/skeleton_probe.gd")
const Puppet := preload("puppet_pose_source.gd")
const ScriptedRelay := preload("scripted_relay.gd")

const DRAWN_METRES := 0.02
const POINTING_RADIANS := deg_to_rad(5.0)
const REACH_MARGIN := 0.03
const SHOWN_LATE_SECONDS := 0.3
## 144 frames a second, each of its own length, and one in FRAMES_TO_A_HITCH three times as long: 4.5 fall between two
## packets, so what is drawn must be where the person was at the frame's own time.
const FRAME_USEC := 6944
const FRAME_UNEVEN_USEC := 3000
const FRAMES_TO_A_HITCH := 50
const TICK_USEC := 31250
const WARM_FRAMES := 144
const JUDGED_FRAMES := 720
const VIEWER := 201
const PEERS: Array[int] = [202, 203, 204]
## A datagram takes this long, each way.
const TRAVEL_USEC := 20000
const SITUATIONS := {
	"even": {}, "uneven": { late_usec = 20000 }, "lossy": { loss = 0.05 }, "hand lost": { hand_lost = true }, "leaves": { leaves = 203 },
	"control: a peer withheld": { withheld = 203 }, "control: a peer not drawn": { left_out = 204 },
	"control: hands swapped": { swapped = true }, "control: by arrival": { late_usec = 20000, by_arrival = true },
	"control: stepped": { stepped = true },
}

var _path := ""
var _pictures := ""
var _camera: Camera3D
var _names: Array = SITUATIONS.keys()
var _situation := {}
var _frame := 0
var _now := 0
var _frame_usec := FRAME_USEC
var _frame_lengths := RandomNumberGenerator.new()
var _random := RandomNumberGenerator.new()
var _relay: RefCounted
var _feed: RefCounted
var _bodies: Node3D
var _people := {} # player -> {source, sender, sampled: {client tick: usec}}
var _up: Array = [] # [arrival usec, player, bytes]
var _down: Array = [] # [arrival usec, bytes]
var _next_tick := 0
var _tick_at := {} # island tick -> usec
var _probes := {} # player -> probe
var _bones := {} # player -> bone poses in the world, as last updated
var _worst := 0.0
var _worst_what := ""
var _worst_angle := 0.0
var _judged := 0
var _missing := 0
var _late := 0.0
var _lost_seen := 0
var _out_of_reach := 0
## player -> the tick of the island that the last frame showed them at; and when that frame was drawn.
var _frame_ticks := {}
var _frame_drawn := 0
var _problems := PackedStringArray()


func _initialize() -> void:
	_path = AvatarCache.default_avatar()
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--avatar="):
			_path = argument.trim_prefix("--avatar=")
		elif argument.begins_with("--pictures="):
			_pictures = argument.trim_prefix("--pictures=")
	if _path == "none":
		_names.erase("control: hands swapped") # it swaps the hands of an avatar
	if not _pictures.is_empty():
		_stage()
	if _path != "none":
		Avatar.keep_model.call_deferred(_path)
	_begin.call_deferred()


## Where a person's head and hands are about their root, and which way they walk, at a moment of the script.
static func _script_at(p_player: int, p_usec: int, p_hand_lost: bool) -> Dictionary:
	var t := p_usec / 1e6 + p_player * 0.7
	var yaw := 0.6 * sin(t * 0.9)
	var turn := Basis(Vector3.UP, yaw)
	var head := Transform3D(turn * Basis(Vector3.RIGHT, 0.2 * sin(t * 1.3)), Vector3(0.1 * sin(t * 0.8), 1.6 + 0.02 * sin(t * 3.0), 0.1 * cos(t * 0.7)))
	var left := Vector3(-0.28 + 0.1 * sin(t * 2.3), -0.42 + 0.25 * sin(t * 1.9), -0.3 + 0.08 * cos(t * 2.1))
	var right := Vector3(0.28 + 0.1 * cos(t * 2.0), -0.35 + 0.3 * sin(t * 2.4), -0.32)
	return {
		poses = [head, Transform3D(turn, head.origin + turn * left), Transform3D(turn, head.origin + turn * right)] as Array[Transform3D],
		tracked = [true, not (p_hand_lost and fmod(t, 3.0) < 1.0), true] as Array[bool],
		walk = Vector2(sin(t * 0.5), cos(t * 0.4)) * 0.35,
	}


func _begin() -> void:
	var name: String = _names[0]
	_situation = SITUATIONS[name]
	_random.seed = 7
	_frame_lengths.seed = 11
	_frame = 0
	_now = 10_000_000
	_next_tick = _now + 7000
	_up.clear()
	_down.clear()
	_tick_at.clear()
	_probes.clear()
	_bones.clear()
	_worst = 0.0
	_worst_angle = 0.0
	_worst_what = ""
	_judged = 0
	_missing = 0
	_late = 0.0
	_lost_seen = 0
	_out_of_reach = 0
	_relay = ScriptedRelay.new()
	_relay.withheld = _situation.get("withheld", 0)
	_feed = CubeFeed.new()
	_feed.players.by_tick = not _situation.get("by_arrival", false)
	_bodies = PeerBodies.new()
	_bodies.avatar_path = _path
	_bodies.left_out = _situation.get("left_out", 0)
	root.add_child(_bodies)
	for index in PEERS.size():
		var player := PEERS[index]
		_relay.starts[player] = [(index - 1) * 1_200_000, 0, -1_500_000]
		var source := Puppet.new()
		root.add_child(source)
		_people[player] = { source = source, sender = PlayerOnTick.new(), feed = CubeFeed.new(), sampled = {}, down = [] }


func _travel() -> int:
	return TRAVEL_USEC + (_random.randi_range(0, _situation.late_usec) if _situation.has("late_usec") else 0)


func _is_lost() -> bool:
	return _random.randf() < _situation.get("loss", 0.0)


func _process(_delta: float) -> bool:
	if _relay == null:
		return false
	_frame += 1
	_frame_usec = FRAME_USEC * 3 if _frame % FRAMES_TO_A_HITCH == 0 else FRAME_USEC + _frame_lengths.randi_range(-FRAME_UNEVEN_USEC, FRAME_UNEVEN_USEC)
	_now += _frame_usec
	if _frame > WARM_FRAMES:
		_judge()
	_send_people()
	# The datagrams and the island's ticks up to now, in the order they fall.
	while _next_tick <= _now:
		_deliver_up(_next_tick)
		var sent: Dictionary = _relay.step([VIEWER] + PEERS)
		_tick_at[_relay.tick] = _next_tick
		for viewer: int in sent:
			for bytes: PackedByteArray in sent[viewer]:
				if not _is_lost():
					(_down if viewer == VIEWER else _people[viewer].down).append([_next_tick + _travel(), bytes])
		_next_tick += TICK_USEC
	_deliver(_down, _feed)
	for player in PEERS:
		_deliver(_people[player].down, _people[player].feed)
	_feed.players.advance(_feed, _frame_usec / 1e6)
	var drawn_at := _now - _now % TICK_USEC if _situation.get("stepped", false) else _now
	_bodies.draw(_feed, VIEWER, drawn_at, _camera, _frame_usec / 1e6)
	_frame_ticks.clear()
	for player in PEERS:
		_frame_ticks[player] = _feed.players.shown_tick(_feed, player, _now)
	_frame_drawn = _now
	_probe_new_bodies()
	_photograph()
	if _frame < WARM_FRAMES + JUDGED_FRAMES:
		return false
	return _end()


func _deliver_up(p_until: int) -> void:
	for entry: Array in _up.duplicate():
		if entry[0] <= p_until:
			_relay.take(entry[1], entry[2])
			_up.erase(entry)


func _deliver(p_queue: Array, p_feed: RefCounted) -> void:
	var due := p_queue.filter(func(p_entry: Array) -> bool: return p_entry[0] <= _now)
	due.sort_custom(func(p_one: Array, p_other: Array) -> bool: return p_one[0] < p_other[0])
	for entry: Array in due:
		p_feed.receive_datagram(entry[1], entry[0])
		p_queue.erase(entry)


## Each person's own client: their poses now, where their own steps have taken them, and what they send of it.
func _send_people() -> void:
	for player in PEERS:
		var person: Dictionary = _people[player]
		if _situation.get("leaves", 0) == player and _frame > WARM_FRAMES + 240:
			_relay.leave(player)
			continue
		var script := _script_at(player, _now, _situation.get("hand_lost", false))
		var source: Node3D = person.source
		person.sender.confirm(person.feed.players.players.get(player, {}), _now)
		source.position = person.sender.shown_root(_now)
		source.poses = script.poses
		source.tracked = script.tracked
		source.walk = script.walk
		source.sample(_frame_usec / 1e6, 0)
		for bytes: PackedByteArray in person.sender.due(_now, _relay.zone, player, source, source.global_position):
			person.sampled[person.sender.tick] = _now
			if not _is_lost():
				_up.append([_now + _travel(), player, bytes])


func _probe_new_bodies() -> void:
	for player: int in _bodies.bodies:
		var body: Node3D = _bodies.bodies[player]
		if body.avatar != null and not _probes.has(player):
			_probes[player] = SkeletonProbe.on(body.avatar.skeleton)
			_probes[player].read.connect(_on_read.bind(player))
			if _situation.get("swapped", false):
				body.avatar.hand_targets.reverse()


func _on_read(p_player: int) -> void:
	if not _bodies.bodies.has(p_player):
		return
	var skeleton: Skeleton3D = _bodies.bodies[p_player].avatar.skeleton
	var poses: Array[Transform3D] = []
	for pose: Transform3D in _probes[p_player].poses:
		poses.append(skeleton.global_transform * pose)
	_bones[p_player] = poses


## Judges what the last frame drew: the viewer's feed says which moment of the island it shows, and the relay's record
## and the script say where everybody was then.
func _judge() -> void:
	for player in PEERS:
		var tick := floori(_frame_ticks[player])
		var along: float = _frame_ticks[player] - tick
		if _situation.get("leaves", 0) == player and _frame > WARM_FRAMES + 230:
			if _frame > WARM_FRAMES + 480 and _bodies.bodies.has(player):
				_problems.append("%s: %d left and is still drawn" % [_names[0], player])
			continue
		if not _bodies.bodies.has(player) or not _relay.people.has(player):
			_missing += 1
			continue
		var record: Dictionary = _relay.people[player].record
		if not record.has(tick) or not record.has(tick + 1):
			_missing += 1
			continue
		_judge_person(player, record[tick], record[tick + 1], along)


func _judge_person(p_player: int, p_from: Array, p_to: Array, p_along: float) -> void:
	var body: Node3D = _bodies.bodies[p_player]
	var from_root := EntityPacket.position_metres(p_from[0])
	var to_root := EntityPacket.position_metres(p_to[0])
	var sampled: Dictionary = _people[p_player].sampled
	for index in 3:
		if not p_from[1].has(index + 1) or not p_to[1].has(index + 1):
			_lost_seen += int(not body.parts[index].valid)
			continue
		# The moment of the script that the relay had of this part at the tick shown: a datagram lost on its way to the
		# relay leaves it with the one before.
		var scripted_usec := int(lerpf(sampled[p_from[1][index + 1]], sampled[p_to[1][index + 1]], p_along))
		_late = maxf(_late, (_frame_drawn - scripted_usec) / 1e6)
		var script := _script_at(p_player, scripted_usec, _situation.get("hand_lost", false))
		var truth: Vector3 = from_root.lerp(to_root, p_along) + script.poses[index].origin
		# A hand found again comes back to its place over a moment.
		if _situation.get("hand_lost", false) and index > 0 and body.avatar != null and body.is_coming_back(index - 1):
			continue
		if not body.parts[index].valid:
			if not _situation.get("hand_lost", false):
				_missing += 1
			continue
		var drawn: Vector3 = body.parts[index].pose.origin
		if body.avatar != null:
			if not _bones.has(p_player):
				_missing += 1
				continue
			var skeleton: Skeleton3D = body.avatar.skeleton
			var bones: Array = _bones[p_player]
			if index == 0:
				drawn = bones[skeleton.find_bone(Avatar.HEAD_BONE)].origin
			else:
				var arm: Array = Avatar.ARM_BONES[index - 1]
				var shoulder: Vector3 = bones[skeleton.find_bone(arm[0])].origin
				drawn = bones[skeleton.find_bone(arm[2])].origin
				var elbow: Vector3 = bones[skeleton.find_bone(arm[1])].origin
				var length := shoulder.distance_to(elbow) + elbow.distance_to(drawn)
				if shoulder.distance_to(truth) > length * (1.0 - REACH_MARGIN):
					_worst_angle = maxf(_worst_angle, (drawn - shoulder).angle_to(truth - shoulder))
					_out_of_reach += 1
					continue
		_judged += 1
		if drawn.distance_to(truth) > _worst:
			_worst = drawn.distance_to(truth)
			_worst_what = "%s of %d in frame %d" % [Puppet.PART_NAMES[index], p_player, _frame]


## Ends a situation; true when it was the last.
func _end() -> bool:
	var name: String = _names.pop_front()
	var expected := JUDGED_FRAMES - 1
	var passed := _missing == 0 and _judged > expected and _worst <= DRAWN_METRES and _worst_angle <= POINTING_RADIANS and _late <= SHOWN_LATE_SECONDS
	if _situation.get("hand_lost", false) and _lost_seen == 0:
		_problems.append("%s: the lost hand was never shown as lost" % name)
	print("PEER_BODIES %-26s %4d judged, at most %6.1f mm off (%s); %3d out of reach, at most %.1f degrees off; %d missing; shown at most %3.0f ms late, delay %3.0f ms" % [
			name, _judged, _worst * 1000.0, _worst_what, _out_of_reach, rad_to_deg(_worst_angle), _missing, _late * 1000.0,
			_feed.players.buffer.delay_seconds * 1000.0])
	if name.begins_with("control"):
		if passed:
			_problems.append("%s: not caught" % name)
	elif not passed:
		_problems.append("%s: failed" % name)
	_bodies.queue_free()
	for person: Dictionary in _people.values():
		person.source.queue_free()
	_people.clear()
	if not _names.is_empty():
		_begin()
		return false
	print("PEER_BODIES_PASS every peer within %.0f mm on %s, and each control caught" % [DRAWN_METRES * 1000.0, _path.get_file()]
			if _problems.is_empty() else "PEER_BODIES_FAIL %s" % "; ".join(_problems.slice(0, 6)))
	quit(0 if _problems.is_empty() else 1)
	return true


## With --pictures=DIR and a window: the three peers as the viewer is shown them, twice in the first situation.
func _stage() -> void:
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("#6f86a8")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color.WHITE
	environment.environment.ambient_light_energy = 0.7
	root.add_child(environment)
	var light := DirectionalLight3D.new()
	root.add_child(light)
	light.look_at_from_position(Vector3.ZERO, Vector3(0.3, -1.0, 0.8))
	_camera = Camera3D.new()
	root.add_child(_camera)


func _photograph() -> void:
	if _camera == null or _names[0] != "even":
		return
	var middle := Vector3.ZERO
	for body: Node3D in _bodies.bodies.values():
		middle += body.parts[0].pose.origin / _bodies.bodies.size()
	if not _bodies.bodies.is_empty():
		_camera.look_at_from_position(middle + Vector3(0.6, 0.1, -3.4), middle + Vector3(0.0, -0.6, 0.0))
	if _frame in [WARM_FRAMES + 60, WARM_FRAMES + 200]:
		DirAccess.make_dir_recursive_absolute(_pictures)
		var file := _pictures.path_join("peers_%s_%d.png" % [_path.get_file().get_basename(), _frame])
		root.get_texture().get_image().save_png(file)
		print("PEER_BODIES picture ", file)

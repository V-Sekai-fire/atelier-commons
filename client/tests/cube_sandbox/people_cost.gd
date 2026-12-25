# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## What a frame costs with eight other people in it, each a whole avatar that walks and moves head and hands: the main
## thread's time at p95 (the engine's process time, which holds the feed, the bodies, their modifiers and springs) and
## the graphics card's for a view of the size of two eyes. The client is made for 144 frames a second, 6.94 ms for
## each. Run, in client/, with a window:
##   godot --path . --script res://tests/cube_sandbox/people_cost.gd -- [--avatar=PATH] [--people=8] [--seconds=10]
## It prints PEOPLE_COST and no verdict: the number is this machine's, and what else runs on it is in it.

const Avatar := preload("res://cube_sandbox/avatar.gd")
const AvatarCache := preload("res://cube_sandbox/avatar_cache.gd")
const CubeFeed := preload("res://cube_sandbox/cube_feed.gd")
const PeerBodies := preload("res://cube_sandbox/peer_bodies.gd")
const PlayerOnTick := preload("res://cube_sandbox/player_on_tick.gd")
const PoseSource := preload("res://cube_sandbox/pose_source_scripted.gd")
const ScriptedRelay := preload("scripted_relay.gd")
const VIEWER := 201
const TICK_USEC := 31250
const WARM_SECONDS := 4.0
const FRAME_MILLISECONDS := 1000.0 / 144.0
## Two eyes of 2064 by 2208, side by side.
const VIEW_SIZE := Vector2i(4128, 2208)

var _people := 8
var _without := "" # springs, legs, arms: what is left out, to see what it costs
var _seconds := 10.0
var _relay: RefCounted = ScriptedRelay.new()
var _feed: RefCounted = CubeFeed.new()
var _bodies: Node3D = PeerBodies.new()
var _senders := {}
var _camera := Camera3D.new()
var _view := SubViewport.new()
var _started := 0
var _next_tick := 0
var _whole: Array[float] = []
var _drawing: Array[float] = []
var _card: Array[float] = []
var _relaying: Array[float] = [] # the authority's and the others' own halves, which a client does not run


func _initialize() -> void:
	_bodies.avatar_path = AvatarCache.default_avatar()
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--avatar="):
			_bodies.avatar_path = argument.trim_prefix("--avatar=")
		elif argument.begins_with("--people="):
			_people = int(argument.trim_prefix("--people="))
		elif argument.begins_with("--without="):
			_without = argument.trim_prefix("--without=")
		elif argument.begins_with("--seconds="):
			_seconds = float(argument.trim_prefix("--seconds="))
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_view.size = VIEW_SIZE
	_view.msaa_3d = root.msaa_3d
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_view)
	_view.add_child(_bodies)
	_view.add_child(_camera)
	var light := DirectionalLight3D.new()
	_view.add_child(light)
	RenderingServer.viewport_set_measure_render_time(_view.get_viewport_rid(), true)
	_begin.call_deferred()


func _begin() -> void:
	_bodies.prepare()
	_camera.look_at_from_position(Vector3(0.0, 1.6, 4.0), Vector3(0.0, 1.0, 0.0))
	_camera.current = true
	for index in _people:
		var player := 202 + index
		_relay.starts[player] = [(index % 4) * 1_300_000 - 1_950_000, 0, -(index / 4) * 1_500_000]
		var source: Node3D = PoseSource.new().setup("generator:walk_about")
		root.add_child(source)
		source.begin()
		source.camera.current = false
		source.seconds = index * 1.3
		_senders[player] = [source, PlayerOnTick.new()]
	_started = Time.get_ticks_usec()
	_next_tick = _started


func _process(p_delta: float) -> bool:
	if _started == 0:
		return false
	var now := Time.get_ticks_usec()
	if now - _started > (WARM_SECONDS + _seconds + 30.0) * 1e6:
		print("PEOPLE_COST_FAIL no frames counted")
		quit(1)
		return true
	while _next_tick <= now:
		for player: int in _senders:
			var source: Node3D = _senders[player][0]
			source.sample(TICK_USEC / 1e6, 0)
			for bytes: PackedByteArray in _senders[player][1].due(_next_tick, _relay.zone, player, source, source.global_position):
				_relay.take(player, bytes)
		var sent: Dictionary = _relay.step([VIEWER] + _senders.keys())
		for bytes: PackedByteArray in sent[VIEWER]:
			_feed.receive_datagram(bytes, _next_tick)
		for player: int in _senders:
			var person: RefCounted = _relay.people[player]
			_senders[player][1].confirm({ tick = _relay.tick, input_tick = person.move.tick, position_micrometres = person.root }, _next_tick)
		_next_tick += TICK_USEC
	var relayed := (Time.get_ticks_usec() - now) / 1e3
	if _without == "bodies":
		_bodies.process_mode = Node.PROCESS_MODE_DISABLED
	elif _without == "drawing":
		_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	for body: Node3D in _bodies.bodies.values() if not _without.is_empty() else []:
		for modifier in body.avatar.skeleton.get_children(true):
			if modifier is SkeletonModifier3D and (modifier.name in { "legs": ["Pelvis", "Legs", "Soles"], "arms": ["Arms"], "springs": ["VRM_internal_skeleton_modifier"] }.get(_without, []) or _without == "all"):
				modifier.active = false
	var before := Time.get_ticks_usec()
	_feed.players.advance(_feed, p_delta)
	_bodies.draw(_feed, VIEWER, now, _camera, p_delta)
	if (now - _started) / 1e6 > WARM_SECONDS:
		_drawing.append((Time.get_ticks_usec() - before) / 1e3)
		# The monitor is the last frame's.
		if not _relaying.is_empty():
			_whole.append(maxf(Performance.get_monitor(Performance.TIME_PROCESS) * 1e3 - _relaying[-1], 0.0))
		_relaying.append(relayed)
		_card.append(RenderingServer.viewport_get_measured_render_time_gpu(_view.get_viewport_rid()))
	if (now - _started) / 1e6 < WARM_SECONDS + _seconds:
		return false
	print("PEOPLE_COST %d people of %s, %d bodies, %d frames: main thread p95 %.2f ms (median %.2f), of it bodies drawn p95 %.2f (the check's own half, p95 %.2f, is not in it); graphics card p95 %.2f (median %.2f); a frame at 144 is %.2f; %s" % [
			_people, _bodies.avatar_path.get_file(), _bodies.bodies.size(), _whole.size(), _at(_whole, 0.95), _at(_whole, 0.5), _at(_drawing, 0.95), _at(_relaying, 0.95),
			_at(_card, 0.95), _at(_card, 0.5), FRAME_MILLISECONDS, RenderingServer.get_video_adapter_name()])
	quit(0)
	return true


static func _at(p_times: Array[float], p_share: float) -> float:
	var sorted := p_times.duplicate()
	sorted.sort()
	return sorted[int((sorted.size() - 1) * p_share)]

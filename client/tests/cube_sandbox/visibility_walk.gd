# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Where a session's feed drops and regains a peer, against a live netphysd: two clients in one process. The viewer
## (player 203) has a body of three held cubes; the peer (player 202) carries one cube along +X away from the
## viewer's head and back. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/visibility_walk.gd --
##     --gw=https://127.0.0.1:7483/zone --disc=http://127.0.0.1:7484/cert-hash --zone=7777
## The rule checked is halo 0's (NetphysVisCheck.h): a peer comes in at 50 m and is kept to 52 m. Held cubes carry
## no tick, so "fed" is read from the packet's commit counter moving, to FED_SILENCE_SECONDS; distances are to
## TOLERANCE_METRES. Prints one VISIBILITY line per step, then VISIBILITY_PASS or VISIBILITY_FAIL.

const SCENE_PATH := "res://cube_sandbox/cube_sandbox.tscn"
const Puppet := preload("puppet_pose_source.gd")
const EntityPacket := preload("res://cube_sandbox/entity_packet.gd")
const VIEWER := 203
const PEER := 202
## The authority carries a held cube toward the hand at its own pace, about a metre a second, so every distance
## reported is between the places the cubes were fed back from, not the places asked for.
const ARRIVED_METRES := 0.4
## The feed going silent for FED_SILENCE_SECONDS and coming back with the peer within this of where it was is a
## stall of the feed.
const STALL_METRES := 0.3
const STEP_SECONDS_MOST := 240.0
const FED_SILENCE_SECONDS := 0.75
## A silence still open when a step's park is over is waited out for this long before the step is judged: if the
## feed comes back with the peer where it was, it was the feed stalling and not the halo dropping the peer. Without
## the wait, a stall that began in one step and ended in the next was read as a drop in the first and an enter in
## the second.
const STALL_WAIT_SECONDS := 4.0
## A fed peer's packets are 0.03 to 0.1 s apart; this long without one is a silence under way.
const QUIET_SECONDS := 0.25
## --stall-step=N makes such a stall: the viewer hears nothing for this long, from this long before step N's park
## ends. --stall-wait=0 is then the check as it was, which must fail on it.
const MADE_STALL_SECONDS := 1.5
const MADE_STALL_BEFORE_END_SECONDS := 0.4
const TOLERANCE_METRES := 1.5
const ENTER_METRES := 50.0
const KEEP_METRES := 52.0
const PARK_SECONDS := 5.0
## The viewer's head in the world, and its hands beside it.
const HEAD := Vector3(0.0, 1.6, 1.6)
const HAND_OFFSETS: Array[Vector3] = [Vector3(-0.3, -0.5, -0.3), Vector3(0.3, -0.5, -0.3)]

## The steps: [name, the peer's distance at its end, the left hand's X offset at its end, seconds parked after].
const STEPS: Array = [
	["peer walks out to 56 m", 56.0, 0.0, PARK_SECONDS],
	["peer comes back to 51 m and parks (control: not seen before, so not fed)", 51.0, 0.0, PARK_SECONDS],
	["peer comes in to 47 m", 47.0, 0.0, PARK_SECONDS],
	["peer goes out to 51 m and parks (seen before, so kept)", 51.0, 0.0, PARK_SECONDS],
	["peer walks out to 56 m and parks", 56.0, 0.0, PARK_SECONDS],
	["peer comes home, so the cube is left where the next run finds it", 1.0, 0.0, 0.0],
]

var _viewer: Node
var _peer: Node
var _puppet: Node3D
var _phase := "connect"
var _phase_started_ms := 0
var _step := -1
var _peer_distance := 0.0
var _hand_reach := 0.0
var _from_distance := 0.0
var _from_reach := 0.0
var _peer_key := ""
var _last_hlc := -1
var _last_fed_ms := 0
var _fed := false
## What happened in the running step: [whether fed, peer distance, hand reach] at each change, and fed seconds.
var _changes: Array = []
var _fed_while_parked := 0.0
var _parked_seconds := 0.0
var _problems := PackedStringArray()
var _last_frame_ms := 0
var _stalls := 0
## In the running step: the longest the feed went without a new packet of the peer while it was being fed, whether
## the last drop came while the peer was parked, and whether a silence open at the park's end was waited out.
var _longest_silence := 0.0
var _dropped_parked := false
var _waited_out := false
var _waits := 0
var _stall_step := -1
var _stall_wait := STALL_WAIT_SECONDS
var _stall_until_ms := 0


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--stall-step="):
			_stall_step = argument.trim_prefix("--stall-step=").to_int()
		elif argument.begins_with("--stall-wait="):
			_stall_wait = argument.trim_prefix("--stall-wait=").to_float()
	_viewer = _new_client(VIEWER)
	_peer = _new_client(PEER)
	# The viewer's body: the scene's own body cubes, with this script moving the person.
	_puppet = Puppet.new()
	_viewer.set_person(_puppet)
	_puppet.position = Vector3.ZERO
	_phase_started_ms = Time.get_ticks_msec()
	_last_frame_ms = _phase_started_ms


func _new_client(p_player: int) -> Node:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	root.add_child(viewport)
	var scene: Node = (load(SCENE_PATH) as PackedScene).instantiate()
	viewport.add_child(scene)
	scene.set("player", p_player)
	scene.set("wear_avatar", false)
	return scene


func _seconds_in_phase() -> float:
	return (Time.get_ticks_msec() - _phase_started_ms) / 1000.0


func _enter(p_phase: String) -> void:
	_phase = p_phase
	_phase_started_ms = Time.get_ticks_msec()


func _pose_viewer() -> void:
	var wiggle := Vector3(sin(Time.get_ticks_msec() / 300.0), 0.0, cos(Time.get_ticks_msec() / 300.0)) * 0.03
	var poses: Array[Vector3] = [HEAD + wiggle, HEAD + HAND_OFFSETS[0] + Vector3(_hand_reach, 0.0, 0.0) + wiggle,
			HEAD + HAND_OFFSETS[1] + wiggle]
	for index in 3:
		_puppet.poses[index] = Transform3D(Basis.IDENTITY, poses[index])


func _pose_peer() -> void:
	if _peer.held == null:
		return
	# A parked cube keeps circling a little, so that it stays awake and is fed.
	var phase := Time.get_ticks_msec() / 250.0
	_peer.held.hand = HEAD + Vector3(_peer_distance + 0.05 * cos(phase), 0.0, 0.05 * sin(phase))


func _process(_delta: float) -> bool:
	var now := Time.get_ticks_msec()
	var frame_seconds := (now - _last_frame_ms) / 1000.0
	if _stall_until_ms != 0 and now >= _stall_until_ms and _viewer.transport.deaf:
		_viewer.transport.deaf = false
	_last_frame_ms = now
	_pose_viewer()
	_pose_peer()
	match _phase:
		"connect":
			if not _peer.cube_nodes().is_empty() and not _viewer.cube_nodes().is_empty():
				_grab_for_peer()
			elif _seconds_in_phase() > 20.0:
				return _finish(["the clients did not connect"])
		"commit":
			var body_held := 0
			for part in _viewer.body.parts:
				if part.hold.committed:
					body_held += 1
			if _peer.held != null and _peer.held.committed and body_held == 3:
				_enter("settle")
			elif _seconds_in_phase() > 10.0:
				return _finish(["the holds were not committed (peer %s, body %d of 3)" % [_peer.held != null, body_held]])
		"settle":
			# The peer starts beside the viewer, where it is fed.
			_watch_feed(now)
			if _seconds_in_phase() > 3.0:
				if not _fed:
					return _finish(["the peer beside the viewer is not fed"])
				_next_step()
		"walk":
			_watch_feed(now)
			# The authority carries a held cube toward the hand at its own pace, which changes with its tick rate: the
			# step ends when the cubes are fed back from where they were asked to go, not after a time.
			_peer_distance = STEPS[_step][1]
			_hand_reach = STEPS[_step][2]
			var peer_cube: Dictionary = _peer.feed.cubes.get(_peer_key, {})
			var peer_at := INF if peer_cube.is_empty() else EntityPacket.position_metres(peer_cube.position_micrometres).distance_to(HEAD)
			var hand_at := _fed_place("7777:15").x - (HEAD.x + HAND_OFFSETS[0].x)
			if absf(peer_at - _peer_distance) < ARRIVED_METRES and absf(hand_at - _hand_reach) < ARRIVED_METRES:
				_enter("park")
			elif _seconds_in_phase() > STEP_SECONDS_MOST:
				return _finish(["step %d: the cubes did not arrive in %.0f s (peer at %.1f of %.1f m, hand at %.1f of %.1f m)" % [_step,
						STEP_SECONDS_MOST, peer_at, _peer_distance, hand_at, _hand_reach]])
		"park":
			_watch_feed(now)
			if _step == _stall_step and _stall_until_ms == 0 and _seconds_in_phase() >= STEPS[_step][3] - MADE_STALL_BEFORE_END_SECONDS:
				_stall_until_ms = now + int(MADE_STALL_SECONDS * 1000.0)
				_viewer.transport.deaf = true
			_parked_seconds += frame_seconds
			if _fed:
				_fed_while_parked += frame_seconds
			# A silence under way when the park is over: the feed has dropped the parked peer, or was feeding it and has
			# been quiet for longer than packets are ever apart.
			var open_silence: bool = (not _fed and not _changes.is_empty() and not _changes[_changes.size() - 1][0] and _dropped_parked) \
					or (_fed and _stall_wait > 0.0 and (now - _last_fed_ms) / 1000.0 > QUIET_SECONDS)
			if _seconds_in_phase() >= STEPS[_step][3] and open_silence and _seconds_in_phase() < STEPS[_step][3] + _stall_wait:
				_waited_out = true
			elif _seconds_in_phase() >= STEPS[_step][3]:
				_report_step()
				if _step + 1 >= STEPS.size():
					_peer.call("_release")
					return _finish(_problems)
				_next_step()
	return false


func _grab_for_peer() -> void:
	# The free cube nearest the camera, as a pointer would press on it.
	var camera: Camera3D = _peer.get_node("Camera")
	var best_key := ""
	var best_distance := 8.0
	for cube_key: String in _peer.feed.cubes:
		var cube: Dictionary = _peer.feed.cubes[cube_key]
		var distance := camera.global_position.distance_to((_peer.cube_nodes()[cube_key] as Node3D).global_position)
		if cube.owner == 0 and cube.gid < 14 and distance < best_distance:
			best_distance = distance
			best_key = cube_key
	if not best_key.is_empty():
		_peer.call("_grab_at", camera.unproject_position((_peer.cube_nodes()[best_key] as Node3D).global_position))
	if _peer.held != null:
		_peer_key = "%d:%d" % [_peer.held.zone, _peer.held.gid]
		_enter("commit")
	elif _seconds_in_phase() > 20.0:
		_finish(["no free cube within 8 m of the camera for the peer to grab (restart the desk: live_desk_stop.sh, live_desk_start.sh)"])


func _fed_place(p_cube_key: String) -> Vector3:
	var cube: Dictionary = _viewer.feed.cubes.get(p_cube_key, {})
	return Vector3.ZERO if cube.is_empty() else EntityPacket.position_metres(cube.position_micrometres)


## Whether the viewer's feed still carries the peer's cube: its commit counter moved within FED_SILENCE_SECONDS.
func _watch_feed(p_now: int) -> void:
	var cube: Dictionary = _viewer.feed.cubes.get(_peer_key, {})
	if not cube.is_empty() and cube.hlc != _last_hlc:
		_last_hlc = cube.hlc
		_last_fed_ms = p_now
	if _fed and not cube.is_empty():
		_longest_silence = maxf(_longest_silence, (p_now - _last_fed_ms) / 1000.0)
	var fed := (p_now - _last_fed_ms) / 1000.0 < FED_SILENCE_SECONDS
	if fed != _fed:
		_fed = fed
		if not fed:
			_dropped_parked = _phase == "park"
		# Where the viewer was last fed the peer's cube, and its own left hand's.
		_changes.append([fed, _fed_place(_peer_key), _fed_place("7777:15")])


func _next_step() -> void:
	_step += 1
	_from_distance = _peer_distance
	_from_reach = _hand_reach
	_changes.clear()
	_fed_while_parked = 0.0
	_longest_silence = 0.0
	_dropped_parked = false
	_waited_out = false
	_parked_seconds = 0.0
	_enter("walk")


func _expect(p_condition: bool, p_what: String) -> void:
	if not p_condition:
		_problems.append("step %d: %s" % [_step, p_what])


func _report_step() -> void:
	# A silence that ends where it began is the feed stalling, not the halo dropping the peer: counted apart.
	var stalls := 0
	var index := 0
	while index + 1 < _changes.size():
		# ... or that begins with the peer well inside where the halo takes a peer in: the halo keeps a peer to
		# KEEP_METRES, so it did not drop that one.
		if not _changes[index][0] and _changes[index + 1][0] and ((_changes[index][1] as Vector3).distance_to(_changes[index + 1][1]) < STALL_METRES \
				or (_stall_wait > 0.0 and (_changes[index][1] as Vector3).distance_to(HEAD) < ENTER_METRES - TOLERANCE_METRES)):
			_changes.remove_at(index)
			_changes.remove_at(index)
			stalls += 1
		else:
			index += 1
	_stalls += stalls
	if _waited_out:
		_waits += 1
	var texts := PackedStringArray()
	for change: Array in _changes:
		texts.append("%s with the peer %.1f m from the head, %.1f m from the left hand" % [
				"fed" if change[0] else "dropped", (change[1] as Vector3).distance_to(HEAD), (change[1] as Vector3).distance_to(change[2])])
	var fed_cube: Dictionary = _viewer.feed.cubes.get(_peer_key, {})
	var fed_metres := -1.0 if fed_cube.is_empty() else EntityPacket.position_metres(fed_cube.position_micrometres).distance_to(HEAD)
	var body_held := 0
	for part in _viewer.body.parts:
		if part.hold.committed:
			body_held += 1
	print("VISIBILITY step %d (%s): %s; fed %.1f of %.1f s parked; longest silence while fed %.2f s, %d stalls%s" % [_step, STEPS[_step][0],
			"; ".join(texts) if not texts.is_empty() else "no change", _fed_while_parked, _parked_seconds, _longest_silence, stalls,
			", one of them open at the park's end and waited out" if _waited_out else ""])
	print("VISIBILITY   at its end the peer is asked to be at %.1f m, the viewer was last fed it at %.1f m, the viewer holds %d body cubes; its left hand was last fed at %.1f m from its head, %.1f m from where the peer is asked to be" % [
			_peer_distance, fed_metres, body_held, _fed_place("7777:15").distance_to(HEAD),
			_fed_place("7777:15").distance_to(HEAD + Vector3(_peer_distance, 0.0, 0.0))])
	match _step:
		0:
			_expect(_changes.size() == 1 and not _changes[0][0] and absf((_changes[0][1] as Vector3).distance_to(HEAD) - KEEP_METRES) <= TOLERANCE_METRES,
					"the peer was not dropped once, at %.0f m" % KEEP_METRES)
		1:
			_expect(_changes.is_empty() and _fed_while_parked == 0.0, "a peer at 51 m that was not seen before is fed")
		2:
			_expect(_changes.size() == 1 and _changes[0][0] and absf((_changes[0][1] as Vector3).distance_to(HEAD) - ENTER_METRES) <= TOLERANCE_METRES,
					"the peer did not come in once, at %.0f m" % ENTER_METRES)
		3:
			_expect(_changes.is_empty() and _fed_while_parked >= _parked_seconds - 0.5 - stalls * (FED_SILENCE_SECONDS + STALL_WAIT_SECONDS),
					"a peer at 51 m that was seen before is not kept")
		4:
			_expect(_changes.size() == 1 and not _changes[0][0] and _fed_while_parked == 0.0, "the peer at 56 m is fed")


func _finish(p_problems: PackedStringArray) -> bool:
	if p_problems.is_empty():
		print("VISIBILITY_PASS the feed dropped and regained the peer at the halo's distances; the feed stalled %d times for more than %.2f s, %d of them across the end of a step" % [_stalls, FED_SILENCE_SECONDS, _waits])
	else:
		print("VISIBILITY_FAIL %s" % "; ".join(p_problems))
	quit(0 if p_problems.is_empty() else 1)
	return true

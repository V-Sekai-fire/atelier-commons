# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## The authoritative STATE feed: the latest pose of every cube, keyed by (island zone, gid) because gids
## repeat across islands. Datagrams are routed as hidama's net/transport.mjs routes them: by exact size,
## then by class. Poses are drawn as received; the page's Makima dead reckoning is not ported yet.

const EntityPacket := preload("entity_packet.gd")

const HISTORY_SIZE := 32
const MotionPredict := preload("motion_predict.gd")
const JitterBuffer := preload("jitter_buffer.gd")
const PlayerFeed := preload("player_feed.gd")
const VELOCITY_SUBSTEP_HZ := EntityPacket.VELOCITY_SUBSTEP_HZ
## Dead reckoning covers the gap between samples, not a missing authority: no farther than this many substeps (a quarter of a
## second) past the newest.
const DEAD_RECKONING_SUBSTEPS_MOST := 16
## The correction after dead reckoning runs out over this long, and a correction larger than this is made at once.
## Both provisional.
const BLEND_SECONDS := 0.2
const BLEND_MOST_METRES := 0.5

## "zone:gid" -> {zone, gid, position_micrometres, rotation_codes, owner, tick, hlc}
var cubes := {}
## "zone:gid" -> the last HISTORY_SIZE poses of a cube a player holds, oldest first: [arrival usec, Vector3, Quaternion].
## A held cube's packets carry no tick (it is 0) and arrive unevenly, so they are drawn a short time behind the
## newest one, between the two around that time (smoothed_pose).
var history := {}
var last_heartbeat := {}
## When the last heartbeat arrived whose tick was later than the one before it.
var heartbeat_advanced_usec := 0
## zone -> the newest tick its heartbeats have stated, and whether the newest heartbeat stated that the island's time
## has stopped: it repeated the tick of the one before. The heartbeat is to carry a time scale
## (layers/vsekaiCommons/design/commands.md, Commands to come); until it does, a repeated tick is how it says so.
## Late or lost packets say nothing about the authority's time: a body past its newest sample is dead-reckoned to
## the horizon and held there.
var _heartbeat_tick := {}
## zone -> the epoch of the newest heartbeat: it rises when another holder takes the island.
var _heartbeat_epoch := {}
var time_stopped := {}
## Heartbeats taken, and those of them that repeated a tick.
var heartbeats_taken := 0
var heartbeats_repeated := 0
## Zero or more: the earlier rule, under which a body also stopped once no heartbeat with a later tick had come for
## this long. A control: an ordinary gap in arrivals froze bodies under it.
var silence_stops_seconds := -1.0
## Off, a body past its newest sample holds that pose: what the drawing was before dead reckoning.
var dead_reckoning := true
## Off, a body goes straight to the true place when a packet comes after dead reckoning: a control.
var blend_corrections := true
## view and cube key -> {reckoning, newest, drawn, drawn_usec, velocity, offset, offset_usec}: what smoothed_pose last gave a caller, so that it
## can join on. A caller that draws one cube more than one way names each way as a view.
var _views := {}
## How far behind its newest packet a held cube is drawn, from the waits between its packets.
var buffer := JitterBuffer.new()
## The people the authority sends (player_feed.gd). Their histories are in `history` too, by zone, player and part.
var players := PlayerFeed.new()
## cube key -> [newest sample's arrival, whole lag, displacement at it, displacement a tick later], in metres.
var _reckoned := {}
var _arrival_usec := 0


static func key(p_zone: int, p_gid: int) -> String:
	return "%d:%d" % [p_zone, p_gid]


## p_at_usec: when the datagram arrived; the clock, unless a check plays packets at times of its own.
func receive_datagram(p_bytes: PackedByteArray, p_at_usec := -1) -> void:
	_arrival_usec = Time.get_ticks_usec() if p_at_usec < 0 else p_at_usec
	match p_bytes.size():
		EntityPacket.SIZE:
			_receive_packet(p_bytes)
		EntityPacket.REPLY_SIZE:
			pass # grab replies come with grab and drag
		_:
			pass # no other size is on the wire


func _receive_packet(p_bytes: PackedByteArray) -> void:
	match EntityPacket.class_of(p_bytes.decode_u32(EntityPacket.OFFSET_CLASS_OWNER)):
		EntityPacket.CLASS_UNLISTED:
			pass
		EntityPacket.CLASS_COMMAND:
			# A command reuses the pose bytes as data; of the commands only the heartbeat is read.
			var heartbeat := EntityPacket.decode_island_heartbeat(p_bytes)
			if not heartbeat.is_empty():
				if last_heartbeat.is_empty() or EntityPacket.unsigned_less(last_heartbeat.tick, heartbeat.tick):
					heartbeat_advanced_usec = _arrival_usec
				last_heartbeat = heartbeat
				heartbeats_taken += 1
				if EntityPacket.unsigned_less(_heartbeat_epoch.get(heartbeat.zone, heartbeat.epoch), heartbeat.epoch):
					players.forget_zone(self, heartbeat.zone)
				_heartbeat_epoch[heartbeat.zone] = heartbeat.epoch
				players.note_heartbeat(self, heartbeat.zone, heartbeat.tick)
				var stated: int = _heartbeat_tick.get(heartbeat.zone, -1)
				if not _heartbeat_tick.has(heartbeat.zone) or EntityPacket.unsigned_less(stated, heartbeat.tick):
					_heartbeat_tick[heartbeat.zone] = heartbeat.tick
					time_stopped[heartbeat.zone] = false
				elif stated == heartbeat.tick:
					time_stopped[heartbeat.zone] = true
					heartbeats_repeated += 1
				# A tick behind the newest is a datagram out of order and says nothing.
		EntityPacket.CLASS_AVATAR, EntityPacket.CLASS_TRACKED_PART:
			players.receive(self, p_bytes, _arrival_usec)
		_:
			_receive_state(p_bytes)


func _receive_state(p_bytes: PackedByteArray) -> void:
	var packet := EntityPacket.decode(p_bytes)
	if packet.gid == 0:
		return # gid 0 names no cube
	var prop := EntityPacket.decode_prop_payload(p_bytes)
	var tick: int = prop.get("tick", 0)
	var cube_key := key(packet.sub_index, packet.gid)
	var known: Dictionary = cubes.get(cube_key, {})
	# Datagrams reorder: a frame strictly behind the newest island tick taken for this cube is stale.
	if not known.is_empty() and EntityPacket.unsigned_less(tick, known.tick):
		return
	# A held cube carries no tick; its hlc counts the authority's commits on it, so a held packet behind the newest
	# one is a reordered datagram.
	if EntityPacket.owner_of(packet.class_owner) != 0 and _is_stale(known, packet):
		return
	cubes[cube_key] = {
		zone = packet.sub_index,
		gid = packet.gid,
		position_micrometres = packet.position_micrometres,
		rotation_codes = packet.rotation_codes,
		owner = EntityPacket.owner_of(packet.class_owner),
		tick = tick,
		hlc = packet.hlc,
	}
	if EntityPacket.owner_of(packet.class_owner) == 0:
		history.erase(cube_key)
		return
	var poses: Array = history.get(cube_key, [])
	if not poses.is_empty():
		buffer.note_wait((_arrival_usec - poses[poses.size() - 1][0]) / 1e6)
	poses.append([_arrival_usec, EntityPacket.position_metres(packet.position_micrometres),
			EntityPacket.rotation_basis(packet.rotation_codes).get_rotation_quaternion(), packet.velocity_codes])
	if poses.size() > HISTORY_SIZE:
		poses.pop_front()
	history[cube_key] = poses


func _is_stale(p_known: Dictionary, p_packet: Dictionary) -> bool:
	return not p_known.is_empty() and p_known.owner != 0 and EntityPacket.unsigned_less(p_packet.hlc, p_known.hlc)


## A held cube's pose p_delay_seconds before p_now_usec: between the two packets around that time, and the oldest
## kept before them. Past the newest packet it is dead-reckoned from that packet's velocity codes
## (_reckoned_metres), for a short while and only while the authority's time runs. null for a cube nobody holds.
## p_view names the caller's drawing of this cube, for the blend below.
func smoothed_pose(p_cube_key: String, p_now_usec: int, p_delay_seconds: float, p_view := "") -> Variant:
	var poses: Array = history.get(p_cube_key, [])
	if poses.is_empty():
		_views.erase(p_view + p_cube_key)
		return null
	var pose := _pose_at(p_cube_key, poses, p_now_usec, p_delay_seconds)
	if not blend_corrections:
		return pose
	# When a packet comes after a spell of dead reckoning the true place is not the reckoned one. The body is not
	# thrown across the difference: it keeps the difference as an offset that runs out over BLEND_SECONDS.
	var newest: int = poses[poses.size() - 1][0]
	var reckoning := newest <= p_now_usec - int(p_delay_seconds * 1e6)
	var view: Dictionary = _views.get(p_view + p_cube_key, {})
	if view.is_empty():
		view = { reckoning = reckoning, newest = newest, drawn = pose.origin, drawn_usec = p_now_usec, velocity = Vector3.ZERO,
				offset = Vector3.ZERO, offset_usec = 0 }
		_views[p_view + p_cube_key] = view
	if view.reckoning and newest != view.newest:
		# The difference is taken from where the body would be now had it gone on as it was going, not from where it
		# was last drawn: taken from there, the body stood still for the frame the packet came in.
		var offset: Vector3 = (view.drawn as Vector3) + (view.velocity as Vector3) * float(p_now_usec - int(view.drawn_usec)) - pose.origin
		view.offset = offset if offset.length() <= BLEND_MOST_METRES else Vector3.ZERO
		view.offset_usec = p_now_usec
	var left := 1.0 - (p_now_usec - int(view.offset_usec)) / (BLEND_SECONDS * 1e6)
	if left > 0.0:
		pose.origin += (view.offset as Vector3) * left
	view.reckoning = reckoning
	view.newest = newest
	if p_now_usec > int(view.drawn_usec):
		view.velocity = (pose.origin - (view.drawn as Vector3)) / float(p_now_usec - int(view.drawn_usec))
		view.drawn_usec = p_now_usec
	view.drawn = pose.origin
	return pose


func _pose_at(p_cube_key: String, p_poses: Array, p_now_usec: int, p_delay_seconds: float) -> Transform3D:
	var at := p_now_usec - int(p_delay_seconds * 1e6)
	var after := p_poses.size() - 1
	while after > 0 and p_poses[after - 1][0] > at:
		after -= 1
	var to: Array = p_poses[after]
	if to[0] <= at and after == p_poses.size() - 1:
		return Transform3D(Basis(to[2] as Quaternion), (to[1] as Vector3) + _reckoned_metres(p_cube_key, p_poses, at, p_now_usec))
	if after == 0 or to[0] <= at:
		return Transform3D(Basis(to[2] as Quaternion), to[1])
	var from: Array = p_poses[after - 1]
	var weight := clampf(float(at - from[0]) / float(to[0] - from[0]), 0.0, 1.0)
	return Transform3D(Basis((from[2] as Quaternion).slerp(to[2], weight)), (from[1] as Vector3).lerp(to[1], weight))


## How far a body has gone since its newest sample, by the contract's dead reckoning from its last three velocity
## codes (motion_predict.gd): nothing at the sample itself, so it joins the interpolation with no jump; a straight
## line between whole ticks; no farther than DEAD_RECKONING_SUBSTEPS_MOST, where it is held; and nothing once a
## heartbeat has stated that the island's time has stopped.
func _reckoned_metres(p_cube_key: String, p_poses: Array, p_at_usec: int, p_now_usec: int) -> Vector3:
	if not dead_reckoning or time_stopped.get(int(p_cube_key.get_slice(":", 0)), false):
		return Vector3.ZERO
	if silence_stops_seconds >= 0.0 and (p_now_usec - heartbeat_advanced_usec) > int(silence_stops_seconds * 1e6):
		return Vector3.ZERO
	var newest: Array = p_poses[p_poses.size() - 1]
	var ticks := minf((p_at_usec - newest[0]) * VELOCITY_SUBSTEP_HZ / 1e6, DEAD_RECKONING_SUBSTEPS_MOST)
	var whole := int(ticks)
	var cached: Array = _reckoned.get(p_cube_key, [])
	if cached.is_empty() or cached[0] != newest[0] or cached[1] != whole:
		var previous: Array = p_poses[maxi(p_poses.size() - 2, 0)]
		var before_previous: Array = p_poses[maxi(p_poses.size() - 3, 0)]
		var at_whole := Vector3.ZERO
		var a_tick_later := Vector3.ZERO
		for axis in 3:
			var code: int = newest[3][axis]
			at_whole[axis] = MotionPredict.displacement_micrometres(before_previous[3][axis], previous[3][axis], code, code, whole) / 1e6
			a_tick_later[axis] = MotionPredict.displacement_micrometres(before_previous[3][axis], previous[3][axis], code, code,
					mini(whole + 1, DEAD_RECKONING_SUBSTEPS_MOST)) / 1e6
		cached = [newest[0], whole, at_whole, a_tick_later]
		_reckoned[p_cube_key] = cached
	return (cached[2] as Vector3).lerp(cached[3], ticks - whole)


## After a reconnect the island's ticks may have started again, so every cube takes its next frame.
func forget_ticks() -> void:
	for cube: Dictionary in cubes.values():
		cube.tick = 0
		cube.hlc = 0
	players.forget(self)
	history.clear()
	_heartbeat_epoch.clear()
	_views.clear()
	_heartbeat_tick.clear()
	time_stopped.clear()

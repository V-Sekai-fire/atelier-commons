# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The drawing of another player's held cube against a reference oracle, with no server and no clock: packets are
## played into the feed at scripted times, so the verdict is the same on a loaded desk. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/drawing_oracle_test.gd
## The oracle: at every frame the drawn pose equals the straight line between the two accepted packets around
## (frame time - DELAY), the newest accepted pose after them, and nothing for a cube nobody holds; position to
## TOLERANCE_MICROMETRES. Eight seeds are eight situations. Each planted defect must be caught on all eight, or the
## check sees nothing: no buffer, drawing ahead of the newest packet, and a stale packet accepted.

const CubeFeed := preload("res://cube_sandbox/cube_feed.gd")
const EntityPacket := preload("res://cube_sandbox/entity_packet.gd")
const DELAY_SECONDS := 0.125
const TOLERANCE_MICROMETRES := 2.0
const FRAME_USEC := 16667
const ZONE := 7777
const GID := 5
const PEER := 101
const SITUATIONS: Array[String] = ["even packets", "uneven arrival", "one packet in five lost", "a burst of late packets",
		"the peer stops sending", "release and grab again", "a late joiner", "a fast peer"]


## Accepts a packet behind the newest one: the planted stale-packet defect.
class StaleFeed extends CubeFeed:
	func _is_stale(_known: Dictionary, _packet: Dictionary) -> bool:
		return false


## Where the peer's hand is, in micrometres, p_usec into the run.
static func _reference(p_usec: int, p_speed: float) -> Array[int]:
	var seconds := p_usec / 1e6
	return [roundi(sin(seconds * p_speed) * 400000.0), roundi(1000000.0 + cos(seconds * 0.7 * p_speed) * 150000.0),
			roundi(cos(seconds * p_speed) * 400000.0)]


static func _earlier(p_left: Array, p_right: Array) -> bool:
	return p_left[0] < p_right[0] or (p_left[0] == p_right[0] and p_left[1] < p_right[1])


## One situation's datagrams: [arrival usec, sent order (the hlc), owner], in arrival order. Every situation has one
## datagram that arrives after a newer one, and ends with a second of silence.
static func _schedule(p_seed: int) -> Array:
	var random := RandomNumberGenerator.new()
	random.seed = 1000 + p_seed
	var packets: Array = []
	var count := 120
	for index in count:
		var at := index * 33333
		var owner := PEER
		match p_seed:
			1:
				at += random.randi_range(0, 50000)
			2:
				if index % 5 == 4:
					continue
			3:
				if index >= 40 and index < 46:
					at = 46 * 33333 + (index - 40) * 500
			4:
				if index >= 60:
					continue
			5:
				if index >= 50 and index < 70:
					owner = 0
			6:
				if index < 45:
					continue
		packets.append([at, index + 1, owner])
	# The reordered datagram: an earlier one delivered again, late.
	var late: Array = packets[20].duplicate()
	late[0] = packets[26][0] + 100
	packets.append(late)
	packets.sort_custom(_earlier)
	return packets


static func _datagram(p_packet: Array, p_speed: float) -> PackedByteArray:
	# The pose is the hand's at the time the packet was sent, whenever it arrives.
	return EntityPacket.encode({
		gid = GID, position_micrometres = _reference((p_packet[1] - 1) * 33333, p_speed), velocity_codes = [0, 0, 0],
		acceleration_codes = [0, 0, 0], hlc = p_packet[1], rotation_codes = [0, 0, (p_packet[1] * 37) % 20000],
		class_owner = (EntityPacket.CLASS_PROP << 24) | p_packet[2], sub_index = ZONE,
	})


## The oracle, written apart from the feed: the accepted packets so far, then the line between the two around p_at.
static func _oracle(p_accepted: Array, p_at: int) -> Variant:
	if p_accepted.is_empty():
		return null
	var after := 0
	while after < p_accepted.size() and p_accepted[after][0] <= p_at:
		after += 1
	if after == 0:
		return p_accepted[0][1]
	if after == p_accepted.size():
		return p_accepted[after - 1][1]
	var from: Array = p_accepted[after - 1]
	var to: Array = p_accepted[after]
	return (from[1] as Vector3).lerp(to[1], float(p_at - from[0]) / float(to[0] - from[0]))


## The frames of one situation on which the drawing differs from the oracle. p_defect: "", "no buffer", "ahead"
## or "stale".
func _differences(p_seed: int, p_defect: String) -> int:
	var feed: RefCounted = StaleFeed.new() if p_defect == "stale" else CubeFeed.new()
	# The oracle is of the pose between and past packets; the blend of a correction has its own check
	# (dead_reckoning_test.gd).
	feed.blend_corrections = false
	var speed := 6.0 if p_seed == 7 else 1.5
	var packets := _schedule(p_seed)
	var cube_key: String = CubeFeed.key(ZONE, GID)
	var accepted: Array = []
	var newest_order := 0
	var next := 0
	var differences := 0
	var end: int = packets[packets.size() - 1][0] + 1000000
	var now := 0
	while now <= end:
		while next < packets.size() and packets[next][0] <= now:
			var packet: Array = packets[next]
			next += 1
			feed.receive_datagram(_datagram(packet, speed), packet[0])
			if packet[2] == 0:
				accepted.clear()
				newest_order = packet[1]
			elif accepted.is_empty() or packet[1] >= newest_order:
				accepted.append([packet[0], EntityPacket.position_metres(_reference((packet[1] - 1) * 33333, speed))])
				newest_order = packet[1]
		var at := now - int(DELAY_SECONDS * 1e6)
		var wanted: Variant = _oracle(accepted, at)
		var drawn: Variant = null
		var pose: Variant = feed.smoothed_pose(cube_key, now, DELAY_SECONDS)
		if pose != null:
			drawn = (pose as Transform3D).origin
			var history: Array = feed.history[cube_key]
			if p_defect == "no buffer":
				drawn = history[history.size() - 1][1]
			elif p_defect == "ahead" and history.size() >= 2:
				# Runs on along the last two packets for as long as none comes.
				var from: Array = history[history.size() - 2]
				var to: Array = history[history.size() - 1]
				if now > to[0] and to[0] > from[0]:
					drawn = (to[1] as Vector3) + ((to[1] as Vector3) - from[1]) * (float(now - to[0]) / float(to[0] - from[0]))
		if (wanted == null) != (drawn == null):
			differences += 1
		elif wanted != null and (wanted as Vector3).distance_to(drawn) * 1e6 > TOLERANCE_MICROMETRES:
			differences += 1
		now += FRAME_USEC
	return differences


func _initialize() -> void:
	var agree := 0
	for seed_index in SITUATIONS.size():
		var differences := _differences(seed_index, "")
		print("DRAWING_ORACLE seed %d (%s): %d frames differ" % [seed_index, SITUATIONS[seed_index], differences])
		if differences == 0:
			agree += 1
	var calibrated := true
	for defect: String in ["no buffer", "ahead", "stale"]:
		var caught := 0
		for seed_index in SITUATIONS.size():
			if _differences(seed_index, defect) > 0:
				caught += 1
		print("DRAWING_ORACLE planted \"%s\": caught on %d of %d" % [defect, caught, SITUATIONS.size()])
		calibrated = calibrated and caught == SITUATIONS.size()
	var passed := agree == SITUATIONS.size() and calibrated
	print("%s %d of %d situations agree with the oracle to %.0f micrometres at a delay of %.0f ms%s" % [
			"DRAWING_ORACLE_PASS" if passed else "DRAWING_ORACLE_FAIL", agree, SITUATIONS.size(), TOLERANCE_MICROMETRES,
			DELAY_SECONDS * 1000.0, "" if calibrated else "; NOT CALIBRATED: a planted defect went unseen"])
	quit(0 if passed else 1)

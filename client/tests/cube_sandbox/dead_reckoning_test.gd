# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Dead reckoning in the feed, with no server and no clock. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/dead_reckoning_test.gd
## A peer's cube moves at a steady velocity code and then its packets stop. With the authority's heartbeat still
## coming, the drawn cube goes on from its newest sample by exactly the contract's displacement at every whole
## tick, starts from the sample itself (no jump from the interpolation), and goes no farther than the feed's most.
## Packets and heartbeats that are merely late say nothing about the authority's time: through a gap of 400 ms in
## every arrival the cube goes on to the horizon and is held there. A heartbeat that repeats its tick states that
## the island's time has stopped, and the cube is back at its newest sample at once; another island's heartbeat does
## not stop this one, and a later tick starts it again. Controls: dead reckoning off holds the last pose and must
## fail the first of these; the earlier rule, which stopped bodies after 0.25 s without a heartbeat, must fail the
## gap.

const CubeFeed := preload("res://cube_sandbox/cube_feed.gd")
const EntityPacket := preload("res://cube_sandbox/entity_packet.gd")
const MotionPredict := preload("res://cube_sandbox/motion_predict.gd")
const ZONE := 7777
const GID := 5
const PEER := 101
## The peer's speed as a velocity code, and the same in micrometres a tick.
const CODE := 2000
const TOLERANCE_MICROMETRES := 2.0
const TICK_USEC := 15625
const PACKETS := 12
## A correction of 20 mm over BLEND_SECONDS takes 1.7 mm off a step at 60 frames a second.
const BLEND_STEP_MOST_MICROMETRES := 2000.0


static func _datagram(p_index: int) -> PackedByteArray:
	var each_tick := roundi(CODE * 500000.0 / 32767.0)
	return EntityPacket.encode({
		gid = GID, position_micrometres = [p_index * each_tick, 1000000, 0], velocity_codes = [CODE, 0, 0],
		acceleration_codes = [0, 0, 0], hlc = p_index + 1, rotation_codes = [0, 0, 0],
		class_owner = (EntityPacket.CLASS_PROP << 24) | PEER, sub_index = ZONE,
	})


## An island's heartbeat stating p_tick.
static func _heartbeat(p_zone: int, p_tick: int) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(EntityPacket.SIZE)
	bytes.encode_u32(EntityPacket.OFFSET_CLASS_OWNER, EntityPacket.CLASS_COMMAND << 24)
	bytes.encode_u32(EntityPacket.OFFSET_SUB_INDEX, EntityPacket.HEARTBEAT_SUB_INDEX)
	bytes.encode_u32(EntityPacket.HEARTBEAT_OFFSET_ZONE, p_zone)
	bytes.encode_u64(EntityPacket.HEARTBEAT_OFFSET_TICK, p_tick)
	return bytes


## How far past its newest sample the cube is drawn p_ticks after it, in micrometres.
static func _gone(p_feed: RefCounted, p_newest: int, p_ticks: int) -> float:
	var pose: Variant = p_feed.smoothed_pose(CubeFeed.key(ZONE, GID), p_newest + p_ticks * TICK_USEC, 0.0)
	return (pose as Transform3D).origin.x * 1e6 - (PACKETS - 1) * roundi(CODE * 500000.0 / 32767.0)


## A feed that has taken PACKETS packets a tick apart, the last at the time returned.
static func _fed(p_feed: RefCounted) -> int:
	for index in PACKETS:
		p_feed.receive_datagram(_datagram(index), 1000000 + index * TICK_USEC)
	return 1000000 + (PACKETS - 1) * TICK_USEC


## The differences, in micrometres, between the drawn cube and the contract's dead reckoning at each whole tick
## past the newest sample: [the worst while reckoning, how far it had gone at the last tick asked].
static func _worst(p_feed: RefCounted, p_heartbeats: bool, p_ticks: int) -> Array[float]:
	var newest := _fed(p_feed)
	var last_x := (PACKETS - 1) * roundi(CODE * 500000.0 / 32767.0)
	var cube_key: String = CubeFeed.key(ZONE, GID)
	var worst := 0.0
	var gone := 0.0
	for tick in range(0, p_ticks + 1):
		var now := newest + tick * TICK_USEC
		if p_heartbeats:
			p_feed.receive_datagram(_heartbeat(ZONE, 100 + tick), now)
		var pose: Variant = p_feed.smoothed_pose(cube_key, now, 0.0)
		var drawn := (pose as Transform3D).origin.x * 1e6
		var lag := mini(tick, CubeFeed.DEAD_RECKONING_SUBSTEPS_MOST)
		worst = maxf(worst, absf(drawn - (last_x + MotionPredict.displacement_micrometres(CODE, CODE, CODE, CODE, lag))))
		gone = drawn - last_x
	return [worst, gone]


## After six substeps of dead reckoning a packet says the cube is 20 mm behind where it was reckoned to be, and
## going as fast as before. Drawn every 60th of a second for the BLEND_SECONDS after: [the most a step between
## frames differs from the cube's own step, how far the cube is from the true place when the blend is over],
## micrometres.
static func _correction_steps(p_blend: bool) -> Array[float]:
	var feed: RefCounted = CubeFeed.new()
	feed.blend_corrections = p_blend
	var newest := _fed(feed)
	var cube_key: String = CubeFeed.key(ZONE, GID)
	var frame := 16667
	var own_step := CODE * 500000.0 / 32767.0 * frame / TICK_USEC
	var now := newest
	var last: float = (feed.smoothed_pose(cube_key, now, 0.0) as Transform3D).origin.x * 1e6
	var most := 0.0
	var arrived_at := 0
	var true_at_arrival := 0.0
	for index in 20:
		now += frame
		if arrived_at == 0 and now >= newest + 6 * TICK_USEC:
			arrived_at = now
			true_at_arrival = (feed.smoothed_pose(cube_key, now, 0.0, "true") as Transform3D).origin.x * 1e6 - 20000.0
			feed.receive_datagram(EntityPacket.encode({
				gid = GID, position_micrometres = [roundi(true_at_arrival), 1000000, 0], velocity_codes = [CODE, 0, 0],
				acceleration_codes = [0, 0, 0], hlc = PACKETS + 1, rotation_codes = [0, 0, 0],
				class_owner = (EntityPacket.CLASS_PROP << 24) | PEER, sub_index = ZONE,
			}), now)
		var drawn: float = (feed.smoothed_pose(cube_key, now, 0.0) as Transform3D).origin.x * 1e6
		if arrived_at != 0:
			most = maxf(most, absf(drawn - last - own_step))
		last = drawn
		if arrived_at != 0 and now - arrived_at >= int(CubeFeed.BLEND_SECONDS * 1e6):
			break
	var true_now := true_at_arrival + CODE * 500000.0 / 32767.0 * (now - arrived_at) / TICK_USEC
	return [most, last - true_now]


func _initialize() -> void:
	var problems := PackedStringArray()
	var reckoned := _worst(CubeFeed.new(), true, 12)
	if reckoned[0] > TOLERANCE_MICROMETRES:
		problems.append("the drawn cube is %.0f um from the contract's dead reckoning" % reckoned[0])
	var capped := _worst(CubeFeed.new(), true, 40)
	var most := float(MotionPredict.displacement_micrometres(CODE, CODE, CODE, CODE, CubeFeed.DEAD_RECKONING_SUBSTEPS_MOST))
	if absf(capped[1] - most) > TOLERANCE_MICROMETRES:
		problems.append("40 ticks on, the cube has gone %.0f um and not the most, %.0f" % [capped[1], most])
	# A gap of 400 ms in every arrival, the authority running: 26 ticks with no packet and no heartbeat.
	var gap := _worst(CubeFeed.new(), false, 26)
	if gap[0] > TOLERANCE_MICROMETRES or absf(gap[1] - most) > TOLERANCE_MICROMETRES:
		problems.append("through a 400 ms gap the cube is %.0f um from the contract's place and went %.0f um, not %.0f" % [gap[0], gap[1], most])
	var earlier: RefCounted = CubeFeed.new()
	earlier.silence_stops_seconds = 0.25
	var earlier_gap := _worst(earlier, false, 26)
	var earlier_caught: bool = absf(earlier_gap[1] - most) > TOLERANCE_MICROMETRES
	if not earlier_caught:
		problems.append("the control: stopping bodies after 0.25 s of silence passes the gap")
	# Stated stopped time: a heartbeat repeats its tick while the cube is being reckoned.
	var stopped: RefCounted = CubeFeed.new()
	var newest := _fed(stopped)
	stopped.receive_datagram(_heartbeat(ZONE, 500), newest)
	var before := _gone(stopped, newest, 6)
	stopped.receive_datagram(_heartbeat(ZONE + 1, 9), newest + 6 * TICK_USEC)
	stopped.receive_datagram(_heartbeat(ZONE + 1, 9), newest + 6 * TICK_USEC)
	var other_island := _gone(stopped, newest, 6)
	stopped.receive_datagram(_heartbeat(ZONE, 499), newest + 6 * TICK_USEC)
	var out_of_order := _gone(stopped, newest, 6)
	stopped.receive_datagram(_heartbeat(ZONE, 500), newest + 6 * TICK_USEC)
	var stated := _gone(stopped, newest, 6)
	stopped.receive_datagram(_heartbeat(ZONE, 501), newest + 7 * TICK_USEC)
	var resumed := _gone(stopped, newest, 7)
	if before <= TOLERANCE_MICROMETRES or absf(other_island - before) > 0.5 or absf(out_of_order - before) > 0.5:
		problems.append("before time stopped the cube had gone %.0f um; another island's stopped time made it %.0f, an old heartbeat %.0f" % [before, other_island, out_of_order])
	if absf(stated) > 0.5:
		problems.append("with the heartbeat stating stopped time the cube is still %.0f um on" % stated)
	if resumed <= before:
		problems.append("a later tick did not start the cube again")
	# A packet after six substeps of dead reckoning says the cube is 20 mm behind where it was reckoned. Drawn every
	# 60th of a second, the cube must go on at very nearly its own step, the frame the packet comes in included, and
	# BLEND_SECONDS on it must be at the true place. The control, the correction made at once, loses the 20 mm in
	# one step.
	var blended := _correction_steps(true)
	var at_once := _correction_steps(false)
	if blended[0] > BLEND_STEP_MOST_MICROMETRES or absf(blended[1]) > 2000.0:
		problems.append("the blended correction changed a step by %.0f um and ended %.0f um from the true place" % [blended[0], blended[1]])
	var at_once_caught: bool = at_once[0] > 15000.0
	if not at_once_caught:
		problems.append("the control: a correction made at once passes (%.0f um)" % at_once[0])
	var held: RefCounted = CubeFeed.new()
	held.dead_reckoning = false
	var control := _worst(held, true, 12)
	var control_caught: bool = control[0] > TOLERANCE_MICROMETRES
	if not control_caught:
		problems.append("the control: holding the last pose passes")
	print("DEAD_RECKONING 12 ticks past its newest sample the cube is at most %.0f um from the contract's place, having gone %.0f um; it stops at %d ticks (%.0f um); through a 400 ms gap %.0f um, under the earlier rule %.0f um (%s); stated stopped time: from %.0f um to %.0f um at once; holding the last pose is %.0f um off -> %s" % [
			reckoned[0], reckoned[1], CubeFeed.DEAD_RECKONING_SUBSTEPS_MOST, capped[1], gap[1], earlier_gap[1], "caught" if earlier_caught else "NOT CAUGHT", before, stated, control[0],
			"caught" if control_caught else "NOT CAUGHT"])
	print("DEAD_RECKONING a correction after dead reckoning: blended, no step differs from the cube's own by more than %.0f um and it ends %.0f um from the true place; made at once, a step differs by %.0f um (%s)" % [
			blended[0], blended[1], at_once[0], "caught" if at_once_caught else "NOT CAUGHT"])
	print("DEAD_RECKONING_PASS" if problems.is_empty() else "DEAD_RECKONING_FAIL %s" % "; ".join(problems))
	quit(0 if problems.is_empty() else 1)

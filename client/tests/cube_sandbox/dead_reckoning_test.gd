# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Dead reckoning in the feed, with no server and no clock. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/dead_reckoning_test.gd
## A peer's cube moves at a steady velocity code and then its packets stop. With the authority's heartbeat still
## coming, the drawn cube goes on from its newest sample by exactly the contract's displacement at every whole
## tick, starts from the sample itself (no jump from the interpolation), and goes no farther than the feed's most.
## With the heartbeat stopped it does not move at all. The control: dead reckoning off holds the last pose, and
## must fail the first of these.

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


static func _datagram(p_index: int) -> PackedByteArray:
	var each_tick := roundi(CODE * 500000.0 / 32767.0)
	return EntityPacket.encode({
		gid = GID, position_micrometres = [p_index * each_tick, 1000000, 0], velocity_codes = [CODE, 0, 0],
		acceleration_codes = [0, 0, 0], hlc = p_index + 1, rotation_codes = [0, 0, 0],
		class_owner = (EntityPacket.CLASS_PROP << 24) | PEER, sub_index = ZONE,
	})


## A feed that has taken PACKETS packets a tick apart, the last at the time returned.
static func _fed(p_feed: RefCounted) -> int:
	for index in PACKETS:
		p_feed.receive_datagram(_datagram(index), 1000000 + index * TICK_USEC)
	return 1000000 + (PACKETS - 1) * TICK_USEC


## The differences, in micrometres, between the drawn cube and the contract's dead reckoning at each whole tick
## past the newest sample: [the worst while reckoning, how far it had gone at the last tick asked].
static func _worst(p_feed: RefCounted, p_heartbeat_alive: bool, p_ticks: int) -> Array[float]:
	var newest := _fed(p_feed)
	var last_x := (PACKETS - 1) * roundi(CODE * 500000.0 / 32767.0)
	var cube_key: String = CubeFeed.key(ZONE, GID)
	var worst := 0.0
	var gone := 0.0
	for tick in range(0, p_ticks + 1):
		var now := newest + tick * TICK_USEC
		if p_heartbeat_alive:
			p_feed.heartbeat_advanced_usec = now
		var pose: Variant = p_feed.smoothed_pose(cube_key, now, 0.0)
		var drawn := (pose as Transform3D).origin.x * 1e6
		var lag := mini(tick, CubeFeed.DEAD_RECKONING_SUBSTEPS_MOST)
		worst = maxf(worst, absf(drawn - (last_x + MotionPredict.displacement_micrometres(CODE, CODE, CODE, CODE, lag))))
		gone = drawn - last_x
	return [worst, gone]


func _initialize() -> void:
	var problems := PackedStringArray()
	var reckoned := _worst(CubeFeed.new(), true, 12)
	if reckoned[0] > TOLERANCE_MICROMETRES:
		problems.append("the drawn cube is %.0f um from the contract's dead reckoning" % reckoned[0])
	var capped := _worst(CubeFeed.new(), true, 40)
	var most := float(MotionPredict.displacement_micrometres(CODE, CODE, CODE, CODE, CubeFeed.DEAD_RECKONING_SUBSTEPS_MOST))
	if absf(capped[1] - most) > TOLERANCE_MICROMETRES:
		problems.append("40 ticks on, the cube has gone %.0f um and not the most, %.0f" % [capped[1], most])
	var stalled := _worst(CubeFeed.new(), false, 12)
	if absf(stalled[1]) > TOLERANCE_MICROMETRES:
		problems.append("with the heartbeat stopped the cube went on %.0f um" % stalled[1])
	var held: RefCounted = CubeFeed.new()
	held.dead_reckoning = false
	var control := _worst(held, true, 12)
	var control_caught: bool = control[0] > TOLERANCE_MICROMETRES
	if not control_caught:
		problems.append("the control: holding the last pose passes")
	print("DEAD_RECKONING 12 ticks past its newest sample the cube is at most %.0f um from the contract's place, having gone %.0f um; it stops at %d ticks (%.0f um); heartbeat stopped: %.0f um; holding the last pose is %.0f um off -> %s" % [
			reckoned[0], reckoned[1], CubeFeed.DEAD_RECKONING_SUBSTEPS_MOST, capped[1], stalled[1], control[0],
			"caught" if control_caught else "NOT CAUGHT"])
	print("DEAD_RECKONING_PASS" if problems.is_empty() else "DEAD_RECKONING_FAIL %s" % "; ".join(problems))
	quit(0 if problems.is_empty() else 1)

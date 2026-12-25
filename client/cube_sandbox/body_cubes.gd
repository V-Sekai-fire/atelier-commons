# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## A body as three held cubes: head, left hand and right hand. The authority relays held cubes and stands a
## player where its cubes are, so three holds pushed at tick rate are a body every other participant sees, with
## no word on the wire that a pointer hold does not already use. Temporary: it lasts until players are on the tick.
## A part that is not tracked is not grabbed and not pushed, so a client with no headset has no body.

const EntityPacket := preload("entity_packet.gd")
const CubeHold := preload("cube_hold.gd")

const PART_NAMES: Array[String] = ["head", "left_hand", "right_hand"]
const GRAB_RETRY_SECONDS := 0.5


class Part extends RefCounted:
	var name := ""
	var hold: RefCounted
	var tracked := false
	var pose := Transform3D.IDENTITY
	var grab_wait_seconds := 0.0
	var push_tick := -1
	## Its RELEASE is sent and not yet answered.
	var releasing := false
	var position_at_last_push := Vector3.ZERO


var parts: Array[Part] = []


## The cubes of p_zone that are the head, the left hand and the right hand, in that order.
func setup(p_zone: int, p_gids: Array) -> RefCounted:
	parts.clear()
	for index in mini(p_gids.size(), PART_NAMES.size()):
		var part := Part.new()
		part.name = PART_NAMES[index]
		part.hold = CubeHold.new()
		part.hold.zone = p_zone
		part.hold.gid = int(p_gids[index])
		parts.append(part)
	return self


## Where a part is, in the world. An untracked part keeps its last pose and is no longer pushed.
func set_pose(p_index: int, p_pose: Transform3D, p_tracked: bool) -> void:
	if p_index >= parts.size():
		return
	parts[p_index].tracked = p_tracked
	if p_tracked:
		parts[p_index].pose = p_pose.orthonormalized()


## The part whose cube is (p_zone, p_gid), held yet or not, or null.
func part_of(p_zone: int, p_gid: int) -> Part:
	for part in parts:
		if part.hold.gid == p_gid and part.hold.zone == p_zone:
			return part
	return null


## The part that is the cube (p_zone, p_gid) and is held for this player, or null.
func part_holding(p_zone: int, p_gid: int) -> Part:
	for part in parts:
		if part.hold.gid == p_gid and part.hold.zone == p_zone and part.hold.committed:
			return part
	return null


## Takes a grab reply for one of the body's cubes; false when the reply is for another cube.
func receive_reply(p_reply: Dictionary) -> bool:
	for part in parts:
		if part.hold.gid == p_reply.get("gid", -1):
			if part.releasing and p_reply.outcome == CubeHold.OUTCOME_BUSY:
				return true # it is asked again
			part.hold.committed = p_reply.outcome == CubeHold.OUTCOME_COMMITTED and not part.releasing
			part.releasing = false
			return true
	return false


## A new session holds nothing until its grabs are answered.
func forget_holds() -> void:
	for part in parts:
		part.hold.committed = false
		part.releasing = false
		part.grab_wait_seconds = 0.0
		part.push_tick = -1


## GRAB for each tracked part until the authority commits it, then one push a tick at the part's pose.
func process(p_delta: float, p_transport: Object, p_player: int, p_tick: int) -> void:
	for part in parts:
		if not part.tracked:
			continue
		var hold := part.hold
		if not hold.committed:
			part.grab_wait_seconds -= p_delta
			if part.grab_wait_seconds <= 0.0:
				part.grab_wait_seconds = GRAB_RETRY_SECONDS
				p_transport.send_datagram(CubeHold.request(CubeHold.OP_GRAB, hold.zone, hold.gid, p_player))
			continue
		if p_tick == part.push_tick:
			continue
		var ticks := 1 if part.push_tick < 0 else p_tick - part.push_tick
		hold.velocity = Vector3.ZERO if part.push_tick < 0 else (
				(part.pose.origin - part.position_at_last_push) * CubeHold.TICK_HZ / ticks)
		hold.hand = part.pose.origin
		hold.rotation_codes = EntityPacket.rotation_codes(part.pose.basis)
		part.position_at_last_push = part.pose.origin
		part.push_tick = p_tick
		p_transport.send_datagram(hold.push(p_player, p_tick + 1))


## Lets every part go and asks again until the authority answers: the person is on the tick, and is no longer cubes.
func let_go(p_delta: float, p_transport: Object, p_player: int) -> void:
	for part in parts:
		if part.hold.committed:
			part.hold.committed = false
			part.releasing = true
			part.push_tick = -1
			part.grab_wait_seconds = 0.0
		if not part.releasing:
			continue
		part.grab_wait_seconds -= p_delta
		if part.grab_wait_seconds <= 0.0:
			part.grab_wait_seconds = GRAB_RETRY_SECONDS
			p_transport.send_datagram(CubeHold.request(CubeHold.OP_RELEASE, part.hold.zone, part.hold.gid, p_player))


## Lets every part go.
func release(p_transport: Object, p_player: int) -> void:
	for part in parts:
		if part.hold.committed:
			p_transport.send_datagram(CubeHold.request(CubeHold.OP_RELEASE, part.hold.zone, part.hold.gid, p_player))
		part.hold.committed = false

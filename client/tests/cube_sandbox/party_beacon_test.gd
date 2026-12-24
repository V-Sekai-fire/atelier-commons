# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The party's beacon (cube_sandbox/party_beacon.gd), with no server:
##   godot --headless --path . --script res://tests/cube_sandbox/party_beacon_test.gd
## At a tick the beacon stands at the schedule's point for that tick's period, the arrow at the wrist lies level
## and points at it from wherever the viewer stands (on either side of it), the countdown is the ticks left in the
## period, and the words say it is a local preview. At the tick of a move the beacon is at the next point. The
## judge of the arrow must itself refuse an arrow a quarter turn off.

const PartyBeacon := preload("res://cube_sandbox/party_beacon.gd")
const PartySchedule := preload("res://cube_sandbox/party_schedule.gd")
const ProvisionalCommands := preload("res://cube_sandbox/provisional_commands.gd")
const CubeFeed := preload("res://cube_sandbox/cube_feed.gd")
const SEED := 20261223

var _problems := PackedStringArray()
var _beacon: Node3D
var _frame := 0


func _initialize() -> void:
	_beacon = PartyBeacon.new()
	_beacon.seed_value = SEED
	root.add_child(_beacon)


static func _points_at(p_direction: Vector3, p_from: Vector3, p_to: Vector3) -> bool:
	var level := Vector3(p_to.x - p_from.x, 0.0, p_to.z - p_from.z).normalized()
	return absf(p_direction.y) < 1e-6 and p_direction.dot(level) > 0.9999


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame < 2:
		return false
	var checked := 0
	for tick: int in [0, 100, 1919, 1920, 5 * 1920 + 7, 40 * 1920]:
		var expected := PartySchedule.point(SEED, tick / 1920)
		var place := Vector3(expected[0] / 1e6, 0.0, expected[1] / 1e6)
		for wrist: Vector3 in [Vector3(0.3, 1.1, 1.2), place + Vector3(40.0, 1.0, -25.0), place + Vector3(-3.0, 1.4, 900.0)]:
			_beacon.update(tick, wrist)
			checked += 1
			if _beacon.point_micrometres != expected or not _beacon.point_metres.is_equal_approx(place):
				_problems.append("tick %d: the beacon is not at the schedule's point" % tick)
			if not _points_at(_beacon.arrow_direction(), wrist, place):
				_problems.append("tick %d: the arrow at %s does not point at the party" % [tick, wrist])
			if not _beacon.arrow.global_position.is_equal_approx(wrist):
				_problems.append("tick %d: the arrow is not at the wrist" % tick)
			if not is_equal_approx(_beacon.seconds_to_move, (1920 - tick % 1920) / 32.0):
				_problems.append("tick %d: %.2f s to the move" % [tick, _beacon.seconds_to_move])
			if not _beacon.label.text.contains(PartyBeacon.PREVIEW_NOTE) or not _beacon.label.text.contains("%d s" % ceili(_beacon.seconds_to_move)):
				_problems.append("tick %d: the words are \"%s\"" % [tick, _beacon.label.text])
	_beacon.update(1919, Vector3.ZERO)
	var before: Vector3 = _beacon.point_metres
	_beacon.update(1920, Vector3.ZERO)
	var moved: float = before.distance_to(_beacon.point_metres)
	if moved < 1.0 or moved > PartySchedule.MAX_JUMP_METRES + 0.001:
		_problems.append("at the tick of the move the beacon went %.1f m" % moved)
	if _points_at(Vector3.RIGHT, Vector3.ZERO, Vector3(0.0, 0.0, -10.0)) or not _points_at(Vector3.FORWARD, Vector3.ZERO, Vector3(0.0, 0.0, -10.0)):
		_problems.append("the judge of the arrow passes an arrow a quarter turn off")
	_beacon.featured_lines = PackedStringArray(["Lantern Circle / Maker of Lanterns, 2 Likes (local)"])
	_beacon.update(1920, Vector3.ZERO)
	if not _beacon.label.text.contains("Featured:\nLantern Circle / Maker of Lanterns, 2 Likes (local)"):
		_problems.append("the beacon does not list what is featured")
	# The two provisional commands come back as they went, are not taken for each other or for a heartbeat, and
	# the feed takes neither for a cube.
	var party := { zone = 7777, seed = -3, period = 41, x_micrometres = -899999999, z_micrometres = 123456789, radius_millimetres = 50000, ticks_to_next_move = 1919 }
	var like := { zone = 7777, gid = 12, commit_counter = 87334, giver = 202 }
	var party_bytes := ProvisionalCommands.encode_party(party)
	var like_bytes := ProvisionalCommands.encode_like(like)
	var feed: RefCounted = CubeFeed.new()
	feed.receive_datagram(party_bytes)
	feed.receive_datagram(like_bytes)
	if ProvisionalCommands.decode_party(party_bytes) != party or ProvisionalCommands.decode_like(like_bytes) != like \
			or not ProvisionalCommands.decode_party(like_bytes).is_empty() or not ProvisionalCommands.decode_like(party_bytes).is_empty() \
			or not feed.cubes.is_empty() or not feed.last_heartbeat.is_empty():
		_problems.append("the provisional commands do not come back as they went")
	if _problems.is_empty():
		print("PARTY_BEACON_PASS %d views agree; the move at tick 1920 took the beacon %.0f m; it says \"%s\"" % [checked, moved, _beacon.label.text.replace("\n", " | ")])
	else:
		print("PARTY_BEACON_FAIL %s" % "; ".join(_problems))
	quit(0 if _problems.is_empty() else 1)
	return true

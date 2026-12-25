# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## Where the root or a part of somebody else is drawn, by what was said of it. gates/scripts/player_vectors.py is the
## reference (Drawer and Depth), and tests/cube_sandbox/person_drawing_test.gd holds this to player_vectors.json.
##
## What is said, a line, is good until a newer one: it has a tick, a place and what a tick adds to it, a turn and how fast
## that goes. Places are in micrometres of the world and turns in the wire's codes, and a moment is a tick and its
## fraction. At a whole tick a thing is where the newest line not later says, and between two a makima curve goes through
## the ticks around them. A line that comes late moves nobody at once: the difference runs out.

const Packets := preload("player_packets.gd")
const LINES_KEPT := 16
## Micrometres a tick: how fast something may go while a difference runs out, and by how much more than the thing itself
## when that is faster already.
const FASTEST := 6.0 * 1e6 / Packets.TICK_HZ
const FASTER := 2.0 * 1e6 / Packets.TICK_HZ
## Two lines that meet to within this a tick before the newer have no lost one between them.
const FITS_MICROMETRES := 20000.0
const FITS_CODES := 728.0
## A lost one is made up by a straight way, unless that would be faster than this.
const MIXED_IN := 3.0 * 1e6 / Packets.TICK_HZ
const LEAST_TICKS := 4
const RATE_IN_TICKS := 2.0
const TWIST_CODES := 65536.0


## One thing's lines, oldest first, as [tick, place, what a tick adds to it, turn, turning], in whole numbers.
class Drawer extends RefCounted:
	var lines: Array = []
	## All that ever ran out, in micrometres: a way that was drawn and that nobody went (body_frame.gd shifted).
	var shifted := Vector3.ZERO
	var _off_seen := Vector3.ZERO
	var _mixes := {} # a line's tick -> from which tick what is drawn goes over to it, or -1 for at once
	var _off := [Vector3.ZERO, Vector3.ZERO]
	var _off_rate := [Vector3.ZERO, Vector3.ZERO]
	var _since := 0.0
	var _takes := 0
	var _curve_tick := -1 # the tick that _curves are from, or -1
	var _curves: Array = [] # for the place and the turn: [where, slope, the tangent there, the tangent a tick later]

	## [the place, the turn] at p_at, as vectors of micrometres and codes.
	func draw(p_at: float) -> Array:
		var drawn := _draw(p_at)
		return [drawn[0], drawn[1]]

	## The place alone, for a root, which has no turn.
	func place(p_at: float) -> Vector3:
		return _draw(p_at)[0]

	## What a correction adds to the place at p_at, in micrometres.
	func off(p_at: float) -> Vector3:
		return _correction(p_at - _since)[0] if _runs(p_at) else Vector3.ZERO

	## Counts what ran out until p_at into `shifted`: once a frame.
	func advance(p_at: float) -> void:
		var now := off(p_at)
		shifted += now - _off_seen
		_off_seen = now

	## Where the thing is at a whole tick by what is known, in whole micrometres.
	func micrometres_at(p_tick: int) -> Array[int]:
		var index := lines.size() - 1
		while index > 0 and lines[index][0] > p_tick:
			index -= 1
		return Packets.motion_at(lines[index], maxi(p_tick, lines[index][0]))[0]

	## Takes a line that came while p_at was drawn. False when that tick is known.
	func take(p_line: Array, p_at: float) -> bool:
		var index := lines.size()
		while index > 0 and lines[index - 1][0] >= p_line[0]:
			if lines[index - 1][0] == p_line[0]:
				return false
			index -= 1
		var before := [] if lines.is_empty() else _draw(p_at)
		advance(p_at)
		lines.insert(index, p_line)
		if lines.size() > LINES_KEPT:
			_mixes.erase(lines.pop_front()[0])
			index -= 1
		for newer in [index, index + 1]:
			if newer > 0 and newer < lines.size():
				_mixes[lines[newer][0]] = _mixes_from(lines[newer - 1], lines[newer], p_at)
		_curve_tick = -1
		if not before.is_empty():
			_set_out(before, p_at)
		return true

	## What was drawn goes on from where it is and as fast as it goes, and ends where the lines say.
	func _set_out(p_before: Array, p_at: float) -> void:
		var after := _curve(p_at)
		p_before[1].z = _near(p_before[1].z, after[1].z)
		var most := 0.0
		for which in 2:
			_off[which] = p_before[which] - after[which]
			_off_rate[which] = p_before[which + 2] - after[which + 2]
			var sum: Vector3 = _off[which].abs() + _off_rate[which].abs()
			most = maxf(most, maxf(sum.x, maxf(sum.y, sum.z)))
		_since = p_at
		_takes = 0
		_off_seen = Vector3.ZERO
		if most < 1.0:
			return
		var thing: float = after[2].length()
		for index in lines.size():
			if lines[index][0] >= p_at or index == lines.size() - 1:
				var tick: int = lines[index][0]
				thing = maxf(thing, (_of(lines[index], tick + 1)[0] - _of(lines[index], tick)[0]).length())
		var way: float = (_off[0] + _off_rate[0] * RATE_IN_TICKS / 3.0).length()
		_takes = maxi(LEAST_TICKS, ceili(1.5 * way / (maxf(FASTEST, thing + FASTER) - thing)))
		_off_seen = _off[0]

	func _runs(p_at: float) -> bool:
		return p_at >= _since and p_at - _since < _takes

	## [the place, the turn, and how fast each goes, a tick].
	func _draw(p_at: float) -> Array:
		var drawn := _curve(p_at)
		if _runs(p_at):
			var correction := _correction(p_at - _since)
			for which in 4:
				drawn[which] += correction[which]
		return drawn

	func _correction(p_passed: float) -> Array:
		var part := minf(p_passed / _takes, 1.0)
		var slow := 1.0 - minf(p_passed / RATE_IN_TICKS, 1.0)
		var correction := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
		for which in 2:
			var way: Vector3 = _off_rate[which] * RATE_IN_TICKS / 3.0
			correction[which] = (2.0 * part ** 3 - 3.0 * part ** 2 + 1.0) * (_off[which] + way) - slow ** 3 * way
			correction[which + 2] = (6.0 * part ** 2 - 6.0 * part) * (_off[which] + way) / _takes + slow ** 2 * _off_rate[which]
		return correction

	func _curve(p_at: float) -> Array:
		var tick := floori(p_at)
		if tick != _curve_tick:
			_find_curves(tick)
		var part := p_at - tick
		var curve := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
		for which in 2:
			var knot: Array = _curves[which]
			curve[which] = knot[0] + (3.0 * part ** 2 - 2.0 * part ** 3) * knot[1] + (part ** 3 - 2.0 * part ** 2 + part) * knot[2] \
					+ (part ** 3 - part ** 2) * knot[3]
			curve[which + 2] = (6.0 * part - 6.0 * part ** 2) * knot[1] + (3.0 * part ** 2 - 4.0 * part + 1.0) * knot[2] \
					+ (3.0 * part ** 2 - 2.0 * part) * knot[3]
		return curve

	## The curves of a whole tick stay as they are until a line comes, so that a frame between two ticks costs little.
	func _find_curves(p_tick: int) -> void:
		var knots: Array = []
		for index in 6:
			knots.append(_knot(p_tick - 2 + index))
			if index > 0:
				knots[index][1].z = _near(knots[index][1].z, knots[index - 1][1].z)
		_curves.clear()
		for which in 2:
			var slopes: Array[Vector3] = []
			for index in 5:
				slopes.append(knots[index + 1][which] - knots[index][which])
			_curves.append([knots[2][which], slopes[2], _tangent(slopes[0], slopes[1], slopes[2], slopes[3]),
					_tangent(slopes[1], slopes[2], slopes[3], slopes[4])])
		_curve_tick = p_tick

	static func _tangent(p_first: Vector3, p_before: Vector3, p_after: Vector3, p_last: Vector3) -> Vector3:
		var by_after := (p_last - p_after).abs() + (p_last + p_after).abs() / 2.0
		var by_before := (p_before - p_first).abs() + (p_before + p_first).abs() / 2.0
		var tangent := (p_before + p_after) / 2.0
		for axis in 3:
			var sum := by_after[axis] + by_before[axis]
			if sum != 0.0:
				tangent[axis] = (by_after[axis] * p_before[axis] + by_before[axis] * p_after[axis]) / sum
		return tangent

	func _knot(p_tick: int) -> Array:
		for index in range(lines.size() - 1, -1, -1):
			var line: Array = lines[index]
			if line[0] <= p_tick:
				return _of(line, p_tick)
			if index > 0 and p_tick > _mixes[line[0]] and p_tick > lines[index - 1][0]:
				var after := _of(line, p_tick)
				var before := _of(lines[index - 1], p_tick)
				before[1].z = _near(before[1].z, after[1].z)
				var start: int = _mixes[line[0]]
				var part: float = 1.0 if start < 0 else float(p_tick - start) / (line[0] - start)
				return [before[0] + (after[0] - before[0]) * part, before[1] + (after[1] - before[1]) * part]
		return _of(lines[0], lines[0][0])

	static func _mixes_from(p_older: Array, p_newer: Array, p_at: float) -> int:
		var meet: int = p_newer[0] - 1
		var before := _of(p_older, meet)
		var after := _of(p_newer, meet)
		before[1].z = _near(before[1].z, after[1].z)
		var apart: float = (before[0] - after[0]).length()
		var turned: Vector3 = (before[1] - after[1]).abs()
		if apart <= FITS_MICROMETRES and maxf(turned.x, maxf(turned.y, turned.z)) <= FITS_CODES:
			return meet
		var start := floori(p_at) + 1
		return start if apart <= MIXED_IN * (meet + 1 - start) else -1

	## The same turn about the axis as p_twist, on p_other's side.
	static func _near(p_twist: float, p_other: float) -> float:
		return p_twist - TWIST_CODES * roundf((p_twist - p_other) / TWIST_CODES)

	static func _of(p_line: Array, p_tick: int) -> Array:
		var there: Array = Packets.motion_at(p_line, p_tick)
		return [Vector3(there[0][0], there[0][1], there[0][2]), Vector3(there[1][0], there[1][1], there[1][2])]


## How many ticks behind the newest one others are drawn. It is counted in what comes, and not in seconds: only a line that
## comes late says anything, and nobody of whom nothing comes does.
class Depth extends RefCounted:
	const LEAST := 3.0
	const MOST := 8.0
	const CHANGES := 0.05 # a tick
	const SHRINKS := 1.0 / 396.0 # for each line that is in time
	var newest := 0
	var wanted := LEAST
	var behind := LEAST

	## A tick of the world has come: the newest heard of anybody.
	func heard(p_tick: int) -> void:
		newest = maxi(newest, p_tick)

	## A line of p_tick has come of somebody of whom an older one was known.
	func came(p_tick: int) -> void:
		var late := maxi(newest - p_tick, 0)
		if late < LEAST:
			wanted = maxf(LEAST, wanted - SHRINKS)
		else:
			wanted = maxf(wanted, minf(late + 2.0, MOST))

	func advance(p_ticks: float) -> float:
		behind = move_toward(behind, wanted, CHANGES * p_ticks)
		return behind

	## The ticks are counted by another node now.
	func begin_anew(p_tick: int) -> void:
		newest = p_tick


## The line of a decoded avatar or part.
static func line_of(p_packet: Dictionary) -> Array:
	return [p_packet.tick, p_packet.position_micrometres, Packets.step_root([0, 0, 0], p_packet.velocity_codes), p_packet.rotation_codes,
			p_packet.get("turning", [0, 0, 0])]

# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## A TEST SOURCE of a crowd, and never what a client shows of itself: people of a seed who walk along streets, stop in
## groups and go on, and keep clear of each other. It says of them what an authority would and as seldom: where each is
## in whole micrometres and at which velocity codes, when their way changes and once a second besides.
##
## Every tick is worked out before it is played, so that what it costs is not the crowd's. In a tick people move one
## after another, and nobody moves to where they would touch another: so no two are ever nearer than APART_METRES.

const Packets := preload("res://cube_sandbox/player_packets.gd")
const APART_METRES := 0.5
const CELL_METRES := 1.0
const KEYFRAME_TICKS := 32
const THINK_TICKS := 8
const AHEAD_SECONDS := 1.0
## Turns from the way they want to go, tried in this order.
const TURNS: Array[float] = [0.0, 0.3, -0.3, 0.7, -0.7, 1.2, -1.2]

var people := 0
## A tick -> [[player, position in micrometres, velocity codes], ...]
var ticks: Array = []
## A tick -> everybody's x and z in micrometres, for checks.
var tracks: Array[PackedInt64Array] = []
var random := RandomNumberGenerator.new()
var _x := PackedInt64Array()
var _z := PackedInt64Array()
var _cells := {}
var _size := Vector2.ZERO


## p_people in a street p_size metres (across x and along z) about the origin, for p_seconds.
func setup(p_people: int, p_size: Vector2, p_seconds: float, p_seed := 1) -> RefCounted:
	people = p_people
	random.seed = p_seed
	_size = p_size
	var pace := PackedFloat32Array()
	var toward := PackedFloat32Array() # +1 or -1 along z
	var velocity: Array = []
	var stands_until := PackedInt32Array()
	var group_at := PackedVector2Array()
	for who in people:
		var place := Vector2.ZERO
		for attempt in 400:
			place = Vector2(random.randf_range(-0.5, 0.5) * p_size.x, random.randf_range(-0.5, 0.5) * p_size.y)
			if _clear(-1, _um(place.x), _um(place.y), APART_METRES * 1.2):
				break
		_x.append(_um(place.x))
		_z.append(_um(place.y))
		_enter(who)
		pace.append(random.randf_range(0.7, 1.4))
		# People keep to the right.
		toward.append(1.0 if place.x * (1.0 if random.randf() < 0.85 else -1.0) < 0.0 else -1.0)
		velocity.append([0, 0, 0] as Array[int])
		stands_until.append(0)
		group_at.append(Vector2.INF)
		if random.randf() < 0.3:
			stands_until[who] = random.randi_range(100, 1500)
	for tick in int(p_seconds * Packets.TICK_HZ):
		var said: Array = []
		for who in people:
			var changed := tick == 0
			if (tick + who) % THINK_TICKS == 0:
				if stands_until[who] <= tick and random.randf() < 0.004:
					stands_until[who] = tick + random.randi_range(120, 500)
				var codes: Array[int] = [0, 0, 0]
				if stands_until[who] <= tick:
					codes = _way(who, pace[who], toward[who])
				if codes != velocity[who]:
					velocity[who] = codes
					changed = true
			var step_x := Packets.tick_micrometres(velocity[who][0])
			var step_z := Packets.tick_micrometres(velocity[who][2])
			if (step_x != 0 or step_z != 0) and not _clear(who, _x[who] + step_x, _z[who] + step_z, APART_METRES):
				velocity[who] = [0, 0, 0] as Array[int]
				changed = true
				step_x = 0
				step_z = 0
			if changed or (tick + who) % KEYFRAME_TICKS == 0:
				said.append([who + 1, [_x[who], 0, _z[who]], velocity[who]])
			if step_x != 0 or step_z != 0:
				_leave(who)
				_x[who] += step_x
				_z[who] += step_z
				_enter(who)
			if absi(_z[who]) > _um(p_size.y / 2.0):
				toward[who] = -signf(_z[who])
		ticks.append(said)
		tracks.append(_x + _z)
	return self


static func _um(p_metres: float) -> int:
	return roundi(p_metres * 1e6)


func _cell(p_x: int, p_z: int) -> int:
	return floori(p_x / (CELL_METRES * 1e6)) * 100003 + floori(p_z / (CELL_METRES * 1e6))


func _enter(p_who: int) -> void:
	var cell := _cell(_x[p_who], _z[p_who])
	if not _cells.has(cell):
		_cells[cell] = PackedInt32Array()
	_cells[cell].append(p_who)


func _leave(p_who: int) -> void:
	var cell: PackedInt32Array = _cells[_cell(_x[p_who], _z[p_who])]
	cell.remove_at(cell.find(p_who))
	_cells[_cell(_x[p_who], _z[p_who])] = cell


func _clear(p_who: int, p_x: int, p_z: int, p_metres: float) -> bool:
	var most := _um(p_metres) * _um(p_metres)
	for along in [-1, 0, 1]:
		for across in [-1, 0, 1]:
			for other: int in _cells.get(_cell(p_x + along * 1_000_000, p_z + across * 1_000_000), PackedInt32Array()):
				if other != p_who and (_x[other] - p_x) ** 2 + (_z[other] - p_z) ** 2 < most:
					return false
	return true


## The first way that is clear a second on and half a second on, slower where none is, or standing.
func _way(p_who: int, p_pace: float, p_toward: float) -> Array[int]:
	var ahead := Vector2(0.0, p_toward)
	var edge := _x[p_who] * 1e-6 / (_size.x / 2.0)
	if absf(edge) > 0.92:
		ahead.x = -signf(edge) * 0.4
	for slower: float in [1.0, 0.6]:
		for turn in TURNS:
			var going := ahead.normalized().rotated(turn) * p_pace * slower
			var x := _x[p_who] + _um(going.x * AHEAD_SECONDS / 2.0)
			var z := _z[p_who] + _um(going.y * AHEAD_SECONDS / 2.0)
			if _clear(p_who, x, z, APART_METRES * 1.25) and _clear(p_who, 2 * x - _x[p_who], 2 * z - _z[p_who], APART_METRES * 1.1):
				return Packets.velocity_of(Vector2i((going * Packets.DIRECTION_FULL / 4.0).round()))
	return [0, 0, 0]


## The same as setup(), kept in a file from one run to the next, since working it out takes longer than playing it.
func kept(p_directory: String, p_people: int, p_size: Vector2, p_seconds: float, p_seed := 1) -> RefCounted:
	var path := p_directory.path_join("crowd_%d_%d_%d_%d_%d.tape" % [p_people, p_size.x, p_size.y, p_seconds, p_seed])
	if not p_directory.is_empty() and FileAccess.file_exists(path):
		var file := FileAccess.open(path, FileAccess.READ)
		people = p_people
		ticks = file.get_var()
		tracks.assign(file.get_var())
		return self
	setup(p_people, p_size, p_seconds, p_seed)
	if not p_directory.is_empty():
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_var(ticks)
		file.store_var(tracks)
	return self

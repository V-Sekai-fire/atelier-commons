# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## One person as an authority steps them out of the directions their client told, tick by tick (moving.md, A timeline
## for each person). The authority's own is fdbserver/netphys/people_timeline.h; this one is a test's, written from the page.

const Packets := preload("res://cube_sandbox/player_packets.gd")
const TICKS_BACK := 8
const TICKS_AHEAD := 8

var now := 0
var newest := 0
var root: Array[int] = [0, 0, 0]
var velocity: Array[int] = [0, 0, 0]
## Words that were outside the window.
var refused := 0
var _sure := 0
var _sure_root: Array[int] = [0, 0, 0]
var _words := {} # tick -> direction


func begin(p_tick: int, p_root: Array[int]) -> void:
	now = p_tick
	_sure = p_tick
	root = p_root.duplicate()
	_sure_root = p_root.duplicate()


func tell(p_move: Dictionary) -> void:
	if p_move.crossed == 0:
		for index in range(p_move.earlier.size() - 1, -1, -1):
			_tell(p_move.tick - 1 - index, p_move.earlier[index])
	if not _tell(p_move.tick, p_move.direction):
		refused += 1
	_step_again()


func _tell(p_tick: int, p_direction: Vector2i) -> bool:
	if p_tick <= _sure or p_tick > now + TICKS_AHEAD:
		return false
	if not _words.has(p_tick):
		_words[p_tick] = p_direction
	newest = maxi(newest, p_tick)
	return true


func velocity_at(p_tick: int) -> Array[int]:
	for tick in range(p_tick, p_tick - Packets.MOVE_HELD_TICKS - 1, -1):
		if _words.has(tick):
			return Packets.velocity_of(_words[tick])
	return [0, 0, 0]


func root_at(p_tick: int) -> Array[int]:
	var at := _sure_root
	for tick in range(_sure + 1, p_tick + 1):
		at = Packets.step_root(at, velocity_at(tick))
	return at


func step() -> void:
	now += 1
	while now - _sure > TICKS_BACK:
		_sure += 1
		_sure_root = Packets.step_root(_sure_root, velocity_at(_sure))
		_words.erase(_sure - Packets.MOVE_HELD_TICKS - 1)
	_step_again()


func _step_again() -> void:
	root = root_at(now)
	velocity = velocity_at(now)

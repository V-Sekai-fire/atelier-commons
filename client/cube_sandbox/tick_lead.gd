# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## The clock by which a client names the ticks of its MOVEs. A MOVE has to be with the authority when the island's people
## reach its tick (moving.md, A timeline for each person), so the clock runs ahead of the newest avatar that has come. The
## person's own avatar says how early the newest word was: `input_tick` less `tick`. The lead follows from that alone, and
## settles where AIM of the words are in time. No round trip is measured, and nothing waits for a time.

const Packets := preload("player_packets.gd")
const AIM := 0.99
## Of how late a word was, so much is added to the lead.
const QUICK := 0.25
const LATE_MOST := 4.0
const OWED_MOST := 2.0
const RUNS_OFF := 0.05
const LEAD_FIRST := 2
## The ticks before the newest step, and after it, that the authority takes a word for.
const TICKS_BACK := 8
const TICKS_AHEAD := 8
## How far ahead the next try is when no word of the one before fell into the authority's window, which is 16 wide.
const TRY_STEP := 15
const TRY_MOST := 62

var now := 0.0
## By how much the clock is to be put forward, in ticks. It runs that off slowly.
var _owed := 0.0
var _is_set := false
var _first_tick := 0 # the first that is named since the clock was set
var _first_heard := false
var _newest_input := 0
var _lead := LEAD_FIRST


func advance(p_seconds: float) -> void:
	var ticks := p_seconds * Packets.TICK_HZ
	var turn := clampf(_owed, -RUNS_OFF * ticks, RUNS_OFF * ticks)
	_owed -= turn
	now += ticks + turn


## Takes the person's own avatar, a newer one than before. True when the clock was set anew, and the ticks named until
## then count for nothing.
func hear(p_tick: int, p_input_tick: int) -> bool:
	if not _is_set:
		_set_by(p_tick)
		return true
	var is_newer := p_input_tick > _newest_input
	_newest_input = maxi(_newest_input, p_input_tick)
	var early := p_input_tick - p_tick
	if not _first_heard:
		if p_input_tick >= _first_tick:
			_first_heard = true
			_lead = LEAD_FIRST
			now += 1 - early
			_owed = 0.0
			return false
		if p_tick < _first_tick + TICKS_BACK:
			return false
		_lead = _lead + TRY_STEP if _lead + TRY_STEP <= TRY_MOST else LEAD_FIRST
		_set_by(p_tick)
		return true
	if early <= -TICKS_BACK or early > TICKS_AHEAD:
		_set_by(p_tick)
		return true
	if early >= 0:
		_owed -= QUICK * (1.0 - AIM) / AIM
	elif is_newer:
		_owed += QUICK * minf(-early, LATE_MOST)
	# Words that were lost, and not late, come no sooner for a longer lead.
	_owed = clampf(_owed, -OWED_MOST, OWED_MOST)
	return false


func _set_by(p_tick: int) -> void:
	now = p_tick + _lead
	_first_tick = p_tick + _lead
	_first_heard = false
	_newest_input = 0
	_owed = 0.0
	_is_set = true

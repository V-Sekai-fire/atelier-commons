# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## How far behind its newest packet another participant's body is drawn. A body is drawn between two packets, so
## the delay has to cover the wait from one packet to the next; a wait longer than the delay leaves the body past
## its newest sample, where dead reckoning carries it. The delay follows the waits measured: the percentile-th of
## the last WINDOW of them, never under floor_ticks nor over ceiling_ticks of the island's tick, and it moves
## toward that at SLEW, so drawn time runs a little fast or slow and never jumps. The percentile, the ceiling and
## the slew are provisional; the floor is the contract's tick.interpolation_buffer_ticks.

## The island's tick in the contract (world.tick_budget_ms, 31.25 ms), whatever rate an authority reaches.
const TICK_SECONDS := 1.0 / 32.0
const WINDOW := 256
## Seconds of delay gained or lost in a second: drawn time runs between 0.95 and 1.05 of real time.
const SLEW := 0.05
## A wait this long is a pause in holding or a stopped authority, not jitter.
const WAIT_MOST_SECONDS := 1.0

var floor_ticks := 3.0
var ceiling_ticks := 8.0
var percentile := 0.97
## Zero or more: the delay is this and follows nothing.
var fixed_seconds := -1.0
var delay_seconds := floor_ticks * TICK_SECONDS

var _waits: Array[float] = []
var _next := 0
var _target_seconds := -1.0


func note_wait(p_seconds: float) -> void:
	if p_seconds < 0.0 or p_seconds > WAIT_MOST_SECONDS:
		return
	if _waits.size() < WINDOW:
		_waits.append(p_seconds)
	else:
		_waits[_next] = p_seconds
		_next = (_next + 1) % WINDOW
	_target_seconds = -1.0


func target_seconds() -> float:
	if fixed_seconds >= 0.0:
		return fixed_seconds
	if _target_seconds < 0.0:
		var measured := 0.0
		if not _waits.is_empty():
			var sorted := _waits.duplicate()
			sorted.sort()
			measured = sorted[mini(int(percentile * sorted.size()), sorted.size() - 1)]
		_target_seconds = clampf(measured, floor_ticks * TICK_SECONDS, ceiling_ticks * TICK_SECONDS)
	return _target_seconds


## The delay p_delta_seconds later.
func advance(p_delta_seconds: float) -> float:
	var target := target_seconds()
	delay_seconds = target if fixed_seconds >= 0.0 else move_toward(delay_seconds, target, SLEW * p_delta_seconds)
	return delay_seconds

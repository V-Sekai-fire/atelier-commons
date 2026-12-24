# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The wait before a request is sent again (cube_sandbox/round_trip.gd), with no server:
##   godot --headless --path . --script res://tests/cube_sandbox/round_trip_test.gd
## Answers are timed from a seeded spread around a round trip. The wait must be the initial one before any answer,
## sit above nearly every answer's time (or the request is sent again for nothing), stay under the fixed half
## second where the round trip is short, keep to its floor and its ceiling, and double on each further resend.
## Planted: a wait of the floor alone at a distance, and a wait with no deviations added, must each ask again for
## nothing far more often.

const RoundTrip := preload("res://cube_sandbox/round_trip.gd")
const ANSWERS := 2000
## Of answers, later than the wait in force when their request went.
const NEEDLESS_MOST := 0.02

var _problems := PackedStringArray()


## [share of answers that came after the wait, the wait at the end]. p_deviations < 0: the estimator as it is.
static func _needless(p_round_trip_seconds: float, p_spread_seconds: float, p_fixed_seconds: float, p_deviations: float) -> Array[float]:
	var random := RandomNumberGenerator.new()
	random.seed = 11
	var estimate := RoundTrip.new()
	estimate.fixed_seconds = p_fixed_seconds
	var late := 0
	var wait := 0.0
	for index in ANSWERS:
		var took := p_round_trip_seconds + random.randf() * p_spread_seconds
		wait = estimate.resend_after(0)
		if p_deviations >= 0.0 and estimate.smoothed_seconds >= 0.0:
			wait = clampf(estimate.smoothed_seconds + p_deviations * estimate.deviation_seconds, RoundTrip.FLOOR_SECONDS, RoundTrip.CEILING_SECONDS)
		if index >= 20 and took > wait:
			late += 1
		estimate.note(took)
	return [float(late) / (ANSWERS - 20), wait]


func _initialize() -> void:
	var report := PackedStringArray()
	var fresh := RoundTrip.new()
	if not is_equal_approx(fresh.resend_after(0), RoundTrip.INITIAL_SECONDS) or not is_equal_approx(fresh.resend_after(1), RoundTrip.CEILING_SECONDS):
		_problems.append("before any answer the wait is %.3f s, then %.3f s" % [fresh.resend_after(0), fresh.resend_after(1)])
	# [what, round trip with its commit, spread]: a desk, then the far participant of each route, typical and bad.
	for condition: Array in [["a desk", 0.035, 0.017], ["New York-Tokyo typical", 0.202, 0.010], ["New York-Tokyo bad", 0.254, 0.060],
			["London-Sydney typical", 0.296, 0.010], ["London-Sydney bad", 0.372, 0.060]]:
		var followed := _needless(condition[1], condition[2], -1.0, -1.0)
		if followed[0] > NEEDLESS_MOST:
			_problems.append("%s: %.1f%% of answers came after the wait" % [condition[0], followed[0] * 100.0])
		if followed[1] < RoundTrip.FLOOR_SECONDS - 1e-9 or followed[1] > RoundTrip.CEILING_SECONDS + 1e-9:
			_problems.append("%s: the wait left its bounds" % condition[0])
		report.append("%s %.0f ms" % [condition[0], followed[1] * 1e3])
	var desk := _needless(0.035, 0.017, -1.0, -1.0)
	if not is_equal_approx(desk[1], RoundTrip.FLOOR_SECONDS):
		_problems.append("on a desk the wait is %.0f ms, not the floor" % (desk[1] * 1e3))
	var settled := RoundTrip.new()
	for index in 50:
		settled.note(0.2)
	if not is_equal_approx(settled.resend_after(1), 2.0 * settled.resend_after(0)) or not is_equal_approx(settled.resend_after(5), RoundTrip.CEILING_SECONDS):
		_problems.append("the wait does not double to the ceiling: %.3f, %.3f, %.3f" % [settled.resend_after(0), settled.resend_after(1), settled.resend_after(5)])
	var floor_alone := _needless(0.372, 0.060, RoundTrip.FLOOR_SECONDS, -1.0)
	var no_deviations := _needless(0.254, 0.060, -1.0, 0.0)
	if floor_alone[0] < 0.9:
		_problems.append("a wait of the floor alone at a distance was not caught")
	if no_deviations[0] < 10.0 * NEEDLESS_MOST:
		_problems.append("a wait with no deviations added was not caught (%.1f%%)" % (no_deviations[0] * 100.0))
	if _problems.is_empty():
		print("ROUND_TRIP_PASS the wait: %s; asked again for nothing: the floor alone at a distance %.0f%%, no deviations %.0f%%, caught" % [
				"; ".join(report), floor_alone[0] * 100.0, no_deviations[0] * 100.0])
	else:
		print("ROUND_TRIP_FAIL %s" % "; ".join(_problems))
	quit(0 if _problems.is_empty() else 1)

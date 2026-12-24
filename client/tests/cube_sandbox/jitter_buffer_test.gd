# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The delay another participant is drawn behind (cube_sandbox/jitter_buffer.gd), checked with no server:
##   godot --headless --path . --script res://tests/cube_sandbox/jitter_buffer_test.gd
## Packets are sent every tick and arrive late by a seeded jitter, some lost. A draw instant "runs past" when no
## packet newer than it has arrived: that is where dead reckoning has to carry the body. The delay must be the
## floor on a steady feed, rise with the jitter, stop at the ceiling, never move faster than its slew, and keep the
## share of instants that run past near the share the percentile leaves. Planted: following the median wait
## instead of the 97th percentile, and a floor held on a jittery feed, must each run past far more often.

const JitterBuffer := preload("res://cube_sandbox/jitter_buffer.gd")
const TICK := JitterBuffer.TICK_SECONDS
const FRAME_SECONDS := 1.0 / 60.0
const SECONDS := 120.0
## Of draw instants, with the delay following the 97th percentile of the waits.
const RUN_PAST_MOST := 0.05

var _problems := PackedStringArray()
var _checks := 0


func _check(p_holds: bool, p_what: String) -> void:
	_checks += 1
	if not p_holds:
		_problems.append(p_what)


## Arrival times of packets sent every tick, each late by up to p_jitter_seconds, p_loss of them lost, in order; a
## packet that comes after a later one is stale and is not taken, as the feed does not take it.
static func _arrivals(p_jitter_seconds: float, p_loss: float, p_seed: int) -> Array[float]:
	var random := RandomNumberGenerator.new()
	random.seed = p_seed
	var sent_and_arrived: Array[Vector2] = []
	var sent := 0.0
	while sent < SECONDS:
		if random.randf() >= p_loss:
			sent_and_arrived.append(Vector2(sent + random.randf() * p_jitter_seconds, sent))
		sent += TICK
	sent_and_arrived.sort()
	var arrivals: Array[float] = []
	var newest_sent := -1.0
	for packet in sent_and_arrived:
		if packet.y > newest_sent:
			newest_sent = packet.y
			arrivals.append(packet.x)
	return arrivals


## Plays the arrivals through a buffer frame by frame: [share of instants past the newest packet in the second
## half, the delay at the end, the fastest the delay moved in seconds a second].
static func _play(p_buffer: JitterBuffer, p_arrivals: Array[float]) -> Array[float]:
	var next := 0
	var now := 0.0
	var past := 0
	var instants := 0
	var fastest := 0.0
	while now < SECONDS:
		while next < p_arrivals.size() and p_arrivals[next] <= now:
			if next > 0:
				p_buffer.note_wait(p_arrivals[next] - p_arrivals[next - 1])
			next += 1
		var before := p_buffer.delay_seconds
		var delay := p_buffer.advance(FRAME_SECONDS)
		fastest = maxf(fastest, absf(delay - before) / FRAME_SECONDS)
		if now > SECONDS / 2.0 and next > 0:
			instants += 1
			if p_arrivals[next - 1] < now - delay:
				past += 1
		now += FRAME_SECONDS
	return [float(past) / maxi(instants, 1), p_buffer.delay_seconds, fastest]


func _initialize() -> void:
	var report := PackedStringArray()
	var steady := _play(JitterBuffer.new(), _arrivals(0.0, 0.0, 1))
	_check(is_equal_approx(steady[1], 3.0 * TICK), "a steady feed gave a delay of %.1f ms, not the floor" % (steady[1] * 1e3))
	_check(steady[0] == 0.0, "a steady feed ran past its newest packet")
	report.append("steady %.1f ms" % (steady[1] * 1e3))

	for condition: Array in [["typical (5 ms, 0.1%)", 0.005, 0.001], ["bad (30 ms, 2%)", 0.030, 0.02], ["worse (200 ms, 20%)", 0.200, 0.20]]:
		var arrivals := _arrivals(condition[1], condition[2], 7)
		var followed := _play(JitterBuffer.new(), arrivals)
		_check(followed[0] <= RUN_PAST_MOST, "%s: %.1f%% of instants ran past" % [condition[0], followed[0] * 100.0])
		_check(followed[1] >= 3.0 * TICK - 1e-9 and followed[1] <= 8.0 * TICK + 1e-9, "%s: the delay left its bounds" % condition[0])
		_check(followed[2] <= JitterBuffer.SLEW + 1e-6, "%s: the delay moved at %.3f s a second" % [condition[0], followed[2]])
		report.append("%s %.1f ms, %.2f%% past" % [condition[0], followed[1] * 1e3, followed[0] * 100.0])

	# Nine packets in ten lost: the delay stops there.
	var wild := _play(JitterBuffer.new(), _arrivals(0.1, 0.9, 9))
	_check(is_equal_approx(wild[1], 8.0 * TICK), "a wild feed gave %.1f ms, not the ceiling" % (wild[1] * 1e3))

	# Fixed by launch option: follows nothing.
	var fixed := JitterBuffer.new()
	fixed.fixed_seconds = 0.2
	_check(is_equal_approx(_play(fixed, _arrivals(0.03, 0.02, 7))[1], 0.2), "a fixed delay moved")

	# Planted misses, on the worse feed, where the floor is not enough.
	var worse := _arrivals(0.200, 0.20, 7)
	var honest: float = _play(JitterBuffer.new(), worse)[0]
	var median := JitterBuffer.new()
	median.percentile = 0.5
	var median_past: float = _play(median, worse)[0]
	var held := JitterBuffer.new()
	held.ceiling_ticks = 3.0
	var held_past: float = _play(held, worse)[0]
	_check(median_past > RUN_PAST_MOST and median_past > 3.0 * honest, "following the median wait was not caught (%.1f%% past)" % (median_past * 100.0))
	_check(held_past > RUN_PAST_MOST and held_past > 3.0 * honest, "a delay held at the floor was not caught (%.1f%% past)" % (held_past * 100.0))
	report.append("controls on the worse feed: median %.1f%% past, held at the floor %.1f%% past, against %.2f%%" % [
			median_past * 100.0, held_past * 100.0, honest * 100.0])

	if _problems.is_empty():
		print("JITTER_BUFFER_PASS %d checks: %s" % [_checks, "; ".join(report)])
	else:
		print("JITTER_BUFFER_FAIL %s" % "; ".join(_problems))
	quit(0 if _problems.is_empty() else 1)

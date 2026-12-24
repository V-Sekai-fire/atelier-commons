# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The client's dead reckoning against the contract's golden vectors, bit for bit. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/motion_predict_test.gd
## tests/vectors/predict_golden.csv is V-Sekai-fire/contract-entity-packet's file (tests/vectors/README.txt): four
## velocity codes, a lag, the full scale and the displacement Predict.lean gives. Every row must come out exactly.
## The controls, which must not: the last division rounded down instead of half away from zero, and a dead
## reckoning that ignores the codes and holds the last pose.
## The kernel has two paths, the wide numbers and, where a bound shows they cannot overflow, the language's own
## 64 bits (motion_predict.gd displacement_fast). The golden rows must come out exactly through whichever path
## each takes and through the wide path alone (their codes jump by thousands, so few or none are inside the bound); RANDOM seeded cases at lags 1 to 16, gentle motions and wild ones,
## must agree between the two wherever the fast path answers. The control: the same cases with the bound set far
## too loose must disagree somewhere.

const MotionPredict := preload("res://cube_sandbox/motion_predict.gd")
const VECTORS := "res://tests/vectors/predict_golden.csv"
const RANDOM := 3000
const LOOSE_MAGNITUDE_MOST := 1 << 36
## Bodies in the nearest ring, each with three axes and two predictions a substep (this one and the next).
const BODIES := 200


func _initialize() -> void:
	var file := FileAccess.open(VECTORS, FileAccess.READ)
	if file == null:
		print("MOTION_PREDICT_FAIL cannot read %s" % VECTORS)
		quit(1)
		return
	var header := file.get_csv_line()
	var rows := 0
	var right := 0
	var floor_right := 0
	var held_right := 0
	var first_wrong := ""
	var started := Time.get_ticks_usec()
	while not file.eof_reached():
		var cells := file.get_csv_line()
		if cells.size() != header.size():
			continue
		rows += 1
		var codes: Array[int] = [int(cells[0]), int(cells[1]), int(cells[2]), int(cells[3])]
		var lag := int(cells[4])
		var full_scale := int(cells[5])
		var wanted := int(cells[6])
		var got := MotionPredict.displacement_with(MotionPredict.Rounding.HALF_AWAY_FROM_ZERO, codes[0], codes[1], codes[2],
				codes[3], lag, full_scale)
		if got == wanted:
			right += 1
		elif first_wrong.is_empty():
			first_wrong = "row %d (%s): %d, not %d" % [rows, ",".join(cells), got, wanted]
		if MotionPredict.displacement_with(MotionPredict.Rounding.FLOOR, codes[0], codes[1], codes[2], codes[3], lag,
				full_scale) == wanted:
			floor_right += 1
		if wanted == 0:
			held_right += 1
	var each_microseconds := (Time.get_ticks_usec() - started) / maxf(rows * 2, 1)
	var golden_fast := MotionPredict.fast_calls
	# The golden rows again through the wide path alone.
	MotionPredict.use_fast_path = false
	var wide_right := 0
	file.seek(0)
	file.get_csv_line()
	while not file.eof_reached():
		var cells := file.get_csv_line()
		if cells.size() == header.size() and MotionPredict.displacement_with(MotionPredict.Rounding.HALF_AWAY_FROM_ZERO, int(cells[0]),
				int(cells[1]), int(cells[2]), int(cells[3]), int(cells[4]), int(cells[5])) == int(cells[6]):
			wide_right += 1
	# The two paths against each other.
	var random := RandomNumberGenerator.new()
	random.seed = 20261224
	var answered := 0
	var disagreed := 0
	var loose_answered := 0
	var loose_disagreed := 0
	for index in RANDOM:
		var lag := random.randi_range(1, MotionPredict.FAST_LAG_MOST)
		var spread: int = [8, 200, 3000, 65535][index % 4]
		var codes: Array[int] = []
		var code := random.randi_range(-32768, 32767)
		for sample in 4:
			code = clampi(code + random.randi_range(-spread, spread), -32768, 32767)
			codes.append(code)
		if index % 3 == 0:
			codes[3] = codes[2] # no later sample, as the feed asks
		var wide := MotionPredict.displacement_with(MotionPredict.Rounding.HALF_AWAY_FROM_ZERO, codes[0], codes[1], codes[2], codes[3], lag,
				MotionPredict.VELOCITY_FULL_SCALE_UM_PER_TICK)
		var fast: Variant = MotionPredict.displacement_fast(codes[0], codes[1], codes[2], codes[3], lag, MotionPredict.VELOCITY_FULL_SCALE_UM_PER_TICK)
		if fast != null:
			answered += 1
			if fast != wide:
				disagreed += 1
		var loose: Variant = MotionPredict.displacement_fast(codes[0], codes[1], codes[2], codes[3], lag,
				MotionPredict.VELOCITY_FULL_SCALE_UM_PER_TICK, LOOSE_MAGNITUDE_MOST)
		if loose != null:
			loose_answered += 1
			if loose != wide:
				loose_disagreed += 1
	MotionPredict.use_fast_path = true
	# What a full ring costs a substep: a body moving at a few metres a second and changing gently.
	var cost_started := Time.get_ticks_usec()
	MotionPredict.fast_calls = 0
	MotionPredict.wide_calls = 0
	for body in BODIES * 6:
		var from := random.randi_range(-6000, 6000)
		var previous := from + random.randi_range(-100, 100)
		MotionPredict.displacement_micrometres(previous + random.randi_range(-100, 100), previous, from, from, 1 + body % MotionPredict.FAST_LAG_MOST)
	var ring_milliseconds := (Time.get_ticks_usec() - cost_started) / 1e3
	var ring_wide := MotionPredict.wide_calls
	var passed := rows == 512 and right == rows and floor_right < rows and held_right < rows and wide_right == rows \
			and answered > RANDOM / 4 and disagreed == 0 and loose_disagreed > 0
	print("MOTION_PREDICT %d of %d golden rows exact (%.0f us a prediction); rounding down gets %d; holding the last pose gets %d%s" % [
			right, rows, each_microseconds, floor_right, held_right, "" if first_wrong.is_empty() else "; first wrong: " + first_wrong])
	print("MOTION_PREDICT the 64-bit path took %d of the golden rows, and all %d are exact through the wide path alone; of %d random cases it answered %d and disagreed with the wide path on %d; with the bound too loose it answered %d and disagreed on %d; %d bodies a substep: %.1f ms, %d of %d predictions on the wide path" % [
			golden_fast, wide_right, RANDOM, answered, disagreed, loose_answered, loose_disagreed, BODIES, ring_milliseconds, ring_wide, BODIES * 6])
	print("MOTION_PREDICT_PASS" if passed else "MOTION_PREDICT_FAIL")
	quit(0 if passed else 1)

# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## The client's dead reckoning against the contract's golden vectors, bit for bit. Run, in client/:
##   godot --headless --path . --script res://tests/cube_sandbox/motion_predict_test.gd
## tests/vectors/predict_golden.csv is V-Sekai-fire/contract-entity-packet's file (tests/vectors/README.txt): four
## velocity codes, a lag, the full scale and the displacement Predict.lean gives. Every row must come out exactly.
## The controls, which must not: the last division rounded down instead of half away from zero, and a dead
## reckoning that ignores the codes and holds the last pose.

const MotionPredict := preload("res://cube_sandbox/motion_predict.gd")
const VECTORS := "res://tests/vectors/predict_golden.csv"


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
	var passed := rows == 512 and right == rows and floor_right < rows and held_right < rows
	print("MOTION_PREDICT %d of %d golden rows exact (%.0f us a prediction); rounding down gets %d; holding the last pose gets %d%s" % [
			right, rows, each_microseconds, floor_right, held_right, "" if first_wrong.is_empty() else "; first wrong: " + first_wrong])
	print("MOTION_PREDICT_PASS" if passed else "MOTION_PREDICT_FAIL")
	quit(0 if passed else 1)

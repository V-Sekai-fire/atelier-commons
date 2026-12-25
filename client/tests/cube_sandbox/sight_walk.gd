# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## A walk out of sight and back, along -X from the viewer at the origin: from 44 m to 58 m at the full 4 m/s, a wait,
## and back. The authority shows a person from 50 m in and lets go of them past 52 m.

const ENTER_METRES := 50.0
const LEAVE_METRES := 52.0
const NEAR_METRES := 44.0
const FAR_METRES := 58.0
const METRES_A_SECOND := 4.0
const START_SECONDS := 2.0
const WAIT_SECONDS := 3.0
const SECONDS := 14.0
## Part -> its offset from the root in micrometres.
const OFFSETS := { 1: [0, 1_600_000, 0] as Array[int], 2: [-250_000, 1_000_000, -200_000] as Array[int], 3: [250_000, 1_000_000, -200_000] as Array[int] }
## The other walk: out of sight for this long only, so that they are back while they fade.
const EARLY_FROM_SECONDS := 3.0
const EARLY_TO_SECONDS := 3.75


static func _distance(p_seconds: float) -> float:
	var out := (FAR_METRES - NEAR_METRES) / METRES_A_SECOND
	var gone := clampf(p_seconds - START_SECONDS, 0.0, out)
	var back := clampf(p_seconds - START_SECONDS - out - WAIT_SECONDS, 0.0, out)
	return NEAR_METRES + (gone - back) * METRES_A_SECOND


static func place(p_seconds: float) -> Vector3:
	return Vector3(-_distance(p_seconds), 0.0, 0.0)


static func velocity(p_seconds: float) -> Vector3:
	return (place(p_seconds + 0.001) - place(p_seconds)) / 0.001


static func in_sight(p_place: Vector3, p_was: bool) -> bool:
	return p_place.length() < (LEAVE_METRES if p_was else ENTER_METRES)


static func place_back_early(p_seconds: float) -> Vector3:
	return Vector3(-NEAR_METRES, 0.0, 0.0) + Vector3(0.0, 0.0, 0.5 * sin(p_seconds))


static func hidden_early(p_seconds: float) -> bool:
	return p_seconds > EARLY_FROM_SECONDS and p_seconds < EARLY_TO_SECONDS

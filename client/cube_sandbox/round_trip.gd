# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## How long to wait for the authority's answer before asking again. It follows the time answers have taken: a
## smoothed value and its deviation, kept as a transport keeps them (a new sample moves the smoothed value by an
## eighth and the deviation by a quarter). Only a request sent once gives a sample, since the answer to one sent
## twice may be to either. A sample runs from the request to its answer, so it holds the authority's commit too;
## COMMIT_ALLOWANCE_SECONDS is added on top as margin for a slow one. Every number here is provisional.

## Never sooner than this, never later than this, whatever was measured.
const FLOOR_SECONDS := 0.1
const CEILING_SECONDS := 1.0
## About one commit, as measured on a desk (layers/vsekaiCommons/design/tick.md).
const COMMIT_ALLOWANCE_SECONDS := 0.013
const DEVIATIONS := 4.0
## Before any answer has been timed.
const INITIAL_SECONDS := 0.5

## Zero or more: the wait is this, every time, and follows nothing. What the client did before; a control.
var fixed_seconds := -1.0
var smoothed_seconds := -1.0
var deviation_seconds := 0.0


func note(p_seconds: float) -> void:
	if smoothed_seconds < 0.0:
		smoothed_seconds = p_seconds
		deviation_seconds = p_seconds / 2.0
		return
	deviation_seconds = 0.75 * deviation_seconds + 0.25 * absf(smoothed_seconds - p_seconds)
	smoothed_seconds = 0.875 * smoothed_seconds + 0.125 * p_seconds


## The wait before asking again, having already asked again p_resends times: doubled each time.
func resend_after(p_resends: int) -> float:
	if fixed_seconds >= 0.0:
		return fixed_seconds
	var first := INITIAL_SECONDS
	if smoothed_seconds >= 0.0:
		first = smoothed_seconds + DEVIATIONS * deviation_seconds + COMMIT_ALLOWANCE_SECONDS
	return clampf(first * (1 << mini(p_resends, 16)), FLOOR_SECONDS, CEILING_SECONDS)

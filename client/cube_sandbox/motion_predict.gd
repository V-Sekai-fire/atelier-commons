# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## Dead reckoning of a body's position from its velocity codes: how far it goes in the ticks after its last
## sample. This is the contract's kernel, V-Sekai-fire/contract-entity-packet EntityPacket/Predict.lean (dispWith,
## dispUm, predictPosUm), as fdbserver/netphys/netphys_motion_sample.h has it in C, line for line and in whole
## numbers only, so that the client and the authority get the same micrometres. Nothing here is the client's own.
##
## The four codes are the velocity codes of one axis at samples L-2, L-1, L and L+lag; a client that has no later
## sample gives the last code again for L+lag.

const WideInt := preload("wide_int.gd")
const VELOCITY_FULL_SCALE_UM_PER_TICK := 500000
const VELOCITY_CODE_FULL_SCALE := 32767
const PREDICT_QUANTUM := 65536

enum Rounding { HALF_AWAY_FROM_ZERO, FLOOR }


## The modified-Akima tangent through four scaled samples.
static func _akima_tangent(p_0: RefCounted, p_1: RefCounted, p_2: RefCounted, p_3: RefCounted) -> RefCounted:
	var weight_after: RefCounted = p_3.minus(p_2).magnitude().times_int(2).plus(p_3.plus(p_2).magnitude())
	var weight_before: RefCounted = p_1.minus(p_0).magnitude().times_int(2).plus(p_1.plus(p_0).magnitude())
	var weights: RefCounted = weight_after.plus(weight_before)
	if weights.is_zero():
		return p_1.plus(p_2).divided_by(WideInt.of(2))
	return weight_after.times(p_1).plus(weight_before.times(p_2)).divided_by(weights)


## Rounds half away from zero (Predict.lean rdiv); the denominator is positive.
static func _rounded_divide(p_numerator: RefCounted, p_denominator: RefCounted) -> RefCounted:
	var twice: RefCounted = p_denominator.times_int(2)
	if not p_numerator.negative:
		return p_numerator.times_int(2).plus(p_denominator).divided_by(twice)
	return p_numerator.times_int(-2).plus(p_denominator).divided_by(twice).negated()


## Rounds toward minus infinity: not the contract's rounding. A check plants it.
static func _floor_divide(p_numerator: RefCounted, p_denominator: RefCounted) -> RefCounted:
	var quotient: RefCounted = p_numerator.divided_by(p_denominator)
	if p_numerator.negative and quotient.times(p_denominator).compared_to(p_numerator) != 0:
		return quotient.minus(WideInt.of(1))
	return quotient


## Predict.lean dispWith: the displacement of one axis p_lag ticks past sample L, in units of p_full_scale per
## tick at code 32767, clamped to p_full_scale * p_lag. Every division but the last truncates toward zero.
static func displacement_with(p_rounding: Rounding, p_before_previous: int, p_previous: int, p_from: int, p_to: int,
		p_lag: int, p_full_scale: int) -> int:
	if p_lag <= 0:
		return 0
	var quantum: RefCounted = WideInt.of(PREDICT_QUANTUM)
	var acceleration_from: RefCounted = WideInt.of(p_to - p_from).times(quantum)
	var acceleration_before: RefCounted = WideInt.of(p_lag).times_int(p_from - p_previous).times(quantum)
	var acceleration_earlier: RefCounted = WideInt.of(p_lag).times_int(p_previous - p_before_previous).times(quantum)
	var acceleration_after: RefCounted = acceleration_from.times_int(2).minus(acceleration_before)
	var acceleration_later: RefCounted = acceleration_after.times_int(2).minus(acceleration_from)
	var tangent_from := _akima_tangent(acceleration_earlier, acceleration_before, acceleration_from, acceleration_after)
	var tangent_to := _akima_tangent(acceleration_before, acceleration_from, acceleration_after, acceleration_later)
	# Closed-form sums over k = 1..lag of the cubic Hermite numerators.
	var lag: RefCounted = WideInt.of(p_lag)
	var sum_1: RefCounted = lag.times_int(p_lag + 1).divided_by(WideInt.of(2))
	var sum_2: RefCounted = lag.times_int(p_lag + 1).times_int(2 * p_lag + 1).divided_by(WideInt.of(6))
	var sum_3: RefCounted = sum_1.times(sum_1)
	var lag_2: RefCounted = lag.times(lag)
	var lag_3: RefCounted = lag_2.times(lag)
	var lag_4: RefCounted = lag_3.times(lag)
	var numerator: RefCounted = sum_3.times_int(2).minus(lag.times(sum_2).times_int(3)).plus(lag_4).times_int(p_from).times(quantum)
	numerator = numerator.plus(sum_3.minus(lag.times(sum_2).times_int(2)).plus(lag_2.times(sum_1)).times(tangent_from))
	numerator = numerator.plus(sum_3.times_int(-2).plus(lag.times(sum_2).times_int(3)).times_int(p_to).times(quantum))
	numerator = numerator.plus(sum_3.minus(lag.times(sum_2)).times(tangent_to))
	var full_scale: RefCounted = WideInt.of(p_full_scale)
	var denominator: RefCounted = WideInt.of(VELOCITY_CODE_FULL_SCALE).times(quantum).times(lag_3)
	var displacement: RefCounted = (_floor_divide(numerator.times(full_scale), denominator) if p_rounding == Rounding.FLOOR
			else _rounded_divide(numerator.times(full_scale), denominator))
	var cap: RefCounted = full_scale.times(lag)
	if displacement.compared_to(cap) > 0:
		return cap.to_int()
	if displacement.compared_to(cap.negated()) < 0:
		return cap.negated().to_int()
	return displacement.to_int()


## Predict.lean dispUm at the wire's velocity full scale: micrometres.
static func displacement_micrometres(p_before_previous: int, p_previous: int, p_from: int, p_to: int, p_lag: int) -> int:
	return displacement_with(Rounding.HALF_AWAY_FROM_ZERO, p_before_previous, p_previous, p_from, p_to, p_lag,
			VELOCITY_FULL_SCALE_UM_PER_TICK)


## Predict.lean predictPosUm: p_base plus the displacement. The contract saturates at the 64-bit limits; a position
## that near them is no place in a world, and this does not.
static func position_micrometres(p_base: int, p_before_previous: int, p_previous: int, p_from: int, p_to: int, p_lag: int) -> int:
	return p_base + displacement_micrometres(p_before_previous, p_previous, p_from, p_to, p_lag)

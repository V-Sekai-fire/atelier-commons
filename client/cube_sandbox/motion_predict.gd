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
## The 64-bit path is taken only at lags up to this and scaled accelerations up to this magnitude (displacement_fast).
const FAST_LAG_MOST := 16
const FAST_MAGNITUDE_MOST := 1 << 29

enum Rounding { HALF_AWAY_FROM_ZERO, FLOOR }

## Off, every prediction goes through the wide numbers: the oracle. The counts say which path calls took.
static var use_fast_path := true
static var fast_calls := 0
static var wide_calls := 0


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


## The same in the language's own 64-bit numbers, for the lags and motions a client meets; null when this call
## could overflow them, and the wide numbers must be used. The bound, with codes of magnitude at most 2^15 and
## p_lag at most FAST_LAG_MOST (16):
##   the five scaled accelerations are each under (2 * 16 + 5) * 2^32 < 2^38, so they can be formed at all;
##   let m be the largest of their magnitudes. A tangent's weights are each at most 6m and its numerator at most
##   12 m^2, which is under 2^63 when m <= 2^29 (p_magnitude_most); the tangent is then at most m;
##   the four sums' coefficients are under 2 * 16^4 = 2^17, so a term is under 2^17 * 2^15 * 2^16 = 2^48 or
##   2^17 * 2^29 = 2^46, and the numerator under 2^51;
##   the last division is by 32767 * 65536 * lag^3 after a multiplication by the full scale, which would pass
##   2^63. Both have the factor 32 (the full scale must: 500000 = 32 * 15625), so with F = full scale / 32 and
##   D = 32767 * 2048 * lag^3 < 2^38 the value is numerator * F / D. With numerator = q * D + r, truncating, it is
##   q * F + r * F / D, where |r * F| < 2^38 * 2^14 (F < 2^14 for a full scale of at most 2^19); q and r have the
##   numerator's sign, so rounding r * F / D half away from zero and adding q * F is rounding the whole.
## With no later sample (p_to the same as p_from) m is 2 * lag * |from - previous| * 65536 or lag * |previous -
## before| * 65536, so the bound holds while the code changes by at most 4096 / lag from one sample to the next:
## 256 codes at 16 substeps, about 16 m/s^2.
static func displacement_fast(p_before_previous: int, p_previous: int, p_from: int, p_to: int, p_lag: int, p_full_scale: int,
		p_magnitude_most := FAST_MAGNITUDE_MOST) -> Variant:
	if p_lag <= 0:
		return 0
	if p_lag > FAST_LAG_MOST or p_full_scale % 32 != 0 or p_full_scale > 524288 or p_full_scale <= 0:
		return null
	for code: int in [p_before_previous, p_previous, p_from, p_to]:
		if code < -32768 or code > 32767:
			return null
	var a_from := (p_to - p_from) * PREDICT_QUANTUM
	var a_before := p_lag * (p_from - p_previous) * PREDICT_QUANTUM
	var a_earlier := p_lag * (p_previous - p_before_previous) * PREDICT_QUANTUM
	var a_after := 2 * a_from - a_before
	var a_later := 2 * a_after - a_from
	if maxi(maxi(maxi(absi(a_from), absi(a_before)), maxi(absi(a_earlier), absi(a_after))), absi(a_later)) > p_magnitude_most:
		return null
	var tangent_from := _akima_tangent_fast(a_earlier, a_before, a_from, a_after)
	var tangent_to := _akima_tangent_fast(a_before, a_from, a_after, a_later)
	var sum_1 := p_lag * (p_lag + 1) / 2
	var sum_2 := p_lag * (p_lag + 1) * (2 * p_lag + 1) / 6
	var sum_3 := sum_1 * sum_1
	var lag_2 := p_lag * p_lag
	var lag_3 := lag_2 * p_lag
	var numerator := (2 * sum_3 - 3 * p_lag * sum_2 + lag_2 * lag_2) * p_from * PREDICT_QUANTUM
	numerator += (sum_3 - 2 * p_lag * sum_2 + lag_2 * sum_1) * tangent_from
	numerator += (-2 * sum_3 + 3 * p_lag * sum_2) * p_to * PREDICT_QUANTUM
	numerator += (sum_3 - p_lag * sum_2) * tangent_to
	var scale := p_full_scale / 32
	var denominator := VELOCITY_CODE_FULL_SCALE * (PREDICT_QUANTUM / 32) * lag_3
	var whole := numerator / denominator
	var rest := (numerator - whole * denominator) * scale
	var rounded := (2 * rest + denominator) / (2 * denominator) if rest >= 0 else -((-2 * rest + denominator) / (2 * denominator))
	return clampi(whole * scale + rounded, -p_full_scale * p_lag, p_full_scale * p_lag)


static func _akima_tangent_fast(p_0: int, p_1: int, p_2: int, p_3: int) -> int:
	var weight_after := 2 * absi(p_3 - p_2) + absi(p_3 + p_2)
	var weight_before := 2 * absi(p_1 - p_0) + absi(p_1 + p_0)
	if weight_after + weight_before == 0:
		return (p_1 + p_2) / 2
	return (weight_after * p_1 + weight_before * p_2) / (weight_after + weight_before)


## Predict.lean dispWith: the displacement of one axis p_lag ticks past sample L, in units of p_full_scale per
## tick at code 32767, clamped to p_full_scale * p_lag. Every division but the last truncates toward zero.
static func displacement_with(p_rounding: Rounding, p_before_previous: int, p_previous: int, p_from: int, p_to: int,
		p_lag: int, p_full_scale: int) -> int:
	if p_lag <= 0:
		return 0
	if p_rounding == Rounding.HALF_AWAY_FROM_ZERO and use_fast_path:
		var fast: Variant = displacement_fast(p_before_previous, p_previous, p_from, p_to, p_lag, p_full_scale)
		if fast != null:
			fast_calls += 1
			return fast
	wide_calls += 1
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

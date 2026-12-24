# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## Whole numbers wider than 64 bits: sign and magnitude, the magnitude in limbs of 30 bits, least first. The
## motion prediction's kernel needs 128 bits, which the script language's own whole numbers do not have. Division
## truncates toward zero, as C's does.

const LIMB_BITS := 30
const LIMB := 1 << LIMB_BITS
const LIMB_MASK := LIMB - 1

var negative := false
var limbs := PackedInt64Array()


static func of(p_value: int) -> RefCounted:
	var wide: RefCounted = (load("res://cube_sandbox/wide_int.gd") as GDScript).new()
	wide.negative = p_value < 0
	var magnitude := -p_value if p_value < 0 else p_value
	while magnitude > 0:
		wide.limbs.append(magnitude & LIMB_MASK)
		magnitude >>= LIMB_BITS
	return wide


static func _make(p_negative: bool, p_limbs: PackedInt64Array) -> RefCounted:
	var wide: RefCounted = (load("res://cube_sandbox/wide_int.gd") as GDScript).new()
	while not p_limbs.is_empty() and p_limbs[p_limbs.size() - 1] == 0:
		p_limbs.remove_at(p_limbs.size() - 1)
	wide.limbs = p_limbs
	wide.negative = p_negative and not p_limbs.is_empty()
	return wide


static func _compare_magnitudes(p_left: PackedInt64Array, p_right: PackedInt64Array) -> int:
	if p_left.size() != p_right.size():
		return 1 if p_left.size() > p_right.size() else -1
	for index in range(p_left.size() - 1, -1, -1):
		if p_left[index] != p_right[index]:
			return 1 if p_left[index] > p_right[index] else -1
	return 0


static func _add_magnitudes(p_left: PackedInt64Array, p_right: PackedInt64Array) -> PackedInt64Array:
	var sum := PackedInt64Array()
	var carry := 0
	for index in maxi(p_left.size(), p_right.size()):
		var total := carry + (p_left[index] if index < p_left.size() else 0) + (p_right[index] if index < p_right.size() else 0)
		sum.append(total & LIMB_MASK)
		carry = total >> LIMB_BITS
	if carry > 0:
		sum.append(carry)
	return sum


## p_left less p_right, where p_left is not the smaller.
static func _subtract_magnitudes(p_left: PackedInt64Array, p_right: PackedInt64Array) -> PackedInt64Array:
	var difference := PackedInt64Array()
	var borrow := 0
	for index in p_left.size():
		var total := p_left[index] - borrow - (p_right[index] if index < p_right.size() else 0)
		borrow = 1 if total < 0 else 0
		difference.append(total + LIMB if total < 0 else total)
	return difference


func is_zero() -> bool:
	return limbs.is_empty()


func negated() -> RefCounted:
	return _make(not negative, limbs.duplicate())


func magnitude() -> RefCounted:
	return _make(false, limbs.duplicate())


func plus(p_other: RefCounted) -> RefCounted:
	if negative == p_other.negative:
		return _make(negative, _add_magnitudes(limbs, p_other.limbs))
	var order := _compare_magnitudes(limbs, p_other.limbs)
	if order == 0:
		return _make(false, PackedInt64Array())
	if order > 0:
		return _make(negative, _subtract_magnitudes(limbs, p_other.limbs))
	return _make(p_other.negative, _subtract_magnitudes(p_other.limbs, limbs))


func minus(p_other: RefCounted) -> RefCounted:
	return plus(p_other.negated())


func times(p_other: RefCounted) -> RefCounted:
	var other_limbs: PackedInt64Array = p_other.limbs
	var product := PackedInt64Array()
	product.resize(limbs.size() + other_limbs.size() + 1)
	for left in limbs.size():
		var carry := 0
		for right in other_limbs.size():
			var total: int = product[left + right] + limbs[left] * other_limbs[right] + carry
			product[left + right] = total & LIMB_MASK
			carry = total >> LIMB_BITS
		var place: int = left + other_limbs.size()
		while carry > 0:
			var total: int = product[place] + carry
			product[place] = total & LIMB_MASK
			carry = total >> LIMB_BITS
			place += 1
	return _make(negative != p_other.negative, product)


func times_int(p_value: int) -> RefCounted:
	return times(of(p_value))


## The quotient, truncated toward zero. p_other is not zero.
func divided_by(p_other: RefCounted) -> RefCounted:
	var quotient := PackedInt64Array()
	quotient.resize(limbs.size())
	var remainder := PackedInt64Array()
	for bit in range(limbs.size() * LIMB_BITS - 1, -1, -1):
		# remainder = remainder * 2 + this bit
		var carry := (limbs[bit / LIMB_BITS] >> (bit % LIMB_BITS)) & 1
		for index in remainder.size():
			var doubled := (remainder[index] << 1) | carry
			remainder[index] = doubled & LIMB_MASK
			carry = doubled >> LIMB_BITS
		if carry > 0:
			remainder.append(carry)
		if _compare_magnitudes(remainder, p_other.limbs) >= 0:
			remainder = _subtract_magnitudes(remainder, p_other.limbs)
			while not remainder.is_empty() and remainder[remainder.size() - 1] == 0:
				remainder.remove_at(remainder.size() - 1)
			quotient[bit / LIMB_BITS] |= 1 << (bit % LIMB_BITS)
	return _make(negative != p_other.negative, quotient)


func compared_to(p_other: RefCounted) -> int:
	if negative != p_other.negative:
		return -1 if negative else 1
	var order := _compare_magnitudes(limbs, p_other.limbs)
	return -order if negative else order


## As a 64-bit whole number; the value must fit.
func to_int() -> int:
	var value := 0
	for index in range(limbs.size() - 1, -1, -1):
		value = (value << LIMB_BITS) | limbs[index]
	return -value if negative else value

/*
 * map_trigonometry.h
 *
 * This source file is part of the V-Sekai fork of FoundationDB.
 *
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

// The sine, the cosine and the arcsine of a double, each the double nearest the true value, or no answer.
//
// The stock database takes these from the mathematics library of the machine it runs on. A library's sine may
// differ in its last digit from one machine to the next, and the map must not: the same action has to give the
// same bytes wherever it runs. So nothing here asks a library, and nothing here is floating point. A number is a
// whole count of 2^-512, and the only operations are those of whole numbers.
//
// A sine or a cosine is the sum of its series. The sum of its first terms and the size of the last one bound the
// true value from both sides, and the answer is given only when both bounds round to the same double: every
// double between them then rounds to it too, so the answer is the nearest double and no other. When the bounds
// round apart there is no answer. An arcsine is found through the sine, which rises from zero to a quarter turn:
// the doubles are searched for the two next to each other that the angle lies between, and the sine of the point
// half way says which is nearer. A quarter turn is found the same way, as where the cosine changes sign.
//
// The Lean model holds thirteen of these values in a table and proves each from the same series
// (lean/MapTrigonometry.lean). At any other argument the model gives no outcome; what is computed here is beyond
// it.
#ifndef FDBSERVER_SPATIAL_FABRIC_MAP_TRIGONOMETRY_H
#define FDBSERVER_SPATIAL_FABRIC_MAP_TRIGONOMETRY_H

#include <cstdint>
#include <cstring>

namespace spatial_fabric {

// A whole number of 576 bits, least significant limb first. As a fixed-point number its unit is 2^-512, so it
// holds a magnitude below 2^64.
constexpr int WIDE_LIMBS = 9;
constexpr int WIDE_FRACTION_LIMBS = 8;
constexpr int WIDE_FRACTION_BITS = 64 * WIDE_FRACTION_LIMBS;

struct WideNatural {
	uint64_t limbs[WIDE_LIMBS] = {};
};

inline WideNatural wide_from_small(uint64_t value) {
	WideNatural wide;
	wide.limbs[0] = value;
	return wide;
}

inline int wide_compare(const WideNatural& left, const WideNatural& right) {
	for (int limb = WIDE_LIMBS - 1; limb >= 0; limb--) {
		if (left.limbs[limb] != right.limbs[limb]) {
			return left.limbs[limb] < right.limbs[limb] ? -1 : 1;
		}
	}
	return 0;
}

// The sum, cut to the width. The callers' numbers are far below it.
inline WideNatural wide_add(const WideNatural& left, const WideNatural& right) {
	WideNatural sum;
	unsigned __int128 carry = 0;
	for (int limb = 0; limb < WIDE_LIMBS; limb++) {
		carry += static_cast<unsigned __int128>(left.limbs[limb]) + right.limbs[limb];
		sum.limbs[limb] = static_cast<uint64_t>(carry);
		carry >>= 64;
	}
	return sum;
}

// The first less the second, which must not be the greater.
inline WideNatural wide_subtract(const WideNatural& left, const WideNatural& right) {
	WideNatural difference;
	uint64_t borrow = 0;
	for (int limb = 0; limb < WIDE_LIMBS; limb++) {
		uint64_t taken = right.limbs[limb] + borrow;
		uint64_t next_borrow = (taken < borrow || left.limbs[limb] < taken) ? 1 : 0;
		difference.limbs[limb] = left.limbs[limb] - taken;
		borrow = next_borrow;
	}
	return difference;
}

// The product of two fixed-point numbers, rounded down to the unit. Both must be below 2^32.
inline WideNatural wide_multiply(const WideNatural& left, const WideNatural& right) {
	uint64_t product[2 * WIDE_LIMBS] = {};
	for (int low = 0; low < WIDE_LIMBS; low++) {
		unsigned __int128 carry = 0;
		for (int high = 0; high < WIDE_LIMBS; high++) {
			carry += static_cast<unsigned __int128>(left.limbs[low]) * right.limbs[high] + product[low + high];
			product[low + high] = static_cast<uint64_t>(carry);
			carry >>= 64;
		}
		product[low + WIDE_LIMBS] = static_cast<uint64_t>(carry);
	}
	WideNatural result;
	for (int limb = 0; limb < WIDE_LIMBS; limb++) {
		result.limbs[limb] = product[limb + WIDE_FRACTION_LIMBS];
	}
	return result;
}

// The quotient by a small divisor, rounded down.
inline WideNatural wide_divide(const WideNatural& dividend, uint64_t divisor) {
	WideNatural quotient;
	unsigned __int128 remainder = 0;
	for (int limb = WIDE_LIMBS - 1; limb >= 0; limb--) {
		remainder = (remainder << 64) | dividend.limbs[limb];
		quotient.limbs[limb] = static_cast<uint64_t>(remainder / divisor);
		remainder %= divisor;
	}
	return quotient;
}

// Half the number. The callers halve only a sum of two doubles, whose last bit is far above the unit.
inline WideNatural wide_halve(const WideNatural& number) {
	WideNatural half;
	for (int limb = 0; limb < WIDE_LIMBS; limb++) {
		uint64_t above = limb + 1 < WIDE_LIMBS ? number.limbs[limb + 1] : 0;
		half.limbs[limb] = (number.limbs[limb] >> 1) | (above << 63);
	}
	return half;
}

inline int wide_highest_bit(const WideNatural& number) {
	for (int limb = WIDE_LIMBS - 1; limb >= 0; limb--) {
		if (number.limbs[limb] != 0) {
			return 64 * limb + 63 - __builtin_clzll(number.limbs[limb]);
		}
	}
	return -1;
}

inline bool wide_bit(const WideNatural& number, int bit) {
	return ((number.limbs[bit / 64] >> (bit % 64)) & 1) != 0;
}

inline uint64_t double_bits_of(double number) {
	uint64_t bits = 0;
	std::memcpy(&bits, &number, sizeof(bits));
	return bits;
}

inline double double_of_bits(uint64_t bits) {
	double number = 0;
	std::memcpy(&number, &bits, sizeof(number));
	return number;
}

// A double from 2^-64 to below 2^32, as it is: no bit of it is lost. False for any other.
inline bool wide_from_double(double number, WideNatural& wide) {
	uint64_t bits = double_bits_of(number);
	int exponent = static_cast<int>((bits >> 52) & 0x7FF);
	if ((bits >> 63) != 0 || exponent < 1023 - 64 || exponent >= 1023 + 32) {
		return false;
	}
	uint64_t mantissa = (bits & ((uint64_t(1) << 52) - 1)) | (uint64_t(1) << 52);
	// The mantissa's lowest bit is worth 2^(exponent - 1075), which is this many units.
	int shift = exponent - 1075 + WIDE_FRACTION_BITS;
	wide = WideNatural();
	wide.limbs[shift / 64] = mantissa << (shift % 64);
	if (shift % 64 != 0) {
		wide.limbs[shift / 64 + 1] = mantissa >> (64 - shift % 64);
	}
	return true;
}

// The bits of the double nearest a fixed-point number, a tie going to the even one. False when the number is
// too small for the bits below its 53rd to say which way it rounds.
inline bool wide_round(const WideNatural& number, uint64_t& bits) {
	int highest = wide_highest_bit(number);
	if (highest < 128) {
		return false;
	}
	uint64_t mantissa = 0;
	for (int bit = highest; bit > highest - 53; bit--) {
		mantissa = (mantissa << 1) | (wide_bit(number, bit) ? 1 : 0);
	}
	bool half = wide_bit(number, highest - 53);
	bool below = false;
	for (int bit = highest - 54; bit >= 0 && !below; bit--) {
		below = wide_bit(number, bit);
	}
	if (half && (below || (mantissa & 1) != 0)) {
		mantissa++;
	}
	int exponent = highest - WIDE_FRACTION_BITS + 1023;
	if (mantissa == (uint64_t(1) << 53)) {
		mantissa >>= 1;
		exponent++;
	}
	bits = (static_cast<uint64_t>(exponent) << 52) | (mantissa & ((uint64_t(1) << 52) - 1));
	return true;
}

// A value known to lie between two fixed-point magnitudes, with its sign.
struct WideBounds {
	bool negative = false;
	WideNatural low;
	WideNatural high;
};

constexpr uint64_t TRIGONOMETRY_TERMS = 64;
// More units than every rounding of the series below can lose. Each term is rounded down twice, and carries
// what the term before it lost, times at most 16 over its divisor: no term is short by more than 12 units, and
// there are 65 of them.
constexpr uint64_t TRIGONOMETRY_SLACK = 4096;

// The sine or the cosine of a fixed-point angle of at most four, between two bounds. The terms change sign and,
// for an angle that small, shrink from the third on, so the true value is no further from the sum of the first
// 65 than the last of them is large. False when the bounds reach zero, where no sign can be given.
inline bool wide_series(const WideNatural& angle, bool cosine, WideBounds& bounds) {
	WideNatural square = wide_multiply(angle, angle);
	WideNatural term = angle;
	if (cosine) {
		term = WideNatural();
		term.limbs[WIDE_FRACTION_LIMBS] = 1;
	}
	WideNatural added = term;
	WideNatural taken;
	for (uint64_t place = 1; place <= TRIGONOMETRY_TERMS; place++) {
		uint64_t divisor = cosine ? (2 * place - 1) * (2 * place) : (2 * place) * (2 * place + 1);
		term = wide_divide(wide_multiply(term, square), divisor);
		if (place % 2 == 1) {
			taken = wide_add(taken, term);
		} else {
			added = wide_add(added, term);
		}
	}
	WideNatural radius = wide_add(term, wide_from_small(TRIGONOMETRY_SLACK));
	bounds.negative = wide_compare(added, taken) < 0;
	WideNatural magnitude = bounds.negative ? wide_subtract(taken, added) : wide_subtract(added, taken);
	if (wide_compare(magnitude, radius) <= 0) {
		return false;
	}
	bounds.low = wide_subtract(magnitude, radius);
	bounds.high = wide_add(magnitude, radius);
	return true;
}

// Below this a sine and an arcsine round to the angle itself and a cosine to one: the next term of each series
// is less than a quarter of the last bit.
constexpr double TRIGONOMETRY_SMALLEST = 0x1p-27;
constexpr double TRIGONOMETRY_LARGEST = 4;

// The bits of the double nearest the sine or the cosine of a double from 2^-27 to 4. False when it has none
// that both bounds agree on.
inline bool trigonometry_of_positive(double angle, bool cosine, bool& negative, uint64_t& bits) {
	WideNatural wide;
	WideBounds bounds;
	uint64_t high_bits = 0;
	if (!wide_from_double(angle, wide) || !wide_series(wide, cosine, bounds) || !wide_round(bounds.low, bits) ||
	    !wide_round(bounds.high, high_bits) || bits != high_bits) {
		return false;
	}
	negative = bounds.negative;
	return true;
}

// The double nearest the sine of a finite double. False past four either way, where this has no answer.
inline bool map_sine(double angle, double& sine) {
	double magnitude = angle < 0 ? -angle : angle;
	if (magnitude < TRIGONOMETRY_SMALLEST) {
		sine = angle;
		return true;
	}
	bool negative = false;
	uint64_t bits = 0;
	if (!(magnitude <= TRIGONOMETRY_LARGEST) || !trigonometry_of_positive(magnitude, false, negative, bits)) {
		return false;
	}
	sine = negative != (angle < 0) ? -double_of_bits(bits) : double_of_bits(bits);
	return true;
}

inline bool map_cosine(double angle, double& cosine) {
	double magnitude = angle < 0 ? -angle : angle;
	if (magnitude < TRIGONOMETRY_SMALLEST) {
		cosine = 1;
		return true;
	}
	bool negative = false;
	uint64_t bits = 0;
	if (!(magnitude <= TRIGONOMETRY_LARGEST) || !trigonometry_of_positive(magnitude, true, negative, bits)) {
		return false;
	}
	cosine = negative ? -double_of_bits(bits) : double_of_bits(bits);
	return true;
}

// Whether the sine (or the cosine) at a fixed-point angle is below a fixed-point value. False in `known` when the
// bounds do not say.
inline bool wide_series_below(const WideNatural& angle, bool cosine, const WideNatural& value, bool& known) {
	WideBounds bounds;
	known = false;
	if (!wide_series(angle, cosine, bounds)) {
		return false;
	}
	if (bounds.negative || wide_compare(bounds.high, value) < 0) {
		known = true;
		return true;
	}
	known = wide_compare(bounds.low, value) > 0;
	return false;
}

// Of the positive doubles from `below` to `above`, the one nearest the angle at which a function that only
// rises (the sine), or only falls (the cosine), passes `value`. The function must be on the near side of the
// value at `below` and on the far side at `above`, which is checked. Positive doubles are in the order of their
// bits, so the search halves the bits between.
inline bool nearest_crossing(double below, double above, bool cosine, const WideNatural& value, double& nearest) {
	uint64_t low = double_bits_of(below);
	uint64_t high = double_bits_of(above);
	WideNatural low_wide;
	WideNatural high_wide;
	WideNatural middle_wide;
	bool known = false;
	if (!wide_from_double(below, low_wide) || !wide_from_double(above, high_wide)) {
		return false;
	}
	// Rising: below the value at the low end and not at the high end. Falling: the other way round.
	bool low_is_below = wide_series_below(low_wide, cosine, value, known);
	if (!known || low_is_below == cosine) {
		return false;
	}
	bool high_is_below = wide_series_below(high_wide, cosine, value, known);
	if (!known || high_is_below != cosine) {
		return false;
	}
	while (high - low > 1) {
		uint64_t middle = low + (high - low) / 2;
		if (!wide_from_double(double_of_bits(middle), middle_wide)) {
			return false;
		}
		bool is_below = wide_series_below(middle_wide, cosine, value, known);
		if (!known) {
			return false;
		}
		if (is_below != cosine) {
			low = middle;
			low_wide = middle_wide;
		} else {
			high = middle;
			high_wide = middle_wide;
		}
	}
	// The angle is between two doubles next to each other. The point half way says which is nearer.
	bool is_below = wide_series_below(wide_halve(wide_add(low_wide, high_wide)), cosine, value, known);
	if (!known) {
		return false;
	}
	nearest = double_of_bits(is_below != cosine ? high : low);
	return true;
}

// The double nearest a quarter turn: where the cosine, which falls from one to two, passes zero.
inline bool map_quarter_turn(double& quarter) {
	return nearest_crossing(1, 2, true, WideNatural(), quarter);
}

// The double nearest the arcsine of a finite double. False past one either way, where there is none.
inline bool map_arcsine(double sine, double& angle) {
	double magnitude = sine < 0 ? -sine : sine;
	if (magnitude < 2 * TRIGONOMETRY_SMALLEST) {
		angle = sine;
		return true;
	}
	double quarter = 0;
	double found = 0;
	WideNatural wide;
	if (!(magnitude <= 1) || !map_quarter_turn(quarter)) {
		return false;
	}
	if (magnitude == 1) {
		found = quarter;
	} else if (!wide_from_double(magnitude, wide) ||
	           !nearest_crossing(TRIGONOMETRY_SMALLEST, quarter, false, wide, found)) {
		return false;
	}
	angle = sine < 0 ? -found : found;
	return true;
}

} // namespace spatial_fabric

#endif

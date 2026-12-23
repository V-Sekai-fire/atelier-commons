/*
 * object_json.h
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

// How the map writes a number into an object's JSON text. The form is the stock map database's (its
// Format_Double and Format_Digits, MetaversalCorp/MSF_Map_Db version-003 at 8fd13614, Apache-2.0). The
// digits come from the library the Godot engine prints numbers with.
#ifndef FDBSERVER_SPATIAL_FABRIC_OBJECT_JSON_H
#define FDBSERVER_SPATIAL_FABRIC_OBJECT_JSON_H

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <string>

#include <grisu2.h>

namespace spatial_fabric {

// The fewest decimal digits that read back as `value`, and the power of ten they are an integer times: the
// number is `digits` (as an integer of `length` digits) times ten to `decimal_exponent`. `value` is positive.
//
// The digits are first the ones the Godot engine prints (grisu2, contrib/grisu2). Those always read back as the
// number, but for about one number in 270 they are not the fewest: 751427.20723 comes out as
// 751427.2072300001. So a shorter text is tried, one digit fewer at a time, for as long as it still reads back.
// Rounding to fewer digits can only move the text further from the number, so the first that fails ends it.
template <class Number>
void shortest_digits(Number value, char* digits, int& length, int& decimal_exponent) {
	grisu2::grisu2_wrap(digits, length, decimal_exponent, value);
	while (length > 1) {
		// `value` to one digit fewer, correctly rounded, as d.ddde[+-]xx.
		char shorter[48];
		std::snprintf(shorter, sizeof(shorter), "%.*e", length - 2, static_cast<double>(value));
		Number read = sizeof(Number) == sizeof(float) ? static_cast<Number>(std::strtof(shorter, nullptr))
		                                              : static_cast<Number>(std::strtod(shorter, nullptr));
		if (read != value) {
			break;
		}
		int count = 0;
		const char* cursor = shorter;
		for (; *cursor != 'e'; cursor++) {
			if (*cursor != '.') {
				digits[count++] = *cursor;
			}
		}
		length = count;
		decimal_exponent = std::atoi(cursor + 1) - (count - 1);
	}
	// A text such as 1.50e+02 has zeros at its end that are no digits of the number.
	while (length > 1 && digits[length - 1] == '0') {
		length--;
		decimal_exponent++;
	}
}

// A number as the map writes it: a digit, the rest of the digits after a point, and a power of ten unless it is
// zero. So 150 is `1.5e+2` and 0.5 is `5e-1`; only zero and magnitudes from 1 up to 10 have no exponent. Zero of
// either sign is `0`.
//
// `value` must be finite: the map never stores anything else.
template <class Number>
std::string format_number(Number value) {
	if (value == 0) {
		return "0";
	}
	char digits[40];
	int length = 0;
	int decimal_exponent = 0;
	shortest_digits<Number>(value < 0 ? -value : value, digits, length, decimal_exponent);
	std::string text = value < 0 ? "-" : "";
	text += digits[0];
	if (length > 1) {
		text += '.';
		text.append(digits + 1, static_cast<size_t>(length - 1));
	}
	// The digits are an integer times ten to `decimal_exponent`: the first digit's own power is this.
	int exponent = decimal_exponent + length - 1;
	if (exponent != 0) {
		text += exponent > 0 ? "e+" : "e-";
		text += std::to_string(exponent > 0 ? exponent : -exponent);
	}
	return text;
}

inline std::string format_double(double value) {
	return format_number<double>(value);
}

// A single-precision column: the digits are those that read back as the same single-precision number.
inline std::string format_float(float value) {
	return format_number<float>(value);
}

inline std::string format_double_list(const double* values, size_t count) {
	std::string out = "[";
	for (size_t index = 0; index < count; index++) {
		if (index != 0) {
			out += ',';
		}
		out += format_double(values[index]);
	}
	out += ']';
	return out;
}

} // namespace spatial_fabric

#endif

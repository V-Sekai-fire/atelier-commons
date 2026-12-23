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
#include <string>

#include <grisu2.h>

namespace spatial_fabric {

// A number as the map writes it: a digit, the rest of the digits after a point, and a power of ten unless it is
// zero. So 150 is `1.5e+2` and 0.5 is `5e-1`; only zero and magnitudes from 1 up to 10 have no exponent. Zero of
// either sign is `0`.
//
// The digits are the ones the Godot engine prints (grisu2, contrib/grisu2): few enough to be short, and always
// enough that the text reads back as the same number. They are not always the fewest that would do.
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
	grisu2::grisu2_wrap(digits, length, decimal_exponent, value < 0 ? -value : value);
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

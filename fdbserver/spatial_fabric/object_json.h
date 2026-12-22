/*
 * object_json.h
 *
 * This source file is part of the FoundationDB open source project
 *
 * Copyright 2013-2026 Apple Inc. and the FoundationDB project authors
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

// How the stock map database writes a number into an object's JSON text. A client compares these texts
// byte for byte, so the arithmetic below follows MSF_Map_Db's MySQL/Functions/Format_Double.sql and
// Format_Float.sql step for step (MetaversalCorp/MSF_Map_Db at 2bbea1a0, Apache-2.0) rather than printing
// the shortest text that reads back:
//
//   - the magnitude is scaled into [1, 10) by a power of ten found by counting, and the power is written
//     as e+N or e-N; 0 and 1 are never scaled;
//   - a scaled value with no fraction is written as an integer, any other with 16 digits after the point
//     (8 for a FLOAT), rounded as MySQL's FORMAT rounds, which is as printf rounds.
#ifndef FDBSERVER_SPATIAL_FABRIC_OBJECT_JSON_H
#define FDBSERVER_SPATIAL_FABRIC_OBJECT_JSON_H

#include <cmath>
#include <cstdio>
#include <string>

namespace spatial_fabric {

// `value` must be finite: the stock columns never hold anything else (the set procedures refuse NaN).
inline std::string format_double(double value) {
	double magnitude = std::fabs(value);
	std::string sign = magnitude != value ? "-" : "";
	std::string exponent_text;
	if (magnitude != 0 && magnitude != 1) {
		int exponent = 0;
		if (magnitude < 1.0) {
			while (magnitude < std::pow(10.0, -exponent) && exponent < 310) {
				exponent++;
			}
			magnitude = magnitude * std::pow(10.0, exponent);
			exponent_text = "e-" + std::to_string(exponent);
		} else if (magnitude >= 10.0) {
			while (magnitude >= std::pow(10.0, exponent + 1) && exponent < 310) {
				exponent++;
			}
			magnitude = magnitude * std::pow(10.0, -exponent);
			exponent_text = "e+" + std::to_string(exponent);
		}
	}
	char digits[64];
	if (std::floor(magnitude) == std::ceil(magnitude)) {
		std::snprintf(digits, sizeof(digits), "%.0f", magnitude);
	} else {
		std::snprintf(digits, sizeof(digits), "%.16f", magnitude);
	}
	return sign + digits + exponent_text;
}

// The same over a FLOAT column: the running value is narrowed to single precision after each step, as a
// MySQL FLOAT variable is, while each comparison and product is carried out in double.
inline std::string format_float(float value) {
	float magnitude = std::fabs(value);
	std::string sign = magnitude != value ? "-" : "";
	std::string exponent_text;
	if (magnitude != 0 && magnitude != 1) {
		int exponent = 0;
		if (magnitude < 1.0f) {
			while (static_cast<double>(magnitude) < std::pow(10.0, -exponent) && exponent < 310) {
				exponent++;
			}
			magnitude = static_cast<float>(static_cast<double>(magnitude) * std::pow(10.0, exponent));
			exponent_text = "e-" + std::to_string(exponent);
		} else if (magnitude >= 10.0f) {
			while (static_cast<double>(magnitude) >= std::pow(10.0, exponent + 1) && exponent < 310) {
				exponent++;
			}
			magnitude = static_cast<float>(static_cast<double>(magnitude) * std::pow(10.0, -exponent));
			exponent_text = "e+" + std::to_string(exponent);
		}
	}
	char digits[64];
	if (std::floor(magnitude) == std::ceil(magnitude)) {
		std::snprintf(digits, sizeof(digits), "%.0f", static_cast<double>(magnitude));
	} else {
		std::snprintf(digits, sizeof(digits), "%.8f", static_cast<double>(magnitude));
	}
	return sign + digits + exponent_text;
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

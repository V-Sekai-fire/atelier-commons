/*
 * canonical_json.h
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

// JSON as JavaScript reads and writes it. Every JSON text the map takes in is read by these rules, and every
// JSON text it makes is written by them, so that what a client sees is what `JSON.stringify(JSON.parse(text))`
// would give it:
//
//   - a number is a double, and is written as JavaScript writes a number: 150, 0.5, 1e+21, 1e-7. An integer
//     is a number with no fraction that a double holds exactly;
//   - a string is written with `\"`, `\\`, `\b`, `\f`, `\n`, `\r`, `\t`, any other character below U+0020 as
//     `\u00xx` in lowercase, and everything else as it is;
//   - an object's members come out in JavaScript's order: those whose names are array indexes first, in
//     rising order, then the rest in the order they were first written. A name written twice keeps its first
//     place and its last value;
//   - nothing is written between tokens.
//
// The digits of a number are the fewest that read back as it, which is what JavaScript asks for: grisu2's
// (contrib/grisu2), shortened when they are not the fewest (object_json.h).
#ifndef FDBSERVER_SPATIAL_FABRIC_CANONICAL_JSON_H
#define FDBSERVER_SPATIAL_FABRIC_CANONICAL_JSON_H

#include "fdbserver/spatial_fabric/byte_text.h"
#include "fdbserver/spatial_fabric/object_json.h"

#include "rapidjson/document.h"

#include <cmath>
#include <cstdint>
#include <string>
#include <string_view>
#include <vector>

namespace spatial_fabric {

// Number::toString of ECMAScript, for a finite number.
// A number is read as JavaScript reads it, correctly rounded, and the text must be valid UTF-8: without the
// second flag the library reads a long number quickly and can be one unit in the last place off.
constexpr unsigned JAVASCRIPT_PARSE = rapidjson::kParseValidateEncodingFlag | rapidjson::kParseFullPrecisionFlag;

inline std::string format_js_number(double value) {
	if (value == 0) {
		return "0";
	}
	char digits[40];
	int length = 0;
	int decimal_exponent = 0;
	shortest_digits<double>(value < 0 ? -value : value, digits, length, decimal_exponent);
	// The number is 0.d1d2...dk times ten to `point`.
	int point = length + decimal_exponent;
	std::string text = value < 0 ? "-" : "";
	if (length <= point && point <= 21) {
		text.append(digits, static_cast<size_t>(length));
		text.append(static_cast<size_t>(point - length), '0');
	} else if (0 < point && point <= 21) {
		text.append(digits, static_cast<size_t>(point));
		text += '.';
		text.append(digits + point, static_cast<size_t>(length - point));
	} else if (-6 < point && point <= 0) {
		text += "0.";
		text.append(static_cast<size_t>(-point), '0');
		text.append(digits, static_cast<size_t>(length));
	} else {
		text += digits[0];
		if (length > 1) {
			text += '.';
			text.append(digits + 1, static_cast<size_t>(length - 1));
		}
		int exponent = point - 1;
		text += exponent < 0 ? "e-" : "e+";
		text += std::to_string(exponent < 0 ? -exponent : exponent);
	}
	return text;
}

// True when `value` is an integer JavaScript holds exactly, with it in `integer`.
inline bool js_safe_integer(double value, int64_t& integer) {
	const double limit = 9007199254740991.0; // 2^53 - 1
	if (!(value >= -limit && value <= limit) || std::floor(value) != value) {
		return false;
	}
	integer = static_cast<int64_t>(value);
	return true;
}

// True, with the index, when a member's name is an array index to JavaScript: a decimal number below 2^32 - 1
// written with no leading zero.
inline bool js_array_index(std::string_view name, uint64_t& index) {
	if (name.empty() || name.size() > 10 || (name.size() > 1 && name[0] == '0')) {
		return false;
	}
	index = 0;
	for (char digit : name) {
		if (digit < '0' || digit > '9') {
			return false;
		}
		index = index * 10 + static_cast<uint64_t>(digit - '0');
	}
	return index < 4294967295ULL;
}

// Appends `value` as JavaScript would write it. False when it holds a number JavaScript has no text for,
// which a parser that refuses NaN and infinity never yields.
inline bool append_canonical_json(std::string& out, const rapidjson::Value& value) {
	switch (value.GetType()) {
	case rapidjson::kNullType:
		out += "null";
		return true;
	case rapidjson::kFalseType:
		out += "false";
		return true;
	case rapidjson::kTrueType:
		out += "true";
		return true;
	case rapidjson::kStringType:
		append_json_string(out, std::string_view(value.GetString(), value.GetStringLength()));
		return true;
	case rapidjson::kNumberType: {
		double number = value.GetDouble();
		if (!std::isfinite(number)) {
			return false;
		}
		out += format_js_number(number);
		return true;
	}
	case rapidjson::kArrayType: {
		out += '[';
		for (rapidjson::SizeType index = 0; index < value.Size(); index++) {
			if (index != 0) {
				out += ',';
			}
			if (!append_canonical_json(out, value[index])) {
				return false;
			}
		}
		out += ']';
		return true;
	}
	case rapidjson::kObjectType:
		break;
	}
	// One entry a name, in the place the name was first written, holding the value last written under it.
	struct Member {
		std::string_view name;
		const rapidjson::Value* value;
		bool is_index;
		uint64_t index;
	};
	std::vector<Member> members;
	for (rapidjson::Value::ConstMemberIterator member = value.MemberBegin(); member != value.MemberEnd(); ++member) {
		std::string_view name(member->name.GetString(), member->name.GetStringLength());
		bool seen = false;
		for (Member& earlier : members) {
			if (earlier.name == name) {
				earlier.value = &member->value;
				seen = true;
				break;
			}
		}
		if (!seen) {
			Member entry{ name, &member->value, false, 0 };
			entry.is_index = js_array_index(name, entry.index);
			members.push_back(entry);
		}
	}
	out += '{';
	bool first = true;
	// Two passes over a list that is short: the indexes in rising order, then the names as they came.
	uint64_t last_index = 0;
	for (;;) {
		const Member* next = nullptr;
		for (const Member& member : members) {
			if (member.is_index && (first || member.index > last_index) &&
			    (next == nullptr || member.index < next->index)) {
				next = &member;
			}
		}
		if (next == nullptr) {
			break;
		}
		out += first ? "" : ",";
		first = false;
		last_index = next->index;
		append_json_string(out, next->name);
		out += ':';
		if (!append_canonical_json(out, *next->value)) {
			return false;
		}
	}
	for (const Member& member : members) {
		if (member.is_index) {
			continue;
		}
		out += first ? "" : ",";
		first = false;
		append_json_string(out, member.name);
		out += ':';
		if (!append_canonical_json(out, *member.value)) {
			return false;
		}
	}
	out += '}';
	return true;
}

// Reads `text` as JSON and writes it back as JavaScript would. False when it is not JSON.
inline bool canonical_json(std::string_view text, std::string& out) {
	rapidjson::Document document;
	document.Parse<JAVASCRIPT_PARSE>(text.data(), text.size());
	out.clear();
	return !document.HasParseError() && append_canonical_json(out, document);
}

} // namespace spatial_fabric

#endif

/*
 * byte_text.h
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

// Text encodings the spatial fabric codecs share: base64 in both alphabets, lowercase hex, and JSON
// string quoting. Standard library only.
#ifndef FDBSERVER_SPATIAL_FABRIC_BYTE_TEXT_H
#define FDBSERVER_SPATIAL_FABRIC_BYTE_TEXT_H

#include <cstdint>
#include <string>
#include <string_view>

namespace spatial_fabric {

inline std::string encode_base64(std::string_view bytes, bool url_alphabet, bool padded) {
	const char* table = url_alphabet ? "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
	                                 : "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
	std::string out;
	out.reserve((bytes.size() + 2) / 3 * 4);
	for (size_t offset = 0; offset < bytes.size(); offset += 3) {
		size_t remaining = bytes.size() - offset;
		uint32_t bits = static_cast<uint32_t>(static_cast<uint8_t>(bytes[offset])) << 16;
		if (remaining > 1) {
			bits |= static_cast<uint32_t>(static_cast<uint8_t>(bytes[offset + 1])) << 8;
		}
		if (remaining > 2) {
			bits |= static_cast<uint8_t>(bytes[offset + 2]);
		}
		out += table[(bits >> 18) & 63];
		out += table[(bits >> 12) & 63];
		if (remaining > 1) {
			out += table[(bits >> 6) & 63];
		} else if (padded) {
			out += '=';
		}
		if (remaining > 2) {
			out += table[bits & 63];
		} else if (padded) {
			out += '=';
		}
	}
	return out;
}

inline int base64_digit(char character, bool url_alphabet) {
	if (character >= 'A' && character <= 'Z') {
		return character - 'A';
	}
	if (character >= 'a' && character <= 'z') {
		return character - 'a' + 26;
	}
	if (character >= '0' && character <= '9') {
		return character - '0' + 52;
	}
	if (character == (url_alphabet ? '-' : '+')) {
		return 62;
	}
	if (character == (url_alphabet ? '_' : '/')) {
		return 63;
	}
	return -1;
}

// Padding is optional in either alphabet, but where present it must be exactly what the length calls for,
// and the unused low bits of the last digit must be zero: one byte string has one accepted spelling.
inline bool decode_base64(std::string_view text, bool url_alphabet, std::string& out) {
	out.clear();
	size_t length = text.size();
	size_t padding = 0;
	while (length > 0 && text[length - 1] == '=') {
		length--;
		padding++;
	}
	size_t tail = length % 4;
	if (tail == 1 || padding > 2 || (padding != 0 && (tail + padding) != 4)) {
		return false;
	}
	out.reserve(length / 4 * 3 + 2);
	uint32_t bits = 0;
	int held = 0;
	for (size_t index = 0; index < length; index++) {
		int digit = base64_digit(text[index], url_alphabet);
		if (digit < 0) {
			return false;
		}
		bits = (bits << 6) | static_cast<uint32_t>(digit);
		held += 6;
		if (held >= 8) {
			held -= 8;
			out += static_cast<char>((bits >> held) & 0xFF);
		}
	}
	return (bits & ((1u << held) - 1)) == 0;
}

inline std::string encode_hex(std::string_view bytes) {
	const char* digits = "0123456789abcdef";
	std::string out;
	out.reserve(bytes.size() * 2);
	for (char byte : bytes) {
		out += digits[(static_cast<uint8_t>(byte) >> 4) & 15];
		out += digits[static_cast<uint8_t>(byte) & 15];
	}
	return out;
}

inline std::string to_lowercase(std::string_view text) {
	std::string out(text);
	for (char& character : out) {
		if (character >= 'A' && character <= 'Z') {
			character = static_cast<char>(character - 'A' + 'a');
		}
	}
	return out;
}

// Appends `text` as a JSON string, quotes included, escaped as JavaScript's JSON.stringify escapes it: the
// quote and the backslash, the five control characters that have a short form, and any other byte below 0x20
// as \u00XX in lowercase hex. Bytes at or above 0x80 pass through, so UTF-8 stays UTF-8.
inline void append_json_string(std::string& out, std::string_view text) {
	const char* digits = "0123456789abcdef";
	out += '"';
	for (char character : text) {
		uint8_t byte = static_cast<uint8_t>(character);
		switch (character) {
		case '"':
			out += "\\\"";
			break;
		case '\\':
			out += "\\\\";
			break;
		case '\n':
			out += "\\n";
			break;
		case '\r':
			out += "\\r";
			break;
		case '\t':
			out += "\\t";
			break;
		case '\b':
			out += "\\b";
			break;
		case '\f':
			out += "\\f";
			break;
		default:
			if (byte < 0x20) {
				out += "\\u00";
				out += digits[byte >> 4];
				out += digits[byte & 15];
			} else {
				out += character;
			}
		}
	}
	out += '"';
}

} // namespace spatial_fabric

#endif

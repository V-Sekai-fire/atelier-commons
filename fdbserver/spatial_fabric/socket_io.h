/*
 * socket_io.h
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

// Socket.IO protocol 5 packets (what Socket.IO v4 speaks), as the data of an Engine.IO message packet:
//
//   <type>[<namespace>,][<acknowledgement id>][<JSON>]
//
// Binary packets (types 5 and 6) are refused: the map service carries JSON only.
#ifndef FDBSERVER_SPATIAL_FABRIC_SOCKET_IO_H
#define FDBSERVER_SPATIAL_FABRIC_SOCKET_IO_H

#include "fdbserver/spatial_fabric/byte_text.h"

#include "fdbserver/spatial_fabric/canonical_json.h"

#include "rapidjson/document.h"

#include <cstdint>
#include <string>
#include <string_view>

namespace spatial_fabric {

enum class SocketIoType : char {
	connect = '0',
	disconnect = '1',
	event = '2',
	acknowledgement = '3',
	connect_error = '4'
};

struct SocketIoPacket {
	SocketIoType type = SocketIoType::event;
	std::string name_space = "/";
	bool has_identifier = false;
	uint64_t identifier = 0;
	std::string data; // JSON text, or empty
};

inline bool parse_socket_io_packet(std::string_view text, SocketIoPacket& packet) {
	if (text.empty() || text[0] < '0' || text[0] > '4') {
		return false;
	}
	packet = SocketIoPacket();
	packet.type = static_cast<SocketIoType>(text[0]);
	size_t offset = 1;
	if (offset < text.size() && text[offset] == '/') {
		size_t comma = text.find(',', offset);
		if (comma == std::string_view::npos) {
			packet.name_space = std::string(text.substr(offset));
			return true;
		}
		packet.name_space = std::string(text.substr(offset, comma - offset));
		offset = comma + 1;
	}
	size_t digits_begin = offset;
	while (offset < text.size() && text[offset] >= '0' && text[offset] <= '9') {
		// Nineteen digits always fit; a longer identifier is not one a client would send.
		if (offset - digits_begin >= 19) {
			return false;
		}
		packet.identifier = packet.identifier * 10 + static_cast<uint64_t>(text[offset] - '0');
		offset++;
	}
	packet.has_identifier = offset > digits_begin;
	packet.data = std::string(text.substr(offset));
	return true;
}

inline std::string encode_socket_io_packet(const SocketIoPacket& packet) {
	std::string out;
	out += static_cast<char>(packet.type);
	if (packet.name_space != "/") {
		out += packet.name_space;
		out += ',';
	}
	if (packet.has_identifier) {
		out += std::to_string(packet.identifier);
	}
	out += packet.data;
	return out;
}

// `value` as JavaScript would write it (canonical_json.h). Empty when it holds a number JavaScript cannot write.
inline std::string serialize_json(const rapidjson::Value& value) {
	std::string text;
	if (!append_canonical_json(text, value)) {
		text.clear();
	}
	return text;
}

struct SocketIoEvent {
	std::string name;
	bool has_argument = false;
	std::string argument; // JSON text of the first argument
};

// The text of the first argument of an event whose data is known to be a JSON array of a name and at least
// one argument: the bytes as they were sent, not a re-writing of them. An answer or an event is compared
// byte for byte by its reader, and the stock texts have spaces a writer would not put back.
inline std::string first_argument_text(std::string_view data) {
	size_t offset = data.find('"');
	// Past the name: a string, in which a backslash takes the next character with it.
	for (offset++; offset < data.size() && data[offset] != '"'; offset++) {
		if (data[offset] == '\\') {
			offset++;
		}
	}
	offset = data.find(',', offset);
	if (offset == std::string_view::npos) {
		return std::string();
	}
	offset++;
	while (offset < data.size() &&
	       (data[offset] == ' ' || data[offset] == '\t' || data[offset] == '\r' || data[offset] == '\n')) {
		offset++;
	}
	// To the comma or bracket that ends the argument at the list's own depth.
	size_t begin = offset;
	int depth = 0;
	bool quoted = false;
	for (; offset < data.size(); offset++) {
		char character = data[offset];
		if (quoted) {
			if (character == '\\') {
				offset++;
			} else if (character == '"') {
				quoted = false;
			}
		} else if (character == '"') {
			quoted = true;
		} else if (character == '{' || character == '[') {
			depth++;
		} else if (character == '}' || character == ']') {
			if (depth == 0) {
				break;
			}
			depth--;
		} else if (character == ',' && depth == 0) {
			break;
		}
	}
	size_t end = offset < data.size() ? offset : data.size();
	while (end > begin &&
	       (data[end - 1] == ' ' || data[end - 1] == '\t' || data[end - 1] == '\r' || data[end - 1] == '\n')) {
		end--;
	}
	return std::string(data.substr(begin, end - begin));
}

// The data of an EVENT packet is a JSON array whose first element names the event.
inline bool parse_socket_io_event(std::string_view data, SocketIoEvent& event) {
	rapidjson::Document document;
	document.Parse(data.data(), data.size());
	if (document.HasParseError() || !document.IsArray() || document.Size() == 0 || !document[0].IsString()) {
		return false;
	}
	event.name = std::string(document[0].GetString(), document[0].GetStringLength());
	event.has_argument = document.Size() > 1;
	event.argument = event.has_argument ? first_argument_text(data) : std::string();
	return true;
}

inline std::string encode_socket_io_event_data(std::string_view name, std::string_view argument_json) {
	std::string out = "[";
	append_json_string(out, name);
	if (!argument_json.empty()) {
		out += ',';
		out.append(argument_json);
	}
	out += ']';
	return out;
}

inline std::string encode_socket_io_acknowledgement_data(std::string_view result_json) {
	std::string out = "[";
	out.append(result_json);
	out += ']';
	return out;
}

// What a client hands an action is a flat object, or a string holding the JSON of one (the stock service
// parses such a string). Returns the object's JSON text as JavaScript would write it, or false when it is neither.
inline bool normalize_action_data(std::string_view argument_json, std::string& object_json) {
	rapidjson::Document document;
	document.Parse<rapidjson::kParseValidateEncodingFlag>(argument_json.data(), argument_json.size());
	if (document.HasParseError()) {
		return false;
	}
	if (document.IsObject()) {
		object_json = serialize_json(document);
		return true;
	}
	if (!document.IsString()) {
		return false;
	}
	rapidjson::Document inner;
	inner.Parse<rapidjson::kParseValidateEncodingFlag>(document.GetString(), document.GetStringLength());
	if (inner.HasParseError() || !inner.IsObject()) {
		return false;
	}
	object_json = serialize_json(inner);
	return true;
}

} // namespace spatial_fabric

#endif

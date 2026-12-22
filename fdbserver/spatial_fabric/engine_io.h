/*
 * engine_io.h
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

// Engine.IO protocol 4 packets, as text: one type character, then the data. A carrier delivers one packet
// per message (a WebSocket text message, or one reassembled datagram message), so there is no payload
// framing here.
#ifndef FDBSERVER_SPATIAL_FABRIC_ENGINE_IO_H
#define FDBSERVER_SPATIAL_FABRIC_ENGINE_IO_H

#include "fdbserver/spatial_fabric/byte_text.h"

#include <cstdint>
#include <string>
#include <string_view>

namespace spatial_fabric {

enum class EngineIoType : char {
	open = '0',
	close = '1',
	ping = '2',
	pong = '3',
	message = '4',
	upgrade = '5',
	noop = '6'
};

struct EngineIoPacket {
	EngineIoType type = EngineIoType::noop;
	std::string data;
};

inline bool parse_engine_io_packet(std::string_view text, EngineIoPacket& packet) {
	if (text.empty() || text[0] < '0' || text[0] > '6') {
		return false;
	}
	packet.type = static_cast<EngineIoType>(text[0]);
	packet.data = std::string(text.substr(1));
	return true;
}

inline std::string encode_engine_io_packet(EngineIoType type, std::string_view data) {
	std::string out;
	out.reserve(data.size() + 1);
	out += static_cast<char>(type);
	out.append(data);
	return out;
}

// `upgrades` is empty: each carrier is its own transport and nothing is upgraded from.
inline std::string encode_engine_io_open(std::string_view session_identifier,
                                         uint32_t ping_interval_milliseconds,
                                         uint32_t ping_timeout_milliseconds,
                                         uint32_t maximum_payload) {
	std::string out = "0{\"sid\":";
	append_json_string(out, session_identifier);
	out += ",\"upgrades\":[],\"pingInterval\":" + std::to_string(ping_interval_milliseconds);
	out += ",\"pingTimeout\":" + std::to_string(ping_timeout_milliseconds);
	out += ",\"maxPayload\":" + std::to_string(maximum_payload) + "}";
	return out;
}

} // namespace spatial_fabric

#endif

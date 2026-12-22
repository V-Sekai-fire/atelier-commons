/*
 * web_socket_carrier.h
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

// The WebSocket carrier, both ends, over bytes: no socket here. A connection is fed the bytes that arrived
// and gives back the Engine.IO packets they held; it is handed packets to send and gives back bytes.
//
// The server end is also the map's HTTP face, since both arrive on the one port: a request that is not the
// Socket.IO upgrade is handed back to the caller as a file request, to be answered from the map's files.
#ifndef FDBSERVER_SPATIAL_FABRIC_WEB_SOCKET_CARRIER_H
#define FDBSERVER_SPATIAL_FABRIC_WEB_SOCKET_CARRIER_H

#include "fdbserver/spatial_fabric/http_request.h"
#include "fdbserver/spatial_fabric/web_socket_frame.h"

#include <cstdint>
#include <string>
#include <string_view>
#include <vector>

namespace spatial_fabric {

inline bool query_has(std::string_view query, std::string_view pair) {
	size_t offset = 0;
	while (offset <= query.size()) {
		size_t end = query.find('&', offset);
		if (end == std::string_view::npos) {
			end = query.size();
		}
		if (query.substr(offset, end - offset) == pair) {
			return true;
		}
		offset = end + 1;
	}
	return false;
}

struct ServerInput {
	std::vector<std::string> packets; // Engine.IO packets that arrived, in order
	std::vector<HttpRequest> files; // requests that are not the upgrade: the caller answers each with `respond`
};

class WebSocketServerEnd {
public:
	explicit WebSocketServerEnd(uint64_t maximum_message) : maximum_message(maximum_message), joiner(maximum_message) {}

	ServerInput on_bytes(std::string_view bytes) {
		ServerInput input;
		if (closed_flag) {
			return input;
		}
		inbound.append(bytes);
		while (!upgraded_flag && !closed_flag) {
			HttpParseResult parsed = parse_http_request(inbound);
			if (parsed.status == ParseStatus::incomplete) {
				return input;
			}
			if (parsed.status == ParseStatus::invalid) {
				refuse(parsed.error_status, "Bad Request");
				return input;
			}
			inbound.erase(0, parsed.consumed);
			if (parsed.request.path != "/socket.io/") {
				input.files.push_back(std::move(parsed.request));
				continue;
			}
			accept_upgrade(parsed.request);
		}
		if (closed_flag) {
			return input;
		}
		WebSocketDecodeResult decoded = decode_web_socket_frames(inbound, true, maximum_message);
		inbound.erase(0, decoded.consumed);
		for (const WebSocketFrame& frame : decoded.frames) {
			WebSocketFrame message;
			bool whole = false;
			if (!joiner.add(frame, message, whole)) {
				decoded.invalid = true;
				break;
			}
			if (!whole) {
				continue;
			}
			if (message.opcode == WEB_SOCKET_TEXT) {
				input.packets.push_back(std::move(message.payload));
			} else if (message.opcode == WEB_SOCKET_PING) {
				outbound += encode_web_socket_frame(WEB_SOCKET_PONG, message.payload, nullptr);
			} else if (message.opcode == WEB_SOCKET_CLOSE) {
				outbound += encode_web_socket_frame(WEB_SOCKET_CLOSE, message.payload, nullptr);
				closed_flag = true;
				break;
			} else if (message.opcode == WEB_SOCKET_BINARY) {
				// The map carries text only.
				decoded.invalid = true;
				break;
			}
		}
		if (decoded.invalid) {
			// 1002: protocol error.
			outbound += encode_web_socket_frame(WEB_SOCKET_CLOSE, std::string("\x03\xea", 2), nullptr);
			closed_flag = true;
		}
		return input;
	}

	void send_packet(std::string_view packet) {
		if (upgraded_flag && !closed_flag) {
			outbound += encode_web_socket_frame(WEB_SOCKET_TEXT, packet, nullptr);
		}
	}

	// The answer to a file request. The connection stays open for the next request.
	void respond(int status, std::string_view reason, std::string_view content_type, std::string_view body) {
		std::vector<HttpHeader> headers = { HttpHeader{ "Access-Control-Allow-Origin", "*" } };
		if (!content_type.empty()) {
			headers.push_back(HttpHeader{ "Content-Type", std::string(content_type) });
		}
		outbound += format_http_response(status, reason, headers, body);
	}

	std::string take_outbound() {
		std::string taken;
		taken.swap(outbound);
		return taken;
	}

	bool upgraded() const { return upgraded_flag; }
	bool closed() const { return closed_flag; }

	// A gate's planted defect: answer the upgrade with an accept value for some other key.
	bool plant_wrong_accept = false;

private:
	void refuse(int status, const char* reason) {
		outbound += format_http_response(status, reason, { HttpHeader{ "Connection", "close" } }, "");
		closed_flag = true;
	}

	// Only this is served on the Socket.IO path: a WebSocket upgrade for Engine.IO protocol 4. Long-polling,
	// which the same path carries on a stock server, is not.
	void accept_upgrade(const HttpRequest& request) {
		const std::string* upgrade = find_header(request, "upgrade");
		const std::string* connection = find_header(request, "connection");
		const std::string* version = find_header(request, "sec-websocket-version");
		const std::string* key = find_header(request, "sec-websocket-key");
		std::string key_bytes;
		if (request.method != "GET" || !query_has(request.query, "EIO=4") ||
		    !query_has(request.query, "transport=websocket") || upgrade == nullptr ||
		    to_lowercase(*upgrade) != "websocket" || connection == nullptr ||
		    !header_has_token(*connection, "upgrade") || version == nullptr || *version != "13" || key == nullptr ||
		    !decode_base64(*key, false, key_bytes) || key_bytes.size() != 16) {
			refuse(400, "Bad Request");
			return;
		}
		std::string accept = web_socket_accept_key(plant_wrong_accept ? std::string("AAAAAAAAAAAAAAAAAAAAAA==") : *key);
		outbound +=
		    "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: " +
		    accept + "\r\n\r\n";
		upgraded_flag = true;
	}

	uint64_t maximum_message;
	WebSocketMessageJoiner joiner;
	std::string inbound;
	std::string outbound;
	bool upgraded_flag = false;
	bool closed_flag = false;
};

class WebSocketClientEnd {
public:
	explicit WebSocketClientEnd(uint64_t maximum_message) : maximum_message(maximum_message), joiner(maximum_message) {}

	// `key` is sixteen bytes the caller drew for this connection.
	void start(std::string_view host, std::string_view key) {
		key_text = encode_base64(key, false, true);
		outbound +=
		    "GET /socket.io/?EIO=4&transport=websocket HTTP/1.1\r\nHost: " + std::string(host) +
		    "\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: " +
		    key_text + "\r\n\r\n";
	}

	std::vector<std::string> on_bytes(std::string_view bytes) {
		std::vector<std::string> packets;
		if (failed_flag || closed_flag) {
			return packets;
		}
		inbound.append(bytes);
		if (!upgraded_flag) {
			size_t head_end = inbound.find("\r\n\r\n");
			if (head_end == std::string::npos) {
				return packets;
			}
			std::string head = inbound.substr(0, head_end + 2);
			inbound.erase(0, head_end + 4);
			// The server must prove it read this key: any other accept value is not this connection's answer.
			std::string expected = "sec-websocket-accept: " + to_lowercase(web_socket_accept_key(key_text)) + "\r\n";
			if (head.rfind("HTTP/1.1 101 ", 0) != 0 || to_lowercase(head).find(expected) == std::string::npos) {
				failed_flag = true;
				return packets;
			}
			upgraded_flag = true;
		}
		WebSocketDecodeResult decoded = decode_web_socket_frames(inbound, false, maximum_message);
		inbound.erase(0, decoded.consumed);
		for (const WebSocketFrame& frame : decoded.frames) {
			WebSocketFrame message;
			bool whole = false;
			if (!joiner.add(frame, message, whole)) {
				decoded.invalid = true;
				break;
			}
			if (!whole) {
				continue;
			}
			if (message.opcode == WEB_SOCKET_TEXT) {
				packets.push_back(std::move(message.payload));
			} else if (message.opcode == WEB_SOCKET_CLOSE) {
				closed_flag = true;
				break;
			}
		}
		if (decoded.invalid) {
			failed_flag = true;
		}
		return packets;
	}

	// `mask` is four bytes the caller drew for this frame.
	void send_packet(std::string_view packet, const uint8_t* mask) {
		if (upgraded_flag && !closed_flag && !failed_flag) {
			outbound += encode_web_socket_frame(WEB_SOCKET_TEXT, packet, plant_unmasked ? nullptr : mask);
		}
	}

	void send_frame(uint8_t opcode, std::string_view payload, const uint8_t* mask) {
		outbound += encode_web_socket_frame(opcode, payload, mask);
	}

	std::string take_outbound() {
		std::string taken;
		taken.swap(outbound);
		return taken;
	}

	bool upgraded() const { return upgraded_flag; }
	bool failed() const { return failed_flag; }
	bool closed() const { return closed_flag; }

	// A gate's planted defect: send frames with no mask, as a client must not.
	bool plant_unmasked = false;

private:
	uint64_t maximum_message;
	WebSocketMessageJoiner joiner;
	std::string key_text;
	std::string inbound;
	std::string outbound;
	bool upgraded_flag = false;
	bool failed_flag = false;
	bool closed_flag = false;
};

} // namespace spatial_fabric

#endif

/*
 * web_socket_carrier.h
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

// The WebSocket carrier, both ends, as state machines (state_machine.h) over bytes: no socket here. An end is
// given the bytes that arrived and says which Engine.IO packets they held; it is given packets and says which
// bytes to write.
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

class WebSocketServerEnd {
public:
	// awaiting_request: HTTP requests are read, until one is the upgrade. open: frames.
	enum class State { awaiting_request, open, closed };
	enum class EventKind { bytes, send, respond, close };
	struct Event {
		EventKind kind = EventKind::close;
		std::string text; // bytes: what arrived. send: an Engine.IO packet. respond: the body.
		int status = 0; // respond: the answer to the file request last handed out
		std::string reason;
		std::string content_type;
		std::vector<HttpHeader> headers; // respond: sent as they are, after the two every answer has
	};
	// write: bytes for the connection. packet: an Engine.IO packet that arrived. file: a request that is not
	// the upgrade, to be answered with `respond`. upgraded: the session may begin. closed: said once.
	enum class ActionKind { write, packet, file, upgraded, closed };
	struct Action {
		ActionKind kind = ActionKind::closed;
		std::string text;
		HttpRequest request;
	};

	explicit WebSocketServerEnd(uint64_t maximum_message) : maximum_message(maximum_message), joiner(maximum_message) {}

	State state = State::awaiting_request;
	bool stopped() const { return false; }

	static bool timer_request(const Action&, int&, double&) { return false; }
	static Event timeout_event(int) { return Event(); }

	std::vector<Action> handle_event(const Event& event) {
		std::vector<Action> actions;
		if (state == State::closed) {
			return actions;
		}
		switch (event.kind) {
		case EventKind::send:
			if (state == State::open) {
				actions.push_back(write(encode_web_socket_frame(WEB_SOCKET_TEXT, event.text, nullptr)));
			}
			return actions;
		case EventKind::respond: {
			// The connection stays open for the next request.
			std::vector<HttpHeader> headers = { HttpHeader{ "Access-Control-Allow-Origin", "*" } };
			if (!event.content_type.empty()) {
				headers.push_back(HttpHeader{ "Content-Type", event.content_type });
			}
			headers.insert(headers.end(), event.headers.begin(), event.headers.end());
			actions.push_back(write(format_http_response(event.status, event.reason, headers, event.text)));
			return actions;
		}
		case EventKind::close:
			// 1000: the session above is over.
			if (state == State::open) {
				actions.push_back(
				    write(encode_web_socket_frame(WEB_SOCKET_CLOSE, std::string("\x03\xe8", 2), nullptr)));
			}
			close(actions);
			return actions;
		case EventKind::bytes:
			break;
		}
		inbound.append(event.text);
		while (state == State::awaiting_request) {
			HttpParseResult parsed = parse_http_request(inbound);
			if (parsed.status == ParseStatus::incomplete) {
				return actions;
			}
			if (parsed.status == ParseStatus::invalid) {
				refuse(parsed.error_status, "Bad Request", actions);
				return actions;
			}
			inbound.erase(0, parsed.consumed);
			if (parsed.request.path != "/socket.io/") {
				Action file;
				file.kind = ActionKind::file;
				file.request = std::move(parsed.request);
				actions.push_back(std::move(file));
				continue;
			}
			accept_upgrade(parsed.request, actions);
		}
		if (state == State::closed) {
			return actions;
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
				Action packet;
				packet.kind = ActionKind::packet;
				packet.text = std::move(message.payload);
				actions.push_back(std::move(packet));
			} else if (message.opcode == WEB_SOCKET_PING) {
				actions.push_back(write(encode_web_socket_frame(WEB_SOCKET_PONG, message.payload, nullptr)));
			} else if (message.opcode == WEB_SOCKET_CLOSE) {
				actions.push_back(write(encode_web_socket_frame(WEB_SOCKET_CLOSE, message.payload, nullptr)));
				close(actions);
				return actions;
			} else if (message.opcode == WEB_SOCKET_BINARY) {
				// The map carries text only.
				decoded.invalid = true;
				break;
			}
		}
		if (decoded.invalid) {
			// 1002: protocol error.
			actions.push_back(write(encode_web_socket_frame(WEB_SOCKET_CLOSE, std::string("\x03\xea", 2), nullptr)));
			close(actions);
		}
		return actions;
	}

	// A gate's planted defect: answer the upgrade with an accept value for some other key.
	bool plant_wrong_accept = false;

private:
	static Action write(std::string bytes) {
		Action action;
		action.kind = ActionKind::write;
		action.text = std::move(bytes);
		return action;
	}

	void close(std::vector<Action>& actions) {
		state = State::closed;
		Action action;
		action.kind = ActionKind::closed;
		actions.push_back(std::move(action));
	}

	void refuse(int status, const char* reason, std::vector<Action>& actions) {
		actions.push_back(write(format_http_response(status, reason, { HttpHeader{ "Connection", "close" } }, "")));
		close(actions);
	}

	// Only this is served on the Socket.IO path: a WebSocket upgrade for Engine.IO protocol 4. Long-polling,
	// which the same path carries on a stock server, is not.
	void accept_upgrade(const HttpRequest& request, std::vector<Action>& actions) {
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
			refuse(400, "Bad Request", actions);
			return;
		}
		std::string accept = web_socket_accept_key(plant_wrong_accept ? std::string("AAAAAAAAAAAAAAAAAAAAAA==") : *key);
		actions.push_back(write(
		    "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: " +
		    accept + "\r\n\r\n"));
		state = State::open;
		Action upgraded;
		upgraded.kind = ActionKind::upgraded;
		actions.push_back(std::move(upgraded));
	}

	uint64_t maximum_message;
	WebSocketMessageJoiner joiner;
	std::string inbound;
};

class WebSocketClientEnd {
public:
	// idle: not started. awaiting_response: the upgrade was asked for. failed: the server's answer was not this
	// connection's, or its frames were not frames.
	enum class State { idle, awaiting_response, open, failed, closed };
	enum class EventKind { start, bytes, send, frame };
	struct Event {
		EventKind kind = EventKind::start;
		std::string text; // start: the host. bytes: what arrived. send: an Engine.IO packet. frame: its payload.
		std::string key; // start: sixteen bytes the caller drew for this connection
		uint8_t opcode = 0; // frame
		uint8_t mask[4] = { 0, 0, 0, 0 }; // send, frame: four bytes the caller drew for this frame
	};
	// write: bytes for the connection. packet: an Engine.IO packet that arrived. ended: the connection failed
	// or was closed, said once.
	enum class ActionKind { write, packet, ended };
	struct Action {
		ActionKind kind = ActionKind::ended;
		std::string text;
	};

	explicit WebSocketClientEnd(uint64_t maximum_message) : maximum_message(maximum_message), joiner(maximum_message) {}

	State state = State::idle;
	bool stopped() const { return false; }

	static bool timer_request(const Action&, int&, double&) { return false; }
	static Event timeout_event(int) { return Event(); }

	std::vector<Action> handle_event(const Event& event) {
		std::vector<Action> actions;
		switch (event.kind) {
		case EventKind::start:
			if (state != State::idle) {
				return actions;
			}
			state = State::awaiting_response;
			key_text = encode_base64(event.key, false, true);
			actions.push_back(write(
			    "GET /socket.io/?EIO=4&transport=websocket HTTP/1.1\r\nHost: " + event.text +
			    "\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: " +
			    key_text + "\r\n\r\n"));
			return actions;
		case EventKind::send:
			if (state == State::open) {
				actions.push_back(
				    write(encode_web_socket_frame(WEB_SOCKET_TEXT, event.text, plant_unmasked ? nullptr : event.mask)));
			}
			return actions;
		case EventKind::frame:
			if (state == State::open) {
				actions.push_back(write(encode_web_socket_frame(event.opcode, event.text, event.mask)));
			}
			return actions;
		case EventKind::bytes:
			break;
		}
		if (state != State::awaiting_response && state != State::open) {
			return actions;
		}
		inbound.append(event.text);
		if (state == State::awaiting_response) {
			size_t head_end = inbound.find("\r\n\r\n");
			if (head_end == std::string::npos) {
				return actions;
			}
			std::string head = inbound.substr(0, head_end + 2);
			inbound.erase(0, head_end + 4);
			// The server must prove it read this key: any other accept value is not this connection's answer.
			std::string expected = "sec-websocket-accept: " + to_lowercase(web_socket_accept_key(key_text)) + "\r\n";
			if (head.rfind("HTTP/1.1 101 ", 0) != 0 || to_lowercase(head).find(expected) == std::string::npos) {
				end(State::failed, actions);
				return actions;
			}
			state = State::open;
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
				Action packet;
				packet.kind = ActionKind::packet;
				packet.text = std::move(message.payload);
				actions.push_back(std::move(packet));
			} else if (message.opcode == WEB_SOCKET_CLOSE) {
				end(State::closed, actions);
				return actions;
			}
		}
		if (decoded.invalid) {
			end(State::failed, actions);
		}
		return actions;
	}

	// A gate's planted defect: send frames with no mask, as a client must not.
	bool plant_unmasked = false;

private:
	static Action write(std::string bytes) {
		Action action;
		action.kind = ActionKind::write;
		action.text = std::move(bytes);
		return action;
	}

	void end(State ended, std::vector<Action>& actions) {
		state = ended;
		Action action;
		action.kind = ActionKind::ended;
		actions.push_back(std::move(action));
	}

	uint64_t maximum_message;
	WebSocketMessageJoiner joiner;
	std::string key_text;
	std::string inbound;
};

} // namespace spatial_fabric

#endif

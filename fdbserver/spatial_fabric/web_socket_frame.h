/*
 * web_socket_frame.h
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

// RFC 6455 framing over byte buffers: the accept key, frames in both directions, and the joining of a
// fragmented message. A server refuses an unmasked client frame and a client refuses a masked server
// frame, as the RFC requires of each; `expect_masked` says which end is reading.
#ifndef FDBSERVER_SPATIAL_FABRIC_WEB_SOCKET_FRAME_H
#define FDBSERVER_SPATIAL_FABRIC_WEB_SOCKET_FRAME_H

#include "fdbserver/spatial_fabric/byte_text.h"

#include <openssl/sha.h>

#include <cstdint>
#include <string>
#include <string_view>
#include <vector>

namespace spatial_fabric {

constexpr uint8_t WEB_SOCKET_CONTINUATION = 0x0;
constexpr uint8_t WEB_SOCKET_TEXT = 0x1;
constexpr uint8_t WEB_SOCKET_BINARY = 0x2;
constexpr uint8_t WEB_SOCKET_CLOSE = 0x8;
constexpr uint8_t WEB_SOCKET_PING = 0x9;
constexpr uint8_t WEB_SOCKET_PONG = 0xA;

inline std::string web_socket_accept_key(std::string_view client_key) {
	std::string material(client_key);
	material += "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";
	unsigned char digest[SHA_DIGEST_LENGTH];
	SHA1(reinterpret_cast<const unsigned char*>(material.data()), material.size(), digest);
	return encode_base64(std::string_view(reinterpret_cast<const char*>(digest), sizeof(digest)), false, true);
}

struct WebSocketFrame {
	uint8_t opcode = 0;
	bool final_fragment = true;
	std::string payload;
};

struct WebSocketDecodeResult {
	std::vector<WebSocketFrame> frames;
	size_t consumed = 0;
	bool invalid = false; // the connection must be closed; `frames` holds what was whole before the fault
};

inline WebSocketDecodeResult decode_web_socket_frames(std::string_view buffer,
                                                      bool expect_masked,
                                                      uint64_t maximum_payload) {
	WebSocketDecodeResult result;
	size_t offset = 0;
	while (buffer.size() - offset >= 2) {
		uint8_t first = static_cast<uint8_t>(buffer[offset]);
		uint8_t second = static_cast<uint8_t>(buffer[offset + 1]);
		bool masked = (second & 0x80) != 0;
		uint64_t length = second & 0x7F;
		uint8_t opcode = first & 0x0F;
		bool control = (opcode & 0x8) != 0;
		// No extension is negotiated, so a reserved bit is a fault; a control frame is short and whole.
		if ((first & 0x70) != 0 || masked != expect_masked || (control && (length > 125 || (first & 0x80) == 0))) {
			result.invalid = true;
			break;
		}
		size_t head = 2;
		if (length == 126) {
			if (buffer.size() - offset < 4) {
				break;
			}
			length = (static_cast<uint64_t>(static_cast<uint8_t>(buffer[offset + 2])) << 8) |
			         static_cast<uint8_t>(buffer[offset + 3]);
			head = 4;
		} else if (length == 127) {
			if (buffer.size() - offset < 10) {
				break;
			}
			length = 0;
			for (int index = 0; index < 8; index++) {
				length = (length << 8) | static_cast<uint8_t>(buffer[offset + 2 + index]);
			}
			head = 10;
		}
		if (length > maximum_payload) {
			result.invalid = true;
			break;
		}
		uint8_t mask[4] = { 0, 0, 0, 0 };
		if (masked) {
			if (buffer.size() - offset < head + 4) {
				break;
			}
			for (int index = 0; index < 4; index++) {
				mask[index] = static_cast<uint8_t>(buffer[offset + head + index]);
			}
			head += 4;
		}
		if (buffer.size() - offset - head < length) {
			break;
		}
		WebSocketFrame frame;
		frame.opcode = opcode;
		frame.final_fragment = (first & 0x80) != 0;
		frame.payload.resize(length);
		for (uint64_t index = 0; index < length; index++) {
			uint8_t byte = static_cast<uint8_t>(buffer[offset + head + index]);
			frame.payload[index] = static_cast<char>(masked ? byte ^ mask[index % 4] : byte);
		}
		result.frames.push_back(std::move(frame));
		offset += head + length;
	}
	result.consumed = offset;
	return result;
}

// `mask` is null for a server frame. A client passes four bytes it drew at random for this frame.
inline std::string encode_web_socket_frame(uint8_t opcode, std::string_view payload, const uint8_t* mask) {
	std::string out;
	out.reserve(payload.size() + 14);
	out += static_cast<char>(0x80 | opcode);
	uint8_t mask_bit = mask != nullptr ? 0x80 : 0x00;
	if (payload.size() < 126) {
		out += static_cast<char>(mask_bit | payload.size());
	} else if (payload.size() < 65536) {
		out += static_cast<char>(mask_bit | 126);
		out += static_cast<char>((payload.size() >> 8) & 0xFF);
		out += static_cast<char>(payload.size() & 0xFF);
	} else {
		out += static_cast<char>(mask_bit | 127);
		for (int shift = 56; shift >= 0; shift -= 8) {
			out += static_cast<char>((static_cast<uint64_t>(payload.size()) >> shift) & 0xFF);
		}
	}
	if (mask == nullptr) {
		out.append(payload);
		return out;
	}
	out.append(reinterpret_cast<const char*>(mask), 4);
	for (size_t index = 0; index < payload.size(); index++) {
		out += static_cast<char>(static_cast<uint8_t>(payload[index]) ^ mask[index % 4]);
	}
	return out;
}

// Joins data frames into messages. Control frames pass through as they come, even between the fragments
// of a message, which the RFC allows.
class WebSocketMessageJoiner {
public:
	explicit WebSocketMessageJoiner(uint64_t maximum_message) : maximum_message(maximum_message) {}

	// Returns false when the frame sequence is a protocol fault. `whole` is set when `message` is complete.
	bool add(const WebSocketFrame& frame, WebSocketFrame& message, bool& whole) {
		whole = false;
		if ((frame.opcode & 0x8) != 0) {
			message = frame;
			whole = true;
			return true;
		}
		if (frame.opcode == WEB_SOCKET_CONTINUATION) {
			if (!open) {
				return false;
			}
		} else {
			if (open || (frame.opcode != WEB_SOCKET_TEXT && frame.opcode != WEB_SOCKET_BINARY)) {
				return false;
			}
			open = true;
			pending.opcode = frame.opcode;
			pending.payload.clear();
		}
		if (pending.payload.size() + frame.payload.size() > maximum_message) {
			return false;
		}
		pending.payload += frame.payload;
		if (frame.final_fragment) {
			message = std::move(pending);
			message.final_fragment = true;
			pending = WebSocketFrame();
			open = false;
			whole = true;
		}
		return true;
	}

private:
	uint64_t maximum_message;
	bool open = false;
	WebSocketFrame pending;
};

} // namespace spatial_fabric

#endif

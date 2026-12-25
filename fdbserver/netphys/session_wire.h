/*
 * session_wire.h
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

// What a connection says to the island authority before and around its cubes: the shape of a command packet, the
// identity a request carries, and the session's four commands. The authority, the headless clients and the bot read
// and write the same bytes through this file, so that no participant has a way in of its own. These are byte
// functions with no state, as NetphysWire.h's are, and they need nothing of Flow.
#ifndef FDBSERVER_NETPHYS_SESSION_WIRE_H
#define FDBSERVER_NETPHYS_SESSION_WIRE_H

#include "fdbserver/netphys/NetphysWire.h"

#include <cstddef>
#include <cstdint>
#include <cstring>
#include <string>

namespace island_authority {

// A request may carry an identity of its sender's choosing, four bytes after the request as the wire has it, most
// significant first like the request's own numbers. Its answer then carries the same four bytes after the answer.
// A request sent again carries the identity it had, so a late answer to it is not taken for the answer to the
// request after it. A request without an identity is answered as before.
constexpr size_t IDENTIFIED_REQUEST_BYTES = netphys::WIRE_REQUEST_BYTES + 4;
constexpr size_t IDENTIFIED_REPLY_BYTES = netphys::WIRE_REPLY_BYTES + 4;

inline void put_identity(uint32_t p_identity, uint8_t* r_out) {
	r_out[0] = (uint8_t)(p_identity >> 24);
	r_out[1] = (uint8_t)(p_identity >> 16);
	r_out[2] = (uint8_t)(p_identity >> 8);
	r_out[3] = (uint8_t)p_identity;
}

inline uint32_t identity_at(const uint8_t* p_in) {
	return ((uint32_t)p_in[0] << 24) | ((uint32_t)p_in[1] << 16) | ((uint32_t)p_in[2] << 8) | p_in[3];
}

constexpr size_t COMMAND_RUN_BYTES = 78;

// The run of a command packet, out of and into the 100 bytes of an entity packet.
inline void run_out_of_packet(const uint8_t* p_packet, uint8_t r_run[COMMAND_RUN_BYTES]) {
	std::memcpy(r_run, p_packet + 4, 36);
	std::memcpy(r_run + 36, p_packet + 56, 42);
}
inline void run_into_packet(const uint8_t p_run[COMMAND_RUN_BYTES], uint8_t* r_packet) {
	std::memcpy(r_packet + 4, p_run, 36);
	std::memcpy(r_packet + 56, p_run + 36, 42);
}

// The type of a command packet, or 0 when the bytes are not a command.
inline uint32_t command_type(const uint8_t* p_packet, size_t p_count) {
	if (p_count < (size_t)netphys::ENTITY_PACKET_BYTES || p_packet[51] != netphys::CLASS_COMMAND) {
		return 0;
	}
	return (uint32_t)p_packet[52] | ((uint32_t)p_packet[53] << 8);
}

inline void put_u32(uint8_t* r_out, uint32_t p_value) {
	for (int index = 0; index < 4; index++) {
		r_out[index] = (uint8_t)(p_value >> (8 * index));
	}
}
inline uint32_t get_u32(const uint8_t* p_in) {
	uint32_t value = 0;
	for (int index = 0; index < 4; index++) {
		value |= (uint32_t)p_in[index] << (8 * index);
	}
	return value;
}
inline void put_u64(uint8_t* r_out, uint64_t p_value) {
	for (int index = 0; index < 8; index++) {
		r_out[index] = (uint8_t)(p_value >> (8 * index));
	}
}
inline uint64_t get_u64(const uint8_t* p_in) {
	uint64_t value = 0;
	for (int index = 0; index < 8; index++) {
		value |= (uint64_t)p_in[index] << (8 * index);
	}
	return value;
}

// A session. A connection says HELLO before anything else: the zone it asks for, a player number, and a token, 0
// for a new session. The holder of that zone answers WELCOME with the session's token and its player; a later
// connection that says HELLO with the token goes on with the same session. An instance that does not hold the zone
// answers REDIRECT: the zone, the id of the instance whose lease it is, and that instance's endpoint row as it was
// read. BYE ends the session and removes its rows. A proposal, with numbers that are not reserved.
//
// What a session is bound to: a row, ("session", token) -> player | zone, written by the HELLO that made it. The
// token is the secret; whoever holds it is the session. The player in the row is the number the first HELLO
// wrote: nothing signs it in, so it is bound to nothing yet. Every later request is the session's player's, and one
// that writes another player number is refused.
//
// HELLO, WELCOME and BYE, 16 bytes, little-endian: zone u32 | player u32 | token u64.
// REDIRECT, 13 bytes and the endpoint: zone u32 | owner u64 | length u8 | the endpoint row's bytes, at most 64.
constexpr uint32_t COMMAND_HELLO = 0x7f04;
constexpr uint32_t COMMAND_WELCOME = 0x7f05;
constexpr uint32_t COMMAND_REDIRECT = 0x7f06;
constexpr uint32_t COMMAND_BYE = 0x7f07;
constexpr size_t SESSION_RUN_BYTES = 16;
constexpr size_t REDIRECT_ENDPOINT_MOST = 64;
struct SessionCommand {
	uint32_t zone = 0;
	uint32_t player = 0;
	uint64_t token = 0;
	bool operator==(SessionCommand const&) const = default;
};
inline void encode_session(uint32_t p_type,
                           SessionCommand const& p_session,
                           uint8_t r_packet[netphys::ENTITY_PACKET_BYTES]) {
	std::memset(r_packet, 0, netphys::ENTITY_PACKET_BYTES);
	uint8_t run[COMMAND_RUN_BYTES] = {};
	put_u32(run, p_session.zone);
	put_u32(run + 4, p_session.player);
	put_u64(run + 8, p_session.token);
	run_into_packet(run, r_packet);
	put_u32(r_packet + 48, (uint32_t)netphys::CLASS_COMMAND << 24);
	put_u32(r_packet + 52, ((uint32_t)SESSION_RUN_BYTES << 16) | p_type);
}
inline bool decode_session(const uint8_t* p_packet, size_t p_count, uint32_t p_type, SessionCommand& r_session) {
	if (command_type(p_packet, p_count) != p_type || get_u32(p_packet + 52) >> 16 != SESSION_RUN_BYTES) {
		return false;
	}
	uint8_t run[COMMAND_RUN_BYTES];
	run_out_of_packet(p_packet, run);
	r_session.zone = get_u32(run);
	r_session.player = get_u32(run + 4);
	r_session.token = get_u64(run + 8);
	return true;
}
struct Redirect {
	uint32_t zone = 0;
	uint64_t owner = 0; // 0: no instance holds the zone now
	std::string endpoint; // the owner's endpoint row, empty when it has none
	bool operator==(Redirect const&) const = default;
};
inline void encode_redirect(Redirect const& p_redirect, uint8_t r_packet[netphys::ENTITY_PACKET_BYTES]) {
	std::memset(r_packet, 0, netphys::ENTITY_PACKET_BYTES);
	uint8_t run[COMMAND_RUN_BYTES] = {};
	size_t length =
	    p_redirect.endpoint.size() < REDIRECT_ENDPOINT_MOST ? p_redirect.endpoint.size() : REDIRECT_ENDPOINT_MOST;
	put_u32(run, p_redirect.zone);
	put_u64(run + 4, p_redirect.owner);
	run[12] = (uint8_t)length;
	std::memcpy(run + 13, p_redirect.endpoint.data(), length);
	run_into_packet(run, r_packet);
	put_u32(r_packet + 48, (uint32_t)netphys::CLASS_COMMAND << 24);
	put_u32(r_packet + 52, ((uint32_t)(13 + length) << 16) | COMMAND_REDIRECT);
}
inline bool decode_redirect(const uint8_t* p_packet, size_t p_count, Redirect& r_redirect) {
	if (command_type(p_packet, p_count) != COMMAND_REDIRECT) {
		return false;
	}
	uint8_t run[COMMAND_RUN_BYTES];
	run_out_of_packet(p_packet, run);
	size_t length = run[12];
	if (length > REDIRECT_ENDPOINT_MOST || get_u32(p_packet + 52) >> 16 != 13 + length) {
		return false;
	}
	r_redirect.zone = get_u32(run);
	r_redirect.owner = get_u64(run + 4);
	r_redirect.endpoint.assign((const char*)run + 13, length);
	return true;
}

} // namespace island_authority

#endif

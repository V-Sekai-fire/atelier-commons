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

#include <arpa/inet.h>

#include <algorithm>
#include <array>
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

constexpr uint32_t PLAYER_MOST = 0xffffff;

// The run of a command packet, out of and into the 100 bytes of an entity packet.
inline void run_out_of_packet(const uint8_t* p_packet, uint8_t r_run[COMMAND_RUN_BYTES]) {
	std::memcpy(r_run, p_packet + 4, 36);
	std::memcpy(r_run + 36, p_packet + 56, 42);
}
inline void run_into_packet(const uint8_t p_run[COMMAND_RUN_BYTES], uint8_t* r_packet) {
	std::memcpy(r_packet + 4, p_run, 36);
	std::memcpy(r_packet + 56, p_run + 36, 42);
}

// Whether the bytes are exactly the packet that the fields read out of them make: no command has a byte that none of
// its fields has.
inline bool is_packet(const uint8_t* p_packet, size_t p_count, const uint8_t p_made[netphys::ENTITY_PACKET_BYTES]) {
	return p_count == (size_t)netphys::ENTITY_PACKET_BYTES && std::memcmp(p_packet, p_made, p_count) == 0;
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
// answers REDIRECT: the zone, the id of the instance whose lease it is, and where that instance is. BYE ends the
// session and removes its rows. The layouts are commands.md's, and command_vectors.json has known answers.
//
// What a session is bound to: a row, ("session", token) -> player | zone, written by the HELLO that made it. The
// token is the secret; whoever holds it is the session. The player in the row is the number the first HELLO
// wrote: nothing signs it in, so it is bound to nothing yet. Every later request is the session's player's, and one
// that writes another player number is refused.
//
// HELLO, WELCOME and BYE, 16 bytes, little-endian: zone u32 | player u32 | token u64.
// REDIRECT, 64 bytes, little-endian: zone u32 | owner u64 | address, 16 bytes | port u16 | discovery port u16 | the
// SHA-256 of the certificate, 32 bytes.
constexpr uint32_t COMMAND_HELLO = 7;
constexpr uint32_t COMMAND_WELCOME = 8;
constexpr uint32_t COMMAND_REDIRECT = 9;
constexpr uint32_t COMMAND_BYE = 10;
constexpr size_t SESSION_RUN_BYTES = 16;
constexpr size_t REDIRECT_RUN_BYTES = 64;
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
	uint8_t canonical[netphys::ENTITY_PACKET_BYTES];
	encode_session(p_type, r_session, canonical);
	return is_packet(p_packet, p_count, canonical) && r_session.player != 0 && r_session.player <= PLAYER_MOST;
}
struct Redirect {
	uint32_t zone = 0;
	uint64_t owner = 0; // 0: no instance holds the zone now
	std::array<uint8_t, 16> address = {}; // an IPv6 address, or an IPv4 one as ::ffff:a.b.c.d; zeros when not known
	uint16_t port = 0;
	uint16_t discovery_port = 0;
	std::array<uint8_t, 32> certificate_hash = {}; // zeros when there is none
	bool operator==(Redirect const&) const = default;
};
inline void encode_redirect(Redirect const& p_redirect, uint8_t r_packet[netphys::ENTITY_PACKET_BYTES]) {
	std::memset(r_packet, 0, netphys::ENTITY_PACKET_BYTES);
	uint8_t run[COMMAND_RUN_BYTES] = {};
	put_u32(run, p_redirect.zone);
	put_u64(run + 4, p_redirect.owner);
	std::memcpy(run + 12, p_redirect.address.data(), p_redirect.address.size());
	put_u32(run + 28, (uint32_t)p_redirect.port | ((uint32_t)p_redirect.discovery_port << 16));
	std::memcpy(run + 32, p_redirect.certificate_hash.data(), p_redirect.certificate_hash.size());
	run_into_packet(run, r_packet);
	put_u32(r_packet + 48, (uint32_t)netphys::CLASS_COMMAND << 24);
	put_u32(r_packet + 52, ((uint32_t)REDIRECT_RUN_BYTES << 16) | COMMAND_REDIRECT);
}
inline bool decode_redirect(const uint8_t* p_packet, size_t p_count, Redirect& r_redirect) {
	if (command_type(p_packet, p_count) != COMMAND_REDIRECT) {
		return false;
	}
	uint8_t run[COMMAND_RUN_BYTES];
	run_out_of_packet(p_packet, run);
	r_redirect.zone = get_u32(run);
	r_redirect.owner = get_u64(run + 4);
	std::memcpy(r_redirect.address.data(), run + 12, r_redirect.address.size());
	r_redirect.port = (uint16_t)get_u32(run + 28);
	r_redirect.discovery_port = (uint16_t)(get_u32(run + 28) >> 16);
	std::memcpy(r_redirect.certificate_hash.data(), run + 32, r_redirect.certificate_hash.size());
	uint8_t canonical[netphys::ENTITY_PACKET_BYTES];
	encode_redirect(r_redirect, canonical);
	return is_packet(p_packet, p_count, canonical);
}

constexpr char BASE64URL_DIGITS[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";

// The endpoint row "address:port:discovery port:certificate hash in base64url" in the fields of a redirect. The address
// is a.b.c.d, or an IPv6 one in square brackets. One that is neither leaves the endpoint unknown, and a hash that is
// not 32 bytes leaves only the hash out.
inline void set_endpoint(Redirect& r_redirect, std::string const& p_row) {
	std::array<uint8_t, 16> address = {};
	bool bracketed = !p_row.empty() && p_row[0] == '[';
	size_t ends = p_row.find(bracketed ? ']' : ':');
	if (ends == std::string::npos) {
		return;
	}
	std::string const host = p_row.substr(bracketed ? 1 : 0, ends - (bracketed ? 1 : 0));
	if (!bracketed) {
		address[10] = address[11] = 0xff;
	}
	if (inet_pton(bracketed ? AF_INET6 : AF_INET, host.c_str(), address.data() + (bracketed ? 0 : 12)) != 1) {
		return;
	}
	size_t at = ends + (bracketed ? 1 : 0);
	if (at >= p_row.size() || p_row[at] != ':') {
		return;
	}
	at++;
	std::array<uint32_t, 2> ports = {};
	for (uint32_t& port : ports) {
		size_t first = at;
		while (at < p_row.size() && at - first < 5 && p_row[at] >= '0' && p_row[at] <= '9') {
			port = port * 10 + (uint32_t)(p_row[at] - '0');
			at++;
		}
		if (at == first || at >= p_row.size() || p_row[at] != ':' || port > 65535) {
			return;
		}
		at++;
	}
	r_redirect.address = address;
	r_redirect.port = (uint16_t)ports[0];
	r_redirect.discovery_port = (uint16_t)ports[1];
	std::string const digits = p_row.substr(at);
	if (digits.size() != 43) {
		return;
	}
	std::array<uint8_t, 32> hash = {};
	uint32_t held = 0;
	int held_bits = 0;
	size_t filled = 0;
	for (char digit : digits) {
		const char* found = std::strchr(BASE64URL_DIGITS, digit);
		if (found == nullptr || digit == 0) {
			return;
		}
		held = (held << 6) | (uint32_t)(found - BASE64URL_DIGITS);
		held_bits += 6;
		if (held_bits >= 8 && filled < hash.size()) {
			held_bits -= 8;
			hash[filled++] = (uint8_t)(held >> held_bits);
		}
	}
	r_redirect.certificate_hash = hash;
}

// The row with its hash left out, or nothing when the redirect gives no endpoint.
inline std::string endpoint_of(Redirect const& p_redirect) {
	if (p_redirect.port == 0) {
		return std::string();
	}
	std::array<uint8_t, 12> mapped = {};
	mapped[10] = mapped[11] = 0xff;
	bool is_ipv4 = std::equal(mapped.begin(), mapped.end(), p_redirect.address.begin());
	char host[INET6_ADDRSTRLEN] = {};
	inet_ntop(is_ipv4 ? AF_INET : AF_INET6, p_redirect.address.data() + (is_ipv4 ? 12 : 0), host, sizeof host);
	return (is_ipv4 ? std::string(host) : "[" + std::string(host) + "]") + ":" + std::to_string(p_redirect.port) + ":" +
	       std::to_string(p_redirect.discovery_port) + ":";
}

// The party's announcement, which the authority sends to every session as it sends the heartbeat: the seed of the
// schedule, the period, where the party is in it, how wide it is, and how many island ticks until it moves
// (commands.md, The party).
//
// The run, little-endian, 44 bytes: zone u32 | seed u64 | period u64 | x i64 | z i64 (micrometres, on the ground
// plane) | radius u32 (millimetres) | ticks to the next move u32.
constexpr uint32_t COMMAND_PARTY = 4;
constexpr size_t PARTY_RUN_BYTES = 44;
struct PartyAnnouncement {
	uint32_t zone = 0;
	uint64_t seed = 0;
	uint64_t period = 0;
	int64_t x = 0;
	int64_t z = 0;
	uint32_t radius_millimetres = 0;
	uint32_t ticks_to_next_move = 0;
	bool operator==(PartyAnnouncement const&) const = default;
};
inline void encode_party(PartyAnnouncement const& p_party, uint8_t r_packet[netphys::ENTITY_PACKET_BYTES]) {
	std::memset(r_packet, 0, netphys::ENTITY_PACKET_BYTES);
	uint8_t run[COMMAND_RUN_BYTES] = {};
	put_u32(run, p_party.zone);
	put_u64(run + 4, p_party.seed);
	put_u64(run + 12, p_party.period);
	put_u64(run + 20, (uint64_t)p_party.x);
	put_u64(run + 28, (uint64_t)p_party.z);
	put_u32(run + 36, p_party.radius_millimetres);
	put_u32(run + 40, p_party.ticks_to_next_move);
	run_into_packet(run, r_packet);
	put_u32(r_packet + 48, (uint32_t)netphys::CLASS_COMMAND << 24);
	put_u32(r_packet + 52, ((uint32_t)PARTY_RUN_BYTES << 16) | COMMAND_PARTY);
}
inline bool decode_party(const uint8_t* p_packet, size_t p_count, PartyAnnouncement& r_party) {
	if (command_type(p_packet, p_count) != COMMAND_PARTY || get_u32(p_packet + 52) >> 16 != PARTY_RUN_BYTES) {
		return false;
	}
	uint8_t run[COMMAND_RUN_BYTES];
	run_out_of_packet(p_packet, run);
	r_party.zone = get_u32(run);
	r_party.seed = get_u64(run + 4);
	r_party.period = get_u64(run + 12);
	r_party.x = (int64_t)get_u64(run + 20);
	r_party.z = (int64_t)get_u64(run + 28);
	r_party.radius_millimetres = get_u32(run + 36);
	r_party.ticks_to_next_move = get_u32(run + 40);
	uint8_t canonical[netphys::ENTITY_PACKET_BYTES];
	encode_party(r_party, canonical);
	return is_packet(p_packet, p_count, canonical);
}

// A Like (commands.md, The Like): 20 bytes, little-endian: zone u32 | gid u32 | the build's commit
// counter u64 | the giver's player u32. A Like is given to a committed build, once by
// each giver, and there is no command that takes one back or gives one against. The commit counter is the island
// tick in the build's row; 0 names whatever build stands on the cube.
constexpr uint32_t COMMAND_LIKE = 5;
constexpr size_t LIKE_RUN_BYTES = 20;
struct LikeCommand {
	uint32_t zone = 0;
	uint32_t gid = 0;
	uint64_t commit_counter = 0;
	uint32_t giver = 0;
	bool operator==(LikeCommand const&) const = default;
};
inline void encode_like(LikeCommand const& p_like, uint8_t r_packet[netphys::ENTITY_PACKET_BYTES]) {
	std::memset(r_packet, 0, netphys::ENTITY_PACKET_BYTES);
	uint8_t run[COMMAND_RUN_BYTES] = {};
	put_u32(run, p_like.zone);
	put_u32(run + 4, p_like.gid);
	put_u64(run + 8, p_like.commit_counter);
	put_u32(run + 16, p_like.giver);
	run_into_packet(run, r_packet);
	put_u32(r_packet + 48, (uint32_t)netphys::CLASS_COMMAND << 24);
	put_u32(r_packet + 52, ((uint32_t)LIKE_RUN_BYTES << 16) | COMMAND_LIKE);
}
inline bool decode_like(const uint8_t* p_packet, size_t p_count, LikeCommand& r_like) {
	if (command_type(p_packet, p_count) != COMMAND_LIKE || get_u32(p_packet + 52) >> 16 != LIKE_RUN_BYTES) {
		return false;
	}
	uint8_t run[COMMAND_RUN_BYTES];
	run_out_of_packet(p_packet, run);
	r_like.zone = get_u32(run);
	r_like.gid = get_u32(run + 4);
	r_like.commit_counter = get_u64(run + 8);
	r_like.giver = get_u32(run + 16);
	uint8_t canonical[netphys::ENTITY_PACKET_BYTES];
	encode_like(r_like, canonical);
	return is_packet(p_packet, p_count, canonical) && r_like.giver != 0 && r_like.giver <= PLAYER_MOST;
}

// Entering an overlay: LAYER (commands.md, LAYER), 16 bytes, little-endian: zone u32 | player u32 | overlay u32 |
// identity u32. Overlay 0 is the default overlay, which is everywhere and which everyone holds. The answer repeats the
// identity as the answer to a request does, and names the overlay where an answer names a cube.
constexpr uint32_t COMMAND_ENTER = 6;
constexpr size_t ENTER_RUN_BYTES = 16;
constexpr uint32_t DEFAULT_OVERLAY = 0;
struct EnterCommand {
	uint32_t zone = 0;
	uint32_t player = 0;
	uint32_t overlay = 0;
	uint32_t identity = 0;
	bool operator==(EnterCommand const&) const = default;
};
inline void encode_enter(EnterCommand const& p_enter, uint8_t r_packet[netphys::ENTITY_PACKET_BYTES]) {
	std::memset(r_packet, 0, netphys::ENTITY_PACKET_BYTES);
	uint8_t run[COMMAND_RUN_BYTES] = {};
	put_u32(run, p_enter.zone);
	put_u32(run + 4, p_enter.player);
	put_u32(run + 8, p_enter.overlay);
	put_u32(run + 12, p_enter.identity);
	run_into_packet(run, r_packet);
	put_u32(r_packet + 48, (uint32_t)netphys::CLASS_COMMAND << 24);
	put_u32(r_packet + 52, ((uint32_t)ENTER_RUN_BYTES << 16) | COMMAND_ENTER);
}
inline bool decode_enter(const uint8_t* p_packet, size_t p_count, EnterCommand& r_enter) {
	if (command_type(p_packet, p_count) != COMMAND_ENTER || get_u32(p_packet + 52) >> 16 != ENTER_RUN_BYTES) {
		return false;
	}
	uint8_t run[COMMAND_RUN_BYTES];
	run_out_of_packet(p_packet, run);
	r_enter.zone = get_u32(run);
	r_enter.player = get_u32(run + 4);
	r_enter.overlay = get_u32(run + 8);
	r_enter.identity = get_u32(run + 12);
	uint8_t canonical[netphys::ENTITY_PACKET_BYTES];
	encode_enter(r_enter, canonical);
	return is_packet(p_packet, p_count, canonical) && r_enter.player != 0 && r_enter.player <= PLAYER_MOST;
}

} // namespace island_authority

#endif

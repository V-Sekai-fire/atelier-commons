/*
 * island_commands.h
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

// The commands the island authority takes from a session, beside the heartbeat it sends. A command is an entity
// packet of class `command`: its data is bytes 4 to 39 followed by bytes 56 to 97, one run of 78 bytes, and its
// sub_index is (bytes used << 16) | type. These are byte functions with no state, as NetphysWire.h's are.
//
// The numbers here are proposed, not reserved: type 2 is the build.
#ifndef FDBSERVER_ISLANDAUTHORITY_ISLAND_COMMANDS_H
#define FDBSERVER_ISLANDAUTHORITY_ISLAND_COMMANDS_H

#include "fdbserver/islandauthority/island_relay.h"
#include "fdbserver/netphys/NetphysKeys.h"
#include "fdbserver/netphys/NetphysWire.h"
#include "fdbserver/netphys/RelEngine.h"
#include "fdbserver/netphys/session_wire.h"

#include <array>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <optional>
#include <string>
#include <string_view>

namespace island_authority {

constexpr uint32_t COMMAND_BUILD = 2;
constexpr size_t CONTENT_ADDRESS_BYTES = 32;

// A build, in its thinnest form: one thing placed at a position. It names the content it is by the content address
// the content format fixes: the SHA-512/256 digest of the work's casync index, 32 bytes. It names the circle it is
// published under and the creator name it credits. The circle and the creator are numbers that rows give meaning
// to; neither is the session or the account that sends it.
//
// The run, little-endian, 76 bytes: zone u32 | gid u32 | player u32 | circle u32 | creator u32 |
// content address 32 bytes | position 3 x i64 (micrometres).
struct BuildCommand {
	uint32_t zone = 0;
	uint32_t gid = 0;
	uint32_t player = 0;
	uint32_t circle = 0;
	uint32_t creator = 0;
	std::array<uint8_t, CONTENT_ADDRESS_BYTES> content = {};
	int64_t position[3] = { 0, 0, 0 };
	bool operator==(BuildCommand const&) const = default;
};
constexpr size_t BUILD_RUN_BYTES = 76;

inline void encode_build(BuildCommand const& p_build, uint8_t r_packet[netphys::ENTITY_PACKET_BYTES]) {
	std::memset(r_packet, 0, netphys::ENTITY_PACKET_BYTES);
	uint8_t run[COMMAND_RUN_BYTES] = {};
	put_u32(run, p_build.zone);
	put_u32(run + 4, p_build.gid);
	put_u32(run + 8, p_build.player);
	put_u32(run + 12, p_build.circle);
	put_u32(run + 16, p_build.creator);
	std::memcpy(run + 20, p_build.content.data(), CONTENT_ADDRESS_BYTES);
	for (int axis = 0; axis < 3; axis++) {
		put_u64(run + 52 + 8 * axis, (uint64_t)p_build.position[axis]);
	}
	run_into_packet(run, r_packet);
	put_u32(r_packet + 48, (uint32_t)netphys::CLASS_COMMAND << 24);
	put_u32(r_packet + 52, ((uint32_t)BUILD_RUN_BYTES << 16) | COMMAND_BUILD);
}

// False unless the bytes are a build command of exactly its length.
inline bool decode_build(const uint8_t* p_packet, size_t p_count, BuildCommand& r_build) {
	if (command_type(p_packet, p_count) != COMMAND_BUILD || get_u32(p_packet + 52) >> 16 != BUILD_RUN_BYTES) {
		return false;
	}
	uint8_t run[COMMAND_RUN_BYTES];
	run_out_of_packet(p_packet, run);
	r_build.zone = get_u32(run);
	r_build.gid = get_u32(run + 4);
	r_build.player = get_u32(run + 8);
	r_build.circle = get_u32(run + 12);
	r_build.creator = get_u32(run + 16);
	std::memcpy(r_build.content.data(), run + 20, CONTENT_ADDRESS_BYTES);
	for (int axis = 0; axis < 3; axis++) {
		r_build.position[axis] = (int64_t)get_u64(run + 52 + 8 * axis);
	}
	return true;
}

// The party's announcement, which the authority sends to every session as it sends the heartbeat: the seed of the
// schedule, the period, where the party is in it, how wide it is, and how many island ticks until it moves. The
// layout is the one the client reads (client/cube_sandbox/provisional_commands.gd), and so is the type, from the
// top of the range, clear of the numbers the contract will assign. Proposed, not reserved.
//
// The run, little-endian, 44 bytes: zone u32 | seed u64 | period u64 | x i64 | z i64 (micrometres, on the ground
// plane) | radius u32 (millimetres) | ticks to the next move u32.
constexpr uint32_t COMMAND_PARTY = 0x7f01;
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
	return true;
}

// A Like, as the client lays it out for now: 20 bytes, little-endian: zone u32 | gid u32 | the build's commit
// counter u64 | the giver's player u32. The numbers are not reserved. A Like is given to a committed build, once by
// each giver, and there is no command that takes one back or gives one against. The commit counter is the island
// tick in the build's row; 0 names whatever build stands on the cube.
constexpr uint32_t COMMAND_LIKE = 0x7f02;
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
	return true;
}

// Entering an overlay: the verb the design calls LAYER, which no wire has yet. A proposal, with numbers that are not
// reserved: type 0x7f03, 16 bytes, little-endian: zone u32 | player u32 | overlay u32 | identity u32. Overlay 0 is
// the default overlay, which is everywhere and which everyone holds. The answer repeats the identity as the answer
// to a request does, and names the overlay where an answer names a cube.
constexpr uint32_t COMMAND_ENTER = 0x7f03;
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
	return true;
}

// The party's rows. The seed of its schedule: the tuple ("party_seed") -> u64, big-endian, which an operator
// writes. Where an island's party is: the tuple ("party", zone) -> period u64 | x u64 | z u64 | the seed they are of
// u64, big-endian, which the island's holder writes with the span in which the party moved.
inline std::string party_seed_key() {
	return netphys::releng::encodeTuple({ "party_seed" });
}
inline std::string party_key(uint32_t p_zone) {
	return netphys::releng::encodeTuple({ "party", std::to_string(p_zone) });
}
inline std::string party_value(uint64_t p_period, int64_t p_x, int64_t p_z, uint64_t p_seed) {
	return netphys::keys::valueU64(p_period) + netphys::keys::valueU64((uint64_t)p_x) +
	       netphys::keys::valueU64((uint64_t)p_z) + netphys::keys::valueU64(p_seed);
}

// A committed build's row: what was built, the island tick the holder was at when it committed, and the overlay
// its maker was on then, which is the overlay the build belongs to. 88 bytes: the build's 76-byte run, the tick
// u64, the overlay u32. A row of 84 bytes, from before the overlay was written, is of the default overlay. Its key is
// the tuple ("build", zone, gid), with the gid as ten digits so that an island's builds read back in the order of their
// gids. A work's row says which circle it is under: the tuple ("work", the content address in hex) -> circle u32,
// big-endian.
constexpr size_t BUILD_ROW_BYTES = 84;

inline std::string ten_digits(uint32_t p_value) {
	std::string text = std::to_string(p_value);
	return std::string(10 - text.size(), '0') + text;
}
inline std::string builds_prefix(uint32_t p_zone) {
	return netphys::releng::encodeTuple({ "build", std::to_string(p_zone) });
}
inline std::string build_key(uint32_t p_zone, uint32_t p_gid) {
	return netphys::releng::encodeTuple({ "build", std::to_string(p_zone), ten_digits(p_gid) });
}
// A cube as its island showed it at the last tick of the committed span: the tuple ("shown", zone, gid) ->
// controller u32 | 1 for a build | the cube's 36 bytes as in its pose row. A cube has the row while it is held or is
// a build. The rows are written only with a span, in its transaction, so together with the span's row they are
// exactly what the island delivered at that tick. The pose and controller rows are not: an action commits between
// two spans and changes them.
// Neighbouring islands read them for halo 1.
constexpr size_t SHOWN_ROW_BYTES = 5 + POSE_BYTES;
inline std::string shown_prefix(uint32_t p_zone) {
	return netphys::releng::encodeTuple({ "shown", std::to_string(p_zone) });
}
inline std::string shown_key(uint32_t p_zone, uint32_t p_gid) {
	return netphys::releng::encodeTuple({ "shown", std::to_string(p_zone), ten_digits(p_gid) });
}
inline std::string twenty_digits(uint64_t p_value) {
	std::string text = std::to_string(p_value);
	return std::string(20 - text.size(), '0') + text;
}
// Where an instance takes the states that the holders of neighbouring islands send it: the tuple ("island_feed", its
// id) -> its IslandFeed, serialized with the protocol version. An instance writes it before it holds anything.
inline std::string feed_key(uint64_t p_owner) {
	return netphys::releng::encodeTuple({ "island_feed", twenty_digits(p_owner) });
}
// A session's row: the tuple ("session", token) -> player u64 | zone u64, big-endian.
inline std::string session_key(uint64_t p_token) {
	return netphys::releng::encodeTuple({ "session", twenty_digits(p_token) });
}
// The row a request that carried an identity leaves, under the session that sent it: the tuple ("request", token,
// identity) -> state u8 | when, in the holder's milliseconds, u64 big-endian. COMMITTED is written in the action's
// own transaction: the same request sent again finds it and is answered as committed, and is not applied again.
// REFUSED is written by the transaction that settles an action whose commit ran out of time, and the late commit,
// which read the row as absent, then conflicts with it. A row older than REQUEST_IDENTITY_AGE_MILLISECONDS is as if
// it were not there, and is removed; a session's rows are removed when the session ends.
constexpr uint8_t REQUEST_COMMITTED = 1;
constexpr uint8_t REQUEST_REFUSED = 2;
constexpr uint64_t REQUEST_IDENTITY_AGE_MILLISECONDS = 30000;
inline std::string requests_prefix(uint64_t p_token) {
	return netphys::releng::encodeTuple({ "request", twenty_digits(p_token) });
}
inline std::string all_requests_prefix() {
	return netphys::releng::encodeTuple({ "request" });
}
inline std::string request_key(uint64_t p_token, uint32_t p_identity) {
	return netphys::releng::encodeTuple({ "request", twenty_digits(p_token), ten_digits(p_identity) });
}
inline std::string request_value(uint8_t p_state, uint64_t p_milliseconds) {
	return std::string(1, (char)p_state) + netphys::keys::valueU64(p_milliseconds);
}
// The state of a request's row as it is read at p_now, or 0 when it is not there or is past its age.
inline uint8_t request_state(std::string_view p_row, uint64_t p_now_milliseconds) {
	if (p_row.size() < 9) {
		return 0;
	}
	uint64_t written = netphys::keys::parseU64(p_row.substr(1, 8));
	return written + REQUEST_IDENTITY_AGE_MILLISECONDS < p_now_milliseconds ? 0 : (uint8_t)p_row[0];
}
// A Like's row: the tuple ("like", zone, gid, giver) -> the party's period it was given in, u64 big-endian. That
// the row is there is that the giver has given this build its Like. A build's count: the tuple ("likes", zone,
// gid) -> u64 big-endian, written in the transaction that writes a Like's row, so it is the number of those rows.
inline std::string like_key(uint32_t p_zone, uint32_t p_gid, uint32_t p_giver) {
	return netphys::releng::encodeTuple({ "like", std::to_string(p_zone), ten_digits(p_gid), ten_digits(p_giver) });
}
inline std::string like_count_key(uint32_t p_zone, uint32_t p_gid) {
	return netphys::releng::encodeTuple({ "likes", std::to_string(p_zone), ten_digits(p_gid) });
}
// Which overlay a participant is on: the tuple ("on", player) -> overlay u64 | the island tick it entered at u64,
// big-endian. With no row a participant is on the default overlay. A participant is on one overlay at a time, so
// the row is the participant's and not an island's.
inline std::string membership_key(uint32_t p_player) {
	return netphys::releng::encodeTuple({ "on", ten_digits(p_player) });
}
inline std::string work_key(std::array<uint8_t, CONTENT_ADDRESS_BYTES> const& p_content) {
	static const char digits[] = "0123456789abcdef";
	std::string text;
	for (uint8_t byte : p_content) {
		text += digits[byte >> 4];
		text += digits[byte & 15];
	}
	return netphys::releng::encodeTuple({ "work", text });
}
inline std::string build_row(BuildCommand const& p_build, uint64_t p_tick, uint32_t p_overlay) {
	uint8_t packet[netphys::ENTITY_PACKET_BYTES];
	encode_build(p_build, packet);
	uint8_t run[COMMAND_RUN_BYTES];
	run_out_of_packet(packet, run);
	std::string row((const char*)run, BUILD_RUN_BYTES);
	uint8_t tick[8];
	put_u64(tick, p_tick);
	row.append((const char*)tick, 8);
	uint8_t overlay[4];
	put_u32(overlay, p_overlay);
	row.append((const char*)overlay, 4);
	return row;
}
struct BuildRow {
	BuildCommand build;
	uint64_t tick = 0;
	uint32_t overlay = 0;
};
inline std::optional<BuildRow> parse_build_row(std::string_view p_row) {
	if (p_row.size() < BUILD_ROW_BYTES) {
		return std::nullopt;
	}
	uint8_t run[COMMAND_RUN_BYTES] = {};
	std::memcpy(run, p_row.data(), BUILD_RUN_BYTES);
	uint8_t packet[netphys::ENTITY_PACKET_BYTES] = {};
	run_into_packet(run, packet);
	put_u32(packet + 48, (uint32_t)netphys::CLASS_COMMAND << 24);
	put_u32(packet + 52, ((uint32_t)BUILD_RUN_BYTES << 16) | COMMAND_BUILD);
	BuildRow row;
	if (!decode_build(packet, sizeof packet, row.build)) {
		return std::nullopt;
	}
	row.tick = get_u64((const uint8_t*)p_row.data() + BUILD_RUN_BYTES);
	row.overlay = p_row.size() >= BUILD_ROW_BYTES + 4 ? get_u32((const uint8_t*)p_row.data() + BUILD_ROW_BYTES) : 0;
	return row;
}

} // namespace island_authority

#endif

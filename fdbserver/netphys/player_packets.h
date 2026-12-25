/*
 * player_packets.h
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

// A person on the tick: the MOVE command a client sends, the avatar the authority sends, the tracked parts both send,
// and what the authority does with them in a tick, in whole numbers. The rules are written in
// layers/vsekaiCommons/design: entity_packet.md, commands.md and moving.md. These are functions with no state, and
// gates/interfaces.sh holds them to player_vectors.json there.
#ifndef FDBSERVER_NETPHYS_PLAYER_PACKETS_H
#define FDBSERVER_NETPHYS_PLAYER_PACKETS_H

#include "fdbserver/netphys/NetphysWire.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <limits>

namespace netphys::player {

constexpr uint8_t CLASS_AVATAR = 1; // [wire.packet_classes.avatar]
constexpr uint8_t CLASS_TRACKED_PART = 2; // [wire.packet_classes.tracked_part]
constexpr uint32_t PART_FIRST = 1; // [wire.tracked_parts.head]
constexpr uint32_t PART_LAST = 4; // [wire.tracked_parts.hips]
constexpr uint32_t COMMAND_MOVE = 3; // [wire.command_types.move]
constexpr int64_t MOVE_SPEED_CODE_MAX = 4096; // [players.move_speed_code_max]
constexpr uint64_t MOVE_HELD_TICKS = 8; // [players.move_held_ticks]
constexpr int64_t PART_REACH_UM = 3000000; // [players.part_reach_um]
constexpr uint8_t PART_LAYOUT = 1; // [players.part_layout]

// In an avatar's `parts`, alone: this person has left.
constexpr uint16_t PARTS_LEFT = 1u << 15; // [players.avatar_left_bit]

constexpr uint32_t MOVE_RUN_BYTES = 64;
constexpr size_t MOVE_EARLIER_MOST = 7; // [players.move_earlier_most]
constexpr uint8_t MOVE_CROSSED_MOST = 8; // as many ticks as a MOVE speaks of
constexpr int64_t DIRECTION_FULL = 32767;
// Two physics substeps of 500000 micrometres at full scale: one island tick.
constexpr int64_t TICK_FULL_SCALE_UM = 1000000;

using Place = std::array<int64_t, 3>;
using Codes = std::array<int16_t, 3>;

struct Direction {
	int16_t x = 0;
	int16_t z = 0;
	bool operator==(Direction const&) const = default;
};

struct Move {
	uint32_t zone = 0;
	uint32_t player = 0;
	uint64_t tick = 0; // of the people of the zone: when the direction takes effect
	int16_t direction_x = 0;
	int16_t direction_z = 0;
	uint16_t parts = 0; // bit n: part n is tracked
	uint8_t earlier_count = 0;
	std::array<Direction, MOVE_EARLIER_MOST> earlier = {}; // of the ticks before it, the newest first
	uint8_t crossed = 0; // how many of the ticks spoken of, up to `tick`, are this zone's; 0: it says of no crossing
	uint64_t tick_there = 0; // the last tick in the zone before
	uint32_t zone_there = 0;
	bool operator==(Move const&) const = default;
};

struct Avatar {
	uint32_t zone = 0;
	uint32_t player = 0;
	Place root = {};
	Codes velocity = {};
	uint64_t hlc = 0;
	uint64_t tick = 0;
	uint16_t parts = 0; // those that this receiver is sent, or PARTS_LEFT
	uint64_t input_tick = 0; // the newest tick of which a MOVE has told
	uint32_t crossings =
	    0; // into another island. Of two avatars, the later has more of them, then the later tick, then hlc
	bool operator==(Avatar const&) const = default;
};

// As the authority sends it.
struct TrackedPart {
	uint32_t zone = 0;
	uint32_t player = 0;
	uint32_t part = 0;
	Place position = {};
	Codes velocity = {};
	Codes rotation = {};
	uint64_t hlc = 0;
	uint64_t tick = 0;
	Codes turning = {}; // the rotation's change in a tick, in eighths of a code
	bool operator==(TrackedPart const&) const = default;
};

// As a client sends it: the part and the client's own root, both in the world, after its step with the MOVE of `tick`.
struct ClientPart {
	uint32_t zone = 0;
	uint32_t player = 0;
	uint32_t part = 0;
	Place position = {};
	Codes velocity = {};
	Codes rotation = {};
	Place root = {};
	uint64_t tick = 0;
	bool operator==(ClientPart const&) const = default;
};

namespace detail {
inline void put(uint8_t* r_out, uint64_t p_value, size_t p_bytes) {
	for (size_t index = 0; index < p_bytes; index++) {
		r_out[index] = (uint8_t)(p_value >> (8 * index));
	}
}
inline uint64_t get(const uint8_t* p_in, size_t p_bytes) {
	uint64_t value = 0;
	for (size_t index = 0; index < p_bytes; index++) {
		value |= (uint64_t)p_in[index] << (8 * index);
	}
	return value;
}
inline bool parts_listed(uint64_t p_parts) {
	constexpr uint64_t listed = ((1u << (PART_LAST + 1)) - 1) & ~((1u << PART_FIRST) - 1);
	return (p_parts & ~listed) == 0;
}
inline int64_t divide_rounded(int64_t p_numerator, int64_t p_denominator) {
	int64_t whole = (2 * std::abs(p_numerator) + p_denominator) / (2 * p_denominator);
	return p_numerator >= 0 ? whole : -whole;
}
inline int64_t add_saturated(int64_t p_one, int64_t p_other) {
	if (p_other > 0 && p_one > std::numeric_limits<int64_t>::max() - p_other) {
		return std::numeric_limits<int64_t>::max();
	}
	if (p_other < 0 && p_one < std::numeric_limits<int64_t>::min() - p_other) {
		return std::numeric_limits<int64_t>::min();
	}
	return p_one + p_other;
}
inline int64_t subtract_saturated(int64_t p_one, int64_t p_other) {
	if (p_other < 0 && p_one > std::numeric_limits<int64_t>::max() + p_other) {
		return std::numeric_limits<int64_t>::max();
	}
	if (p_other > 0 && p_one < std::numeric_limits<int64_t>::min() + p_other) {
		return std::numeric_limits<int64_t>::min();
	}
	return p_one - p_other;
}
// The payload of the entity packet starts at byte 62.
constexpr size_t PAYLOAD_TICK = 68 - 62;
constexpr size_t PAYLOAD_ZONE = 76 - 62;
constexpr size_t PAYLOAD_PARTS = 80 - 62;
constexpr size_t PAYLOAD_INPUT_TICK = 84 - 62;
constexpr size_t PAYLOAD_CROSSINGS = 92 - 62;
constexpr size_t PAYLOAD_PART_LAYOUT = 80 - 62;
constexpr size_t PAYLOAD_TURNING = 82 - 62;
constexpr size_t PAYLOAD_ROOT_Y = 82 - 62;
constexpr size_t PAYLOAD_ROOT_Z = 90 - 62;
// Both classes: the gid is the owner, and names a player.
inline bool is_player_packet(const uint8_t* p_in, size_t p_count, uint8_t p_class, EntityPacket& r_packet) {
	return p_count == (size_t)ENTITY_PACKET_BYTES && decodeEntityPacket(p_in, r_packet) &&
	       r_packet.classOwner >> 24 == p_class && r_packet.gid != 0 &&
	       r_packet.gid == (r_packet.classOwner & 0xffffff);
}
} // namespace detail

// A run lies in two pieces of the packet: before the class and the command, and after them.
constexpr size_t RUN_FIRST = 4;
constexpr size_t RUN_BEFORE = 36;
constexpr size_t RUN_SECOND = 56;

inline void encode_move(Move const& p_move, uint8_t r_out[ENTITY_PACKET_BYTES]) {
	uint8_t run[MOVE_RUN_BYTES] = {};
	detail::put(run, p_move.zone, 4);
	detail::put(run + 4, p_move.player, 4);
	detail::put(run + 8, p_move.tick, 8);
	detail::put(run + 16, (uint16_t)p_move.direction_x, 2);
	detail::put(run + 18, (uint16_t)p_move.direction_z, 2);
	detail::put(run + 20, p_move.parts, 2);
	run[22] = p_move.earlier_count;
	run[23] = p_move.crossed;
	for (size_t index = 0; index < std::min<size_t>(p_move.earlier_count, MOVE_EARLIER_MOST); index++) {
		detail::put(run + 24 + 4 * index, (uint16_t)p_move.earlier[index].x, 2);
		detail::put(run + 26 + 4 * index, (uint16_t)p_move.earlier[index].z, 2);
	}
	if (p_move.crossed != 0) {
		detail::put(run + 52, p_move.tick_there, 8);
		detail::put(run + 60, p_move.zone_there, 4);
	}
	std::fill(r_out, r_out + ENTITY_PACKET_BYTES, (uint8_t)0);
	std::copy(run, run + RUN_BEFORE, r_out + RUN_FIRST);
	std::copy(run + RUN_BEFORE, run + MOVE_RUN_BYTES, r_out + RUN_SECOND);
	detail::put(r_out + 48, (uint32_t)CLASS_COMMAND << 24, 4);
	detail::put(r_out + 52, (MOVE_RUN_BYTES << 16) | COMMAND_MOVE, 4);
}

// False unless the bytes are exactly a MOVE that a player could have sent.
inline bool decode_move(const uint8_t* p_in, size_t p_count, Move& r_move) {
	if (p_count != (size_t)ENTITY_PACKET_BYTES) {
		return false;
	}
	uint8_t run[MOVE_RUN_BYTES];
	std::copy(p_in + RUN_FIRST, p_in + RUN_FIRST + RUN_BEFORE, run);
	std::copy(p_in + RUN_SECOND, p_in + RUN_SECOND + MOVE_RUN_BYTES - RUN_BEFORE, run + RUN_BEFORE);
	r_move = {};
	r_move.zone = (uint32_t)detail::get(run, 4);
	r_move.player = (uint32_t)detail::get(run + 4, 4);
	r_move.tick = detail::get(run + 8, 8);
	r_move.direction_x = (int16_t)detail::get(run + 16, 2);
	r_move.direction_z = (int16_t)detail::get(run + 18, 2);
	r_move.parts = (uint16_t)detail::get(run + 20, 2);
	r_move.earlier_count = run[22];
	r_move.crossed = run[23];
	if (r_move.earlier_count > MOVE_EARLIER_MOST || r_move.crossed > MOVE_CROSSED_MOST ||
	    r_move.tick < r_move.crossed) {
		return false;
	}
	for (size_t index = 0; index < r_move.earlier_count; index++) {
		r_move.earlier[index] = { (int16_t)detail::get(run + 24 + 4 * index, 2),
			                      (int16_t)detail::get(run + 26 + 4 * index, 2) };
	}
	if (r_move.crossed != 0) {
		r_move.tick_there = detail::get(run + 52, 8);
		r_move.zone_there = (uint32_t)detail::get(run + 60, 4);
	}
	// What encodes to other bytes has a byte set that a MOVE has not: its class, its length, its gid or its rest.
	uint8_t canonical[ENTITY_PACKET_BYTES];
	encode_move(r_move, canonical);
	return std::equal(canonical, canonical + ENTITY_PACKET_BYTES, p_in) && r_move.player != 0 &&
	       r_move.player <= 0xffffff && detail::parts_listed(r_move.parts);
}

inline void encode_avatar(Avatar const& p_avatar, uint8_t r_out[ENTITY_PACKET_BYTES]) {
	EntityPacket packet;
	packet.gid = p_avatar.player;
	std::copy(p_avatar.root.begin(), p_avatar.root.end(), packet.posUm);
	std::copy(p_avatar.velocity.begin(), p_avatar.velocity.end(), packet.vel);
	packet.hlc = p_avatar.hlc;
	packet.classOwner = ((uint32_t)CLASS_AVATAR << 24) | p_avatar.player;
	detail::put(packet.payload.data() + detail::PAYLOAD_TICK, p_avatar.tick, 8);
	detail::put(packet.payload.data() + detail::PAYLOAD_ZONE, p_avatar.zone, 4);
	detail::put(packet.payload.data() + detail::PAYLOAD_PARTS, p_avatar.parts, 2);
	detail::put(packet.payload.data() + detail::PAYLOAD_INPUT_TICK, p_avatar.input_tick, 8);
	detail::put(packet.payload.data() + detail::PAYLOAD_CROSSINGS, p_avatar.crossings, 4);
	encodeEntityPacket(packet, r_out);
}

// For a receiver of the authority's. An avatar that a client sends is a position, and the authority drops it unread.
// Whether crossings p_one are after p_other. They go round after 2^32, so only which half of the circle counts.
constexpr bool is_later_crossing(uint32_t p_one, uint32_t p_other) {
	return (int32_t)(p_one - p_other) > 0;
}
// Whether a receiver that has p_other of the same person is to take p_one.
inline bool is_later(Avatar const& p_one, Avatar const& p_other) {
	if (p_one.crossings != p_other.crossings) {
		return is_later_crossing(p_one.crossings, p_other.crossings);
	}
	return p_one.tick != p_other.tick ? p_one.tick > p_other.tick : p_one.hlc > p_other.hlc;
}

inline bool decode_avatar(const uint8_t* p_in, size_t p_count, Avatar& r_avatar) {
	EntityPacket packet;
	if (!detail::is_player_packet(p_in, p_count, CLASS_AVATAR, packet) || packet.subIndex != 0) {
		return false;
	}
	r_avatar.player = packet.gid;
	std::copy(packet.posUm, packet.posUm + 3, r_avatar.root.begin());
	std::copy(packet.vel, packet.vel + 3, r_avatar.velocity.begin());
	r_avatar.hlc = packet.hlc;
	r_avatar.tick = detail::get(packet.payload.data() + detail::PAYLOAD_TICK, 8);
	r_avatar.zone = (uint32_t)detail::get(packet.payload.data() + detail::PAYLOAD_ZONE, 4);
	r_avatar.parts = (uint16_t)detail::get(packet.payload.data() + detail::PAYLOAD_PARTS, 2);
	r_avatar.input_tick = detail::get(packet.payload.data() + detail::PAYLOAD_INPUT_TICK, 8);
	r_avatar.crossings = (uint32_t)detail::get(packet.payload.data() + detail::PAYLOAD_CROSSINGS, 4);
	return r_avatar.parts == PARTS_LEFT || detail::parts_listed(r_avatar.parts);
}

inline void encode_tracked_part(TrackedPart const& p_part, uint8_t r_out[ENTITY_PACKET_BYTES]) {
	EntityPacket packet;
	packet.gid = p_part.player;
	std::copy(p_part.position.begin(), p_part.position.end(), packet.posUm);
	std::copy(p_part.velocity.begin(), p_part.velocity.end(), packet.vel);
	std::copy(p_part.rotation.begin(), p_part.rotation.end(), packet.rot);
	packet.hlc = p_part.hlc;
	packet.classOwner = ((uint32_t)CLASS_TRACKED_PART << 24) | p_part.player;
	packet.subIndex = p_part.part;
	detail::put(packet.payload.data() + detail::PAYLOAD_TICK, p_part.tick, 8);
	detail::put(packet.payload.data() + detail::PAYLOAD_ZONE, p_part.zone, 4);
	for (size_t axis = 0; axis < 3; axis++) {
		detail::put(packet.payload.data() + detail::PAYLOAD_TURNING + 2 * axis, (uint16_t)p_part.turning[axis], 2);
	}
	encodeEntityPacket(packet, r_out);
}

inline bool decode_tracked_part(const uint8_t* p_in, size_t p_count, TrackedPart& r_part) {
	EntityPacket packet;
	if (!detail::is_player_packet(p_in, p_count, CLASS_TRACKED_PART, packet) || packet.subIndex < PART_FIRST ||
	    packet.subIndex > PART_LAST) {
		return false;
	}
	r_part.player = packet.gid;
	r_part.part = packet.subIndex;
	std::copy(packet.posUm, packet.posUm + 3, r_part.position.begin());
	std::copy(packet.vel, packet.vel + 3, r_part.velocity.begin());
	std::copy(packet.rot, packet.rot + 3, r_part.rotation.begin());
	r_part.hlc = packet.hlc;
	r_part.tick = detail::get(packet.payload.data() + detail::PAYLOAD_TICK, 8);
	r_part.zone = (uint32_t)detail::get(packet.payload.data() + detail::PAYLOAD_ZONE, 4);
	for (size_t axis = 0; axis < 3; axis++) {
		r_part.turning[axis] = (int16_t)detail::get(packet.payload.data() + detail::PAYLOAD_TURNING + 2 * axis, 2);
	}
	return true;
}

// The first axis of the root lies where the authority's packets have their hlc: a client gives none.
inline void encode_client_part(ClientPart const& p_part, uint8_t r_out[ENTITY_PACKET_BYTES]) {
	EntityPacket packet;
	packet.gid = p_part.player;
	std::copy(p_part.position.begin(), p_part.position.end(), packet.posUm);
	std::copy(p_part.velocity.begin(), p_part.velocity.end(), packet.vel);
	std::copy(p_part.rotation.begin(), p_part.rotation.end(), packet.rot);
	packet.hlc = (uint64_t)p_part.root[0];
	packet.classOwner = ((uint32_t)CLASS_TRACKED_PART << 24) | p_part.player;
	packet.subIndex = p_part.part;
	detail::put(packet.payload.data() + detail::PAYLOAD_TICK, p_part.tick, 8);
	detail::put(packet.payload.data() + detail::PAYLOAD_ZONE, p_part.zone, 4);
	detail::put(packet.payload.data() + detail::PAYLOAD_PART_LAYOUT, PART_LAYOUT, 1);
	detail::put(packet.payload.data() + detail::PAYLOAD_ROOT_Y, (uint64_t)p_part.root[1], 8);
	detail::put(packet.payload.data() + detail::PAYLOAD_ROOT_Z, (uint64_t)p_part.root[2], 8);
	encodeEntityPacket(packet, r_out);
}

// False unless the bytes are exactly a part that a client could have sent, in this layout.
inline bool decode_client_part(const uint8_t* p_in, size_t p_count, ClientPart& r_part) {
	TrackedPart shared;
	if (!decode_tracked_part(p_in, p_count, shared)) {
		return false;
	}
	r_part = { shared.zone,     shared.player,   shared.part, shared.position,
		       shared.velocity, shared.rotation, {},          shared.tick };
	constexpr size_t PAYLOAD = 62;
	r_part.root = { (int64_t)shared.hlc,
		            (int64_t)detail::get(p_in + PAYLOAD + detail::PAYLOAD_ROOT_Y, 8),
		            (int64_t)detail::get(p_in + PAYLOAD + detail::PAYLOAD_ROOT_Z, 8) };
	uint8_t canonical[ENTITY_PACKET_BYTES];
	encode_client_part(r_part, canonical);
	return std::equal(canonical, canonical + ENTITY_PACKET_BYTES, p_in);
}

// The velocity code of a direction (moving.md, The step, 2 and 3).
inline Codes velocity_of(int16_t p_direction_x, int16_t p_direction_z) {
	int64_t x = p_direction_x;
	int64_t z = p_direction_z;
	int64_t squares = x * x + z * z;
	if (squares > DIRECTION_FULL * DIRECTION_FULL) {
		// Under 2^32, where the double square root of a whole number never reaches the next whole number.
		int64_t length = (int64_t)std::sqrt((double)squares);
		x = x * DIRECTION_FULL / length;
		z = z * DIRECTION_FULL / length;
	}
	return { (int16_t)detail::divide_rounded(x * MOVE_SPEED_CODE_MAX, DIRECTION_FULL),
		     0,
		     (int16_t)detail::divide_rounded(z * MOVE_SPEED_CODE_MAX, DIRECTION_FULL) };
}

// The root one island tick later at this velocity code (4).
inline Place step_root(Place p_root, Codes const& p_velocity) {
	for (size_t axis = 0; axis < 3; axis++) {
		p_root[axis] = detail::add_saturated(
		    p_root[axis], detail::divide_rounded(p_velocity[axis] * TICK_FULL_SCALE_UM, DIRECTION_FULL));
	}
	return p_root;
}

// Where a client's part is by the authority's root. What the client's own root is wrong by, the part is wrong by too,
// so the difference is taken out; both places are of one packet, and nothing else is made of the client's root.
inline Place place_by_root(ClientPart const& p_part, Place const& p_root) {
	Place place = {};
	for (size_t axis = 0; axis < 3; axis++) {
		place[axis] =
		    detail::add_saturated(p_root[axis], detail::subtract_saturated(p_part.position[axis], p_part.root[axis]));
	}
	return place;
}

// Held within reach of the root on each axis. An axis that had to be held moves as the root does.
inline void keep_in_reach(Place const& p_root, Codes const& p_root_velocity, Place& r_position, Codes& r_velocity) {
	for (size_t axis = 0; axis < 3; axis++) {
		int64_t within = std::clamp(r_position[axis],
		                            detail::add_saturated(p_root[axis], -PART_REACH_UM),
		                            detail::add_saturated(p_root[axis], PART_REACH_UM));
		if (within != r_position[axis]) {
			r_position[axis] = within;
			r_velocity[axis] = p_root_velocity[axis];
		}
	}
}

} // namespace netphys::player

#endif // FDBSERVER_NETPHYS_PLAYER_PACKETS_H

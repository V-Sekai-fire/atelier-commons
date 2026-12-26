/*
 * NetphysBuild.h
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

/*
 * NetphysBuild.h — a piece a person builds: its commands, its rows and its commit (flow-free).
 *
 * A piece is one term of the geometric IR: a primitive, its sizes, a colour, a place and a turn. It fits the run
 * of a command (layers/vsekaiCommons/design/commands.md), so a person's build is one datagram up and one state
 * down. Pieces are not in the physics guest: nothing collides with them and they never move.
 *
 * Durable first: applyBuild commits the piece under the island's lease before anyone is told of it. A person
 * numbers their builds, so a BUILD that is sent again answers with the piece it already made. Viewers hold
 * pieces as soft state: every piece is told again within PIECE_REPEAT_US, and a client forgets one it has not
 * heard of for PIECE_FORGET_US, so a removal needs no message that must arrive.
 */
#ifndef FDBSERVER_NETPHYS_NETPHYSBUILD_H
#define FDBSERVER_NETPHYS_NETPHYSBUILD_H
#pragma once

#include "fdbserver/netphys/INetphysTxn.h"
#include "fdbserver/netphys/NetphysLease.h"
#include "fdbserver/netphys/NetphysWire.h"
#include "fdbserver/netphys/RelEngine.h"
#include "fdbserver/netphys/StoreCatalog.h"

#include <algorithm>
#include <array>
#include <compare>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <utility>
#include <vector>

namespace netphys {
namespace build {

// ---- the commands ------------------------------------------------------------------------------------

inline constexpr uint16_t COMMAND_BUILD = 2; // up: make this piece
inline constexpr uint16_t COMMAND_BUILT = 3; // down: this piece is in the world
inline constexpr uint16_t COMMAND_REMOVE = 4; // up: take my piece away
inline constexpr uint16_t COMMAND_BUILD_ANSWER = 5; // down, to the person who asked, after the commit
inline constexpr uint16_t COMMAND_STANDING = 6; // down: a newcomer has now been told of all that stands in the zone
inline constexpr uint16_t COMMAND_MAKER = 7; // up: this is my name; down: this is that maker's name

inline constexpr size_t RUN_BYTES = 78;
inline constexpr size_t PIECE_BYTES = 74;
inline constexpr size_t REMOVE_BYTES = 16;
inline constexpr size_t ANSWER_BYTES = 20;
inline constexpr size_t STANDING_BYTES = 4;
inline constexpr size_t MAKER_BYTES = 78;
inline constexpr size_t NAME_BYTES = 35; // of each name, UTF-8, the rest of the field zero

// The primitives of design/geometry_codes.md that a piece may be, by their codes.
enum PieceOp : uint8_t { PIECE_SPHERE = 0x01, PIECE_BOX = 0x02, PIECE_CAPSULE = 0x04, PIECE_TORUS = 0x07 };

// BUILT names the piece by its gid; BUILD has the builder's own number in the same place.
struct Piece {
	uint32_t zone = 0;
	uint32_t player = 0; // who built it
	uint32_t number = 0;
	uint32_t circle = 0;
	uint32_t creator = 0;
	uint8_t op = 0;
	uint8_t colour[3] = { 0, 0, 0 };
	// sphere: radius. box: half-extents. capsule: half-height, radius. torus: major, minor radius. The rest is 0.
	uint32_t sizes[3] = { 0, 0, 0 };
	int64_t micrometres[3] = { 0, 0, 0 };
	int16_t turn[3] = { 0, 0, 0 }; // swing-twist codes (NetphysWire.h)
	uint32_t fromZone = 0; // the piece this one was made from, or zero
	uint32_t fromGid = 0;

	bool operator==(Piece const&) const = default;
};

struct Removal {
	uint32_t zone = 0;
	uint32_t player = 0;
	uint32_t gid = 0;
	uint32_t number = 0; // the builder's own number for the request, as of a build
	bool operator==(Removal const&) const = default;
};

// What is shown on a player's pieces: the circle they are published under, which may be empty, and the name of the one
// who made them.
struct Maker {
	uint32_t zone = 0;
	uint32_t player = 0;
	std::string circle;
	std::string creatorName;
	bool operator==(Maker const&) const = default;
};

enum AnswerCode : uint32_t {
	ANSWER_COMMITTED = 0,
	ANSWER_DENIED = 1, // no grant, or not the maker
	ANSWER_CONFLICT = 2,
	ANSWER_ERROR = 3,
	ANSWER_FENCED = 4, // this node no longer holds the island
	ANSWER_NOT_A_PIECE = 5, // an unknown primitive, a size or a place out of range
	ANSWER_FULL = 6
};

struct Answer {
	uint32_t zone = 0;
	uint32_t player = 0;
	uint32_t number = 0;
	uint32_t gid = 0;
	uint32_t code = ANSWER_ERROR;
	bool operator==(Answer const&) const = default;
};

using Run = std::array<uint8_t, RUN_BYTES>;
using PacketBytes = std::array<uint8_t, ENTITY_PACKET_BYTES>;

// The run is bytes 4-39 and then 56-97 of the packet.
inline size_t runOffset(size_t p_index) {
	return p_index < 36 ? 4 + p_index : 56 + (p_index - 36);
}

template <class T>
void putLittle(Run& r_run, size_t p_at, T p_value) {
	for (size_t index = 0; index < sizeof(T); index++) {
		r_run[p_at + index] = (uint8_t)((uint64_t)p_value >> (8 * index));
	}
}

template <class T>
T getLittle(Run const& p_run, size_t p_at) {
	uint64_t value = 0;
	for (size_t index = 0; index < sizeof(T); index++) {
		value |= (uint64_t)p_run[p_at + index] << (8 * index);
	}
	return (T)value;
}

inline PacketBytes commandPacket(uint16_t p_type, size_t p_used, Run const& p_run) {
	PacketBytes packet{};
	packet[51] = CLASS_COMMAND; // the top byte of class_owner
	packet[52] = (uint8_t)p_type;
	packet[53] = (uint8_t)(p_type >> 8);
	packet[54] = (uint8_t)p_used;
	packet[55] = (uint8_t)(p_used >> 8);
	for (size_t index = 0; index < p_used; index++) {
		packet[runOffset(index)] = p_run[index];
	}
	return packet;
}

// The type of a command datagram, or 0 for anything that is not exactly one command.
inline uint16_t commandType(const uint8_t* p_bytes, size_t p_count) {
	if (p_count != (size_t)ENTITY_PACKET_BYTES || p_bytes[51] != CLASS_COMMAND) {
		return 0;
	}
	return (uint16_t)(p_bytes[52] | (p_bytes[53] << 8));
}

// The run of a command of this type and length. Every byte a command does not define must be zero, so that one
// command has one encoding.
inline std::optional<Run> commandRun(const uint8_t* p_bytes, size_t p_count, uint16_t p_type, size_t p_used) {
	if (commandType(p_bytes, p_count) != p_type || (size_t)(p_bytes[54] | (p_bytes[55] << 8)) != p_used) {
		return {};
	}
	Run run{};
	for (size_t index = 0; index < p_used; index++) {
		run[index] = p_bytes[runOffset(index)];
	}
	PacketBytes again = commandPacket(p_type, p_used, run);
	if (std::memcmp(again.data(), p_bytes, again.size()) != 0) {
		return {};
	}
	return run;
}

inline PacketBytes encodePiece(uint16_t p_type, Piece const& p_piece) {
	Run run{};
	putLittle(run, 0, p_piece.zone);
	putLittle(run, 4, p_piece.player);
	putLittle(run, 8, p_piece.number);
	putLittle(run, 12, p_piece.circle);
	putLittle(run, 16, p_piece.creator);
	run[20] = p_piece.op;
	for (size_t index = 0; index < 3; index++) {
		run[21 + index] = p_piece.colour[index];
		putLittle(run, 24 + 4 * index, p_piece.sizes[index]);
		putLittle(run, 36 + 8 * index, p_piece.micrometres[index]);
		putLittle(run, 60 + 2 * index, p_piece.turn[index]);
	}
	putLittle(run, 66, p_piece.fromZone);
	putLittle(run, 70, p_piece.fromGid);
	return commandPacket(p_type, PIECE_BYTES, run);
}

inline std::optional<Piece> decodePiece(uint16_t p_type, const uint8_t* p_bytes, size_t p_count) {
	std::optional<Run> run = commandRun(p_bytes, p_count, p_type, PIECE_BYTES);
	if (!run.has_value()) {
		return {};
	}
	Piece piece;
	piece.zone = getLittle<uint32_t>(*run, 0);
	piece.player = getLittle<uint32_t>(*run, 4);
	piece.number = getLittle<uint32_t>(*run, 8);
	piece.circle = getLittle<uint32_t>(*run, 12);
	piece.creator = getLittle<uint32_t>(*run, 16);
	piece.op = (*run)[20];
	for (size_t index = 0; index < 3; index++) {
		piece.colour[index] = (*run)[21 + index];
		piece.sizes[index] = getLittle<uint32_t>(*run, 24 + 4 * index);
		piece.micrometres[index] = getLittle<int64_t>(*run, 36 + 8 * index);
		piece.turn[index] = getLittle<int16_t>(*run, 60 + 2 * index);
	}
	piece.fromZone = getLittle<uint32_t>(*run, 66);
	piece.fromGid = getLittle<uint32_t>(*run, 70);
	return piece;
}

inline PacketBytes encodeRemoval(Removal const& p_removal) {
	Run run{};
	putLittle(run, 0, p_removal.zone);
	putLittle(run, 4, p_removal.player);
	putLittle(run, 8, p_removal.gid);
	putLittle(run, 12, p_removal.number);
	return commandPacket(COMMAND_REMOVE, REMOVE_BYTES, run);
}

inline std::optional<Removal> decodeRemoval(const uint8_t* p_bytes, size_t p_count) {
	std::optional<Run> run = commandRun(p_bytes, p_count, COMMAND_REMOVE, REMOVE_BYTES);
	if (!run.has_value()) {
		return {};
	}
	return Removal{ getLittle<uint32_t>(*run, 0),
		            getLittle<uint32_t>(*run, 4),
		            getLittle<uint32_t>(*run, 8),
		            getLittle<uint32_t>(*run, 12) };
}

inline PacketBytes encodeAnswer(Answer const& p_answer) {
	Run run{};
	putLittle(run, 0, p_answer.zone);
	putLittle(run, 4, p_answer.player);
	putLittle(run, 8, p_answer.number);
	putLittle(run, 12, p_answer.gid);
	putLittle(run, 16, p_answer.code);
	return commandPacket(COMMAND_BUILD_ANSWER, ANSWER_BYTES, run);
}

inline std::optional<Answer> decodeAnswer(const uint8_t* p_bytes, size_t p_count) {
	std::optional<Run> run = commandRun(p_bytes, p_count, COMMAND_BUILD_ANSWER, ANSWER_BYTES);
	if (!run.has_value()) {
		return {};
	}
	return Answer{ getLittle<uint32_t>(*run, 0),
		           getLittle<uint32_t>(*run, 4),
		           getLittle<uint32_t>(*run, 8),
		           getLittle<uint32_t>(*run, 12),
		           getLittle<uint32_t>(*run, 16) };
}

inline PacketBytes encodeStanding(uint32_t p_zone) {
	Run run{};
	putLittle(run, 0, p_zone);
	return commandPacket(COMMAND_STANDING, STANDING_BYTES, run);
}

inline std::optional<uint32_t> decodeStanding(const uint8_t* p_bytes, size_t p_count) {
	std::optional<Run> run = commandRun(p_bytes, p_count, COMMAND_STANDING, STANDING_BYTES);
	return run.has_value() ? std::optional<uint32_t>(getLittle<uint32_t>(*run, 0)) : std::nullopt;
}

// Whether a name may be shown to others: UTF-8 that fits, with no control character and none
// that turns the direction of the text around it.
inline bool isName(std::string const& p_name) {
	if (p_name.size() > NAME_BYTES || !store::validUtf8(std::vector<uint8_t>(p_name.begin(), p_name.end()))) {
		return false;
	}
	uint32_t letter = 0;
	for (size_t at = 0; at < p_name.size(); at++) {
		const uint8_t byte = (uint8_t)p_name[at];
		letter = byte < 0x80   ? byte
		         : byte < 0xC0 ? letter << 6 | (byte & 0x3F)
		                       : byte & (byte < 0xE0   ? 0x1F
		                                 : byte < 0xF0 ? 0x0F
		                                               : 0x07);
		if (at + 1 < p_name.size() && ((uint8_t)p_name[at + 1] >> 6) == 0x02) {
			continue; // the letter goes on
		}
		if (letter < 0x20 || (letter >= 0x7F && letter <= 0x9F) || (letter >= 0x200E && letter <= 0x200F) ||
		    (letter >= 0x2028 && letter <= 0x202E) || (letter >= 0x2066 && letter <= 0x2069)) {
			return false;
		}
	}
	return true;
}

inline PacketBytes encodeMaker(Maker const& p_maker) {
	Run run{};
	putLittle(run, 0, p_maker.zone);
	putLittle(run, 4, p_maker.player);
	for (size_t index = 0; index < NAME_BYTES; index++) {
		run[8 + index] = index < p_maker.circle.size() ? (uint8_t)p_maker.circle[index] : 0;
		run[8 + NAME_BYTES + index] = index < p_maker.creatorName.size() ? (uint8_t)p_maker.creatorName[index] : 0;
	}
	return commandPacket(COMMAND_MAKER, MAKER_BYTES, run);
}

inline std::optional<Maker> decodeMaker(const uint8_t* p_bytes, size_t p_count) {
	std::optional<Run> run = commandRun(p_bytes, p_count, COMMAND_MAKER, MAKER_BYTES);
	if (!run.has_value()) {
		return {};
	}
	Maker maker;
	maker.zone = getLittle<uint32_t>(*run, 0);
	maker.player = getLittle<uint32_t>(*run, 4);
	for (size_t index = 0; index < NAME_BYTES && (*run)[8 + index] != 0; index++) {
		maker.circle.push_back((char)(*run)[8 + index]);
	}
	for (size_t index = 0; index < NAME_BYTES && (*run)[8 + NAME_BYTES + index] != 0; index++) {
		maker.creatorName.push_back((char)(*run)[8 + NAME_BYTES + index]);
	}
	// Nothing may follow the zero that ends a name, and a maker has one.
	const PacketBytes again = encodeMaker(maker);
	if (std::memcmp(again.data(), p_bytes, again.size()) != 0 || maker.creatorName.empty() || !isName(maker.circle) ||
	    !isName(maker.creatorName)) {
		return {};
	}
	return maker;
}

// ---- what a piece may be -----------------------------------------------------------------------------

inline constexpr uint32_t SIZE_LEAST_MICROMETRES = 10'000;
inline constexpr uint32_t SIZE_MOST_MICROMETRES = 10'000'000;
// How far from the middle of its island a piece may stand. The authority does not know where the builder is, so
// this is the island's bound and not the builder's reach.
inline constexpr int64_t PLACE_MOST_MICROMETRES = 100'000'000;
inline constexpr uint32_t PIECES_MOST_IN_ZONE = 1024;

inline size_t sizesOf(uint8_t p_op) {
	switch (p_op) {
	case PIECE_SPHERE:
		return 1;
	case PIECE_BOX:
		return 3;
	case PIECE_CAPSULE:
	case PIECE_TORUS:
		return 2;
	default:
		return 0;
	}
}

inline bool isPiece(Piece const& p_piece, int64_t const p_islandMicrometres[3]) {
	const size_t count = sizesOf(p_piece.op);
	if (count == 0) {
		return false;
	}
	for (size_t index = 0; index < 3; index++) {
		const uint32_t size = p_piece.sizes[index];
		if (index < count ? size < SIZE_LEAST_MICROMETRES || size > SIZE_MOST_MICROMETRES : size != 0) {
			return false;
		}
		// Compare without subtracting: a hostile position must not overflow.
		const int64_t middle = p_islandMicrometres[index];
		if (p_piece.micrometres[index] < middle - PLACE_MOST_MICROMETRES ||
		    p_piece.micrometres[index] > middle + PLACE_MOST_MICROMETRES) {
			return false;
		}
	}
	// The hole of a torus must be open.
	return p_piece.op != PIECE_TORUS || p_piece.sizes[1] < p_piece.sizes[0];
}

// ---- the rows ----------------------------------------------------------------------------------------

inline constexpr uint64_t SPACE = 1; // the cube sandbox, as NetphysScene.h
inline constexpr store::StoreInteger PIECE_RELATION = 2;
inline constexpr store::StoreInteger ASKED_RELATION = 3; // (zone, player, number) -> the gid that build made
inline constexpr store::StoreInteger COUNT_RELATION = 4; // zone -> the newest gid given, and the pieces standing
inline constexpr store::StoreInteger MAKER_RELATION = 5; // (zone, player) -> the names shown on their pieces

inline store::Element integer(int64_t p_value) {
	return store::Element::makeInteger((store::StoreInteger)p_value);
}

inline store::Layout integerLayout(const char* p_name,
                                   std::vector<const char*> const& p_key,
                                   std::vector<const char*> const& p_value) {
	store::Layout layout;
	layout.name = store::utf8Of(p_name);
	for (const char* name : p_key) {
		layout.keyColumns.push_back({ store::utf8Of(name), store::TypeFamily::Integer });
	}
	for (const char* name : p_value) {
		layout.valueColumns.push_back({ store::utf8Of(name), store::TypeFamily::Integer });
	}
	return layout;
}

inline store::Layout const& pieceLayout() {
	static const store::Layout layout = integerLayout("build_piece",
	                                                  { "zone", "gid" },
	                                                  { "player",
	                                                    "circle",
	                                                    "creator",
	                                                    "op",
	                                                    "red",
	                                                    "green",
	                                                    "blue",
	                                                    "size_a_um",
	                                                    "size_b_um",
	                                                    "size_c_um",
	                                                    "x_um",
	                                                    "y_um",
	                                                    "z_um",
	                                                    "swing_x",
	                                                    "swing_z",
	                                                    "twist",
	                                                    "from_zone",
	                                                    "from_gid" });
	return layout;
}

inline store::Layout const& askedLayout() {
	static const store::Layout layout = integerLayout("build_asked", { "zone", "player", "number" }, { "gid" });
	return layout;
}

inline store::Layout const& countLayout() {
	static const store::Layout layout = integerLayout("build_count", { "zone" }, { "newest_gid", "standing" });
	return layout;
}

inline store::Layout const& makerLayout() {
	static const store::Layout layout = [] {
		store::Layout out = integerLayout("build_maker", { "zone", "player" }, {});
		out.valueColumns = { { store::utf8Of("circle"), store::TypeFamily::String },
			                 { store::utf8Of("creator_name"), store::TypeFamily::String } };
		return out;
	}();
	return layout;
}

inline std::vector<store::Row> schemaRows() {
	std::vector<store::Row> rows;
	for (std::pair<store::StoreInteger, store::Layout const*> each :
	     { std::pair<store::StoreInteger, store::Layout const*>{ PIECE_RELATION, &pieceLayout() },
	       { ASKED_RELATION, &askedLayout() },
	       { COUNT_RELATION, &countLayout() },
	       { MAKER_RELATION, &makerLayout() } }) {
		store::Row row;
		row.space = SPACE;
		row.relation = store::SCHEMA_RELATION;
		row.key = { store::Element::makeInteger(each.first), store::Element::makeInteger(0) };
		row.value = store::layoutValues(*each.second);
		rows.push_back(std::move(row));
	}
	return rows;
}

inline std::vector<uint8_t> bytesOf(ByteString const& p_text) {
	return std::vector<uint8_t>(p_text.begin(), p_text.end());
}

// The layouts are the program's own; the `schema` rows say the same to every other reader of the store.
inline store::Catalog const& catalog() {
	static const store::Catalog known = [] {
		store::Catalog out;
		for (store::Row const& row : schemaRows()) {
			out = store::addSchemaRow(out, bytesOf(store::rowKey(row)), bytesOf(store::rowValue(row))).value();
		}
		return out;
	}();
	return known;
}

inline store::Row rowOf(store::StoreInteger p_relation,
                        std::vector<int64_t> const& p_key,
                        std::vector<int64_t> const& p_value) {
	store::Row row;
	row.space = SPACE;
	row.relation = p_relation;
	for (int64_t value : p_key) {
		row.key.push_back(integer(value));
	}
	for (int64_t value : p_value) {
		row.value.push_back(integer(value));
	}
	return row;
}

inline store::Row pieceRow(Piece const& p_piece) {
	return rowOf(PIECE_RELATION,
	             { p_piece.zone, p_piece.number },
	             { p_piece.player,
	               p_piece.circle,
	               p_piece.creator,
	               p_piece.op,
	               p_piece.colour[0],
	               p_piece.colour[1],
	               p_piece.colour[2],
	               p_piece.sizes[0],
	               p_piece.sizes[1],
	               p_piece.sizes[2],
	               p_piece.micrometres[0],
	               p_piece.micrometres[1],
	               p_piece.micrometres[2],
	               p_piece.turn[0],
	               p_piece.turn[1],
	               p_piece.turn[2],
	               p_piece.fromZone,
	               p_piece.fromGid });
}

inline std::optional<Piece> pieceOf(store::Row const& p_row) {
	Piece piece;
	auto value = [&p_row](size_t p_index) { return (int64_t)p_row.value[p_index].integer; };
	piece.zone = (uint32_t)p_row.key[0].integer;
	piece.number = (uint32_t)p_row.key[1].integer;
	piece.player = (uint32_t)value(0);
	piece.circle = (uint32_t)value(1);
	piece.creator = (uint32_t)value(2);
	piece.op = (uint8_t)value(3);
	for (size_t index = 0; index < 3; index++) {
		piece.colour[index] = (uint8_t)value(4 + index);
		piece.sizes[index] = (uint32_t)value(7 + index);
		piece.micrometres[index] = value(10 + index);
		piece.turn[index] = (int16_t)value(13 + index);
	}
	piece.fromZone = (uint32_t)value(16);
	piece.fromGid = (uint32_t)value(17);
	// A value that does not fit its field was not written by this program.
	return pieceRow(piece).value == p_row.value ? std::optional<Piece>(piece) : std::nullopt;
}

inline ByteString pieceKey(uint32_t p_zone, uint32_t p_gid) {
	Piece piece;
	piece.zone = p_zone;
	piece.number = p_gid;
	return store::rowKey(pieceRow(piece));
}

inline store::Row makerRow(Maker const& p_maker) {
	store::Row row = rowOf(MAKER_RELATION, { p_maker.zone, p_maker.player }, {});
	row.value = { store::Element::makeString(store::utf8Of(p_maker.circle.c_str())),
		          store::Element::makeString(store::utf8Of(p_maker.creatorName.c_str())) };
	return row;
}

inline std::string zonePrefix(store::StoreInteger p_relation, uint32_t p_zone) {
	return store::packElements({ integer((int64_t)SPACE), store::Element::makeInteger(p_relation), integer(p_zone) });
}

// The fact that lets a player build in a zone, beside the grants the seed writes.
inline ByteString grantKey(uint32_t p_player, uint32_t p_zone) {
	return releng::encodeTuple({ "edb", "may_build", std::to_string(p_player), std::to_string(p_zone) });
}

// ---- the commit --------------------------------------------------------------------------------------

// Who this node is to the island. Without leases there is one node and nothing to fence.
struct Fence {
	bool leased = false;
	uint64_t node = 0;
	uint64_t epoch = 0;
};

template <class Txn>
typename Txn::template Result<bool> stillOurs(Txn& p_txn, uint32_t p_zone, Fence p_fence) {
	if (!p_fence.leased) {
		co_return true;
	}
	std::optional<keys::LeaseRecord> lease = co_await leaseRead(p_txn, p_zone);
	co_return lease.has_value() && lease->owner == p_fence.node && lease->epoch == p_fence.epoch;
}

// The integers of one row, or none when it is absent or does not conform.
template <class Txn>
typename Txn::template Result<std::vector<int64_t>> readIntegers(Txn& p_txn, ByteString p_key) {
	std::optional<ByteString> raw = co_await p_txn.get(ByteView(p_key));
	std::vector<int64_t> out;
	if (raw.has_value()) {
		std::optional<store::Row> row = store::decodeRow(catalog(), bytesOf(p_key), bytesOf(*raw));
		if (row.has_value()) {
			for (store::Element const& element : row->value) {
				out.push_back((int64_t)element.integer);
			}
		}
	}
	co_return out;
}

// One piece as it stands, or none.
template <class Txn>
typename Txn::template Result<std::optional<Piece>> readPiece(Txn& p_txn, uint32_t p_zone, uint32_t p_gid) {
	const ByteString key = pieceKey(p_zone, p_gid);
	std::optional<ByteString> raw = co_await p_txn.get(ByteView(key));
	std::optional<Piece> piece;
	if (raw.has_value()) {
		std::optional<store::Row> row = store::decodeRow(catalog(), bytesOf(key), bytesOf(*raw));
		piece = row.has_value() ? pieceOf(*row) : std::nullopt;
	}
	co_return piece;
}

// Commits p_asked, whose number is the builder's own, and answers with the gid it stands under. The replay of an
// unknown result needs nothing special: it finds the row of the attempt that landed, as a repeat from the wire does.
// r_standing is the piece as it stands with that answer, or none when it was taken away before a repeat.
template <class Txn>
typename Txn::template Result<Answer> applyBuild(Txn& p_txn,
                                                 Piece p_asked,
                                                 std::array<int64_t, 3> p_islandMicrometres,
                                                 Fence p_fence,
                                                 std::optional<Piece>& r_standing) {
	Answer answer{ p_asked.zone, p_asked.player, p_asked.number, 0, ANSWER_NOT_A_PIECE };
	if (!isPiece(p_asked, p_islandMicrometres.data())) {
		co_return answer;
	}
	const ByteString askedKey =
	    store::rowKey(rowOf(ASKED_RELATION, { p_asked.zone, p_asked.player, p_asked.number }, { 0 }));
	const ByteString countKey = store::rowKey(rowOf(COUNT_RELATION, { p_asked.zone }, { 0, 0 }));
	for (;;) {
		int transient = 0;
		try {
			if (!co_await stillOurs(p_txn, p_asked.zone, p_fence)) {
				answer.code = ANSWER_FENCED;
				co_return answer;
			}
			std::optional<ByteString> grant = co_await p_txn.get(ByteView(grantKey(p_asked.player, p_asked.zone)));
			if (!grant.has_value()) {
				answer.code = ANSWER_DENIED;
				co_return answer;
			}
			std::vector<int64_t> asked = co_await readIntegers(p_txn, askedKey);
			if (!asked.empty()) {
				r_standing = co_await readPiece(p_txn, p_asked.zone, (uint32_t)asked[0]);
				answer.gid = (uint32_t)asked[0];
				answer.code = ANSWER_COMMITTED;
				co_return answer;
			}
			std::vector<int64_t> count = co_await readIntegers(p_txn, countKey);
			const int64_t newest = count.empty() ? 0 : count[0];
			const int64_t standing = count.empty() ? 0 : count[1];
			if (standing >= PIECES_MOST_IN_ZONE) {
				answer.code = ANSWER_FULL;
				co_return answer;
			}
			Piece piece = p_asked;
			piece.number = (uint32_t)(newest + 1);
			for (store::Row const& row :
			     { pieceRow(piece),
			       rowOf(ASKED_RELATION, { p_asked.zone, p_asked.player, p_asked.number }, { piece.number }),
			       rowOf(COUNT_RELATION, { p_asked.zone }, { newest + 1, standing + 1 }) }) {
				p_txn.set(store::rowKey(row), store::rowValue(row));
			}
			co_await p_txn.commit();
			r_standing = piece;
			answer.gid = piece.number;
			answer.code = ANSWER_COMMITTED;
			co_return answer;
		} catch (typename Txn::Error& error) {
			transient = Txn::code(error);
			if (transient == TXN_OPERATION_CANCELLED) {
				throw;
			}
		}
		// A conflict is two builds at once. Both are wanted, so it is replayed like any other transient.
		co_await p_txn.onError(transient);
	}
}

// Commits a player's names for a zone they may build in. The answer has no number: a name is a state, and the newest
// one stands.
template <class Txn>
typename Txn::template Result<Answer> applyMaker(Txn& p_txn, Maker p_maker, Fence p_fence) {
	Answer answer{ p_maker.zone, p_maker.player, 0, 0, ANSWER_ERROR };
	const store::Row row = makerRow(p_maker);
	for (;;) {
		int transient = 0;
		try {
			if (!co_await stillOurs(p_txn, p_maker.zone, p_fence)) {
				answer.code = ANSWER_FENCED;
				co_return answer;
			}
			std::optional<ByteString> grant = co_await p_txn.get(ByteView(grantKey(p_maker.player, p_maker.zone)));
			if (!grant.has_value()) {
				answer.code = ANSWER_DENIED;
				co_return answer;
			}
			p_txn.set(store::rowKey(row), store::rowValue(row));
			co_await p_txn.commit();
			answer.code = ANSWER_COMMITTED;
			co_return answer;
		} catch (typename Txn::Error& error) {
			transient = Txn::code(error);
			if (transient == TXN_OPERATION_CANCELLED) {
				throw;
			}
		}
		co_await p_txn.onError(transient);
	}
}

// Takes a piece away for the one who made it. A piece already gone is a success: that is what was asked for.
template <class Txn>
typename Txn::template Result<Answer> applyRemoval(Txn& p_txn, Removal p_removal, Fence p_fence) {
	Answer answer{ p_removal.zone, p_removal.player, p_removal.number, p_removal.gid, ANSWER_ERROR };
	const ByteString key = pieceKey(p_removal.zone, p_removal.gid);
	const ByteString countKey = store::rowKey(rowOf(COUNT_RELATION, { p_removal.zone }, { 0, 0 }));
	for (;;) {
		int transient = 0;
		try {
			if (!co_await stillOurs(p_txn, p_removal.zone, p_fence)) {
				answer.code = ANSWER_FENCED;
				co_return answer;
			}
			std::vector<int64_t> piece = co_await readIntegers(p_txn, key);
			if (piece.empty()) {
				answer.code = ANSWER_COMMITTED;
				co_return answer;
			}
			if (piece[0] != (int64_t)p_removal.player) {
				answer.code = ANSWER_DENIED;
				co_return answer;
			}
			std::vector<int64_t> count = co_await readIntegers(p_txn, countKey);
			if (count.size() == 2) {
				store::Row row = rowOf(COUNT_RELATION, { p_removal.zone }, { count[0], count[1] - 1 });
				p_txn.set(store::rowKey(row), store::rowValue(row));
			}
			p_txn.clear(key);
			co_await p_txn.commit();
			answer.code = ANSWER_COMMITTED;
			co_return answer;
		} catch (typename Txn::Error& error) {
			transient = Txn::code(error);
			if (transient == TXN_OPERATION_CANCELLED) {
				throw;
			}
		}
		co_await p_txn.onError(transient);
	}
}

// A range of a zone's rows, whole. It fails when it can't be read, for no rows would mean that nothing stands.
template <class Txn>
typename Txn::template Result<RangeResult> readZone(Txn& p_txn, std::string p_prefix, int p_limit) {
	for (;;) {
		int transient = 0;
		try {
			co_return co_await p_txn.getRange(ByteView(p_prefix), ByteView(releng::strinc(p_prefix)), p_limit);
		} catch (typename Txn::Error& error) {
			transient = Txn::code(error);
			if (transient == TXN_OPERATION_CANCELLED) {
				throw;
			}
		}
		co_await p_txn.onError(transient);
	}
}

// The pieces standing in a zone, by gid. A row that does not conform is left out.
template <class Txn>
typename Txn::template Result<std::map<uint32_t, Piece>> readPieces(Txn& p_txn, uint32_t p_zone) {
	std::map<uint32_t, Piece> pieces;
	RangeResult rows = co_await readZone(p_txn, zonePrefix(PIECE_RELATION, p_zone), (int)PIECES_MOST_IN_ZONE + 1);
	for (KeyValue const& entry : rows) {
		std::optional<store::Row> row = store::decodeRow(catalog(), bytesOf(entry.key), bytesOf(entry.value));
		std::optional<Piece> piece = row.has_value() ? pieceOf(*row) : std::nullopt;
		if (piece.has_value()) {
			pieces[piece->number] = *piece;
		}
	}
	co_return pieces;
}

// The names of a zone's makers, by player.
template <class Txn>
typename Txn::template Result<std::map<uint32_t, Maker>> readMakers(Txn& p_txn, uint32_t p_zone) {
	std::map<uint32_t, Maker> makers;
	RangeResult rows = co_await readZone(p_txn, zonePrefix(MAKER_RELATION, p_zone), 10'000);
	for (KeyValue const& entry : rows) {
		std::optional<store::Row> row = store::decodeRow(catalog(), bytesOf(entry.key), bytesOf(entry.value));
		if (row.has_value()) {
			Maker maker{ p_zone, (uint32_t)row->key[1].integer, {}, {} };
			maker.circle.assign(row->value[0].bytes.begin(), row->value[0].bytes.end());
			maker.creatorName.assign(row->value[1].bytes.begin(), row->value[1].bytes.end());
			makers[maker.player] = maker;
		}
	}
	co_return makers;
}

// ---- telling viewers ---------------------------------------------------------------------------------

// What a letter is about. A newer one about the same thing takes its place.
struct Subject {
	uint16_t topic = 0; // COMMAND_BUILT for a piece, standing or gone
	uint32_t zone = 0;
	uint32_t id = 0;
	auto operator<=>(Subject const&) const = default;
};

inline std::optional<Subject> subjectOf(const uint8_t* p_bytes, size_t p_count) {
	if (std::optional<Piece> piece = decodePiece(COMMAND_BUILT, p_bytes, p_count)) {
		return Subject{ COMMAND_BUILT, piece->zone, piece->number };
	}
	if (std::optional<Removal> removal = decodeRemoval(p_bytes, p_count)) {
		return Subject{ COMMAND_BUILT, removal->zone, removal->gid };
	}
	if (std::optional<Maker> maker = decodeMaker(p_bytes, p_count)) {
		return Subject{ COMMAND_MAKER, maker->zone, maker->player };
	}
	if (std::optional<uint32_t> zone = decodeStanding(p_bytes, p_count)) {
		return Subject{ COMMAND_STANDING, *zone, 0 };
	}
	return {};
}

// Planted in a test only.
struct MailDefects {
	bool sentIsKnown = false; // a letter that was sent counts as arrived
	bool anyArrivalCounts = false; // what arrived of an older letter counts for the newest
	bool newestAtOnce = false; // a newer letter goes while an older one is under way, and may overtake it
};

// What one viewer was told, one letter a subject and at most one of them under way. It moves on events alone:
// something changed, a letter arrived, a letter was lost. Silence means nothing, and nothing here is due after a time.
class PieceMail {
public:
	MailDefects defects;

	void tell(PacketBytes const& p_packet) {
		const Subject subject = subjectOf(p_packet.data(), p_packet.size()).value();
		std::pair<std::map<Subject, Letter>::iterator, bool> put = letters.try_emplace(subject);
		Letter& letter = put.first->second;
		if (put.second || letter.known) {
			unknown[subject.zone]++;
		}
		letter.packet = p_packet;
		letter.known = false;
		if (!letter.underWay || defects.newestAtOnce) {
			send(letter);
		}
		if (defects.sentIsKnown) {
			know(put.first);
		}
	}

	// Tell a newcomer to a zone all that stands there; once all of it has arrived they are told that it was all.
	void introduce(uint32_t p_zone, std::vector<PacketBytes> const& p_packets) {
		introducing.insert(p_zone);
		for (PacketBytes const& packet : p_packets) {
			tell(packet);
		}
		finishIntroduction(p_zone);
	}

	void heard(const uint8_t* p_bytes, size_t p_count, bool p_arrived) {
		std::optional<Subject> subject = subjectOf(p_bytes, p_count);
		std::map<Subject, Letter>::iterator letter = subject.has_value() ? letters.find(*subject) : letters.end();
		if (letter == letters.end() || !letter->second.underWay ||
		    std::memcmp(letter->second.sent.data(), p_bytes, p_count) != 0) {
			return; // settled already
		}
		letter->second.underWay = false;
		if (p_arrived && (letter->second.sent == letter->second.packet || defects.anyArrivalCounts)) {
			know(letter);
		} else {
			send(letter->second);
		}
	}

	std::vector<PacketBytes> take() { return std::exchange(outgoing, {}); }
	bool hasOutgoing() const { return !outgoing.empty(); }
	bool allKnown() const {
		return std::all_of(unknown.begin(), unknown.end(), [](std::pair<const uint32_t, size_t> const& p_zone) {
			return p_zone.second == 0;
		});
	}

private:
	struct Letter {
		PacketBytes packet{}; // the newest
		PacketBytes sent{}; // the one under way
		bool underWay = false;
		bool known = false;
	};

	void send(Letter& r_letter) {
		r_letter.sent = r_letter.packet;
		r_letter.underWay = !defects.sentIsKnown;
		outgoing.push_back(r_letter.packet);
	}

	void know(std::map<Subject, Letter>::iterator p_letter) {
		const uint32_t zone = p_letter->first.zone;
		p_letter->second.known = true;
		unknown[zone]--;
		finishIntroduction(zone);
	}

	void finishIntroduction(uint32_t p_zone) {
		if (unknown[p_zone] == 0 && introducing.erase(p_zone) != 0) {
			tell(encodeStanding(p_zone));
		}
	}

	std::map<Subject, Letter> letters;
	std::map<uint32_t, size_t> unknown; // zone -> letters not known to have arrived
	std::set<uint32_t> introducing;
	std::vector<PacketBytes> outgoing;
};

} // namespace build
} // namespace netphys

#endif // FDBSERVER_NETPHYS_NETPHYSBUILD_H

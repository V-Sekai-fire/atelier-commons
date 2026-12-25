/*
 * entity_wire_probe.cpp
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

// Prints the wire as the authority's codecs have it, one fact to a line, for gates/scripts/wire_contract.py. Nothing
// is read from the source text: a field is where the bytes change when it alone is set, and a number is listed when
// the decoder takes it. The client's side prints the same lines (client/tests/cube_sandbox/wire_probe.gd).

#include "fdbserver/netphys/player_packets.h"
#if __has_include("fdbserver/netphys/session_wire.h")
#include "fdbserver/netphys/session_wire.h"
#define HAS_SESSION_WIRE 1
#else
#define HAS_SESSION_WIRE 0
#endif

#include <cstdio>
#include <cstring>
#include <functional>
#include <set>
#include <string>
#include <type_traits>
#include <utility>
#include <vector>

using namespace netphys;

namespace {

using Bytes = std::vector<uint8_t>;

// How many members an aggregate has, so that one added to a struct and not to this program does not compile.
struct Anything {
	template <class Member>
	operator Member() const;
};
template <class Struct, size_t... Index>
consteval bool takes(std::index_sequence<Index...>) {
	return requires { Struct{ ((void)Index, Anything{})... }; };
}
template <class Struct, size_t Count>
consteval bool has_members() {
	return takes<Struct>(std::make_index_sequence<Count>{}) && !takes<Struct>(std::make_index_sequence<Count + 1>{});
}

template <class Member>
std::string type_of() {
	std::string bits = std::to_string(8 * sizeof(Member));
	return (std::is_signed_v<Member> ? "Int" : "u") + bits;
}
template <class Element, size_t Count>
std::string type_of_many() {
	return std::is_same_v<Element, uint8_t> ? std::to_string(Count) + " bytes"
	                                        : std::to_string(Count) + " x " + type_of<Element>();
}
template <class Member>
struct Of {
	static std::string name() { return type_of<Member>(); }
};
template <class Element, size_t Count>
struct Of<std::array<Element, Count>> {
	static std::string name() { return type_of_many<Element, Count>(); }
};
template <size_t Count>
struct Of<std::array<player::Direction, Count>> {
	static std::string name() { return type_of_many<int16_t, 2 * Count>(); }
};
template <class Element, size_t Count>
struct Of<Element[Count]> {
	static std::string name() { return type_of_many<Element, Count>(); }
};

// The bytes that differ, as runs: 0-3,48-50.
std::string changed(Bytes const& p_one, Bytes const& p_other) {
	std::string text;
	for (size_t at = 0; at < p_one.size(); at++) {
		if (p_one[at] == p_other[at]) {
			continue;
		}
		size_t first = at;
		while (at + 1 < p_one.size() && p_one[at + 1] != p_other[at + 1]) {
			at++;
		}
		text += (text.empty() ? "" : ",") + std::to_string(first) + "-" + std::to_string(at);
	}
	return text.empty() ? "nowhere" : text;
}

template <class Struct>
class Message {
public:
	// p_empty: what each field is set in alone. Where one field says that others are used, it says so here.
	Message(std::string p_name, Struct p_empty, std::function<Bytes(Struct const&)> p_encode)
	  : name(std::move(p_name)), empty(p_empty), encode(std::move(p_encode)) {
		Bytes bytes = encode(empty);
		std::printf("message %s %zu", name.c_str(), bytes.size());
		if (bytes.size() == (size_t)ENTITY_PACKET_BYTES) {
			std::printf(" class %u sub_index 0x%08x",
			            bytes[51],
			            bytes[52] | bytes[53] << 8 | bytes[54] << 16 | (unsigned)bytes[55] << 24);
		}
		std::printf("\n");
		bytes = encode(Struct{});
		for (size_t at = 0; at < bytes.size(); at++) {
			bool says_which = bytes.size() == (size_t)ENTITY_PACKET_BYTES && at >= 51 && at < 56;
			if (bytes[at] != 0 && !says_which) {
				std::printf("constant %s %zu %u\n", name.c_str(), at, bytes[at]);
			}
		}
	}
	template <class Member>
	Message& field(const char* p_field, Member Struct::* p_member) {
		Struct set = empty;
		std::memset(static_cast<void*>(&(set.*p_member)), 0xff, sizeof(Member));
		return line(p_field, Of<Member>::name(), set);
	}
	// A player has 24 bits where it is also the owner in class_owner.
	Message& owner(uint32_t Struct::* p_member) {
		Struct set = empty;
		set.*p_member = 0xffffff;
		return line("player", "u24", set);
	}

private:
	Message& line(const char* p_field, std::string const& p_type, Struct const& p_set) {
		std::printf("field %s %s %s %s\n",
		            name.c_str(),
		            changed(encode(empty), encode(p_set)).c_str(),
		            p_type.c_str(),
		            p_field);
		return *this;
	}
	std::string name;
	Struct empty;
	std::function<Bytes(Struct const&)> encode;
};

template <class Struct>
std::function<Bytes(Struct const&)> packet(void (*p_encode)(Struct const&, uint8_t*)) {
	return [p_encode](Struct const& p_value) {
		Bytes bytes(ENTITY_PACKET_BYTES);
		p_encode(p_value, bytes.data());
		return bytes;
	};
}

void packets() {
	// An array member counts once for each element.
	static_assert(has_members<EntityPacket, 1 + 3 + 3 + 3 + 1 + 1 + 1 + 3 + 1>());
	Message<EntityPacket>("packet", {}, packet(encodeEntityPacket))
	    .field("gid", &EntityPacket::gid)
	    .field("pos", &EntityPacket::posUm)
	    .field("vel", &EntityPacket::vel)
	    .field("accel", &EntityPacket::accel)
	    .field("hlc", &EntityPacket::hlc)
	    .field("class_owner", &EntityPacket::classOwner)
	    .field("sub_index", &EntityPacket::subIndex)
	    .field("rot", &EntityPacket::rot);

	static_assert(has_members<IslandHeartbeat, 5>());
	Message<IslandHeartbeat>("heartbeat", {}, packet(encodeIslandHeartbeat))
	    .field("zone", &IslandHeartbeat::zone)
	    .field("owner", &IslandHeartbeat::owner)
	    .field("epoch", &IslandHeartbeat::epoch)
	    .field("tick", &IslandHeartbeat::tick)
	    .field("durable_tick", &IslandHeartbeat::durableTick);

	static_assert(has_members<player::Move, 11>());
	player::Move move;
	move.earlier_count = player::MOVE_EARLIER_MOST;
	move.crossed = 1;
	Message<player::Move>("move", move, packet(player::encode_move))
	    .field("zone", &player::Move::zone)
	    .field("player", &player::Move::player)
	    .field("tick", &player::Move::tick)
	    .field("direction_x", &player::Move::direction_x)
	    .field("direction_z", &player::Move::direction_z)
	    .field("parts", &player::Move::parts)
	    .field("earlier_count", &player::Move::earlier_count)
	    .field("crossed", &player::Move::crossed)
	    .field("earlier", &player::Move::earlier)
	    .field("tick_there", &player::Move::tick_there)
	    .field("zone_there", &player::Move::zone_there);

	static_assert(has_members<player::Avatar, 9>());
	Message<player::Avatar>("avatar", {}, packet(player::encode_avatar))
	    .owner(&player::Avatar::player)
	    .field("pos", &player::Avatar::root)
	    .field("vel", &player::Avatar::velocity)
	    .field("hlc", &player::Avatar::hlc)
	    .field("tick", &player::Avatar::tick)
	    .field("zone", &player::Avatar::zone)
	    .field("parts", &player::Avatar::parts)
	    .field("input_tick", &player::Avatar::input_tick)
	    .field("crossings", &player::Avatar::crossings);

	static_assert(has_members<player::TrackedPart, 9>());
	Message<player::TrackedPart>("trackedPart", {}, packet(player::encode_tracked_part))
	    .owner(&player::TrackedPart::player)
	    .field("pos", &player::TrackedPart::position)
	    .field("vel", &player::TrackedPart::velocity)
	    .field("hlc", &player::TrackedPart::hlc)
	    .field("sub_index", &player::TrackedPart::part)
	    .field("rot", &player::TrackedPart::rotation)
	    .field("tick", &player::TrackedPart::tick)
	    .field("zone", &player::TrackedPart::zone)
	    .field("turning", &player::TrackedPart::turning);

	// The root lies in two pieces, so each axis is a field.
	static_assert(has_members<player::ClientPart, 8>());
	struct Client : player::ClientPart {
		int64_t root_x = 0, root_y = 0, root_z = 0;
	};
	Message<Client>("clientPart",
	                {},
	                [](Client const& p_part) {
		                player::ClientPart part = p_part;
		                part.root = { p_part.root_x, p_part.root_y, p_part.root_z };
		                Bytes bytes(ENTITY_PACKET_BYTES);
		                player::encode_client_part(part, bytes.data());
		                return bytes;
	                })
	    .owner(&Client::player)
	    .field<player::Place>("pos", &Client::position)
	    .field<player::Codes>("vel", &Client::velocity)
	    .field<uint32_t>("sub_index", &Client::part)
	    .field<player::Codes>("rot", &Client::rotation)
	    .field<uint64_t>("tick", &Client::tick)
	    .field<uint32_t>("zone", &Client::zone)
	    .field("root_x", &Client::root_x)
	    .field("root_y", &Client::root_y)
	    .field("root_z", &Client::root_z);
}

#if HAS_SESSION_WIRE
void session_commands() {
	using namespace island_authority;
	static_assert(has_members<SessionCommand, 3>());
	for (std::pair<const char*, uint32_t> const& command : { std::pair<const char*, uint32_t>{ "hello", COMMAND_HELLO },
	                                                         { "welcome", COMMAND_WELCOME },
	                                                         { "bye", COMMAND_BYE } }) {
		uint32_t type = command.second;
		Message<SessionCommand>(command.first,
		                        {},
		                        [type](SessionCommand const& p_session) {
			                        Bytes bytes(ENTITY_PACKET_BYTES);
			                        encode_session(type, p_session, bytes.data());
			                        return bytes;
		                        })
		    .field("zone", &SessionCommand::zone)
		    .field("player", &SessionCommand::player)
		    .field("token", &SessionCommand::token);
	}
	static_assert(has_members<Redirect, 6>());
	Message<Redirect>("redirect", {}, packet(encode_redirect))
	    .field("zone", &Redirect::zone)
	    .field("owner", &Redirect::owner)
	    .field("address", &Redirect::address)
	    .field("port", &Redirect::port)
	    .field("discovery_port", &Redirect::discovery_port)
	    .field("certificate_hash", &Redirect::certificate_hash);
	static_assert(has_members<PartyAnnouncement, 7>());
	Message<PartyAnnouncement>("party", {}, packet(encode_party))
	    .field("zone", &PartyAnnouncement::zone)
	    .field("seed", &PartyAnnouncement::seed)
	    .field("period", &PartyAnnouncement::period)
	    .field("x", &PartyAnnouncement::x)
	    .field("z", &PartyAnnouncement::z)
	    .field("radius_millimeters", &PartyAnnouncement::radius_millimetres)
	    .field("ticks_to_next_move", &PartyAnnouncement::ticks_to_next_move);
	static_assert(has_members<LikeCommand, 4>());
	Message<LikeCommand>("like", {}, packet(encode_like))
	    .field("zone", &LikeCommand::zone)
	    .field("gid", &LikeCommand::gid)
	    .field("commit_counter", &LikeCommand::commit_counter)
	    .field("player", &LikeCommand::giver);
	static_assert(has_members<EnterCommand, 4>());
	Message<EnterCommand>("layer", {}, packet(encode_enter))
	    .field("zone", &EnterCommand::zone)
	    .field("player", &EnterCommand::player)
	    .field("overlay", &EnterCommand::overlay)
	    .field("identity", &EnterCommand::identity);
}
#endif

void requests() {
	static_assert(has_members<WireRequest, 4>());
	Message<WireRequest>("request",
	                     {},
	                     [](WireRequest const& p_request) {
		                     Bytes bytes(WIRE_REQUEST_BYTES);
		                     encodeRequest(p_request, bytes.data());
		                     return bytes;
	                     })
	    .field("operation", &WireRequest::action)
	    .field("zone", &WireRequest::zone)
	    .field("gid", &WireRequest::gid)
	    .field("player", &WireRequest::player);
	struct Answer {
		uint8_t answer = 0;
		uint32_t gid = 0;
	};
	Message<Answer>("answer",
	                {},
	                [](Answer const& p_answer) {
		                Bytes bytes(WIRE_REPLY_BYTES);
		                encodeReply(p_answer.answer, p_answer.gid, bytes.data());
		                return bytes;
	                })
	    .field("answer", &Answer::answer)
	    .field("gid", &Answer::gid);
}

void numbers() {
	for (unsigned number = 0; number < 256; number++) {
		EntityPacket sent, came;
		sent.classOwner = number << 24;
		uint8_t bytes[ENTITY_PACKET_BYTES];
		encodeEntityPacket(sent, bytes);
		if (decodeEntityPacket(bytes, came)) {
			std::printf("class %u\n", number);
		}
		uint8_t request[WIRE_REQUEST_BYTES] = { (uint8_t)number };
		WireRequest decoded_request;
		if (decodeRequest(request, decoded_request)) {
			std::printf("operation %u\n", number);
		}
		uint8_t reply[WIRE_REPLY_BYTES] = { (uint8_t)number };
		uint8_t outcome;
		uint32_t gid;
		if (decodeReply(reply, outcome, gid)) {
			std::printf("answer %u\n", number);
		}
		player::TrackedPart part, decoded_part;
		part.player = 1;
		part.part = number;
		player::encode_tracked_part(part, bytes);
		if (player::decode_tracked_part(bytes, sizeof bytes, decoded_part)) {
			std::printf("part %u\n", number);
		}
	}
	for (unsigned bit = 0; bit < 16; bit++) {
		uint8_t bytes[ENTITY_PACKET_BYTES];
		player::Avatar avatar, decoded_avatar;
		avatar.player = 1;
		avatar.parts = (uint16_t)(1u << bit);
		player::encode_avatar(avatar, bytes);
		if (player::decode_avatar(bytes, sizeof bytes, decoded_avatar)) {
			std::printf("bit avatar %u\n", bit);
		}
		player::Move move, decoded_move;
		move.player = 1;
		move.parts = (uint16_t)(1u << bit);
		player::encode_move(move, bytes);
		if (player::decode_move(bytes, sizeof bytes, decoded_move)) {
			std::printf("bit move %u\n", bit);
		}
	}
}

} // namespace

int main() {
	packets();
#if HAS_SESSION_WIRE
	session_commands();
#endif
	requests();
	numbers();
	return 0;
}

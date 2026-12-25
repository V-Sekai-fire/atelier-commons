/*
 * island_players.h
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

// The people of an island: whose connection moves whom, what each tick makes of their newest MOVE, and who is sent
// them. The packets and the arithmetic of a step are netphys/player_packets.h's; the rules are written in
// layers/vsekaiCommons/design: moving.md (The step), commands.md (MOVE) and entity_packet.md (The avatar and its parts).
//
// A player has one connection: the one welcomed last. A person comes into the world with the first MOVE of their
// connection and leaves it when the connection closes or the session ends. One that only goes silent stands still and
// stays. Someone who comes back stands where they were.
#ifndef FDBSERVER_ISLANDAUTHORITY_ISLAND_PLAYERS_H
#define FDBSERVER_ISLANDAUTHORITY_ISLAND_PLAYERS_H

#include "fdbserver/islandauthority/island_relay.h"
#include "fdbserver/netphys/NetphysFeed.h"
#include "fdbserver/netphys/NetphysVisCheck.h"
#include "fdbserver/netphys/RelEngine.h"
#include "fdbserver/netphys/player_packets.h"

#include <array>
#include <cstdint>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace island_authority {

struct IslandPlayers {
	struct Person {
		netphys::player::Place root = {};
		netphys::player::Move newest; // tick 0: none has come from the present connection
		uint64_t taken_at = 0; // the island tick at which it was taken
		// By part: the newest that came of it, as the client sent it. Tick 0: none.
		std::array<netphys::player::TrackedPart, netphys::player::PART_LAST + 1> parts;
	};

	std::map<uint32_t, Person> people; // in the world, by player
	std::map<uint32_t, uint64_t> connection_of; // by player
	std::map<uint32_t, netphys::player::Place> places; // where each player who has left, or is yet to move, stands
	std::set<uint32_t> moved; // whose root has changed since the last span was made
	// Where new players enter. With none, they enter at the origin.
	std::vector<netphys::player::Place> start_points;

	// The connection is welcomed as this player. Returns the connection the player had until now, when it is another.
	std::optional<uint64_t> welcomed(uint64_t p_connection, uint32_t p_player) {
		std::map<uint32_t, uint64_t>::iterator known = connection_of.find(p_player);
		if (known != connection_of.end() && known->second == p_connection) {
			return std::nullopt;
		}
		closed(p_connection); // it was another player's
		std::optional<uint64_t> before;
		if (known != connection_of.end()) {
			before = known->second;
		}
		connection_of[p_player] = p_connection;
		std::map<uint32_t, Person>::iterator person = people.find(p_player);
		if (person != people.end()) {
			// They stay where they are and stand still; the new connection counts its ticks from the start.
			netphys::player::Place root = person->second.root;
			person->second = Person{};
			person->second.root = root;
		}
		return before;
	}

	void closed(uint64_t p_connection) {
		for (std::map<uint32_t, uint64_t>::iterator entry = connection_of.begin(); entry != connection_of.end();) {
			if (entry->second != p_connection) {
				++entry;
				continue;
			}
			std::map<uint32_t, Person>::iterator person = people.find(entry->first);
			if (person != people.end()) {
				places[entry->first] = person->second.root;
				people.erase(person);
			}
			entry = connection_of.erase(entry);
		}
	}

	// The caller has checked that the MOVE is of the player its connection was welcomed as.
	void take_move(netphys::player::Move const& p_move, uint64_t p_tick) {
		std::map<uint32_t, Person>::iterator person = people.find(p_move.player);
		if (person == people.end()) {
			person = people.emplace(p_move.player, Person{}).first;
			std::map<uint32_t, netphys::player::Place>::iterator place = places.find(p_move.player);
			if (place != places.end()) {
				person->second.root = place->second;
				places.erase(place);
			} else {
				if (!start_points.empty()) {
					person->second.root = start_points[p_move.player % start_points.size()];
				}
				moved.insert(p_move.player);
			}
		}
		if (p_move.tick <= person->second.newest.tick) {
			return;
		}
		person->second.newest = p_move;
		person->second.taken_at = p_tick;
		for (uint32_t part = netphys::player::PART_FIRST; part <= netphys::player::PART_LAST; part++) {
			netphys::player::TrackedPart& held = person->second.parts[part];
			if ((p_move.parts & (1u << part)) == 0 && held.tick <= p_move.tick) {
				held = netphys::player::TrackedPart{}; // when it is tracked again it is not at its old place
				held.tick = p_move.tick;
			}
		}
	}

	void take_part(netphys::player::TrackedPart const& p_part) {
		std::map<uint32_t, Person>::iterator person = people.find(p_part.player);
		if (person != people.end() && p_part.tick > person->second.parts[p_part.part].tick) {
			person->second.parts[p_part.part] = p_part;
		}
	}

	// Everybody one island tick on, by player: each root stepped to p_tick, and the parts about it.
	std::vector<PersonSeen> step(uint32_t p_zone, uint64_t p_tick, const PlantedDefects* p_defects) {
		std::vector<PersonSeen> seen;
		for (std::pair<const uint32_t, Person>& entry : people) {
			Person& person = entry.second;
			netphys::player::Move const& move = person.newest;
			bool held = p_tick <= person.taken_at + netphys::player::MOVE_HELD_TICKS;
			if (!held && p_defects != nullptr && p_defects->stale_move_taken) {
				if (move.direction_x != 0 || move.direction_z != 0) {
					p_defects->took_effect("stale_move_taken");
				}
				held = true;
			}
			PersonSeen now_seen;
			now_seen.avatar.velocity =
			    netphys::player::velocity_of(held ? move.direction_x : 0, held ? move.direction_z : 0);
			netphys::player::Place root = netphys::player::step_root(person.root, now_seen.avatar.velocity);
			if (root != person.root) {
				moved.insert(entry.first);
			}
			person.root = root;
			now_seen.avatar.zone = p_zone;
			now_seen.avatar.player = entry.first;
			now_seen.avatar.root = root;
			now_seen.avatar.hlc = stamp_of(p_tick, 0);
			now_seen.avatar.tick = p_tick;
			now_seen.avatar.parts = move.parts;
			now_seen.avatar.input_tick = move.tick;
			for (uint32_t part = netphys::player::PART_FIRST; part <= netphys::player::PART_LAST; part++) {
				// A part has its number only once a packet of it has come.
				if ((move.parts & (1u << part)) == 0 || person.parts[part].part != part) {
					continue;
				}
				netphys::player::TrackedPart relayed =
				    netphys::player::relayed_part(person.parts[part], root, now_seen.avatar.velocity);
				relayed.zone = p_zone;
				relayed.hlc = now_seen.avatar.hlc;
				relayed.tick = p_tick;
				now_seen.parts.push_back(relayed);
			}
			seen.push_back(std::move(now_seen));
		}
		return seen;
	}

	// The roots that changed since this was last asked, by player.
	std::vector<std::pair<uint32_t, netphys::player::Place>> take_moved() {
		std::vector<std::pair<uint32_t, netphys::player::Place>> roots;
		for (uint32_t player : moved) {
			std::map<uint32_t, Person>::const_iterator person = people.find(player);
			std::map<uint32_t, netphys::player::Place>::const_iterator place = places.find(player);
			if (person != people.end()) {
				roots.push_back({ player, person->second.root });
			} else if (place != places.end()) {
				roots.push_back({ player, place->second });
			}
		}
		moved.clear();
		return roots;
	}
};

inline netphys::vischeck::Point point_of_root(netphys::player::Place const& p_root) {
	return netphys::vischeck::Point{ p_root[0], p_root[1], p_root[2] };
}

// Where a player who is a person stands: their root.
inline std::optional<netphys::vischeck::Point> person_stands(uint32_t p_player, std::vector<PersonSeen> const& p_people) {
	for (PersonSeen const& person : p_people) {
		if (person.avatar.player == p_player) {
			return point_of_root(person.avatar.root);
		}
	}
	return std::nullopt;
}

// The people in the viewer's halo 0, by player, itself among them. A viewer that stands nowhere has no halo and is
// handed nobody. `r_seen` is whom it was handed the tick before, and becomes whom it is handed now.
inline std::vector<PersonSeen> people_seen(std::optional<netphys::vischeck::Point> const& p_viewer,
                                           std::vector<PersonSeen> const& p_people,
                                           std::set<uint32_t>& r_seen,
                                           PlantedDefects const& p_defects) {
	std::vector<PersonSeen> handed;
	std::set<uint32_t> now_seen;
	for (PersonSeen const& person : p_people) {
		uint32_t player = person.avatar.player;
		netphys::vischeck::Peer peer{ player, point_of_root(person.avatar.root), 0, r_seen.contains(player) };
		bool sees = p_viewer.has_value() && netphys::vischeck::sees(*p_viewer, peer, 0);
		if (!sees && p_defects.avatar_beyond_halo) {
			p_defects.took_effect("avatar_beyond_halo");
			handed.push_back(person); // planted: distance is not asked
		} else if (sees) {
			handed.push_back(person);
			now_seen.insert(player);
		}
	}
	r_seen = now_seen;
	return handed;
}

// The packets of the people a viewer is handed in a tick, into its outbox: each one's avatar, and their parts but for
// the viewer's own.
inline void hand_people(netphys::SessionOutbox& r_outbox,
                        uint32_t p_viewer_player,
                        std::vector<PersonSeen> const& p_handed,
                        PlantedDefects const& p_defects) {
	uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
	for (PersonSeen const& person : p_handed) {
		netphys::player::Avatar const& avatar = person.avatar;
		netphys::player::encode_avatar(avatar, bytes);
		r_outbox.putState(netphys::SessionOutbox::Entity{ netphys::player::CLASS_AVATAR, avatar.zone, avatar.player },
		                  bytes,
		                  sizeof bytes);
		if (avatar.player == p_viewer_player) {
			continue;
		}
		for (netphys::player::TrackedPart const& part : person.parts) {
			netphys::player::encode_tracked_part(part, bytes);
			uint32_t sub_index = part.part;
			if (p_defects.part_without_sub_index) {
				p_defects.took_effect("part_without_sub_index");
				sub_index = 0;
			}
			r_outbox.putState(
			    netphys::SessionOutbox::Entity{ netphys::player::CLASS_TRACKED_PART, part.zone, part.player, sub_index },
			    bytes,
			    sizeof bytes);
		}
	}
}

// Where a person stood at the last tick of the committed span: the tuple ("person", zone, player) -> the root,
// 3 x i64 big-endian. It is written only with a span, in its transaction.
inline std::string people_prefix(uint32_t p_zone) {
	return netphys::releng::encodeTuple({ "person", std::to_string(p_zone) });
}
inline std::string person_key(uint32_t p_zone, uint32_t p_player) {
	std::string digits = std::to_string(p_player);
	return netphys::releng::encodeTuple(
	    { "person", std::to_string(p_zone), std::string(10 - digits.size(), '0') + digits });
}
inline std::string person_value(netphys::player::Place const& p_root) {
	std::string value;
	for (int64_t axis : p_root) {
		value += netphys::keys::valueU64((uint64_t)axis);
	}
	return value;
}
inline std::optional<netphys::player::Place> parse_person(std::string_view p_value) {
	if (p_value.size() != 24) {
		return std::nullopt;
	}
	netphys::player::Place root;
	for (size_t axis = 0; axis < 3; axis++) {
		root[axis] = (int64_t)netphys::keys::parseU64(p_value.substr(8 * axis, 8));
	}
	return root;
}

} // namespace island_authority

#endif

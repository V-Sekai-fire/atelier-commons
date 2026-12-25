/*
 * people_on_tick.h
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

// The people of an island, a step at a time (moving.md, The step). Each has a timeline (people_timeline.h), and the
// parts that their client tracks, which are where the client saw them by its own root. No Flow and no clock: the host
// says which tick it is. The packets and the arithmetic of a step are player_packets.h's.
//
// A player has one session: the one that was made theirs last. A person comes into the world with the first MOVE of
// their session and leaves it when the session ends. One who goes silent stands still. Someone who comes back stands
// where they were.
#ifndef FDBSERVER_NETPHYS_PEOPLE_ON_TICK_H
#define FDBSERVER_NETPHYS_PEOPLE_ON_TICK_H

#include "fdbserver/netphys/NetphysFeed.h"
#include "fdbserver/netphys/NetphysVisCheck.h"
#include "fdbserver/netphys/people_mailbox.h"
#include "fdbserver/netphys/people_timeline.h"
#include "fdbserver/netphys/player_packets.h"

#include <algorithm>
#include <array>
#include <cstddef>
#include <cstdint>
#include <functional>
#include <map>
#include <optional>
#include <set>
#include <utility>
#include <vector>

namespace netphys::people {

// Planted in a test only. `took_effect` is told each time one changed an outcome.
struct Defects {
	bool stale_move_taken = false; // a MOVE moves its player however long ago it was taken
	bool part_without_sub_index = false; // a person's parts replace each other in the outbox
	bool avatar_beyond_halo = false; // a viewer is handed everybody, however far
	bool written_player_accepted = false; // a packet acts for the player it writes, not for its session's
	bool client_root_ignored = false; // a part stands where its client saw it, however wrong its root was there
	bool no_band = false; // whom a viewer saw the step before is not remembered
	bool cut_at_52 = false; // who is past ring 0 is not sent
	bool ring_left_out = false; // who is in ring 1 is not sent
	bool parts_beyond_halo = false; // an avatar past ring 0 names the parts that the viewer is not sent
	bool one_never_sent = false; // the last of the people is sent to nobody else
	bool last_starved = false; // and here the last third of them
	bool gone_never_said = false; // that somebody has left is not told
	bool away_keeps_told = false; // what a viewer was told is kept while they stand nowhere
	bool replaced_not_told = false; // a session that has lost its player to a later one is not told
	bool everything = false; // everybody is sent in every step, known or not
	bool change_swallowed = false; // a change is taken to be sent, and is not
	bool crossings_forgotten = false; // who comes back is taken for one who never crossed
	bool losses_unheard = false; // what the connection says it lost is not sent again
	mailbox::Defects mail;
	std::function<void(const char*)> took_effect = [](const char*) {};
};

// A person as a step shows them: their avatar, and those of their parts that are tracked and have come.
struct PersonSeen {
	player::Avatar avatar;
	std::vector<player::TrackedPart> parts;
	bool operator==(PersonSeen const&) const = default;
};

constexpr int32_t PART_TURNS_LEAST = 40; // codes a tick; what turns less only trembles

// By how much a part turned in a tick between two of its packets, in eighths of a code. A turn of more than an eighth
// of the circle in a tick is the other name of a swing, or a tracker that has lost its hand.
inline player::Codes turning_between(player::ClientPart const& p_before, player::ClientPart const& p_after) {
	player::Codes turning = {};
	int64_t ticks = (int64_t)(p_after.tick - p_before.tick);
	for (size_t axis = 0; axis < 3 && ticks > 0 && ticks <= (int64_t)player::MOVE_HELD_TICKS; axis++) {
		int64_t turned = p_after.rotation[axis] - p_before.rotation[axis];
		turned = axis == 2 ? (int16_t)(uint16_t)turned : turned;
		int64_t rate = player::detail::divide_rounded(turned * mailbox::TURNING_PARTS, ticks);
		bool counts = std::abs(rate) >= PART_TURNS_LEAST * mailbox::TURNING_PARTS && std::abs(rate) <= 32767;
		turning[axis] = counts ? (int16_t)rate : (int16_t)0;
	}
	return turning;
}

struct Person {
	struct Part {
		std::vector<player::ClientPart> waiting; // for their ticks, by them
		std::optional<player::ClientPart> stands; // the newest that has had its tick
		player::Codes turning = {};
		player::Place place = {}; // of `stands` in the world, now
		player::Codes rotation = {};
		uint64_t untracked_at = 0; // the newest tick for which it was said not to be tracked
	};

	Timeline line;
	uint16_t parts = 0;
	uint64_t parts_at = 0; // the tick of the MOVE that named them
	std::array<Part, player::PART_LAST + 1> held;
	Direction last; // for a defect
	// Where they came from last. A MOVE for there that is no later than this is one that was overtaken.
	uint32_t zone_before = 0;
	uint64_t tick_before = 0;

	void forget_parts() {
		parts = 0;
		parts_at = 0;
		held = {};
	}
};

struct People {
	std::map<uint32_t, Person> people; // in the world, by player
	std::map<uint32_t, uint64_t> session_of; // by player
	std::map<uint32_t, player::Place> places; // where each player who has left, or is yet to move, stands
	std::set<uint32_t> moved; // whose root has changed since take_moved
	// How often each player has crossed into another island. It outlives the person: what a viewer is told of them after
	// they are back must be the later word.
	std::map<uint32_t, uint32_t> crossings;
	// Where new players enter. With none, they enter at the origin.
	std::vector<player::Place> start_points;

	// The session is this player's from now. Returns the session the player had until now, when it is another.
	std::optional<uint64_t> session_is(uint64_t p_session, uint32_t p_player) {
		std::map<uint32_t, uint64_t>::iterator known = session_of.find(p_player);
		if (known != session_of.end() && known->second == p_session) {
			return std::nullopt;
		}
		closed(p_session); // it was another player's
		std::optional<uint64_t> before;
		if (known != session_of.end()) {
			before = known->second;
		}
		session_of[p_player] = p_session;
		std::map<uint32_t, Person>::iterator person = people.find(p_player);
		if (person != people.end()) {
			person->second.line.begin_session(); // they stay where they are and stand still
			person->second.forget_parts();
		}
		return before;
	}

	void closed(uint64_t p_session) {
		for (std::map<uint32_t, uint64_t>::iterator entry = session_of.begin(); entry != session_of.end();) {
			if (entry->second != p_session) {
				++entry;
				continue;
			}
			std::map<uint32_t, Person>::iterator person = people.find(entry->first);
			if (person != people.end()) {
				places[entry->first] = person->second.line.root();
				people.erase(person);
			}
			entry = session_of.erase(entry);
		}
	}

	// The caller has checked that the MOVE is of its session's player. p_tick: of the last step.
	void take_move(player::Move const& p_move, uint64_t p_tick) {
		std::map<uint32_t, Person>::iterator found = people.find(p_move.player);
		if (found == people.end()) {
			player::Place root = {};
			std::map<uint32_t, player::Place>::iterator place = places.find(p_move.player);
			if (place != places.end()) {
				root = place->second;
				places.erase(place);
			} else {
				if (!start_points.empty()) {
					root = start_points[p_move.player % start_points.size()];
				}
				moved.insert(p_move.player);
			}
			found = people.emplace(p_move.player, Person{ Timeline(root, p_tick, crossings[p_move.player]) }).first;
		}
		Person& person = found->second;
		// Those of before a crossing are ticks of another island.
		size_t earlier = p_move.crossed != 0 ? std::min<size_t>(p_move.crossed - 1, p_move.earlier_count)
		                                     : p_move.earlier_count;
		person.line.tell(p_move.tick,
		                 Direction{ p_move.direction_x, p_move.direction_z },
		                 std::span<const Direction>(p_move.earlier.data(), earlier));
		person.last = Direction{ p_move.direction_x, p_move.direction_z };
		if (p_move.tick <= person.parts_at || p_move.tick > p_tick + TICKS_AHEAD) {
			return;
		}
		person.parts = p_move.parts;
		person.parts_at = p_move.tick;
		for (uint32_t part = player::PART_FIRST; part <= player::PART_LAST; part++) {
			Person::Part& held = person.held[part];
			if ((p_move.parts & (1u << part)) == 0) {
				held.stands.reset(); // when it is tracked again it is not at its old place
				held.untracked_at = p_move.tick;
				std::erase_if(held.waiting,
				              [&](player::ClientPart const& p_part) { return p_part.tick <= p_move.tick; });
			}
		}
	}

	void take_part(player::ClientPart const& p_part) {
		std::map<uint32_t, Person>::iterator found = people.find(p_part.player);
		if (found == people.end()) {
			return;
		}
		Person::Part& held = found->second.held[p_part.part];
		uint64_t now = found->second.line.tick();
		if (p_part.tick <= held.untracked_at || p_part.tick + TICKS_BACK <= now || p_part.tick > now + TICKS_AHEAD ||
		    (held.stands.has_value() && p_part.tick <= held.stands->tick)) {
			return;
		}
		std::vector<player::ClientPart>::iterator place = std::lower_bound(
		    held.waiting.begin(),
		    held.waiting.end(),
		    p_part.tick,
		    [](player::ClientPart const& p_waiting, uint64_t p_tick) { return p_waiting.tick < p_tick; });
		if (place == held.waiting.end() || place->tick != p_part.tick) {
			held.waiting.insert(place, p_part);
		}
	}

	// Everybody at p_tick, by player: each root moved, and the parts about it. A tick is 1/32 s.
	std::vector<PersonSeen> step(uint32_t p_zone, uint64_t p_tick, uint64_t p_hlc, Defects const& p_defects) {
		std::vector<PersonSeen> seen;
		seen.reserve(people.size());
		for (std::pair<const uint32_t, Person>& entry : people) {
			Person& person = entry.second;
			player::Place before = person.line.root();
			while (person.line.tick() < p_tick) {
				if (p_defects.stale_move_taken &&
				    person.line.tick() >= person.line.newest_told() + player::MOVE_HELD_TICKS &&
				    person.last != Direction{}) {
					p_defects.took_effect("stale_move_taken");
					person.line.tell(person.line.tick() + 1, person.last);
				}
				person.line.step();
			}
			if (person.line.root() != before) {
				moved.insert(entry.first);
			}
			PersonSeen now_seen;
			now_seen.avatar.zone = p_zone;
			now_seen.avatar.player = entry.first;
			now_seen.avatar.root = person.line.root();
			now_seen.avatar.velocity = person.line.velocity();
			now_seen.avatar.hlc = p_hlc;
			now_seen.avatar.tick = p_tick;
			now_seen.avatar.parts = person.parts;
			now_seen.avatar.input_tick = person.line.newest_told();
			now_seen.avatar.crossings = person.line.order().crossings;
			for (uint32_t part = player::PART_FIRST; part <= player::PART_LAST; part++) {
				if ((person.parts & (1u << part)) == 0 ||
				    !step_part(person, person.held[part], p_tick, before, p_defects)) {
					continue;
				}
				Person::Part& held = person.held[part];
				bool goes_on = p_tick <= held.stands->tick + player::MOVE_HELD_TICKS;
				player::Codes velocity = goes_on ? held.stands->velocity : now_seen.avatar.velocity;
				player::keep_in_reach(now_seen.avatar.root, now_seen.avatar.velocity, held.place, velocity);
				now_seen.parts.push_back({ p_zone,
				                           entry.first,
				                           part,
				                           held.place,
				                           velocity,
				                           held.rotation,
				                           p_hlc,
				                           p_tick,
				                           goes_on ? held.turning : player::Codes{} });
			}
			seen.push_back(std::move(now_seen));
		}
		return seen;
	}

	// The roots that changed since this was last asked, by player.
	std::vector<std::pair<uint32_t, player::Place>> take_moved() {
		std::vector<std::pair<uint32_t, player::Place>> roots;
		for (uint32_t player : moved) {
			std::map<uint32_t, Person>::const_iterator person = people.find(player);
			std::map<uint32_t, player::Place>::const_iterator place = places.find(player);
			if (person != people.end()) {
				roots.push_back({ player, person->second.line.root() });
			} else if (place != places.end()) {
				roots.push_back({ player, place->second });
			}
		}
		moved.clear();
		return roots;
	}

private:
	// The part where its newest packet puts it at p_tick: about the root of that packet's tick as it is known now, for
	// a word that came late has moved it. False when there is none.
	static bool step_part(Person& r_person,
	                      Person::Part& r_part,
	                      uint64_t p_tick,
	                      player::Place const& p_root_before,
	                      Defects const& p_defects) {
		size_t taken = 0;
		while (taken < r_part.waiting.size() && r_part.waiting[taken].tick <= p_tick) {
			player::ClientPart const& next = r_part.waiting[taken++];
			r_part.turning = r_part.stands.has_value() ? turning_between(*r_part.stands, next) : player::Codes{};
			r_part.stands = next;
		}
		r_part.waiting.erase(r_part.waiting.begin(), r_part.waiting.begin() + taken);
		if (!r_part.stands.has_value()) {
			return false;
		}
		std::optional<player::Place> root = r_person.line.root_at(r_part.stands->tick);
		if (!root.has_value() || p_tick > r_part.stands->tick + player::MOVE_HELD_TICKS) {
			// Nothing has come of it for long: it goes as the body does.
			for (size_t axis = 0; axis < 3; axis++) {
				r_part.place[axis] = player::detail::add_saturated(r_part.place[axis],
				                                                   r_person.line.root()[axis] - p_root_before[axis]);
			}
			return true;
		}
		mailbox::Motion motion;
		motion.tick = r_part.stands->tick;
		motion.position = player::place_by_root(*r_part.stands, *root);
		if (p_defects.client_root_ignored) {
			p_defects.took_effect("client_root_ignored");
			motion.position = r_part.stands->position;
		}
		motion.velocity = r_part.stands->velocity;
		motion.rotation = r_part.stands->rotation;
		motion.turning = r_part.turning;
		motion = motion.at(p_tick);
		r_part.place = motion.position;
		r_part.rotation = motion.rotation;
		return true;
	}
};

inline vischeck::Point point_of_root(player::Place const& p_root) {
	return vischeck::Point{ p_root[0], p_root[1], p_root[2] };
}

// Where a player who is a person stands: their root.
inline std::optional<vischeck::Point> person_stands(uint32_t p_player, std::vector<PersonSeen> const& p_people) {
	for (PersonSeen const& person : p_people) {
		if (person.avatar.player == p_player) {
			return point_of_root(person.avatar.root);
		}
	}
	return std::nullopt;
}

// The people in the viewer's halo 0, by player, itself among them. A viewer that stands nowhere has no halo and is
// handed nobody. `r_seen` is whom it was handed the step before, and becomes whom it is handed now.
inline std::vector<PersonSeen> people_seen(std::vector<vischeck::Point> const& p_stands,
                                           std::vector<PersonSeen> const& p_people,
                                           std::set<uint32_t>& r_seen,
                                           Defects const& p_defects) {
	std::vector<PersonSeen> handed;
	std::set<uint32_t> now_seen;
	for (PersonSeen const& person : p_people) {
		uint32_t player = person.avatar.player;
		bool before = r_seen.contains(player);
		if (before && p_defects.no_band) {
			p_defects.took_effect("no_band");
			before = false;
		}
		vischeck::Peer peer{ player, point_of_root(person.avatar.root), 0, before };
		bool sees = false;
		for (vischeck::Point const& place : p_stands) {
			sees = sees || vischeck::sees(place, peer, 0);
		}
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
inline void hand_people(SessionOutbox& r_outbox,
                        uint32_t p_viewer_player,
                        std::vector<PersonSeen> const& p_handed,
                        Defects const& p_defects) {
	uint8_t bytes[ENTITY_PACKET_BYTES];
	for (PersonSeen const& person : p_handed) {
		player::Avatar const& avatar = person.avatar;
		player::encode_avatar(avatar, bytes);
		r_outbox.putState(
		    SessionOutbox::Entity{ player::CLASS_AVATAR, avatar.zone, avatar.player }, bytes, sizeof bytes);
		if (avatar.player == p_viewer_player) {
			continue;
		}
		for (player::TrackedPart const& part : person.parts) {
			player::encode_tracked_part(part, bytes);
			uint32_t sub_index = part.part;
			if (p_defects.part_without_sub_index) {
				p_defects.took_effect("part_without_sub_index");
				sub_index = 0;
			}
			r_outbox.putState(SessionOutbox::Entity{ player::CLASS_TRACKED_PART, part.zone, part.player, sub_index },
			                  bytes,
			                  sizeof bytes);
		}
	}
}

} // namespace netphys::people

#endif // FDBSERVER_NETPHYS_PEOPLE_ON_TICK_H

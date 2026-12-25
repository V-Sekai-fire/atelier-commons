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

// The people of an island: whose session moves whom, what each step makes of their newest MOVE, who sees whom, and the
// packets each viewer is owed. No Flow and no clock: the host says which step it is and what tick to write. The packets
// and the arithmetic of a step are player_packets.h's; the rules are written in layers/vsekaiCommons/design: moving.md
// (The step), commands.md (MOVE), presence.md and entity_packet.md (The avatar and its parts).
//
// A player has one session: the one that was made theirs last. A person comes into the world with the first MOVE of
// their session and leaves it when the session ends, or when no MOVE has come for GONE_AFTER_STEPS: their client may
// have vanished without a word. Before that, one who goes silent stands still. Someone who comes back stands where they
// were.
#ifndef FDBSERVER_NETPHYS_PEOPLE_ON_TICK_H
#define FDBSERVER_NETPHYS_PEOPLE_ON_TICK_H

#include "fdbserver/netphys/NetphysFeed.h"
#include "fdbserver/netphys/NetphysVisCheck.h"
#include "fdbserver/netphys/people_intents.h"
#include "fdbserver/netphys/player_packets.h"
#include "fdbserver/netphys/sight_rings.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <functional>
#include <limits>
#include <map>
#include <optional>
#include <set>
#include <utility>
#include <vector>

namespace netphys::people {

// Ten seconds. A client that loads something for some seconds only stands still.
constexpr uint64_t GONE_AFTER_STEPS = 320;

// Planted in a test only. `took_effect` is told each time one changed an outcome.
struct Defects {
	bool stale_move_taken = false; // a MOVE moves its player however long ago it was taken
	bool part_without_sub_index = false; // a person's parts replace each other in the outbox
	bool avatar_beyond_halo = false; // a viewer is handed everybody, however far
	bool written_player_accepted = false; // a packet acts for the player it writes, not for its session's
	bool client_root_ignored = false; // a part stands where its client saw it, however wrong its root was there
	bool no_band = false; // whom a viewer saw the step before is not remembered
	bool seen_by_island = false; // it is remembered only while they stay in their island
	bool owed_at_once = false; // a late host pays every step it owes in one turn
	bool cut_at_52 = false; // who is past ring 0 is not sent
	bool ring_left_out = false; // who is in ring 1 is not sent
	bool parts_beyond_halo = false; // an avatar past ring 0 names the parts that the viewer is not sent
	bool one_never_sent = false; // the last of the people is sent to nobody else
	bool last_starved = false; // and here the last third of them
	bool gone_never_said = false; // that somebody has left is not told
	intents::Defects intents;
	uint32_t loses = 0; // of a hundred packets about somebody else, on their way
	bool away_keeps_told = false; // what a viewer was told is kept while they stand nowhere
	bool untracked_keeps_told = false; // and what was told of a part while it is not tracked
	bool replaced_not_told = false; // a session that has lost its player to a later one is not told
	std::function<void(const char*)> took_effect = [](const char*) {};
};

// A person as a step shows them: their avatar, and those of their parts that are tracked and have come.
struct PersonSeen {
	player::Avatar avatar;
	std::vector<player::TrackedPart> parts;
	bool operator==(PersonSeen const&) const = default;
};

struct People {
	struct Person {
		player::Place root = {};
		player::Move newest; // tick 0: none has come from the present session
		uint64_t taken_at = 0; // the step at which it was taken
		struct Part {
			uint64_t newest = 0; // the tick of the newest that came of it, or since when it is not tracked
			std::optional<player::ClientPart> waiting; // for the MOVE of its tick
			std::optional<player::ClientPart> stands; // in the world by our root, since it was taken up
		};
		std::array<Part, player::PART_LAST + 1> parts;
	};

	std::map<uint32_t, Person> people; // in the world, by player
	std::map<uint32_t, uint64_t> session_of; // by player
	std::map<uint32_t, player::Place> places; // where each player who has left, or is yet to move, stands
	std::set<uint32_t> moved; // whose root has changed since take_moved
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
			// They stay where they are and stand still; the new session counts its ticks from the start.
			player::Place root = person->second.root;
			person->second = Person{};
			person->second.root = root;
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
				places[entry->first] = person->second.root;
				people.erase(person);
			}
			entry = session_of.erase(entry);
		}
	}

	// The caller has checked that the MOVE is of its session's player.
	void take_move(player::Move const& p_move, uint64_t p_step) {
		std::map<uint32_t, Person>::iterator person = people.find(p_move.player);
		if (person == people.end()) {
			person = people.emplace(p_move.player, Person{}).first;
			std::map<uint32_t, player::Place>::iterator place = places.find(p_move.player);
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
		person->second.taken_at = p_step;
		for (uint32_t part = player::PART_FIRST; part <= player::PART_LAST; part++) {
			Person::Part& held = person->second.parts[part];
			if ((p_move.parts & (1u << part)) == 0) {
				held.stands.reset(); // when it is tracked again it is not at its old place
				if (held.newest <= p_move.tick) {
					held.waiting.reset();
					held.newest = p_move.tick;
				}
			}
		}
	}

	void take_part(player::ClientPart const& p_part) {
		std::map<uint32_t, Person>::iterator person = people.find(p_part.player);
		if (person == people.end()) {
			return;
		}
		Person::Part& held = person->second.parts[p_part.part];
		if (p_part.tick > held.newest) {
			held.newest = p_part.tick;
			held.waiting = p_part;
		}
	}

	// Everybody one step on, by player: each root moved, and the parts about it. A step is 1/32 s, and p_step counts
	// them; p_tick and p_hlc are what the packets say.
	std::vector<PersonSeen> step(uint32_t p_zone,
	                             uint64_t p_step,
	                             uint64_t p_tick,
	                             uint64_t p_hlc,
	                             Defects const& p_defects) {
		std::vector<PersonSeen> seen;
		for (std::map<uint32_t, Person>::iterator person = people.begin(); person != people.end();) {
			if (p_step <= person->second.taken_at + GONE_AFTER_STEPS) {
				++person;
				continue;
			}
			places[person->first] =
			    person->second.root; // the session is still theirs, and its next MOVE brings them back
			person = people.erase(person);
		}
		for (std::pair<const uint32_t, Person>& entry : people) {
			Person& person = entry.second;
			player::Move const& move = person.newest;
			bool held = p_step <= person.taken_at + player::MOVE_HELD_TICKS;
			if (!held && p_defects.stale_move_taken) {
				if (move.direction_x != 0 || move.direction_z != 0) {
					p_defects.took_effect("stale_move_taken");
				}
				held = true;
			}
			PersonSeen now_seen;
			now_seen.avatar.velocity = player::velocity_of(held ? move.direction_x : 0, held ? move.direction_z : 0);
			player::Place root = player::step_root(person.root, now_seen.avatar.velocity);
			if (root != person.root) {
				moved.insert(entry.first);
			}
			person.root = root;
			now_seen.avatar.zone = p_zone;
			now_seen.avatar.player = entry.first;
			now_seen.avatar.root = root;
			now_seen.avatar.hlc = p_hlc;
			now_seen.avatar.tick = p_tick;
			now_seen.avatar.parts = move.parts;
			now_seen.avatar.input_tick = move.tick;
			for (uint32_t part = player::PART_FIRST; part <= player::PART_LAST; part++) {
				Person::Part& own = person.parts[part];
				if (own.waiting.has_value() && own.waiting->tick <= move.tick) {
					own.stands = own.waiting;
					own.waiting.reset();
					if (p_defects.client_root_ignored) {
						p_defects.took_effect("client_root_ignored");
					} else {
						own.stands->position = player::place_by_root(*own.stands, root);
					}
				} else if (own.stands.has_value() && held) {
					own.stands->position = player::step_root(own.stands->position, own.stands->velocity);
				}
				if ((move.parts & (1u << part)) == 0 || !own.stands.has_value()) {
					continue;
				}
				// It stops in the step in which its person does, or it would go on without them.
				player::Codes velocity = held ? own.stands->velocity : player::Codes{};
				player::keep_in_reach(root, now_seen.avatar.velocity, own.stands->position, velocity);
				now_seen.parts.push_back({ p_zone,
				                           entry.first,
				                           part,
				                           own.stands->position,
				                           velocity,
				                           own.stands->rotation,
				                           p_hlc,
				                           p_tick });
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
				roots.push_back({ player, person->second.root });
			} else if (place != places.end()) {
				roots.push_back({ player, place->second });
			}
		}
		moved.clear();
		return roots;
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

// A person as a step shows them to every viewer there is, written once.
struct PersonPackets {
	using Packet = std::array<uint8_t, ENTITY_PACKET_BYTES>;
	struct Part {
		uint32_t part = 0;
		bool due = false; // a viewer who has the parts already is wrong without this one
		Packet packet;
	};
	intents::State state;
	vischeck::Point place = {};
	Packet near; // for a viewer who is sent the parts too
	Packet far; // a client keeps the last pose of a part that an avatar names, so this one names none
	std::vector<Part> parts;
};

// What a host that takes sessions without a HELLO keeps beside its islands (netphysd). A session is the player of its
// first MOVE, for as long as it lasts. When a later session becomes the same player, the earlier one is nobody's and
// stays so: a client that comes back has the person at once, and its old session can't take it again.
class SessionPeople {
public:
	static constexpr uint64_t STEP_US = 31250;
	// A late host owes at most the steps that a MOVE is worth, and loses the rest.
	static constexpr uint64_t STEPS_OWED_MOST = player::MOVE_HELD_TICKS;
	// It pays them back at twice the walking speed, which is a quarter of V_MAX, and never more than this many in a
	// turn: a viewer is shown only the last step of a turn, so they are one jump, of a quarter of a metre.
	static constexpr uint64_t STEPS_AT_ONCE_MOST = 2;
	// How many of the people within ring 0 a viewer is sent the parts of; whoever has them keeps them a little longer.
	static constexpr size_t PARTS_FOR_NEAREST = 32;
	static constexpr size_t PARTS_KEPT_FOR_NEAREST = 40;

	Defects defects;
	std::vector<player::Place> start_points;
	// Told when a session becomes a player's, with the session that had them until then.
	std::function<void(uint32_t p_player, uint64_t p_session, std::optional<uint64_t> p_before)> on_player =
	    [](uint32_t, uint64_t, std::optional<uint64_t>) {};
	// A session has sent a MOVE though a later one has its player: the host tells it so. p_times: how often by now. It
	// is told with each, because what tells it may be lost; and one that is asleep sends none, and is told when it
	// wakes.
	std::function<void(uint64_t p_session, player::Move const& p_move, uint32_t p_times)> on_replaced =
	    [](uint64_t, player::Move const&, uint32_t) {};
	uint64_t steps_made = 0;
	uint64_t steps_lost = 0; // not made up, because the host stood still
	uint64_t widest_gap_us = 0; // between two turns that showed an island's people

	// The session has ended: its person leaves now. The host may still hold the session, and calls keep_only later.
	void ended(uint64_t p_session) {
		for (std::pair<const uint32_t, IslandOfPeople>& island : islands) {
			island.second.people.closed(p_session);
		}
	}

	// Whether the datagram is of the kinds that belong to people. When it is, it has been taken or dropped, and it is
	// nothing else to the host. p_hosted: whether this host steps the zone.
	bool take(uint64_t p_session,
	          const uint8_t* p_bytes,
	          size_t p_count,
	          std::function<bool(uint32_t)> const& p_hosted) {
		if (p_count != (size_t)ENTITY_PACKET_BYTES) {
			return false;
		}
		uint32_t packet_class = p_bytes[51];
		if (packet_class == player::CLASS_AVATAR) {
			return true; // a position, which no client gives
		}
		player::Move move;
		if (player::decode_move(p_bytes, p_count, move)) {
			if (replaced(p_session)) {
				if (defects.replaced_not_told) {
					defects.took_effect("replaced_not_told");
				} else {
					on_replaced(p_session, move, ++told[p_session]);
				}
			} else if (p_hosted(move.zone) && speaks_for(p_session, move.player, true)) {
				enter(p_session, move.player, move.zone).take_move(move, islands[move.zone].steps);
			}
			return true;
		}
		if (packet_class != player::CLASS_TRACKED_PART) {
			return false;
		}
		player::ClientPart part;
		if (player::decode_client_part(p_bytes, p_count, part) && speaks_for(p_session, part.player, false)) {
			std::map<uint32_t, IslandOfPeople>::iterator island = islands.find(part.zone);
			if (island != islands.end()) {
				island->second.people.take_part(part);
			}
		}
		return true;
	}

	// The sessions that p_live does not hold have ended.
	template <class Sessions>
	void keep_only(Sessions& p_live) {
		std::set<uint64_t> live;
		for (std::pair<const uint64_t, SpaceSession> const& entry : p_live) {
			live.insert(entry.first);
		}
		for (std::map<uint64_t, uint32_t>::iterator entry = player_of.begin(); entry != player_of.end();) {
			if (live.contains(entry->first)) {
				++entry;
				continue;
			}
			for (std::pair<const uint32_t, IslandOfPeople>& island : islands) {
				island.second.people.closed(entry->first);
			}
			entry = player_of.erase(entry);
		}
		std::erase_if(seen, [&](std::pair<const uint64_t, std::vector<ToldOf>> const& p_seen) {
			return !live.contains(p_seen.first);
		});
		std::erase_if(told,
		              [&](std::pair<const uint64_t, uint32_t> const& p_told) { return !live.contains(p_told.first); });
	}

	// The host steps only the islands that p_hosted holds. Whoever was in another comes in again with their next MOVE.
	template <class Hosted>
	void keep_islands(Hosted const& p_hosted) {
		std::erase_if(islands, [&](std::pair<const uint32_t, IslandOfPeople> const& p_island) {
			return !p_hosted.contains(p_island.first);
		});
	}

	bool any(uint32_t p_zone) const {
		std::map<uint32_t, IslandOfPeople>::const_iterator island = islands.find(p_zone);
		return island != islands.end() && !island->second.people.people.empty();
	}

	// Whether a later session has this one's player. It acts for nobody from then on, and doesn't get them back.
	bool replaced(uint64_t p_session) const { return player_of_session(p_session) == 0u; }

	// The player a session acts for: 0 when a later session has them, nothing when it has sent no MOVE.
	std::optional<uint32_t> player_of_session(uint64_t p_session) const {
		std::map<uint64_t, uint32_t>::const_iterator known = player_of.find(p_session);
		return known == player_of.end() ? std::nullopt : std::optional<uint32_t>(known->second);
	}

	std::map<uint32_t, vischeck::Point> stand() const {
		std::map<uint32_t, vischeck::Point> places;
		for (std::pair<const uint32_t, IslandOfPeople> const& island : islands) {
			for (std::pair<const uint32_t, People::Person> const& person : island.second.people.people) {
				places[person.first] = point_of_root(person.second.root);
			}
		}
		return places;
	}

	// How long until step_due has a step for some island, at most p_most_us.
	uint64_t until_due(uint64_t p_now_us, uint64_t p_most_us) const {
		uint64_t until = p_most_us;
		for (std::pair<const uint32_t, IslandOfPeople> const& island : islands) {
			if (!island.second.nobody()) {
				uint64_t at =
				    std::max(island.second.stepped_us + STEP_US, island.second.shown_us + STEP_US / STEPS_AT_ONCE_MOST);
				until = std::min(until, at > p_now_us ? at - p_now_us : 0);
			}
		}
		return until;
	}

	// The people of the zone after the steps that are due at p_now_us, which are 32 a second whatever the host's own
	// rate is; nothing when none is due. The tick that they carry counts these steps, and not the host's: a host that
	// waits still has people who walk.
	std::optional<std::vector<PersonSeen>> step_due(uint32_t p_zone, uint64_t p_now_us) {
		std::map<uint32_t, IslandOfPeople>::iterator found = islands.find(p_zone);
		if (found == islands.end()) {
			return std::nullopt;
		}
		IslandOfPeople& island = found->second;
		if (island.nobody()) {
			island.stepped_us = 0; // the time with nobody there is no step of anybody
			island.shown_us = 0;
			return std::nullopt;
		}
		if (island.stepped_us == 0) {
			island.stepped_us = p_now_us - STEP_US;
		}
		uint64_t due = (p_now_us - island.stepped_us) / STEP_US;
		if (due > STEPS_OWED_MOST) {
			steps_lost += due - STEPS_OWED_MOST;
			island.stepped_us += (due - STEPS_OWED_MOST) * STEP_US;
			due = STEPS_OWED_MOST;
		}
		if (defects.owed_at_once) {
			if (due > STEPS_AT_ONCE_MOST) {
				defects.took_effect("owed_at_once");
			}
		} else {
			due = std::min({ due, STEPS_AT_ONCE_MOST, (p_now_us - island.shown_us) * STEPS_AT_ONCE_MOST / STEP_US });
		}
		if (due > 0 && island.shown_us != 0) {
			widest_gap_us = std::max(widest_gap_us, p_now_us - island.shown_us);
		}
		std::optional<std::vector<PersonSeen>> shown;
		for (; due > 0; due--) {
			island.stepped_us += STEP_US;
			island.steps++;
			steps_made++;
			shown = island.people.step(p_zone, island.steps, island.steps, hlc_of(island.steps), defects);
			island.shown_us = p_now_us;
		}
		return shown;
	}

	// What the viewers of the zone may be sent of a step: those who are there, and those who have left it a while ago.
	std::vector<PersonPackets> packets(uint32_t p_zone, std::vector<PersonSeen> const& p_shown, uint64_t p_now_us) {
		IslandOfPeople& island = islands[p_zone];
		std::map<uint32_t, player::Avatar> before = std::move(island.shown);
		island.shown.clear();
		std::vector<PersonPackets> written;
		written.reserve(p_shown.size());
		std::set<std::pair<uint32_t, uint32_t>> tracked;
		for (PersonSeen const& person : p_shown) {
			before.erase(person.avatar.player);
			island.shown[person.avatar.player] = person.avatar;
			written.push_back(packets_of(person.avatar));
			for (player::TrackedPart const& part : person.parts) {
				tracked.insert({ part.player, part.part });
				PersonPackets::Part packet;
				packet.part = part.part;
				packet.due =
				    island.parts_told[{ part.player, part.part }].look(part, p_now_us / STEP_US, defects.intents);
				player::encode_tracked_part(part, packet.packet.data());
				written.back().parts.push_back(packet);
			}
		}
		// A client takes away a part that is not there, and is sent it anew when it is back.
		std::erase_if(island.parts_told,
		              [&](std::pair<const std::pair<uint32_t, uint32_t>, intents::PartTold> const& part) {
			              bool there = tracked.contains(part.first);
			              if (!there && defects.untracked_keeps_told && island.shown.contains(part.first.first)) {
				              defects.took_effect("untracked_keeps_told");
				              return false;
			              }
			              return !there;
		              });
		for (std::pair<const uint32_t, player::Avatar> const& gone : before) {
			if (in_world(gone.first)) {
				continue; // in another island of this host, which speaks for them
			}
			if (defects.gone_never_said) {
				defects.took_effect("gone_never_said");
				continue;
			}
			player::Avatar avatar = gone.second;
			avatar.velocity = {};
			avatar.parts = player::PARTS_LEFT;
			island.left[gone.first] = Left{ avatar, island.steps };
		}
		for (std::map<uint32_t, Left>::iterator left = island.left.begin(); left != island.left.end();) {
			if (island.steps > left->second.at_step + intents::LEFT_TOLD_STEPS) {
				forget(left->first);
				left = island.left.erase(left);
				continue;
			}
			left->second.avatar.tick = island.steps;
			left->second.avatar.hlc = hlc_of(island.steps);
			written.push_back(packets_of(left->second.avatar));
			++left;
		}
		std::sort(written.begin(), written.end(), [](PersonPackets const& p_one, PersonPackets const& p_other) {
			return p_one.state.avatar.player < p_other.state.avatar.player;
		});
		return written;
	}

	// hand() for a session's player wherever they stand. Who stands nowhere is sent nobody, and their client takes
	// everybody away, so that they are to be told of all when they are back.
	size_t hand_to(uint64_t p_session,
	               uint32_t p_viewer_player,
	               std::map<uint32_t, std::vector<vischeck::Point>> const& p_places,
	               std::vector<PersonPackets> const& p_people,
	               uint64_t p_now_us,
	               SessionOutbox& r_outbox) {
		std::map<uint32_t, std::vector<vischeck::Point>>::const_iterator stands = p_places.find(p_viewer_player);
		if (p_viewer_player != 0 && stands != p_places.end()) {
			return hand(p_session, p_viewer_player, stands->second, p_people, p_now_us, r_outbox);
		}
		if (!defects.away_keeps_told) {
			seen.erase(p_session);
		} else if (seen.contains(p_session)) {
			defects.took_effect("away_keeps_told");
		}
		return 0;
	}

	// The people of an island into the outbox of a session whose player stands at p_stands: how many. Everybody there
	// is, however far; each when the viewer would otherwise be wrong about them (people_intents.h), and a change of
	// somebody far away more seldom (sight_rings.h). The nearest ones come with their parts.
	size_t hand(uint64_t p_session,
	            uint32_t p_viewer_player,
	            std::vector<vischeck::Point> const& p_stands,
	            std::vector<PersonPackets> const& p_people,
	            uint64_t p_now_us,
	            SessionOutbox& r_outbox) {
		std::vector<ToldOf>& told_of = seen[p_session];
		if (p_stands.empty()) {
			told_of.clear();
			return 0;
		}
		struct Look {
			size_t known = 0;
			uint32_t ring = 0;
			int64_t squared = 0; // how far, for those in ring 0
			double metres = 0; // for a viewer who has come new
			size_t person = 0;
		};
		std::vector<Look> looks;
		std::vector<int64_t> near;
		bool newcomer = told_of.empty();
		looks.reserve(p_people.size());
		size_t cursor = 0;
		for (PersonPackets const& person : p_people) { // both by player
			uint32_t player = person.state.avatar.player;
			while (cursor < told_of.size() && told_of[cursor].player < player) {
				cursor++;
			}
			if (cursor == told_of.size() || told_of[cursor].player != player) {
				told_of.insert(told_of.begin() + cursor, ToldOf{ player });
			}
			Look look{ cursor };
			std::optional<uint32_t> before;
			if (told_of[cursor].told.known()) {
				before = told_of[cursor].told.ring;
			}
			if (before.has_value() && defects.no_band) {
				defects.took_effect("no_band");
				before = std::nullopt;
			}
			look.ring = sight::ring_seen(p_stands, person.place, before);
			if (look.ring == 0 && player != p_viewer_player) {
				look.squared = squared_apart(p_stands, person.place);
				near.push_back(look.squared);
			}
			look.person = looks.size();
			look.metres = newcomer ? metres_apart(p_stands, person.place) : 0;
			looks.push_back(look);
		}
		if (newcomer) { // all at once is more than a new connection takes in a step
			std::stable_sort(looks.begin(), looks.end(), [](Look const& p_one, Look const& p_other) {
				return p_one.metres < p_other.metres;
			});
		}
		int64_t gets_parts = nth_least(near, PARTS_FOR_NEAREST);
		int64_t keeps_parts = nth_least(near, PARTS_KEPT_FOR_NEAREST);
		uint64_t step = p_now_us / STEP_US;
		size_t handed = 0;
		for (Look const& look : looks) {
			PersonPackets const& person = p_people[look.person];
			player::Avatar const& avatar = person.state.avatar;
			ToldOf& known = told_of[look.known];
			SessionOutbox::Entity entity{ player::CLASS_AVATAR, avatar.zone, avatar.player };
			if (avatar.player == p_viewer_player) {
				// Always: it is what the client judges its own steps by, and how it counts the ticks.
				r_outbox.putState(entity, person.near.data(), ENTITY_PACKET_BYTES, SendRank::person_near, p_now_us);
				handed++;
				continue;
			}
			bool parts = look.ring == 0 && look.squared <= (known.parts ? keeps_parts : gets_parts);
			bool new_parts = parts && !known.parts;
			known.parts = parts;
			if (left_out(look.ring, look.person, p_people.size())) {
				continue;
			}
			intents::State state = person.state;
			bool near_packet = parts || avatar.parts == player::PARTS_LEFT || defects.parts_beyond_halo;
			state.avatar.parts = near_packet ? avatar.parts : 0;
			if (!parts && defects.parts_beyond_halo) {
				defects.took_effect("parts_beyond_halo");
			}
			bool told = known.told.look(look.ring, state, step, defects.intents);
			new_parts = new_parts || (parts && told); // a part from before a change of the root is out of date
			if (told && !lost()) {
				r_outbox.putState(entity,
				                  near_packet ? person.near.data() : person.far.data(),
				                  ENTITY_PACKET_BYTES,
				                  look.ring == 0   ? SendRank::person_near
				                  : look.ring == 1 ? SendRank::person
				                                   : SendRank::person_far,
				                  p_now_us);
				handed++;
			}
			for (PersonPackets::Part const& part : person.parts) {
				if (!parts || !(part.due || new_parts) || lost()) {
					continue;
				}
				uint32_t sub_index = part.part;
				if (defects.part_without_sub_index) {
					defects.took_effect("part_without_sub_index");
					sub_index = 0;
				}
				r_outbox.putState(
				    SessionOutbox::Entity{ player::CLASS_TRACKED_PART, avatar.zone, avatar.player, sub_index },
				    part.packet.data(),
				    ENTITY_PACKET_BYTES,
				    SendRank::parts,
				    p_now_us);
				handed++;
			}
		}
		return handed;
	}

private:
	struct ToldOf {
		uint32_t player = 0;
		intents::Told told;
		bool parts = false;
	};
	struct Left {
		player::Avatar avatar;
		uint64_t at_step = 0;
	};

	static uint64_t hlc_of(uint64_t p_steps) { return (p_steps * 1000 / 32) << 16; }

	static int64_t squared_apart(std::vector<vischeck::Point> const& p_stands, vischeck::Point const& p_place) {
		int64_t least = std::numeric_limits<int64_t>::max();
		for (vischeck::Point const& place : p_stands) { // one of them is within 52 m, and the others may be anywhere
			if (vischeck::withinUm(place, p_place, vischeck::HALO0_KEEP_UM)) {
				int64_t x = place.x - p_place.x;
				int64_t y = place.y - p_place.y;
				int64_t z = place.z - p_place.z;
				least = std::min(least, x * x + y * y + z * z);
			}
		}
		return least;
	}

	static double metres_apart(std::vector<vischeck::Point> const& p_stands, vischeck::Point const& p_place) {
		double least = std::numeric_limits<double>::max();
		for (vischeck::Point const& place : p_stands) {
			least = std::min(least,
			                 std::hypot((double)place.x - (double)p_place.x,
			                            (double)place.y - (double)p_place.y,
			                            (double)place.z - (double)p_place.z) /
			                     1e6);
		}
		return least;
	}

	static int64_t nth_least(std::vector<int64_t>& r_numbers, size_t p_count) {
		if (r_numbers.size() <= p_count) {
			return std::numeric_limits<int64_t>::max();
		}
		std::nth_element(r_numbers.begin(), r_numbers.begin() + (p_count - 1), r_numbers.end());
		return r_numbers[p_count - 1];
	}

	PersonPackets packets_of(player::Avatar const& p_avatar) const {
		PersonPackets written;
		written.state.avatar = p_avatar;
		written.place = point_of_root(p_avatar.root);
		player::encode_avatar(p_avatar, written.near.data());
		player::Avatar far = p_avatar;
		far.parts = 0;
		player::encode_avatar(far, written.far.data());
		return written;
	}

	uint64_t loss_state = 0x5eed;
	bool lost() {
		loss_state = loss_state * 6364136223846793005ull + 1442695040888963407ull;
		return defects.loses != 0 && (loss_state >> 33) % 100 < defects.loses;
	}

	bool in_world(uint32_t p_player) const {
		return std::any_of(
		    islands.begin(), islands.end(), [&](std::pair<const uint32_t, IslandOfPeople> const& p_island) {
			    return p_island.second.people.people.contains(p_player);
		    });
	}

	void forget(uint32_t p_player) {
		for (std::pair<const uint64_t, std::vector<ToldOf>>& viewer : seen) {
			std::erase_if(viewer.second, [&](ToldOf const& p_told) { return p_told.player == p_player; });
		}
	}

	bool left_out(uint32_t p_ring, size_t p_index, size_t p_people) const {
		const char* effect = defects.cut_at_52 && p_ring > 0                       ? "cut_at_52"
		                     : defects.ring_left_out && p_ring == 1                ? "ring_left_out"
		                     : defects.one_never_sent && p_index == p_people - 1   ? "one_never_sent"
		                     : defects.last_starved && 3 * p_index >= 2 * p_people ? "last_starved"
		                                                                           : nullptr;
		if (effect != nullptr) {
			defects.took_effect(effect);
		}
		return effect != nullptr;
	}

	std::map<uint64_t, uint32_t> told; // by session: how often it was told that it is replaced

	struct IslandOfPeople {
		People people;
		uint64_t steps = 0;
		uint64_t stepped_us = 0;
		uint64_t shown_us = 0; // the last turn with a step
		std::map<uint32_t, player::Avatar> shown; // by player: whom the last packets were of
		std::map<uint32_t, Left> left; // by player: who has left the world from here, for as long as it is told
		std::map<std::pair<uint32_t, uint32_t>, intents::PartTold> parts_told; // by player and part

		bool nobody() const { return people.people.empty() && shown.empty() && left.empty(); }
	};

	// Whether the session is this player's. The first MOVE of a session makes it so.
	bool speaks_for(uint64_t p_session, uint32_t p_player, bool p_may_begin) {
		std::map<uint64_t, uint32_t>::iterator known = player_of.find(p_session);
		if (known == player_of.end()) {
			if (!p_may_begin) {
				return false;
			}
			std::optional<uint64_t> before;
			for (std::pair<const uint64_t, uint32_t>& other : player_of) {
				if (other.second == p_player) {
					before = other.first;
					other.second = 0;
				}
			}
			player_of[p_session] = p_player;
			on_player(p_player, p_session, before);
			return true;
		}
		if (known->second != p_player && defects.written_player_accepted) {
			defects.took_effect("written_player_accepted");
			return true;
		}
		return known->second == p_player;
	}

	// The person is in one island at a time, and in this one now.
	People& enter(uint64_t p_session, uint32_t p_player, uint32_t p_zone) {
		std::optional<player::Place> crossed;
		for (std::pair<const uint32_t, IslandOfPeople>& island : islands) {
			std::map<uint32_t, uint64_t>::iterator there = island.second.people.session_of.find(p_player);
			if (island.first != p_zone && there != island.second.people.session_of.end()) {
				uint64_t session = there->second; // closed() erases the entry
				island.second.people.closed(session);
				std::map<uint32_t, player::Place>::iterator left = island.second.people.places.find(p_player);
				if (left != island.second.people.places.end()) {
					crossed = left->second;
					island.second.people.places.erase(left);
				}
			}
		}
		for (std::pair<const uint32_t, IslandOfPeople>& island : islands) {
			island.second.left.erase(p_player); // they are back
		}
		People& people = islands[p_zone].people;
		if (crossed.has_value()) {
			people.places[p_player] = *crossed; // they stand where they were, in another island
			if (defects.seen_by_island) {
				defects.took_effect("seen_by_island");
				forget(p_player);
			}
		}
		people.start_points = start_points;
		if (player_of_session(p_session) == p_player) {
			people.session_is(p_session, p_player);
		}
		return people;
	}

	std::map<uint32_t, IslandOfPeople> islands; // by zone
	std::map<uint64_t, uint32_t> player_of; // by session; 0: a later session has its player
	std::map<uint64_t, std::vector<ToldOf>> seen; // by session, and in it by player
};

} // namespace netphys::people

#endif // FDBSERVER_NETPHYS_PEOPLE_ON_TICK_H

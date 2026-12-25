/*
 * people_viewers.h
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

// The people of a host that takes sessions without a HELLO (netphysd): whose player each session is, the step of all
// its islands together, and what each viewer is told of everybody (presence.md, entity_packet.md). No Flow and no
// clock: the host says what time it is.
//
// A viewer has a mailbox for each person and each of their parts (people_mailbox.h). They are told when the truth
// departs from what they were told, and told again when the connection says that the packet was lost. Nothing goes out
// because time has passed: of people who all go on as they went, and whom everybody knows, nothing is sent.
#ifndef FDBSERVER_NETPHYS_PEOPLE_VIEWERS_H
#define FDBSERVER_NETPHYS_PEOPLE_VIEWERS_H

#include "fdbserver/netphys/people_on_tick.h"
#include "fdbserver/netphys/sight_rings.h"

#include <cmath>
#include <limits>

namespace netphys::people {

// What each viewer is told of everybody there is, in any island. All ticks are of one count: the host's own.
class Viewers {
public:
	// How many of the people within ring 0 a viewer is sent the parts of; whoever has them keeps them a little longer.
	static constexpr size_t PARTS_FOR_NEAREST = 32;
	static constexpr size_t PARTS_KEPT_FOR_NEAREST = 40;
	static constexpr mailbox::Limits PART_LIMITS = { 5000, 182 }; // 5 mm, and a degree of the swing

	Defects defects;
	// Told of each avatar that a viewer is sent.
	std::function<void(player::Avatar const&)> on_avatar = [](player::Avatar const&) {};

	uint64_t tick() const { return now; } // of the last step, the same in every island

	// Everybody at a tick, for a host that steps them itself. Whoever is not among them has left. A person may be told as
	// they were at a tick before, and one who has nothing newer than what is known goes on as they went.
	void tell_of(uint64_t p_tick, std::vector<PersonSeen> const& p_everybody) {
		forget_left();
		now = p_tick;
		std::set<uint32_t> there;
		for (PersonSeen const& person : p_everybody) {
			there.insert(person.avatar.player);
			std::map<uint32_t, Shown>::const_iterator known = everyone.find(person.avatar.player);
			if (known == everyone.end() || known->second.now.tick < person.avatar.tick) {
				look(person);
			}
		}
		look_who_left([&there](uint32_t p_player) { return there.contains(p_player); });
		put_in_order();
	}
	void forget(uint64_t p_session) { viewers.erase(p_session); }
	// The ticks are counted anew, by another holder.
	void begin_anew() {
		viewers.clear();
		everyone.clear();
		in_order.clear();
		comings++;
	}
	// Whose tracked parts the viewer is sent, by player.
	std::vector<uint32_t> with_parts(uint64_t p_session) const {
		std::vector<uint32_t> players;
		std::map<uint64_t, Viewer>::const_iterator viewer = viewers.find(p_session);
		if (viewer != viewers.end()) {
			for (ToldOf const& told : viewer->second.told_of) {
				if (told.parts) {
					players.push_back(told.player);
				}
			}
		}
		return players;
	}

	// What became of a datagram that a viewer was sent, by its bytes.
	void fate(uint64_t p_session, const uint8_t* p_bytes, size_t p_count, bool p_arrived) {
		std::map<uint64_t, Viewer>::iterator viewer = viewers.find(p_session);
		if (viewer == viewers.end() || p_count != (size_t)ENTITY_PACKET_BYTES) {
			return;
		}
		player::Avatar avatar;
		player::TrackedPart part;
		if (p_bytes[51] == player::CLASS_AVATAR && player::decode_avatar(p_bytes, p_count, avatar)) {
			ToldOf* told_of = find_told(viewer->second.told_of, avatar.player);
			if (told_of != nullptr && avatar.hlc == hlc_of(std::max(avatar.tick, told_of->changed_at))) {
				settle(told_of->mail, (uint32_t)avatar.tick, p_arrived);
			}
		} else if (p_bytes[51] == player::CLASS_TRACKED_PART && player::decode_tracked_part(p_bytes, p_count, part)) {
			ToldOf* told_of = find_told(viewer->second.told_of, part.player);
			if (told_of != nullptr) {
				settle(told_of->part_mails[part.part], (uint32_t)part.tick, p_arrived);
			}
		}
	}

	// hand() for a session's player wherever they stand. Who stands nowhere is sent nobody, and their client takes
	// everybody away, so that they are to be told of all when they are back.
	size_t hand_to(uint64_t p_session,
	               uint32_t p_viewer_player,
	               std::map<uint32_t, std::vector<vischeck::Point>> const& p_places,
	               uint64_t p_now_us,
	               SessionOutbox& r_outbox) {
		std::map<uint32_t, std::vector<vischeck::Point>>::const_iterator stands = p_places.find(p_viewer_player);
		if (p_viewer_player != 0 && stands != p_places.end() && !stands->second.empty()) {
			return hand(p_session, p_viewer_player, stands->second, p_now_us, r_outbox);
		}
		if (!defects.away_keeps_told) {
			viewers.erase(p_session);
		} else if (viewers.contains(p_session)) {
			defects.took_effect("away_keeps_told");
		}
		return 0;
	}

	// What the viewer who stands at p_stands is to be told after a step, into their outbox: how many packets. Everybody
	// there is, however far; the nearest ones with their parts.
	size_t hand(uint64_t p_session,
	            uint32_t p_viewer_player,
	            std::vector<vischeck::Point> const& p_stands,
	            uint64_t p_now_us,
	            SessionOutbox& r_outbox) {
		Viewer& viewer = viewers[p_session];
		std::vector<ToldOf>& told_of = viewer.told_of;
		bool newcomer = told_of.empty();
		if (viewer.met != comings || viewer.leaving) {
			meet_all(viewer);
		}
		struct Look {
			ToldOf* told = nullptr;
			Shown* shown = nullptr;
			int64_t squared = 0; // how far, for those in ring 0
			double metres = 0; // for a viewer who has come new
			size_t number = 0;
		};
		std::vector<Look> looks;
		std::vector<int64_t> near;
		looks.reserve(told_of.size());
		size_t place = 0;
		for (ToldOf& told : told_of) {
			while (in_order[place].first != told.player) { // both by player, and everybody told of is there
				place++;
			}
			Look look{ &told, in_order[place].second };
			std::optional<uint32_t> before;
			if (told.mail.told != 0) {
				before = told.ring;
			}
			if (before.has_value() && defects.no_band) {
				defects.took_effect("no_band");
				before = std::nullopt;
			}
			told.ring = sight::ring_seen(p_stands, look.shown->place, before);
			if (told.ring == 0 && told.player != p_viewer_player && !look.shown->left) {
				look.squared = squared_apart(p_stands, look.shown->place);
				near.push_back(look.squared);
			}
			look.metres = newcomer ? metres_apart(p_stands, look.shown->place) : 0;
			look.number = looks.size();
			looks.push_back(look);
		}
		if (newcomer) { // all at once is more than a new connection takes in a step
			std::stable_sort(looks.begin(), looks.end(), [](Look const& p_one, Look const& p_other) {
				return p_one.metres < p_other.metres;
			});
		}
		int64_t gets_parts = nth_least(near, PARTS_FOR_NEAREST);
		int64_t keeps_parts = nth_least(near, PARTS_KEPT_FOR_NEAREST);
		size_t handed = 0;
		for (Look const& look : looks) {
			ToldOf& told = *look.told;
			Shown const& person = *look.shown;
			if (told.player == p_viewer_player) {
				// Always: it is what the client judges its own steps by, and how it counts the ticks.
				uint8_t bytes[ENTITY_PACKET_BYTES];
				player::encode_avatar(person.now, bytes);
				on_avatar(person.now);
				r_outbox.putState({ player::CLASS_AVATAR, 0, told.player },
				                  bytes,
				                  sizeof bytes,
				                  SendRank::person_near,
				                  p_now_us);
				handed++;
				continue;
			}
			bool parts = told.ring == 0 && !person.left && look.squared <= (told.parts ? keeps_parts : gets_parts);
			if (!parts && defects.avatar_beyond_halo && !person.left) {
				defects.took_effect("avatar_beyond_halo");
				parts = true;
			}
			if (parts != told.parts) {
				told.parts = parts;
				told.part_mails = {};
				if (person.lines.newest().word != 0) { // the avatar names the parts, or names them no more
					told.mail = mailbox::Mail{};
					told.changed_at = now;
				}
			}
			if (left_out(told.ring, look.number, looks.size())) {
				continue;
			}
			if (due(told.mail, person.lines, person.truth, mailbox::Limits{})) {
				bool swallowed = defects.change_swallowed && told.mail.known != 0;
				told.mail.send(person.lines, defects.mail);
				if (!swallowed) {
					put_avatar(told, person, p_now_us, r_outbox);
					handed++;
				}
			}
			for (uint32_t part = player::PART_FIRST; part <= player::PART_LAST && parts; part++) {
				ShownPart const& shown_part = person.parts[part];
				if (!shown_part.tracked ||
				    !due(told.part_mails[part], shown_part.lines, shown_part.truth, PART_LIMITS)) {
					continue;
				}
				told.part_mails[part].send(shown_part.lines, defects.mail);
				uint32_t sub_index = part;
				if (defects.part_without_sub_index) {
					defects.took_effect("part_without_sub_index");
					sub_index = 0;
				}
				r_outbox.putState({ player::CLASS_TRACKED_PART, 0, told.player, sub_index },
				                  shown_part.packet.data(),
				                  ENTITY_PACKET_BYTES,
				                  SendRank::parts,
				                  p_now_us);
				handed++;
			}
		}
		return handed;
	}

protected:
	using Packet = std::array<uint8_t, ENTITY_PACKET_BYTES>;

	struct ShownPart {
		bool tracked = false;
		mailbox::Lines lines;
		mailbox::Motion truth;
		Packet packet; // of the newest line
	};
	// What all viewers are told of a person.
	struct Shown {
		player::Avatar now;
		player::Avatar said; // the newest line
		mailbox::Lines lines;
		mailbox::Motion truth;
		vischeck::Point place = {};
		bool left = false;
		std::array<ShownPart, player::PART_LAST + 1> parts;
	};
	// What one viewer was told of a person.
	struct ToldOf {
		uint32_t player = 0;
		uint32_t ring = sight::RING_LAST; // of the last look, for the band between two rings
		bool parts = false; // they are sent the parts too
		uint64_t changed_at = 0; // the tick at which that changed: their avatars are stamped with it if with no later one
		mailbox::Mail mail;
		std::array<mailbox::Mail, player::PART_LAST + 1> part_mails;
	};
	struct Viewer {
		std::vector<ToldOf> told_of; // by player
		uint64_t met = 0; // the comings that it takes in
		bool leaving = false; // somebody in it has left
	};

	static uint64_t hlc_of(uint64_t p_tick) { return (p_tick * 1000 / 32) << 16; }

	void put_in_order() {
		in_order.clear();
		for (std::pair<const uint32_t, Shown>& entry : everyone) {
			in_order.push_back({ entry.first, &entry.second });
		}
	}

	void look(PersonSeen const& p_person) {
		player::Avatar const& avatar = p_person.avatar;
		std::pair<std::map<uint32_t, Shown>::iterator, bool> entry = everyone.try_emplace(avatar.player);
		Shown& shown = entry.first->second;
		comings += entry.second || shown.left ? 1 : 0;
		bool anew = defects.everything || (shown.lines.any() && shown.now.zone != avatar.zone);
		shown.now = avatar;
		shown.left = false;
		shown.place = point_of_root(avatar.root);
		shown.truth = mailbox::Motion{ avatar.tick, avatar.root, avatar.velocity, {}, {}, avatar.parts };
		if (anew) {
			shown.lines.begin(shown.truth);
			shown.said = avatar;
		} else if (shown.lines.look(shown.truth, mailbox::Limits{})) {
			shown.said = avatar;
		}
		std::array<bool, player::PART_LAST + 1> tracked = {};
		for (player::TrackedPart const& part : p_person.parts) {
			ShownPart& own = shown.parts[part.part];
			tracked[part.part] = true;
			own.truth = mailbox::Motion{ part.tick, part.position, part.velocity, part.rotation, part.turning, 0 };
			bool begins = !own.tracked || anew;
			if (begins) {
				own.lines.begin(own.truth);
			}
			if (begins || own.lines.look(own.truth, PART_LIMITS)) {
				player::encode_tracked_part(part, own.packet.data());
			}
		}
		for (uint32_t part = player::PART_FIRST; part <= player::PART_LAST; part++) {
			shown.parts[part].tracked = tracked[part];
		}
	}

	// Who was there and is in no island any more. The word of it is the last line of theirs.
	void look_who_left(std::function<bool(uint32_t)> const& p_in_world) {
		for (std::pair<const uint32_t, Shown>& entry : everyone) {
			Shown& shown = entry.second;
			if (shown.left || p_in_world(entry.first)) {
				continue;
			}
			if (defects.gone_never_said) {
				defects.took_effect("gone_never_said");
				continue;
			}
			shown.left = true;
			comings++;
			shown.now.velocity = {};
			shown.now.parts = player::PARTS_LEFT;
			shown.now.tick = now;
			shown.now.hlc = hlc_of(now);
			shown.said = shown.now;
			shown.truth = mailbox::Motion{ now, shown.now.root, {}, {}, {}, player::PARTS_LEFT };
			shown.lines.begin(shown.truth);
			shown.parts = {};
		}
	}

	// Whoever has left is forgotten when no viewer is left who hasn't been told.
	void forget_left() {
		size_t forgotten = std::erase_if(everyone, [&](std::pair<const uint32_t, Shown> const& p_entry) {
			return p_entry.second.left &&
			       std::none_of(viewers.begin(), viewers.end(), [&](std::pair<const uint64_t, Viewer>& p_viewer) {
				       return find_told(p_viewer.second.told_of, p_entry.first) != nullptr;
			       });
		});
		comings += forgotten;
	}

	// The viewer's list becomes everybody they are to know of: who has come is in it, and who has left is out of it as
	// soon as the viewer knows, or if they were never told that the person was there.
	void meet_all(Viewer& r_viewer) const {
		std::vector<ToldOf>& told_of = r_viewer.told_of;
		std::vector<ToldOf> all;
		r_viewer.met = comings;
		r_viewer.leaving = false;
		all.reserve(everyone.size());
		size_t cursor = 0;
		for (std::pair<const uint32_t, Shown> const& entry : everyone) {
			while (cursor < told_of.size() && told_of[cursor].player < entry.first) {
				cursor++;
			}
			bool there = cursor < told_of.size() && told_of[cursor].player == entry.first;
			if (entry.second.left &&
			    (!there || told_of[cursor].mail.told == 0 ||
			     told_of[cursor].mail.state(entry.second.lines) == mailbox::State::known)) {
				continue;
			}
			r_viewer.leaving = r_viewer.leaving || entry.second.left;
			all.push_back(there ? told_of[cursor] : ToldOf{ entry.first });
		}
		told_of = std::move(all);
	}

	static ToldOf* find_told(std::vector<ToldOf>& r_told_of, uint32_t p_player) {
		std::vector<ToldOf>::iterator found = std::lower_bound(
		    r_told_of.begin(), r_told_of.end(), p_player, [](ToldOf const& p_told, uint32_t p_wanted) {
			    return p_told.player < p_wanted;
		    });
		return found != r_told_of.end() && found->player == p_player ? &*found : nullptr;
	}

	void settle(mailbox::Mail& r_mail, uint32_t p_tick, bool p_arrived) {
		if (p_arrived) {
			r_mail.arrived(p_tick, defects.mail);
		} else if (defects.losses_unheard) {
			defects.took_effect("losses_unheard");
		} else {
			r_mail.was_lost(p_tick);
		}
	}

	// Whether the viewer is to be sent the newest line now: one copy is on its way at a time.
	bool due(mailbox::Mail const& p_mail,
	         mailbox::Lines const& p_lines,
	         mailbox::Motion const& p_truth,
	         mailbox::Limits const& p_limits) const {
		switch (p_mail.state(p_lines)) {
		case mailbox::State::untold:
			return true;
		case mailbox::State::told:
			if (p_mail.under_way == 0 && p_mail.may_be_wrong(p_lines, p_truth, p_limits) &&
			    !(defects.mail.left_is_forgotten && p_truth.word == player::PARTS_LEFT)) {
				return true;
			}
			break;
		case mailbox::State::known:
			break;
		}
		return defects.everything;
	}

	void put_avatar(ToldOf const& p_told, Shown const& p_person, uint64_t p_now_us, SessionOutbox& r_outbox) {
		player::Avatar avatar = p_person.said;
		if (!p_told.parts && avatar.parts != player::PARTS_LEFT) {
			// A client keeps the last pose of a part that an avatar names, so this one names none.
			if (defects.parts_beyond_halo && avatar.parts != 0) {
				defects.took_effect("parts_beyond_halo");
			} else {
				avatar.parts = 0;
			}
		}
		// Of two avatars of one tick, which differ in the parts they name, the later stamp is the newer.
		avatar.hlc = hlc_of(std::max(avatar.tick, p_told.changed_at));
		on_avatar(avatar);
		uint8_t bytes[ENTITY_PACKET_BYTES];
		player::encode_avatar(avatar, bytes);
		r_outbox.putState({ player::CLASS_AVATAR, 0, avatar.player },
		                  bytes,
		                  sizeof bytes,
		                  p_told.ring == 0   ? SendRank::person_near
		                  : p_told.ring == 1 ? SendRank::person
		                                     : SendRank::person_far,
		                  p_now_us);
	}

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

	uint64_t now = 0;
	std::map<uint32_t, Shown> everyone; // by player: who is in the world, and who has left and is still told of
	std::vector<std::pair<uint32_t, Shown*>> in_order; // the same, as the last step left them
	uint64_t comings = 0; // how often somebody came or left
	std::map<uint64_t, Viewer> viewers; // by session
};

// A session is the player of its first MOVE, for as long as it lasts. When a later session becomes the same player, the
// earlier one is nobody's and stays so: a client that comes back has the person at once, and its old session can't
// take it again.
class SessionPeople : public Viewers {
public:
	static constexpr uint64_t STEP_US = 31250;
	// A host that stood still for longer goes on from then, and the clients find its tick anew.
	static constexpr uint64_t STEPS_OWED_MOST = 320;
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
	uint64_t widest_gap_us = 0; // between two turns that had a step

	// The session has ended: its person leaves now. The host may still hold the session, and calls keep_only later.
	void ended(uint64_t p_session) {
		for (std::pair<const uint32_t, People>& island : islands) {
			island.second.closed(p_session);
		}
		forget(p_session);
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
				People* people = enter(p_session, move);
				if (people != nullptr) {
					people->take_move(move, now);
				}
			}
			return true;
		}
		if (packet_class != player::CLASS_TRACKED_PART) {
			return false;
		}
		player::ClientPart part;
		if (player::decode_client_part(p_bytes, p_count, part) && speaks_for(p_session, part.player, false)) {
			std::map<uint32_t, People>::iterator island = islands.find(part.zone);
			if (island != islands.end()) {
				island->second.take_part(part);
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
			ended(entry->first);
			entry = player_of.erase(entry);
		}
		std::erase_if(viewers, [&](std::pair<const uint64_t, Viewer> const& p_viewer) {
			return !live.contains(p_viewer.first);
		});
		std::erase_if(told,
		              [&](std::pair<const uint64_t, uint32_t> const& p_told) { return !live.contains(p_told.first); });
	}

	// The host steps only the islands that p_hosted holds. Whoever was in another comes in again with their next MOVE.
	template <class Hosted>
	void keep_islands(Hosted const& p_hosted) {
		std::erase_if(islands, [&](std::pair<const uint32_t, People> const& p_island) {
			return !p_hosted.contains(p_island.first);
		});
	}

	bool any(uint32_t p_zone) const {
		std::map<uint32_t, People>::const_iterator island = islands.find(p_zone);
		return island != islands.end() && !island->second.people.empty();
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
		for (std::pair<const uint32_t, People> const& island : islands) {
			for (std::pair<const uint32_t, Person> const& person : island.second.people) {
				places[person.first] = point_of_root(person.second.line.root());
			}
		}
		return places;
	}

	// How long until step_due has a step, at most p_most_us.
	uint64_t until_due(uint64_t p_now_us, uint64_t p_most_us) const {
		if (nobody()) {
			return p_most_us;
		}
		uint64_t at = stepped_us + STEP_US;
		return std::min(p_most_us, at > p_now_us ? at - p_now_us : 0);
	}

	// Steps everybody to the tick of p_now_us, 32 a second whatever the host's own rate is, and looks at each tick for
	// who departs from what was said of them. Everybody of the islands that p_serves holds, at the last of these ticks;
	// nothing when none is due. A host that waits still has people who walk.
	std::optional<std::vector<PersonSeen>> step_due(uint64_t p_now_us, std::function<bool(uint32_t)> const& p_serves) {
		if (stepped_us == 0) {
			stepped_us = p_now_us - STEP_US;
		}
		uint64_t due = (p_now_us - stepped_us) / STEP_US;
		if (due == 0) {
			return std::nullopt;
		}
		stepped_us += due * STEP_US;
		if (nobody()) {
			now += due; // the tick goes on, and nobody is there to see it
			shown_us = 0;
			return std::nullopt;
		}
		if (due > STEPS_OWED_MOST) {
			steps_lost += due - STEPS_OWED_MOST;
			due = STEPS_OWED_MOST;
		}
		if (shown_us != 0) {
			widest_gap_us = std::max(widest_gap_us, p_now_us - shown_us);
		}
		shown_us = p_now_us;
		forget_left();
		std::vector<PersonSeen> everybody;
		for (; due > 0; due--) {
			now++;
			steps_made++;
			everybody.clear();
			for (std::pair<const uint32_t, People>& island : islands) {
				if (p_serves(island.first)) {
					std::vector<PersonSeen> seen = island.second.step(island.first, now, hlc_of(now), defects);
					std::move(seen.begin(), seen.end(), std::back_inserter(everybody));
				}
			}
			for (PersonSeen const& person : everybody) {
				look(person);
			}
			look_who_left([this](uint32_t p_player) { return in_world(p_player); });
		}
		put_in_order();
		return everybody;
	}

private:
	bool nobody() const {
		return everyone.empty() &&
		       std::all_of(islands.begin(), islands.end(), [](std::pair<const uint32_t, People> const& p_island) {
			       return p_island.second.people.empty();
		       });
	}

	bool in_world(uint32_t p_player) const {
		return std::any_of(islands.begin(), islands.end(), [&](std::pair<const uint32_t, People> const& p_island) {
			return p_island.second.people.contains(p_player);
		});
	}

	std::map<uint64_t, uint32_t> told; // by session: how often it was told that it is replaced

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

	// The person is in one island at a time, and in the MOVE's now. Nothing for a MOVE that a later one from another
	// island has overtaken.
	People* enter(uint64_t p_session, player::Move const& p_move) {
		People& people = islands[p_move.zone];
		people.start_points = start_points;
		for (std::pair<const uint32_t, People>& island : islands) {
			std::map<uint32_t, Person>::iterator there = island.second.people.find(p_move.player);
			if (island.first == p_move.zone || there == island.second.people.end()) {
				continue;
			}
			if (there->second.zone_before == p_move.zone && p_move.tick <= there->second.tick_before) {
				return nullptr;
			}
			Person person = there->second;
			cross(person, island.first, p_move);
			people.people.insert_or_assign(p_move.player, person);
			people.session_of[p_move.player] = island.second.session_of[p_move.player];
			island.second.people.erase(there);
			island.second.session_of.erase(p_move.player);
			people.places.erase(p_move.player);
			break;
		}
		for (std::pair<const uint32_t, People>& island : islands) {
			if (island.first != p_move.zone && island.second.places.contains(p_move.player)) {
				people.places[p_move.player] = island.second.places[p_move.player]; // they left there, and come back here
				island.second.places.erase(p_move.player);
			}
		}
		if (player_of_session(p_session) == p_move.player) {
			people.session_is(p_session, p_move.player);
		}
		return &people;
	}

	// The islands of a host count their ticks together, so a client that says where it crossed changes nothing but the
	// island. One that does not say it, or is wrong by too much, goes on from where the person stands now.
	void cross(Person& r_person, uint32_t p_from, player::Move const& p_move) {
		r_person.zone_before = p_from;
		r_person.tick_before = r_person.line.newest_told();
		uint32_t crossings = r_person.line.order().crossings;
		bool crossed = false;
		if (p_move.crossed != 0 && p_move.zone_there == p_from) {
			for (size_t index = p_move.crossed - 1u; index < p_move.earlier_count; index++) {
				uint64_t back = index - (p_move.crossed - 1u);
				if (p_move.tick_there > back) {
					r_person.line.tell(p_move.tick_there - back, p_move.earlier[index]);
				}
			}
			r_person.tick_before = p_move.tick_there;
			crossed = r_person.line.cross(p_move.tick_there, p_move.tick - p_move.crossed + 1, now);
		}
		if (!crossed) {
			r_person.line = Timeline(r_person.line.root(), now, crossings + 1);
		}
		if (!crossed || p_move.tick - p_move.crossed != p_move.tick_there) {
			r_person.forget_parts(); // their ticks were another count's
		}
	}

	std::map<uint32_t, People> islands; // by zone
	uint64_t stepped_us = 0; // the time of `now`
	uint64_t shown_us = 0; // the last turn with a step
	std::map<uint64_t, uint32_t> player_of; // by session; 0: a later session has its player
};

} // namespace netphys::people

#endif // FDBSERVER_NETPHYS_PEOPLE_VIEWERS_H

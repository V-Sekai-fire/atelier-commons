/*
 * sight_rings.h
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

// When a viewer is sent a thing: every person and every cube of the world, however far, and the farther the more
// seldom. The rule is written in layers/vsekaiCommons/design/presence.md, "What every player sees". No Flow and no
// clock: the host counts the steps, 32 a second, and may skip some.
//
// Ring 0 is halo 0, and is sent on every step. Ring 1 reaches 200 m and is sent on every 2nd; ring 2 has no outer end
// and is sent on every 8th. A thing keeps its ring until it is a little past its edge, so one that stands on an edge
// does not change its rate on every step.
#ifndef FDBSERVER_NETPHYS_SIGHT_RINGS_H
#define FDBSERVER_NETPHYS_SIGHT_RINGS_H

#include "fdbserver/netphys/NetphysVisCheck.h"

#include <algorithm>
#include <compare>
#include <cstdint>
#include <map>
#include <optional>
#include <vector>

namespace netphys::sight {

constexpr uint32_t RING_LAST = 2;
constexpr int64_t RING_ENTER_UM[RING_LAST] = { vischeck::HALO0_ENTER_UM, 200000000 };
constexpr int64_t RING_KEEP_UM[RING_LAST] = { vischeck::HALO0_KEEP_UM, 208000000 };
constexpr uint64_t RING_EVERY_STEPS[RING_LAST + 1] = { 1, 2, 8 };

// A cube past ring 0 that has not changed since it was sent is sent again within this many steps, and then within twice
// as many each time, because the datagram that carried it may have been lost.
constexpr uint64_t RESTING_AGAIN_FIRST_STEPS = 8;
constexpr uint64_t RESTING_AGAIN_MOST_STEPS = 512;

// A person is sent at their ring's rate whether they moved or not: a client takes one it has not heard of for a second
// to be gone. A cube that rests stays where it was.
enum class Kind : uint8_t { person, cube };

struct Thing {
	Kind kind = Kind::person;
	uint32_t zone = 0; // of a cube; 0 for a person, who is the same one in every island
	uint32_t number = 0; // the player, or the gid
	std::strong_ordering operator<=>(Thing const&) const = default;
};

// The ring of a thing from the nearest of the places where its viewer stands.
inline uint32_t ring_seen(std::vector<vischeck::Point> const& p_stands,
                          vischeck::Point const& p_place,
                          std::optional<uint32_t> p_ring_before) {
	for (uint32_t ring = 0; ring < RING_LAST; ring++) {
		bool kept = p_ring_before.has_value() && *p_ring_before <= ring;
		int64_t reaches = kept ? RING_KEEP_UM[ring] : RING_ENTER_UM[ring];
		for (vischeck::Point const& place : p_stands) {
			if (vischeck::withinUm(place, p_place, reaches)) {
				return ring;
			}
		}
	}
	return RING_LAST;
}

// Whether one of the steps after p_last, up to p_step, is the turn of p_number, which has one in every p_every. They
// take turns so that they are not all sent on one step.
inline bool turn_since(uint64_t p_last, uint64_t p_step, uint64_t p_every, uint32_t p_number) {
	uint64_t ahead = p_every - p_number % p_every;
	return (p_step + ahead) / p_every > (p_last + ahead) / p_every;
}

// What one viewer has been sent. The host keeps it as long as the viewer's session, across islands. State is what a
// packet says of a cube but for its tick; it is not kept for a person.
template <class State>
class Sight {
public:
	// Whether the viewer is to be sent the thing in this step, and in which ring it is. The answer is taken to be sent.
	// A viewer who stands nowhere sees nothing.
	std::optional<uint32_t> look(std::vector<vischeck::Point> const& p_stands,
	                             Thing const& p_thing,
	                             vischeck::Point const& p_place,
	                             State const& p_state,
	                             uint64_t p_step) {
		if (p_stands.empty()) {
			known.erase(p_thing);
			return std::nullopt;
		}
		typename std::map<Thing, Known>::iterator entry = known.find(p_thing);
		bool first = entry == known.end();
		if (first) {
			entry = known.emplace(p_thing, Known{}).first;
		}
		Known& thing = entry->second;
		uint32_t ring = ring_seen(p_stands, p_place, first ? std::nullopt : std::optional<uint32_t>(thing.ring));
		bool nearer = !first && ring < thing.ring;
		thing.ring = ring;
		bool rests = p_thing.kind == Kind::cube && !first && thing.state == p_state;
		uint64_t every = rests ? thing.again_every : RING_EVERY_STEPS[ring];
		if (!first && !nearer && ring != 0 && !turn_since(thing.sent_at, p_step, every, p_thing.number)) {
			return std::nullopt;
		}
		thing.again_every =
		    rests ? std::min(2 * thing.again_every, RESTING_AGAIN_MOST_STEPS) : RESTING_AGAIN_FIRST_STEPS;
		thing.sent_at = p_step;
		if (p_thing.kind == Kind::cube) {
			thing.state = p_state;
		}
		return ring;
	}

	// The thing is gone from the world. That an island has it no longer is not enough: it may have gone to another.
	void gone(Thing const& p_thing) { known.erase(p_thing); }
	template <class IsGone>
	void forget_if(IsGone const& p_is_gone) {
		std::erase_if(known, [&](std::pair<const Thing, Known> const& p_entry) { return p_is_gone(p_entry.first); });
	}
	std::optional<uint32_t> ring_of(Thing const& p_thing) const {
		typename std::map<Thing, Known>::const_iterator entry = known.find(p_thing);
		return entry == known.end() ? std::nullopt : std::optional<uint32_t>(entry->second.ring);
	}
	size_t size() const { return known.size(); }

private:
	struct Known {
		uint32_t ring = RING_LAST;
		uint64_t sent_at = 0;
		uint64_t again_every = 0;
		State state = {};
	};
	std::map<Thing, Known> known;
};

} // namespace netphys::sight

#endif

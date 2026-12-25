/*
 * people_timeline.h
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

// Where a person is at a tick, out of the directions their client told, tick by tick (layers/vsekaiCommons/design:
// moving.md). A MOVE names the tick of the island's people at which it takes effect, so the client and the authority
// step the same root. A late word goes back to its tick, and the ticks after it are stepped again. No Flow and no
// clock.
//
// The window is WORDS_KEPT ticks: the newest eight that are past and eight to come. Before it everything is sure.
#ifndef FDBSERVER_NETPHYS_PEOPLE_TIMELINE_H
#define FDBSERVER_NETPHYS_PEOPLE_TIMELINE_H

#include "fdbserver/netphys/player_packets.h"

#include <algorithm>
#include <array>
#include <compare>
#include <cstddef>
#include <cstdint>
#include <optional>
#include <span>

namespace netphys::people {

constexpr uint64_t TICKS_BACK = 8; // [players.move_ticks_back]: now - 7 to now
constexpr uint64_t TICKS_AHEAD = 8; // [players.move_ticks_ahead]
constexpr size_t WORDS_KEPT = TICKS_BACK + TICKS_AHEAD;
constexpr size_t EARLIER_MOST = 7; // [players.move_earlier_most]

struct Direction {
	int16_t x = 0;
	int16_t z = 0;
	bool operator==(Direction const&) const = default;
};

// Which of two states of a person is the later one. Two islands count their ticks apart, so the crossings come first.
struct Order {
	uint32_t crossings = 0;
	uint64_t tick = 0;
	std::strong_ordering operator<=>(Order const&) const = default;
};

// What a holder gives to the next one: the root after the last tick on the old island, which nothing changes any more.
struct Handover {
	Order order;
	player::Place root = {};
	bool operator==(Handover const&) const = default;
};

class Timeline {
public:
	// Planted in a test only.
	struct Defects {
		bool last_word_stands = false; // a tick that was told is told anew
		bool no_bounds = false; // a tick before the window is stepped on its own, whenever it is told
		bool late_is_dropped = false; // a word for a tick that is past is not taken
	};

	// A person who stands at p_root, of whom nothing at or before p_tick can be told. p_tick: of the last step.
	Timeline(player::Place const& p_root, uint64_t p_tick, uint32_t p_crossings = 0)
	  : sure_root(p_root), root_now(p_root), sure_tick(p_tick), now(p_tick), crossings(p_crossings) {}

	uint64_t tick() const { return now; }
	Order order() const { return { crossings, now }; }
	player::Place const& root() const { return root_now; }
	player::Codes velocity() const { return velocity_at(now); }
	uint64_t newest_told() const { return newest; } // an avatar's input_tick
	std::optional<player::Place> root_at(uint64_t p_tick) const {
		if (p_tick < sure_tick || p_tick > now) {
			return std::nullopt;
		}
		return stepped_to(p_tick);
	}

	// Whether the word was taken: the first one for its tick, and inside the window.
	bool tell(uint64_t p_tick, Direction p_direction, Defects const& p_defects = {}) {
		if (p_defects.late_is_dropped && p_tick <= now) {
			return false;
		}
		if (p_defects.no_bounds && p_tick <= sure_tick) {
			sure_root = player::step_root(sure_root, player::velocity_of(p_direction.x, p_direction.z));
			root_now = stepped_to(now);
			return true;
		}
		if (p_tick <= sure_tick || p_tick > now + TICKS_AHEAD || (is_told(p_tick) && !p_defects.last_word_stands)) {
			return false;
		}
		told |= bit(p_tick);
		words[p_tick % WORDS_KEPT] = p_direction;
		newest = std::max(newest, p_tick);
		if (p_tick <= now) {
			root_now = stepped_to(now);
		}
		return true;
	}
	// A MOVE: the direction of its tick, and those of the ticks before it, the newest first.
	void tell(uint64_t p_tick,
	          Direction p_direction,
	          std::span<const Direction> p_earlier,
	          Defects const& p_defects = {}) {
		for (size_t index = std::min(p_earlier.size(), EARLIER_MOST); index > 0; index--) {
			if (p_tick > index) {
				tell(p_tick - index, p_earlier[index - 1], p_defects);
			}
		}
		tell(p_tick, p_direction, p_defects);
	}

	void step() {
		now++;
		root_now = player::step_root(root_now, velocity_at(now));
		while (now - sure_tick > TICKS_BACK) {
			uint64_t next = sure_tick + 1;
			sure_root = player::step_root(sure_root, velocity_at(next));
			if (is_told(next)) {
				sure_told = next;
				sure_word = words[next % WORDS_KEPT];
				told &= (uint16_t)~bit(next);
			}
			sure_tick = next;
		}
	}

	// Another session has the player: what was told of the ticks to come is forgotten, and they stand.
	void begin_session() { *this = Timeline(root_now, now, crossings); }

	// The person as they leave for another island after p_last, a tick of this one: inside the window, or to come.
	std::optional<Handover> leave_after(uint64_t p_last) {
		while (now < p_last && p_last <= now + TICKS_AHEAD) {
			step();
		}
		std::optional<player::Place> root = root_at(p_last);
		if (!root.has_value()) {
			return std::nullopt;
		}
		return Handover{ { crossings + 1, p_last }, *root };
	}
	// p_first: their first tick here. p_now: that of the last step here. None when it is too long ago to be told of.
	static std::optional<Timeline> arrive(Handover const& p_handover, uint64_t p_first, uint64_t p_now) {
		if (p_first == 0 || p_first + TICKS_BACK <= p_now || p_first > p_now + TICKS_AHEAD) {
			return std::nullopt;
		}
		Timeline timeline(p_handover.root, std::min(p_first - 1, p_now), p_handover.order.crossings);
		timeline.now = p_now;
		return timeline;
	}

private:
	static uint16_t bit(uint64_t p_tick) { return (uint16_t)(1u << (p_tick % WORDS_KEPT)); }
	// Only for ticks in the window: the bit of another is that of one in it.
	bool is_told(uint64_t p_tick) const { return (told & bit(p_tick)) != 0; }

	player::Codes velocity_at(uint64_t p_tick) const {
		for (uint64_t tick = p_tick; tick > sure_tick && tick + player::MOVE_HELD_TICKS >= p_tick; tick--) {
			if (is_told(tick)) {
				return player::velocity_of(words[tick % WORDS_KEPT].x, words[tick % WORDS_KEPT].z);
			}
		}
		if (sure_told != 0 && sure_told + player::MOVE_HELD_TICKS >= p_tick) {
			return player::velocity_of(sure_word.x, sure_word.z);
		}
		return {};
	}
	player::Place stepped_to(uint64_t p_tick) const {
		player::Place root = sure_root;
		for (uint64_t tick = sure_tick + 1; tick <= p_tick; tick++) {
			root = player::step_root(root, velocity_at(tick));
		}
		return root;
	}

	player::Place sure_root = {}; // after sure_tick
	player::Place root_now = {};
	uint64_t sure_tick = 0;
	uint64_t now = 0;
	uint64_t newest = 0;
	uint64_t sure_told = 0; // the last told tick that is sure, 0 for none
	std::array<Direction, WORDS_KEPT> words = {};
	Direction sure_word;
	uint32_t crossings = 0;
	uint16_t told = 0; // by tick modulo WORDS_KEPT
};

} // namespace netphys::people

#endif // FDBSERVER_NETPHYS_PEOPLE_TIMELINE_H

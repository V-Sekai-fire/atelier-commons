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
#include <cstdlib>
#include <optional>
#include <span>

namespace netphys::people {

constexpr uint64_t TICKS_BACK = 8; // [players.move_ticks_back]: now - 7 to now
constexpr uint64_t TICKS_AHEAD = 8; // [players.move_ticks_ahead]
constexpr size_t WORDS_KEPT = TICKS_BACK + TICKS_AHEAD;
constexpr uint64_t CLOCKS_OFF_MOST = 4;

using player::Direction;

// Which of two states of a person is the later one. Two islands count their ticks apart, and so do two runs of one
// host, so the crossings come first. They go round (player_packets.h).
struct Order {
	uint32_t crossings = 0;
	uint64_t tick = 0;
	bool later_than(Order const& p_other) const {
		return crossings != p_other.crossings ? player::is_later_crossing(crossings, p_other.crossings)
		                                      : tick > p_other.tick;
	}
};

// Planted in a test only.
struct TimelineDefects {
	bool last_word_stands = false; // a tick that was told is told anew
	bool crossing_gives_time = false; // the ticks a client is behind by when it crosses are walked too
	bool no_bounds = false; // a tick before the window is stepped on its own, whenever it is told
	bool late_is_dropped = false; // a word for a tick that is past is not taken
};

class Timeline {
public:
	// A person who stands at p_root, of whom nothing at or before p_tick can be told. p_tick: of the last step.
	Timeline(player::Place const& p_root, uint64_t p_tick, uint32_t p_crossings = 0)
	  : sure_root(p_root), root_now(p_root), sure_tick(p_tick), now(p_tick), crossings(p_crossings) {}

	uint64_t tick() const { return now; }
	Order order() const { return { crossings, now }; }
	void set_crossings(uint32_t p_crossings) { crossings = p_crossings; }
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
	bool tell(uint64_t p_tick, Direction p_direction, TimelineDefects const& p_defects = {}) {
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
	          TimelineDefects const& p_defects = {}) {
		for (size_t index = std::min(p_earlier.size(), player::MOVE_EARLIER_MOST); index > 0; index--) {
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

	// The person goes on on another island, where p_first is the tick after p_last on this one, and p_now that of the
	// last step. False, and nothing is changed, when the client is wrong about its clock by more than CLOCKS_OFF_MOST.
	// By how much it is wrong at all, by so many ticks the person stands or is set back: a crossing gives nobody time.
	bool cross(uint64_t p_last, uint64_t p_first, uint64_t p_now, TimelineDefects const& p_defects = {}) {
		uint64_t shift = p_first - 1 - p_last; // modulo 2^64
		int64_t ahead = (int64_t)(now + shift - p_now);
		if (p_first == 0 || (int64_t)(sure_tick + shift) < 0 || std::abs(ahead) > (int64_t)CLOCKS_OFF_MOST ||
		    sure_tick + shift > p_now) {
			return false;
		}
		std::array<Direction, WORDS_KEPT> before = words;
		uint16_t told_before = told;
		told = 0;
		for (uint64_t tick = sure_tick + 1; tick <= now + TICKS_AHEAD; tick++) {
			if ((told_before & bit(tick)) != 0) {
				words[(tick + shift) % WORDS_KEPT] = before[tick % WORDS_KEPT];
				told |= bit(tick + shift);
			}
		}
		sure_tick += shift;
		now += shift;
		sure_told = sure_told != 0 ? sure_told + shift : 0;
		newest = newest != 0 ? newest + shift : 0;
		crossings++;
		while (now < p_now) {
			if (!p_defects.crossing_gives_time) {
				words[(now + 1) % WORDS_KEPT] = {};
				told |= bit(now + 1);
			}
			step();
		}
		now = p_now;
		root_now = stepped_to(now);
		return true;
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

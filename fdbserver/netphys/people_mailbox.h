/*
 * people_mailbox.h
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

// What each viewer knows of each person, without a clock. The host keeps one line for a thing: a state and its motion
// from a stated tick, which answers where the thing is at any tick. A new line begins only when the truth departs from
// what the newest one says. For each viewer a mailbox holds which line they were told and which one is known to have
// arrived. Nothing here is due after a time: a viewer is told because the truth departed from what they may draw, and
// told again because a packet goes out to them and they may still not know.
#ifndef FDBSERVER_NETPHYS_PEOPLE_MAILBOX_H
#define FDBSERVER_NETPHYS_PEOPLE_MAILBOX_H

#include "fdbserver/netphys/player_packets.h"

#include <algorithm>
#include <array>
#include <cstddef>
#include <cstdint>
#include <cstdlib>

namespace netphys::mailbox {

using player::Codes;
using player::Place;

constexpr int64_t TURNING_PARTS = 8; // of a rotation code: the unit of a turning rate, up to 720 degrees a second

// Planted in a test only.
struct Defects {
	bool sent_is_known = false; // a state that was sent counts as arrived
	bool any_arrival_counts = false; // what arrived of an older line counts for the newest
	bool doubt_forgotten = false; // that the viewer may draw a line between the known and the newest
	bool left_is_forgotten = false; // the word that somebody left goes once
};

struct Motion {
	uint64_t tick = 0;
	Place position = {};
	Codes velocity = {};
	Codes rotation = {}; // swing and twist
	Codes turning = {}; // the same three, in eighths of a code a tick
	uint16_t word = 0; // what does not move: which parts are tracked, or that the person left

	// Where the thing is at p_tick, which is not before the line. In whole numbers, so that both sides agree.
	Motion at(uint64_t p_tick) const {
		Motion motion = *this;
		int64_t ticks = (int64_t)(p_tick - tick);
		motion.tick = p_tick;
		Place once = player::step_root({}, velocity);
		for (size_t axis = 0; axis < 3; axis++) {
			motion.position[axis] = player::detail::add_saturated(position[axis], once[axis] * ticks);
			int64_t code = rotation[axis] + player::detail::divide_rounded(turning[axis] * ticks, TURNING_PARTS);
			// A twist goes round; a swing ends at half a turn.
			motion.rotation[axis] =
			    axis == 2 ? (int16_t)(uint16_t)code : (int16_t)std::clamp<int64_t>(code, -32767, 32767);
		}
		return motion;
	}
};

struct Limits {
	int64_t micrometres = 0;
	int32_t codes = 0;
};

inline bool departs(Motion const& p_said, Motion const& p_truth, Limits const& p_limits) {
	if (p_said.word != p_truth.word) {
		return true;
	}
	for (size_t axis = 0; axis < 3; axis++) {
		int32_t turned = (int16_t)(uint16_t)(p_said.rotation[axis] - p_truth.rotation[axis]);
		if (std::abs(p_said.position[axis] - p_truth.position[axis]) > p_limits.micrometres ||
		    std::abs(turned) > p_limits.codes) {
			return true;
		}
	}
	return false;
}

// The lines of one thing, the same for all its viewers. A line is known by its tick, which is in its packet.
class Lines {
public:
	// The truth of this tick. Whether a new line begins with it.
	bool look(Motion const& p_truth, Limits const& p_limits) {
		if (count > 0 && !departs(newest().at(p_truth.tick), p_truth, p_limits)) {
			return false;
		}
		begin(p_truth);
		return true;
	}
	// A new line though the truth goes on as the newest one says.
	void begin(Motion const& p_truth) { kept[count++ % kept.size()] = p_truth; }
	bool any() const { return count > 0; }
	Motion const& newest() const { return kept[(count - 1) % kept.size()]; }
	Motion const* of_tick(uint32_t p_tick) const {
		for (size_t back = 1; back <= std::min<size_t>(count, kept.size()); back++) {
			Motion const& line = kept[(count - back) % kept.size()];
			if ((uint32_t)line.tick == p_tick) {
				return &line;
			}
		}
		return nullptr;
	}

private:
	std::array<Motion, 4> kept;
	size_t count = 0;
};

enum class State : uint8_t { untold, told, known };

// One viewer and one thing.
struct Mail {
	uint32_t known = 0; // the newest line that arrived; 0: none
	uint32_t told = 0; // the newest line that was sent
	bool doubtful = false; // another line was sent between those two, and the viewer may draw that
	uint8_t under_way = 0; // copies of the newest line of which nothing was heard yet

	State state(Lines const& p_lines) const {
		uint32_t newest = (uint32_t)p_lines.newest().tick;
		return known == newest ? State::known : told == newest ? State::told : State::untold;
	}

	// Whether the viewer, who was told and hasn't said that it arrived, may draw something wrong at the truth's tick.
	bool may_be_wrong(Lines const& p_lines, Motion const& p_truth, Limits const& p_limits) const {
		if (doubtful || known == 0) {
			return true;
		}
		Motion const* line = p_lines.of_tick(known);
		return line == nullptr || departs(line->at(p_truth.tick), p_truth, p_limits);
	}

	void send(Lines const& p_lines, Defects const& p_defects = {}) {
		uint32_t newest = (uint32_t)p_lines.newest().tick;
		doubtful = (doubtful || (told != known && told != newest)) && !p_defects.doubt_forgotten;
		under_way = told == newest ? (uint8_t)std::min(under_way + 1, 255) : 1;
		told = newest;
		if (p_defects.sent_is_known) {
			known = newest;
		}
	}
	void arrived(uint32_t p_line, Defects const& p_defects = {}) {
		if (p_line == told || p_defects.any_arrival_counts) {
			known = told;
			doubtful = false;
		} else if (p_line > known) {
			known = p_line;
		}
	}
	void was_lost(uint32_t p_line) { under_way -= p_line == told && under_way > 0 ? 1 : 0; }
};

} // namespace netphys::mailbox

#endif // FDBSERVER_NETPHYS_PEOPLE_MAILBOX_H

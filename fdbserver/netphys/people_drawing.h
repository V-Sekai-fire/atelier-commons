/*
 * people_drawing.h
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

// What a viewer draws of a thing out of the lines that came (people_mailbox.h), at any moment and not only at a tick.
// At a tick the thing is where the newest line that is not later says. Between ticks it goes by makima through those
// places, so it has no corners. When news changes the past or the future, what was drawn does not jump: the difference
// runs out along a cubic that begins as fast as the thing was drawn and ends on the new curve. It is what the client's
// drawing is held to, and no part of a host.
#ifndef FDBSERVER_NETPHYS_PEOPLE_DRAWING_H
#define FDBSERVER_NETPHYS_PEOPLE_DRAWING_H

#include "fdbserver/netphys/people_mailbox.h"

#include <array>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <vector>

namespace netphys::drawing {

constexpr double FASTEST_CORRECTION = 6.0 * 1e6 / 32; // micrometres a tick: 1.5 times running
constexpr double FASTER_THAN_THE_THING = 2.0 * 1e6 / 32; // when that is faster already
constexpr double RUNS_OUT_AT_LEAST = 1.0 * 1e6 / 32;
constexpr int CORRECTED_IN_LEAST = 4; // ticks
constexpr int CORRECTED_IN_MOST = 64;
constexpr size_t LINES_KEPT = 8;

using Numbers = std::array<double, 6>; // the place in micrometres and the turn in codes

struct Drawn {
	Numbers at = {};
	Numbers rate = {}; // a tick
};

// The tangent at a knot from the slopes of the two pieces before it and the two after.
inline double makima_tangent(double p_0, double p_1, double p_2, double p_3) {
	double after = std::abs(p_3 - p_2) + std::abs(p_3 + p_2) / 2;
	double before = std::abs(p_1 - p_0) + std::abs(p_1 + p_0) / 2;
	return after + before == 0 ? (p_1 + p_2) / 2 : (after * p_1 + before * p_2) / (after + before);
}

// By makima through p_knots, which are those of the ticks from two before the piece to three after its beginning.
inline Drawn between(std::array<Numbers, 6> const& p_knots, double p_part) {
	Drawn drawn;
	for (size_t axis = 0; axis < 6; axis++) {
		double slopes[5];
		for (size_t piece = 0; piece < 5; piece++) {
			slopes[piece] = p_knots[piece + 1][axis] - p_knots[piece][axis];
		}
		double from = makima_tangent(slopes[0], slopes[1], slopes[2], slopes[3]);
		double to = makima_tangent(slopes[1], slopes[2], slopes[3], slopes[4]);
		double part = p_part;
		double square = part * part;
		double cube = square * part;
		drawn.at[axis] = p_knots[2][axis] + (3 * square - 2 * cube) * slopes[2] + (cube - 2 * square + part) * from +
		                 (cube - square) * to;
		drawn.rate[axis] =
		    (6 * part - 6 * square) * slopes[2] + (3 * square - 4 * part + 1) * from + (3 * square - 2 * part) * to;
	}
	return drawn;
}

inline Numbers numbers_of(mailbox::Motion const& p_motion) {
	Numbers numbers;
	for (size_t axis = 0; axis < 3; axis++) {
		numbers[axis] = (double)p_motion.position[axis];
		numbers[3 + axis] = (double)p_motion.rotation[axis];
	}
	return numbers;
}

class Drawer {
public:
	// Past the newest line: along the slope with which the curve arrives there, and not as the line itself goes on.
	bool by_end_slope = false;

	bool any() const { return !lines.empty(); }
	mailbox::Motion const& newest() const { return lines.back(); }

	// A line that came, in whatever order they come. p_drawn_at: the moment that is drawn now.
	void take(mailbox::Motion const& p_line, double p_drawn_at) {
		size_t place = lines.size();
		while (place > 0 && lines[place - 1].tick > p_line.tick) {
			place--;
		}
		if (place > 0 && lines[place - 1].tick == p_line.tick) {
			return;
		}
		bool first = lines.empty();
		Drawn before = first ? Drawn{} : draw(p_drawn_at);
		lines.insert(lines.begin() + place, p_line);
		if (lines.size() > LINES_KEPT) {
			lines.erase(lines.begin());
		}
		if (!first) {
			begin_correction(before, p_drawn_at);
		}
	}

	Drawn draw(double p_at) const {
		Drawn drawn = curve(p_at);
		double passed = p_at - corrects_from;
		if (passed >= 0 && passed < corrects_for) {
			Drawn off = correction(passed);
			for (size_t axis = 0; axis < 6; axis++) {
				drawn.at[axis] += off.at[axis];
				drawn.rate[axis] += off.rate[axis];
			}
		}
		return drawn;
	}

private:
	Numbers knot(int64_t p_tick) const {
		if (by_end_slope && p_tick > (int64_t)lines.back().tick && lines.size() > 1) {
			int64_t end = (int64_t)lines.back().tick;
			Numbers here = numbers_of(lines.back());
			Numbers next = numbers_of(lines.back().at(lines.back().tick + 1));
			Numbers before = said(end - 1);
			Numbers earlier = said(end - 2);
			for (size_t axis = 0; axis < 6; axis++) {
				double after = next[axis] - here[axis];
				here[axis] += (double)(p_tick - end) *
				              makima_tangent(before[axis] - earlier[axis], here[axis] - before[axis], after, after);
			}
			return here;
		}
		return said(p_tick);
	}
	// Where the newest line that isn't later says.
	Numbers said(int64_t p_tick) const {
		for (size_t back = lines.size(); back > 0; back--) {
			if ((int64_t)lines[back - 1].tick <= p_tick) {
				return numbers_of(lines[back - 1].at((uint64_t)p_tick));
			}
		}
		return numbers_of(lines.front());
	}
	Drawn curve(double p_at) const {
		int64_t tick = (int64_t)std::floor(p_at);
		std::array<Numbers, 6> knots;
		for (size_t index = 0; index < 6; index++) {
			knots[index] = knot(tick - 2 + (int64_t)index);
		}
		return between(knots, p_at - (double)tick);
	}
	// What is left p_passed ticks after the news: of the place over corrects_for, of the rate always within the
	// shortest time, since in a longer one it would carry the thing away.
	Drawn correction(double p_passed) const {
		Drawn off;
		double part = std::min(p_passed / corrects_for, 1.0);
		double fast = std::min(p_passed / CORRECTED_IN_LEAST, 1.0);
		for (size_t axis = 0; axis < 6; axis++) {
			off.at[axis] = (2 * part * part * part - 3 * part * part + 1) * correct.at[axis] +
			               (fast * fast * fast - 2 * fast * fast + fast) * correct.rate[axis] * CORRECTED_IN_LEAST;
			off.rate[axis] = (6 * part * part - 6 * part) * correct.at[axis] / corrects_for +
			                 (3 * fast * fast - 4 * fast + 1) * correct.rate[axis];
		}
		return off;
	}
	void begin_correction(Drawn const& p_drawn, double p_at) {
		Drawn now = curve(p_at);
		double off = 0;
		for (size_t axis = 0; axis < 6; axis++) {
			correct.at[axis] = p_drawn.at[axis] - now.at[axis];
			correct.rate[axis] = p_drawn.rate[axis] - now.rate[axis];
			off = std::max(off, std::abs(correct.at[axis]) + std::abs(correct.rate[axis]));
		}
		corrects_from = p_at;
		corrects_for = 0;
		if (off < 1) {
			return;
		}
		double thing = std::hypot(now.rate[0], now.rate[1], now.rate[2]);
		double most = std::max(FASTEST_CORRECTION, thing + FASTER_THAN_THE_THING);
		// A turn on the spot is faster than that by itself, and what is off still has to run out.
		most = std::max(most, fastest(now, CORRECTED_IN_MOST) + RUNS_OUT_AT_LEAST);
		int ticks = CORRECTED_IN_LEAST;
		while (fastest(now, ticks) > most && ticks < CORRECTED_IN_MOST) {
			ticks++;
		}
	}
	// How fast the thing is drawn at most when the difference runs out in p_ticks, which it does from now on.
	double fastest(Drawn const& p_now, int p_ticks) {
		corrects_for = p_ticks;
		double most = 0;
		for (double passed = 0.5; passed < p_ticks; passed += passed < CORRECTED_IN_LEAST ? 0.5 : 2) {
			Drawn there = correction(passed);
			most = std::max(most,
			                std::hypot(p_now.rate[0] + there.rate[0],
			                           p_now.rate[1] + there.rate[1],
			                           p_now.rate[2] + there.rate[2]));
		}
		return most;
	}

	std::vector<mailbox::Motion> lines; // by tick, the oldest first
	Drawn correct;
	double corrects_from = 0;
	double corrects_for = 0; // ticks; 0: nothing to correct
};

} // namespace netphys::drawing

#endif // FDBSERVER_NETPHYS_PEOPLE_DRAWING_H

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

#include <algorithm>
#include <array>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <vector>

namespace netphys::drawing {

constexpr double FASTEST_CORRECTION = 6.0 * 1e6 / 32; // micrometres a tick: 1.5 times running
constexpr double FASTER_THAN_THE_THING = 2.0 * 1e6 / 32; // when that is faster already
constexpr double CORRECTED_IN_LEAST = 4; // ticks
constexpr double MIXED_IN_AT_MOST = 3.0 * 1e6 / 32; // micrometres a tick
constexpr double RATE_CORRECTED_IN = 2; // ticks
constexpr double FITS_WITHIN = 20000; // micrometres: more than the limits by which a line is told, less than a lost one
constexpr double FITS_WITHIN_CODES = 728; // 4 degrees
constexpr double WHOLE_TWIST = 65536;
constexpr size_t LINES_KEPT = 16; // one a tick, for as far behind as anybody draws and the ends of the curve
constexpr double BEHIND_LEAST = 3; // ticks
constexpr double BEHIND_MOST = 8;
constexpr double BEHIND_CHANGES = 0.05; // ticks a tick: what is drawn goes at most so much faster or slower
constexpr double BEHIND_SHRINKS = 1.0 / 396; // ticks for each state that came in time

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

// The same twist, on the side of p_near: a twist goes round.
inline double twist_near(double p_twist, double p_near) {
	return p_twist - WHOLE_TWIST * std::round((p_twist - p_near) / WHOLE_TWIST);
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
	mailbox::Motion const& newest() const { return lines.back().line; }

	// A line that came, in whatever order they come. p_drawn_at: the moment that is drawn now.
	void take(mailbox::Motion const& p_line, double p_drawn_at) {
		size_t place = lines.size();
		while (place > 0 && lines[place - 1].line.tick > p_line.tick) {
			place--;
		}
		if (place > 0 && lines[place - 1].line.tick == p_line.tick) {
			return;
		}
		bool first = lines.empty();
		Drawn before = first ? Drawn{} : draw(p_drawn_at);
		lines.insert(lines.begin() + place, Kept{ p_line, 0 });
		for (size_t index = std::max<size_t>(place, 1); index < std::min(place + 2, lines.size()); index++) {
			lines[index].mixes_from = mixes_from(lines[index - 1].line, lines[index].line, p_drawn_at);
		}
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
	struct Kept {
		mailbox::Motion line;
		int64_t mixes_from; // from here until its tick, what is drawn goes over to it from the line before it
	};

	// One change leads from the older line to the newer when they meet a tick before the newer. If they don't, one
	// between them is late or lost, and nobody knows where it was. Then the way to the newer is shared out over the
	// ticks that are left; when that would be too fast, the newer holds back to the older one, and what is drawn is
	// corrected from now on.
	static int64_t mixes_from(mailbox::Motion const& p_older, mailbox::Motion const& p_newer, double p_drawn_at) {
		int64_t meet = (int64_t)p_newer.tick - 1;
		Numbers from = numbers_of(p_older.at((uint64_t)meet));
		Numbers to = numbers_of(p_newer.at((uint64_t)meet));
		double turned = 0;
		for (size_t axis = 3; axis < 6; axis++) {
			double off = to[axis] - (axis == 5 ? twist_near(from[axis], to[axis]) : from[axis]);
			turned = std::max(turned, std::abs(off));
		}
		double apart = std::hypot(to[0] - from[0], to[1] - from[1], to[2] - from[2]);
		if (apart <= FITS_WITHIN && turned <= FITS_WITHIN_CODES) {
			return meet;
		}
		int64_t start = (int64_t)std::floor(p_drawn_at) + 1;
		return apart <= MIXED_IN_AT_MOST * (double)(meet + 1 - start) ? start : (int64_t)p_older.tick - (1 << 20);
	}

	Numbers knot(int64_t p_tick) const {
		if (by_end_slope && p_tick > (int64_t)newest().tick && lines.size() > 1) {
			int64_t end = (int64_t)newest().tick;
			Numbers here = numbers_of(newest());
			Numbers next = numbers_of(newest().at(newest().tick + 1));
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
			Kept const& kept = lines[back - 1];
			if ((int64_t)kept.line.tick <= p_tick) {
				return numbers_of(kept.line.at((uint64_t)p_tick));
			}
			if (back > 1 && p_tick > kept.mixes_from && p_tick > (int64_t)lines[back - 2].line.tick) {
				Numbers to = numbers_of(kept.line.at((uint64_t)p_tick));
				Numbers from = numbers_of(lines[back - 2].line.at((uint64_t)p_tick));
				double length = (double)((int64_t)kept.line.tick - kept.mixes_from);
				double part = length > (1 << 20) ? 1 : (double)(p_tick - kept.mixes_from) / length;
				for (size_t axis = 0; axis < 6; axis++) {
					double start = axis == 5 ? twist_near(from[axis], to[axis]) : from[axis];
					to[axis] = start + (to[axis] - start) * part;
				}
				return to;
			}
		}
		return numbers_of(lines.front().line);
	}
	Drawn curve(double p_at) const {
		int64_t tick = (int64_t)std::floor(p_at);
		std::array<Numbers, 6> knots;
		for (size_t index = 0; index < 6; index++) {
			knots[index] = knot(tick - 2 + (int64_t)index);
			knots[index][5] = index == 0 ? knots[index][5] : twist_near(knots[index][5], knots[index - 1][5]);
		}
		return between(knots, p_at - (double)tick);
	}
	// What is left p_passed ticks after the news. The rate that is off dies away within the shortest time and never
	// turns round; how far it carries the thing until then runs out together with the place, over corrects_for.
	Drawn correction(double p_passed) const {
		Drawn off;
		double part = std::min(p_passed / corrects_for, 1.0);
		double fast = std::min(p_passed / RATE_CORRECTED_IN, 1.0);
		for (size_t axis = 0; axis < 6; axis++) {
			double carries = correct.rate[axis] * RATE_CORRECTED_IN / 3;
			double whole = correct.at[axis] + carries;
			off.at[axis] =
			    (2 * part * part * part - 3 * part * part + 1) * whole - (1 - fast) * (1 - fast) * (1 - fast) * carries;
			off.rate[axis] =
			    (6 * part * part - 6 * part) * whole / corrects_for + (1 - fast) * (1 - fast) * correct.rate[axis];
		}
		return off;
	}
	void begin_correction(Drawn const& p_drawn, double p_at) {
		Drawn now = curve(p_at);
		double off = 0;
		for (size_t axis = 0; axis < 6; axis++) {
			correct.at[axis] =
			    (axis == 5 ? twist_near(p_drawn.at[axis], now.at[axis]) : p_drawn.at[axis]) - now.at[axis];
			correct.rate[axis] = p_drawn.rate[axis] - now.rate[axis];
			off = std::max(off, std::abs(correct.at[axis]) + std::abs(correct.rate[axis]));
		}
		corrects_from = p_at;
		corrects_for = 0;
		if (off < 1) {
			return;
		}
		// The news may be of a tick that is still to be drawn, so the thing is taken to be as fast as it gets.
		double thing = std::hypot(now.rate[0], now.rate[1], now.rate[2]);
		for (Kept const& kept : lines) {
			if ((double)kept.line.tick >= p_at || &kept == &lines.back()) {
				Numbers here = numbers_of(kept.line);
				Numbers next = numbers_of(kept.line.at(kept.line.tick + 1));
				thing = std::max(thing, std::hypot(next[0] - here[0], next[1] - here[1], next[2] - here[2]));
			}
		}
		double most = std::max(FASTEST_CORRECTION, thing + FASTER_THAN_THE_THING) - thing;
		double way = 0;
		for (size_t axis = 0; axis < 3; axis++) {
			double whole = correct.at[axis] + correct.rate[axis] * RATE_CORRECTED_IN / 3;
			way += whole * whole;
		}
		// The cubic is one and a half times as fast in its middle as on average.
		corrects_for = std::max(CORRECTED_IN_LEAST, std::ceil(1.5 * std::sqrt(way) / most));
	}

	std::vector<Kept> lines; // by tick, the oldest first
	Drawn correct;
	double corrects_from = 0;
	double corrects_for = 0; // ticks; 0: nothing to correct
};

// How many ticks behind the newest one a viewer draws. It covers how late the states of people come that were sent
// again, and shrinks by the states that come in time, so a link that loses nothing has the least. Only roots count: a
// hand is said anew, with an old state, when its person comes near.
class Depth {
public:
	// A packet of this tick came. Ticks are of one count: whoever goes over to another begins a new Depth from this
	// one.
	void heard(uint64_t p_tick) { newest = std::max(newest, p_tick); }

	// The state of a person came, newer than the one that the viewer had of them. The first of a person does not count,
	// since it is as old as they stand still.
	void came(uint64_t p_tick) {
		double late = (double)(newest - std::min(newest, p_tick));
		if (late < BEHIND_LEAST) {
			wanted = std::max(BEHIND_LEAST, wanted - BEHIND_SHRINKS);
		} else {
			// A change shows a tick before its own, and the curve bends towards it half a tick earlier.
			wanted = std::max(wanted, std::min(late + 2, BEHIND_MOST));
		}
	}

	double advance(double p_ticks) {
		double most = BEHIND_CHANGES * p_ticks;
		behind += std::clamp(wanted - behind, -most, most);
		return behind;
	}

private:
	uint64_t newest = 0;
	double wanted = BEHIND_LEAST;
	double behind = BEHIND_LEAST;
};

} // namespace netphys::drawing

#endif // FDBSERVER_NETPHYS_PEOPLE_DRAWING_H

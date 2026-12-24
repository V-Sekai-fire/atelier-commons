/*
 * party_schedule.h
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

// Where the party is in each period: a seeded schedule that no build can tune. It is a pure function of the seed,
// the period's index and the point before, in integers only, so that the authority and a client compute the same
// point bit for bit. layers/vsekaiCommons/design/party_vectors.json holds its cases.
//
// The party is a point on the ground plane, (x, z) in micrometres. At period 0 it is at the origin. At each
// later period it jumps `max_jump` in one of sixteen directions, a sixteenth of a turn apart, chosen by the
// low four bits of the period's draw. The draw of period p is the p-th output of splitmix64 from the seed. The
// point is then reflected, axis by axis, into the square of half side `region_half - margin` about the origin.
#ifndef FDBSERVER_ISLANDAUTHORITY_PARTY_SCHEDULE_H
#define FDBSERVER_ISLANDAUTHORITY_PARTY_SCHEDULE_H

#include <cstdint>

namespace party_schedule {

// The numbers of core.json `event`, in micrometres, and the half side of the reachable region, which that
// document does not give: the world the Morton codes cover is 1000 m either side of the origin.
constexpr int64_t MAX_JUMP_UM = 500000000;
constexpr int64_t RADIUS_UM = 50000000;
constexpr int64_t MARGIN_UM = 100000000;
constexpr int64_t REGION_HALF_UM = 1000000000;

struct Point {
	int64_t x = 0;
	int64_t z = 0;
	bool operator==(Point const&) const = default;
};

// The p-th output of splitmix64 seeded with p_seed, p counted from 1.
constexpr uint64_t draw(uint64_t p_seed, uint64_t p_period) {
	uint64_t mixed = p_seed + p_period * 0x9e3779b97f4a7c15ull;
	mixed = (mixed ^ (mixed >> 30)) * 0xbf58476d1ce4e5b9ull;
	mixed = (mixed ^ (mixed >> 27)) * 0x94d049bb133111ebull;
	return mixed ^ (mixed >> 31);
}

// The sixteen directions, as the cosine and the sine of k sixteenths of a turn in millionths, rounded to the
// nearest. They are written out so that no implementation computes them.
constexpr int64_t DIRECTION_X[16] = { 1000000,  923880,  707107,  382683,  0, -382683, -707107, -923880,
	                                  -1000000, -923880, -707107, -382683, 0, 382683,  707107,  923880 };
constexpr int64_t DIRECTION_Z[16] = { 0, 382683,  707107,  923880,  1000000,  923880,  707107,  382683,
	                                  0, -382683, -707107, -923880, -1000000, -923880, -707107, -382683 };

// A coordinate folded back into [-p_limit, p_limit], as a ball is by two walls.
constexpr int64_t reflect(int64_t p_value, int64_t p_limit) {
	while (p_value > p_limit || p_value < -p_limit) {
		p_value = p_value > p_limit ? 2 * p_limit - p_value : -2 * p_limit - p_value;
	}
	return p_value;
}

// The point of period p_period, from the point of the period before. Division truncates toward zero.
constexpr Point next_point(uint64_t p_seed,
                           uint64_t p_period,
                           Point p_previous,
                           int64_t p_max_jump,
                           int64_t p_region_half,
                           int64_t p_margin) {
	uint64_t direction = draw(p_seed, p_period) & 15;
	int64_t limit = p_region_half - p_margin;
	Point next;
	next.x = reflect(p_previous.x + p_max_jump * DIRECTION_X[direction] / 1000000, limit);
	next.z = reflect(p_previous.z + p_max_jump * DIRECTION_Z[direction] / 1000000, limit);
	return next;
}

// The point of a period from the start, by every period before it.
constexpr Point point_of_period(uint64_t p_seed,
                                uint64_t p_period,
                                int64_t p_max_jump,
                                int64_t p_region_half,
                                int64_t p_margin) {
	Point point;
	for (uint64_t period = 1; period <= p_period; period++) {
		point = next_point(p_seed, period, point, p_max_jump, p_region_half, p_margin);
	}
	return point;
}

} // namespace party_schedule

#endif

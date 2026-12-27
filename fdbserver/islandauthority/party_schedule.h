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
// point bit for bit. It is the rule stated at the head of client/cube_sandbox/party_schedule.gd, and
// layers/vsekaiCommons/design/party_vectors.json holds the cases both sides agree with.
//
//   draw(seed, k)    the k-th output of splitmix64 started at seed, k from 0, with its lowest bit dropped
//   point 0          x and z each -bound + draw % (2 * bound + 1): draws 0 and 1
//   point n, n >= 1  the point before it, moved `jump` along (dx, dz), then reflected into the bound;
//                    dx = draw(2n) % 65536 - 32768, dz = draw(2n + 1) % 65536 - 32768, and (1, 0) when both are 0;
//                    each component is sign * (|d| * jump * 1024) / isqrt((dx * dx + dz * dz) << 20), the divisions
//                    rounding down
//   reflection       per axis, while past +bound: 2 * bound - v; while past -bound: -2 * bound - v
//   bound            the half side of the reachable region less the margin
// The party stands on the ground plane, (x, z) in micrometres.
#ifndef FDBSERVER_ISLANDAUTHORITY_PARTY_SCHEDULE_H
#define FDBSERVER_ISLANDAUTHORITY_PARTY_SCHEDULE_H

#include <cstdint>

namespace party_schedule {

// The numbers of core.json `event`, in micrometres, and the half side of the reachable region, which that
// document does not give: both sides take 1000 m.
constexpr int64_t MAX_JUMP_UM = 500000000;
constexpr int64_t RADIUS_UM = 50000000;
constexpr int64_t MARGIN_UM = 100000000;
constexpr int64_t REGION_HALF_UM = 1000000000;
constexpr int64_t BOUND_UM = REGION_HALF_UM - MARGIN_UM;

struct Point {
	int64_t x = 0;
	int64_t z = 0;
	bool operator==(Point const&) const = default;
};

// The k-th output of splitmix64 started at p_seed, k from 0.
constexpr uint64_t splitmix64(uint64_t p_seed, uint64_t p_index) {
	uint64_t mixed = p_seed + (p_index + 1) * 0x9e3779b97f4a7c15ull;
	mixed = (mixed ^ (mixed >> 30)) * 0xbf58476d1ce4e5b9ull;
	mixed = (mixed ^ (mixed >> 27)) * 0x94d049bb133111ebull;
	return mixed ^ (mixed >> 31);
}

// That output with its lowest bit dropped: 63 bits, never negative.
constexpr int64_t draw(uint64_t p_seed, uint64_t p_index) {
	return (int64_t)(splitmix64(p_seed, p_index) >> 1);
}

// The largest integer whose square is not more than p_value.
constexpr int64_t integer_square_root(int64_t p_value) {
	int64_t low = 0;
	int64_t high = 3037000499; // the root of the largest int64
	while (low < high) {
		int64_t middle = low + (high - low + 1) / 2;
		if (middle * middle <= p_value) {
			low = middle;
		} else {
			high = middle - 1;
		}
	}
	return low;
}

constexpr int64_t reflected(int64_t p_value, int64_t p_bound) {
	while (p_value > p_bound || p_value < -p_bound) {
		p_value = p_value > p_bound ? 2 * p_bound - p_value : -2 * p_bound - p_value;
	}
	return p_value;
}

// The jump of period p_period (1 or later), before reflection.
constexpr Point jump(uint64_t p_seed, uint64_t p_period, int64_t p_jump) {
	int64_t dx = draw(p_seed, 2 * p_period) % 65536 - 32768;
	int64_t dz = draw(p_seed, 2 * p_period + 1) % 65536 - 32768;
	if (dx == 0 && dz == 0) {
		dx = 1;
	}
	int64_t length = integer_square_root((dx * dx + dz * dz) << 20);
	int64_t magnitude_x = dx < 0 ? -dx : dx;
	int64_t magnitude_z = dz < 0 ? -dz : dz;
	Point by;
	by.x = (dx < 0 ? -1 : (dx > 0 ? 1 : 0)) * ((magnitude_x * p_jump * 1024) / length);
	by.z = (dz < 0 ? -1 : (dz > 0 ? 1 : 0)) * ((magnitude_z * p_jump * 1024) / length);
	return by;
}

// The point of period p_period from the point of the period before it, which is not read for period 0.
// `p_reflects` is true but in a planted control.
constexpr Point step(uint64_t p_seed,
                     uint64_t p_period,
                     Point p_previous,
                     int64_t p_jump,
                     int64_t p_bound,
                     bool p_reflects = true) {
	if (p_period == 0) {
		return Point{ draw(p_seed, 0) % (2 * p_bound + 1) - p_bound, draw(p_seed, 1) % (2 * p_bound + 1) - p_bound };
	}
	Point by = jump(p_seed, p_period, p_jump);
	if (!p_reflects) {
		return Point{ p_previous.x + by.x, p_previous.z + by.z };
	}
	return Point{ reflected(p_previous.x + by.x, p_bound), reflected(p_previous.z + by.z, p_bound) };
}

// The point of a period with core.json's numbers, stepping from period 0.
constexpr Point point_of_period(uint64_t p_seed, uint64_t p_period) {
	Point point = step(p_seed, 0, Point{}, 0, BOUND_UM);
	for (uint64_t period = 1; period <= p_period; period++) {
		point = step(p_seed, period, point, MAX_JUMP_UM, BOUND_UM);
	}
	return point;
}

} // namespace party_schedule

#endif

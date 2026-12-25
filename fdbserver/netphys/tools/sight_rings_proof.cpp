/*
 * sight_rings_proof.cpp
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

// What a viewer is sent of everything there is (sight_rings.h), judged by the words of presence.md: nobody and nothing
// is ever missing, the nearer the sooner. The distances and the bands are worked out here, in 128 bits. Every rule has
// a planted control that the same judge must fail. Header-only; no clock.

#include "fdbserver/netphys/sight_rings.h"

#include <array>
#include <cstdio>
#include <functional>
#include <map>
#include <random>
#include <set>
#include <string>
#include <vector>

namespace {

using netphys::sight::Kind;
using netphys::sight::Sight;
using netphys::sight::Thing;
using netphys::vischeck::Point;

constexpr int64_t METRE = 1000000;
constexpr uint32_t PEOPLE = 80;
constexpr uint32_t CUBES = 80;
constexpr uint64_t STEPS = 6000;

struct Moving {
	Thing thing;
	Point place = {};
	Point speed = {};
	bool present = true;
};

// What the planted controls do to an answer: whether it is still sent.
struct Asked {
	Thing thing;
	std::optional<uint32_t> ring;
	uint64_t step = 0;
};
using Plant = std::function<bool(Asked const&)>;

bool within(Point const& p_one, Point const& p_other, int64_t p_metres) {
	__int128 x = (__int128)p_one.x - p_other.x;
	__int128 y = (__int128)p_one.y - p_other.y;
	__int128 z = (__int128)p_one.z - p_other.z;
	__int128 reaches = (__int128)p_metres * METRE;
	return x * x + y * y + z * z <= reaches * reaches;
}

// presence.md: each step within 50 m, kept to 52; every 2nd within 200 m, kept to 208; every 8th beyond.
uint64_t owed_every(Point const& p_viewer, Point const& p_place, uint64_t p_before) {
	if (within(p_viewer, p_place, p_before == 1 ? 52 : 50)) {
		return 1;
	}
	return within(p_viewer, p_place, p_before == 1 || p_before == 2 ? 208 : 200) ? 2 : 8;
}

struct Judged {
	std::set<std::string> problems;
	uint64_t planted = 0; // answers that a control changed
	uint64_t sent = 0;
	uint64_t changes_of_ring = 0;
};

Judged judge(uint32_t p_seed, Plant const& p_plant, bool p_forgets) {
	Judged judged;
	std::mt19937 random(p_seed);
	std::function<int64_t(int64_t)> up_to = [&random](int64_t p_most) {
		return (int64_t)(random() % (uint32_t)(2 * p_most + 1)) - p_most;
	};
	std::vector<Moving> world;
	for (uint32_t index = 0; index < PEOPLE + CUBES; index++) {
		Moving moving;
		moving.thing = index < PEOPLE ? Thing{ Kind::person, 0, index + 1 } : Thing{ Kind::cube, 7, index + 1 };
		// A quarter each, eight by eight: near, about 50 m, about 200 m, and as far as the frame reaches.
		int64_t distance = std::vector<int64_t>{ 20, 51, 204, 9000000000000 }[(index / 8) % 4] * METRE;
		moving.place = Point{ index % 2 == 0 ? distance : -distance, up_to(1000000), up_to(1000000) };
		world.push_back(moving);
	}
	struct Owed {
		uint64_t every = 0; // 0: never sent
		uint64_t sent_at = 0;
		uint64_t unsent_since = 0; // of a cube: the step of the first change that was not sent; 0: none
		uint64_t ring_since = 0;
		uint64_t sent_in_ring = 0;
		Point said = {};
	};
	std::map<Thing, Owed> owed;
	Sight<std::array<int64_t, 3>> sight;
	Point viewer = {};
	uint64_t before = 0;
	for (uint64_t step = 1; step <= STEPS; step += random() % 50 == 0 ? 2 : 1) {
		bool nowhere = step < 20;
		std::vector<Point> stands;
		if (!nowhere) {
			stands.push_back(viewer);
		}
		std::map<uint64_t, uint32_t> sent_beyond; // by how often it is owed, on this step
		std::map<uint64_t, uint32_t> beyond;
		for (Moving& moving : world) {
			// It drifts for a while and rests for a while; what is far away moves as others do.
			if (random() % 200 == 0) {
				moving.speed = random() % 2 == 0 ? Point{} : Point{ up_to(120000), 0, up_to(120000) };
			}
			moving.place.x += moving.speed.x;
			moving.place.z += moving.speed.z;
			Owed& thing = owed[moving.thing];
			if (p_forgets) {
				sight.gone(moving.thing); // planted: what was sent before is not remembered
				judged.planted++;
			}
			std::optional<uint32_t> ring = sight.look(
			    stands, moving.thing, moving.place, { moving.place.x, moving.place.y, moving.place.z }, step);
			if (!p_plant(Asked{ moving.thing, ring, step })) {
				judged.planted += ring.has_value() ? 1 : 0;
				ring = std::nullopt;
			}
			if (nowhere) {
				if (ring.has_value()) {
					judged.problems.insert("a viewer who stands nowhere is sent something");
				}
				continue;
			}
			uint64_t every = owed_every(viewer, moving.place, thing.every);
			bool nearer = thing.every == 0 || every < thing.every;
			if (every != thing.every) {
				judged.changes_of_ring += thing.every != 0 ? 1 : 0;
				thing.ring_since = step;
				thing.sent_in_ring = 0;
			}
			thing.every = every;
			bool cube = moving.thing.kind == Kind::cube;
			bool changed = !(thing.said.x == moving.place.x && thing.said.z == moving.place.z) || thing.sent_at == 0;
			if (cube && changed && thing.unsent_since == 0) {
				thing.unsent_since = step;
			}
			uint64_t skipped = step - before - 1;
			if (ring.has_value()) {
				thing.sent_at = step;
				thing.said = moving.place;
				thing.unsent_since = 0;
				thing.sent_in_ring++;
				judged.sent++;
			} else {
				if (every == 1 || nearer) {
					judged.problems.insert("something near, or come nearer, is not sent at once");
				}
				if (cube ? thing.unsent_since != 0 && step - thing.unsent_since >= every + skipped
				         : step - thing.sent_at >= every + skipped) {
					judged.problems.insert("something is sent more seldom than its ring's rate");
				}
				if (step - thing.sent_at > 512 + skipped) {
					judged.problems.insert("a cube at rest is not told again");
				}
			}
			if (every > 1) {
				beyond[every]++;
				sent_beyond[every] += ring.has_value() ? 1 : 0;
				if (thing.sent_in_ring > (step - thing.ring_since) / every + 2) {
					judged.problems.insert("something is sent more often than its ring's rate");
				}
			}
		}
		if (step > 100 && sent_beyond[8] > (step - before) * (beyond[8] / 8 + 6)) {
			judged.problems.insert("a ring is sent all at once");
		}
		before = step;
	}
	return judged;
}

} // namespace

int main() {
	bool passed = true;
	Plant nothing = [](Asked const&) { return true; };
	for (uint32_t seed = 1; seed <= 20; seed++) {
		Judged judged = judge(seed, nothing, false);
		for (std::string const& problem : judged.problems) {
			std::printf("sight_rings_proof: seed %u: %s\n", seed, problem.c_str());
		}
		passed = passed && judged.problems.empty() && judged.sent > 0 && judged.changes_of_ring > 100;
		if (seed == 1) {
			std::printf("sight_rings_proof: seed 1: %llu sent, %llu changes of ring\n",
			            (unsigned long long)judged.sent,
			            (unsigned long long)judged.changes_of_ring);
		}
	}
	struct Control {
		const char* name;
		Plant plant;
		bool forgets;
		const char* must_say;
	};
	const char* seldom = "something is sent more seldom than its ring's rate";
	const Control controls[] = {
		{ "nothing is sent past 52 m", [](Asked const& p_asked) { return p_asked.ring == 0; }, false, seldom },
		{ "ring 1 is left out", [](Asked const& p_asked) { return p_asked.ring != 1; }, false, seldom },
		{ "ring 2 is left out", [](Asked const& p_asked) { return p_asked.ring != 2; }, false, seldom },
		{ "the last numbers are starved",
		  [](Asked const& p_asked) { return p_asked.ring == 0 || p_asked.thing.number % PEOPLE != 0; },
		  false,
		  seldom },
		{ "everybody's turn is the same step",
		  [](Asked const& p_asked) { return p_asked.ring != 2 || p_asked.step % 8 == 0; },
		  false,
		  seldom },
		{ "what was sent is forgotten", nothing, true, "something is sent more often than its ring's rate" },
	};
	for (Control const& control : controls) {
		Judged judged = judge(1, control.plant, control.forgets);
		bool caught = judged.problems.contains(control.must_say) && judged.planted > 0;
		std::printf("sight_rings_proof: %s  %s: %llu effects\n",
		            caught ? "caught" : "NOT CAUGHT",
		            control.name,
		            (unsigned long long)judged.planted);
		passed = passed && caught;
	}
	std::printf("sight_rings_proof: %s\n", passed ? "PASS" : "FAIL");
	return passed ? 0 : 1;
}

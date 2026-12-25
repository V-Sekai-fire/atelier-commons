/*
 * island_sight_judge.h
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

// The oracle of sight across islands, written from presence.md, "What every player sees": everybody and every cube is
// shown to every viewer, however far, whichever island has them, and what is farther is only told more seldom. The
// distances, the rings and the gaps are worked out here from the islands' own records of where everything was, and from
// what each viewer was told in each tick. A viewer believes that a person goes on as they were last told to go, and
// that a cube is where it was last told to be. What is judged is how long a viewer may believe in a place that is not
// the true one, and not how many packets it is sent. Nothing of it is taken from the code that decides what is sent.
#ifndef FDBSERVER_WORKLOADS_ISLAND_SIGHT_JUDGE_H
#define FDBSERVER_WORKLOADS_ISLAND_SIGHT_JUDGE_H

#include "fdbserver/islandauthority/island_relay.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <limits>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <tuple>
#include <utility>
#include <vector>

namespace island_sight {

using island_authority::Observations;
using island_authority::SightOfTick;
using island_authority::TickPositions;
using island_authority::ToldOf;

// What was going on while the viewers were judged.
struct Asked {
	double from = 0; // before this not everybody was there
	double until = std::numeric_limits<double>::max();
	std::map<uint32_t, int> crossings; // by player: how often they went from one island to another
};

struct Verdict {
	std::map<std::string, uint64_t> misses; // by what was wrong
	std::string first;
	uint64_t told = 0;
	// By ring: how often a thing of the viewer's own island, and of another, was told, and the longest gap in ticks.
	std::array<uint64_t, 3> told_here = {};
	std::array<uint64_t, 3> told_across = {};
	std::array<uint64_t, 3> gap_here = {};
	std::array<uint64_t, 3> gap_across = {};
	std::map<uint32_t, double> gap_of_person; // the longest any viewer went without word of them, in seconds
	double crossed_wrong_by = 0; // metres: the furthest that a person who changed island was off their line
	double believed_wrong_by = 0; // metres: the furthest that a person of whom a viewer had been told was from there
	uint64_t said_to_have_left = 0;
	uint64_t changes_of_ring = 0;
	uint64_t changes_of_island = 0;
	// Waits that were too long because the island that has the thing stood, or had no holder. They are real gaps to the
	// viewer, and no fault of what is sent when.
	uint64_t gaps_of_a_standing_island = 0;

	void miss(std::string const& p_what,
	          SightOfTick const& p_sight,
	          bool p_person,
	          uint32_t p_number,
	          double p_metres) {
		if (misses[p_what]++ == 0) {
			char text[400];
			std::snprintf(text,
			              sizeof text,
			              "%s: viewer %u of island %u at its tick %llu, %s %u at %.1f m; ",
			              p_what.c_str(),
			              p_sight.player,
			              p_sight.zone,
			              (unsigned long long)p_sight.tick,
			              p_person ? "player" : "cube",
			              p_number,
			              p_metres);
			first += text;
		}
	}
	bool good() const { return misses.empty(); }
	void print(const char* p_of) const {
		std::printf(
		    "%s: sight: %llu told; in halo 0, ring 1 and beyond: %llu %llu %llu of the viewer's island, longest "
		    "gaps %llu %llu %llu ticks; %llu %llu %llu of other islands, longest gaps %llu %llu %llu; %llu changes "
		    "of ring, %llu of island, %llu told that somebody left, a person at most %.2f m from where they were "
		    "believed, and %.3f m off their line "
		    "at a crossing; %llu gaps while the other "
		    "island stood\n",
		    p_of,
		    (unsigned long long)told,
		    (unsigned long long)told_here[0],
		    (unsigned long long)told_here[1],
		    (unsigned long long)told_here[2],
		    (unsigned long long)gap_here[0],
		    (unsigned long long)gap_here[1],
		    (unsigned long long)gap_here[2],
		    (unsigned long long)told_across[0],
		    (unsigned long long)told_across[1],
		    (unsigned long long)told_across[2],
		    (unsigned long long)gap_across[0],
		    (unsigned long long)gap_across[1],
		    (unsigned long long)gap_across[2],
		    (unsigned long long)changes_of_ring,
		    (unsigned long long)changes_of_island,
		    (unsigned long long)said_to_have_left,
		    believed_wrong_by,
		    crossed_wrong_by,
		    (unsigned long long)gaps_of_a_standing_island);
		for (std::pair<const std::string, uint64_t> const& miss : misses) {
			std::printf("%s: sight: %llu times %s\n", p_of, (unsigned long long)miss.second, miss.first.c_str());
		}
		if (!first.empty()) {
			std::printf("%s: sight: the first of each: %s\n", p_of, first.c_str());
		}
	}
};

using Position = std::array<int64_t, 3>;

inline double metres_between(Position const& p_one, Position const& p_other) {
	long double squares = 0;
	for (size_t axis = 0; axis < 3; axis++) {
		long double along = ((long double)p_one[axis] - (long double)p_other[axis]) / 1e6L;
		squares += along * along;
	}
	return (double)std::sqrt(squares);
}

// Halo 0 to 50 m and halo 1 to 200 m; one that was in it is kept 2 m, and 8 m, longer.
inline size_t ring_at(double p_metres, std::optional<size_t> p_before) {
	if (p_metres <= (p_before == 0 ? 52.0 : 50.0)) {
		return 0;
	}
	return p_metres <= (p_before.has_value() && *p_before <= 1 ? 208.0 : 200.0) ? 1 : 2;
}

// Told every tick, every 2nd and every 8th: so long may a viewer be wrong. What another island has comes by way of its
// holder, and may take as long again and a tick or two on the way.
constexpr std::array<uint64_t, 3> TICKS_HERE = { 1, 2, 8 };
constexpr std::array<uint64_t, 3> TICKS_ACROSS = { 4, 8, 16 };
// A cube that rests is where it was last told to be. It is told again all the same, because a datagram can be lost.
constexpr uint64_t TICKS_AT_REST = 512;
// A person is told of again within a second though they go on as they went, and may be a ring's wait late.
constexpr uint64_t LEAVING_SAID_WITHIN_TICKS = 16;
constexpr uint64_t TICKS_AS_THEY_WENT = 32 + 2 * TICKS_ACROSS[2];
// 4 m/s is an eighth of a metre in a tick.
constexpr double METRES_A_TICK = 0.125;
// What a person who goes from one island to another may be off the line they walked. Whoever goes straight on: a step,
// because the clocks of two islands are known to each other to within a tick, and a little for rounding. Whoever turns
// as they go over: a step along each of the two ways.
constexpr double METRES_AT_A_CROSSING = 0.15;
constexpr double METRES_AT_A_CROSSING_WITH_A_TURN = 0.25;
// Whatever else happens, nobody is seen to jump further than they can have walked, by this.
constexpr double METRES_AT_ONCE = 2.0;

// How far a person is from where a viewer believes them, some ticks after they were told of. A velocity code of 32767
// is a metre in a tick.
inline double metres_off_the_line(ToldOf const& p_told, double p_ticks, Position const& p_true) {
	long double squares = 0;
	for (size_t axis = 0; axis < 3; axis++) {
		long double walked = (long double)p_told.velocity[axis] / 32767.0L * (long double)p_ticks;
		long double along = ((long double)p_true[axis] - (long double)p_told.position[axis]) / 1e6L - walked;
		squares += along * along;
	}
	return (double)std::sqrt(squares);
}
inline double metres_from_belief(ToldOf const& p_told, uint64_t p_tick, Position const& p_true) {
	return metres_off_the_line(p_told, (double)p_tick - (double)p_told.tick, p_true);
}
constexpr double METRES_THAT_ARE_ROUNDING = 0.001;

inline Verdict judge(Observations const& p_observed, Asked const& p_asked) {
	Verdict verdict;
	std::map<uint32_t, std::vector<const TickPositions*>> ticks_of; // by zone, in the order they were delivered
	std::map<std::pair<uint32_t, uint64_t>, std::vector<const TickPositions*>> at_tick;
	std::map<std::tuple<uint32_t, uint64_t, uint64_t>, const TickPositions*> by_epoch;
	for (TickPositions const& positions : p_observed.positions) {
		ticks_of[positions.zone].push_back(&positions);
		at_tick[{ positions.zone, positions.tick }].push_back(&positions);
		by_epoch[{ positions.zone, positions.epoch, positions.tick }] = &positions;
	}
	struct Known {
		std::optional<size_t> ring;
		uint64_t since = 0; // the viewer's tick when it came to be there for them, or was last believed where it is
		double since_at = 0;
		size_t since_theirs = 0; // how many ticks the island that has it had delivered then
		uint64_t ring_since = 0;
		uint64_t told_in_ring = 0;
		bool told = false;
		uint64_t told_at = 0; // the viewer's tick
		double told_seconds = 0;
		ToldOf last;
		int changes_of_island = 0;
	};
	using Thing = std::tuple<bool, uint32_t, uint32_t>; // a person, 0, the player; or a cube, its zone, its gid
	struct Viewer {
		uint64_t owner = 0;
		uint64_t epoch = 0;
		std::map<Thing, Known> known;
		std::map<uint32_t, uint64_t> gone_since; // by player: the viewer's tick
	};
	std::map<std::string, Viewer> viewers;
	std::map<uint32_t, size_t> next_of; // by zone: how many of its ticks were delivered by the moment that is judged
	for (SightOfTick const& sight : p_observed.sights) {
		if (sight.at < p_asked.from || sight.at > p_asked.until) {
			continue;
		}
		Viewer& viewer = viewers[sight.viewer];
		if (viewer.owner != sight.owner || viewer.epoch != sight.epoch) {
			viewer = Viewer{ sight.owner, sight.epoch, {}, {} };
		}
		// Everything there is at this moment, with where it is: this island at this tick, and each other at the newest
		// it had delivered. A person whom two islands have is taken where this island has them.
		struct There {
			Position place = {};
			bool own = false; // of the viewer's island
			uint32_t zone = 0;
			uint64_t tick = 0; // of that island
		};
		std::map<Thing, There> there_is;
		std::optional<Position> stands;
		for (std::pair<const uint32_t, std::vector<const TickPositions*>> const& island : ticks_of) {
			const TickPositions* newest = nullptr;
			bool own = island.first == sight.zone;
			if (own) {
				std::map<std::tuple<uint32_t, uint64_t, uint64_t>, const TickPositions*>::const_iterator found =
				    by_epoch.find({ sight.zone, sight.epoch, sight.tick });
				newest = found == by_epoch.end() ? nullptr : found->second;
			} else {
				size_t& next = next_of[island.first];
				while (next < island.second.size() && island.second[next]->at <= sight.at) {
					next++;
				}
				newest = next == 0 ? nullptr : island.second[next - 1];
			}
			if (newest == nullptr) {
				continue;
			}
			for (std::pair<uint32_t, netphys::player::Place> const& person : newest->people) {
				There& there = there_is[Thing{ true, 0, person.first }];
				if (own || !there.own) {
					there = There{ person.second, own, island.first, newest->tick };
				}
				if (own && person.first == sight.player) {
					stands = person.second;
				}
			}
			for (island_authority::CubeSeen const& cube : newest->cubes) {
				there_is[Thing{ false, island.first, cube.gid }] =
				    There{ { cube.position[0], cube.position[1], cube.position[2] }, own, island.first, newest->tick };
			}
		}
		if (!stands.has_value() && sight.player != 0) {
			// Who is no person stands at the lowest of the cubes they hold.
			std::map<std::tuple<uint32_t, uint64_t, uint64_t>, const TickPositions*>::const_iterator found =
			    by_epoch.find({ sight.zone, sight.epoch, sight.tick });
			if (found != by_epoch.end()) {
				for (island_authority::CubeSeen const& cube : found->second->cubes) {
					if (cube.controller == sight.player) {
						stands = Position{ cube.position[0], cube.position[1], cube.position[2] };
						break;
					}
				}
			}
		}
		if (!stands.has_value()) {
			if (!sight.told.empty()) {
				verdict.miss("a viewer who stands nowhere was told something",
				             sight,
				             sight.told.front().person,
				             sight.told.front().number,
				             0);
			}
			viewer.known.clear();
			continue;
		}
		std::map<Thing, const ToldOf*> told_now;
		for (ToldOf const& told : sight.told) {
			Thing thing{ told.person, told.person ? 0 : told.zone, told.number };
			double metres = metres_between(*stands, told.position);
			if (told.left) {
				verdict.said_to_have_left++;
				if (there_is.contains(thing)) {
					verdict.miss("one who is there was said to have left", sight, true, told.number, metres);
				}
				viewer.known.erase(thing);
				continue;
			}
			verdict.told++;
			if (!told_now.emplace(thing, &told).second) {
				verdict.miss("one was told of twice in a tick", sight, told.person, told.number, metres);
			}
			bool true_there = false;
			for (const TickPositions* positions : at_tick[{ told.zone, told.tick }]) {
				if (told.person) {
					for (std::pair<uint32_t, netphys::player::Place> const& person : positions->people) {
						true_there = true_there || (person.first == told.number && person.second == told.position);
					}
				} else {
					for (island_authority::CubeSeen const& cube : positions->cubes) {
						true_there = true_there ||
						             (cube.gid == told.number && cube.position[0] == told.position[0] &&
						              cube.position[1] == told.position[1] && cube.position[2] == told.position[2]);
					}
				}
			}
			// The rows that a new holder found may be of a tick from before the record began.
			std::vector<const TickPositions*> const& recorded = ticks_of[told.zone];
			// A person of another island is stepped on by this one's holder. How wrong that may be is asked below.
			bool stepped_here = told.person && told.zone != sight.zone;
			if (!true_there && !stepped_here && !recorded.empty() && told.tick >= recorded.front()->tick) {
				verdict.miss("one was told of where it was not", sight, told.person, told.number, metres);
			}
			if (told.parts != 0 && metres > 53.0) {
				verdict.miss("the parts of somebody past 52 m were sent", sight, told.person, told.number, metres);
			}
			Known& known = viewer.known[thing];
			if (told.person && known.told) {
				if (known.last.zone != told.zone) {
					verdict.changes_of_island++;
					std::map<uint32_t, int>::const_iterator crossings = p_asked.crossings.find(told.number);
					known.changes_of_island++;
					std::vector<const TickPositions*> const& left = at_tick[{ known.last.zone, known.last.tick }];
					std::vector<const TickPositions*> const& entered = at_tick[{ told.zone, told.tick }];
					if (!left.empty() && !entered.empty()) {
						double ticks = (entered.back()->at - left.back()->at) / island_authority::TICK_SECONDS;
						double wrong_by = metres_off_the_line(known.last, ticks, told.position);
						verdict.crossed_wrong_by = std::max(verdict.crossed_wrong_by, wrong_by);
						bool turned = known.last.velocity != told.velocity;
						if (wrong_by > (turned ? METRES_AT_A_CROSSING_WITH_A_TURN : METRES_AT_A_CROSSING)) {
							verdict.miss("a person jumped as they went over", sight, true, told.number, metres);
						}
					}
					if (crossings == p_asked.crossings.end() || known.changes_of_island > crossings->second) {
						verdict.miss("one was told of by two islands by turns", sight, true, told.number, metres);
					}
				} else if (told.tick < known.last.tick) {
					verdict.miss("a person was told of at an older tick than before", sight, true, told.number, metres);
				}
				double walked = (double)(sight.tick - known.told_at) * METRES_A_TICK;
				if (metres_between(known.last.position, told.position) > walked + METRES_AT_ONCE) {
					verdict.miss("a person jumped", sight, true, told.number, metres);
				}
			}
		}
		for (std::pair<const Thing, There> const& entry : there_is) {
			bool person = std::get<0>(entry.first);
			uint32_t number = std::get<2>(entry.first);
			bool own = entry.second.own;
			size_t theirs = own ? 0 : next_of[entry.second.zone];
			double metres = metres_between(*stands, entry.second.place);
			std::map<Thing, const ToldOf*>::const_iterator told = told_now.find(entry.first);
			bool is_new = !viewer.known.contains(entry.first);
			Known& known = viewer.known[entry.first];
			if (is_new) {
				known.since = sight.tick;
				known.since_at = sight.at;
				known.since_theirs = theirs;
				known.told_at = sight.tick;
				known.told_seconds = sight.at;
			}
			if (told != told_now.end()) {
				if (person && number != sight.player) {
					double& longest = verdict.gap_of_person[number];
					longest = std::max(longest, sight.at - known.told_seconds);
				}
				known.told = true;
				known.told_at = sight.tick;
				known.told_seconds = sight.at;
				known.last = *told->second;
			}
			std::optional<size_t> before = known.ring;
			size_t ring = ring_at(metres, before);
			if (before != ring) {
				verdict.changes_of_ring += before.has_value() ? 1 : 0;
				known.ring_since = sight.tick;
				known.told_in_ring = 0;
			}
			known.ring = ring;
			bool believed = known.told && !person && known.last.position == entry.second.place;
			if (known.told && person && known.last.zone == entry.second.zone) {
				double wrong_by = metres_from_belief(known.last, entry.second.tick, entry.second.place);
				believed = wrong_by <= METRES_THAT_ARE_ROUNDING;
				verdict.believed_wrong_by = std::max(verdict.believed_wrong_by, wrong_by);
			}
			if (believed) {
				known.since = sight.tick;
				known.since_at = sight.at;
				known.since_theirs = theirs;
				if (sight.tick - known.told_at > (person ? TICKS_AS_THEY_WENT : TICKS_AT_REST)) {
					verdict.miss("one who went on as before was not told of again", sight, person, number, metres);
					known.told_at = sight.tick;
				}
			}
			uint64_t gap = sight.tick - known.since;
			uint64_t& longest = (own ? verdict.gap_here : verdict.gap_across)[ring];
			longest = std::max(longest, gap);
			// The ring that it was in is that of the wait so far, unless it came nearer in this island.
			size_t slower = own ? ring : std::max(ring, before.value_or(ring));
			uint64_t most = (own ? TICKS_HERE : TICKS_ACROSS)[slower];
			if (own && before.has_value() && ring > *before) {
				most = TICKS_HERE[ring];
			}
			bool late = !believed && gap >= most;
			bool at_once = own && (is_new || (before.has_value() && ring < *before));
			if (late || (at_once && !believed)) {
				const char* ring_name = ring == 0 ? "in halo 0" : ring == 1 ? "in ring 1" : "past ring 1";
				if (!own && theirs - known.since_theirs < most) {
					verdict.gaps_of_a_standing_island++;
				} else {
					verdict.miss(std::string("one ") + ring_name + (own ? "" : " of another island") +
					                 " was believed too long where it was not",
					             sight,
					             person,
					             number,
					             metres);
				}
				known.since = sight.tick; // the next is counted from here
				known.since_at = sight.at;
				known.since_theirs = theirs;
			}
			if (told == told_now.end()) {
				continue;
			}
			known.told_in_ring++;
			uint64_t every = TICKS_HERE[ring];
			if (!person && ring > 0 && known.told_in_ring > (sight.tick - known.ring_since) / every + 3) {
				verdict.miss("one was told of more often than its ring asks for", sight, person, number, metres);
			}
			(own ? verdict.told_here : verdict.told_across)[ring]++;
		}
		for (std::pair<const Thing, Known>& entry : viewer.known) {
			uint32_t number = std::get<2>(entry.first);
			if (!std::get<0>(entry.first)) {
				continue;
			}
			if (there_is.contains(entry.first)) {
				viewer.gone_since.erase(number);
				continue;
			}
			uint64_t since = viewer.gone_since.emplace(number, sight.tick).first->second;
			if (entry.second.told && sight.tick == since + LEAVING_SAID_WITHIN_TICKS) {
				verdict.miss("one left and the viewer was not told", sight, true, number, 0);
			}
		}
		// What is there no longer is forgotten, when it is a cube. A person may be on the way from one island to
		// another.
		std::erase_if(viewer.known, [&there_is](std::pair<const Thing, Known> const& p_known) {
			return !std::get<0>(p_known.first) && !there_is.contains(p_known.first);
		});
	}
	return verdict;
}

} // namespace island_sight

#endif

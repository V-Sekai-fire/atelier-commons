/*
 * featuring.h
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

// Where the party goes: a pure function of the committed rows and the seed, in integers only, so that the authority and
// a client pick the same build. The rule is stated at the head of gates/scripts/featured_vectors.py, which writes the
// cases in layers/vsekaiCommons/design/featured_vectors.json that this, the client's featuring.gd and that program
// agree on. Every number is a first guess.
#ifndef FDBSERVER_ISLANDAUTHORITY_FEATURING_H
#define FDBSERVER_ISLANDAUTHORITY_FEATURING_H

#include "fdbserver/islandauthority/party_schedule.h"

#include <algorithm>
#include <cstdint>
#include <functional>
#include <map>
#include <string>
#include <vector>

namespace featuring {

constexpr int64_t ONE = 1024;
constexpr int64_t ACTIVITY_HALF = 80;
constexpr int64_t HEAT_HALF = 60;
constexpr int64_t INSIDER = 8;
constexpr int64_t LIFT = 2048;
constexpr int64_t KNOWN = 4;
constexpr int64_t NEW_HALF = 1440;
constexpr int64_t WORN_HALF = 240;
constexpr int64_t REST = 30;
constexpr int64_t HOLD = 8;
constexpr int64_t GRACE = 32;
constexpr int64_t GRACE_HALF = 10;
constexpr uint64_t STREAM = 0x6665617475726564ull;

// Planted faults, each a part of the rule taken away, for the check that the cases catch it.
enum class Planted {
	none,
	no_fading,
	no_saturation,
	returns_in_full,
	circle_in_full,
	invited_in_full,
	no_lift,
	no_wear,
	circle_not_worn,
	no_grace,
};

struct Build {
	std::string key;
	std::string circle;
	int64_t committed_period = 0;
};
// One stay of one person at a build, written when it ends. `activity` is in eighths of a minute.
struct Stay {
	std::string build;
	std::string person;
	std::string circle;
	int64_t period = 0;
	int64_t activity = 0;
	bool invited = false;
};
struct Hosted {
	int64_t period = 0;
	std::string build;
};

constexpr int64_t fade(int64_t p_age, int64_t p_half) {
	if (p_age / p_half >= 20) {
		return 0;
	}
	int64_t base = ONE >> (p_age / p_half);
	return base - base * (p_age % p_half) / (2 * p_half);
}

struct World {
	int64_t period = 0;
	std::vector<Build> const& builds;
	std::vector<Stay> const& stays;
	std::vector<Hosted> const& hosted;
	Planted planted = Planted::none;

	int64_t score(Build const& p_build) const {
		std::map<std::string, std::vector<int64_t>> worths_by_person;
		for (Stay const& stay : stays) {
			if (stay.build != p_build.key || stay.period > period) {
				continue;
			}
			int64_t worth = planted == Planted::no_saturation ? ONE * stay.activity / ACTIVITY_HALF
			                                                  : ONE * stay.activity / (stay.activity + ACTIVITY_HALF);
			if (planted != Planted::no_fading) {
				worth = worth * fade(period - stay.period, HEAT_HALF) / ONE;
			}
			if ((stay.circle == p_build.circle && planted != Planted::circle_in_full) ||
			    (stay.invited && planted != Planted::invited_in_full)) {
				worth /= INSIDER;
			}
			worths_by_person[stay.person].push_back(worth);
		}
		int64_t heat = 0;
		for (std::pair<const std::string, std::vector<int64_t>>& entry : worths_by_person) {
			std::sort(entry.second.begin(), entry.second.end(), std::greater<int64_t>());
			for (size_t turn = 0; turn < entry.second.size(); turn++) {
				heat += planted == Planted::returns_in_full ? entry.second[turn]
				                                            : entry.second[turn] >> std::min<size_t>(turn, 40);
			}
		}
		int64_t lift = 0;
		if (planted != Planted::no_lift) {
			lift = LIFT * KNOWN * std::max(fade(period - p_build.committed_period, NEW_HALF), ONE / 8) /
			       ((KNOWN + (int64_t)worths_by_person.size()) * ONE);
		}
		return 1 + (heat + lift) * REST * ONE / (REST * ONE + worn(p_build));
	}

	int64_t worn(Build const& p_build) const {
		if (planted == Planted::no_wear) {
			return 0;
		}
		int64_t total = 0;
		for (size_t index = 0; index < hosted.size(); index++) {
			std::vector<Build>::const_iterator host = find(hosted[index].build);
			if (hosted[index].period >= period || host == builds.end() || host->circle != p_build.circle) {
				continue;
			}
			int64_t end = index + 1 < hosted.size() ? hosted[index + 1].period : period;
			int64_t tired = (end - hosted[index].period) * fade(period - end, WORN_HALF);
			if (host->key != p_build.key) {
				tired = planted == Planted::circle_not_worn ? 0 : tired / 2;
			}
			total += tired;
		}
		return total;
	}

	std::vector<Build>::const_iterator find(std::string const& p_key) const {
		return std::find_if(builds.begin(), builds.end(), [&](Build const& p_build) { return p_build.key == p_key; });
	}
};

// The key of the build that hosts the party in p_period, and empty while there is none. `p_hosted` holds the hostings
// before it, oldest first; the caller adds a row when the answer is another build than the last one's.
inline std::string place(uint64_t p_seed,
                         int64_t p_period,
                         std::vector<Build> const& p_builds,
                         std::vector<Stay> const& p_stays,
                         std::vector<Hosted> const& p_hosted,
                         Planted p_planted = Planted::none) {
	World world{ p_period, p_builds, p_stays, p_hosted, p_planted };
	std::string current = p_hosted.empty() ? "" : p_hosted.back().build;
	std::vector<Build> others;
	for (Build const& build : p_builds) {
		if (build.committed_period <= p_period && build.key != current) {
			others.push_back(build);
		}
	}
	if (others.empty()) {
		return current;
	}
	std::sort(others.begin(), others.end(), [](Build const& p_a, Build const& p_b) { return p_a.key < p_b.key; });
	std::vector<int64_t> scores;
	int64_t sum = 0;
	int64_t best = 0;
	for (Build const& build : others) {
		scores.push_back(world.score(build));
		sum += scores.back();
		best = std::max(best, scores.back());
	}
	std::vector<Build>::const_iterator host = world.find(current);
	if (host != p_builds.end()) {
		int64_t hold = HOLD * world.score(*host);
		if (p_planted != Planted::no_grace) {
			hold += GRACE * best * fade(p_period - p_hosted.back().period, GRACE_HALF) / ONE;
		}
		if (party_schedule::draw(p_seed ^ STREAM, 2 * (uint64_t)p_period) % (best + hold) >= best) {
			return current;
		}
	}
	int64_t at = party_schedule::draw(p_seed ^ STREAM, 2 * (uint64_t)p_period + 1) % sum;
	size_t index = 0;
	while (at >= scores[index]) {
		at -= scores[index++];
	}
	return others[index].key;
}

} // namespace featuring

#endif

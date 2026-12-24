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

// What the party features in a period: a pure function of the committed rows and the seed, in integers only, so
// that the authority and a client select the same builds. It is the rule stated at the head of
// client/cube_sandbox/featuring.gd, and layers/vsekaiCommons/design/featured_vectors.json holds the cases both
// sides agree with. Every number is provisional.
//
// The rows: builds {key, circle, committed period}; Likes {build, period}; what was featured before {period,
// build}. For period p:
//   eligible     a build committed by p that was not featured in the SIT_OUT_PERIODS before p
//   recent       a build's Likes given in the WINDOW_PERIODS up to and including p
//   tier         of a circle: 0, 1 or 2 by the Likes all its builds have received up to p, against TIER_LIKES
//   draws        draw(seed ^ FEATURE_STREAM, p * 16 + n) for the n-th draw of the period, n from 0; candidates in
//                the order of their keys; a weighted draw takes draw % (the sum of the weights) and walks them
//   slot 1       kept for work never featured: one build, each weighing 1, among the eligible ones never featured
//                and committed inside the window. With none, the slot is drawn like the others.
//   the others   the tiers take turns, starting with tier p % 3, a tier that already holds a slot waiting until
//                every other tier that can fill one has as many; a turn draws one build of that tier, weighing
//                1 + its recent Likes, among the eligible ones whose circle holds no slot this period. A tier with
//                none passes its turn. It ends at SLOTS, or when no tier can fill a turn.
// One circle, one slot in a period: the limit is on the circle, and a creator name under it is not counted apart.
#ifndef FDBSERVER_ISLANDAUTHORITY_FEATURING_H
#define FDBSERVER_ISLANDAUTHORITY_FEATURING_H

#include "fdbserver/islandauthority/party_schedule.h"

#include <algorithm>
#include <cstdint>
#include <map>
#include <set>
#include <string>
#include <vector>

namespace featuring {

constexpr size_t SLOTS = 4;
constexpr int64_t WINDOW_PERIODS = 60;
constexpr int64_t SIT_OUT_PERIODS = 4;
constexpr int TIERS = 3;
// A circle with fewer Likes than the first is in tier 0, fewer than the second in tier 1, else in tier 2.
constexpr int64_t TIER_LIKES[TIERS - 1] = { 10, 100 };
constexpr uint64_t FEATURE_STREAM = 0x6665617475726564ull;

// The rules. A check takes one away to see that the vectors catch it.
constexpr int RESERVED_SLOT = 1;
constexpr int SIT_OUT = 2;
constexpr int CIRCLE_LIMIT = 4;
constexpr int BY_TIER = 8;
constexpr int WEIGHT_BY_LIKES = 16;
constexpr int ALL_RULES = 31;
// Planted, and not a rule: the one-slot limit is counted by creator name and not by circle.
constexpr int LIMIT_BY_CREATOR_NAME = 64;

struct Build {
	std::string key;
	std::string circle;
	std::string creator_name;
	int64_t committed_period = 0;
};
struct Like {
	std::string build;
	int64_t period = 0;
};
struct Featured {
	int64_t period = 0;
	std::string build;
};

constexpr int tier_of_likes(int64_t p_likes) {
	int tier = 0;
	for (int64_t threshold : TIER_LIKES) {
		tier += p_likes >= threshold ? 1 : 0;
	}
	return tier;
}

// The keys of the builds featured in p_period, in slot order.
inline std::vector<std::string> featured_in(uint64_t p_seed,
                                            int64_t p_period,
                                            std::vector<Build> const& p_builds,
                                            std::vector<Like> const& p_likes,
                                            std::vector<Featured> const& p_featured,
                                            int p_rules = ALL_RULES) {
	std::map<std::string, int64_t> recent;
	std::map<std::string, int64_t> circle_likes;
	std::map<std::string, std::string> circle_of;
	for (Build const& build : p_builds) {
		circle_of[build.key] = build.circle;
	}
	for (Like const& like : p_likes) {
		std::map<std::string, std::string>::const_iterator circle = circle_of.find(like.build);
		if (like.period > p_period || circle == circle_of.end()) {
			continue;
		}
		circle_likes[circle->second]++;
		if (like.period > p_period - WINDOW_PERIODS) {
			recent[like.build]++;
		}
	}
	std::set<std::string> ever;
	std::set<std::string> sitting_out;
	for (Featured const& entry : p_featured) {
		if (entry.period >= p_period) {
			continue;
		}
		ever.insert(entry.build);
		if (entry.period >= p_period - SIT_OUT_PERIODS) {
			sitting_out.insert(entry.build);
		}
	}
	std::vector<Build> eligible;
	for (Build const& build : p_builds) {
		if (build.committed_period <= p_period && !((p_rules & SIT_OUT) != 0 && sitting_out.contains(build.key))) {
			eligible.push_back(build);
		}
	}
	std::sort(eligible.begin(), eligible.end(), [](Build const& p_a, Build const& p_b) { return p_a.key < p_b.key; });

	uint64_t stream = p_seed ^ FEATURE_STREAM;
	uint64_t draws = 0;
	std::vector<std::string> chosen;
	std::set<std::string> limited; // the circles that hold a slot this period
	int held_by_tier[TIERS] = { 0, 0, 0 };

	struct Rule {
		static int tier_of(Build const& p_build, std::map<std::string, int64_t> const& p_circle_likes, int p_rules) {
			if ((p_rules & BY_TIER) == 0) {
				return 0;
			}
			std::map<std::string, int64_t>::const_iterator likes = p_circle_likes.find(p_build.circle);
			return tier_of_likes(likes == p_circle_likes.end() ? 0 : likes->second);
		}
		static int64_t weight_of(Build const& p_build,
		                         std::map<std::string, int64_t> const& p_recent,
		                         bool p_weighted) {
			std::map<std::string, int64_t>::const_iterator likes = p_recent.find(p_build.key);
			return p_weighted ? 1 + (likes == p_recent.end() ? 0 : likes->second) : 1;
		}
		static std::string const& limit_of(Build const& p_build, int p_rules) {
			return (p_rules & LIMIT_BY_CREATOR_NAME) != 0 ? p_build.creator_name : p_build.circle;
		}
	};

	// Pass 0 is the kept slot; each pass after it is one turn of a tier.
	std::vector<Build> candidates;
	bool weighted = false;
	for (int pass = 0;; pass++) {
		candidates.clear();
		if (pass == 0) {
			if ((p_rules & RESERVED_SLOT) == 0) {
				continue;
			}
			for (Build const& build : eligible) {
				if (!ever.contains(build.key) && build.committed_period > p_period - WINDOW_PERIODS) {
					candidates.push_back(build);
				}
			}
			weighted = false;
			if (candidates.empty()) {
				continue;
			}
		} else {
			if (chosen.size() >= SLOTS) {
				break;
			}
			// The tiers that can fill a turn, and of them the one holding fewest, the first in this period's order.
			int best_tier = -1;
			for (int turn = 0; turn < TIERS; turn++) {
				int tier = (int)((p_period + turn) % TIERS);
				std::vector<Build> of_tier;
				for (Build const& build : eligible) {
					if (Rule::tier_of(build, circle_likes, p_rules) == tier &&
					    std::find(chosen.begin(), chosen.end(), build.key) == chosen.end() &&
					    !((p_rules & CIRCLE_LIMIT) != 0 && limited.contains(Rule::limit_of(build, p_rules)))) {
						of_tier.push_back(build);
					}
				}
				if (!of_tier.empty() && (best_tier < 0 || held_by_tier[tier] < held_by_tier[best_tier])) {
					best_tier = tier;
					candidates = of_tier;
				}
			}
			if (best_tier < 0) {
				break;
			}
			weighted = (p_rules & WEIGHT_BY_LIKES) != 0;
		}
		int64_t total = 0;
		for (Build const& build : candidates) {
			total += Rule::weight_of(build, recent, weighted);
		}
		int64_t at = (int64_t)(party_schedule::draw(stream, (uint64_t)p_period * 16 + draws) % (uint64_t)total);
		draws++;
		for (Build const& build : candidates) {
			at -= Rule::weight_of(build, recent, weighted);
			if (at < 0) {
				chosen.push_back(build.key);
				limited.insert(Rule::limit_of(build, p_rules));
				held_by_tier[Rule::tier_of(build, circle_likes, p_rules)]++;
				break;
			}
		}
	}
	return chosen;
}

} // namespace featuring

#endif

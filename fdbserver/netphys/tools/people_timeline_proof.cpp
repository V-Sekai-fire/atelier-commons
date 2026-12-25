/*
 * people_timeline_proof.cpp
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

// Holds people_timeline.h to its rules, and measures what they cost: a client with a clock of its own tells an
// authority its directions over links that are late, lose and reorder. Prints the tables of a late word, of the lead a
// client takes, and of a crossing; every attempt to cheat and every planted defect must fail its check in the same run.
#include "fdbserver/netphys/people_timeline.h"

#include <chrono>
#include <cmath>
#include <cstdio>
#include <functional>
#include <map>
#include <string>
#include <vector>

using namespace netphys::people;
using netphys::player::Codes;
using netphys::player::Place;

namespace {

constexpr double TICK_MS = 31.25;
constexpr int16_t FULL = 32767;

std::vector<std::string> problems;
void require(bool p_holds, std::string const& p_what) {
	if (!p_holds && std::find(problems.begin(), problems.end(), p_what) == problems.end()) {
		problems.push_back(p_what);
	}
}

struct Dice {
	uint64_t state;
	uint64_t next() { // splitmix64
		uint64_t mixed = (state += 0x9e3779b97f4a7c15ull);
		mixed = (mixed ^ (mixed >> 30)) * 0xbf58476d1ce4e5b9ull;
		mixed = (mixed ^ (mixed >> 27)) * 0x94d049bb133111ebull;
		return mixed ^ (mixed >> 31);
	}
	uint32_t below(uint32_t p_bound) { return (uint32_t)(next() % p_bound); }
	double part() { return (double)(next() >> 11) / 9007199254740992.0; }
	double lasting(double p_mean) { return -p_mean * std::log(1 - part()); }
};

Place stepped(Place const& p_root, Direction p_direction) {
	return netphys::player::step_root(p_root, netphys::player::velocity_of(p_direction.x, p_direction.z));
}
double metres(Place const& p_one, Place const& p_other) {
	double x = (double)(p_one[0] - p_other[0]);
	double z = (double)(p_one[2] - p_other[2]);
	return std::sqrt(x * x + z * z) / 1e6;
}
Direction any_direction(Dice& r_dice) {
	if (r_dice.below(5) == 0) {
		return {};
	}
	double turn = r_dice.part() * 2 * 3.14159265358979;
	return { (int16_t)(FULL * std::cos(turn)), (int16_t)(FULL * std::sin(turn)) };
}

// The words of a walker come late, out of order and in part never, but each tick is told inside the window. The root
// must then be the one of somebody whose words were all in time. p_changed: by how much the authority hears one
// direction wrong.
void judge_replay(TimelineDefects const& p_defects, int16_t p_changed) {
	Dice dice{ 7 };
	Timeline timeline({ 0, 0, 0 }, 0);
	std::vector<Direction> told = { {} };
	std::vector<Place> truth = { { 0, 0, 0 } };
	std::multimap<uint64_t, uint64_t> arrivals; // by tick of the authority
	constexpr uint64_t TICKS = 20000;
	Direction direction;
	int lost = 0;
	for (uint64_t tick = 1; tick <= TICKS; tick++) {
		direction = dice.below(8) == 0 ? any_direction(dice) : direction;
		told.push_back(direction);
		truth.push_back(stepped(truth.back(), direction));
		// Never three lost in a row and none more than four ticks late, so that every tick is told while it can be.
		lost = lost < 2 && dice.below(4) == 0 ? lost + 1 : 0;
		if (lost == 0) {
			arrivals.emplace(tick + dice.below(5), tick);
		}
	}
	std::vector<Direction> heard = told;
	heard[9000].x = (int16_t)(heard[9000].x + (heard[9000].x > 0 ? -p_changed : p_changed));
	for (uint64_t now = 1; now <= TICKS; now++) {
		timeline.step();
		std::pair<std::multimap<uint64_t, uint64_t>::iterator, std::multimap<uint64_t, uint64_t>::iterator> due =
		    arrivals.equal_range(now);
		for (std::multimap<uint64_t, uint64_t>::iterator arrival = due.first; arrival != due.second; ++arrival) {
			uint64_t tick = arrival->second;
			std::vector<Direction> earlier;
			for (uint64_t back = 1; back <= netphys::player::MOVE_EARLIER_MOST && back < tick; back++) {
				earlier.push_back(heard[tick - back]);
			}
			timeline.tell(tick, heard[tick], earlier, p_defects);
		}
		require(timeline.root_at(now) == timeline.root(), "the root of now is not that of the words that are held");
		if (now > TICKS_BACK) {
			require(timeline.root_at(now - TICKS_BACK) == truth[now - TICKS_BACK],
			        "the root of a tick that is sure is not that of a walker whose words came in time");
		}
	}
}

enum class Change { none, stops, turns_back };

// One change of direction, whose words and all that follow come p_late ticks after their own. r_own: the greatest
// difference between the client's root and the authority's for one tick. r_seen: the jump that a viewer sees.
void late_word(uint64_t p_late, Change p_change, double& r_own, double& r_seen, double& r_own_before) {
	Timeline timeline({ 0, 0, 0 }, 0);
	std::vector<Direction> told = { {} };
	std::vector<Place> client = { { 0, 0, 0 } };
	r_own = r_seen = r_own_before = 0;
	Place as_it_was = {}; // the authority that takes a word when it comes
	Place shown = {};
	for (uint64_t now = 1; now <= 80; now++) {
		Direction direction{ FULL, 0 };
		if (now >= 40) {
			direction.x = p_change == Change::stops        ? (int16_t)0
			              : p_change == Change::turns_back ? (int16_t)-FULL
			                                               : FULL;
		}
		told.push_back(direction);
		client.push_back(stepped(client.back(), direction));
		uint64_t heard = now < 40 ? now : std::max<uint64_t>(39, now - p_late);
		if (now < 40 || heard >= 40) {
			timeline.tell(heard, told[heard]);
		}
		timeline.step();
		as_it_was = stepped(as_it_was, told[heard]);
		// The root one step before as it is known now, against what was shown then.
		r_seen = std::max(r_seen, metres(*timeline.root_at(now - 1), shown));
		shown = timeline.root();
		if (now > 40 + 2 * TICKS_BACK) {
			r_own = std::max(r_own, metres(*timeline.root_at(now - TICKS_BACK), client[now - TICKS_BACK]));
			r_own_before = std::max(r_own_before, metres(as_it_was, client[heard]));
		}
	}
}

void judge_late() {
	std::printf("\na walker at 4 m/s whose words from one tick on are late, in millimetres\n");
	std::printf("  late     own error: before, now    a viewer sees a jump of: going on, stopping, turning back\n");
	for (uint64_t late : { 1, 3, 5, 7 }) {
		double own[3];
		double seen[3];
		double before[3];
		for (Change change : { Change::none, Change::stops, Change::turns_back }) {
			late_word(late, change, own[(int)change], seen[(int)change], before[(int)change]);
			require(own[(int)change] == 0, "a late word leaves the walker's own root wrong");
		}
		std::printf("  %llu ticks  %20.0f %5.0f %24.0f %8.0f %8.0f\n",
		            (unsigned long long)late,
		            before[0] * 1000,
		            std::max({ own[0], own[1], own[2] }) * 1000,
		            seen[0] * 1000,
		            seen[1] * 1000,
		            seen[2] * 1000);
		require(seen[0] == 0, "a viewer sees a walker jump who goes straight on");
	}
}

struct Link {
	const char* name;
	double jitter_ms; // the mean of what is added to half a round trip
	double spike_in_100; // packets that are held up for up to spike_ms more
	double spike_ms;
};

// The lead of a client, by a clock that hears how early its words come. It steers so that p_aim of them are in time.
struct Measured {
	double added_ms = 0; // from when a word could have been used to when it was
	double late_in_100 = 0;
	double early_in_100 = 0; // of the ticks: the direction is there a whole tick before
	double jumps_a_minute = 0;
	double worst_jump = 0;
	double lead_ticks = 0;
	double own_wrong_in_100 = 0; // of the sure ticks
	double slewing_in_100 = 0; // of the time in which the clock runs faster or slower
};
Measured walk(double p_round_trip, Link const& p_link, double p_aim, double p_loss, double p_burst_ms, bool p_fixed) {
	Dice dice{ 11 };
	Timeline timeline({ 0, 0, 0 }, 0);
	struct Word {
		double sent = 0;
		uint64_t tick = 0;
	};
	struct Avatar {
		double comes = 0;
		uint64_t tick = 0;
		uint64_t newest = 0;
	};
	std::multimap<double, uint64_t> words; // by arrival
	std::multimap<double, Avatar> avatars;
	std::vector<Direction> told = { {} };
	std::vector<Place> client = { { 0, 0, 0 } };
	std::map<uint64_t, double> first_heard;
	Direction direction;
	uint64_t newest_seen = 0; // by the client, in its own avatar
	double lost_until = 0;
	std::function<double(double)> arrives = [&](double p_sent) -> double { // below 0: never
		if (p_burst_ms > 0 && p_sent > lost_until && dice.part() < TICK_MS / 10000) { // about one in 5 s, either way
			lost_until = p_sent + p_burst_ms;
		}
		if (p_sent < lost_until || dice.part() < p_loss) {
			return -1;
		}
		double spike = dice.part() * 100 < p_link.spike_in_100 ? dice.part() * p_link.spike_ms : 0;
		return p_sent + p_round_trip / 2 + dice.lasting(p_link.jitter_ms) + spike;
	};
	// The client's clock, in ticks of the authority: what tick it steps at a time.
	double lead = std::ceil(p_round_trip / 2 / TICK_MS) + 1; // ahead of the authority itself, for the first moment
	double wanted = lead;
	uint64_t client_tick = 0;
	Measured result;
	uint64_t counted = 0, late = 0, early = 0, jumps = 0, wrong = 0, sure = 0, used = 0, slewing = 0;
	double lead_sum = 0;
	Place shown = {};
	constexpr double WARM_MS = 60000;
	constexpr double END_MS = 60000 * 21;
	uint64_t now = 0;
	for (double at = 0; at < END_MS; at += 1) { // a millisecond
		double turn = std::clamp(wanted - lead, -0.05 / TICK_MS, 0.05 / TICK_MS); // at most 5 in 100 faster or slower
		lead += turn;
		slewing += at > WARM_MS && std::abs(turn) > 0.04 / TICK_MS ? 1 : 0;
		while ((double)client_tick < at / TICK_MS + lead) {
			client_tick++;
			direction = dice.below(32) == 0 ? any_direction(dice) : direction;
			told.push_back(direction);
			client.push_back(stepped(client.back(), direction));
			double comes = arrives(at);
			if (comes >= 0) {
				words.emplace(comes, client_tick);
			}
		}
		while (!words.empty() && words.begin()->first <= at) {
			uint64_t tick = words.begin()->second;
			std::vector<Direction> earlier;
			for (uint64_t back = 1; back <= netphys::player::MOVE_EARLIER_MOST && back < tick; back++) {
				earlier.push_back(told[tick - back]);
				first_heard.try_emplace(tick - back, at);
			}
			first_heard.try_emplace(tick, at);
			timeline.tell(tick, told[tick], earlier);
			words.erase(words.begin());
		}
		if ((double)(now + 1) * TICK_MS <= at) {
			now++;
			timeline.step();
			bool counts = at > WARM_MS;
			if (counts) {
				counted++;
				lead_sum += lead;
				late += timeline.newest_told() < now ? 1 : 0;
				early += timeline.newest_told() > now ? 1 : 0;
				std::map<uint64_t, double>::iterator heard = first_heard.find(now);
				if (heard != first_heard.end()) {
					double could = std::min((double)now, std::ceil(heard->second / TICK_MS)) * TICK_MS;
					result.added_ms += (double)now * TICK_MS - could;
					used++;
				}
			}
			double jump = metres(*timeline.root_at(now - 1), shown); // a late word changed what was shown
			if (counts && jump > 0.001) {
				jumps++;
				result.worst_jump = std::max(result.worst_jump, jump);
			}
			shown = timeline.root();
			if (counts) {
				sure++;
				wrong += metres(*timeline.root_at(now - TICKS_BACK), client[now - TICKS_BACK]) > 0.001 ? 1 : 0;
				if (metres(*timeline.root_at(now - TICKS_BACK), client[now - TICKS_BACK]) > 0.001) {
					// A round trip later the client has put itself right by its own avatar.
					Place off = client[now - TICKS_BACK];
					Place right = *timeline.root_at(now - TICKS_BACK);
					for (uint64_t tick = now - TICKS_BACK; tick < client.size(); tick++) {
						for (size_t axis = 0; axis < 3; axis++) {
							client[tick][axis] += right[axis] - off[axis];
						}
					}
				}
			}
			double comes = arrives(at);
			if (comes >= 0) {
				avatars.emplace(comes, Avatar{ comes, now, timeline.newest_told() });
			}
		}
		while (!avatars.empty() && avatars.begin()->first <= at) {
			Avatar avatar = avatars.begin()->second;
			avatars.erase(avatars.begin());
			if (p_fixed) {
				continue;
			}
			double early = (double)avatar.newest - (double)avatar.tick;
			constexpr double QUICK = 0.25;
			// Settles where a late one, times QUICK, weighs what the others do: at the share it aims for.
			wanted = std::abs(wanted - lead) > 2 ? lead + (wanted > lead ? 2 : -2) : wanted;
			// When no word came at all, they were lost, not late: running further ahead is no help against that.
			bool came = avatar.newest > newest_seen;
			if (early >= 0) {
				wanted -= QUICK * (1 - p_aim) / p_aim;
			} else if (came) {
				wanted += QUICK * std::min(-early, 4.0);
			}
			newest_seen = std::max(newest_seen, avatar.newest);
			wanted = std::clamp(wanted, 0.0, p_round_trip / 2 / TICK_MS + (double)TICKS_AHEAD - 1);
		}
	}
	double minutes = (END_MS - WARM_MS) / 60000;
	result.added_ms /= (double)std::max<uint64_t>(used, 1);
	result.late_in_100 = 100.0 * (double)late / (double)counted;
	result.early_in_100 = 100.0 * (double)early / (double)counted;
	result.jumps_a_minute = (double)jumps / minutes;
	result.lead_ticks = lead_sum / (double)counted + p_round_trip / 2 / TICK_MS;
	result.own_wrong_in_100 = 100.0 * (double)wrong / (double)std::max<uint64_t>(sure, 1);
	result.slewing_in_100 = 100.0 * (double)slewing / (END_MS - WARM_MS);
	return result;
}

void show_leads() {
	const Link links[] = { { "steady", 1, 0, 0 }, { "home radio", 5, 1, 60 }, { "mobile", 15, 2, 150 } };
	std::printf("\nthe lead: 20 minutes of walking, with a new direction once a second, 1 in 100 lost\n");
	std::printf("  link        round trip  aim    ahead of the    added for    late     jumps seen  worst   own wrong  "
	            "clock runs\n");
	std::printf("              ms          in 100 newest avatar   others, ms   in 100   a minute    mm      in 100     "
	            "off, in 100   a tick early, in 100\n");
	for (Link const& link : links) {
		for (double round_trip : { 20.0, 80.0, 200.0 }) {
			double jumps_before = 1e9;
			for (double aim : { 0.95, 0.99, 0.999 }) {
				Measured measured = walk(round_trip, link, aim, 0.01, 0, false);
				std::printf("  %-11s %6.0f %9.1f %11.1f ticks %11.1f %8.2f %11.2f %8.0f %9.3f %10.2f %8.2f\n",
				            link.name,
				            round_trip,
				            aim * 100,
				            measured.lead_ticks,
				            measured.added_ms,
				            measured.late_in_100,
				            measured.jumps_a_minute,
				            measured.worst_jump * 1000,
				            measured.own_wrong_in_100,
				            measured.slewing_in_100,
				            measured.early_in_100);
				require(measured.jumps_a_minute <= jumps_before + 1, "a higher aim makes more jumps");
				jumps_before = measured.jumps_a_minute;
			}
		}
	}
	std::printf("\nloss, with an aim of 99, a round trip of 80 ms and the home radio\n");
	for (double loss : { 0.0, 0.01, 0.05 }) {
		for (double burst : { 0.0, 100.0, 200.0 }) {
			Measured measured = walk(80, links[1], 0.99, loss, burst, false);
			std::printf(
			    "  %.0f in 100 lost, bursts of %3.0f ms: %5.2f in 100 late, %5.2f jumps a minute, worst %4.0f mm, own "
			    "root wrong %.3f in 100, added %.1f ms\n",
			    loss * 100,
			    burst,
			    measured.late_in_100,
			    measured.jumps_a_minute,
			    measured.worst_jump * 1000,
			    measured.own_wrong_in_100,
			    measured.added_ms);
		}
	}
}

void judge_cheats(TimelineDefects const& p_defects, bool p_print) {
	constexpr double STEP = 0.125004;
	// The same tick twice, with other words.
	Timeline honest({ 0, 0, 0 }, 100);
	Timeline twice({ 0, 0, 0 }, 100);
	for (uint64_t tick = 101; tick <= 160; tick++) {
		honest.tell(tick, { FULL, 0 });
		honest.step();
		twice.tell(tick, { FULL, 0 }, p_defects);
		twice.step();
		twice.tell(tick, { (int16_t)-FULL, FULL }, p_defects);
	}
	require(honest.root() == twice.root(), "a tick is told anew");

	// A burst of old ticks, and ticks far ahead: from either nobody gets farther than the ticks that have passed allow.
	Timeline burst({ 0, 0, 0 }, 100);
	for (uint64_t tick = 101; tick <= 160; tick++) {
		for (uint64_t old = 1; old <= 300; old++) {
			burst.tell(old, { FULL, 0 }, p_defects);
			burst.tell(tick + TICKS_AHEAD + old, { FULL, 0 }, p_defects);
		}
		burst.step();
		require(metres(burst.root(), {}) <= STEP * (double)(tick - 100) + 1e-6,
		        "somebody got farther than time allows");
	}

	// Words too long for full speed.
	Timeline hasty({ 0, 0, 0 }, 100);
	for (uint64_t tick = 101; tick <= 132; tick++) {
		hasty.tell(tick, { INT16_MIN, INT16_MIN }, p_defects);
		hasty.step();
	}
	require(metres(hasty.root(), {}) <= STEP * 32 + 1e-4, "a long word is faster than full speed");

	// Back and forth over a border in every tick, each time as far behind as is still believed.
	Timeline border({ 0, 0, 0 }, 100);
	uint64_t passed = 0;
	for (int crossing = 0; crossing < 200; crossing++) {
		uint64_t tick = border.tick();
		border.tell(tick + 1, { FULL, 0 }, p_defects);
		for (uint64_t ahead = 2; ahead <= TICKS_AHEAD; ahead++) {
			border.tell(tick + ahead, { FULL, 0 }, p_defects);
		}
		border.step();
		passed++;
		border.cross(tick + 1, tick + 2, tick + 1 + CLOCKS_OFF_MOST, p_defects);
		require(metres(border.root(), {}) <= STEP * (double)passed + 1e-6, "a crossing gives time");
	}

	// Keeping back: the words of each eight ticks are told at the last moment.
	double farthest[2] = {};
	for (int running : { 0, 1 }) {
		Timeline sly({ 0, 0, 0 }, 100);
		Place shown = {};
		for (uint64_t tick = 101; tick <= 200; tick++) {
			if (running == 1 && tick <= 140) {
				sly.tell(tick, { FULL, 0 }, p_defects);
			}
			sly.step();
			shown = sly.root();
			if (tick == 148) {
				for (uint64_t back = 0; back < TICKS_BACK; back++) {
					sly.tell(tick - back, { (int16_t)-FULL, 0 }, p_defects);
				}
				farthest[running] = std::max(farthest[running], metres(sly.root(), shown));
			}
		}
	}
	if (p_print) {
		std::printf("\nkeeping words back for %llu ticks and then choosing: %.2f m from where one was seen standing, "
		            "%.2f m from "
		            "where one was seen running\n",
		            (unsigned long long)TICKS_BACK,
		            farthest[0],
		            farthest[1]);
	}
	require(farthest[0] > 0.8 && farthest[0] <= 1.001 && farthest[1] <= 2.001,
	        "keeping back is not bounded as written");

	// Another session: what the first one told of the ticks to come is nothing.
	Timeline taken_over({ 0, 0, 0 }, 100);
	for (uint64_t tick = 101; tick <= 108; tick++) {
		taken_over.tell(tick, { FULL, 0 }, p_defects);
	}
	taken_over.begin_session();
	require(taken_over.tell(103, { 0, FULL }, p_defects), "the new session can't tell what the old one told");
	for (int step = 0; step < 20; step++) {
		taken_over.step();
	}
	require(taken_over.root()[0] == 0 && taken_over.root()[2] == 9 * 125004,
	        "a new session walks by the words of the one before");
}

// A walker goes back and forth between two islands that count apart, and turns about the time of each crossing.
void judge_crossing(double p_loss, double p_burst_ms) {
	int off = 0;
	Dice dice{ 23 };
	uint64_t missing = 0; // no heartbeat of the other island in the last second before the crossing
	uint64_t never = 0;
	constexpr int CROSSINGS = 20000;
	double lost_until = 0;
	for (int crossing = 0; crossing < CROSSINGS; crossing++) {
		// The heartbeats of the island ahead come eight times a second to everybody, wherever they are.
		bool heard = false;
		bool heard_lately = false;
		lost_until = dice.part() < 0.2 ? 5000 - dice.part() * 1000 + p_burst_ms : 0;
		for (double at = dice.part() * 125; at < 5000; at += 125) {
			bool burst = p_burst_ms > 0 && at < lost_until && at > lost_until - p_burst_ms;
			if (!burst && dice.part() >= p_loss) {
				heard = true;
				heard_lately = heard_lately || at >= 4000;
			}
		}
		missing += heard_lately ? 0 : 1;
		never += heard ? 0 : 1;

		uint64_t there = 1000 + dice.below(1000); // the clocks of the two islands
		uint64_t here = 500000 + dice.below(1000);
		Timeline person({ 5, 0, 7 }, there);
		Place truth = person.root();
		std::map<uint64_t, Direction> directions; // by the client's own tick, 1 is the first after `there`
		uint64_t late =
		    dice.below(7); // the first packet that says so comes with tick 21 + late; those between are lost
		Direction direction{ FULL, 0 };
		for (uint64_t tick = 1; tick <= 60; tick++) {
			direction = dice.below(4) == 0 ? any_direction(dice) : direction;
			directions[tick] = direction;
			truth = stepped(truth, direction);
			if (tick <= 20) {
				person.tell(there + tick, direction);
			}
			bool crosses = tick == 21 + late;
			if (crosses) {
				// Before its step: the last one here was that of the tick before.
				require(person.cross(there + 20, here + 21, here + tick - 1),
				        "a person can't cross at a tick inside the window");
			}
			if (tick >= 21 + late) {
				for (uint64_t back = 0; back <= netphys::player::MOVE_EARLIER_MOST; back++) {
					person.tell(here + tick - back, directions[tick - back]);
				}
			}
			person.step();
		}
		off += person.root() == truth ? 0 : 1;
		require(person.order().later_than(Order{ 0, there + 1000000 }), "an old holder with a higher tick is believed");
	}
	require(off == 0, "a person comes out of a crossing somewhere else");
	std::printf("  %d of %d who know the other clock stood or were set back\n", off, CROSSINGS);
	std::printf("  %.0f in 100 lost, bursts of %3.0f ms: no heartbeat of the island ahead in the last second %.3f in "
	            "100, none at "
	            "all in five seconds %.3f in 100\n",
	            p_loss * 100,
	            p_burst_ms,
	            100.0 * (double)missing / CROSSINGS,
	            100.0 * (double)never / CROSSINGS);
}

void show_cost() {
	constexpr int PEOPLE = 2000;
	Dice dice{ 5 };
	std::vector<Timeline> people(PEOPLE, Timeline({ 0, 0, 0 }, 0));
	Direction earlier[netphys::player::MOVE_EARLIER_MOST] = {};
	double seconds[2] = {};
	for (int all_late : { 0, 1 }) {
		std::chrono::steady_clock::time_point from = std::chrono::steady_clock::now();
		constexpr int TICKS = 320;
		for (int tick = 0; tick < TICKS; tick++) {
			for (Timeline& person : people) {
				uint64_t of = person.tick() + 1 - (uint64_t)(all_late * 6);
				person.tell(of > 1000000 ? 1 : of, { (int16_t)dice.below(FULL), 0 }, earlier);
				person.step();
			}
		}
		seconds[all_late] = std::chrono::duration<double>(std::chrono::steady_clock::now() - from).count() / TICKS;
	}
	std::printf(
	    "\n%d people: %zu bytes each, %zu kB in all; %.3f ms a tick when their words are in time, %.3f ms when all are "
	    "six ticks late\n",
	    PEOPLE,
	    sizeof(Timeline),
	    sizeof(Timeline) * PEOPLE / 1000,
	    seconds[0] * 1000,
	    seconds[1] * 1000);
}

} // namespace

int main() {
	judge_replay({}, 0);
	judge_late();
	show_leads();
	judge_cheats({}, true);
	std::printf("\ncrossing\n");
	for (double loss : { 0.01, 0.05 }) {
		for (double burst : { 0.0, 100.0 }) {
			judge_crossing(loss, burst);
		}
	}
	show_cost();
	for (std::string const& problem : problems) {
		std::printf("people_timeline_proof: FAIL  %s\n", problem.c_str());
	}
	bool passed = problems.empty();

	struct Control {
		const char* name;
		TimelineDefects defects;
		int16_t changed;
		const char* must_say;
	};
	const char* sure = "the root of a tick that is sure is not that of a walker whose words came in time";
	const Control controls[] = {
		{ "a late word is dropped", { .late_is_dropped = true }, 0, sure },
		{ "one direction is heard wrong by its smallest step", {}, 8, sure },
		{ "the last word stands", { .last_word_stands = true }, 0, "a tick is told anew" },
		{ "a crossing gives the ticks its client is behind by",
		  { .crossing_gives_time = true },
		  0,
		  "a crossing gives time" },
		{ "old ticks are taken", { .no_bounds = true }, 0, "somebody got farther than time allows" },
	};
	for (Control const& control : controls) {
		problems.clear();
		judge_replay(control.defects, control.changed);
		judge_cheats(control.defects, false);
		bool caught = std::find(problems.begin(), problems.end(), control.must_say) != problems.end();
		std::printf("people_timeline_proof: %s  %s\n", caught ? "caught" : "NOT CAUGHT", control.name);
		passed = passed && caught;
	}
	bool by_tick_alone = Order{ 0, 1000000 }.tick > Order{ 1, 1000 }.tick;
	std::printf("people_timeline_proof: %s  states are ordered by the tick alone\n",
	            by_tick_alone ? "caught" : "NOT CAUGHT");
	std::printf("people_timeline_proof: %s\n", passed && by_tick_alone ? "PASS" : "FAIL");
	return passed && by_tick_alone ? 0 : 1;
}

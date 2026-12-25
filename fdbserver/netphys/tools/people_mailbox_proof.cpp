/*
 * people_mailbox_proof.cpp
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

// Proves people_mailbox.h and people_drawing.h on a clock that is made up: people walk and turn, their hands wave,
// reach, stop and rest, and viewers are told of them over a link that loses, delays and reorders packets both ways. One
// copy of a state is on its way at a time. It prints what a viewer knows, what they draw some ticks behind it, and what
// that costs; and it plants the errors that it must see.
#include "fdbserver/netphys/people_drawing.h"
#include "fdbserver/netphys/people_mailbox.h"

#include <cmath>
#include <cstdio>
#include <deque>
#include <string>
#include <vector>

namespace {

using namespace netphys::mailbox;
using netphys::drawing::Depth;
using netphys::drawing::Drawer;
using netphys::drawing::Drawn;
using netphys::drawing::Numbers;

constexpr double STEP_MS = 31.25;
constexpr double COVERED_MS =
    46; // so a state comes at the latest a tick after it was sent, and before it shows 3 ticks behind
constexpr int IN_A_PACKET = 11; // of 100 bytes, in a datagram of 1200
constexpr int PACKETS_A_STEP = 16; // the budget: 5 Mbit/s
constexpr int WITH_PARTS = 32; // the nearest people
constexpr int IN_THE_MIDDLE = 182; // those before them are within 200 m
constexpr int PARTS = 3;
constexpr int ENTRIES = 1 + PARTS;
constexpr uint16_t LEFT = 1u << 15;
constexpr double PI = 3.14159265358979;
constexpr double CODES_A_DEGREE = 32768.0 / 180;
constexpr double ARM_UM = 1200000;

std::vector<std::string> problems;

void require(bool p_holds, std::string const& p_what) {
	if (!p_holds && std::find(problems.begin(), problems.end(), p_what) == problems.end()) {
		problems.push_back(p_what);
	}
}

struct Dice {
	uint64_t state;
	uint64_t next() {
		state += 0x9E3779B97F4A7C15ull;
		uint64_t mixed = (state ^ (state >> 30)) * 0xBF58476D1CE4E5B9ull;
		mixed = (mixed ^ (mixed >> 27)) * 0x94D049BB133111EBull;
		return mixed ^ (mixed >> 31);
	}
	double part() { return (double)(next() >> 11) / 9007199254740992.0; }
	double noise() { return part() + part() + part() - 1.5; } // half of it within 0.35
};

enum Does { RESTS, WAVES, REACHES, STOPS, DOES };
const char* const DOES_NAMES[DOES] = { "rests", "waves", "reaches", "stops at once" };

struct Hand {
	Does does = RESTS;
	uint64_t since = 0;
	uint64_t until = 0;
	double from[3] = {};
	double at[3] = {}; // metres from the root
	double way[3] = {};
	double turned = 0; // degrees
	double turned_from = 0;
	double turns = 60;
	Motion before;
};

struct Setting {
	int people = 24;
	double round_trip = 80;
	double loss = 0.01;
	double burst_ms = 0;
	bool by_end_slope = false; // past the newest state
	bool parts_move = true; // a part is said with its velocity and turning rate, not with its body's velocity
	int behind = 3; // the ticks that a viewer draws behind the newest
	bool follows = false; // they follow the link instead
	double held_up_ms = 60; // one packet in a hundred is late by up to this
	double late_most_ms = 1e9;
	int ahead = 0; // ticks: the authority tells of a root what it does so much later
	uint64_t new_holder_at = 0; // a step: everybody crosses to another holder, which begins all as untold
	uint64_t steps = 1920;
	int viewers = 4;
	int copies = 1;
	uint64_t link_seed = 78;
	Defects defects = {};
};

struct Errors {
	std::vector<float> centimetres;
	std::vector<float> degrees;
};

struct Result {
	double known = 0; // of all checks, within 4 ticks
	double known_pair = 100;
	uint64_t gap = 0; // the longest time for which somebody was not known, in ticks
	double drawn = 0; // within the mark of their distance
	double drawn_viewer = 100;
	double drawn_pair = 100;
	std::vector<float> off; // centimetres
	double kilobits = 0;
	std::vector<float> stops; // centimetres: the farthest off after somebody stopped, and after they turned
	std::vector<float> turns;
	Errors hands[DOES]; // relative to the drawn body
	double behind = 0; // ticks, on average
	double behind_most = 0;
	double fastest = 0; // drawn, metres a second, of those who stand or walk
	uint64_t quiet_packets = 0; // sent about others in the last second, when nobody has moved for three
	uint64_t open = 0; // entries that aren't known at the end
	uint64_t wrong_at_end = 0;
	uint64_t left_seen = 0; // people who left and are still drawn at the end
	uint64_t all_told_after = 0; // steps after new_holder_at until the last person was known again
};

void move_hand(Hand& r_hand, int p_part, uint64_t p_step, bool p_walks, Dice& r_dice) {
	if (p_step >= r_hand.until || !p_walks) {
		r_hand.does = !p_walks || p_part == 0 ? RESTS : (Does)(r_dice.next() % DOES);
		r_hand.since = p_step;
		r_hand.turned_from = r_hand.turned;
		r_hand.turns = r_hand.turned > 0 ? -60 : 60;
		r_hand.until = p_step + (r_hand.does == REACHES ? 24 : r_hand.does == STOPS ? 20 : 48 + r_dice.next() % 64);
		for (size_t axis = 0; axis < 3; axis++) {
			r_hand.from[axis] = r_hand.at[axis];
			r_hand.way[axis] = (r_dice.part() - 0.5) * 0.8 - r_hand.at[axis];
		}
	}
	double seconds = (double)(p_step - r_hand.since) * STEP_MS / 1000;
	double share = 0;
	switch (r_hand.does) {
	case WAVES:
		share = std::sin(2 * PI * 1.5 * seconds) * 0.4;
		break;
	case REACHES: { // there in half a second, the way a person does it
		double done = std::min(seconds / 0.5, 1.0);
		share = done * done * done * (10 - 15 * done + 6 * done * done);
		break;
	}
	case STOPS: // a quarter of a second at full speed, and then not at all
		share = std::min(seconds / 0.25, 1.0);
		break;
	default:
		return;
	}
	for (size_t axis = 0; axis < 3; axis++) {
		r_hand.at[axis] = r_hand.from[axis] + r_hand.way[axis] * share;
	}
	r_hand.turned = r_hand.turned_from + r_hand.turns * share;
}

struct World {
	int people;
	std::vector<std::vector<Motion>> truth; // by entry and step
	std::vector<std::vector<Does>> does;

	World(Setting const& p_setting) : people(p_setting.people), truth(people * ENTRIES), does(people * ENTRIES) {
		Dice dice{ 77 };
		uint64_t still_from = p_setting.steps - 128;
		for (int number = 0; number < people; number++) {
			Place root = {};
			Codes velocity = {};
			Hand hands[PARTS];
			bool left = false;
			for (int part = 0; part < (number < WITH_PARTS ? ENTRIES : 1); part++) {
				truth[number * ENTRIES + part].resize(p_setting.steps + 8);
				does[number * ENTRIES + part].resize(p_setting.steps + 8);
			}
			for (uint64_t step = 1; step < p_setting.steps + 8; step++) {
				bool moves = step < still_from;
				if (!moves) {
					velocity = {};
				} else if (dice.part() < 1.0 / 32) {
					double angle = dice.part() * 2 * PI;
					velocity = dice.part() < 0.4 ? Codes{}
					                             : netphys::player::velocity_of((int16_t)(std::cos(angle) * 32000),
					                                                            (int16_t)(std::sin(angle) * 32000));
				}
				left = left || (step == p_setting.steps / 2 && number % 8 == 7);
				velocity = left ? Codes{} : velocity;
				root = netphys::player::step_root(root, velocity);
				truth[number * ENTRIES][step] = { step, root, velocity, {}, {}, left ? LEFT : (uint16_t)7 };
				for (int part = 0; part < PARTS && number < WITH_PARTS; part++) {
					move_hand(hands[part], part, step, moves, dice);
					does[number * ENTRIES + 1 + part][step] = hands[part].does;
					truth[number * ENTRIES + 1 + part][step] =
					    part_truth(hands[part], root, velocity, step, p_setting.parts_move, dice);
				}
			}
		}
	}

private:
	static Motion part_truth(Hand& r_hand,
	                         Place const& p_root,
	                         Codes const& p_velocity,
	                         uint64_t p_step,
	                         bool p_moves,
	                         Dice& r_dice) {
		Motion motion;
		motion.tick = p_step;
		motion.velocity = p_velocity;
		for (size_t axis = 0; axis < 3; axis++) {
			motion.position[axis] =
			    p_root[axis] + (int64_t)std::llround((r_hand.at[axis] + r_dice.noise() * 0.0004) * 1e6);
			motion.rotation[axis] =
			    (int16_t)std::lround((r_hand.turned * (axis == 1 ? 0.3 : 1) + r_dice.noise() * 0.1) * CODES_A_DEGREE);
		}
		Place body = netphys::player::step_root({}, p_velocity);
		for (size_t axis = 0; axis < 3 && p_moves && p_step > 1; axis++) {
			int64_t moved = motion.position[axis] - r_hand.before.position[axis];
			int32_t turned = motion.rotation[axis] - r_hand.before.rotation[axis];
			if (std::abs(moved - body[axis]) >= 1250) { // what is slower than 4 cm a second is the tracker's trembling
				motion.velocity[axis] = (int16_t)std::lround((double)moved * 32767 / 1e6);
			}
			if (std::abs(turned) >= 40) {
				motion.turning[axis] = (int16_t)std::clamp<int64_t>(turned * TURNING_PARTS, -32767, 32767);
			}
		}
		r_hand.before = motion;
		return motion;
	}
};

struct Datagram {
	int entry;
	Motion line;
};
struct Packet {
	uint64_t number;
	uint64_t step;
	bool lost;
	double comes; // in ms, without half a round trip
	std::vector<Datagram> datagrams;
};
struct Viewer {
	std::vector<Mail> mails;
	std::vector<Drawer> draws;
	std::vector<uint32_t> unknown_for;
	std::vector<uint32_t> unknown;
	std::vector<uint32_t> off;
	std::vector<float> worst_after; // the farthest off since the last change of somebody
	std::deque<Packet> under_way; // for the answers
	std::vector<Packet> to_come;
	uint64_t numbers = 0;
	uint64_t heard_until = 0; // the client's steps up to it have been answered for
	double phase = 0;
	Depth depth;
};

double apart(Numbers const& p_one, Numbers const& p_other) {
	return std::hypot(p_one[0] - p_other[0], p_one[1] - p_other[1], p_one[2] - p_other[2]) / 1e4;
}

Result run(Setting const& p_setting) {
	World world(p_setting);
	Dice dice{ p_setting.link_seed };
	Result result;
	int entries = p_setting.people * ENTRIES;
	std::vector<Lines> lines(entries);
	std::vector<Viewer> viewers(p_setting.viewers);
	for (Viewer& viewer : viewers) {
		viewer.mails.resize(entries);
		viewer.draws.resize(entries);
		for (Drawer& drawer : viewer.draws) {
			drawer.by_end_slope = p_setting.by_end_slope;
		}
		viewer.unknown_for.resize(p_setting.people);
		viewer.unknown.resize(p_setting.people);
		viewer.off.resize(p_setting.people);
		viewer.worst_after.resize(p_setting.people);
		viewer.phase = dice.part() * STEP_MS;
	}
	Limits part_limits{ 5000, 182 };
	uint64_t bytes = 0;
	uint64_t burst_until = 0;
	uint64_t burst_steps = (uint64_t)std::llround(p_setting.burst_ms / STEP_MS);
	uint64_t judged = 0;
	std::vector<uint64_t> changed(p_setting.people);

	for (uint64_t step = 1; step <= p_setting.steps; step++) {
		for (int entry = 0; entry < entries; entry++) {
			if (!world.truth[entry].empty()) {
				uint64_t of = step + (entry % ENTRIES == 0 ? p_setting.ahead : 0);
				lines[entry].look(world.truth[entry][of], entry % ENTRIES == 0 ? Limits{} : part_limits);
			}
		}
		if (burst_steps > 0 && step > burst_until && dice.part() < 1.0 / 320) {
			burst_until = step + burst_steps;
		}
		bool burst = burst_steps > 0 && step <= burst_until;
		double now_ms = (double)step * STEP_MS;

		for (Viewer& viewer : viewers) {
			// What the newest answer that came says: all the packets that had arrived when it was sent.
			uint64_t answers = viewer.heard_until;
			for (uint64_t at = viewer.heard_until + 1; at < step; at++) { // the client sends once a step
				if ((double)at * STEP_MS + viewer.phase + p_setting.round_trip > now_ms) {
					break;
				}
				if (!burst && dice.part() >= p_setting.loss) {
					answers = at;
				}
			}
			if (answers > viewer.heard_until) {
				viewer.heard_until = answers;
				double had_ms = (double)answers * STEP_MS + viewer.phase; // by the clock that comes counts in
				uint64_t largest = 0;
				for (Packet const& packet : viewer.under_way) {
					if (!packet.lost && packet.comes <= had_ms) {
						largest = std::max(largest, packet.number);
					}
				}
				std::erase_if(viewer.under_way, [&](Packet const& p_packet) {
					bool had = !p_packet.lost && p_packet.comes <= had_ms;
					bool lost = !had && p_packet.number < largest &&
					            (p_packet.number + 3 <= largest ||
					             now_ms - (double)p_packet.step * STEP_MS > p_setting.round_trip * 9 / 8 + STEP_MS);
					for (Datagram const& datagram : p_packet.datagrams) {
						if (had) {
							viewer.mails[datagram.entry].arrived((uint32_t)datagram.line.tick, p_setting.defects);
						} else if (lost) {
							viewer.mails[datagram.entry].was_lost((uint32_t)datagram.line.tick);
						}
					}
					return had || lost;
				});
			}
			if (p_setting.new_holder_at == step) {
				std::fill(viewer.mails.begin(), viewer.mails.end(), Mail{});
				viewer.under_way.clear();
			}

			// Who has not been told goes first, then what was lost: people before parts, the nearest first.
			std::vector<int> order[4];
			bool all_known = true;
			for (int entry = 0; entry < entries; entry++) {
				int part = entry % ENTRIES;
				Motion const& root = world.truth[entry - part][step];
				if (world.truth[entry].empty() || (part > 0 && root.word == LEFT)) {
					continue;
				}
				Mail const& mail = viewer.mails[entry];
				State state = mail.state(lines[entry]);
				all_known = all_known && (part > 0 || mail.known != 0);
				bool forgets = part == 0 && root.word == LEFT && p_setting.defects.left_is_forgotten;
				if (state == State::untold) {
					order[part == 0 ? 0 : 1].push_back(entry);
				} else if (state == State::told && mail.under_way < p_setting.copies && !forgets &&
				           mail.may_be_wrong(lines[entry],
				                             world.truth[entry][step + (part == 0 ? p_setting.ahead : 0)],
				                             part == 0 ? Limits{} : part_limits)) {
					order[part == 0 ? 2 : 3].push_back(entry);
				}
			}
			if (p_setting.new_holder_at != 0 && step > p_setting.new_holder_at && !all_known) {
				result.all_told_after = std::max(result.all_told_after, step - p_setting.new_holder_at);
			}
			int room = PACKETS_A_STEP * IN_A_PACKET - 1;
			std::vector<Datagram> datagrams;
			for (std::vector<int> const& rank : order) {
				for (int entry : rank) {
					if (room-- <= 0) {
						break;
					}
					viewer.mails[entry].send(lines[entry], p_setting.defects);
					datagrams.push_back({ entry, lines[entry].newest() });
				}
			}
			result.quiet_packets += step + 32 > p_setting.steps ? datagrams.size() : 0;
			size_t next = 0;
			// The viewer's own avatar goes in every step and is the first in it.
			for (bool first = true; first || next < datagrams.size(); first = false) {
				double held_up = dice.part() < 0.01 ? dice.part() * p_setting.held_up_ms : 0;
				Packet packet{ ++viewer.numbers,
					           step,
					           burst || dice.part() < p_setting.loss,
					           now_ms + std::min(held_up - 4 * std::log(1 - dice.part()), p_setting.late_most_ms),
					           {} };
				size_t many = std::min(datagrams.size() - next, (size_t)(IN_A_PACKET - (first ? 1 : 0)));
				packet.datagrams.assign(datagrams.begin() + next, datagrams.begin() + next + many);
				next += many;
				bytes += 55 + 103 * (many + (first ? 1 : 0));
				if (!packet.lost && many > 0) {
					viewer.to_come.push_back(packet);
				}
				viewer.under_way.push_back(std::move(packet));
			}

			double behind = p_setting.follows ? viewer.depth.advance(1) : p_setting.behind;
			double drawn_at = (double)step + 0.5 - behind;
			std::erase_if(viewer.to_come, [&](Packet const& p_packet) {
				if (p_packet.comes > now_ms + STEP_MS / 2) {
					return false;
				}
				viewer.depth.heard(p_packet.step);
				for (Datagram const& datagram : p_packet.datagrams) {
					Drawer& drawer = viewer.draws[datagram.entry];
					if (datagram.entry % ENTRIES == 0 && drawer.any() && drawer.newest().tick < datagram.line.tick) {
						viewer.depth.came(datagram.line.tick);
					}
					drawer.take(datagram.line, drawn_at);
				}
				return true;
			});
			if (step <= 64) {
				continue;
			}
			judged += &viewer == &viewers.front() ? 1 : 0;
			result.behind += behind;
			result.behind_most = std::max(result.behind_most, behind);
			size_t tick = (size_t)std::floor(drawn_at);
			for (int number = 0; number < p_setting.people; number++) {
				int entry = number * ENTRIES;
				std::vector<Motion> const& truth = world.truth[entry];
				Drawer const& drawer = viewer.draws[entry];
				bool unknown = !drawer.any() ||
				               departs(drawer.newest().at(step + p_setting.ahead), truth[step + p_setting.ahead], {});
				viewer.unknown_for[number] = unknown ? viewer.unknown_for[number] + 1 : 0;
				viewer.unknown[number] += viewer.unknown_for[number] > 3 ? 1 : 0;
				result.gap = std::max<uint64_t>(result.gap, viewer.unknown_for[number]);
				if (!drawer.any()) {
					viewer.off[number]++;
					continue;
				}
				std::array<Numbers, 6> knots;
				for (size_t index = 0; index < 6; index++) {
					knots[index] = netphys::drawing::numbers_of(truth[tick - 2 + index]);
				}
				Drawn drawn = drawer.draw(drawn_at);
				Drawn right = netphys::drawing::between(knots, drawn_at - (double)tick);
				double off = apart(drawn.at, right.at);
				result.off.push_back((float)off);
				result.fastest = std::max(result.fastest, std::hypot(drawn.rate[0], drawn.rate[2]) * 32 / 1e6);
				viewer.off[number] += off > (number < WITH_PARTS ? 5 : number < IN_THE_MIDDLE ? 25 : 50) ? 1 : 0;

				// The farthest off in the 12 ticks after a change, when no other follows in them.
				if (truth[tick].velocity != truth[tick - 1].velocity) {
					changed[number] = tick;
					viewer.worst_after[number] = 0;
				}
				viewer.worst_after[number] = std::max(viewer.worst_after[number], (float)off);
				if (changed[number] != 0 && tick == changed[number] + 12) {
					Codes before = truth[changed[number] - 1].velocity;
					Codes after = truth[tick].velocity;
					if (after == Codes{}) {
						result.stops.push_back(viewer.worst_after[number]);
					} else if (before != Codes{} && (int)before[0] * after[0] + (int)before[2] * after[2] < 0) {
						result.turns.push_back(viewer.worst_after[number]);
					}
				}

				for (int part = 2; part < ENTRIES && number < WITH_PARTS && truth[step].word != LEFT; part++) {
					Drawer const& hand = viewer.draws[entry + part];
					if (!hand.any()) {
						continue;
					}
					std::vector<Motion> const& hand_truth = world.truth[entry + part];
					for (size_t index = 0; index < 6; index++) {
						knots[index] = netphys::drawing::numbers_of(hand_truth[tick - 2 + index]);
					}
					Drawn is = hand.draw(drawn_at);
					Drawn should = netphys::drawing::between(knots, drawn_at - (double)tick);
					double length = 0;
					double turned = 0;
					for (size_t axis = 0; axis < 3; axis++) {
						is.at[axis] -= drawn.at[axis];
						should.at[axis] -= right.at[axis];
						length += is.at[axis] * is.at[axis];
						double other =
						    axis == 2 ? netphys::drawing::twist_near(is.at[5], should.at[5]) : is.at[3 + axis];
						turned = std::max(turned, std::abs(other - should.at[3 + axis]) / CODES_A_DEGREE);
					}
					length = std::sqrt(length);
					for (size_t axis = 0; axis < 3 && length > ARM_UM; axis++) {
						is.at[axis] *= ARM_UM / length;
					}
					Errors& errors = result.hands[world.does[entry + part][tick]];
					errors.centimetres.push_back((float)apart(is.at, should.at));
					errors.degrees.push_back((float)turned);
				}
			}
		}
	}

	uint64_t all_unknown = 0;
	uint64_t all_off = 0;
	for (Viewer const& viewer : viewers) {
		uint64_t viewer_off = 0;
		for (int number = 0; number < p_setting.people; number++) {
			all_unknown += viewer.unknown[number];
			viewer_off += viewer.off[number];
			result.known_pair = std::min(result.known_pair, 100 - 100.0 * viewer.unknown[number] / (double)judged);
			result.drawn_pair = std::min(result.drawn_pair, 100 - 100.0 * viewer.off[number] / (double)judged);
			Drawer const& drawer = viewer.draws[number * ENTRIES];
			bool left = world.truth[number * ENTRIES][p_setting.steps].word == LEFT;
			result.left_seen += left && (!drawer.any() || drawer.newest().word != LEFT) ? 1 : 0;
			for (int part = 0; part < (number < WITH_PARTS && !left ? ENTRIES : 1); part++) {
				int entry = number * ENTRIES + part;
				result.open += viewer.mails[entry].state(lines[entry]) != State::known ? 1 : 0;
				result.wrong_at_end +=
				    !viewer.draws[entry].any() || departs(viewer.draws[entry].newest().at(p_setting.steps),
				                                          world.truth[entry][p_setting.steps],
				                                          part == 0 ? Limits{} : part_limits)
				        ? 1
				        : 0;
			}
		}
		all_off += viewer_off;
		result.drawn_viewer =
		    std::min(result.drawn_viewer, 100 - 100.0 * (double)viewer_off / (double)(judged * p_setting.people));
	}
	result.behind /= (double)(judged * viewers.size());
	double checks = (double)(judged * p_setting.people * viewers.size());
	result.known = 100 - 100.0 * (double)all_unknown / checks;
	result.drawn = 100 - 100.0 * (double)all_off / checks;
	result.kilobits = (double)bytes * 8 / ((double)p_setting.steps * STEP_MS * (double)viewers.size());
	return result;
}

float share(std::vector<float>& r_values, double p_share) {
	if (r_values.empty()) {
		return 0;
	}
	size_t index = std::min(r_values.size() - 1, (size_t)((double)r_values.size() * p_share));
	std::nth_element(r_values.begin(), r_values.begin() + index, r_values.end());
	return r_values[index];
}

// All that must hold whatever is lost: in the end everybody knows everything, and then nothing more is sent.
void judge(Defects const& p_defects, bool p_print) {
	for (double loss : { 0.0, 0.01, 0.05, 0.3 }) {
		Setting setting;
		setting.loss = loss;
		setting.burst_ms = loss == 0 ? 0 : 100;
		setting.viewers = loss > 0.2 ? 16 : 4; // those who leave are all in one packet
		setting.late_most_ms = loss == 0 ? COVERED_MS : setting.late_most_ms;
		setting.defects = p_defects;
		Result result = run(setting);
		if (p_print) {
			std::printf("%.0f in 100 lost: drawn at most %.1f m a second, and %.1f cm off\n",
			            loss * 100,
			            result.fastest,
			            share(result.off, 1));
		}
		bool harsh = loss > 0.2;
		require(result.left_seen == 0, "somebody who left is still drawn at the end");
		require(harsh || result.wrong_at_end == 0,
		        "somebody is drawn wrong when all have stood still for four seconds");
		require(harsh || result.open == 0, "somebody does not know all when all have stood still for four seconds");
		require(harsh || result.quiet_packets == 0, "something is sent though everybody knows all");
		require(result.fastest <= 8, "somebody is drawn faster than twice running");
		require(loss > 0 || share(result.off, 1) < 13, "somebody is drawn off though nothing was lost");
	}
	if (p_print) {
		for (double late_most : { 0.0, COVERED_MS, 78.0, 1000.0 }) {
			Setting setting;
			setting.loss = 0;
			setting.late_most_ms = late_most;
			Result result = run(setting);
			std::printf(
			    "nothing lost, and at most %.0f ms late: %.1f cm off at most, and %llu of %zu checks beyond 13 cm\n",
			    late_most,
			    share(result.off, 1),
			    (unsigned long long)std::count_if(
			        result.off.begin(), result.off.end(), [](float p_off) { return p_off >= 13; }),
			    result.off.size());
		}
	}
	// The viewer may draw a line that is neither the known nor the newest.
	Lines lines;
	Mail mail;
	Limits limits{ 1000, 0 };
	Motion truth;
	for (int64_t place : { 0, 50000, 0 }) {
		truth.tick = truth.tick == 0 ? 10 : truth.tick + 1;
		truth.position[0] = place;
		lines.look(truth, limits);
		mail.send(lines, p_defects);
		if (truth.tick == 10) {
			mail.arrived(10, p_defects);
		}
	}
	require(mail.may_be_wrong(lines, truth, limits), "a viewer who may draw a line in between is taken to be right");
	mail.arrived(11, p_defects);
	require(mail.state(lines) == State::told, "an older line that arrived counts for the newest");
	mail.arrived(12, p_defects);
	require(mail.state(lines) == State::known, "the newest line arrived and is not known");
}

struct Link {
	double loss;
	double burst;
};

void print_farther_behind() {
	std::printf("\n64 people drawn farther behind the newest: within 5/25/50 cm: all, worst viewer, worst pair; cm "
	            "off: 99 in 100, worst\n"
	            "loss  burst   round trip   drawn behind |\n");
	for (Link const& link : { Link{ 0.01, 0 }, Link{ 0.05, 0 }, Link{ 0.05, 100 } }) {
		for (double round_trip : { 80.0, 200.0 }) {
			for (int behind : { 3, 4, 5, 6, 8 }) {
				Setting setting;
				setting.people = 64;
				setting.loss = link.loss;
				setting.burst_ms = link.burst;
				setting.round_trip = round_trip;
				setting.behind = behind;
				Result result = run(setting);
				std::printf("%4.0f  %3.0f ms  %6.0f ms   %6d ticks | %7.3f %7.3f %6.2f  %5.1f %6.1f\n",
				            link.loss * 100,
				            link.burst,
				            round_trip,
				            behind,
				            result.drawn,
				            result.drawn_viewer,
				            result.drawn_pair,
				            share(result.off, 0.99),
				            share(result.off, 1));
				std::fflush(stdout);
			}
		}
	}
}

// Other ways to have a tick more for the repair, over the same losses.
void print_ways() {
	struct Way {
		const char* name;
		int ahead;
		int behind;
		bool follows;
	};
	const Way ways[] = { { "A", 0, 3, false },
		                 { "B", 1, 3, false },
		                 { "C", 0, 4, false },
		                 { "A follows", 0, 3, true },
		                 { "D", 1, 3, true } };
	std::printf(
	    "\nA: a change is told in the tick in which it takes effect; B: a tick before; C: as A and drawn a tick "
	    "later; follows: drawn 3 to 8 ticks behind, by what comes late; D: B that follows\n"
	    "loss burst round trip people way | mean, most ticks behind | drawn all, worst viewer, worst pair | "
	    "99, worst cm | stopped 99, worst cm | turned back 99, worst cm | a hand waves, reaches, stops, 99 cm "
	    "| longest gap ms\n");
	for (int people : { 64, 24, 500 }) {
		for (Link const& link :
		     { Link{ 0, 0 }, Link{ 0.01, 0 }, Link{ 0.05, 0 }, Link{ 0.01, 100 }, Link{ 0.05, 100 } }) {
			for (double round_trip : { 20.0, 80.0, 200.0 }) {
				for (Way const& way : ways) {
					Setting setting;
					setting.people = people;
					setting.loss = link.loss;
					setting.burst_ms = link.burst;
					setting.round_trip = round_trip;
					setting.follows = way.follows;
					setting.behind = way.behind;
					setting.ahead = way.ahead;
					Result result = run(setting);
					std::printf("%2.0f %4.0f %4.0f %4d %-9s | %4.2f %4.2f | %7.3f %7.3f %6.2f | %5.1f %5.1f | %5.1f "
					            "%5.1f | %5.1f %5.1f | %5.1f %5.1f %5.1f | %4.0f\n",
					            link.loss * 100,
					            link.burst,
					            round_trip,
					            people,
					            way.name,
					            result.behind,
					            result.behind_most,
					            result.drawn,
					            result.drawn_viewer,
					            result.drawn_pair,
					            share(result.off, 0.99),
					            share(result.off, 1),
					            share(result.stops, 0.99),
					            share(result.stops, 1),
					            share(result.turns, 0.99),
					            share(result.turns, 1),
					            share(result.hands[WAVES].centimetres, 0.99),
					            share(result.hands[REACHES].centimetres, 0.99),
					            share(result.hands[STOPS].centimetres, 0.99),
					            (double)result.gap * STEP_MS);
					std::fflush(stdout);
				}
			}
		}
	}
}

// Whether telling a tick before and drawing a tick later are the same to a viewer: over many links, since the two draw
// other lots.
void print_same() {
	std::printf("\nB against C, 64 people, on average over 8 links, and the least and most of them\n");
	for (Link const& link : { Link{ 0.01, 0 }, Link{ 0.05, 0 } }) {
		for (double round_trip : { 80.0, 200.0 }) {
			for (int ahead : { 1, 0 }) {
				double sum = 0;
				double least = 100;
				double most = 0;
				for (uint64_t seed = 1; seed <= 8; seed++) {
					Setting setting;
					setting.people = 64;
					setting.loss = link.loss;
					setting.round_trip = round_trip;
					setting.ahead = ahead;
					setting.behind = 4 - ahead;
					setting.link_seed = seed;
					double drawn = run(setting).drawn;
					sum += drawn;
					least = std::min(least, drawn);
					most = std::max(most, drawn);
				}
				std::printf("%2.0f %4.0f %s | %7.3f (%7.3f to %7.3f)\n",
				            link.loss * 100,
				            round_trip,
				            ahead == 1 ? "B" : "C",
				            sum / 8,
				            least,
				            most);
				std::fflush(stdout);
			}
		}
	}
}

void print_tables() {
	std::printf("one copy at a time, drawn 3 ticks behind; past the newest state (b) goes on as the state says, (a) "
	            "along the curve's end slope\n"
	            "loss  burst   round trip  people  kbit/s | known within 4 ticks, worst pair, longest gap | (b) drawn "
	            "within 5/25/50 cm: all, worst viewer, worst pair; cm off: middle, 99, worst | (a) the same\n");
	const Link links[] = { { 0.01, 0 }, { 0.05, 0 }, { 0.01, 100 }, { 0.05, 100 } };
	for (Link const& link : links) {
		for (double round_trip : { 20.0, 80.0, 200.0 }) {
			for (int people : { 24, 64, 500 }) {
				std::printf("%4.0f  %3.0f ms  %6.0f ms  %7d ", link.loss * 100, link.burst, round_trip, people);
				for (bool by_end_slope : { false, true }) {
					Setting setting;
					setting.people = people;
					setting.round_trip = round_trip;
					setting.loss = link.loss;
					setting.burst_ms = link.burst;
					setting.by_end_slope = by_end_slope;
					Result result = run(setting);
					if (!by_end_slope) {
						std::printf(" %6.0f | %7.3f %6.2f %5.0f ms",
						            result.kilobits,
						            result.known,
						            result.known_pair,
						            (double)result.gap * STEP_MS);
					}
					std::printf(" | %7.3f %7.3f %6.2f  %4.1f %5.1f %6.1f",
					            result.drawn,
					            result.drawn_viewer,
					            result.drawn_pair,
					            share(result.off, 0.5),
					            share(result.off, 0.99),
					            share(result.off, 1));
				}
				std::printf("\n");
				std::fflush(stdout);
			}
		}
	}
	std::printf(
	    "\nthe farthest off after somebody stopped, and after they turned back, in cm: middle, 99 in 100, worst\n"
	    "loss  burst   round trip   drawn behind |  stopped              | turned back\n");
	for (Link const& link : { Link{ 0, 0 }, Link{ 0.01, 0 }, Link{ 0.05, 0 }, Link{ 0.05, 100 } }) {
		for (double round_trip : { 80.0, 200.0 }) {
			for (int behind : { 3, 0 }) {
				Setting setting;
				setting.people = 64;
				setting.loss = link.loss;
				setting.burst_ms = link.burst;
				setting.round_trip = round_trip;
				setting.behind = behind;
				Result result = run(setting);
				std::printf("%4.0f  %3.0f ms  %6.0f ms   %6d ticks | %6.1f %6.1f %6.1f | %6.1f %6.1f %6.1f\n",
				            link.loss * 100,
				            link.burst,
				            round_trip,
				            behind,
				            share(result.stops, 0.5),
				            share(result.stops, 0.99),
				            share(result.stops, 1),
				            share(result.turns, 0.5),
				            share(result.turns, 0.99),
				            share(result.turns, 1));
			}
		}
	}
	print_farther_behind();
	std::printf(
	    "\nhands of 24 people, off relative to the body: said with velocity and turning rate, or only with the body's "
	    "velocity; both within 5 mm and 1 degree\n"
	    "loss  round trip   said          kbit/s   does             cm off: middle, 99, worst   degrees: 99, worst\n");
	for (double loss : { 0.01, 0.05 }) {
		for (double round_trip : { 20.0, 80.0, 200.0 }) {
			for (bool parts_move : { true, false }) {
				Setting setting;
				setting.loss = loss;
				setting.round_trip = round_trip;
				setting.parts_move = parts_move;
				Result result = run(setting);
				for (int does = 0; does < DOES; does++) {
					Errors& errors = result.hands[does];
					std::printf("%4.0f  %6.0f ms   %-12s  %6.0f   %-14s  %6.2f %6.2f %6.1f   %6.2f %6.1f\n",
					            loss * 100,
					            round_trip,
					            parts_move ? "moving" : "as the body",
					            result.kilobits,
					            DOES_NAMES[does],
					            share(errors.centimetres, 0.5),
					            share(errors.centimetres, 0.99),
					            share(errors.centimetres, 1),
					            share(errors.degrees, 0.99),
					            share(errors.degrees, 1));
				}
			}
		}
	}
	std::printf("\n500 people cross to another holder at once\n");
	for (double loss : { 0.0, 0.05 }) {
		for (double round_trip : { 20.0, 200.0 }) {
			Setting setting;
			setting.people = 500;
			setting.loss = loss;
			setting.round_trip = round_trip;
			setting.new_holder_at = 600;
			setting.steps = 1000;
			Result result = run(setting);
			std::printf("  %.0f in 100 lost, %3.0f ms: everybody has arrived again after %.0f ms, answer included; the "
			            "longest gap was %.0f ms\n",
			            loss * 100,
			            round_trip,
			            (double)result.all_told_after * STEP_MS,
			            (double)result.gap * STEP_MS);
		}
	}
	std::printf("\n%zu bytes a mailbox, %zu for the lines of a thing\n", sizeof(Mail), sizeof(Lines));
}

// How much a larger turn delay gains: the authority tells of a root what it does so many ticks later (t+n), for n from
// 0 to 4, over the links of the comparison. Each viewer follows the link, or draws 3 ticks behind.
void print_ahead() {
	struct Row {
		double loss;
		double burst;
		double round_trip;
	};
	const Row rows[] = { { 0.01, 0, 20 },  { 0.01, 0, 80 },    { 0.01, 0, 200 },   { 0.05, 0, 80 },
		                 { 0.05, 0, 200 }, { 0.01, 100, 80 }, { 0.01, 100, 200 }, { 0.05, 100, 200 } };
	std::printf("\n64 people, t+n: drawn right in 100, all viewers, worst viewer, worst pair; mean ticks behind\n"
	            "loss burst round trip follows  n | all, worst viewer, worst pair | behind | 99, worst cm\n");
	for (bool follows : { true, false }) {
		for (Row const& row : rows) {
			for (int ahead = 0; ahead <= 4; ahead++) {
				Setting setting;
				setting.people = 64;
				setting.loss = row.loss;
				setting.burst_ms = row.burst;
				setting.round_trip = row.round_trip;
				setting.follows = follows;
				setting.behind = 3;
				setting.ahead = ahead;
				Result result = run(setting);
				std::printf("%2.0f %4.0f %4.0f %d %d | %7.3f %7.3f %6.2f | %4.2f | %5.1f %5.1f\n",
				            row.loss * 100,
				            row.burst,
				            row.round_trip,
				            follows ? 1 : 0,
				            ahead,
				            result.drawn,
				            result.drawn_viewer,
				            result.drawn_pair,
				            result.behind,
				            share(result.off, 0.99),
				            share(result.off, 1));
				std::fflush(stdout);
			}
		}
	}
}

// The same over 8 links, since one link draws one lot: the mean, and the least and most of them.
void print_ahead_links() {
	struct Row {
		double loss;
		double burst;
		double round_trip;
	};
	const Row rows[] = { { 0.01, 0, 20 },  { 0.01, 0, 80 },    { 0.01, 0, 200 },   { 0.05, 0, 80 },
		                 { 0.05, 0, 200 }, { 0.01, 100, 80 }, { 0.01, 100, 200 }, { 0.05, 100, 200 } };
	std::printf("\n64 people, t+n, each viewer follows the link, 8 links: drawn right in 100, mean (least to most); "
	            "the worst viewer's mean; mean ticks behind\n"
	            "loss burst round trip n | all | worst viewer | behind\n");
	for (Row const& row : rows) {
		for (int ahead = 0; ahead <= 4; ahead++) {
			double sum = 0;
			double least = 100;
			double most = 0;
			double viewer = 0;
			double behind = 0;
			for (uint64_t seed = 1; seed <= 8; seed++) {
				Setting setting;
				setting.people = 64;
				setting.loss = row.loss;
				setting.burst_ms = row.burst;
				setting.round_trip = row.round_trip;
				setting.follows = true;
				setting.ahead = ahead;
				setting.link_seed = seed;
				Result result = run(setting);
				sum += result.drawn;
				least = std::min(least, result.drawn);
				most = std::max(most, result.drawn);
				viewer += result.drawn_viewer;
				behind += result.behind;
			}
			std::printf("%2.0f %4.0f %4.0f %d | %7.3f (%7.3f to %7.3f) | %7.3f | %4.2f\n",
			            row.loss * 100,
			            row.burst,
			            row.round_trip,
			            ahead,
			            sum / 8,
			            least,
			            most,
			            viewer / 8,
			            behind / 8);
			std::fflush(stdout);
		}
	}
}

} // namespace

int main(int p_count, char** p_arguments) {
	std::string wanted = p_count > 1 ? p_arguments[1] : ""; // tables, which take long and are judged by the reader
	if (wanted == "tables") {
		print_tables();
		return 0;
	}
	if (wanted == "ways") {
		print_ways();
		return 0;
	}
	if (wanted == "ahead") {
		print_ahead();
		return 0;
	}
	if (wanted == "ahead_links") {
		print_ahead_links();
		return 0;
	}
	if (wanted == "same") {
		print_same();
		return 0;
	}
	judge({}, true);
	for (std::string const& problem : problems) {
		std::printf("people_mailbox_proof: FAIL  %s\n", problem.c_str());
	}
	bool passed = problems.empty();
	struct Control {
		const char* name;
		Defects defects;
		const char* must_say;
	};
	const Control controls[] = {
		{ "what was sent counts as known", { .sent_is_known = true }, "somebody who left is still drawn at the end" },
		{ "an older line that arrived counts",
		  { .any_arrival_counts = true },
		  "an older line that arrived counts for the newest" },
		{ "a line in between is forgotten",
		  { .doubt_forgotten = true },
		  "a viewer who may draw a line in between is taken to be right" },
		{ "the word that somebody left goes once",
		  { .left_is_forgotten = true },
		  "somebody who left is still drawn at the end" },
	};
	for (Control const& control : controls) {
		problems.clear();
		judge(control.defects, false);
		bool caught = std::find(problems.begin(), problems.end(), control.must_say) != problems.end();
		std::printf("people_mailbox_proof: %s  %s\n", caught ? "caught" : "NOT CAUGHT", control.name);
		passed = passed && caught;
	}
	std::printf("people_mailbox_proof: %s\n", passed ? "PASS" : "FAIL");
	return passed ? 0 : 1;
}

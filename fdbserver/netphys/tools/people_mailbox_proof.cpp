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

// Proves people_mailbox.h on a clock that is made up: people walk and turn, their hands wave, reach, stop and rest, and
// viewers are told of them over a link that loses packets both ways. It prints what each way of telling again costs and
// how often somebody is drawn wrong, and it plants the errors that it must see.
#include "fdbserver/netphys/people_mailbox.h"

#include <cmath>
#include <cstdio>
#include <deque>
#include <string>
#include <vector>

namespace {

using namespace netphys::mailbox;

constexpr double STEP_MS = 31.25;
constexpr int IN_A_PACKET = 11; // of 100 bytes, in a datagram of 1200
constexpr int PACKETS_A_STEP = 16; // the budget: 5 Mbit/s
constexpr int WITH_PARTS = 32; // the nearest people
constexpr int PARTS = 3;
constexpr uint16_t LEFT = 1u << 15;
constexpr double PI = 3.14159265358979;
constexpr double CODES_A_DEGREE = 32768.0 / 180;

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

constexpr int UNTIL_KNOWN = 1000;

// How many copies of what a viewer may not know are kept on their way.
struct Way {
	int roots = 1;
	int parts = 1;
	bool timers = false; // as it is today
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

struct Person {
	Place root = {};
	Codes velocity = {};
	uint16_t word = 7;
	Hand hands[PARTS];
	Motion truth[1 + PARTS];
	Lines lines[1 + PARTS];
};

struct Setting {
	int people = 24;
	double round_trip = 80;
	double loss = 0.01;
	double burst_ms = 0;
	Way way;
	bool reckoned = true; // parts turn by a rate, within a centimetre and two degrees
	bool walks = true;
	uint64_t steps = 1920;
	int viewers = 4;
	Defects defects = {};
};

struct Errors {
	std::vector<float> centimetres; // at the tick, with all that came for it
	std::vector<float> ahead; // the moment before, drawn on from the last step
	std::vector<float> degrees;
};

struct Result {
	double right = 0;
	double worst_viewer = 100;
	double worst_pair = 100;
	double kilobits = 0;
	double kilobits_roots = 0;
	uint64_t quiet_packets = 0; // sent about others in the last second, when nobody has moved for three
	uint64_t open = 0; // entries that aren't known at the end
	uint64_t wrong_at_end = 0;
	uint64_t left_seen = 0; // people who left and are still drawn at the end
	uint64_t left_most = 0; // steps until the last viewer knew that somebody had left
	Errors errors[DOES];
};

void move_hand(Hand& r_hand, int p_part, uint64_t p_step, bool p_walks, Dice& r_dice) {
	if (p_step >= r_hand.until || !p_walks) {
		r_hand.does = !p_walks || p_part == 0 ? RESTS : (Does)(r_dice.next() % DOES);
		r_hand.since = p_step;
		r_hand.turned_from = r_hand.turned;
		r_hand.turns = r_hand.turned > 0 ? -60 : 60;
		r_hand.until = p_step + (r_hand.does == REACHES ? 16 : r_hand.does == STOPS ? 12 : 48 + r_dice.next() % 64);
		for (size_t axis = 0; axis < 3; axis++) {
			r_hand.from[axis] = r_hand.at[axis];
			r_hand.way[axis] =
			    (r_dice.part() - 0.5) * 0.8 - (r_hand.does == RESTS ? r_hand.way[axis] : r_hand.at[axis]);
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
		break;
	}
	for (size_t axis = 0; axis < 3 && r_hand.does != RESTS; axis++) {
		r_hand.at[axis] = r_hand.from[axis] + r_hand.way[axis] * share;
	}
	r_hand.turned = r_hand.turned_from + r_hand.turns * share;
}

Motion part_truth(Person const& p_person, Hand const& p_hand, uint64_t p_step, bool p_reckoned, Dice& r_dice) {
	Motion motion;
	motion.tick = p_step;
	for (size_t axis = 0; axis < 3; axis++) {
		motion.position[axis] =
		    p_person.root[axis] + (int64_t)std::llround((p_hand.at[axis] + r_dice.noise() * 0.0004) * 1e6);
		motion.rotation[axis] =
		    (int16_t)std::lround((p_hand.turned * (axis == 1 ? 0.3 : 1) + r_dice.noise() * 0.1) * CODES_A_DEGREE);
	}
	if (p_hand.before.tick + 1 == p_step) {
		for (size_t axis = 0; axis < 3; axis++) {
			int64_t root_moved = netphys::player::step_root({}, p_person.velocity)[axis];
			int64_t moved = motion.position[axis] - p_hand.before.position[axis];
			// What is slower than 4 cm a second is the trembling of the tracker.
			moved = std::abs(moved - root_moved) < 1250 ? root_moved : moved;
			motion.velocity[axis] = (int16_t)std::lround((double)moved * 32767 / 1e6);
			int32_t turned = (int16_t)(uint16_t)(motion.rotation[axis] - p_hand.before.rotation[axis]);
			if (p_reckoned && std::abs(turned) >= 40) {
				motion.turning[axis] = (int16_t)std::clamp<int64_t>(turned * TURNING_PARTS, -32767, 32767);
			}
		}
	}
	return motion;
}

struct Datagram {
	int entry;
	uint32_t line;
};
struct Packet {
	uint64_t number;
	uint64_t step;
	bool arrives;
	std::vector<Datagram> datagrams;
};
struct Again { // the way it is today: at +1, +3 and +7, and all once a second
	uint64_t changed = 0;
	uint64_t sent = 0;
};
struct Viewer {
	std::vector<Mail> mails;
	std::vector<Again> again;
	std::vector<Motion> draws;
	std::vector<uint32_t> wrong_for;
	std::vector<uint32_t> wrong;
	std::deque<Packet> under_way;
	uint64_t numbers = 0;
	uint64_t heard_until = 0; // steps before it have been answered for, as the newest answer has it
	double phase = 0;
};

Result run(Setting const& p_setting) {
	Dice dice{ 77 };
	Result result;
	int entries = p_setting.people * (1 + PARTS);
	std::vector<Person> people(p_setting.people);
	std::vector<Viewer> viewers(p_setting.viewers);
	for (Viewer& viewer : viewers) {
		viewer.mails.resize(entries);
		viewer.again.resize(entries);
		viewer.draws.resize(entries);
		viewer.wrong_for.resize(p_setting.people);
		viewer.wrong.resize(p_setting.people);
		viewer.phase = dice.part() * STEP_MS;
	}
	Limits part_limits = p_setting.reckoned ? Limits{ 10000, 364 } : Limits{ 3000, 90 };
	uint64_t bytes = 0;
	uint64_t root_bytes = 0;
	uint64_t burst_until = 0;
	uint64_t burst_steps = (uint64_t)std::llround(p_setting.burst_ms / STEP_MS);
	uint64_t still_from = p_setting.steps - 128;
	uint64_t leaves_at = p_setting.steps / 2;
	std::vector<char> answered_lost(p_setting.steps + 1);

	for (uint64_t step = 1; step <= p_setting.steps; step++) {
		bool moves = p_setting.walks && step < still_from;
		for (int number = 0; number < p_setting.people; number++) {
			Person& person = people[number];
			if (!moves) {
				person.velocity = {};
			} else if (dice.part() < 1.0 / 32) {
				bool stands = dice.part() < 0.4;
				double angle = dice.part() * 2 * PI;
				person.velocity = stands ? Codes{}
				                         : netphys::player::velocity_of((int16_t)(std::cos(angle) * 32000),
				                                                        (int16_t)(std::sin(angle) * 32000));
			}
			if (step == leaves_at && number % 8 == 7) {
				person.word = LEFT;
			}
			person.velocity = person.word == LEFT ? Codes{} : person.velocity;
			person.root = netphys::player::step_root(person.root, person.velocity);
			person.truth[0] = { step, person.root, person.velocity, {}, {}, person.word };
			person.lines[0].look(person.truth[0], {});
			for (int part = 0; part < PARTS && number < WITH_PARTS && person.word != LEFT; part++) {
				Hand& hand = person.hands[part];
				move_hand(hand, part, step, moves, dice);
				Motion truth = part_truth(person, hand, step, p_setting.reckoned, dice);
				hand.before = truth;
				person.truth[1 + part] = truth;
				person.lines[1 + part].look(truth, part_limits);
			}
		}

		if (burst_steps > 0 && step > burst_until && dice.part() < 1.0 / 320) {
			burst_until = step + burst_steps;
		}
		bool burst = burst_steps > 0 && step <= burst_until;

		for (Viewer& viewer : viewers) {
			// What the newest answer that came says: all the packets that had arrived when it was sent.
			double now_ms = (double)step * STEP_MS;
			uint64_t answers = viewer.heard_until;
			for (uint64_t at = viewer.heard_until + 1; at < step; at++) { // the client sends once a step
				double sent_ms = (double)at * STEP_MS + viewer.phase;
				if (sent_ms + p_setting.round_trip / 2 > now_ms) {
					break;
				}
				if (!burst && dice.part() >= p_setting.loss) {
					answers = at;
				}
			}
			if (answers > viewer.heard_until) {
				viewer.heard_until = answers;
				double had_ms = (double)answers * STEP_MS + viewer.phase - p_setting.round_trip / 2;
				uint64_t largest = 0;
				for (Packet const& packet : viewer.under_way) {
					if (packet.arrives && (double)packet.step * STEP_MS <= had_ms) {
						largest = std::max(largest, packet.number);
					}
				}
				std::erase_if(viewer.under_way, [&](Packet const& p_packet) {
					bool had = p_packet.arrives && (double)p_packet.step * STEP_MS <= had_ms;
					bool lost = !had && p_packet.number < largest &&
					            (p_packet.number + 3 <= largest ||
					             now_ms - (double)p_packet.step * STEP_MS > p_setting.round_trip * 9 / 8);
					for (Datagram const& datagram : p_packet.datagrams) {
						if (had) {
							viewer.mails[datagram.entry].arrived(datagram.line, p_setting.defects);
						} else if (lost) {
							viewer.mails[datagram.entry].was_lost(datagram.line);
						}
					}
					return had || lost;
				});
			}

			// Who has not been told goes first, then who may not know: people before parts, the nearest first.
			std::vector<int> order[4];
			for (int number = 0; number < p_setting.people; number++) {
				Person const& person = people[number];
				for (int part = 0; part < (number < WITH_PARTS && person.word != LEFT ? 1 + PARTS : 1); part++) {
					int entry = number * (1 + PARTS) + part;
					Mail const& mail = viewer.mails[entry];
					State state = mail.state(person.lines[part]);
					bool told_again = false;
					if (state == State::told &&
					    mail.under_way < (part == 0 ? p_setting.way.roots : p_setting.way.parts)) {
						bool goes = person.word == LEFT && p_setting.defects.left_is_forgotten;
						told_again = !goes && mail.may_be_wrong(person.lines[part],
						                                        person.truth[part],
						                                        part == 0 ? Limits{} : part_limits);
					}
					if (p_setting.way.timers) {
						Again const& again = viewer.again[entry];
						uint64_t since = step - again.changed;
						uint64_t turn = (step + (uint64_t)number) % 32;
						told_again = since == 1 || since == 3 || since == 7 || turn < 2;
					}
					if (state == State::untold) {
						order[part == 0 ? 0 : 1].push_back(entry);
					} else if (told_again) {
						order[part == 0 ? 2 : 3].push_back(entry);
					}
				}
			}
			int room = PACKETS_A_STEP * IN_A_PACKET - 1;
			std::vector<Datagram> datagrams;
			for (std::vector<int> const& rank : order) {
				for (int entry : rank) {
					if (room-- <= 0) {
						break;
					}
					Lines const& lines = people[entry / (1 + PARTS)].lines[entry % (1 + PARTS)];
					Mail& mail = viewer.mails[entry];
					if (mail.state(lines) == State::untold) {
						viewer.again[entry].changed = step;
					}
					mail.send(lines, p_setting.defects);
					datagrams.push_back({ entry, (uint32_t)lines.newest().tick });
					root_bytes += entry % (1 + PARTS) == 0 ? 103 : 0;
				}
			}
			result.quiet_packets += step + 32 > p_setting.steps ? datagrams.size() : 0;
			// The viewer's own avatar goes in every step and is the first in it.
			size_t next = 0;
			for (bool first = true; first || next < datagrams.size(); first = false) {
				Packet packet{ ++viewer.numbers, step, !burst && dice.part() >= p_setting.loss, {} };
				size_t many = std::min(datagrams.size() - next, (size_t)(IN_A_PACKET - (first ? 1 : 0)));
				packet.datagrams.assign(datagrams.begin() + next, datagrams.begin() + next + many);
				next += many;
				bytes += 55 + 103 * (many + (first ? 1 : 0));
				if (first) { // the moment before anything of this step comes
					for (int number = 0; number < std::min(p_setting.people, WITH_PARTS); number++) {
						for (int part = 1; part < PARTS && step > 64 && moves && people[number].word != LEFT; part++) {
							Motion const& drawn = viewer.draws[number * (1 + PARTS) + 1 + part];
							Motion const& truth = people[number].truth[1 + part];
							double off = 0;
							Motion there = drawn.at(step);
							for (size_t axis = 0; axis < 3; axis++) {
								off += std::pow((double)(there.position[axis] - truth.position[axis]) / 1e4, 2);
							}
							result.errors[people[number].hands[part].does].ahead.push_back((float)std::sqrt(off));
						}
					}
				}
				if (packet.arrives) {
					for (Datagram const& datagram : packet.datagrams) {
						Motion const* line =
						    people[datagram.entry / (1 + PARTS)].lines[datagram.entry % (1 + PARTS)].of_tick(
						        datagram.line);
						Motion& drawn = viewer.draws[datagram.entry];
						if (line != nullptr && line->tick >= drawn.tick) {
							drawn = *line;
						}
					}
				}
				viewer.under_way.push_back(std::move(packet));
			}

			for (int number = 0; number < p_setting.people; number++) {
				Person const& person = people[number];
				Motion const& drawn = viewer.draws[number * (1 + PARTS)];
				bool wrong = drawn.tick == 0 || departs(drawn.at(step), person.truth[0], {});
				viewer.wrong_for[number] = wrong ? viewer.wrong_for[number] + 1 : 0;
				viewer.wrong[number] += viewer.wrong_for[number] > 3 ? 1 : 0;
				if (person.word == LEFT && drawn.word != LEFT) {
					result.left_most = std::max(result.left_most, step - leaves_at);
				}
				for (int part = 1; part < PARTS && number < WITH_PARTS && step > 64 && moves && person.word != LEFT;
				     part++) {
					Motion there = viewer.draws[number * (1 + PARTS) + 1 + part].at(step);
					Motion const& truth = person.truth[1 + part];
					double off = 0;
					double turned = 0;
					for (size_t axis = 0; axis < 3; axis++) {
						off += std::pow((double)(there.position[axis] - truth.position[axis]) / 1e4, 2);
						turned = std::max(turned,
						                  std::abs((int16_t)(uint16_t)(there.rotation[axis] - truth.rotation[axis])) /
						                      CODES_A_DEGREE);
					}
					result.errors[person.hands[part].does].centimetres.push_back((float)std::sqrt(off));
					result.errors[person.hands[part].does].degrees.push_back((float)turned);
				}
			}
		}
	}

	uint64_t all_wrong = 0;
	for (Viewer const& viewer : viewers) {
		uint64_t wrong = 0;
		for (int number = 0; number < p_setting.people; number++) {
			wrong += viewer.wrong[number];
			result.worst_pair =
			    std::min(result.worst_pair, 100 - 100.0 * viewer.wrong[number] / (double)p_setting.steps);
			result.wrong_at_end += viewer.wrong_for[number] > 0 ? 1 : 0;
			result.left_seen += people[number].word == LEFT && viewer.draws[number * (1 + PARTS)].word != LEFT ? 1 : 0;
			for (int part = 0; part < (number < WITH_PARTS && people[number].word != LEFT ? 1 + PARTS : 1); part++) {
				Mail const& mail = viewer.mails[number * (1 + PARTS) + part];
				Motion there = viewer.draws[number * (1 + PARTS) + part].at(p_setting.steps);
				result.wrong_at_end += part > 0 && departs(there, people[number].truth[part], part_limits) ? 1 : 0;
				result.open += mail.state(people[number].lines[part]) != State::known ? 1 : 0;
			}
		}
		all_wrong += wrong;
		result.worst_viewer =
		    std::min(result.worst_viewer, 100 - 100.0 * (double)wrong / (double)(p_setting.steps * p_setting.people));
	}
	result.right = 100 - 100.0 * (double)all_wrong / (double)(p_setting.steps * p_setting.people * viewers.size());
	double seconds = (double)p_setting.steps * STEP_MS / 1000 * (double)viewers.size();
	result.kilobits = (double)bytes * 8 / 1000 / seconds;
	result.kilobits_roots = (double)root_bytes * 8 / 1000 / seconds;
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
void judge(Defects const& p_defects) {
	for (double loss : { 0.01, 0.05, 0.3 }) {
		for (Way way : { Way{ 1, 1 }, Way{ 3, 1 }, Way{ UNTIL_KNOWN, UNTIL_KNOWN } }) {
			Setting setting;
			setting.loss = loss;
			setting.burst_ms = 100;
			setting.way = way;
			setting.defects = p_defects;
			Result result = run(setting);
			bool harsh = loss > 0.2;
			require(result.left_seen == 0, "somebody who left is still drawn at the end");
			require(harsh || result.wrong_at_end == 0,
			        "somebody is drawn wrong when all have stood still for four seconds");
			require(harsh || result.open == 0, "somebody does not know all when all have stood still for four seconds");
			require(harsh || result.quiet_packets == 0, "something is sent though everybody knows all");
		}
	}
	// The viewer may draw a line that is neither the known nor the newest.
	Lines lines;
	Mail mail;
	Limits limits{ 1000, 0 };
	Motion truth;
	truth.tick = 10;
	lines.look(truth, limits);
	mail.send(lines, p_defects);
	mail.arrived(10, p_defects);
	truth.tick = 11;
	truth.position[0] = 50000;
	lines.look(truth, limits);
	mail.send(lines, p_defects);
	truth.tick = 12;
	truth.position[0] = 0;
	lines.look(truth, limits);
	mail.send(lines, p_defects);
	require(mail.may_be_wrong(lines, truth, limits), "a viewer who may draw a line in between is taken to be right");
	mail.arrived(11, p_defects);
	require(mail.state(lines) == State::told, "an older line that arrived counts for the newest");
	mail.arrived(12, p_defects);
	require(mail.state(lines) == State::known, "the newest line arrived and is not known");
}

} // namespace

int main() {
	judge({});
	std::printf(
	    "copies kept on their way: today +1 +3 +7 and each second | A 1 | B until known | roots until known, parts 1 | "
	    "roots 3, parts 1 | roots 3, parts 2\n"
	    "of each: roots right within 4 ticks in 100 of all checks, and of the worst pair\x27s; kbit/s a viewer\n"
	    "loss  burst   round trip  people\n");
	struct Link {
		double loss;
		double burst;
	};
	const Link links[] = { { 0.01, 0 }, { 0.05, 0 }, { 0.05, 100 } };
	const Way WAYS[] = {
		{ 1, 1, true }, { 1, 1 }, { UNTIL_KNOWN, UNTIL_KNOWN }, { UNTIL_KNOWN, 1 }, { 3, 1 }, { 3, 2 }
	};
	for (Link const& link : links) {
		for (double round_trip : { 20.0, 80.0, 200.0 }) {
			for (int people : { 24, 64, 500 }) {
				std::printf("%4.0f  %3.0f ms  %6.0f ms  %7d ", link.loss * 100, link.burst, round_trip, people);
				for (Way way : WAYS) {
					Setting setting{ people, round_trip, link.loss, link.burst, way };
					Result result = run(setting);
					std::printf(" | %7.3f %6.2f %5.0f", result.right, result.worst_pair, result.kilobits);
				}
				std::printf("\n");
				std::fflush(stdout);
			}
		}
	}
	std::printf("\nhands of 24 people: B with 3 mm and half a degree, and C, which turns them on as well, with 1 cm "
	            "and 2 degrees\n"
	            "loss  round trip     kbit/s   does            centimetres off: middle, 99, worst    just before a "
	            "step comes     degrees: 99, worst\n");
	for (double loss : { 0.01, 0.05 }) {
		for (double round_trip : { 20.0, 80.0, 200.0 }) {
			for (int kind = 0; kind < 4; kind++) {
				bool reckoned = kind % 2 == 1;
				Setting setting{ 24,      round_trip, loss, 0, kind < 2 ? Way{ UNTIL_KNOWN, UNTIL_KNOWN } : Way{ 3, 1 },
					             reckoned };
				Result result = run(setting);
				for (int does = 0; does < DOES; does++) {
					Errors& errors = result.errors[does];
					std::printf(
					    "%4.0f  %6.0f ms  %-5s %7.0f   %-14s  %6.2f %6.2f %6.2f   %6.2f %6.2f %6.2f   %6.2f %6.2f\n",
					    loss * 100,
					    round_trip,
					    kind == 0   ? "B"
					    : kind == 1 ? "C"
					    : kind == 2 ? "3+1"
					                : "3+1 C",
					    result.kilobits,
					    DOES_NAMES[does],
					    share(errors.centimetres, 0.5),
					    share(errors.centimetres, 0.99),
					    share(errors.centimetres, 1),
					    share(errors.ahead, 0.5),
					    share(errors.ahead, 0.99),
					    share(errors.ahead, 1),
					    share(errors.degrees, 0.99),
					    share(errors.degrees, 1));
				}
			}
		}
	}
	std::printf("\n%zu bytes a mailbox, %zu for the lines of a thing. For 2,000 people with parts of the nearest 40: "
	            "%.1f MB for 24 viewers, %.1f MB for 500\n",
	            sizeof(Mail),
	            sizeof(Lines),
	            (2000 + 120) * 24.0 * sizeof(Mail) / 1e6 + 8000.0 * sizeof(Lines) / 1e6,
	            (2000 + 120) * 500.0 * sizeof(Mail) / 1e6 + 8000.0 * sizeof(Lines) / 1e6);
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
		judge(control.defects);
		bool caught = std::find(problems.begin(), problems.end(), control.must_say) != problems.end();
		std::printf("people_mailbox_proof: %s  %s\n", caught ? "caught" : "NOT CAUGHT", control.name);
		passed = passed && caught;
	}
	std::printf("people_mailbox_proof: %s\n", passed ? "PASS" : "FAIL");
	return passed ? 0 : 1;
}

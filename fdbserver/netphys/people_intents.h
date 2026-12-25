/*
 * people_intents.h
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

// When a receiver is told of a person: when it would otherwise be wrong about them. Whoever has an avatar of tick t
// steps it on by itself, with step_root and the velocity in it, and is right for as long as the person goes on as they
// went. The sender keeps what it last sent to each receiver, does the same, and sends when the truth is another. A
// change is sent again on the next step and two after that, and everybody once a second, because a datagram may be
// lost.
//
// A change goes at once, however far the person is. The rings (sight_rings.h) say how soon after it the next one may.
// No Flow and no clock: the host counts the steps, 32 a second, and may skip some.
#ifndef FDBSERVER_NETPHYS_PEOPLE_INTENTS_H
#define FDBSERVER_NETPHYS_PEOPLE_INTENTS_H

#include "fdbserver/netphys/player_packets.h"
#include "fdbserver/netphys/sight_rings.h"

#include <cstdint>
#include <cstdlib>
#include <vector>

namespace netphys::intents {

// How long after a change its state goes again: a burst of loss is seldom as long.
// [players.avatar_repeated_after_ticks]
constexpr uint64_t REPEATED_AFTER_STEPS[] = { 1, 3, 7 };
constexpr uint32_t REPEATS = 3;
constexpr uint64_t KEYFRAME_EVERY_STEPS = 32; // [players.avatar_keyframe_ticks]
// How long the host goes on telling of somebody who has left: until three keyframes of theirs have gone.
constexpr uint64_t LEFT_TOLD_STEPS = 3 * KEYFRAME_EVERY_STEPS + REPEATED_AFTER_STEPS[REPEATS - 1];
constexpr int64_t PART_OFF_MOST_UM = 3000;
constexpr int32_t PART_TURNED_MOST_CODES = 90; // about half a degree of the swing

struct Defects {
	bool no_repeats = false;
	bool no_keyframes = false;
	bool change_swallowed = false; // a change is taken to be sent, and is not
	bool everything = false; // the receiver steps nothing itself
};

// Where a receiver takes something to be, p_ticks after it was at p_from with this velocity: step_root so many times.
inline player::Place stepped(player::Place p_from, player::Codes const& p_velocity, uint64_t p_ticks) {
	player::Place once = player::step_root({}, p_velocity);
	for (size_t axis = 0; axis < p_from.size(); axis++) {
		// A step is at most a metre, and nobody is unheard of for so many ticks that this overflows.
		p_from[axis] = player::detail::add_saturated(p_from[axis], once[axis] * (int64_t)p_ticks);
	}
	return p_from;
}

struct State {
	player::Avatar avatar;
	uint64_t epoch = 0; // of the island that says it
};

// What a receiver that was last sent p_sent takes the person to be at p_tick, which is not before it.
inline player::Avatar believed(State const& p_sent, uint64_t p_tick) {
	player::Avatar avatar = p_sent.avatar;
	avatar.root = stepped(avatar.root, avatar.velocity, p_tick - avatar.tick);
	avatar.tick = p_tick;
	return avatar;
}

// Whether a keyframe is due. Each goes in two steps running: of who stands still nothing else comes, and at 5 lost in a
// hundred three single ones in a row are lost too often, after which a receiver takes the person away.
inline bool keyframe_due(uint64_t p_sent_at, uint64_t p_step, uint32_t p_number) {
	return sight::turn_since(p_sent_at, p_step, KEYFRAME_EVERY_STEPS, p_number) ||
	       (p_step > p_sent_at &&
	        (p_step + KEYFRAME_EVERY_STEPS - p_number % KEYFRAME_EVERY_STEPS) % KEYFRAME_EVERY_STEPS == 1);
}

// When the state of the last change is to go again.
struct Repeats {
	uint64_t changed_at = 0;
	uint32_t left = 0;

	void begin(uint64_t p_step, Defects const& p_defects) {
		changed_at = p_step;
		left = p_defects.no_repeats ? 0 : REPEATS;
	}
	bool due(uint64_t p_step) {
		if (left == 0 || p_step < changed_at + REPEATED_AFTER_STEPS[REPEATS - left]) {
			return false;
		}
		left--;
		return true;
	}
};

// What one receiver was told of one person: a viewer, or a host that steps a neighbour's people meanwhile.
class Told {
public:
	uint32_t ring = sight::RING_LAST; // of the last look, for the band between two rings

	bool known() const { return told; }
	State const& last() const { return sent; }

	// Whether to send the receiver the person's state in this step. The answer is taken to be sent. A receiver that is
	// no viewer has ring 0.
	bool look(uint32_t p_ring, State const& p_now, uint64_t p_step, Defects const& p_defects = {}) {
		bool first = !told;
		bool other_ring = !first && p_ring != ring; // farther too: the viewer is to know at once that no parts come
		ring = p_ring;
		bool leaves = !first && p_now.avatar.parts == player::PARTS_LEFT && sent.avatar.parts != player::PARTS_LEFT;
		bool wrong = first || differs(p_now);
		uint32_t number = p_now.avatar.player;
		bool may_again = first || p_step >= repeats.changed_at + sight::RING_EVERY_STEPS[p_ring];
		bool changed = leaves || other_ring || (may_again && (wrong || unrepeated));
		bool repeated = !changed && repeats.due(p_step);
		bool keyframe = !first && !p_defects.no_keyframes && keyframe_due(sent_at, p_step, number);
		if (!changed && !repeated && !keyframe && !p_defects.everything) {
			return false;
		}
		bool swallowed = p_defects.change_swallowed && !first && (changed || repeated) && !keyframe;
		if (changed) {
			repeats.begin(p_step, p_defects);
			unrepeated = false;
		} else {
			unrepeated =
			    unrepeated || wrong; // it went early, in the place of another, and has repeats of its own to come
		}
		told = true;
		sent = p_now;
		sent_at = p_step;
		return !swallowed;
	}

private:
	bool differs(State const& p_now) const {
		player::Avatar const& now = p_now.avatar;
		player::Avatar const& then = sent.avatar;
		return p_now.epoch != sent.epoch || now.zone != then.zone || now.tick < then.tick ||
		       now.velocity != then.velocity || now.parts != then.parts || believed(sent, now.tick).root != now.root;
	}

	State sent;
	uint64_t sent_at = 0;
	Repeats repeats;
	bool unrepeated = false;
	bool told = false;
};

// The same for a tracked part, but with a little room: a head is never quite still. It is asked once for all the
// viewers of a step, who are in ring 0 and miss none; one that comes to see the person is sent every part anyhow.
class PartTold {
public:
	// Whether the part is to be sent in this step.
	bool look(player::TrackedPart const& p_now, uint64_t p_step, Defects const& p_defects = {}) {
		bool first = !told;
		bool changed = first || differs(p_now);
		if (changed) {
			repeats.begin(p_step, p_defects);
			told = true;
		}
		bool repeated = !changed && repeats.due(p_step);
		bool keyframe = !first && !p_defects.no_keyframes && keyframe_due(sent_at, p_step, p_now.player);
		if (!changed && !repeated && !keyframe && !p_defects.everything) {
			return false;
		}
		sent = p_now;
		sent_at = p_step;
		return true;
	}

private:
	bool differs(player::TrackedPart const& p_now) const {
		if (p_now.zone != sent.zone || p_now.tick < sent.tick) {
			return true;
		}
		player::Place place = stepped(sent.position, sent.velocity, p_now.tick - sent.tick);
		for (size_t axis = 0; axis < place.size(); axis++) {
			// The codes of a turn wrap, and then it is sent though it hardly turned.
			if (std::abs(place[axis] - p_now.position[axis]) > PART_OFF_MOST_UM ||
			    std::abs((int32_t)sent.rotation[axis] - p_now.rotation[axis]) > PART_TURNED_MOST_CODES) {
				return true;
			}
		}
		return false;
	}

	player::TrackedPart sent;
	uint64_t sent_at = 0;
	Repeats repeats;
	bool told = false;
};

} // namespace netphys::intents

#endif // FDBSERVER_NETPHYS_PEOPLE_INTENTS_H

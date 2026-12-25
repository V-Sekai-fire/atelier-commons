/*
 * tick_catch_up.h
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

#ifndef FDBSERVER_NETPHYS_TICK_CATCH_UP_H
#define FDBSERVER_NETPHYS_TICK_CATCH_UP_H

#include "fdbserver/netphys/NetphysCore.h"
#include "fdbserver/netphys/NetphysHold.h"

#include <algorithm>
#include <cstdint>
#include <iterator>
#include <vector>

// A tick is one commit, and it takes the world as many of the guest's steps on as 64ths of a second have passed since
// the tick before. The guest lets a held cube go no faster than 1.25 times its hand (guests/avbd HOLD_LEAD), so a world
// that falls behind real time loses its cubes from hands that walk.
namespace netphys::catch_up {

// A world that can't make up for more than this in a tick goes slower, and that is to be said.
inline constexpr int STEPS_A_TICK_MOST = 4;

struct Due {
	int steps = 1;
	uint64_t lost = 0; // steps that were owed and are not made
};

// The steps of a tick that begins at p_now. r_stepped_to is the time the world has been stepped to, and what is left of
// a step stays owed. While an island is silent nothing moves in it, so that time isn't owed. r_unmade is the steps of
// an earlier tick that ended before the world was stepped.
inline Due due(uint64_t& r_stepped_to, uint64_t p_now, bool p_was_silent, int& r_unmade) {
	uint64_t passed = p_now > r_stepped_to ? (p_now - r_stepped_to) / TICK_PERIOD_US : 0;
	uint64_t owed = passed + (uint64_t)r_unmade;
	r_unmade = 0;
	if (p_was_silent || owed == 0) {
		r_stepped_to = p_now;
		return Due{};
	}
	r_stepped_to += passed * TICK_PERIOD_US;
	Due steps;
	steps.steps = (int)std::min<uint64_t>(owed, STEPS_A_TICK_MOST);
	steps.lost = owed - (uint64_t)steps.steps;
	return steps;
}

struct Stepped {
	int awake = 0; // after the last step, or less than 0 when the guest failed
	bool settled = false; // a cube sleeps after the tick and has moved in it: its place is new all the same
};

// The ops of the tick belong to its end, where a push says the hand is, so the last step takes them. r_previous gets
// the poses a step before the last ones: a frame's velocity is the motion between the two.
template <class Core>
Stepped step(Core& r_core,
             HeldHands& r_held,
             std::vector<WorldOp> const& p_ops,
             int p_steps,
             std::vector<CubePose>& r_poses,
             std::vector<CubePose>& r_previous,
             uint64_t& r_digest) {
	Stepped stepped;
	std::vector<CubePose> const before = r_poses;
	for (int index = 0; index < p_steps && stepped.awake >= 0; index++) {
		r_previous = r_poses;
		std::vector<WorldOp> ops = islandTickOps(r_held, index + 1 == p_steps ? p_ops : std::vector<WorldOp>());
		stepped.awake = r_core.stepWorldTick(ops, r_poses, r_digest);
	}
	for (size_t cube = 0; cube < std::min(before.size(), r_poses.size()); cube++) {
		bool moved = !std::equal(std::begin(before[cube].pos), std::end(before[cube].pos), r_poses[cube].pos) ||
		             !std::equal(std::begin(before[cube].quat), std::end(before[cube].quat), r_poses[cube].quat);
		stepped.settled = stepped.settled || (moved && (r_poses[cube].flags & 1u) != 0);
	}
	return stepped;
}

// A tick in the ghosts' log: ENTRY_VERSION as u32, the guest it was made with (the first 16 letters of its SHA-256,
// filled up with zeros), the count of its steps as u32, and its ops as serializeWorldOps has them. An owner and its
// ghosts have one world only when they are of one version and one guest.
inline constexpr uint32_t ENTRY_VERSION = 0x3254504E; // "NPT2". The entries before it began with the count of ops.
inline constexpr size_t ENTRY_GUEST_BYTES = 16, ENTRY_HEAD_BYTES = 8 + ENTRY_GUEST_BYTES;

inline ByteString guest_of_entry(ByteView p_guest) {
	ByteString named(p_guest.substr(0, ENTRY_GUEST_BYTES));
	named.resize(ENTRY_GUEST_BYTES, '\0');
	return named;
}
inline ByteString log_entry(ByteView p_guest, std::vector<WorldOp> const& p_ops, int p_steps) {
	uint8_t number[4];
	world_wire::putU32(number, ENTRY_VERSION);
	ByteString entry((const char*)number, sizeof number);
	entry += guest_of_entry(p_guest);
	world_wire::putU32(number, (uint32_t)p_steps);
	entry.append((const char*)number, sizeof number);
	return entry + serializeWorldOps(p_ops);
}
// The steps of an entry, or 0 for one that a ghost with p_guest can't take.
inline int steps_of_entry(ByteView p_guest, ByteView p_entry) {
	const uint8_t* bytes = (const uint8_t*)p_entry.data();
	if (p_entry.size() < ENTRY_HEAD_BYTES + 4 || world_wire::getU32(bytes) != ENTRY_VERSION ||
	    p_entry.substr(4, ENTRY_GUEST_BYTES) != ByteView(guest_of_entry(p_guest))) {
		return 0;
	}
	uint32_t steps = world_wire::getU32(bytes + 4 + ENTRY_GUEST_BYTES);
	return steps <= (uint32_t)STEPS_A_TICK_MOST ? (int)steps : 0;
}

inline constexpr int REPLAY_FAILED = -1, REPLAY_REFUSED = -2;

// A ghost takes a logged tick as the owner took it, its holds too. An empty p_entry is a tick that was not logged, one
// step with no ops: a ghost that took an island over made up for the gap with those. Less than 0 when it isn't taken.
template <class Core>
int replay(Core& r_core,
           HeldHands& r_held,
           ByteView p_guest,
           ByteView p_entry,
           std::vector<CubePose>& r_poses,
           uint64_t& r_digest) {
	int steps = p_entry.empty() ? 1 : steps_of_entry(p_guest, p_entry);
	if (steps == 0) {
		return REPLAY_REFUSED;
	}
	std::vector<WorldOp> ops;
	if (!p_entry.empty()) {
		ops = deserializeWorldOps(p_entry.substr(ENTRY_HEAD_BYTES));
	}
	replayHoldOps(r_held, ops);
	for (int before = steps - 1; before > 0; before--) {
		if (r_core.stepWorldTick(islandTickOps(r_held, {}), r_poses, r_digest) < 0) {
			return REPLAY_FAILED;
		}
	}
	return r_core.stepWorldTick(ops, r_poses, r_digest);
}

} // namespace netphys::catch_up

#endif

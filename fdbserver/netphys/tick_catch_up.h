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

// A tick in the ghosts' log: its ops, and after them the count of its steps when it isn't one.
inline ByteString log_entry(std::vector<WorldOp> const& p_ops, int p_steps) {
	ByteString entry = serializeWorldOps(p_ops);
	if (p_steps != 1) {
		uint8_t count[4];
		world_wire::putU32(count, (uint32_t)p_steps);
		entry.append((const char*)count, sizeof count);
	}
	return entry;
}
inline int steps_of_entry(ByteView p_entry) {
	size_t ops = p_entry.size() < 4 ? 0 : world_wire::getU32((const uint8_t*)p_entry.data());
	size_t at = 4 + ops * (size_t)world_wire::OP_BYTES;
	return p_entry.size() < at + 4
	           ? 1
	           : std::clamp((int)world_wire::getU32((const uint8_t*)p_entry.data() + at), 1, STEPS_A_TICK_MOST);
}

// A ghost takes a logged tick as the owner took it, its holds too. Less than 0 when the guest failed.
template <class Core>
int replay(Core& r_core, HeldHands& r_held, ByteView p_entry, std::vector<CubePose>& r_poses, uint64_t& r_digest) {
	int before = steps_of_entry(p_entry) - 1;
	std::vector<WorldOp> ops = deserializeWorldOps(p_entry);
	replayHoldOps(r_held, ops);
	for (; before > 0; before--) {
		if (r_core.stepWorldTick(islandTickOps(r_held, {}), r_poses, r_digest) < 0) {
			return -1;
		}
	}
	return r_core.stepWorldTick(ops, r_poses, r_digest);
}

} // namespace netphys::catch_up

#endif

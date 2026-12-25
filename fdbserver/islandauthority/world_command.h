/*
 * world_command.h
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

// What an island tells its physics world, and what the world answers: the seam between the island's tick
// (island_machine.h) and the physics (island_physics.h). It names neither the guest nor Flow.
#ifndef FDBSERVER_ISLANDAUTHORITY_WORLD_COMMAND_H
#define FDBSERVER_ISLANDAUTHORITY_WORLD_COMMAND_H

#include "fdbserver/netphys/NetphysWire.h"
#include "fdbserver/netphys/netphys_motion_sample.h"

#include <cstdint>
#include <vector>

namespace island_authority {

// `reset` starts a new world of `gid` cubes, and `place` puts a cube of it at rest. `move` gives a cube the velocity
// and the spin its pose has. `take` starts a hand at the cube, `hand` is where the holder's last push has it, and
// `let_go` leaves the cube to the world at the pose's velocity.
struct WorldCommand {
	enum class Kind { reset, place, move, take, hand, let_go };
	Kind kind = Kind::reset;
	uint32_t gid = 0;
	netphys::EntityPacket pose;
};

// A cube as the world has it after a tick. The velocity is of the last step, as it is on the wire.
struct WorldCube {
	uint32_t gid = 0;
	bool asleep = false;
	int64_t position[3] = { 0, 0, 0 };
	int16_t velocity[3] = { 0, 0, 0 };
	int16_t rotation[3] = { 0, 0, 0 };
	int16_t angular_velocity[3] = { 0, 0, 0 };
	bool operator==(WorldCube const&) const = default;
};

struct WorldTick {
	std::vector<WorldCube> cubes; // by gid
	uint64_t digest = 0; // the guest's own, over its whole state
};

// A prop's payload begins with its angular velocity (NetphysSnapshot.h frameOfCubeMotion).
constexpr size_t SPIN_BYTES = 6;
inline int16_t spin_of(netphys::EntityPacket const& p_pose, int p_axis) {
	size_t at = (size_t)p_axis * 2;
	return (int16_t)(uint16_t)(p_pose.payload[at] | (p_pose.payload[at + 1] << 8));
}
inline void set_spin(netphys::EntityPacket& r_pose, int p_axis, int16_t p_code) {
	size_t at = (size_t)p_axis * 2;
	r_pose.payload[at] = (uint8_t)(uint16_t)p_code;
	r_pose.payload[at + 1] = (uint8_t)((uint16_t)p_code >> 8);
}

// A cube as its rows have it when a holder takes the island, and who holds it, or 0.
struct WorldStart {
	uint32_t gid = 0;
	uint32_t controller = 0;
	netphys::EntityPacket pose;
};

// Where the guest is told to put a cube that the island does not have: a million kilometres away, on the floor.
constexpr int64_t NOWHERE_MICROMETRES = 1000000000000000;
constexpr int64_t NOWHERE_APART_MICROMETRES = 10000000;
constexpr int64_t NOWHERE_HEIGHT_MICROMETRES = 100000;

// The guest's steps in a tick of the island, and the most in one that makes up for ticks the world was late for.
constexpr int STEPS_A_TICK = 2;
constexpr int STEPS_A_TICK_MOST = 4;

// Where the hand of a push will be when the tick is shown that the push's steps make, if it goes on as it goes. That is
// STEPS_A_TICK after the push. The guest takes a hand to be there at the first of p_steps and one step further at each
// after it, so it is given the hand moved by the difference. Without this a carried cube is shown a step behind its
// hand: 9 cm at 6 m/s.
inline netphys::EntityPacket hand_as_shown(netphys::EntityPacket const& p_push, int p_steps) {
	netphys::EntityPacket hand = p_push;
	for (int axis = 0; axis < 3; axis++) {
		double moves = netphys_velocity_um_per_tick_from_code(p_push.vel[axis]);
		hand.posUm[axis] += (int64_t)(moves * (STEPS_A_TICK - (p_steps - 1)));
	}
	return hand;
}

// The commands of an island's first tick under a new holder, a function of the rows alone: each cube at its committed
// place, going on with its committed velocity and spin, or in a hand when somebody holds it. The guest numbers its
// cubes from 1 with none left out, so a gid that has no row is put nowhere. p_cubes is by gid, ascending.
inline std::vector<WorldCommand> commands_of_new_world(std::vector<WorldStart> const& p_cubes) {
	using Kind = WorldCommand::Kind;
	std::vector<WorldCommand> commands;
	if (p_cubes.empty()) {
		return commands;
	}
	std::vector<WorldCommand> afterwards;
	commands.push_back(WorldCommand{ Kind::reset, p_cubes.back().gid, {} });
	uint32_t next = 1;
	for (WorldStart const& cube : p_cubes) {
		for (; next < cube.gid; next++) {
			WorldCommand nowhere{ Kind::place, next, {} };
			nowhere.pose.posUm[0] = NOWHERE_MICROMETRES + (int64_t)next * NOWHERE_APART_MICROMETRES;
			nowhere.pose.posUm[1] = NOWHERE_HEIGHT_MICROMETRES;
			commands.push_back(nowhere);
		}
		next = cube.gid + 1;
		commands.push_back(WorldCommand{ Kind::place, cube.gid, cube.pose });
		bool moves = false;
		for (int axis = 0; axis < 3; axis++) {
			moves = moves || cube.pose.vel[axis] != 0 || spin_of(cube.pose, axis) != 0;
		}
		if (cube.controller != 0) {
			// The hand goes on from the cube with the velocity of the holder's last push, until the next one.
			afterwards.push_back(WorldCommand{ Kind::take, cube.gid, cube.pose });
			afterwards.push_back(WorldCommand{ Kind::hand, cube.gid, cube.pose });
		} else if (moves) {
			afterwards.push_back(WorldCommand{ Kind::move, cube.gid, cube.pose });
		}
	}
	commands.insert(commands.end(), afterwards.begin(), afterwards.end());
	return commands;
}

} // namespace island_authority

#endif

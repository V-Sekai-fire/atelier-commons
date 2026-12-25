/*
 * island_world.h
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

// The physics world of one island: the guest that netphysd runs (guests/avbd), on the role's run loop. The guest is
// data: the row ("island_guest") names it by the SHA-256 of its bytes, which are the asset rows that seed writes. With
// no such row an island has no world, and a cube is where its holder's last push put it.
//
// A step of the world is a coroutine that gives the run loop back every SLICE_INSTRUCTIONS guest instructions. The
// number is of instructions and not of time, so a run in the simulator is the same run each time.
#ifndef FDBSERVER_ISLANDAUTHORITY_ISLAND_WORLD_H
#define FDBSERVER_ISLANDAUTHORITY_ISLAND_WORLD_H

#include "fdbclient/NativeAPI.h"
#include "fdbserver/islandauthority/island_machine.h"
#include "fdbserver/netphys/FlowRV.h"
#include "fdbserver/netphys/NetphysCore.h"
#include "fdbserver/netphys/RelEngine.h"
#include "flow/flow.h"

#include <cstdint>
#include <string>
#include <vector>

namespace island_authority {

inline std::string guest_key() {
	return netphys::releng::encodeTuple({ "island_guest" });
}

struct IslandWorld {
	static constexpr uint64_t SLICE_INSTRUCTIONS = 1000000;
	static constexpr uint64_t STEP_INSTRUCTIONS_MOST = 8000000000;
	// The guest's step is 1/64 s, and the island's tick is 1/32 s.
	static constexpr int STEPS_A_TICK = 2;

	netphys::FlowRV machine;
	std::vector<netphys::CubePose> poses; // by gid, as of the last step
	std::vector<netphys::CubePose> poses_before; // and of the one before it
	uint64_t steps = 0;

	// Loads the guest and runs it to where it waits for its first input. False when it does not get there.
	Future<bool> begin(std::vector<uint8_t> p_program);
	// One tick: a new world when the commands begin with one, then two steps, of which the first takes the commands.
	// The cubes as they are after it, or nothing when the guest failed.
	Future<Optional<std::vector<IslandMachine::WorldCube>>> tick(std::vector<IslandMachine::WorldCommand> p_commands);

private:
	Future<bool> run();
	Future<bool> feed(std::vector<netphys::WorldOp> p_operations);
	bool read_poses();
};

// The guest that the pointer row names, read a page to a transaction, or nothing when no row names one or the bytes
// are not the ones it names.
Future<std::vector<uint8_t>> read_guest(Database p_database);

} // namespace island_authority

#endif

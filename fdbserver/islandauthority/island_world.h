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

// The physics world of one island on the role's run loop: island_physics.h, a slice at a time, with everything else the
// process has to do between the slices. The guest is data: the row ("island_guest") names it by the SHA-256 of its
// bytes, which are the asset rows that seed writes. With no such row an island has no world, and a cube is where its
// holder's last push put it.
#ifndef FDBSERVER_ISLANDAUTHORITY_ISLAND_WORLD_H
#define FDBSERVER_ISLANDAUTHORITY_ISLAND_WORLD_H

#include "fdbclient/NativeAPI.h"
#include "fdbserver/islandauthority/island_physics.h"
#include "fdbserver/islandauthority/world_command.h"
#include "fdbserver/netphys/RelEngine.h"
#include "flow/flow.h"

#include <string>
#include <vector>

namespace island_authority {

inline std::string guest_key() {
	return netphys::releng::encodeTuple({ "island_guest" });
}

struct IslandWorld {
	IslandPhysics physics;

	// Reads the guest that the pointer row names, a page to a transaction, and runs it to where it waits for its first
	// input. False when no row names one, when its bytes are not the ones named, or when it does not get there.
	Future<bool> begin(Database p_database);
	// One tick of the island, or nothing when the guest failed. One tick at a time: the last must have ended.
	Future<Optional<WorldTick>> tick(std::vector<WorldCommand> p_commands, int p_steps);

private:
	Future<bool> run();
};

} // namespace island_authority

#endif

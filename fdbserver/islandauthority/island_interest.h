/*
 * island_interest.h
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

// Which of an island's cubes a viewer is handed in a tick: halo 0 of the visibility check (NetphysVisCheck.h),
// entered at 50 m and kept to 52 m, by world-space distance from where the viewer stands.
//
// A viewer stands at the cube with the lowest gid that its player controls. It does not stand between its
// cubes, so it does not move when another of them does, and it jumps only when it lets that cube go. A viewer
// whose player controls no cube stands nowhere, and is handed every held cube and every build of the island.
//
// A cube of a neighbouring island is judged by the same distance from the same place: the viewer's own position at the
// tick that is delivered, and the cube's at the neighbour's tick that is delivered with it. An instance has it from
// the neighbour's holder (island_machine.h, NeighbourLive). A viewer that stands nowhere is handed no cube of a
// neighbour.
#ifndef FDBSERVER_ISLANDAUTHORITY_ISLAND_INTEREST_H
#define FDBSERVER_ISLANDAUTHORITY_ISLAND_INTEREST_H

#include "fdbserver/islandauthority/island_relay.h"
#include "fdbserver/netphys/NetphysVisCheck.h"

#include <cstdint>
#include <optional>
#include <set>
#include <utility>
#include <vector>

namespace island_authority {

inline netphys::vischeck::Point point_of(CubeSeen const& p_cube) {
	return netphys::vischeck::Point{ p_cube.position[0], p_cube.position[1], p_cube.position[2] };
}

// `p_cubes` is by gid, so the first that the player controls is the one with the lowest gid.
inline std::optional<netphys::vischeck::Point> viewer_stands(uint32_t p_player, std::vector<CubeSeen> const& p_cubes) {
	if (p_player != 0) {
		for (CubeSeen const& cube : p_cubes) {
			if (cube.controller == p_player) {
				return point_of(cube);
			}
		}
	}
	return std::nullopt;
}

// The held cubes and the builds of the island that the viewer is handed, by gid. `r_seen` is what it was handed the
// tick before, and becomes what it is handed now.
inline std::vector<CubeSeen> island_sees(std::optional<netphys::vischeck::Point> const& p_viewer,
                                         std::vector<CubeSeen> const& p_cubes,
                                         std::set<uint32_t>& r_seen) {
	std::vector<CubeSeen> handed;
	std::set<uint32_t> now_seen;
	for (CubeSeen const& cube : p_cubes) {
		if (cube.controller == 0 && !cube.built) {
			continue;
		}
		bool sees = true;
		if (p_viewer.has_value()) {
			netphys::vischeck::Peer peer{ cube.gid, point_of(cube), 0, r_seen.contains(cube.gid) };
			sees = netphys::vischeck::sees(*p_viewer, peer, 0);
		}
		if (sees) {
			handed.push_back(cube);
			now_seen.insert(cube.gid);
		}
	}
	r_seen = now_seen;
	return handed;
}

// Whether a cube is within halo 1 of any of the others.
inline bool in_halo1(CubeSeen const& p_cube, std::vector<CubeSeen> const& p_others, int64_t p_radius) {
	for (CubeSeen const& other : p_others) {
		if (netphys::vischeck::withinUm(point_of(p_cube), point_of(other), p_radius)) {
			return true;
		}
	}
	return false;
}

// The cubes of a neighbouring island that the viewer is handed, by gid. `p_seen` is what it was handed the tick
// before, by zone and gid, and what it is handed now is added to `r_now_seen`.
inline std::vector<CubeSeen> neighbour_sees(std::optional<netphys::vischeck::Point> const& p_viewer,
                                            uint32_t p_zone,
                                            std::vector<CubeSeen> const& p_cubes,
                                            std::set<std::pair<uint32_t, uint32_t>> const& p_seen,
                                            std::set<std::pair<uint32_t, uint32_t>>& r_now_seen) {
	std::vector<CubeSeen> handed;
	if (!p_viewer.has_value()) {
		return handed;
	}
	for (CubeSeen const& cube : p_cubes) {
		netphys::vischeck::Peer peer{ cube.gid, point_of(cube), 0, p_seen.contains({ p_zone, cube.gid }) };
		if (netphys::vischeck::sees(*p_viewer, peer, 0)) {
			handed.push_back(cube);
			r_now_seen.insert({ p_zone, cube.gid });
		}
	}
	return handed;
}

} // namespace island_authority

#endif

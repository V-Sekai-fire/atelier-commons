/*
 * island_players.h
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

// People on the tick in the role: netphys/people_on_tick.h with the role's defects, and the rows that keep where each
// person stands.
#ifndef FDBSERVER_ISLANDAUTHORITY_ISLAND_PLAYERS_H
#define FDBSERVER_ISLANDAUTHORITY_ISLAND_PLAYERS_H

#include "fdbserver/islandauthority/island_relay.h"
#include "fdbserver/netphys/NetphysScene.h"
#include "fdbserver/netphys/RelEngine.h"
#include "fdbserver/netphys/people_on_tick.h"

#include <cstdint>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace island_authority {

inline netphys::people::Defects people_defects(PlantedDefects const& p_defects) {
	netphys::people::Defects defects;
	defects.stale_move_taken = p_defects.stale_move_taken;
	defects.part_without_sub_index = p_defects.part_without_sub_index;
	defects.avatar_beyond_halo = p_defects.avatar_beyond_halo;
	defects.cut_at_52 = p_defects.far_unseen;
	defects.ring_left_out = p_defects.middle_ring_unseen;
	defects.one_never_sent = p_defects.last_numbers_starved;
	defects.gone_never_said = p_defects.leaving_unsaid;
	defects.losses_unheard = p_defects.losses_unheard;
	defects.took_effect = [&p_defects](const char* p_name) { p_defects.took_effect(p_name); };
	return defects;
}

// Where a person stood at the last tick of the committed span: the tuple ("person", zone, player) -> the root,
// 3 x i64 big-endian. It is written only with a span, in its transaction.
inline std::string people_prefix(uint32_t p_zone) {
	return netphys::releng::encodeTuple({ "person", std::to_string(p_zone) });
}
inline std::string person_key(uint32_t p_zone, uint32_t p_player) {
	std::string digits = std::to_string(p_player);
	return netphys::releng::encodeTuple(
	    { "person", std::to_string(p_zone), std::string(10 - digits.size(), '0') + digits });
}
inline std::string person_value(netphys::player::Place const& p_root) {
	std::string value;
	for (int64_t axis : p_root) {
		value += netphys::keys::valueU64((uint64_t)axis);
	}
	return value;
}
inline std::optional<netphys::player::Place> parse_person(std::string_view p_value) {
	if (p_value.size() != 24) {
		return std::nullopt;
	}
	netphys::player::Place root;
	for (size_t axis = 0; axis < 3; axis++) {
		root[axis] = (int64_t)netphys::keys::parseU64(p_value.substr(8 * axis, 8));
	}
	return root;
}

// Where new players enter an island: about the first cube of its scene, on the guest's floor, which is at height 0.
// An island with no scene has none, and its players enter at the origin.
inline std::vector<netphys::player::Place> start_points_about(std::vector<netphys::scene::Place> const& p_scene) {
	constexpr int64_t NEAR_UM = 1000000;
	constexpr int64_t FAR_UM = 1500000;
	std::vector<netphys::player::Place> points;
	if (p_scene.empty()) {
		return points;
	}
	int64_t x = p_scene.front().micrometres[0];
	int64_t z = p_scene.front().micrometres[2];
	for (int64_t side : { NEAR_UM, -NEAR_UM }) {
		points.push_back({ x + side, 0, z + FAR_UM });
		points.push_back({ x + side, 0, z - FAR_UM });
		points.push_back({ x + FAR_UM, 0, z + side });
		points.push_back({ x - FAR_UM, 0, z + side });
	}
	return points;
}

} // namespace island_authority

#endif

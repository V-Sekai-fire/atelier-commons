/*
 * island_zones.h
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

// The zones the island authority may hold, as rows an operator writes: the tuple ("island_zone", the zone as ten
// digits) -> the zone's place, u32 big-endian. On a real network an island's edge listens on the edge's first port
// plus its zone's place, and its discovery on the discovery's first port plus it, so no two zones share a place.
// The place is in the row and not counted from the rows, so that a zone that is added moves no other zone's port.
#ifndef FDBSERVER_NETPHYS_ISLAND_ZONES_H
#define FDBSERVER_NETPHYS_ISLAND_ZONES_H

#include "fdbserver/netphys/NetphysKeys.h"
#include "fdbserver/netphys/RelEngine.h"

#include <cstdint>
#include <optional>
#include <string>
#include <string_view>

namespace island_authority {

struct IslandZone {
	uint32_t zone = 0;
	uint32_t place = 0;
	bool operator==(IslandZone const&) const = default;
};

constexpr int ISLAND_ZONES_MOST = 1000;

inline std::string ten_digits(uint32_t p_value) {
	std::string text = std::to_string(p_value);
	return std::string(10 - text.size(), '0') + text;
}
inline std::string zones_prefix() {
	return netphys::releng::encodeTuple({ "island_zone" });
}
inline std::string zone_key(uint32_t p_zone) {
	return netphys::releng::encodeTuple({ "island_zone", ten_digits(p_zone) });
}
inline std::string zone_value(uint32_t p_place) {
	return netphys::keys::valueU32(p_place);
}
inline std::optional<IslandZone> parse_zone_row(std::string const& p_key, std::string_view p_value) {
	if (p_key.size() != zone_key(0).size() || p_value.size() != 4) {
		return std::nullopt;
	}
	IslandZone row;
	for (char digit : netphys::releng::decodeTrailingElement(p_key, zones_prefix())) {
		if (digit < '0' || digit > '9') {
			return std::nullopt;
		}
		row.zone = row.zone * 10 + (uint32_t)(digit - '0');
	}
	row.place = (uint32_t)netphys::keys::parseU64(p_value);
	return row;
}

} // namespace island_authority

#endif

/*
 * player_vectors_reader.cpp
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

// Holds fdbserver/netphys/player_packets.h to player_vectors.json: each packet decodes to the fields written beside
// it and encodes back to its bytes, each refused packet is refused, and each step and relayed part comes out as
// written. The file has one vector to a line, and a line is read by the names in it.

#include "fdbserver/netphys/player_packets.h"

#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <string>
#include <vector>

using namespace netphys::player;

namespace {

int problems = 0;

void require(bool p_holds, std::string const& p_what) {
	if (!p_holds) {
		std::printf("%s\n", p_what.c_str());
		problems++;
	}
}

// The text after "name": in a line, or empty.
std::string after(std::string const& p_line, std::string const& p_name) {
	std::string label = "\"" + p_name + "\": ";
	size_t at = p_line.find(label);
	return at == std::string::npos ? "" : p_line.substr(at + label.size());
}
std::string text(std::string const& p_line, std::string const& p_name) {
	std::string rest = after(p_line, p_name);
	return rest.empty() || rest[0] != '"' ? "" : rest.substr(1, rest.find('"', 1) - 1);
}
// The numbers of a field, whether it is one or a list, as digits or as quoted digits.
std::vector<std::string> numbers(std::string const& p_line, std::string const& p_name) {
	std::string rest = after(p_line, p_name);
	rest = rest.substr(0, rest.empty() ? 0 : rest.find_first_of(rest[0] == '[' ? "]" : ",}"));
	std::vector<std::string> found;
	for (size_t at = rest.find_first_of("-0123456789"); at != std::string::npos;) {
		size_t end = rest.find_first_not_of("-0123456789", at);
		found.push_back(rest.substr(at, end == std::string::npos ? end : end - at));
		at = end == std::string::npos ? end : rest.find_first_of("-0123456789", end);
	}
	return found;
}
uint64_t whole(std::string const& p_line, std::string const& p_name) {
	std::vector<std::string> found = numbers(p_line, p_name);
	require(found.size() == 1, "no one number " + p_name + " in: " + p_line);
	return found.empty() ? 0 : std::strtoull(found[0].c_str(), nullptr, 10);
}
Place place(std::string const& p_line, std::string const& p_name) {
	std::vector<std::string> found = numbers(p_line, p_name);
	require(found.size() == 3, "no three numbers " + p_name + " in: " + p_line);
	Place read = {};
	for (size_t axis = 0; axis < 3 && axis < found.size(); axis++) {
		read[axis] = std::strtoll(found[axis].c_str(), nullptr, 10);
	}
	return read;
}
Codes codes(std::string const& p_line, std::string const& p_name) {
	Place wide = place(p_line, p_name);
	return { (int16_t)wide[0], (int16_t)wide[1], (int16_t)wide[2] };
}
std::vector<uint8_t> bytes(std::string const& p_hex) {
	std::vector<uint8_t> read;
	for (size_t at = 0; at + 1 < p_hex.size(); at += 2) {
		read.push_back((uint8_t)std::strtoul(p_hex.substr(at, 2).c_str(), nullptr, 16));
	}
	return read;
}

void check_packet(std::string const& p_line) {
	std::string kind = text(p_line, "kind");
	std::string name = kind + ", " + text(p_line, "name");
	std::vector<uint8_t> raw = bytes(text(p_line, "hex"));
	uint8_t again[netphys::ENTITY_PACKET_BYTES] = {};
	uint32_t zone = (uint32_t)whole(p_line, "zone");
	uint32_t player = (uint32_t)whole(p_line, "player");
	uint64_t tick = whole(p_line, "tick");
	bool decoded = false;
	bool same = false;
	if (kind == "move") {
		std::vector<std::string> direction = numbers(p_line, "direction");
		Move wanted{ zone,
			         player,
			         tick,
			         (int16_t)std::atoi(direction.at(0).c_str()),
			         (int16_t)std::atoi(direction.at(1).c_str()),
			         (uint16_t)whole(p_line, "parts") };
		Move read;
		decoded = decode_move(raw.data(), raw.size(), read);
		same = read == wanted;
		encode_move(wanted, again);
	} else if (kind == "avatar") {
		Avatar wanted{ zone,
			           player,
			           place(p_line, "position_um"),
			           codes(p_line, "velocity"),
			           whole(p_line, "hlc"),
			           tick,
			           (uint16_t)whole(p_line, "parts"),
			           whole(p_line, "input_tick") };
		Avatar read;
		decoded = decode_avatar(raw.data(), raw.size(), read);
		same = read == wanted;
		encode_avatar(wanted, again);
	} else if (kind == "tracked_part" && text(p_line, "from") == "client") {
		ClientPart wanted{ zone,
			               player,
			               (uint32_t)whole(p_line, "part"),
			               place(p_line, "position_um"),
			               codes(p_line, "velocity"),
			               codes(p_line, "rotation"),
			               place(p_line, "root_um"),
			               tick };
		ClientPart read;
		decoded = decode_client_part(raw.data(), raw.size(), read);
		same = read == wanted;
		encode_client_part(wanted, again);
	} else if (kind == "tracked_part") {
		TrackedPart wanted{ zone,
			                player,
			                (uint32_t)whole(p_line, "part"),
			                place(p_line, "position_um"),
			                codes(p_line, "velocity"),
			                codes(p_line, "rotation"),
			                whole(p_line, "hlc"),
			                tick };
		TrackedPart read;
		decoded = decode_tracked_part(raw.data(), raw.size(), read);
		same = read == wanted;
		encode_tracked_part(wanted, again);
	}
	require(decoded, name + ": refused");
	require(same, name + ": a field is not the one written");
	require(raw == std::vector<uint8_t>(again, again + sizeof again), name + ": the fields encode to other bytes");
}

void check_refused(std::string const& p_line) {
	std::vector<uint8_t> raw = bytes(text(p_line, "hex"));
	TrackedPart part;
	ClientPart own_part;
	Avatar avatar;
	Move move;
	bool from_client = text(p_line, "from") == "client";
	bool taken = from_client ? decode_client_part(raw.data(), raw.size(), own_part) ||
	                               decode_move(raw.data(), raw.size(), move)
	                         : decode_tracked_part(raw.data(), raw.size(), part) ||
	                               decode_avatar(raw.data(), raw.size(), avatar);
	require(!taken, "taken, and it must be refused: " + text(p_line, "name"));
}

void check_step(std::string const& p_line) {
	std::vector<std::string> direction = numbers(p_line, "direction");
	Codes velocity =
	    velocity_of((int16_t)std::atoi(direction.at(0).c_str()), (int16_t)std::atoi(direction.at(1).c_str()));
	require(velocity == codes(p_line, "velocity"), "another velocity: " + p_line);
	require(step_root(place(p_line, "root_um"), velocity) == place(p_line, "after_um"), "another root: " + p_line);
}

void check_part(std::string const& p_line) {
	ClientPart part;
	part.root = place(p_line, "client_root_um");
	part.position = place(p_line, "client_um");
	Place root = place(p_line, "root_um");
	Place stands = place_by_root(part, root);
	Codes velocity = codes(p_line, "client_velocity");
	keep_in_reach(root, codes(p_line, "root_velocity"), stands, velocity);
	require(stands == place(p_line, "position_um"), "another place: " + p_line);
	require(velocity == codes(p_line, "velocity"), "another velocity: " + p_line);
}

} // namespace

int main(int p_count, char** p_arguments) {
	std::ifstream file(p_count > 1 ? p_arguments[1] : "");
	std::string line;
	std::string section;
	int packets = 0, refused = 0, steps = 0, parts = 0;
	while (std::getline(file, line)) {
		if (line.rfind("  \"", 0) == 0) {
			section = line.substr(3, line.find('"', 3) - 3);
		} else if (line.rfind("    {", 0) == 0) {
			if (section == "packets") {
				check_packet(line);
				packets++;
			} else if (section == "refused") {
				check_refused(line);
				refused++;
			} else if (section == "steps") {
				check_step(line);
				steps++;
			} else if (section == "parts") {
				check_part(line);
				parts++;
			}
		}
	}
	std::printf("%d packets, %d refused, %d steps, %d parts, %d problems\n", packets, refused, steps, parts, problems);
	bool read_all = packets > 0 && refused > 0 && steps > 0 && parts > 0;
	std::printf("%s\n", problems == 0 && read_all ? "PASS" : "FAIL");
	return problems == 0 && read_all ? 0 : 1;
}

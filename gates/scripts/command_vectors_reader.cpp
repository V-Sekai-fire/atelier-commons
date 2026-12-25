/*
 * command_vectors_reader.cpp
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

// Holds the island authority's commands (session_wire.h) to command_vectors.json: each command
// decodes to the fields written beside it and encodes back to its bytes, and each refused packet is refused. The file
// has one vector to a line, and a line is read by the names in it.

#include "fdbserver/netphys/NetphysWire.h"
#include "fdbserver/netphys/session_wire.h"

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <string>
#include <vector>

using namespace island_authority;

namespace {

int problems = 0;

void require(bool p_holds, std::string const& p_what) {
	if (!p_holds) {
		std::printf("%s\n", p_what.c_str());
		problems++;
	}
}

// A field's value as it is written, without its quotes, or empty.
std::string text(std::string const& p_line, std::string const& p_name) {
	std::string label = "\"" + p_name + "\": ";
	size_t at = p_line.find(label);
	if (at == std::string::npos) {
		return "";
	}
	at += label.size();
	return p_line[at] == '"' ? p_line.substr(at + 1, p_line.find('"', at + 1) - at - 1)
	                         : p_line.substr(at, p_line.find_first_of(",}", at) - at);
}
uint64_t whole(std::string const& p_line, std::string const& p_name) {
	std::string digits = text(p_line, p_name);
	require(!digits.empty(), "no " + p_name + " in: " + p_line);
	return digits[0] == '-' ? (uint64_t)std::strtoll(digits.c_str(), nullptr, 10)
	                        : std::strtoull(digits.c_str(), nullptr, 10);
}
std::vector<uint8_t> bytes(std::string const& p_hex) {
	std::vector<uint8_t> read;
	for (size_t at = 0; at + 1 < p_hex.size(); at += 2) {
		read.push_back((uint8_t)std::strtoul(p_hex.substr(at, 2).c_str(), nullptr, 16));
	}
	return read;
}

uint32_t session_type(std::string const& p_command) {
	return p_command == "hello" ? COMMAND_HELLO : p_command == "welcome" ? COMMAND_WELCOME : COMMAND_BYE;
}

bool check_command(std::string const& p_line) {
	std::string command = text(p_line, "command");
	std::string name = command + ", " + text(p_line, "name");
	std::vector<uint8_t> raw = bytes(text(p_line, "hex"));
	uint8_t again[netphys::ENTITY_PACKET_BYTES] = {};
	uint32_t zone = (uint32_t)whole(p_line, "zone");
	bool decoded = false;
	bool same = false;
	if (command == "party") {
		PartyAnnouncement wanted{ zone,
			                      whole(p_line, "seed"),
			                      whole(p_line, "period"),
			                      (int64_t)whole(p_line, "x"),
			                      (int64_t)whole(p_line, "z"),
			                      (uint32_t)whole(p_line, "radius_millimeters"),
			                      (uint32_t)whole(p_line, "ticks_to_next_move") };
		PartyAnnouncement read;
		decoded = decode_party(raw.data(), raw.size(), read);
		same = read == wanted;
		encode_party(wanted, again);
	} else if (command == "like") {
		LikeCommand wanted{
			zone, (uint32_t)whole(p_line, "gid"), whole(p_line, "commit_counter"), (uint32_t)whole(p_line, "player")
		};
		LikeCommand read;
		decoded = decode_like(raw.data(), raw.size(), read);
		same = read == wanted;
		encode_like(wanted, again);
	} else if (command == "layer") {
		EnterCommand wanted{ zone,
			                 (uint32_t)whole(p_line, "player"),
			                 (uint32_t)whole(p_line, "overlay"),
			                 (uint32_t)whole(p_line, "identity") };
		EnterCommand read;
		decoded = decode_enter(raw.data(), raw.size(), read);
		same = read == wanted;
		encode_enter(wanted, again);
	} else if (command == "hello" || command == "welcome" || command == "bye") {
		SessionCommand wanted{ zone, (uint32_t)whole(p_line, "player"), whole(p_line, "token") };
		SessionCommand read;
		decoded = decode_session(raw.data(), raw.size(), session_type(command), read);
		same = read == wanted;
		encode_session(session_type(command), wanted, again);
	} else if (command == "redirect") {
		Redirect wanted;
		wanted.zone = zone;
		wanted.owner = whole(p_line, "owner");
		std::vector<uint8_t> address = bytes(text(p_line, "address"));
		std::vector<uint8_t> hash = bytes(text(p_line, "certificate_hash"));
		if (address.size() == wanted.address.size() && hash.size() == wanted.certificate_hash.size()) {
			std::copy(address.begin(), address.end(), wanted.address.begin());
			std::copy(hash.begin(), hash.end(), wanted.certificate_hash.begin());
		}
		wanted.port = (uint16_t)whole(p_line, "port");
		wanted.discovery_port = (uint16_t)whole(p_line, "discovery_port");
		Redirect read;
		decoded = decode_redirect(raw.data(), raw.size(), read);
		same = read == wanted;
		encode_redirect(wanted, again);
	} else {
		return false; // a command of another file
	}
	require(decoded, name + ": refused");
	require(same, name + ": a field is not the one written");
	require(raw == std::vector<uint8_t>(again, again + sizeof again), name + ": the fields encode to other bytes");
	return true;
}

// Who sends a command is known by the end it comes to, so only what that side reads is asked here.
void check_refused(std::string const& p_line) {
	std::vector<uint8_t> raw = bytes(text(p_line, "hex"));
	PartyAnnouncement party;
	LikeCommand like;
	EnterCommand enter;
	SessionCommand session;
	Redirect redirect;
	bool taken = text(p_line, "from") == "client"
	                 ? decode_like(raw.data(), raw.size(), like) || decode_enter(raw.data(), raw.size(), enter) ||
	                       decode_session(raw.data(), raw.size(), COMMAND_HELLO, session) ||
	                       decode_session(raw.data(), raw.size(), COMMAND_BYE, session)
	                 : decode_party(raw.data(), raw.size(), party) ||
	                       decode_session(raw.data(), raw.size(), COMMAND_WELCOME, session) ||
	                       decode_redirect(raw.data(), raw.size(), redirect);
	require(!taken, "taken, and it must be refused: " + text(p_line, "name"));
}

// An endpoint row becomes the fields of a redirect, and a row that is no IPv4 endpoint leaves them zeros.
void check_endpoint() {
	Redirect redirect;
	set_endpoint(redirect, "192.0.2.7:4433:4434:4OHi4-Tl5ufo6err7O3u7_Dx8vP09fb3-Pn6-_z9_v8");
	std::vector<uint8_t> hash = bytes("e0e1e2e3e4e5e6e7e8e9eaebecedeeeff0f1f2f3f4f5f6f7f8f9fafbfcfdfeff");
	require(std::equal(hash.begin(), hash.end(), redirect.certificate_hash.begin()), "the row's hash was read wrongly");
	require(endpoint_of(redirect) == "192.0.2.7:4433:4434:", "the row's endpoint was read as " + endpoint_of(redirect));
	Redirect unknown;
	for (std::string const& row :
	     { "", "192.0.2:1:2:", "192.0.2.256:1:2:", "192.0.2.7:65536:2:", "192.0.2.7:1", "[::1]:1:2:" }) {
		set_endpoint(unknown, row);
		require(unknown == Redirect{}, "the row " + std::string(row) + " was taken for an endpoint");
	}
}

// Whether the authority's decoder of an answer takes it, and says what is written.
void check_answer(std::string const& p_line) {
	std::string hex = text(p_line, "hex");
	uint8_t bytes[netphys::WIRE_REPLY_BYTES] = {};
	for (size_t index = 0; index < sizeof bytes && 2 * index + 2 <= hex.size(); index++) {
		bytes[index] = (uint8_t)std::strtoul(hex.substr(2 * index, 2).c_str(), nullptr, 16);
	}
	uint8_t outcome = 0;
	uint32_t gid = 0;
	require(netphys::decodeReply(bytes, outcome, gid) && outcome == bytes[0] && gid == whole(p_line, "gid"),
	        "an answer is not read: " + p_line);
}

} // namespace

int main(int p_count, char** p_arguments) {
	std::ifstream file(p_count > 1 ? p_arguments[1] : "");
	std::string line;
	std::string section;
	int commands = 0;
	int refused = 0;
	int answers = 0;
	while (std::getline(file, line)) {
		if (line.rfind("  \"", 0) == 0) {
			section = line.substr(3, line.find('"', 3) - 3);
		} else if (line.rfind("    {", 0) == 0 && section == "refused") {
			check_refused(line);
			refused++;
		} else if (line.rfind("    {", 0) == 0 && section == "answers") {
			check_answer(line);
			answers++;
		} else if (line.rfind("    {", 0) == 0 && !text(line, "command").empty()) {
			commands += check_command(line) ? 1 : 0;
		}
	}
	check_endpoint();
	require(commands >= 10 && refused >= 5 && answers >= 16, "the file has too few vectors");
	std::printf("%d commands and %d refused packets, %d answers, %d problems\n", commands, refused, answers, problems);
	return problems == 0 ? 0 : 1;
}

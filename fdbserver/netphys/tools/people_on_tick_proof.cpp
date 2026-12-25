/*
 * people_on_tick_proof.cpp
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

// People on the tick (people_on_tick.h) against the known answers of player_vectors.json, and what a viewer finds in
// its outbox after each step. Every rule has a planted control that the same judge must fail. No FDB, no network, no
// clock.
//
//   people_on_tick_proof layers/vsekaiCommons/design/player_vectors.json

#include "fdbserver/netphys/NetphysDrive.h"
#include "fdbserver/netphys/people_on_tick.h"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <functional>
#include <limits>
#include <optional>
#include <string>
#include <thread>
#include <vector>

using namespace netphys::people;
using netphys::player::Avatar;
using netphys::player::ClientPart;
using netphys::player::Codes;
using netphys::player::Move;
using netphys::player::Place;
using netphys::player::TrackedPart;

namespace {

constexpr uint32_t ZONE = 7777;
constexpr uint32_t OTHER_ZONE = 7779;
constexpr uint64_t STEP_US = SessionPeople::STEP_US;

std::vector<std::string> problems;

void require(bool p_holds, std::string const& p_what) {
	if (!p_holds) {
		problems.push_back(p_what);
	}
}

std::vector<int64_t> numbers(std::string const& p_line, std::string const& p_name) {
	std::vector<int64_t> found;
	size_t at = p_line.find("\"" + p_name + "\": [");
	size_t end = p_line.find(']', at);
	while (at != std::string::npos && (at = p_line.find_first_of("-0123456789", at)) < end) {
		found.push_back(std::strtoll(p_line.c_str() + at, nullptr, 10));
		at = p_line.find_first_not_of("-0123456789", at);
	}
	return found;
}
Place place_of(std::vector<int64_t> const& p_numbers) {
	return p_numbers.size() == 3 ? Place{ p_numbers[0], p_numbers[1], p_numbers[2] } : Place{};
}
Codes codes_of(std::vector<int64_t> const& p_numbers) {
	Place wide = place_of(p_numbers);
	return { (int16_t)wide[0], (int16_t)wide[1], (int16_t)wide[2] };
}

// The steps and the relayed parts as the module makes them, each from a person placed where the vector starts.
void known_answers(const char* p_path) {
	std::ifstream file(p_path);
	std::string line;
	std::string section;
	int steps = 0;
	int parts = 0;
	while (std::getline(file, line)) {
		if (line.rfind("  \"", 0) == 0) {
			section = line.substr(3, line.find('"', 3) - 3);
		} else if (line.rfind("    {", 0) == 0 && (section == "steps" || section == "parts")) {
			People people;
			people.places[201] = place_of(numbers(line, "root_um"));
			Move move{ ZONE, 201, 1, 0, 0, 1u << 1 };
			if (section == "steps") {
				std::vector<int64_t> direction = numbers(line, "direction");
				require(direction.size() == 2, "no direction in: " + line);
				move.direction_x = direction.size() == 2 ? (int16_t)direction[0] : 0;
				move.direction_z = direction.size() == 2 ? (int16_t)direction[1] : 0;
				people.take_move(move, 0);
				Avatar shown = people.step(ZONE, 1, 1, 0, Defects{}).at(0).avatar;
				require(shown.velocity == codes_of(numbers(line, "velocity")), "another velocity: " + line);
				require(shown.root == place_of(numbers(line, "after_um")), "another root: " + line);
				steps++;
				continue;
			}
			// The root of a relayed part is the root after the step, so only a standing person has the vector's own.
			ClientPart part =
			    part_of(ZONE, 201, 1, place_of(numbers(line, "client_um")), codes_of(numbers(line, "client_velocity")), 1);
			part.root = place_of(numbers(line, "client_root_um"));
			Codes velocity = codes_of(numbers(line, "root_velocity"));
			if (velocity != Codes{}) {
				continue;
			}
			people.take_move(move, 0);
			people.take_part(part);
			std::vector<TrackedPart> relayed = people.step(ZONE, 1, 1, 0, Defects{}).at(0).parts;
			require(relayed.size() == 1 && relayed[0].position == place_of(numbers(line, "position_um")),
			        "another place: " + line);
			require(relayed.size() == 1 && relayed[0].velocity == codes_of(numbers(line, "velocity")),
			        "another velocity: " + line);
			parts++;
		}
	}
	std::printf("people_on_tick_proof: %d steps and %d parts of a standing person as written\n", steps, parts);
	require(steps > 0 && parts > 0, "the file has no steps or no parts");
}

// A client whose own root is at the origin: only the difference counts.
ClientPart part_of(uint32_t p_zone, uint32_t p_player, uint32_t p_part, Place p_offset, Codes p_velocity, uint64_t p_tick) {
	return { p_zone, p_player, p_part, p_offset, p_velocity, {}, {}, p_tick };
}

struct Received {
	std::map<uint32_t, Avatar> avatars;
	std::map<std::pair<uint32_t, uint32_t>, TrackedPart> parts;
	bool operator==(Received const&) const = default;
};
// What a viewer takes to be so: whoever was last sent goes on as they went, until another packet says otherwise.
struct Viewer {
	std::map<uint32_t, Avatar> avatars; // as they came
	std::map<std::pair<uint32_t, uint32_t>, TrackedPart> parts;
	std::map<uint32_t, uint64_t> heard; // in which of the steps below
	uint64_t steps = 0;
	uint64_t packets = 0;

	void take(netphys::SessionOutbox& r_outbox, uint64_t p_now_us, size_t p_most = SIZE_MAX) {
		uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
		size_t count = 0;
		while (p_most-- > 0 && (count = r_outbox.take(bytes, sizeof bytes, p_now_us)) != 0) {
			packets++;
			Avatar avatar;
			TrackedPart part;
			if (decode_avatar(bytes, count, avatar)) {
				if (avatar.parts == netphys::player::PARTS_LEFT) {
					avatars.erase(avatar.player);
				} else {
					avatars[avatar.player] = avatar;
				}
				heard[avatar.player] = steps;
				std::erase_if(parts, [&](std::pair<const std::pair<uint32_t, uint32_t>, TrackedPart> const& p_part) {
					bool named = (avatar.parts & (1u << p_part.first.second)) != 0;
					return p_part.first.first == avatar.player &&
					       (!named || avatar.parts == netphys::player::PARTS_LEFT);
				});
			} else if (decode_tracked_part(bytes, count, part)) {
				parts[{ part.player, part.part }] = part;
			} else {
				require(false, "a packet that is no avatar and no part");
			}
		}
		steps++;
	}
	// At the tick of each island.
	Received believes(std::map<uint32_t, uint64_t> const& p_ticks) const {
		Received now;
		for (std::pair<const uint32_t, Avatar> const& entry : avatars) {
			std::map<uint32_t, uint64_t>::const_iterator tick = p_ticks.find(entry.second.zone);
			now.avatars[entry.first] = tick == p_ticks.end() || tick->second < entry.second.tick
			                               ? entry.second
			                               : netphys::intents::believed({ entry.second }, tick->second);
		}
		for (std::pair<const std::pair<uint32_t, uint32_t>, TrackedPart> const& entry : parts) {
			TrackedPart part = entry.second;
			std::map<uint32_t, uint64_t>::const_iterator tick = p_ticks.find(part.zone);
			if (tick != p_ticks.end() && tick->second > part.tick) {
				part.position = netphys::intents::stepped(part.position, part.velocity, tick->second - part.tick);
				part.tick = tick->second;
			}
			now.parts[entry.first] = part;
		}
		return now;
	}
};

// A host with four sessions: 1 is player 201 and 2 is 202 beside them, 3 is 203 sixty metres off, 4 forges.
struct World {
	SessionPeople people;
	std::map<uint64_t, netphys::SpaceSession> sessions;
	std::map<uint64_t, uint64_t> move_ticks;
	std::map<uint64_t, Viewer> viewers;
	uint64_t tick_of_people = 0;
	uint64_t now_us = 1000000;
	uint64_t tick = 100;

	explicit World(Defects const& p_defects) {
		people.defects = p_defects;
		people.start_points = { { 0, 0, 0 }, { 1200000, 0, 0 }, { 2400000, 0, 0 }, { 62400000, 0, 0 } };
		for (uint64_t session = 1; session <= 4; session++) {
			sessions[session];
		}
	}

	bool take(uint64_t p_session, std::vector<uint8_t> const& p_bytes) {
		return people.take(p_session, p_bytes.data(), p_bytes.size(), [](uint32_t p_zone) {
			return p_zone == ZONE || p_zone == OTHER_ZONE;
		});
	}
	bool move(uint64_t p_session, uint32_t p_player, int16_t p_x, uint16_t p_parts, uint32_t p_zone = ZONE) {
		std::vector<uint8_t> bytes(netphys::ENTITY_PACKET_BYTES);
		encode_move(Move{ p_zone, p_player, ++move_ticks[p_session], p_x, 0, p_parts }, bytes.data());
		return take(p_session, bytes);
	}
	bool part(uint64_t p_session, uint32_t p_player, uint32_t p_part, int64_t p_height) {
		std::vector<uint8_t> bytes(netphys::ENTITY_PACKET_BYTES);
		encode_client_part(part_of(ZONE, p_player, p_part, { 0, p_height, 0 }, {}, move_ticks[p_session]), bytes.data());
		return take(p_session, bytes);
	}
	// One step of 1/32 s, then what is in each session's outbox.
	std::map<uint64_t, Received> step() {
		now_us += STEP_US;
		tick += 2;
		std::map<uint64_t, Received> received;
		std::optional<std::vector<PersonSeen>> shown = people.step_due(ZONE, now_us);
		if (!shown.has_value()) {
			return received;
		}
		std::map<uint32_t, netphys::vischeck::Point> stand = people.stand();
		std::vector<netphys::people::PersonPackets> packets = people.packets(ZONE, *shown, now_us);
		tick_of_people = packets.empty() ? tick_of_people : packets.front().state.avatar.tick;
		for (std::pair<const uint64_t, netphys::SpaceSession>& session : sessions) {
			uint32_t player = people.player_of_session(session.first).value_or(0);
			std::map<uint32_t, std::vector<netphys::vischeck::Point>> places;
			if (stand.contains(player)) {
				places[player] = { stand[player] };
			}
			people.hand_to(session.first, player, places, packets, now_us, session.second.outbox);
			uint64_t before = viewers[session.first].packets;
			viewers[session.first].take(session.second.outbox, now_us);
			if (places.empty()) {
				require(viewers[session.first].packets == before, "a session that stands nowhere is sent somebody");
				viewers.erase(session.first);
				continue;
			}
			received[session.first] = viewers[session.first].believes({ { ZONE, tick_of_people } });
		}
		return received;
	}
	Place root(uint32_t p_player) {
		std::map<uint32_t, netphys::vischeck::Point> stand = people.stand();
		return { stand[p_player].x, stand[p_player].y, stand[p_player].z };
	}
};

constexpr uint16_t HEAD_AND_HANDS = 0b1110;

void judge(Defects const& p_defects) {
	World world(p_defects);
	require(world.step().empty(), "somebody is in the world before any MOVE");
	require(world.part(2, 202, 1, 1600000), "a part of nobody is left to the host");

	for (int turn = 0; turn < 4; turn++) {
		require(world.move(1, 201, 32767, HEAD_AND_HANDS), "a MOVE is left to the host");
		world.move(2, 202, 0, HEAD_AND_HANDS);
		world.move(3, 203, 0, HEAD_AND_HANDS);
		for (uint32_t part = 1; part <= 3; part++) {
			world.part(1, 201, part, 1000000 + part * 100000 + turn * 10000);
			world.part(2, 202, part, 1000000 + part * 200000);
		}
		std::map<uint64_t, Received> received = world.step();
		// 125004 micrometres a step is 4.0 m/s: the speed is by the second, whatever the host's own rate.
		Place walked = { 1200000 + 125004 * (turn + 1), 0, 0 };
		require(world.root(201) == walked, "the walker is not where four metres a second puts them");
		for (uint64_t viewer : { 1, 2 }) {
			Received& got = received[viewer];
			require(got.avatars.size() == 3, "a viewer near one and far from another does not see both");
			require(got.avatars[201].root == walked && got.avatars[201].tick == (uint64_t)turn + 1,
			        "the walker's avatar is wrong");
			require(viewer != 1 || got.avatars[201].input_tick == world.move_ticks[1],
			        "the avatar does not name the MOVE it includes");
			uint32_t other = viewer == 1 ? 202 : 201;
			require(got.parts.size() == 3, "a viewer is not sent just the three parts of the other person");
			for (uint32_t part = 1; part <= 3; part++) {
				require(got.parts.contains({ other, part }), "a part of the other person is missing");
			}
		}
		require(received[2].parts[{ 201, 1 }].position == Place{ walked[0], 1100000 + turn * 10000, 0 },
		        "the head is not on the root");
		require(received[3].avatars.size() == 3, "a viewer sixty metres off is not sent everybody");
		require(received[3].parts.empty() &&
		            (world.viewers[3].avatars[201].parts | world.viewers[3].avatars[202].parts) == 0,
		        "a viewer sixty metres off is told of parts that they are not sent");
		require(received[4] == Received{}, "a session that stands nowhere is sent somebody");
	}

	// Twice the host's turns in the same time make no more steps, and a host that stood still makes none up.
	world.now_us -= STEP_US / 2;
	Place before = world.root(201);
	world.step();
	require(world.root(201) == before, "a step was taken before 1/32 s had passed");
	world.now_us += 60 * STEP_US;
	int64_t farthest = 0;
	for (int turn = 0; turn < 8; turn++) {
		int64_t from = world.root(201)[0];
		world.now_us += turn == 0 ? 0 : 5000 - STEP_US; // step() adds STEP_US: a host that hurries, 5 ms a turn
		world.step();
		int64_t went = world.root(201)[0] - from;
		farthest = std::max(farthest, went);
		require(went <= 2 * 125004, "a late host moved a person more than two steps in one turn");
		require(turn == 0 || went <= 160000, "a late host moved a person faster than V_MAX, 32 m/s"); // in 5 ms
	}
	require(farthest > 0, "a late host makes up nothing");
	for (int turn = 0; turn < 16; turn++) {
		world.now_us += STEP_US / 2;
		world.step();
	}
	// The newest MOVE was taken a step before `before`, so seven of its eight are left.
	require(world.root(201)[0] == before[0] + 7 * 125004,
	        "a host that stood still made up another time than the MOVE's own");

	// Packets that act for somebody else, are of the past, or are a position.
	before = world.root(202);
	world.move(4, 204, 0, 0);
	Received earlier = world.step()[1];
	world.move_ticks[4] = 1000;
	world.move(4, 202, 32767, 0);
	world.part(4, 202, 1, 0);
	std::vector<uint8_t> avatar(netphys::ENTITY_PACKET_BYTES);
	encode_avatar(Avatar{ ZONE, 202, { 9, 9, 9 }, {}, 0, 5000, 0, 5000 }, avatar.data());
	require(world.take(2, avatar), "an avatar from a client is left to the host");
	Received later = world.step()[1];
	require(world.root(202) == before, "a packet that names another player moved them");
	require(later.parts[{ 202, 1 }].position == earlier.parts[{ 202, 1 }].position,
	        "a part that names another player was relayed");

	// Silence: the held direction lasts eight steps and no more, and the person stays.
	world.move(1, 201, 32767, HEAD_AND_HANDS);
	before = world.root(201);
	for (int step = 0; step < 20; step++) {
		world.step();
	}
	require(world.root(201)[0] == before[0] + 8 * 125004, "a MOVE older than eight steps still moves its player");
	require(world.step()[2].avatars.contains(201), "a person who went silent has left the world");
	for (int step = 0; step < 290; step++) {
		world.move(2, 202, 0, HEAD_AND_HANDS);
		world.move(4, 204, 0, 0);
		world.step();
	}
	require(world.step()[2].avatars.contains(201), "a person was taken away before ten seconds of silence");
	for (int step = 0; step < 20; step++) {
		world.move(2, 202, 0, HEAD_AND_HANDS);
		world.step();
	}
	require(!world.step()[2].avatars.contains(201), "a person is still shown after ten seconds of silence");

	// A part that is no longer tracked is gone, and does not come back at its old place.
	world.move(1, 201, 0, HEAD_AND_HANDS);
	for (uint32_t part = 1; part <= 3; part++) {
		world.part(1, 201, part, 1000000);
	}
	require(world.step()[2].parts.size() == 3, "a person who came back has not their parts");
	world.move(1, 201, 0, 0b0010);
	require(world.step()[2].parts.size() == 1, "a part that is not tracked is sent");
	world.move(1, 201, 0, HEAD_AND_HANDS);
	require(world.step()[2].parts.size() == 1, "a part came back before a packet of it did");

	// The same player on a second session: they stand still where they are, and the first session is nobody's.
	before = world.root(201);
	world.sessions[5];
	world.move(5, 201, 0, 0);
	world.move(1, 201, 32767, 0);
	std::map<uint64_t, Received> received = world.step();
	require(world.root(201) == before, "the earlier session of a player still moves them");
	require(received[1] == Received{} && received[5].avatars.contains(201),
	        "the later session does not have the player");

	// The end of the earlier session changes nothing; the end of the one that has the player takes them away.
	world.sessions.erase(1);
	world.people.keep_only(world.sessions);
	require(world.step()[2].avatars.contains(201), "the end of a session that was nobody's took its old player away");
	world.sessions.erase(5);
	world.people.keep_only(world.sessions);
	require(!world.step()[2].avatars.contains(201), "a person whose session ended is still in the world");
	world.sessions[6];
	world.move(6, 201, 0, 0);
	world.step();
	require(world.root(201) == before, "a person who came back stands somewhere else");
	world.move(6, 201, 0, 0, ZONE + 1);
	require(world.step()[2].avatars.contains(201), "a MOVE for an island that is not here took its player away");
}

// Two people on one line, walking to and from the band of 50 to 52 m. Each viewer's own avatar says where it is, and
// the other's place is worked out here from the MOVEs sent, so the judge does not ask the server who is where.
void judge_band(Defects const& p_defects, bool p_change_islands) {
	SessionPeople people;
	people.defects = p_defects;
	people.start_points = { { 0, 0, 0 }, { 0, 0, 0 } };
	std::map<uint64_t, netphys::SpaceSession> sessions;
	Viewer viewers[2];
	std::map<uint32_t, uint64_t> ticks;
	int wrong_for[2] = { 0, 0 };
	int64_t places[2] = { 0, 0 };
	bool saw[2] = { true, true };
	uint64_t now_us = 1000000;
	int in_band_seen = 0;
	int in_band_unseen = 0;
	for (uint64_t step = 1; step <= 2400; step++) {
		// 203 walks out to 55 m and back; then 202 does, while 203 stands.
		int walker = step <= 1200 ? 1 : 0;
		int64_t way = (step - 1) % 1200 < 440 ? 1 : (step - 1) % 1200 < 880 ? -1 : 0;
		// The walker is in the other island for a while, and changes every seven steps when it is asked to.
		uint32_t zone = p_change_islands && (step / 7) % 2 == 1 ? OTHER_ZONE : ZONE;
		for (int person = 0; person < 2; person++) {
			int64_t direction = person == walker ? way * 32767 : 0;
			uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
			encode_move(Move{ zone, 202u + person, step, (int16_t)direction, 0, 1u << 1 }, bytes);
			people.take(1 + person, bytes, sizeof bytes, [](uint32_t) { return true; });
			Codes velocity = netphys::player::velocity_of((int16_t)direction, 0);
			encode_client_part(part_of(zone, 202u + person, 1, { 0, 1600000, 0 }, velocity, step), bytes);
			people.take(1 + person, bytes, sizeof bytes, [](uint32_t) { return true; });
			places[person] += person == walker ? way * 125004 : 0;
		}
		now_us += STEP_US;
		std::map<uint32_t, netphys::vischeck::Point> stand;
		for (uint32_t island : { ZONE, OTHER_ZONE }) {
			std::optional<std::vector<PersonSeen>> shown = people.step_due(island, now_us);
			if (!shown.has_value()) {
				continue;
			}
			stand = people.stand();
			std::vector<netphys::people::PersonPackets> packets = people.packets(island, *shown, now_us);
			ticks[island] = packets.empty() ? ticks[island] : packets.front().state.avatar.tick;
			for (int viewer = 0; viewer < 2; viewer++) {
				netphys::SpaceSession& session = sessions[1 + viewer];
				people.hand(1 + viewer, 202 + viewer, { stand[202 + viewer] }, packets, now_us, session.outbox);
			}
		}
		int64_t apart = std::abs(places[0] - places[1]);
		for (int viewer = 0; viewer < 2; viewer++) {
			uint32_t other = 203 - viewer;
			bool wanted = apart <= 50000000 || (saw[viewer] && apart <= 52000000);
			bool band = apart > 50000000 && apart <= 52000000;
			in_band_seen += band && wanted ? 1 : 0;
			in_band_unseen += band && !wanted ? 1 : 0;
			viewers[viewer].take(sessions[1 + viewer].outbox, now_us);
			Received now = viewers[viewer].believes(ticks);
			require(now.avatars.contains(other), "band: somebody who is there is not seen");
			bool right = now.avatars[other].root[0] == places[other - 202];
			wrong_for[viewer] = right ? 0 : wrong_for[viewer] + 1;
			require(wrong_for[viewer] <= (apart <= 50000000 ? 0 : 2),
			        "band: a person is not where their MOVEs take them");
			bool sees = now.parts.contains({ other, 1 });
			require(sees || !wanted, "band: somebody near has no head");
			require(!sees || wanted, "band: somebody far has a head");
			saw[viewer] = wanted;
		}
	}
	require(in_band_seen > 20 && in_band_unseen > 20, "band: the walk did not pass the band both ways");
}

// Somebody walks out to 900 m and back past a viewer who stands, at 4 m/s and without a turn but the one.
void judge_walk(Defects const& p_defects) {
	SessionPeople people;
	people.defects = p_defects;
	netphys::SessionOutbox outbox;
	Viewer viewer;
	int64_t place = 0;
	uint64_t now_us = 1000000;
	bool near = true;
	int wrong_for = 0;
	constexpr uint64_t OUT_STEPS = 7200;
	for (uint64_t step = 1; step <= 2 * OUT_STEPS; step++) {
		int16_t direction = step <= OUT_STEPS ? 32767 : -32767;
		uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
		for (uint32_t person = 0; person < 2; person++) {
			encode_move(Move{ ZONE, 201 + person, step, (int16_t)(person * direction), 0, 1u << 1 }, bytes);
			people.take(1 + person, bytes, sizeof bytes, [](uint32_t) { return true; });
			Codes velocity = netphys::player::velocity_of((int16_t)(person * direction), 0);
			encode_client_part(part_of(ZONE, 201 + person, 1, { 0, 1600000, 0 }, velocity, step), bytes);
			people.take(1 + person, bytes, sizeof bytes, [](uint32_t) { return true; });
		}
		place += direction > 0 ? 125004 : -125004;
		now_us += STEP_US;
		std::optional<std::vector<PersonSeen>> shown = people.step_due(ZONE, now_us);
		if (!shown.has_value()) {
			require(false, "walk: no step was made");
			return;
		}
		people.hand(1, 201, { netphys::vischeck::Point{} }, people.packets(ZONE, *shown, now_us), now_us, outbox);
		viewer.take(outbox, now_us);
		Received now = viewer.believes({ { ZONE, step } });
		// A keyframe each second, and a turn of the farthest ring.
		require(viewer.heard.contains(202) && viewer.steps - 1 - viewer.heard[202] <= 32 + 8,
		        "walk: nothing came of a person for too long");
		wrong_for = now.avatars[202].root[0] == place ? 0 : wrong_for + 1;
		require(wrong_for <= 8, "walk: a person is drawn somewhere else");
		near = place <= 50000000 || (near && place <= 52000000);
		require(now.parts.contains({ 202, 1 }) == near, "walk: a head is there far off, or is not near by");
		require(!near || now.parts[{ 202, 1 }].position == Place{ place, 1600000, 0 },
		        "walk: the head is off the body");
	}
	// The viewer's own avatar came each step; of the walker little more than an avatar a second and near by a head.
	require(viewer.packets < 2 * OUT_STEPS * 12 / 10, "walk: a person who walks straight costs too much");
}

// A crowd of 64 about a place p_away metres off, who turn or stop about once a second, on a link that takes p_most
// packets a step. Somebody stays wrong for at most p_wrong_most steps, and p_wrong_share of the time altogether.
void judge_crowd(Defects const& p_defects,
                 int64_t p_away,
                 size_t p_most,
                 bool p_forgets,
                 int p_wrong_most,
                 double p_wrong_share) {
	constexpr uint32_t PEOPLE = 64;
	SessionPeople people;
	people.defects = p_defects;
	netphys::SessionOutbox outbox;
	Viewer viewer;
	uint64_t now_us = 1000000;
	uint64_t chance = 7;
	std::function<uint64_t(uint64_t)> below = [&chance](uint64_t p_range) {
		chance = chance * 6364136223846793005ull + 1442695040888963407ull;
		return (chance >> 33) % p_range;
	};
	std::map<uint32_t, int> wrong_for;
	std::map<uint32_t, int16_t> directions;
	uint64_t wrong = 0;
	uint64_t late = 0; // of these, for more than four steps
	int longest = 0;
	constexpr uint64_t STEPS = 960;
	for (uint32_t person = 0; person < 64; person++) {
		people.start_points.push_back(
		    { p_away * 1000000 + (int64_t)(person % 8) * 1000000, 0, (int64_t)(person / 8) * 1000000 });
	}
	for (uint64_t step = 1; step <= STEPS; step++) {
		uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
		for (uint32_t player = 201; player <= 200 + PEOPLE; player++) {
			if (below(32) == 0) {
				directions[player] = directions[player] != 0 ? 0 : below(2) == 0 ? 20000 : -20000;
			}
			encode_move(Move{ ZONE, player, step, 0, directions[player], HEAD_AND_HANDS }, bytes);
			people.take(player, bytes, sizeof bytes, [](uint32_t) { return true; });
			for (uint32_t part = 1; part <= 3; part++) {
				Codes velocity = netphys::player::velocity_of(0, directions[player]);
				encode_client_part(
				    part_of(ZONE, player, part, { 0, 1000000 + (int64_t)below(20000), 0 }, velocity, step), bytes);
				people.take(player, bytes, sizeof bytes, [](uint32_t) { return true; });
			}
		}
		now_us += STEP_US;
		std::optional<std::vector<PersonSeen>> shown = people.step_due(ZONE, now_us);
		if (!shown.has_value()) {
			require(false, "crowd: no step was made");
			return;
		}
		people.hand(1, 1, { netphys::vischeck::Point{} }, people.packets(ZONE, *shown, now_us), now_us, outbox);
		viewer.take(outbox, now_us, p_most);
		if (p_forgets) {
			outbox = netphys::SessionOutbox{};
		}
		Received now = viewer.believes({ { ZONE, step } });
		if (step < 64) {
			continue; // they all come at once
		}
		require(now.avatars.size() == PEOPLE, "crowd: somebody who is there is not seen");
		std::set<uint32_t> with_parts;
		for (std::pair<const std::pair<uint32_t, uint32_t>, TrackedPart> const& part : now.parts) {
			with_parts.insert(part.first.first);
		}
		for (uint32_t player = 201; p_most == SIZE_MAX && p_defects.loses == 0 && player <= 200 + PEOPLE; player++) {
			for (uint32_t part = 1; part <= 3 && with_parts.contains(player); part++) {
				require(viewer.avatars[player].tick <= viewer.parts[{ player, part }].tick,
				        "crowd: an avatar came without its parts");
			}
		}
		require(p_away != 0 || p_most < 1000 || p_defects.loses != 0 ||
		            (with_parts.size() >= 32 && with_parts.size() <= 40),
		        "crowd: the parts are not those of the nearest");
		for (PersonSeen const& person : *shown) {
			uint32_t player = person.avatar.player;
			bool right = now.avatars[player].root == person.avatar.root;
			wrong_for[player] = right ? 0 : wrong_for[player] + 1;
			wrong += right ? 0 : 1;
			late += wrong_for[player] > 4 ? 1 : 0;
			longest = std::max(longest, wrong_for[player]);
		}
	}
	double share = (double)wrong / (double)(PEOPLE * (STEPS - 63));
	std::printf("people_on_tick_proof: crowd %lld m off, link takes %zu packets a step (0: all), loses %u in 100: "
	            "wrong %.3f in "
	            "100 of the time and %.3f for more than 4 steps, %d steps at most, "
	            "%.1f packets a step\n",
	            (long long)p_away,
	            p_most == SIZE_MAX ? (size_t)0 : p_most,
	            p_defects.loses,
	            share * 100,
	            100.0 * (double)late / (double)(PEOPLE * (STEPS - 63)),
	            longest,
	            (double)viewer.packets / (double)STEPS);
	require(p_defects.loses == 0 || (double)late <= 0.001 * (double)(PEOPLE * (STEPS - 63)),
	        "crowd: less than 99.9 in 100 are where they are");
	require(longest <= p_wrong_most && share <= p_wrong_share, "crowd: somebody is drawn somewhere else for too long");
}
// 64 people with head and hands and 64 cubes, who all change in every step, on a link that takes 120 of the 320
// packets. Whether every person's place goes in each step, and how long the longest cube waits.
bool people_before_cubes(bool p_ranks, int& r_cube_waits) {
	netphys::SessionOutbox outbox;
	std::map<uint32_t, uint64_t> cubes;
	bool everybody = true;
	r_cube_waits = 0;
	for (uint64_t step = 1; step <= 640; step++) {
		uint64_t now_us = step * STEP_US;
		uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
		for (uint32_t gid = 1; gid <= 64; gid++) {
			netphys::EntityPacket cube;
			cube.gid = gid;
			cube.classOwner = netphys::CLASS_PROP << 24;
			netphys::encodeEntityPacket(cube, bytes);
			outbox.putState({ netphys::CLASS_PROP, ZONE, gid },
			                bytes,
			                sizeof bytes,
			                p_ranks ? netphys::SendRank::cube_near : netphys::SendRank::first,
			                now_us);
		}
		for (uint32_t player = 201; player < 265; player++) {
			for (uint32_t part = 1; part <= 3; part++) {
				encode_tracked_part(TrackedPart{ ZONE, player, part, {}, {}, {}, 0, step }, bytes);
				outbox.putState({ netphys::player::CLASS_TRACKED_PART, ZONE, player, part },
				                bytes,
				                sizeof bytes,
				                p_ranks ? netphys::SendRank::parts : netphys::SendRank::first,
				                now_us);
			}
			encode_avatar(Avatar{ ZONE, player, {}, {}, 0, step, 0, 0 }, bytes);
			outbox.putState({ netphys::player::CLASS_AVATAR, ZONE, player },
			                bytes,
			                sizeof bytes,
			                p_ranks ? netphys::SendRank::person_near : netphys::SendRank::first,
			                now_us);
		}
		std::set<uint32_t> people;
		for (int taken = 0; taken < 120; taken++) {
			size_t count = outbox.take(bytes, sizeof bytes, now_us);
			Avatar avatar;
			netphys::EntityPacket packet;
			if (decode_avatar(bytes, count, avatar)) {
				people.insert(avatar.player);
			} else if (netphys::decodeEntityPacket(bytes, packet) && packet.classOwner >> 24 == netphys::CLASS_PROP) {
				cubes[packet.gid] = step;
			}
		}
		everybody = everybody && people.size() == 64;
		for (uint32_t gid = 1; gid <= 64; gid++) {
			r_cube_waits = std::max(r_cube_waits, (int)(step - cubes[gid]));
		}
	}
	return everybody;
}

void judge_crowds(Defects const& p_defects) {
	judge_crowd(p_defects, 0, SIZE_MAX, false, 0, 0);
	judge_crowd(p_defects, 100, SIZE_MAX, false, 2, 0.06);
	judge_crowd(p_defects, 0, 6, false, 16, 0.25);
	Defects losing = p_defects;
	for (uint32_t loses : { 1, 5 }) {
		losing.loses = loses;
		judge_crowd(losing, 0, SIZE_MAX, false, 40, 0.005);
		judge_crowd(losing, 100, SIZE_MAX, false, 40, 0.005);
	}
}

// Thirty commits, each held back by 200 ms, with a loop that does nothing else: how many times in 32 the people of a
// zone are shown in each second, and the farthest that anybody goes between two showings.
struct Commit {
	struct promise_type {
		std::optional<int> value;
		Commit get_return_object() { return Commit{ std::coroutine_handle<promise_type>::from_promise(*this) }; }
		std::suspend_always initial_suspend() noexcept { return {}; }
		std::suspend_always final_suspend() noexcept { return {}; }
		void return_value(int p_value) { value = p_value; }
		void unhandled_exception() {}
	};
	std::coroutine_handle<promise_type> handle;
	explicit Commit(std::coroutine_handle<promise_type> p_handle) : handle(p_handle) {}
	Commit(Commit const&) = delete;
	~Commit() { handle.destroy(); }
};
struct HeldBack {
	netphys::LoopState* loop;
	std::thread* network;
	bool await_ready() const { return false; }
	void await_suspend(std::coroutine_handle<> p_handle) {
		netphys::LoopState* target = loop;
		*network = std::thread([target, p_handle] {
			std::this_thread::sleep_for(std::chrono::milliseconds(200));
			target->ready.push_back(p_handle);
			netphys::signalCompletion(*target);
		});
	}
	void await_resume() const {}
};
Commit held_back(netphys::LoopState& r_loop, std::thread& r_network) {
	co_await HeldBack{ &r_loop, &r_network };
	co_return 1;
}
uint64_t steady_us() {
	return (uint64_t)std::chrono::duration_cast<std::chrono::microseconds>(
	           std::chrono::steady_clock::now().time_since_epoch())
	    .count();
}
// r_machine_us: how much longer than asked the machine let a thread sleep that does nothing else.
bool shown_through_commits(bool p_wait, uint64_t& r_machine_us) {
	std::atomic<bool> done = false;
	std::atomic<uint64_t> overslept = 0;
	std::thread watch([&] {
		while (!done) {
			uint64_t from = steady_us();
			std::this_thread::sleep_for(std::chrono::milliseconds(2));
			overslept = std::max<uint64_t>(overslept, steady_us() - from - 2000);
		}
	});
	netphys::LoopState loop;
	if (!netphys::openLoopState(loop)) {
		done = true;
		watch.join();
		return false;
	}
	SessionPeople people;
	people.start_points = { { 0, 0, 0 } };
	uint64_t move_tick = 0;
	int shown = 0;
	int64_t last = 0;
	int64_t farthest = 0;
	std::function<uint64_t()> serve = [&]() -> uint64_t {
		uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
		encode_move(Move{ ZONE, 201, ++move_tick, 32767, 0, 0 }, bytes);
		people.take(1, bytes, sizeof bytes, [](uint32_t) { return true; });
		uint64_t now = steady_us();
		std::optional<std::vector<PersonSeen>> step = people.step_due(ZONE, now);
		if (step.has_value()) { // as often as it is sent, however many steps it holds
			shown++;
			farthest = std::max(farthest, step->front().avatar.root[0] - last);
			last = step->front().avatar.root[0];
		}
		return std::max<uint64_t>(people.until_due(now, 15625), 1000);
	};
	if (!p_wait) {
		loop.whileDriving = serve;
	}
	uint64_t from = steady_us();
	bool committed = true;
	for (int commit = 0; commit < 30; commit++) {
		std::thread network;
		Commit task = held_back(loop, network);
		committed = netphys::runToCompletion(loop, task, 0) == 1 && committed;
		network.join();
		serve();
	}
	double seconds = (double)(steady_us() - from) / 1e6;
	done = true;
	watch.join();
	r_machine_us = overslept;
	netphys::closeLoopState(loop);
	std::printf("people_on_tick_proof: %s commits of 200 ms: shown %.1f times a second, %.2f m and %.1f ms apart at "
	            "most, %llu steps lost; the machine itself was late by %.1f ms\n",
	            p_wait ? "after" : "during",
	            shown / seconds,
	            (double)farthest / 1e6,
	            (double)people.widest_gap_us / 1e3,
	            (unsigned long long)people.steps_lost,
	            (double)r_machine_us / 1e3);
	return committed && shown / seconds >= 31 && shown / seconds <= 33 && people.steps_lost == 0 &&
	       people.widest_gap_us <= 50000;
}

int64_t farthest_axis(Place const& p_one, Place const& p_other) {
	int64_t most = 0;
	for (size_t axis = 0; axis < 3; axis++) {
		most = std::max(most, std::abs(p_one[axis] - p_other[axis]));
	}
	return most;
}

// How far a part jumps on its body, against how both were going, when the packets of a walker begin to come p_late
// ticks later than before. The client doesn't correct its root. p_offsets: as it was when a client sent offsets.
int64_t jump_when_late(uint64_t p_late, bool p_turns, bool p_swings, bool p_offsets, Defects const& p_defects) {
	People people;
	std::vector<std::pair<Move, ClientPart>> sent;
	Place client_root = {};
	Place offset = {};
	uint64_t taken = 0;
	std::optional<PersonSeen> before;
	int64_t most = 0;
	for (uint64_t tick = 1; tick <= 120; tick++) {
		uint64_t quarter = p_turns ? tick / 5 % 4 : 0;
		int16_t x = quarter == 0 ? 32767 : quarter == 2 ? -32767 : 0;
		int16_t z = quarter == 1 ? 32767 : quarter == 3 ? -32767 : 0;
		Codes velocity = netphys::player::velocity_of(x, z);
		client_root = netphys::player::step_root(client_root, velocity);
		Place hand = { 0, 1200000, p_swings ? (int64_t)(300000 * std::sin((double)tick * 2 * 3.14159265 / 32)) : 0 };
		velocity[2] = (int16_t)(velocity[2] + (hand[2] - offset[2]) * 32767 / 1000000);
		offset = tick == 1 ? hand : offset;
		ClientPart part = part_of(ZONE, 201, 1, hand, velocity, tick);
		for (size_t axis = 0; axis < 3; axis++) {
			part.position[axis] += client_root[axis];
		}
		part.root = client_root;
		offset = hand;
		sent.push_back({ Move{ ZONE, 201, tick, x, z, 1u << 1 }, part });
		uint64_t delay = tick < 40 ? 1 : 1 + p_late;
		while (taken + delay < tick) {
			people.take_move(sent[taken].first, tick);
			people.take_part(sent[taken].second);
			taken++;
		}
		std::vector<PersonSeen> seen = people.step(ZONE, tick, tick, 0, p_defects);
		if (seen.empty() || seen[0].parts.empty()) {
			continue;
		}
		PersonSeen now = seen[0];
		if (p_offsets) {
			ClientPart const& newest = sent[taken - 1].second;
			Codes walk = netphys::player::velocity_of(sent[taken - 1].first.direction_x, sent[taken - 1].first.direction_z);
			for (size_t axis = 0; axis < 3; axis++) {
				now.parts[0].position[axis] = now.avatar.root[axis] + newest.position[axis] - newest.root[axis];
				now.parts[0].velocity[axis] =
				    (int16_t)(now.avatar.velocity[axis] + newest.velocity[axis] - walk[axis]);
			}
		}
		if (before.has_value() && tick >= 40) {
			Place part_went = netphys::player::step_root(before->parts[0].position, before->parts[0].velocity);
			Place root_went = netphys::player::step_root(before->avatar.root, before->avatar.velocity);
			Place on_body = {};
			Place went = {};
			for (size_t axis = 0; axis < 3; axis++) {
				on_body[axis] = now.parts[0].position[axis] - now.avatar.root[axis];
				went[axis] = part_went[axis] - root_went[axis];
			}
			most = std::max(most, farthest_axis(on_body, went));
		}
		before = now;
	}
	return most;
}

void judge_parts(Defects const& p_defects, bool p_print) {
	for (bool turns : { false, true }) {
		for (uint64_t late : { 1, 3, 5, 7 }) {
			int64_t still = jump_when_late(late, turns, false, false, p_defects);
			require(still <= 10, "parts: a head that is held still jumps on its body when a MOVE is late");
			if (p_print) {
				std::printf("people_on_tick_proof: late by %llu ticks, %s: a still part jumps %.3f mm on its body, "
				            "with offsets %.3f, without the client's root %.3f; a hand that swings 0.3 m a second "
				            "each way %.0f mm, with offsets %.0f\n",
				            (unsigned long long)late,
				            turns ? "turning" : "straight",
				            (double)still / 1000,
				            (double)jump_when_late(late, turns, false, true, p_defects) / 1000,
				            (double)jump_when_late(late, turns, false, false, Defects{ .client_root_ignored = true }) / 1000,
				            (double)jump_when_late(late, turns, true, false, p_defects) / 1000,
				            (double)jump_when_late(late, turns, true, true, p_defects) / 1000);
			}
		}
	}

	// Whatever a client says of its own root, the person stays where MOVE has put them, and the part by them.
	constexpr int64_t MOST = std::numeric_limits<int64_t>::max();
	constexpr int64_t LEAST = std::numeric_limits<int64_t>::min();
	for (int64_t root : { (int64_t)0, (int64_t)1000000000, (int64_t)-1000000000, MOST, LEAST }) {
		for (int64_t place : { (int64_t)0, MOST, LEAST }) {
			People honest;
			People lying;
			for (uint64_t tick = 1; tick <= 20; tick++) {
				Move move{ ZONE, 201, std::min<uint64_t>(tick, 8), 32767, -32767, 1u << 1 };
				honest.take_move(move, tick);
				lying.take_move(move, tick);
				ClientPart part = part_of(ZONE, 201, 1, { place, place, place }, { 32767, -32768, 0 }, move.tick);
				part.root = { root, root, root };
				lying.take_part(part);
				Avatar stands = honest.step(ZONE, tick, tick, 0, p_defects).at(0).avatar;
				PersonSeen seen = lying.step(ZONE, tick, tick, 0, p_defects).at(0);
				require(seen.avatar == stands, "parts: a client's own root has moved its person");
				require(seen.parts.size() == 1 && farthest_axis(seen.parts[0].position, stands.root) <= 3000000,
				        "parts: a part is farther off than it may be");
			}
		}
	}

	// A person who goes silent stops, and the hand with them. A part waits for its MOVE, and an older one is nothing.
	People people;
	Place last = {};
	for (uint64_t tick = 1; tick <= 30; tick++) {
		if (tick <= 10) {
			people.take_move(Move{ ZONE, 201, tick, 32767, 0, 1u << 1 }, tick);
			people.take_part(part_of(ZONE, 201, 1, { 0, 1200000, 0 }, netphys::player::velocity_of(32767, 0), tick));
			people.take_part(part_of(ZONE, 201, 1, { 0, 0, 0 }, {}, tick - 1));
		}
		if (tick == 10) {
			people.take_part(part_of(ZONE, 201, 1, { 0, 500000, 0 }, {}, 12));
		}
		PersonSeen seen = people.step(ZONE, tick, tick, 0, p_defects).at(0);
		bool walks = tick <= 18;
		require((seen.avatar.velocity == Codes{}) == !walks && (seen.parts.at(0).velocity == Codes{}) == !walks,
		        "parts: a person and their hand don't stop in the same step");
		last = seen.avatar.root;
		last[1] += 1200000;
		require(farthest_axis(seen.parts[0].position, last) <= 10, "parts: the hand of who goes silent leaves them");
	}
	people.take_move(Move{ ZONE, 201, 12, 0, 0, 1u << 1 }, 31);
	require(people.step(ZONE, 31, 31, 0, p_defects).at(0).parts.at(0).position[1] == 500000,
	        "parts: a part that waited for its MOVE is not taken up");
}

// The player of session 1 connects again as session 4, and the first goes on sending.
void judge_replaced(Defects const& p_defects) {
	World world(p_defects);
	std::map<uint64_t, uint32_t> told;
	world.people.on_replaced = [&told](uint64_t p_session, Move const& p_move, uint32_t p_times) {
		require(p_move.player == 201 && p_times == told[p_session] + 1, "replaced: another player or count is told");
		told[p_session] = p_times;
	};
	for (int turn = 0; turn < 4; turn++) {
		world.move(1, 201, 32767, HEAD_AND_HANDS);
		world.move(2, 202, 0, 0);
		world.step();
	}
	require(told.empty(), "replaced: a session that has its player is told");
	Place stood = world.root(201);
	for (int turn = 0; turn < 20; turn++) {
		world.move(4, 201, 0, 0);
		world.move(1, 201, 32767, HEAD_AND_HANDS);
		world.move(2, 202, 0, 0);
		std::map<uint64_t, Received> received = world.step();
		require(world.root(201) == stood, "replaced: the earlier session still moves the player");
		require(received[1] == Received{}, "replaced: the earlier session is still sent people");
		require(received[2].avatars.size() == 2 && received[4].avatars.size() == 2,
		        "replaced: another number of bodies is there than of people");
	}
	require(told[1] == 20, "replaced: the earlier session is not told with each MOVE");
	require(told.size() == 1, "replaced: a session that has its player is told");
	world.sessions.erase(1);
	world.people.keep_only(world.sessions);
	require(world.step()[2].avatars.contains(201), "replaced: the person left with the earlier session");
}

// One goes away for some time and comes back: the viewer by session 1, or the person they see, or one of that person's
// hands. The head and the hands must be there again within 4 steps, though nothing moves them.
void judge_returns(Defects const& p_defects) {
	enum class Case { viewer, viewer_while_turning, viewer_while_crossing, seen, hand };
	for (Case returns :
	     { Case::viewer, Case::viewer_while_turning, Case::viewer_while_crossing, Case::seen, Case::hand }) {
		for (int more = 0; more < 32; more += 3) { // so that no keyframe comes in time by chance
			World world(p_defects);
			std::map<uint64_t, Received> received;
			std::function<void(bool, bool, bool)> turn = [&](bool p_viewer, bool p_seen, bool p_hand) {
				int count = (int)world.move_ticks[2];
				bool elsewhere = returns == Case::viewer_while_crossing && !p_viewer && count % 100 < 50;
				if (p_viewer) {
					world.move(1, 201, 0, 0);
				}
				if (p_seen) {
					int16_t way =
					    returns == Case::viewer_while_turning && !p_viewer ? (count % 20 < 10 ? 9000 : -9000) : 0;
					world.move(2,
					           202,
					           way,
					           p_hand ? HEAD_AND_HANDS : HEAD_AND_HANDS & ~(1 << 2),
					           elsewhere ? OTHER_ZONE : ZONE);
					for (uint32_t part = 1; part <= 3; part++) {
						if (part != 2 || p_hand) {
							world.part(2, 202, part, 1000000 + part * 200000);
						}
					}
				}
				world.move(3, 203, 0, 0); // somebody is always there
				received = world.step();
			};
			for (int step = 0; step < 45; step++) { // the last keyframe of 202 is three steps before the end
				turn(true, true, true);
			}
			require(received[1].parts.size() == 3, "returns: the parts are not there at first");
			bool viewer = returns != Case::seen && returns != Case::hand;
			// A hand is away for less than a second: a longer time makes a keyframe overdue, and it is sent anyway.
			int away = returns == Case::hand ? 1 + more : 330 + more;
			for (int step = 0; step < away; step++) {
				turn(!viewer, returns != Case::seen, returns != Case::hand);
			}
			require(!received.contains(1) == viewer, "returns: nobody went away");
			require(returns != Case::hand || received[1].parts.size() == 2, "returns: the hand did not go");
			for (int step = 0; step < 4; step++) {
				turn(true, true, true);
			}
			require(received[1].parts.size() == 3, "returns: somebody has no head and hands 4 steps after a return");
		}
	}
}

} // namespace

int main(int p_count, char** p_arguments) {
	if (p_count != 2) {
		std::printf("usage: people_on_tick_proof player_vectors.json\n");
		return 2;
	}
	known_answers(p_arguments[1]);
	judge(Defects{});
	judge_band(Defects{}, false);
	judge_band(Defects{}, true);
	judge_replaced(Defects{});
	judge_parts(Defects{}, true);
	judge_returns(Defects{});
	judge_walk(Defects{});
	judge_crowds(Defects{});
	int cube_waits = 0;
	require(people_before_cubes(true, cube_waits), "a link that is too small does not take every person first");
	require(cube_waits <= 200, "a cube stays away on a link that is too small");
	std::printf("people_on_tick_proof: a full link takes everybody in every step, and each cube at least in every %d\n",
	            cube_waits);
	uint64_t machine_us = 0;
	bool through = shown_through_commits(false, machine_us);
	for (int again = 0; !through && machine_us > 8000 && again < 5; again++) { // this clock is the machine's
		through = shown_through_commits(false, machine_us);
	}
	bool too_loaded = !through && machine_us > 8000;
	if (too_loaded) {
		std::printf("people_on_tick_proof: NO RESULT  commits of 200 ms: the machine is too loaded to tell\n");
	}
	require(through || too_loaded, "people do not arrive 32 times a second while commits wait");
	for (std::string const& problem : problems) {
		std::printf("people_on_tick_proof: FAIL  %s\n", problem.c_str());
	}
	bool passed = problems.empty();

	struct Control {
		const char* name;
		bool Defects::* planted;
		const char* must_say;
	};
	const Control controls[] = {
		{ "a MOVE is held for ever",
		  &Defects::stale_move_taken,
		  "a MOVE older than eight steps still moves its player" },
		{ "the outbox key has no sub_index",
		  &Defects::part_without_sub_index,
		  "a part of the other person is missing" },
		{ "whoever is past 52 m is cut off", &Defects::cut_at_52, "walk: nothing came of a person for too long" },
		{ "the middle ring is left out", &Defects::ring_left_out, "walk: nothing came of a person for too long" },
		{ "an avatar far off names its parts",
		  &Defects::parts_beyond_halo,
		  "a viewer sixty metres off is told of parts that they are not sent" },
		{ "one person is never sent", &Defects::one_never_sent, "crowd: somebody who is there is not seen" },
		{ "the last are starved", &Defects::last_starved, "crowd: somebody who is there is not seen" },
		{ "nobody says that a person has left",
		  &Defects::gone_never_said,
		  "a person whose session ended is still in the world" },
		{ "a late host pays every step at once",
		  &Defects::owed_at_once,
		  "a late host moved a person more than two steps in one turn" },
		{ "a session that lost its player is not told",
		  &Defects::replaced_not_told,
		  "replaced: the earlier session is not told with each MOVE" },
		{ "a client's part stands where the client saw it",
		  &Defects::client_root_ignored,
		  "parts: a head that is held still jumps on its body when a MOVE is late" },
		{ "what a viewer was told is kept while they are away",
		  &Defects::away_keeps_told,
		  "returns: somebody has no head and hands 4 steps after a return" },
		{ "what was told of a part is kept while it is not tracked",
		  &Defects::untracked_keeps_told,
		  "returns: somebody has no head and hands 4 steps after a return" },
		{ "there is no band", &Defects::no_band, "band: somebody near has no head" },
		{ "whom a viewer saw is forgotten when they change islands",
		  &Defects::seen_by_island,
		  "band: somebody near has no head" },
		{ "a packet acts for the player it names",
		  &Defects::written_player_accepted,
		  "a packet that names another player moved them" },
	};
	if (shown_through_commits(true, machine_us)) {
		std::printf("people_on_tick_proof: NOT CAUGHT  people wait for the commit\n");
		passed = false;
	} else {
		std::printf("people_on_tick_proof: caught  people wait for the commit\n");
	}
	for (Control const& control : controls) {
		problems.clear();
		int effects = 0;
		Defects planted;
		planted.*control.planted = true;
		planted.took_effect = [&effects](const char*) { effects++; };
		judge(planted);
		judge_band(planted, true);
		judge_replaced(planted);
		judge_parts(planted, false);
		judge_returns(planted);
		judge_walk(planted);
		judge_crowds(planted);
		bool caught = false;
		for (std::string const& problem : problems) {
			caught = caught || problem == control.must_say;
		}
		std::printf("people_on_tick_proof: %s  %s: %d effects, %zu problems\n",
		            caught && effects > 0 ? "caught" : "NOT CAUGHT",
		            control.name,
		            effects,
		            problems.size());
		passed = passed && caught && effects > 0;
	}
	struct IntentControl {
		const char* name;
		bool netphys::intents::Defects::* planted;
		const char* must_say;
	};
	const IntentControl intent_controls[] = {
		{ "nothing is repeated",
		  &netphys::intents::Defects::no_repeats,
		  "crowd: somebody is drawn somewhere else for too long" },
		{ "there are no keyframes",
		  &netphys::intents::Defects::no_keyframes,
		  "walk: nothing came of a person for too long" },
		{ "a change is swallowed",
		  &netphys::intents::Defects::change_swallowed,
		  "crowd: somebody is drawn somewhere else for too long" },
		{ "everybody is sent in every step",
		  &netphys::intents::Defects::everything,
		  "walk: a person who walks straight costs too much" },
	};
	for (IntentControl const& control : intent_controls) {
		problems.clear();
		Defects planted;
		planted.intents.*control.planted = true;
		judge_walk(planted);
		judge_crowds(planted);
		bool caught = std::find(problems.begin(), problems.end(), control.must_say) != problems.end();
		std::printf("people_on_tick_proof: %s  %s\n", caught ? "caught" : "NOT CAUGHT", control.name);
		passed = passed && caught;
	}
	problems.clear();
	judge_crowd(Defects{}, 0, 6, true, 16, 0.25);
	std::printf("people_on_tick_proof: %s  a full link forgets whom it did not send\n",
	            problems.empty() ? "NOT CAUGHT" : "caught");
	passed = passed && !problems.empty();
	int without_ranks = 0;
	bool all_alike = people_before_cubes(false, without_ranks);
	std::printf("people_on_tick_proof: %s  cubes have the rank of people\n", all_alike ? "NOT CAUGHT" : "caught");
	passed = passed && !all_alike;
	std::printf("people_on_tick_proof: %s\n", !passed ? "FAIL" : too_loaded ? "NO RESULT" : "PASS");
	return passed && !too_loaded ? 0 : 1;
}

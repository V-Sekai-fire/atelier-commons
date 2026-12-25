/*
 * people_client.cpp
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

// People who walk, each on a real WebTransport session, against a live netphysd with NETPHYSD_PEOPLE=1, and a judge of
// what each of them is sent.
//
//   people_client band  --cert-dir DIR [--port 7443] [--zone 7777] [--player-base 203]
//   people_client crowd --cert-dir DIR [...] [--people 8] [--seconds 20]
//
// band: two people walk apart past 52 m and back, first one and then the other, while one of them holds a cube at the
// start. A third session acts for the first of them in every packet it sends, and a fourth never says MOVE. The judge
// asks the server for no list: the places are those of each person's own avatar as their own session got it, held to
// where the walk they asked for takes them, and an avatar's `tick` says which places go together.
// crowd: everybody walks a circle with head and hands, and must be sent everybody else.
//
// It prints a line for each check and a last PASS or FAIL.
extern "C" {
#include "fz_ca.h"
#include "fz_quic.h"
}
extern "C" void fz_set_fixed_time(int64_t when);

#include "fdbserver/netphys/NetphysLeaves.h"
#include "fdbserver/netphys/NetphysVisCheck.h"
#include "fdbserver/netphys/NetphysWire.h"
#include "fdbserver/netphys/player_packets.h"

#include <algorithm>
#include <arpa/inet.h>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <functional>
#include <map>
#include <netinet/in.h>
#include <optional>
#include <poll.h>
#include <set>
#include <string>
#include <sys/socket.h>
#include <unistd.h>
#include <vector>

using namespace netphys::player;
using netphys::vischeck::Point;

namespace {

constexpr uint32_t LOOPBACK_ADDRESS = 0x7f000001;
constexpr uint64_t STEP_US = 31250;
constexpr double METRES_PER_SECOND = 4.0;
constexpr uint32_t HELD_CUBE = 7;
constexpr int64_t HEAD_HEIGHT_UM = 1600000;
constexpr int64_t FORGED_HEIGHT_UM = 2900000;

int failures = 0;

void check(bool p_holds, std::string const& p_what) {
	std::printf("people_client: %s  %s\n", p_holds ? "ok  " : "FAIL", p_what.c_str());
	failures += p_holds ? 0 : 1;
}

uint64_t now_us() {
	struct timespec now {};
	clock_gettime(CLOCK_MONOTONIC, &now);
	return (uint64_t)now.tv_sec * 1000000ull + (uint64_t)now.tv_nsec / 1000ull;
}

struct CubeSent {
	uint32_t gid = 0;
	Place place = {};
	std::optional<Place> root; // where the receiver stood by its newest own avatar
};

struct Session {
	int socket = -1;
	uint16_t port = 0;
	fz_quic* quic = nullptr;
	uint32_t player = 0;
	uint64_t move_tick = 0;
	int16_t direction_x = 0;
	int16_t direction_z = 0;
	bool moves = true;
	bool holds = false;
	bool committed = false;
	// What came: avatars by player and tick, the ticks of each player's parts, and cubes.
	std::map<uint32_t, std::map<uint64_t, Avatar>> avatars;
	std::map<std::pair<uint32_t, uint32_t>, std::map<uint64_t, TrackedPart>> parts;
	std::vector<CubeSent> cubes;
	uint64_t heartbeats = 0;
	uint64_t bytes = 0;

	std::optional<Place> root() const {
		std::map<uint32_t, std::map<uint64_t, Avatar>>::const_iterator own = avatars.find(player);
		return own == avatars.end() ? std::nullopt : std::optional<Place>(own->second.rbegin()->second.root);
	}

	static void received(void* p_session, const uint8_t* p_bytes, size_t p_count) {
		Session& session = *static_cast<Session*>(p_session);
		if (p_count == (size_t)netphys::WIRE_REPLY_BYTES) {
			uint8_t outcome = 1;
			uint32_t gid = 0;
			netphys::decodeReply(p_bytes, outcome, gid);
			session.committed = session.committed || outcome == 0;
			return;
		}
		Avatar avatar;
		TrackedPart part;
		netphys::EntityPacket packet;
		if (decode_avatar(p_bytes, p_count, avatar)) {
			session.avatars[avatar.player][avatar.tick] = avatar;
		} else if (decode_tracked_part(p_bytes, p_count, part)) {
			session.parts[{ part.player, part.part }][part.tick] = part;
		} else if (p_count == (size_t)netphys::ENTITY_PACKET_BYTES && netphys::decodeEntityPacket(p_bytes, packet)) {
			if (packet.classOwner >> 24 == netphys::CLASS_COMMAND) {
				session.heartbeats++;
			} else {
				session.cubes.push_back({ packet.gid, { packet.posUm[0], packet.posUm[1], packet.posUm[2] }, session.root() });
			}
		}
	}

	bool open(netphys::LeafSet const& p_leaves, uint16_t p_server_port, uint32_t p_player) {
		player = p_player;
		socket = ::socket(AF_INET, SOCK_DGRAM | SOCK_NONBLOCK, 0);
		int buffer = 4 << 20;
		setsockopt(socket, SOL_SOCKET, SO_RCVBUF, &buffer, sizeof buffer);
		struct sockaddr_in address {};
		address.sin_family = AF_INET;
		address.sin_addr.s_addr = htonl(LOOPBACK_ADDRESS);
		socklen_t length = sizeof address;
		if (bind(socket, (struct sockaddr*)&address, sizeof address) != 0 ||
		    getsockname(socket, (struct sockaddr*)&address, &length) != 0) {
			return false;
		}
		port = ntohs(address.sin_port);
		quic = fz_quic_new(
		    0, p_leaves.clientCertificate.c_str(), p_leaves.clientKey.c_str(), p_leaves.root.c_str(), now_us());
		if (quic == nullptr) {
			return false;
		}
		fz_quic_set_datagram_receiver(quic, &Session::received, this);
		return fz_quic_connect(quic, LOOPBACK_ADDRESS, p_server_port, netphys::SERVER_LEAF_NAME, now_us()) == 0;
	}

	void flush() {
		uint8_t packet[2048];
		for (int round = 0; round < 64; round++) {
			size_t count = 0;
			uint32_t to = 0;
			uint16_t to_port = 0;
			fz_quic_prepare(quic, now_us(), packet, sizeof packet, &count, &to, &to_port);
			if (count == 0) {
				return;
			}
			struct sockaddr_in address {};
			address.sin_family = AF_INET;
			address.sin_addr.s_addr = htonl(to);
			address.sin_port = htons(to_port);
			sendto(socket, packet, count, 0, (struct sockaddr*)&address, sizeof address);
		}
	}

	void pump() {
		uint8_t packet[2048];
		struct sockaddr_in from {};
		socklen_t length = sizeof from;
		ssize_t count = 0;
		while ((count = recvfrom(socket, packet, sizeof packet, 0, (struct sockaddr*)&from, &length)) > 0) {
			bytes += (uint64_t)count;
			fz_quic_incoming(quic,
			                 packet,
			                 (size_t)count,
			                 ntohl(from.sin_addr.s_addr),
			                 ntohs(from.sin_port),
			                 LOOPBACK_ADDRESS,
			                 port,
			                 now_us());
		}
		flush();
	}

	// fz_quic holds one datagram each way, so each goes before the next is made.
	void send(const uint8_t* p_bytes, size_t p_count) {
		fz_quic_send_datagram(quic, p_bytes, p_count);
		flush();
	}
	void send_move(uint32_t p_zone, uint32_t p_as, uint16_t p_parts) {
		uint8_t packet[netphys::ENTITY_PACKET_BYTES];
		encode_move(Move{ p_zone, p_as, ++move_tick, direction_x, direction_z, p_parts }, packet);
		send(packet, sizeof packet);
	}
	void send_part(uint32_t p_zone, uint32_t p_as, uint32_t p_part, Place const& p_offset) {
		uint8_t packet[netphys::ENTITY_PACKET_BYTES];
		encode_tracked_part(TrackedPart{ p_zone, p_as, p_part, p_offset, {}, {}, 0, move_tick }, packet);
		send(packet, sizeof packet);
	}
	void request(uint8_t p_action, uint32_t p_zone, uint32_t p_gid) {
		uint8_t packet[netphys::WIRE_REQUEST_BYTES];
		netphys::encodeRequest(netphys::WireRequest{ p_action, p_zone, p_gid, player }, packet);
		send(packet, sizeof packet);
	}
	void push_cube(uint32_t p_zone, uint32_t p_gid, Place const& p_place) {
		netphys::EntityPacket push;
		push.gid = p_gid;
		std::copy(p_place.begin(), p_place.end(), push.posUm);
		push.hlc = move_tick;
		push.classOwner = (4u << 24) | player;
		push.subIndex = p_zone;
		uint8_t packet[netphys::ENTITY_PACKET_BYTES];
		netphys::encodeEntityPacket(push, packet);
		send(packet, sizeof packet);
	}
};

struct Options {
	std::string certificates;
	uint16_t port = 7443;
	uint32_t zone = 7777;
	uint32_t player_base = 203;
	int people = 8;
	double seconds = 20;
};

struct World {
	Options options;
	std::vector<Session> sessions;
	uint64_t next_step_us = 0;

	bool open(netphys::LeafSet const& p_leaves, size_t p_count) {
		sessions.resize(p_count);
		for (size_t index = 0; index < p_count; index++) {
			if (!sessions[index].open(p_leaves, options.port, options.player_base + (uint32_t)index)) {
				return false;
			}
		}
		uint64_t until = now_us() + 15000000;
		while (now_us() < until) {
			pump();
			if (std::all_of(sessions.begin(), sessions.end(), [](Session const& p_session) {
				    return fz_quic_session(p_session.quic) == FZ_WT_UP;
			    })) {
				return true;
			}
		}
		return false;
	}

	void pump() {
		std::vector<struct pollfd> polls;
		for (Session& session : sessions) {
			session.pump();
			polls.push_back({ session.socket, POLLIN, 0 });
		}
		poll(polls.data(), polls.size(), 1);
	}

	// Steps of 1/32 s until p_done or for p_seconds; false when the time ran out before p_done.
	bool run(double p_seconds, std::function<void()> const& p_step, std::function<bool()> const& p_done) {
		uint64_t until = now_us() + (uint64_t)(p_seconds * 1e6);
		next_step_us = std::max(next_step_us, now_us());
		while (now_us() < until) {
			pump();
			if (now_us() < next_step_us) {
				continue;
			}
			next_step_us += STEP_US;
			p_step();
			if (p_done()) {
				return true;
			}
		}
		return false;
	}
};

double metres(int64_t p_micrometres) {
	return (double)p_micrometres / 1e6;
}
Point point_of(Place const& p_place) {
	return { p_place[0], p_place[1], p_place[2] };
}
std::string text(const char* p_format, double p_one, double p_other = 0, double p_third = 0) {
	char line[256];
	std::snprintf(line, sizeof line, p_format, p_one, p_other, p_third);
	return line;
}

// Each tick at which both have their own avatar: the viewer must have the other's, and the head that goes with it,
// exactly when the rule says so. A tick's packets can be lost, so a miss counts when no tick within half a second has
// come either; what must not be sent has no such allowance.
void judge_band(Session const& p_viewer, Session const& p_other, uint64_t p_from_tick) {
	std::map<uint64_t, Avatar> const& own = p_viewer.avatars.at(p_viewer.player);
	std::map<uint64_t, Avatar> const& theirs = p_other.avatars.at(p_other.player);
	std::map<uint64_t, Avatar> none;
	std::map<uint32_t, std::map<uint64_t, Avatar>>::const_iterator found = p_viewer.avatars.find(p_other.player);
	std::map<uint64_t, Avatar> const& sent = found == p_viewer.avatars.end() ? none : found->second;
	std::map<uint64_t, TrackedPart> no_parts;
	std::map<std::pair<uint32_t, uint32_t>, std::map<uint64_t, TrackedPart>>::const_iterator found_parts =
	    p_viewer.parts.find({ p_other.player, 1u });
	std::map<uint64_t, TrackedPart> const& heads = found_parts == p_viewer.parts.end() ? no_parts : found_parts->second;
	std::function<bool(uint64_t)> avatar_near = [&](uint64_t p_tick) {
		std::map<uint64_t, Avatar>::const_iterator at = sent.lower_bound(p_tick < 16 ? 0 : p_tick - 16);
		return at != sent.end() && at->first <= p_tick + 16;
	};
	std::function<bool(uint64_t)> head_near = [&](uint64_t p_tick) {
		std::map<uint64_t, TrackedPart>::const_iterator at = heads.lower_bound(p_tick < 16 ? 0 : p_tick - 16);
		return at != heads.end() && at->first <= p_tick + 16;
	};
	bool saw = true;
	int judged = 0, seen_in_band = 0, unseen_in_band = 0, unseen_beyond = 0;
	int missed = 0, extra = 0, extra_parts = 0, missed_parts = 0, wrong_places = 0, gaps = 0;
	double farthest_seen = 0;
	double nearest_unseen = 1e9;
	for (std::pair<const uint64_t, Avatar> const& at : own) {
		std::map<uint64_t, Avatar>::const_iterator other = theirs.find(at.first);
		if (at.first < p_from_tick || other == theirs.end()) {
			continue;
		}
		judged++;
		Point here = point_of(at.second.root);
		Point there = point_of(other->second.root);
		int64_t apart = std::abs(here.x - there.x);
		bool wanted = netphys::vischeck::sees(here, { p_other.player, there, 0, saw }, 0);
		saw = wanted;
		bool band = apart > 50000000 && apart <= 52000000;
		seen_in_band += band && wanted ? 1 : 0;
		unseen_in_band += band && !wanted ? 1 : 0;
		unseen_beyond += apart > 52000000 ? 1 : 0;
		std::map<uint64_t, Avatar>::const_iterator avatar = sent.find(at.first);
		if (wanted) {
			farthest_seen = std::max(farthest_seen, metres(apart));
			gaps += avatar == sent.end() ? 1 : 0;
			missed += avatar_near(at.first) ? 0 : 1;
			missed_parts += head_near(at.first) ? 0 : 1;
			wrong_places += avatar != sent.end() && avatar->second.root != other->second.root ? 1 : 0;
		} else {
			nearest_unseen = std::min(nearest_unseen, metres(apart));
			extra += avatar != sent.end() ? 1 : 0;
			extra_parts += heads.contains(at.first) ? 1 : 0;
		}
	}
	std::string who = std::to_string(p_viewer.player) + " of " + std::to_string(p_other.player) + ": ";
	std::printf("people_client: %s%d ticks; %d in the band seen, %d in the band not seen, %d beyond; seen to %.2f m, not seen "
	            "from %.2f m; %d ticks lost\n",
	            who.c_str(),
	            judged,
	            seen_in_band,
	            unseen_in_band,
	            unseen_beyond,
	            farthest_seen,
	            nearest_unseen,
	            gaps);
	check(seen_in_band >= 10 && unseen_in_band >= 10 && unseen_beyond >= 10, who + "the walk passed the band both ways");
	check(farthest_seen > 51 && nearest_unseen < 51, who + "leaving at 51 m was still seen, and coming at 51 m not yet");
	check(missed == 0, who + "was sent them wherever they must be seen, missed " + std::to_string(missed));
	check(missed_parts == 0, who + "and their head with them, missed " + std::to_string(missed_parts));
	check(extra == 0, who + "was not sent them beyond, sent " + std::to_string(extra));
	check(extra_parts == 0, who + "nor any part of them, sent " + std::to_string(extra_parts));
	check(wrong_places == 0, who + "sees them where they see themselves");
	int forged = 0;
	for (std::pair<const uint64_t, TrackedPart> const& head : heads) {
		std::map<uint64_t, Avatar>::const_iterator avatar = sent.find(head.first);
		forged += avatar != sent.end() && head.second.position[1] - avatar->second.root[1] != HEAD_HEIGHT_UM ? 1 : 0;
	}
	check(forged == 0, who + "sees their own head and nobody else's in its place, wrong " + std::to_string(forged));
}

int run_band(World& r_world, netphys::LeafSet const& p_leaves) {
	if (!r_world.open(p_leaves, 4)) {
		check(false, "four sessions are up");
		return 1;
	}
	uint32_t zone = r_world.options.zone;
	Session& first = r_world.sessions[0];
	Session& second = r_world.sessions[1];
	Session& forger = r_world.sessions[2];
	Session& silent = r_world.sessions[3];
	std::function<bool()> never = [] { return false; };
	std::function<int()> sent_so_far = [&] {
		size_t sent = 0;
		for (Session const& session : r_world.sessions) {
			sent += session.avatars.size() + session.parts.size() + session.cubes.size();
		}
		return (int)sent;
	};
	r_world.run(2, [] {}, never);
	check(sent_so_far() == 0, "before anybody moves nobody is sent anything, sent " + std::to_string(sent_so_far()));
	check(first.heartbeats > 0 && silent.heartbeats > 0, "but the heartbeat of the island");

	// By integration of what each asked for: the wall clock is the walker's own, so this is not the server's word.
	double asked[2] = { 0, 0 };
	double error_most = 0;
	std::optional<int64_t> start[2];
	std::function<void()> step = [&] {
		for (int person = 0; person < 2; person++) {
			Session& session = r_world.sessions[person];
			session.send_move(zone, session.player, 1u << 1);
			session.send_part(zone, session.player, 1, { 0, HEAD_HEIGHT_UM, 0 });
			asked[person] += session.direction_x / 32767.0 * METRES_PER_SECOND / 32;
			std::optional<Place> root = session.root();
			if (root.has_value()) {
				start[person] = start[person].value_or((*root)[0]);
				error_most = std::max(error_most, std::abs(metres((*root)[0] - *start[person]) - asked[person]));
			}
		}
		if (first.holds) {
			first.push_cube(zone, HELD_CUBE, { 0, 1200000, 0 });
		}
		// The forger is a person of its own, who also writes the first one's number.
		forger.send_move(zone, forger.player, 0);
		forger.direction_x = -32767;
		forger.move_tick += 100000;
		forger.send_move(zone, first.player, 1u << 1);
		forger.send_part(zone, first.player, 1, { 0, FORGED_HEIGHT_UM, 0 });
		forger.move_tick -= 100000;
		forger.direction_x = 0;
	};
	std::function<double()> apart = [&] {
		std::optional<Place> one = first.root();
		std::optional<Place> other = second.root();
		return one.has_value() && other.has_value() ? std::abs(metres((*one)[0] - (*other)[0])) : 0.0;
	};
	r_world.run(2, step, never);
	first.request(0, zone, HELD_CUBE);
	r_world.run(1, step, never);
	first.holds = first.committed;
	check(first.holds, "the first one holds a cube at the start");
	uint64_t from_tick = first.avatars.empty() ? 0 : first.avatars[first.player].rbegin()->first;
	// Away from one another: whoever stands at the smaller X walks to smaller X.
	int16_t away = first.root().value_or(Place{})[0] < second.root().value_or(Place{})[0] ? -32767 : 32767;
	for (int walker = 0; walker < 2; walker++) {
		Session& walks = r_world.sessions[walker];
		int16_t outward = walker == 0 ? away : (int16_t)-away;
		walks.direction_x = outward;
		check(r_world.run(40, step, [&] { return apart() > 54; }), std::to_string(walks.player) + " walks out past 52 m");
		walks.direction_x = 0;
		r_world.run(1, step, never);
		walks.direction_x = (int16_t)-outward;
		check(r_world.run(40, step, [&] { return apart() < 45; }), std::to_string(walks.player) + " walks back");
		walks.direction_x = 0;
		r_world.run(1, step, never);
	}
	first.request(3, zone, HELD_CUBE);
	r_world.run(1, step, never);
	if (first.root().has_value() && second.root().has_value()) {
		judge_band(first, second, from_tick);
		judge_band(second, first, from_tick);
	} else {
		check(false, "both are sent their own avatar");
	}
	check(error_most < 4, text("nobody is ever %.2f m from where the walk they asked for takes them (4 at most)", error_most));
	int far_cubes = 0;
	int own_far = 0;
	double cube_most = 0;
	for (Session const* session : { &first, &second }) {
		for (CubeSent const& cube : session->cubes) {
			if (!cube.root.has_value()) {
				far_cubes++;
				continue;
			}
			double distance = std::hypot(metres(cube.place[0] - (*cube.root)[0]), metres(cube.place[2] - (*cube.root)[2]));
			cube_most = std::max(cube_most, distance);
			// A metre for the time between the avatar and the cube.
			far_cubes += distance > 53 ? 1 : 0;
			own_far += distance > 53 && session == &first && cube.gid == HELD_CUBE ? 1 : 0;
		}
	}
	check(!first.cubes.empty() && !second.cubes.empty(), "both are sent cubes near them");
	check(far_cubes == 0, "no cube is sent from beyond, sent " + std::to_string(far_cubes) + text(", the farthest %.2f m", cube_most));
	check(own_far == 0, "nor the cube the first one still held");
	check(silent.avatars.empty() && silent.parts.empty() && silent.cubes.empty(),
	      "whoever never says MOVE is sent no person and no cube, sent " + std::to_string(silent.cubes.size()) + " cubes");
	return failures == 0 ? 0 : 1;
}

int run_crowd(World& r_world, netphys::LeafSet const& p_leaves) {
	Options const& options = r_world.options;
	if (!r_world.open(p_leaves, (size_t)options.people)) {
		check(false, "every session is up");
		return 1;
	}
	uint64_t steps = 0;
	std::function<void()> step = [&] {
		steps++;
		for (Session& session : r_world.sessions) {
			double angle = (double)steps / 32.0 * 2 * M_PI / 10 + session.player;
			session.direction_x = (int16_t)std::lround(9830 * std::cos(angle));
			session.direction_z = (int16_t)std::lround(9830 * std::sin(angle));
			session.send_move(options.zone, session.player, 0b1110);
			for (uint32_t part = 1; part <= 3; part++) {
				session.send_part(options.zone, session.player, part, { 0, HEAD_HEIGHT_UM - (part > 1 ? 600000 : 0), 0 });
			}
		}
	};
	std::function<bool()> never = [] { return false; };
	r_world.run(3, step, never);
	for (Session& session : r_world.sessions) {
		session.avatars.clear();
		session.parts.clear();
		session.bytes = 0;
	}
	uint64_t from = now_us();
	r_world.run(options.seconds, step, never);
	double seconds = (double)(now_us() - from) / 1e6;
	double slowest = 1e9;
	double slowest_part = 1e9;
	double bytes_most = 0;
	for (Session& viewer : r_world.sessions) {
		bytes_most = std::max(bytes_most, (double)viewer.bytes / seconds);
		for (Session& other : r_world.sessions) {
			slowest = std::min(slowest, (double)viewer.avatars[other.player].size() / seconds);
			for (uint32_t part = 1; part <= 3 && &viewer != &other; part++) {
				slowest_part = std::min(slowest_part, (double)viewer.parts[{ other.player, part }].size() / seconds);
			}
		}
	}
	check(slowest >= 28, text("everybody is sent everybody at least 28 times a second, the least %.1f", slowest));
	check(slowest_part >= 28, text("and every hand and head, the least %.1f", slowest_part));
	std::printf("people_client: %d people for %.1f s; the most to one of them is %.0f bytes a second\n",
	            options.people,
	            seconds,
	            bytes_most);
	return failures == 0 ? 0 : 1;
}

} // namespace

int main(int p_count, char** p_arguments) {
	World world;
	std::string mode = p_count > 1 ? p_arguments[1] : "";
	for (int index = 2; index + 1 < p_count; index += 2) {
		std::string name = p_arguments[index];
		const char* value = p_arguments[index + 1];
		if (name == "--cert-dir") {
			world.options.certificates = value;
		} else if (name == "--port") {
			world.options.port = (uint16_t)std::atoi(value);
		} else if (name == "--zone") {
			world.options.zone = (uint32_t)std::atoi(value);
		} else if (name == "--player-base") {
			world.options.player_base = (uint32_t)std::atoi(value);
		} else if (name == "--people") {
			world.options.people = std::atoi(value);
		} else if (name == "--seconds") {
			world.options.seconds = std::atof(value);
		} else {
			mode.clear();
		}
	}
	netphys::LeafSet leaves;
	fz_set_fixed_time((int64_t)time(nullptr));
	fz_entropy_force_host(0);
	if ((mode != "band" && mode != "crowd") || fz_crypto_init() != 0 ||
	    !netphys::readClientLeaves(world.options.certificates, leaves)) {
		std::printf("usage: people_client band|crowd --cert-dir DIR [--port N] [--zone N] [--player-base N] [--people N] "
		            "[--seconds S]\n");
		return 2;
	}
	int status = mode == "band" ? run_band(world, leaves) : run_crowd(world, leaves);
	std::printf("people_client: %s\n", status == 0 ? "PASS" : "FAIL");
	return status;
}

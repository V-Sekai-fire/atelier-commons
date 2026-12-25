/*
 * people_recorder.cpp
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

// People who walk by a script, each on a real WebTransport session, and a recording of every packet each of them is
// sent. It judges nothing: gates/scripts/judge_people_sight.py does, from the recording alone.
//
//   people_recorder --cert-dir DIR --script FILE --out PREFIX [--port 7443] [--zone 7777]
//
// It writes PREFIX.packets, one record of 112 bytes for each packet of 100 (u64 microseconds, u32 session, the packet,
// little-endian), and PREFIX.events, one line for each thing that a session did (microseconds, session, player, what).
//
// Each line of the script is "player command arguments", and each player does its lines in order. Places are metres on
// the floor. A player says MOVE 32 times a second from `enter` on.
//   enter               the first MOVE                  | mute S          no MOVE for S seconds, the session stays up
//   wait S              stand still                     | meet NAME COUNT wait until COUNT players are at this meeting
//   pass X Z            walk through at full speed      | go X Z          walk there and stop within three centimetres
//   arc X Z R S         walk for S seconds round (X, Z) at R metres
//   parts MASK          the tracked parts, as in MOVE   | zone Z          the island that MOVE names
//   grab GID / release  a cube                          | hand X Y Z      where the cube is held, from the root
//   turn                the head and the hands turn by 45 degrees twice a second
//   pauses S MS         every S seconds, for MS milliseconds, nothing is read or sent, as when a radio link stands
//   still vanish              the socket is gone, no goodbye  | connect         a new session of the same player
extern "C" {
#include "fz_ca.h"
#include "fz_quic.h"
}
extern "C" void fz_set_fixed_time(int64_t when);

#include "fdbserver/netphys/NetphysLeaves.h"
#include "fdbserver/netphys/NetphysWire.h"
#include "fdbserver/netphys/player_packets.h"

#include <algorithm>
#include <arpa/inet.h>
#include <array>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <fstream>
#include <map>
#include <memory>
#include <netinet/in.h>
#include <optional>
#include <poll.h>
#include <set>
#include <sstream>
#include <string>
#include <sys/socket.h>
#include <unistd.h>
#include <vector>

using namespace netphys::player;

namespace {

constexpr uint32_t LOOPBACK_ADDRESS = 0x7f000001;
constexpr uint64_t STEP_US = 31250;
constexpr uint64_t CONNECT_AGAIN_US = 3000000;
constexpr uint64_t REQUEST_AGAIN_US = 400000;
constexpr double SLOW_WITHIN_METRES = 1.5; // the answer to a MOVE is some steps late
constexpr double STOPPED_WITHIN_METRES = 0.03;
constexpr int HELD_STEPS = 8; // a stick is held for a while, and each turn of it is news to everybody
constexpr double SAME_WAY = 0.03;
constexpr double PASSED_WITHIN_METRES = 0.4;
constexpr uint8_t GRAB = 0;
constexpr uint8_t RELEASE = 3;
constexpr uint32_t CLASS_PROP_BITS = 4u << 24;

FILE* packets_file = nullptr;
FILE* events_file = nullptr;

uint64_t now_us() {
	struct timespec now{};
	clock_gettime(CLOCK_MONOTONIC, &now);
	return (uint64_t)now.tv_sec * 1000000ull + (uint64_t)now.tv_nsec / 1000ull;
}

void write_event(uint32_t p_session, uint32_t p_player, std::string const& p_what) {
	std::fprintf(events_file, "%llu %u %u %s\n", (unsigned long long)now_us(), p_session, p_player, p_what.c_str());
}

struct Command {
	std::string name;
	std::vector<std::string> arguments;
	double number(size_t p_index) const { return std::atof(arguments.at(p_index).c_str()); }
};

struct Session {
	uint32_t number = 0;
	uint32_t player = 0;
	int socket = -1;
	uint16_t port = 0;
	uint16_t server_port = 0;
	fz_quic* quic = nullptr;
	bool up = false;
	bool down = false;
	uint64_t connecting_since = 0;
	uint32_t overflowed = 0;
	std::optional<Avatar> own;
	std::optional<uint8_t> outcome;

	~Session() {
		if (quic != nullptr) {
			fz_quic_free(quic);
		}
		if (socket >= 0) {
			close(socket);
		}
	}

	static void received(void* p_session, const uint8_t* p_bytes, size_t p_count) {
		Session& session = *static_cast<Session*>(p_session);
		if (p_count == (size_t)netphys::WIRE_REPLY_BYTES) {
			uint8_t outcome = 0;
			uint32_t gid = 0;
			netphys::decodeReply(p_bytes, outcome, gid);
			session.outcome = outcome;
			return;
		}
		if (p_count != (size_t)netphys::ENTITY_PACKET_BYTES) {
			return;
		}
		uint64_t at = now_us();
		std::fwrite(&at, 8, 1, packets_file);
		std::fwrite(&session.number, 4, 1, packets_file);
		std::fwrite(p_bytes, 1, p_count, packets_file);
		Avatar avatar;
		if (decode_avatar(p_bytes, p_count, avatar) && avatar.player == session.player) {
			session.own = avatar;
		}
	}

	bool open(netphys::LeafSet const& p_leaves) {
		socket = ::socket(AF_INET, SOCK_DGRAM | SOCK_NONBLOCK, 0);
		int buffer = 8 << 20;
		int yes = 1;
		setsockopt(socket, SOL_SOCKET, SO_RCVBUF, &buffer, sizeof buffer);
		setsockopt(socket, SOL_SOCKET, SO_RXQ_OVFL, &yes, sizeof yes);
		struct sockaddr_in address{};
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
		connecting_since = now_us();
		return fz_quic_connect(quic, LOOPBACK_ADDRESS, server_port, netphys::SERVER_LEAF_NAME, now_us()) == 0;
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
			struct sockaddr_in address{};
			address.sin_family = AF_INET;
			address.sin_addr.s_addr = htonl(to);
			address.sin_port = htons(to_port);
			sendto(socket, packet, count, 0, (struct sockaddr*)&address, sizeof address);
		}
	}

	void pump() {
		uint8_t packet[2048];
		char control[64];
		while (true) {
			struct sockaddr_in from{};
			struct iovec piece = { packet, sizeof packet };
			struct msghdr message{};
			message.msg_name = &from;
			message.msg_namelen = sizeof from;
			message.msg_iov = &piece;
			message.msg_iovlen = 1;
			message.msg_control = control;
			message.msg_controllen = sizeof control;
			ssize_t count = recvmsg(socket, &message, 0);
			if (count <= 0) {
				break;
			}
			// What the kernel dropped because this program was too slow is no fault of the server's: the judge is told.
			for (struct cmsghdr* note = CMSG_FIRSTHDR(&message); note != nullptr; note = CMSG_NXTHDR(&message, note)) {
				uint32_t dropped = 0;
				if (note->cmsg_level == SOL_SOCKET && note->cmsg_type == SO_RXQ_OVFL) {
					std::memcpy(&dropped, CMSG_DATA(note), sizeof dropped);
				}
				if (dropped > overflowed) {
					overflowed = dropped;
					write_event(number, player, "overflow " + std::to_string(dropped));
				}
			}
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
		if (!up && fz_quic_session(quic) == FZ_WT_UP) {
			up = true;
			write_event(number, player, "up");
		}
		if (up && !down && fz_quic_session(quic) != FZ_WT_UP) {
			down = true;
			write_event(number, player, "down");
		}
	}

	// fz_quic holds one datagram, so each goes before the next is made.
	void send(const uint8_t* p_bytes, size_t p_count) {
		fz_quic_send_datagram(quic, p_bytes, p_count);
		flush();
	}
};

struct Walker {
	uint32_t player = 0;
	std::vector<Command> script;
	size_t line = 0;
	uint64_t line_began_us = 0; // 0: the line has not begun
	std::unique_ptr<Session> session;
	uint32_t zone = 0;
	bool in_world = false;
	uint64_t mute_until_us = 0;
	uint64_t move_tick = 0;
	uint16_t parts = 0;
	bool turning = false;
	std::map<uint32_t, std::array<int16_t, 3>> said_pose;
	double direction[2] = { 0, 0 };
	double held_way[2] = { 0, 0 };
	int held_steps = 0;
	std::optional<uint32_t> held;
	double hand[3] = { 0, 1.2, 0 };
	uint64_t requested_us = 0;
	uint64_t next_step_us = 0;
	uint64_t pause_every_us = 0;
	uint64_t pause_us = 0;
	uint64_t next_pause_us = 0;
	bool paused = false;

	bool in_pause(uint64_t p_now) {
		if (pause_every_us == 0 || p_now < next_pause_us) {
			return false;
		}
		if (p_now < next_pause_us + pause_us) {
			if (!paused && session != nullptr) {
				write_event(session->number, player, "pause");
				paused = true;
			}
			return true;
		}
		if (paused && session != nullptr) {
			write_event(session->number, player, "pause_end");
		}
		paused = false;
		next_pause_us += pause_every_us;
		return false;
	}

	bool done() const { return line >= script.size(); }

	void request(uint8_t p_action, uint32_t p_gid) {
		uint8_t packet[netphys::WIRE_REQUEST_BYTES];
		netphys::encodeRequest(netphys::WireRequest{ p_action, zone, p_gid, player }, packet);
		session->outcome.reset();
		session->send(packet, sizeof packet);
		requested_us = now_us();
	}

	// Toward the place, slower as it comes near. True when it is within p_near metres.
	bool walk_to(double p_x, double p_z, double p_near, bool p_slows) {
		if (!session->own.has_value()) {
			return false;
		}
		double way_x = p_x - (double)session->own->root[0] / 1e6;
		double way_z = p_z - (double)session->own->root[2] / 1e6;
		double way = std::hypot(way_x, way_z);
		if (way <= p_near) {
			return true;
		}
		double pace = p_slows ? std::min(1.0, way / SLOW_WITHIN_METRES) : 1.0;
		hold(way_x / way * pace, way_z / way * pace);
		return false;
	}

	// A new way at most each HELD_STEPS, and none for a small difference while walking at full speed.
	void hold(double p_x, double p_z) {
		if (held_steps == 0) {
			bool same = std::hypot(p_x, p_z) > 0.99 && std::hypot(p_x - held_way[0], p_z - held_way[1]) < SAME_WAY;
			if (!same) {
				held_way[0] = p_x;
				held_way[1] = p_z;
			}
			held_steps = HELD_STEPS;
		}
		held_steps--;
		direction[0] = held_way[0];
		direction[1] = held_way[1];
	}

	void say_move() {
		int16_t x = (int16_t)std::llround(std::clamp(direction[0], -1.0, 1.0) * 32767);
		int16_t z = (int16_t)std::llround(std::clamp(direction[1], -1.0, 1.0) * 32767);
		uint8_t packet[netphys::ENTITY_PACKET_BYTES];
		encode_move(Move{ zone, player, ++move_tick, x, z, parts }, packet);
		session->send(packet, sizeof packet);
		if (!session->own.has_value()) {
			return; // commands.md: parts only after the authority has sent the own avatar
		}
		for (uint32_t part = PART_FIRST; part <= PART_LAST; part++) {
			if ((parts & (1u << part)) != 0) {
				// The judge knows these offsets: part * 100 mm to the side, part * 400 mm up.
				Place offset = { (int64_t)part * 100000, (int64_t)part * 400000, 0 };
				TrackedPart sent{ zone, player, part, offset, {}, {}, 0, move_tick };
				if (turning) {
					uint64_t quarter = move_tick / 16;
					sent.rotation = { (int16_t)(quarter % 4 * 2000),
						              (int16_t)(part * 1000),
						              (int16_t)(uint16_t)((quarter + part) % 8 * 8192) };
				}
				std::array<int16_t, 3>& said = said_pose[part];
				if (sent.rotation != said) { // the judge asks for what was sent
					said = sent.rotation;
					write_event(session->number,
					            player,
					            "sent_pose " + std::to_string(part) + " " + std::to_string(move_tick) + " " +
					                std::to_string(said[0]) + " " + std::to_string(said[1]) + " " +
					                std::to_string(said[2]));
				}
				encode_tracked_part(sent, packet);
				session->send(packet, sizeof packet);
			}
		}
		if (held.has_value()) {
			netphys::EntityPacket push;
			push.gid = *held;
			for (int axis = 0; axis < 3; axis++) {
				push.posUm[axis] = session->own->root[(size_t)axis] + (int64_t)std::llround(hand[axis] * 1e6);
				push.vel[axis] = session->own->velocity[(size_t)axis];
			}
			write_event(session->number,
			            player,
			            "hand_at " + std::to_string(push.posUm[0]) + " " + std::to_string(push.posUm[1]) + " " +
			                std::to_string(push.posUm[2]));
			push.hlc = move_tick;
			push.classOwner = CLASS_PROP_BITS | player;
			push.subIndex = zone;
			netphys::encodeEntityPacket(push, packet);
			session->send(packet, sizeof packet);
		}
	}
};

struct World {
	netphys::LeafSet leaves;
	uint16_t port = 7443;
	uint32_t zone = 7777;
	std::map<uint32_t, Walker> walkers;
	std::map<std::string, std::set<uint32_t>> meetings;
	uint32_t sessions_made = 0;
	bool failed = false;

	bool open_session(Walker& r_walker) {
		r_walker.session = std::make_unique<Session>();
		r_walker.session->number = ++sessions_made;
		r_walker.session->player = r_walker.player;
		r_walker.session->server_port = port;
		write_event(r_walker.session->number, r_walker.player, "connect");
		return r_walker.session->open(leaves);
	}

	// One 1/32 s of the walker's line. True when the line is done.
	bool act(Walker& r_walker, Command const& p_command, uint64_t p_now) {
		bool begins = r_walker.line_began_us == 0;
		if (begins) {
			r_walker.line_began_us = p_now;
			r_walker.held_steps = 0;
			r_walker.held_way[0] = r_walker.held_way[1] = 0;
		}
		double seconds = (double)(p_now - r_walker.line_began_us) / 1e6;
		Session* session = r_walker.session.get();
		r_walker.direction[0] = r_walker.direction[1] = 0;
		if (p_command.name == "enter") {
			r_walker.in_world = true;
			return true;
		} else if (p_command.name == "wait") {
			return seconds >= p_command.number(0);
		} else if (p_command.name == "mute") {
			if (begins) {
				r_walker.mute_until_us = p_now + (uint64_t)(p_command.number(0) * 1e6);
			}
			return p_now >= r_walker.mute_until_us;
		} else if (p_command.name == "meet") {
			std::set<uint32_t>& there = meetings[p_command.arguments.at(0)];
			there.insert(r_walker.player);
			return there.size() >= (size_t)p_command.number(1);
		} else if (p_command.name == "pass") {
			return r_walker.walk_to(p_command.number(0), p_command.number(1), PASSED_WITHIN_METRES, false);
		} else if (p_command.name == "go") {
			return r_walker.walk_to(p_command.number(0), p_command.number(1), STOPPED_WITHIN_METRES, true);
		} else if (p_command.name == "arc") {
			if (session->own.has_value()) {
				double out_x = (double)session->own->root[0] / 1e6 - p_command.number(0);
				double out_z = (double)session->own->root[2] / 1e6 - p_command.number(1);
				double radius = std::max(std::hypot(out_x, out_z), 0.001);
				double back = std::clamp(2 * (p_command.number(2) - radius), -0.7, 0.7);
				double along = std::sqrt(1 - back * back);
				r_walker.hold((out_x * back - out_z * along) / radius, (out_z * back + out_x * along) / radius);
			}
			return seconds >= p_command.number(3);
		} else if (p_command.name == "parts") {
			r_walker.parts = (uint16_t)p_command.number(0);
			return true;
		} else if (p_command.name == "turn") {
			r_walker.turning = true;
			return true;
		} else if (p_command.name == "pauses") {
			r_walker.pause_every_us = (uint64_t)(p_command.number(0) * 1e6);
			r_walker.pause_us = (uint64_t)(p_command.number(1) * 1e3);
			r_walker.next_pause_us = p_now + r_walker.pause_every_us;
			return true;
		} else if (p_command.name == "zone") {
			r_walker.zone = (uint32_t)p_command.number(0);
			return true;
		} else if (p_command.name == "hand") {
			for (size_t axis = 0; axis < 3; axis++) {
				r_walker.hand[axis] = p_command.number(axis);
			}
			return true;
		} else if (p_command.name == "grab") {
			if (!begins && session->outcome.has_value()) {
				write_event(session->number, r_walker.player, "grab_answer " + std::to_string(*session->outcome));
				if (*session->outcome == 0) {
					r_walker.held = (uint32_t)p_command.number(0);
				} else {
					failed = true;
				}
				return true;
			}
			if (begins || p_now - r_walker.requested_us > REQUEST_AGAIN_US) {
				r_walker.request(GRAB, (uint32_t)p_command.number(0));
			}
			return false;
		} else if (p_command.name == "release") {
			if (r_walker.held.has_value()) {
				r_walker.request(RELEASE, *r_walker.held);
				r_walker.held.reset();
			}
			return true;
		} else if (p_command.name == "vanish") {
			r_walker.session.reset();
			r_walker.in_world = false;
			return true;
		} else if (p_command.name == "connect") {
			r_walker.move_tick = 0;
			return open_session(r_walker);
		}
		std::fprintf(stderr, "people_recorder: no such command: %s\n", p_command.name.c_str());
		failed = true;
		return true;
	}

	void step(Walker& r_walker, uint64_t p_now) {
		if (r_walker.session != nullptr && !r_walker.session->up) {
			if (p_now - r_walker.session->connecting_since > CONNECT_AGAIN_US) {
				open_session(r_walker);
			}
			return;
		}
		while (!r_walker.done()) {
			Command const& command = r_walker.script[r_walker.line];
			if (r_walker.session == nullptr && command.name != "connect" && command.name != "wait") {
				std::fprintf(
				    stderr, "people_recorder: %u has no session for %s\n", r_walker.player, command.name.c_str());
				failed = true;
			}
			if (failed) {
				return;
			}
			if (r_walker.line_began_us == 0) {
				std::string text = "line " + command.name;
				for (std::string const& argument : command.arguments) {
					text += " " + argument;
				}
				write_event(r_walker.session == nullptr ? 0 : r_walker.session->number, r_walker.player, text);
			}
			if (!act(r_walker, command, p_now)) {
				break;
			}
			r_walker.line++;
			r_walker.line_began_us = 0;
			if (r_walker.session != nullptr && !r_walker.session->up) {
				return;
			}
		}
		if (r_walker.done()) {
			r_walker.direction[0] = r_walker.direction[1] = 0;
		}
		if (r_walker.session != nullptr && r_walker.in_world && p_now >= r_walker.mute_until_us) {
			r_walker.say_move();
		}
	}

	bool run() {
		uint64_t began = now_us();
		size_t place = 0;
		for (std::pair<const uint32_t, Walker>& entry : walkers) {
			// Not all at one moment, as people are not.
			entry.second.next_step_us = began + STEP_US * place++ / walkers.size();
			entry.second.zone = zone;
			if (!open_session(entry.second)) {
				return false;
			}
		}
		uint64_t last_us = began;
		std::vector<struct pollfd> polls;
		bool going = true;
		while (going && !failed) {
			polls.clear();
			going = false;
			for (std::pair<const uint32_t, Walker>& entry : walkers) {
				Walker& walker = entry.second;
				if (walker.in_pause(now_us())) {
					going = going || !walker.done();
					continue;
				}
				if (walker.session != nullptr) {
					walker.session->pump();
					polls.push_back({ walker.session->socket, POLLIN, 0 });
				}
				uint64_t now = now_us();
				if (now >= walker.next_step_us) {
					step(walker, now);
					// One that is late by more than a step is late, and sends no two at once.
					walker.next_step_us = std::max(walker.next_step_us + STEP_US, now_us() - STEP_US);
				}
				going = going || !walker.done();
			}
			uint64_t now = now_us();
			if (now - last_us > STEP_US) {
				write_event(0, 0, "stall " + std::to_string(now - last_us));
			}
			last_us = now;
			poll(polls.data(), polls.size(), 1);
		}
		return !failed;
	}
};

bool read_script(std::string const& p_path, World& r_world) {
	std::ifstream file(p_path);
	std::string line;
	while (std::getline(file, line)) {
		std::istringstream words(line);
		uint32_t player = 0;
		Command command;
		std::string argument;
		if (line.empty() || line[0] == '#') {
			continue;
		}
		if (!(words >> player >> command.name) || player == 0) {
			std::fprintf(stderr, "people_recorder: bad line: %s\n", line.c_str());
			return false;
		}
		while (words >> argument) {
			command.arguments.push_back(argument);
		}
		r_world.walkers[player].player = player;
		r_world.walkers[player].script.push_back(command);
	}
	return !r_world.walkers.empty();
}

} // namespace

int main(int p_count, char** p_arguments) {
	World world;
	std::map<std::string, std::string> options;
	for (int index = 1; index + 1 < p_count; index += 2) {
		options[p_arguments[index]] = p_arguments[index + 1];
	}
	if (options.contains("--port")) {
		world.port = (uint16_t)std::atoi(options["--port"].c_str());
	}
	if (options.contains("--zone")) {
		world.zone = (uint32_t)std::atoi(options["--zone"].c_str());
	}
	fz_set_fixed_time((int64_t)time(nullptr));
	fz_entropy_force_host(0);
	packets_file = std::fopen((options["--out"] + ".packets").c_str(), "wb");
	events_file = std::fopen((options["--out"] + ".events").c_str(), "w");
	if (packets_file == nullptr || events_file == nullptr || fz_crypto_init() != 0 ||
	    !netphys::readClientLeaves(options["--cert-dir"], world.leaves) || !read_script(options["--script"], world)) {
		std::fprintf(stderr,
		             "usage: people_recorder --cert-dir DIR --script FILE --out PREFIX [--port N] [--zone N]\n");
		return 2;
	}
	bool finished = world.run();
	// Nanoseconds on a processor, nanoseconds waiting for one: whether this program could keep up.
	std::string schedule;
	std::getline(std::ifstream("/proc/self/schedstat"), schedule);
	write_event(0, 0, "schedule " + schedule);
	write_event(0, 0, finished ? "finished" : "failed");
	std::fclose(packets_file);
	std::fclose(events_file);
	return finished ? 0 : 1;
}

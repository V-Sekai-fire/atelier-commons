/*
 * people_delivery_proof.cpp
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

// Whether two dozen people who stand together are all sent to one another by a host that is busy most of the time. Real
// fz engines, SpaceFeed and SessionPeople, with a virtual clock, a socket buffer as Linux counts one, and a host that
// steps a guest and waits for commits as netphysd does. No socket and no FDB, so the machine's own load says nothing.
//
// Each part of the delivery is a switch: the buffer's size, how many packets are read at once, how many datagrams a
// packet carries, and whether sessions are served while a commit is on its way. With all of them everybody must be
// there. A flush that ends at 64 packets of one datagram loses whoever comes last, and one datagram a packet is more
// than a slow machine can send: both must be caught.
//
// There everybody is sent in every step, which is the most that there can be. Then the mailboxes run over links that
// lose packets, told by the connection what arrived: everybody is known soon after a change, and when all stand still
// and know it, nothing is sent. And a stream brings all its bytes in order over such a link, and a client that is gone
// ends its connection within the idle time, though the host goes on sending.
#include "fdbserver/netphys/NetphysFeed.h"
#include "fdbserver/netphys/NetphysInterest.h"
#include "fdbserver/netphys/people_viewers.h"

#include "fz_ca.h"
#include "fz_quic.h"

#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <deque>
#include <functional>
#include <map>
#include <memory>
#include <optional>
#include <string>
#include <set>
#include <vector>

#include <arpa/inet.h>
#include <chrono>
#include <sys/socket.h>
#include <unistd.h>

extern "C" void fz_set_fixed_time(int64_t p_when);

namespace {

using netphys::people::PersonSeen;
using netphys::people::SessionPeople;
using netphys::player::Avatar;
using netphys::player::Move;
using netphys::player::TrackedPart;

constexpr int64_t WALL_SECONDS = 1700000000;
constexpr uint32_t ZONE = 7777;
constexpr uint32_t FIRST_PLAYER = 301;
constexpr uint32_t HOST_IP = 0x7f000001;
constexpr uint16_t HOST_PORT = 7443;
constexpr uint32_t CLIENT_IP = 0x7f000002;
constexpr uint64_t PEOPLE_STEP_US = 31250;
constexpr uint64_t ISLAND_TICK_US = 15625;
constexpr uint64_t SETTLED_US = 3000000; // everybody is up, and the windows have opened
constexpr uint64_t END_US = 8000000;
constexpr uint64_t SLICE_US = 250;

uint64_t g_entropy = 0x5eedf00dULL;
uint64_t entropy_word() {
	g_entropy += 0x9e3779b97f4a7c15ULL;
	uint64_t mixed = g_entropy;
	mixed = (mixed ^ (mixed >> 30)) * 0xbf58476d1ce4e5b9ULL;
	mixed = (mixed ^ (mixed >> 27)) * 0x94d049bb133111ebULL;
	return mixed ^ (mixed >> 31);
}
void feed_entropy() {
	while (fz_entropy_pool_left() < 4096) {
		uint64_t word = entropy_word();
		if (fz_entropy_feed(reinterpret_cast<const unsigned char*>(&word), sizeof word) != 0) {
			break;
		}
	}
}

struct Host {
	const char* name;
	bool must_pass; // or it is a control
	size_t buffer_bytes;
	int packets_a_turn;
	bool bundling;
	bool served_in_commits;
	int packets_a_flush = 1024;
	uint32_t people = 24;
	uint64_t guest_us = 6000;
	uint64_t commit_us = 13000;
	uint64_t packet_us = 6; // to read or to send one
	bool timed = false; // the packets also go to a real socket, and the real clock says what a step costs
	uint32_t cubes = 0; // that all move, about the first people
	uint32_t crowd = 0; // people without a viewer, ten metres about the first
	int loses = 0; // of a hundred packets, each way
	uint64_t pause_us = 0; // a client stands still for so long, on average once a second
	bool mailboxes = false; // people are told of when they depart, and not in every step
	bool deaf = false; // a planted defect: the host does not listen to what became of its packets
};

struct Packet {
	uint32_t ip = 0;
	uint16_t port = 0;
	std::vector<uint8_t> bytes;
};

// A socket's receive buffer. The kernel counts a packet as its page and its bookkeeping, not as its bytes.
struct SocketBuffer {
	size_t most = 0;
	size_t held = 0;
	uint64_t drops = 0;
	std::deque<Packet> packets;

	static size_t counted(size_t p_count) {
		size_t bytes = 512;
		while (bytes < p_count + 384) {
			bytes *= 2;
		}
		return bytes + 256;
	}
	void put(Packet p_packet) {
		size_t size = counted(p_packet.bytes.size());
		if (held + size > most) {
			drops++;
			return;
		}
		held += size;
		packets.push_back(std::move(p_packet));
	}
	std::optional<Packet> take() {
		if (packets.empty()) {
			return std::nullopt;
		}
		Packet packet = std::move(packets.front());
		packets.pop_front();
		held -= counted(packet.bytes.size());
		return packet;
	}
};

struct Client {
	uint32_t player = 0;
	uint16_t port = 0;
	fz_quic* quic = nullptr;
	SocketBuffer socket;
	std::deque<std::vector<uint8_t>> leaving;
	uint64_t next_move_us = 0;
	uint64_t asleep_until_us = 0;
	uint64_t move_tick = 0;
	uint64_t newest = 0;
	std::map<uint32_t, uint64_t> came; // avatars since SETTLED_US, by player
	std::map<uint32_t, uint64_t> last_tick; // by player
	std::map<uint32_t, uint64_t> longest_gap; // in ticks, by player
	std::map<uint32_t, netphys::mailbox::Motion> believes; // by player
	std::map<uint32_t, uint64_t> unknown_since; // in steps
	uint64_t checks = 0;
	uint64_t unknown = 0; // of the checks: for more than 8 steps, which is what an answer and a repair take
	uint64_t longest_unknown = 0;
	uint64_t of_others = 0; // avatars and parts, since everybody has stood still for a second
	uint64_t parts = 0;

	static size_t give(void* p_self, uint64_t, uint8_t* r_out, size_t p_room, int* r_more) {
		Client* self = static_cast<Client*>(p_self);
		if (self->leaving.empty() || self->leaving.front().size() > p_room) {
			*r_more = self->leaving.empty() ? 0 : 1;
			return 0;
		}
		std::vector<uint8_t> next = std::move(self->leaving.front());
		self->leaving.pop_front();
		std::copy(next.begin(), next.end(), r_out);
		*r_more = self->leaving.empty() ? 0 : 1;
		return next.size();
	}
};

struct Outcome {
	double average = 0;
	double least_viewer = 1; // the share of what was due that came to the viewer who got least
	double least_person = 1; // and of one person to one viewer
	double first_person = 0; // the share of the lowest player number that came, over all viewers, and of the highest
	double last_person = 0;
	uint64_t longest_gap = 0; // in people's ticks
	uint64_t drops_in = 0;
	uint64_t drops_out = 0;
	uint64_t lost = 0;
	uint64_t wrongly_lost = 0;
	uint64_t timers = 0;
	uint64_t sent = 0;
	uint64_t replaced = 0;
	uint64_t least_window = 0;
	double packets_a_second = 0;
	size_t up = 0;
	uint64_t steps_lost = 0;
	uint64_t due = 0; // ticks shown in the time that counts
};

struct World {
	Host const& host;
	netphys::SessionLeaves const& leaves;
	netphys::SessionCredentials const& credentials;
	uint64_t now_us = 1000000;
	uint64_t const start_us = now_us;
	SocketBuffer socket;
	std::vector<Client> clients;
	SessionPeople people;
	netphys::SpaceFeed feed;
	uint64_t packets_sent = 0;
	uint64_t shown = 0;

	World(Host const& p_host, netphys::SessionLeaves const& p_leaves, netphys::SessionCredentials const& p_credentials)
	  : host(p_host), leaves(p_leaves), credentials(p_credentials),
	    feed(HOST_IP, HOST_PORT, [this](uint32_t, uint16_t p_port, const uint8_t* p_bytes, size_t p_count) {
		    packets_sent++;
		    if (host.timed) {
			    bytes_sent += p_count;
			    std::chrono::steady_clock::time_point from = std::chrono::steady_clock::now();
			    ::sendto(real_socket, p_bytes, p_count, 0, reinterpret_cast<sockaddr*>(&nobody), sizeof nobody);
			    kernel_seconds += since(from);
		    }
		    owed_us += host.packet_us;
		    if (entropy_word() % 100 < (uint64_t)host.loses) {
			    return;
		    }
		    clients[p_port - 10000].socket.put(
		        Packet{ HOST_IP, HOST_PORT, std::vector<uint8_t>(p_bytes, p_bytes + p_count) });
	    }) {
		socket.most = p_host.buffer_bytes;
		feed.bundling = p_host.bundling;
		feed.packetsAFlush = p_host.packets_a_flush;
		people.defects.everything = !p_host.timed && !p_host.mailboxes; // the most there can be
		feed.fate = [this](uint64_t p_session, const uint8_t* p_bytes, size_t p_count, bool p_arrived) {
			if (!host.deaf) {
				people.fate(p_session, p_bytes, p_count, p_arrived);
			}
		};
		people.start_points = { { 0, 0, 0 }, { 1200000, 0, 0 }, { 2400000, 0, 0 }, { 3600000, 0, 0 } };
		clients.resize(host.people);
		if (host.timed) {
			real_socket = ::socket(AF_INET, SOCK_DGRAM, 0);
			nobody.sin_family = AF_INET;
			nobody.sin_port = htons(9); // the discard port
			nobody.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
		}
		for (uint32_t index = 0; index < host.people; index++) {
			Client& client = clients[index];
			client.player = FIRST_PLAYER + index;
			client.port = (uint16_t)(10000 + index);
			client.socket.most = 212992;
			client.next_move_us = now_us + index * PEOPLE_STEP_US / host.people;
			client.quic = fz_quic_new(0, leaves.clientCertificate, leaves.clientKey, leaves.root, now_us);
			fz_quic_set_datagram_receiver(client.quic, &World::took, &client);
			fz_quic_set_datagram_source(client.quic, &Client::give, &client);
			fz_quic_connect(client.quic, HOST_IP, HOST_PORT, netphys::SESSION_SERVER_NAME, now_us);
		}
	}
	// Those of the crowd say where they go once a second, and have their head and hands.
	void crowd_moves() {
		uint64_t steps = (now_us - start_us) / PEOPLE_STEP_US;
		if (host.crowd == 0 || steps < crowd_moved_at + 32) {
			return;
		}
		crowd_moved_at = steps;
		std::function<bool(uint32_t)> hosted = [](uint32_t) { return true; };
		uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
		for (uint32_t index = 0; index < host.crowd; index++) {
			uint32_t player = 100000 + index;
			netphys::player::encode_move(Move{ ZONE, player, steps, 0, 0, 0b1110 }, bytes);
			people.take(1ull << 60 | index, bytes, sizeof bytes, hosted);
			for (uint32_t part = 1; part <= 3; part++) {
				netphys::player::encode_client_part({ ZONE, player, part, { 0, 1000000, 0 }, {}, {}, {}, steps },
				                                    bytes);
				people.take(1ull << 60 | index, bytes, sizeof bytes, hosted);
			}
		}
	}
	uint64_t crowd_moved_at = 0;

	~World() {
		if (real_socket >= 0) {
			::close(real_socket);
		}
		for (Client& client : clients) {
			fz_quic_free(client.quic);
		}
	}

	static double since(std::chrono::steady_clock::time_point p_from) {
		return std::chrono::duration<double>(std::chrono::steady_clock::now() - p_from).count();
	}
	int real_socket = -1;
	sockaddr_in nobody = {};
	uint64_t bytes_sent = 0;
	double hand_seconds = 0;
	double send_seconds = 0;
	double kernel_seconds = 0;
	double cube_seconds = 0; // to write and to send them
	uint64_t cube_ticks = 0;
	netphys::InterestTable interest = netphys::InterestTable(true);
	uint64_t owed_us = 0; // what sending has cost and the clock has not had

	static void took(void* p_client, const uint8_t* p_bytes, size_t p_count) {
		Client& client = *static_cast<Client*>(p_client);
		Avatar avatar;
		TrackedPart part;
		bool is_avatar = netphys::player::decode_avatar(p_bytes, p_count, avatar);
		bool is_part = !is_avatar && netphys::player::decode_tracked_part(p_bytes, p_count, part);
		client.of_others += rested && (is_part || (is_avatar && avatar.player != client.player)) ? 1 : 0;
		if (is_avatar) {
			netphys::mailbox::Motion& belief = client.believes[avatar.player];
			if (avatar.tick > belief.tick) {
				belief = netphys::mailbox::Motion{ avatar.tick, avatar.root, avatar.velocity, {}, {}, 0 };
			}
			std::map<uint32_t, uint64_t>::iterator last = client.last_tick.find(avatar.player);
			if (last != client.last_tick.end() && avatar.tick <= last->second) {
				return;
			}
			if (settled) {
				client.came[avatar.player]++;
				if (last != client.last_tick.end()) {
					client.longest_gap[avatar.player] =
					    std::max(client.longest_gap[avatar.player], avatar.tick - last->second);
				}
			}
			client.last_tick[avatar.player] = avatar.tick;
		} else if (is_part && settled) {
			client.parts++;
		}
	}
	static inline bool settled = false;
	static inline bool rested = false; // the last second, two seconds after everybody has stopped

	void judge_known(std::vector<PersonSeen> const& p_shown) {
		for (Client& client : clients) {
			for (PersonSeen const& person : p_shown) {
				Avatar const& avatar = person.avatar;
				netphys::mailbox::Motion truth{ avatar.tick, avatar.root, avatar.velocity, {}, {}, 0 };
				std::map<uint32_t, netphys::mailbox::Motion>::iterator belief = client.believes.find(avatar.player);
				client.checks++;
				if (belief != client.believes.end() &&
				    !netphys::mailbox::departs(belief->second.at(avatar.tick), truth, netphys::mailbox::Limits{})) {
					client.unknown_since.erase(avatar.player);
					continue;
				}
				uint64_t since = client.unknown_since.try_emplace(avatar.player, avatar.tick).first->second;
				client.unknown += avatar.tick - since > 8 ? 1 : 0;
				client.longest_unknown = std::max(client.longest_unknown, avatar.tick - since);
			}
		}
	}

	void client_turn(Client& p_client) {
		if (now_us < p_client.asleep_until_us) {
			return;
		}
		if (host.pause_us != 0 && entropy_word() % 500 == 0) { // it has five hundred turns a second
			p_client.asleep_until_us = now_us + host.pause_us;
			return;
		}
		while (std::optional<Packet> packet = p_client.socket.take()) {
			fz_quic_incoming(p_client.quic,
			                 packet->bytes.data(),
			                 packet->bytes.size(),
			                 HOST_IP,
			                 HOST_PORT,
			                 CLIENT_IP,
			                 p_client.port,
			                 now_us);
		}
		if (fz_quic_session(p_client.quic) == FZ_WT_UP && now_us >= p_client.next_move_us) {
			p_client.next_move_us += PEOPLE_STEP_US;
			p_client.leaving.clear();
			Move move{ ZONE, p_client.player, ++p_client.move_tick, 0, 0, 0b1110 };
			// They turn at different times; with mailboxes they stand still from three seconds before the end.
			uint64_t turns = p_client.move_tick + (host.mailboxes ? p_client.player % 32 : 0);
			bool stands = host.mailboxes && now_us >= start_us + END_US - 3000000;
			move.direction_x = stands ? 0 : (turns / 32) % 2 == 0 ? 8000 : -8000;
			std::vector<uint8_t> bytes(netphys::ENTITY_PACKET_BYTES);
			netphys::player::encode_move(move, bytes.data());
			p_client.leaving.push_back(bytes);
			for (uint32_t part = 1; part <= 3; part++) {
				netphys::player::encode_client_part({ ZONE,
				                                      p_client.player,
				                                      part,
				                                      { 0, 1000000, 0 },
				                                      netphys::player::velocity_of(move.direction_x, move.direction_z),
				                                      {},
				                                      {},
				                                      p_client.move_tick },
				                                    bytes.data());
				p_client.leaving.push_back(bytes);
			}
			fz_quic_datagram_ready(p_client.quic);
		}
		uint8_t buffer[2048];
		for (int round = 0; round < 64; round++) {
			size_t count = 0;
			uint32_t to_ip = 0;
			uint16_t to_port = 0;
			fz_quic_prepare(p_client.quic, now_us, buffer, sizeof buffer, &count, &to_ip, &to_port);
			if (count == 0) {
				break;
			}
			if (entropy_word() % 100 < (uint64_t)host.loses) {
				continue;
			}
			socket.put(Packet{ CLIENT_IP, p_client.port, std::vector<uint8_t>(buffer, buffer + count) });
		}
	}

	// The clients go on while the host does something else. Each looks at its socket every two milliseconds.
	void pass(uint64_t p_us) {
		uint64_t until = now_us + p_us + owed_us;
		owed_us = 0;
		while (now_us < until) {
			now_us += std::min(SLICE_US, until - now_us);
			uint64_t slice = now_us / SLICE_US;
			for (size_t index = slice % 8; index < clients.size(); index += 8) {
				client_turn(clients[index]);
			}
		}
	}

	void receive() {
		for (int round = 0; round < host.packets_a_turn; round++) {
			std::optional<Packet> packet = socket.take();
			if (!packet.has_value()) {
				return;
			}
			feed.receive(packet->bytes.data(), packet->bytes.size(), packet->ip, packet->port, credentials, now_us);
			owed_us += host.packet_us;
		}
	}

	void serve_people() {
		receive();
		feed.serveDatagrams([this](uint64_t p_session, const uint8_t* p_bytes, size_t p_count) {
			return people.take(p_session, p_bytes, p_count, [](uint32_t p_zone) { return p_zone == ZONE; });
		});
		crowd_moves();
		std::chrono::steady_clock::time_point from = std::chrono::steady_clock::now();
		std::optional<std::vector<PersonSeen>> now_shown =
		    people.step_due(now_us, [](uint32_t p_zone) { return p_zone == ZONE; });
		if (now_shown.has_value()) {
			shown += settled ? 1 : 0;
			std::map<uint32_t, netphys::vischeck::Point> stand = people.stand();
			if (settled && host.mailboxes) {
				judge_known(*now_shown);
			}
			for (std::pair<const uint64_t, netphys::SpaceSession>& session : feed) {
				uint32_t player = people.player_of_session(session.first).value_or(0);
				if (fz_quic_session(session.second.quic) != FZ_WT_UP || !stand.contains(player)) {
					continue;
				}
				people.hand(session.first, player, { stand[player] }, now_us, session.second.outbox);
				fz_quic_datagram_ready(session.second.quic);
			}
			hand_seconds += since(from);
			from = std::chrono::steady_clock::now();
		}
		feed.flush(now_us);
		send_seconds += now_shown.has_value() ? since(from) : 0;
	}

	// As netphysd does after each tick of the island.
	void serve_cubes() {
		std::chrono::steady_clock::time_point from = std::chrono::steady_clock::now();
		std::map<uint32_t, netphys::vischeck::Point> stand = people.stand();
		netphys::PlayerPlaces places;
		for (std::pair<const uint32_t, netphys::vischeck::Point> const& person : stand) {
			places[person.first] = { person.second };
		}
		for (std::pair<const uint64_t, netphys::SpaceSession>& session : feed) {
			interest.setPlayer(session.first, people.player_of_session(session.first).value_or(0));
		}
		for (uint32_t gid = 1; gid <= host.cubes; gid++) {
			netphys::EntityPacket frame;
			frame.gid = gid;
			frame.classOwner = netphys::CLASS_PROP << 24;
			frame.subIndex = ZONE;
			frame.posUm[0] = (int64_t)(gid % 8) * 500000 + (int64_t)(cube_ticks % 64) * 10000;
			frame.posUm[2] = (int64_t)(gid / 8) * 500000;
			uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
			netphys::encodeEntityPacket(frame, bytes);
			netphys::InterestTable::State state;
			std::copy(bytes, bytes + sizeof bytes, state.begin());
			netphys::vischeck::Point point{ frame.posUm[0], frame.posUm[1], frame.posUm[2] };
			for (std::pair<const uint64_t, netphys::SpaceSession>& session : feed) {
				if (fz_quic_session(session.second.quic) == FZ_WT_UP &&
				    interest.sends(session.first, { ZONE, gid }, point, true, places, state, now_us / PEOPLE_STEP_US)) {
					session.second.outbox.putState(
					    { netphys::CLASS_PROP, ZONE, gid }, bytes, sizeof bytes, netphys::SendRank::cube_near, now_us);
					fz_quic_datagram_ready(session.second.quic);
				}
			}
		}
		feed.flush(now_us);
		cube_seconds += since(from);
		cube_ticks++;
	}

	void run() {
		settled = rested = false;
		uint64_t next_tick_us = now_us;
		while (now_us < start_us + END_US) {
			if (!settled && now_us >= start_us + SETTLED_US) {
				settled = true;
				people.steps_lost = 0;
				socket.drops = 0;
				packets_sent = bytes_sent = 0;
				hand_seconds = send_seconds = kernel_seconds = cube_seconds = 0;
				cube_ticks = 0;
				for (Client& client : clients) {
					client.socket.drops = 0;
				}
				for (std::pair<const uint64_t, netphys::SpaceSession>& session : feed) {
					session.second.outbox.avatars = {};
				}
			}
			rested = now_us >= start_us + END_US - 1000000;
			serve_people();
			feed.reapClosed();
			pass(0);
			if (now_us >= next_tick_us) {
				next_tick_us = std::max(next_tick_us + ISLAND_TICK_US, now_us);
				pass(host.guest_us);
				if (host.cubes != 0) {
					serve_cubes();
				}
				uint64_t landed = now_us + host.commit_us;
				while (host.served_in_commits && now_us < landed) {
					serve_people();
					uint64_t wait = feed.untilNextWakeUs(now_us, people.until_due(now_us, 2000));
					pass(std::clamp<uint64_t>(wait, 1000, std::max<uint64_t>(landed - now_us, 1000)));
				}
				if (now_us < landed) {
					pass(landed - now_us);
				}
				continue;
			}
			uint64_t deadline = now_us + feed.untilNextWakeUs(now_us, next_tick_us - now_us);
			while (now_us < deadline && socket.packets.empty()) {
				pass(SLICE_US);
			}
		}
	}

	Outcome judge() {
		Outcome outcome;
		outcome.due = shown;
		outcome.drops_in = socket.drops;
		outcome.steps_lost = people.steps_lost;
		outcome.packets_a_second = packets_sent * 1e6 / (END_US - SETTLED_US);
		for (std::pair<const uint64_t, netphys::SpaceSession>& session : feed) {
			fz_quic_limits limits = fz_quic_read_limits(session.second.quic);
			outcome.least_window =
			    outcome.sent == 0 ? limits.window : std::min<uint64_t>(outcome.least_window, limits.window);
			outcome.sent += limits.sent;
			outcome.lost += limits.lost;
			outcome.wrongly_lost += limits.wrongly_lost;
			outcome.replaced += session.second.outbox.avatars.replaced;
		}
		double due = (double)shown;
		for (Client& client : clients) {
			outcome.drops_out += client.socket.drops;
			outcome.up += client.came.empty() ? 0 : 1;
			double viewer = 0;
			for (uint32_t index = 0; index < host.people; index++) {
				uint32_t player = FIRST_PLAYER + index;
				double share = client.came[player] / due;
				viewer += share / host.people;
				outcome.least_person = std::min(outcome.least_person, share);
				outcome.first_person += index == 0 ? share / host.people : 0;
				outcome.last_person += index == host.people - 1 ? share / host.people : 0;
				uint64_t gap = client.last_tick.contains(player) ? client.longest_gap[player] : 9999;
				outcome.longest_gap = std::max(outcome.longest_gap, gap);
			}
			outcome.least_viewer = std::min(outcome.least_viewer, viewer);
			outcome.average += viewer / host.people;
		}
		return outcome;
	}
};

// The mailboxes, on a real connection that says what arrived.
bool judge_mailboxes(netphys::SessionLeaves const& p_leaves, netphys::SessionCredentials const& p_credentials) {
	bool passed = true;
	struct Case {
		const char* name;
		int loses;
		bool deaf;
	};
	for (Case const& link : { Case{ "nothing lost", 0, false },
	                          Case{ "1 in 100 lost", 1, false },
	                          Case{ "5 in 100 lost", 5, false },
	                          Case{ "a host that is deaf to losses", 5, true } }) {
		Host host{ link.name, !link.deaf, 16 << 20, 1 << 16, true, true };
		host.mailboxes = true;
		host.deaf = link.deaf;
		host.loses = link.loses;
		feed_entropy();
		World world(host, p_leaves, p_credentials);
		world.run();
		uint64_t checks = 0, unknown = 0, longest = 0, of_others = 0, wrong_at_end = 0;
		for (Client& client : world.clients) {
			checks += client.checks;
			unknown += client.unknown;
			longest = std::max(longest, client.longest_unknown);
			of_others += client.of_others;
			wrong_at_end += client.unknown_since.size() + (client.believes.size() == host.people ? 0 : 1);
		}
		double known = 100 - 100.0 * (double)unknown / (double)std::max<uint64_t>(checks, 1);
		bool right = checks > 0 && known >= 99.9 && wrong_at_end == 0 && of_others == 0;
		std::printf("people_delivery_proof: mailboxes, %-30s known within 8 steps %.3f in 100, never longer than %llu "
		            "steps; at the end %llu wrong, and %llu packets about others in the last second; %.0f packets/s\n",
		            link.name,
		            known,
		            (unsigned long long)longest,
		            (unsigned long long)wrong_at_end,
		            (unsigned long long)of_others,
		            world.judge().packets_a_second);
		std::printf("people_delivery_proof: %s  %s\n",
		            link.deaf ? (right ? "NOT CAUGHT" : "caught") : (right ? "PASS" : "FAIL"),
		            link.name);
		passed = passed && right != link.deaf;
		std::fflush(stdout);
	}
	return passed;
}

// One connection with a stream, and then a client that is gone.
bool judge_stream(netphys::SessionLeaves const& p_leaves, netphys::SessionCredentials const& p_credentials) {
	struct End {
		fz_quic* quic = nullptr;
		std::vector<uint8_t> came;
		uint64_t stream = UINT64_MAX;
		bool ended = false;
		static void took(void* p_self, uint64_t p_stream, const uint8_t* p_bytes, size_t p_count, int p_ended) {
			End* self = static_cast<End*>(p_self);
			self->stream = p_stream;
			self->came.insert(self->came.end(), p_bytes, p_bytes + p_count);
			self->ended = self->ended || p_ended != 0;
		}
	};
	constexpr uint64_t IDLE_MS = 10000;
	feed_entropy();
	uint64_t now_us = 1000000;
	End client;
	End host;
	client.quic = fz_quic_new(0, p_leaves.clientCertificate, p_leaves.clientKey, p_leaves.root, now_us);
	host.quic = fz_quic_new(1, p_credentials.certificatePem, p_credentials.keyPem, p_credentials.rootPem, now_us);
	fz_quic_set_idle_time(client.quic, IDLE_MS);
	fz_quic_set_idle_time(host.quic, IDLE_MS);
	fz_quic_set_stream_receiver(client.quic, &End::took, &client);
	fz_quic_set_stream_receiver(host.quic, &End::took, &host);
	fz_quic_connect(client.quic, HOST_IP, HOST_PORT, netphys::SESSION_SERVER_NAME, now_us);
	struct OnTheWay {
		uint64_t comes_us = 0;
		bool to_host = false;
		std::vector<uint8_t> bytes;
	};
	std::deque<OnTheWay> way;
	bool client_there = true;
	std::function<void(uint64_t)> pass = [&](uint64_t p_us) {
		for (uint64_t until = now_us + p_us; now_us < until; now_us += 1000) {
			while (!way.empty() && way.front().comes_us <= now_us) {
				OnTheWay packet = std::move(way.front());
				way.pop_front();
				if (packet.to_host || client_there) {
					fz_quic_incoming(packet.to_host ? host.quic : client.quic,
					                 packet.bytes.data(),
					                 packet.bytes.size(),
					                 packet.to_host ? CLIENT_IP : HOST_IP,
					                 packet.to_host ? 10000 : HOST_PORT,
					                 packet.to_host ? HOST_IP : CLIENT_IP,
					                 packet.to_host ? HOST_PORT : 10000,
					                 now_us);
				}
			}
			for (End* end : { &client, &host }) {
				for (int round = 0; round < 32 && (end == &host || client_there); round++) {
					uint8_t buffer[2048];
					size_t count = 0;
					uint32_t to_ip = 0;
					uint16_t to_port = 0;
					fz_quic_prepare(end->quic, now_us, buffer, sizeof buffer, &count, &to_ip, &to_port);
					if (count == 0) {
						break;
					}
					if (entropy_word() % 100 >= 10) { // one in ten is lost
						way.push_back({ now_us + 20000, end == &client, { buffer, buffer + count } });
					}
				}
			}
		}
	};
	pass(3000000);
	uint64_t stream = fz_quic_open_stream(client.quic);
	std::vector<uint8_t> asked;
	std::vector<uint8_t> answered;
	for (int message = 0; message < 200 && stream != UINT64_MAX; message++) {
		std::vector<uint8_t> bytes(19);
		for (uint8_t& byte : bytes) {
			byte = (uint8_t)entropy_word();
		}
		fz_quic_send_on_stream(client.quic, stream, bytes.data(), bytes.size());
		asked.insert(asked.end(), bytes.begin(), bytes.end());
		pass(10000);
		if (host.stream != UINT64_MAX) {
			fz_quic_send_on_stream(host.quic, host.stream, bytes.data(), bytes.size());
			answered.insert(answered.end(), bytes.begin(), bytes.end());
		}
	}
	pass(4000000);
	bool all = asked.size() == 3800 && host.came == asked && !answered.empty() && client.came == answered;
	std::printf(
	    "people_delivery_proof: %s  a stream over a link that loses one in ten: %zu of %zu bytes came and %zu of "
	    "%zu back\n",
	    all ? "PASS" : "FAIL",
	    host.came.size(),
	    asked.size(),
	    client.came.size(),
	    answered.size());
	bool up_before = fz_quic_session(host.quic) == FZ_WT_UP;
	client_there = false;
	uint64_t gone_us = now_us;
	uint8_t heartbeat[netphys::ENTITY_PACKET_BYTES] = {};
	while (fz_quic_session(host.quic) == FZ_WT_UP && now_us < gone_us + 40000000) {
		fz_quic_send_datagram(host.quic, heartbeat, sizeof heartbeat);
		pass(31000);
	}
	double seconds = (double)(now_us - gone_us) / 1e6;
	// The idle time is the most. With a host that goes on sending, picoquic gives up after ten probes without an
	// answer.
	bool in_time = up_before && seconds > 5 && seconds < 11;
	std::printf(
	    "people_delivery_proof: %s  a client that is gone, to a host that goes on sending: closed after %.1f s\n",
	    in_time ? "PASS" : "FAIL",
	    seconds);
	fz_quic_free(client.quic);
	fz_quic_free(host.quic);
	return all && in_time;
}

} // namespace

int main(int p_count, char** p_arguments) {
	bool survey = p_count > 1 && std::string(p_arguments[1]) == "sizes";
	bool hosts_alone = p_count > 1 && !survey;
	fz_set_fixed_time(WALL_SECONDS);
	fz_entropy_force_host(1);
	feed_entropy();
	if (fz_crypto_init() != 0) {
		std::printf("people_delivery_proof: FAIL  fz_crypto_init\n");
		return 1;
	}
	unsigned char seed[FZ_SEED_BYTES];
	for (unsigned char& byte : seed) {
		byte = (unsigned char)entropy_word();
	}
	fz_ca* authority = fz_ca_new_seeded(seed, sizeof seed, WALL_SECONDS - 3600, 86400);
	std::unique_ptr<netphys::SessionLeaves> leaves = std::make_unique<netphys::SessionLeaves>();
	if (authority == nullptr || !netphys::issueSessionLeaves(authority, WALL_SECONDS, 3600, *leaves)) {
		std::printf("people_delivery_proof: FAIL  could not issue the session leaves\n");
		return 1;
	}
	netphys::SessionCredentials credentials{ leaves->serverCertificate, leaves->serverKey, leaves->root, false };

	constexpr size_t KERNELS_OWN = 212992;
	constexpr size_t WIDE = 16 << 20;
	// The kernel's own buffer isn't a control: in this model no socket is ever full, with it or without.
	Host hosts[] = {
		{ "the host as it is", true, WIDE, 1 << 16, true, true },
		{ "on a slow machine", true, KERNELS_OWN, 1 << 16, true, true, 1024, 24, 20000, 40000, 20 },
		{ "with 64 people", true, WIDE, 1 << 16, true, true, 1024, 64 },
		{ "with clients that pause", true, WIDE, 1 << 16, true, true, 1024, 24, 6000, 13000, 6, false, 0, 0, 0, 60000 },
		{ "with an end to a flush", false, WIDE, 256, false, false, 8 },
		{ "slow, one a packet", false, WIDE, 1 << 16, false, true, 1024, 24, 20000, 40000, 20 },
	};
	bool passed = p_count > 1 || judge_stream(*leaves, credentials);
	passed = hosts_alone || survey || (judge_mailboxes(*leaves, credentials) && passed);
	std::vector<Host> runs(std::begin(hosts), std::end(hosts));
	if (survey) { // judged by the reader
		runs.clear();
		for (uint32_t people : { 24, 64, 200, 500, 2000 }) {
			uint32_t viewers = people == 64 ? 64 : 24;
			runs.push_back(Host{ "size", true, WIDE, 1 << 16, true, true, 1024, viewers, 0, 0, 0 });
			runs.back().crowd = people - viewers;
			runs.back().timed = true;
		}
		for (uint32_t viewers : { 4, 24 }) {
			runs.push_back(Host{ "size", true, WIDE, 1 << 16, true, true, 1024, viewers, 0, 0, 0 });
			runs.back().timed = true;
			runs.push_back(runs.back());
			runs.back().cubes = 64;
		}
	}
	for (Host const& host : runs) {
		feed_entropy();
		World world(host, *leaves, credentials);
		world.run();
		Outcome outcome = world.judge();
		if (survey) {
			std::printf(
			    "size: %4u people, %2zu viewers: %6.2f ms a step to write the packets into the outboxes, %6.2f ms to "
			    "send them (%.2f of it the kernel's), %6.0f kbit/s and %4.0f packets/s a viewer\n",
			    host.people + host.crowd,
			    outcome.up,
			    world.hand_seconds * 1000 / (double)outcome.due,
			    world.send_seconds * 1000 / (double)outcome.due,
			    world.kernel_seconds * 1000 / (double)outcome.due,
			    world.bytes_sent * 8.0 / 1000 / ((END_US - SETTLED_US) / 1e6) / host.people,
			    outcome.packets_a_second / host.people);
			if (host.cubes != 0) {
				std::printf("size:   with %u cubes that all move, %.2f ms for each of %llu ticks of the island\n",
				            host.cubes,
				            world.cube_seconds * 1000 / (double)world.cube_ticks,
				            (unsigned long long)world.cube_ticks);
			}
			std::fflush(stdout);
			continue;
		}
		std::printf(
		    "people_delivery_proof: %-27s up %zu, of the avatars due came %5.1f%% to the worst viewer, %5.1f%% of the "
		    "worst pair, %5.1f%% of the first and %5.1f%% of the last person; longest gap %llu ticks; dropped %llu "
		    "in and %llu out, lost %llu of %llu (%llu of them wrongly), replaced %llu, least window %llu, %.0f "
		    "packets/s out, %llu steps "
		    "lost, %llu shown\n",
		    host.name,
		    outcome.up,
		    outcome.least_viewer * 100,
		    outcome.least_person * 100,
		    outcome.first_person * 100,
		    outcome.last_person * 100,
		    (unsigned long long)outcome.longest_gap,
		    (unsigned long long)outcome.drops_in,
		    (unsigned long long)outcome.drops_out,
		    (unsigned long long)outcome.lost,
		    (unsigned long long)outcome.sent,
		    (unsigned long long)outcome.wrongly_lost,
		    (unsigned long long)outcome.replaced,
		    (unsigned long long)outcome.least_window,
		    outcome.packets_a_second,
		    (unsigned long long)outcome.steps_lost,
		    (unsigned long long)outcome.due);
		// Of the 160 steps that were due the host showed nearly all, and what it showed has come.
		bool everybody = outcome.up == host.people && outcome.due >= 155 && outcome.least_viewer >= 0.99 &&
		                 outcome.least_person >= 0.95 && outcome.longest_gap <= 2;
		std::printf("people_delivery_proof: %s  %s\n",
		            host.must_pass ? (everybody ? "PASS" : "FAIL") : (everybody ? "NOT CAUGHT" : "caught"),
		            host.name);
		passed = passed && everybody == host.must_pass;
		std::fflush(stdout);
	}
	fz_ca_free(authority);
	std::printf("people_delivery_proof: %s\n", passed ? "PASS" : "FAIL");
	return passed ? 0 : 1;
}

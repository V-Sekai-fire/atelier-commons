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
#include "fdbserver/netphys/NetphysFeed.h"
#include "fdbserver/netphys/people_on_tick.h"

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
#include <set>
#include <vector>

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
	const char* congestion = "newreno";
	uint64_t least_window = 0;
	int loses = 0; // of a hundred packets, each way
	uint64_t pause_us = 0; // a client stands still for so long, on average once a second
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
		    owed_us += host.packet_us;
		    if (entropy_word() % 100 < (uint64_t)host.loses) {
			    return;
		    }
		    clients[p_port - 10000].socket.put(
		        Packet{ HOST_IP, HOST_PORT, std::vector<uint8_t>(p_bytes, p_bytes + p_count) });
	    }) {
		socket.most = p_host.buffer_bytes;
		feed.bundling = p_host.bundling;
		feed.congestion = p_host.congestion;
		feed.leastWindow = p_host.least_window;
		feed.packetsAFlush = p_host.packets_a_flush;
		people.start_points = { { 0, 0, 0 }, { 1200000, 0, 0 }, { 2400000, 0, 0 }, { 3600000, 0, 0 } };
		clients.resize(host.people);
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
	~World() {
		for (Client& client : clients) {
			fz_quic_free(client.quic);
		}
	}

	uint64_t owed_us = 0; // what sending has cost and the clock has not had

	static void took(void* p_client, const uint8_t* p_bytes, size_t p_count) {
		Client& client = *static_cast<Client*>(p_client);
		Avatar avatar;
		TrackedPart part;
		if (netphys::player::decode_avatar(p_bytes, p_count, avatar)) {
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
		} else if (netphys::player::decode_tracked_part(p_bytes, p_count, part) && settled) {
			client.parts++;
		}
	}
	static inline bool settled = false;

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
			move.direction_x = (p_client.move_tick / 32) % 2 == 0 ? 8000 : -8000;
			std::vector<uint8_t> bytes(netphys::ENTITY_PACKET_BYTES);
			netphys::player::encode_move(move, bytes.data());
			p_client.leaving.push_back(bytes);
			for (uint32_t part = 1; part <= 3; part++) {
				netphys::player::encode_tracked_part(
				    TrackedPart{ ZONE, p_client.player, part, { 0, 1000000, 0 }, {}, {}, 0, p_client.move_tick },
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
		std::optional<std::vector<PersonSeen>> now_shown = people.step_due(ZONE, now_us);
		if (now_shown.has_value()) {
			shown += settled ? 1 : 0;
			std::map<uint32_t, netphys::vischeck::Point> stand = people.stand();
			for (std::pair<const uint64_t, netphys::SpaceSession>& session : feed) {
				uint32_t player = people.player_of_session(session.first).value_or(0);
				if (fz_quic_session(session.second.quic) != FZ_WT_UP || !stand.contains(player)) {
					continue;
				}
				people.hand(session.first, player, { stand[player] }, *now_shown, session.second.outbox);
				fz_quic_datagram_ready(session.second.quic);
			}
		}
		feed.flush(now_us);
	}

	void run() {
		settled = false;
		uint64_t next_tick_us = now_us;
		while (now_us < start_us + END_US) {
			if (!settled && now_us >= start_us + SETTLED_US) {
				settled = true;
				people.steps_lost = 0;
				socket.drops = 0;
				packets_sent = 0;
				for (Client& client : clients) {
					client.socket.drops = 0;
				}
				for (std::pair<const uint64_t, netphys::SpaceSession>& session : feed) {
					session.second.outbox.avatars = {};
				}
			}
			serve_people();
			feed.reapClosed();
			pass(0);
			if (now_us >= next_tick_us) {
				next_tick_us = std::max(next_tick_us + ISLAND_TICK_US, now_us);
				pass(host.guest_us);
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
		// Against the ticks that were due, and not those the host managed.
		double due = (double)(END_US - SETTLED_US) / PEOPLE_STEP_US;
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

} // namespace

int main(int p_count, char**) {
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
		{ "with an end to a flush", false, WIDE, 256, false, false, 64 },
		{ "slow, one a packet", false, WIDE, 1 << 16, false, true, 1024, 24, 20000, 40000, 20 },
	};
	bool passed = true;
	std::vector<Host> runs(std::begin(hosts), std::end(hosts));
	if (p_count > 1) { // a survey, judged by the reader
		runs.clear();
		for (int loses : { 0, 1, 5 }) {
			for (uint64_t pause : { 60000, 100000 }) {
				for (uint64_t least : { 0, 15360 }) {
					for (const char* congestion : { "newreno", "cubic", "bbr", "c4" }) {
						runs.push_back(Host{ congestion, true, WIDE, 1 << 16, true, true, 1024, 24, 6000, 13000, 6, congestion, least, loses, pause });
					}
				}
			}
		}
	}
	for (Host const& host : runs) {
		feed_entropy();
		World world(host, *leaves, credentials);
		world.run();
		Outcome outcome = world.judge();
		if (p_count > 1) {
			std::printf("survey %-8s least %5llu loses %d pause %3llu ms: average %5.1f%% worst viewer %5.1f%% longest gap %llu, lost %llu of %llu, replaced %llu, window now %llu\n",
			            host.congestion, (unsigned long long)host.least_window, host.loses, (unsigned long long)host.pause_us / 1000,
			            outcome.average * 100, outcome.least_viewer * 100, (unsigned long long)outcome.longest_gap, (unsigned long long)outcome.lost,
			            (unsigned long long)outcome.sent, (unsigned long long)outcome.replaced, (unsigned long long)outcome.least_window);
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
		bool everybody = outcome.up == host.people && outcome.least_person >= 0.95 && outcome.longest_gap <= 2;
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

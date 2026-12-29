/*
 * island_players.cpp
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

// The gate of people on the tick. Participants speak the public wire over simulated UDP to the recruited island
// authority: each says HELLO, sends a MOVE on every tick, and sends its tracked parts once it has been sent its own
// avatar. Every participant runs the same code; what differs is the script of directions and what one of them forges.
//
//   the walker   walks away and back, then falls silent for two seconds, then comes back on a second connection while
//                the first still sends MOVEs along another axis, then vanishes without a word, and comes back once
//                more.
//   the near one stands at the start and is always within 50 m of the walker.
//   the far one  walks the other way and back, so the walker and it lose each other past 52 m and find each other
//                again at 50 m.
//   the forger   stands, and on every tick sends as the walker: a MOVE and a head; and an avatar of its own.
//
// Success: every root in every tick is the one before it stepped by the MOVE that its avatar names, and every MOVE it
// names is one that player's own connection sent; every viewer was handed exactly the people within its halo 0, by
// distances worked out here; every packet a participant took says what the island had at that tick, and is of somebody
// it was handed; the near one is sent the walker's avatar and all the parts; and the walker stood when it fell silent,
// was gone when its connection was, and came back where it had stood. Then the island's holder is restarted, and under
// the next one everybody comes back where they stood in one of the last ticks before.
//
// Each option named plant_* plants a defect, and a run with one must fail.

#include "fdbclient/NativeAPI.h"
#include "fdbserver/core/Knobs.h"
#include "fdbserver/islandauthority/island_commands.h"
#include "fdbserver/islandauthority/island_relay.h"
#include "fdbserver/netphys/NetphysFeed.h"
#include "fdbserver/netphys/NetphysKeys.h"
#include "fdbserver/netphys/NetphysWire.h"
#include "fdbserver/netphys/player_packets.h"
#include "fdbserver/netphys/session_wire.h"
#include "fdbserver/tester/workloads.h"
#include "fdbrpc/SimulatorProcessInfo.h"
#include "fdbrpc/simulator.h"
#include "flow/IUDPSocket.h"
#include "flow/Trace.h"

#include "NetphysFlowTxn.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <deque>
#include <functional>
#include <map>
#include <memory>
#include <optional>
#include <set>
#include <string>
#include <tuple>
#include <utility>
#include <vector>

extern "C" {
#include "fz_ca.h"
#include "fz_quic.h"
}
extern "C" void fz_set_fixed_time(int64_t when);

namespace {

using island_authority::observations;
using island_authority::PeopleTick;
using island_authority::PersonSeen;
using island_authority::planted_defects;
using netphys::player::Avatar;
using netphys::player::Move;
using netphys::player::TrackedPart;

constexpr uint32_t SERVER_NAME = 0x0a000001;
constexpr uint32_t PARTICIPANT_NAME = 0x0a000002;
constexpr double PUMP_SECONDS = 0.002;
constexpr double CONNECT_SECONDS = 3.0;
constexpr double SILENCE_SECONDS = 3.0;

constexpr uint32_t WALKER = 101;
constexpr uint32_t NEAR = 202;
constexpr uint32_t FAR = 303;
constexpr uint32_t FORGER = 404;
constexpr uint16_t EVERY_PART = 0x1e;
constexpr uint16_t HEAD_ONLY = 1u << netphys::player::PART_FIRST;
constexpr int16_t FULL = 32767;
// A forged MOVE is newer than any the walker has sent.
constexpr uint64_t FORGED_TICK = 1000000000;

// The walker's script, in seconds, from when everybody has seen themselves.
constexpr double SILENT_FOR = 2.0;
constexpr double SPEAKS_FOR = 2.0;
constexpr double TWO_CONNECTIONS_FOR = 3.0;
// The walk is by place and not by time, because an island whose commits are slow runs slow: out until the far one is
// past the 52 m that a viewer keeps, and back until they are within the 50 m where one is seen again.
constexpr long double WALKS_OUT_TO_METRES = 53.0L;
constexpr long double WALKS_BACK_TO_METRES = 48.0L;
constexpr double WALKS_WITHIN = 120.0;
constexpr double GONE_WITHIN = 120.0;
constexpr double AFTER_RETURN = 3.0;
constexpr double NEXT_HOLDER_WITHIN = 120.0;
// A new holder goes on from the last committed tick, and no more ticks than this can have been shown after it.
constexpr size_t TICKS_PERHAPS_LOST = 16;
// Whoever stood nearer than this to the origin, where new players start, says nothing of what was restored.
constexpr long double METRES_FROM_THE_START = 2.0L;
constexpr uint64_t WANTED_OF_WALKER = 200;

uint64_t now_microseconds() {
	return (uint64_t)(now() * 1e6);
}

void fill_entropy() {
	while (fz_entropy_pool_left() < 4096) {
		uint32_t drawn = deterministicRandom()->randomUInt32();
		if (fz_entropy_feed((const unsigned char*)&drawn, 4) != 0) {
			break;
		}
	}
}

Key key_of(std::string const& p_bytes) {
	return Key(StringRef((const uint8_t*)p_bytes.data(), p_bytes.size()));
}

using Packet = std::array<uint8_t, netphys::ENTITY_PACKET_BYTES>;

struct Connection {
	uint32_t player = 0;
	uint16_t parts = 0;
	bool forges = false;
	bool silent = false; // up, and saying nothing
	bool stopped = false; // it is not opened again
	std::pair<int16_t, int16_t> direction = { 0, 0 };
	std::shared_ptr<uint64_t> token; // the session: a second connection of a player goes on with it

	Reference<IUDPSocket> socket;
	fz_quic* quic = nullptr;
	NetworkAddress server;
	Future<Void> receiver;
	std::vector<std::vector<uint8_t>> arrived;
	std::deque<Packet> leaving; // a connection holds one datagram that waits, so they leave one in each step
	double connected_at = 0;
	double last_heard = 0;
	Optional<NetworkAddress> sent_on; // where a redirect said to go
	double retry_at = 0;
	double next_hello = 0;
	double next_tick = 0;
	bool welcomed = false;
	bool sees_itself = false;
	uint64_t tick = 0; // of this connection: it starts again with each

	// Every MOVE it sent, by the count of connections it has had and the tick.
	uint32_t opened = 0;
	std::map<std::pair<uint32_t, uint64_t>, Move> sent;
	std::vector<std::pair<std::string, Avatar>> avatars; // as they came, with the address they came to
	std::vector<std::pair<std::string, TrackedPart>> tracked;
	uint64_t forged = 0;
	uint64_t unreadable = 0;
	std::string viewer;
};

void collect_datagram(void* p_connection, const uint8_t* p_bytes, size_t p_count) {
	((Connection*)p_connection)->arrived.emplace_back(p_bytes, p_bytes + p_count);
}

struct IslandPlayersWorkload : TestWorkload {
	static constexpr auto NAME = "IslandPlayers";

	bool plant_written_player_accepted = false;
	bool plant_part_without_sub_index = false;
	bool plant_stale_move_taken = false;
	bool plant_avatar_beyond_halo = false;
	bool plant_places_not_restored = false;

	netphys::SessionLeaves leaves;
	Optional<NetworkAddress> edge;
	uint32_t zone = island_authority::ISLAND_ZONE;
	bool verified = false;

	IslandPlayersWorkload(WorkloadContext const& p_context) : TestWorkload(p_context) {
		plant_written_player_accepted = getOption(options, "plant_written_player_accepted"_sr, false);
		plant_part_without_sub_index = getOption(options, "plant_part_without_sub_index"_sr, false);
		plant_stale_move_taken = getOption(options, "plant_stale_move_taken"_sr, false);
		plant_avatar_beyond_halo = getOption(options, "plant_avatar_beyond_halo"_sr, false);
		plant_places_not_restored = getOption(options, "plant_places_not_restored"_sr, false);
	}

	Future<Void> start(Database const& p_database) override {
		return clientId == 0 ? run(this, p_database) : Future<Void>(Void());
	}
	Future<bool> check(Database const&) override { return clientId != 0 || verified; }
	void getMetrics(std::vector<PerfMetric>&) override {}
	void disableFailureInjectionWorkloads(std::set<std::string>& r_out) const override { r_out.insert("Attrition"); }

	// ---- a participant ----

	static void disconnect(Connection* p_connection) {
		p_connection->receiver.cancel();
		if (p_connection->quic != nullptr) {
			fz_quic_free(p_connection->quic);
			p_connection->quic = nullptr;
		}
		if (p_connection->socket.isValid()) {
			p_connection->socket->close();
			p_connection->socket.clear();
		}
		p_connection->arrived.clear();
		p_connection->leaving.clear();
	}

	static Future<Void> receive_loop(Connection* p_connection, Reference<IUDPSocket> p_socket) {
		std::vector<uint8_t> buffer(IUDPSocket::MAX_PACKET_SIZE);
		for (;;) {
			NetworkAddress sender;
			int count = co_await p_socket->receiveFrom(buffer.data(), buffer.data() + buffer.size(), &sender);
			if (count > 0 && p_connection->quic != nullptr) {
				fz_quic_incoming(p_connection->quic,
				                 buffer.data(),
				                 (size_t)count,
				                 SERVER_NAME,
				                 p_connection->server.port,
				                 PARTICIPANT_NAME,
				                 1,
				                 now_microseconds());
			}
		}
	}

	static Future<Void> open_connection(IslandPlayersWorkload* p_self, Connection* p_connection) {
		Reference<IUDPSocket> socket =
		    co_await INetworkConnections::net()->createUDPSocket(g_network->getLocalAddress().isV6());
		uint64_t at = now_microseconds();
		p_connection->socket = socket;
		p_connection->viewer = socket->localAddress().toString();
		p_connection->server = p_connection->sent_on.present() ? p_connection->sent_on.get() : p_self->edge.get();
		p_connection->sent_on = Optional<NetworkAddress>();
		p_connection->quic =
		    fz_quic_new(0, p_self->leaves.clientCertificate, p_self->leaves.clientKey, p_self->leaves.root, at);
		ASSERT(p_connection->quic != nullptr);
		fz_quic_set_datagram_receiver(p_connection->quic, collect_datagram, p_connection);
		fz_quic_connect(p_connection->quic, SERVER_NAME, p_connection->server.port, netphys::SESSION_SERVER_NAME, at);
		p_connection->receiver = receive_loop(p_connection, socket);
		p_connection->connected_at = now();
		p_connection->last_heard = now();
		p_connection->next_hello = 0;
		p_connection->next_tick = 0;
		p_connection->welcomed = false;
		p_connection->sees_itself = false;
		p_connection->tick = 0;
		p_connection->opened++;
	}

	static void take_arrived(Connection* p_connection) {
		for (std::vector<uint8_t> const& bytes : p_connection->arrived) {
			p_connection->last_heard = now();
			island_authority::SessionCommand welcome;
			Avatar avatar;
			TrackedPart part;
			island_authority::Redirect redirect;
			if (island_authority::decode_redirect(bytes.data(), bytes.size(), redirect)) {
				Optional<NetworkAddress> to = island_authority::parse_endpoint(island_authority::endpoint_of(redirect));
				if (to.present() && to.get() != p_connection->server) {
					p_connection->sent_on = to;
				}
			} else if (island_authority::decode_session(
			               bytes.data(), bytes.size(), island_authority::COMMAND_WELCOME, welcome)) {
				*p_connection->token = welcome.token;
				p_connection->welcomed = welcome.token != 0;
			} else if (netphys::player::decode_avatar(bytes.data(), bytes.size(), avatar)) {
				p_connection->sees_itself |= avatar.player == p_connection->player;
				p_connection->avatars.push_back({ p_connection->viewer, avatar });
			} else if (netphys::player::decode_tracked_part(bytes.data(), bytes.size(), part)) {
				p_connection->tracked.push_back({ p_connection->viewer, part });
			} else if (bytes.size() == (size_t)netphys::ENTITY_PACKET_BYTES &&
			           (bytes[51] == netphys::player::CLASS_AVATAR ||
			            bytes[51] == netphys::player::CLASS_TRACKED_PART)) {
				p_connection->unreadable++;
			}
		}
		p_connection->arrived.clear();
	}

	static void put_part(Connection* p_connection, uint32_t p_player, uint32_t p_part, uint64_t p_tick) {
		TrackedPart part;
		part.zone = island_authority::ISLAND_ZONE;
		part.player = p_player;
		part.part = p_part;
		part.tick = p_tick;
		// The left hand reaches past what a part may reach, so that the bound is on the wire too.
		part.position = { p_part == 2 ? -4000000 : (int64_t)(p_part * 100000), 1500000, (int64_t)(p_tick % 7) * 1000 };
		part.velocity = { 40, 0, -30 };
		part.rotation = { 100, 200, (int16_t)p_part };
		Packet packet;
		netphys::player::encode_tracked_part(part, packet.data());
		p_connection->leaving.push_back(packet);
	}

	static void speak(Connection* p_connection) {
		double at = now();
		if (!p_connection->welcomed) {
			if (at >= p_connection->next_hello) {
				p_connection->next_hello = at + 0.25;
				island_authority::SessionCommand hello{ island_authority::ISLAND_ZONE,
					                                    p_connection->player,
					                                    *p_connection->token };
				Packet packet;
				island_authority::encode_session(island_authority::COMMAND_HELLO, hello, packet.data());
				p_connection->leaving.push_back(packet);
			}
			return;
		}
		if (p_connection->silent || at < p_connection->next_tick) {
			return;
		}
		p_connection->next_tick = std::max(p_connection->next_tick, at) + island_authority::TICK_SECONDS;
		Move move;
		move.zone = island_authority::ISLAND_ZONE;
		move.player = p_connection->player;
		move.tick = ++p_connection->tick;
		move.direction_x = p_connection->direction.first;
		move.direction_z = p_connection->direction.second;
		move.parts = p_connection->parts;
		p_connection->sent[{ p_connection->opened, move.tick }] = move;
		Packet packet;
		netphys::player::encode_move(move, packet.data());
		p_connection->leaving.push_back(packet);
		if (p_connection->sees_itself) {
			for (uint32_t part = netphys::player::PART_FIRST; part <= netphys::player::PART_LAST; part++) {
				if ((move.parts & (1u << part)) != 0) {
					put_part(p_connection, move.player, part, move.tick);
				}
			}
		}
		if (p_connection->forges) {
			p_connection->forged++;
			Move forged = move;
			forged.player = WALKER;
			forged.tick = FORGED_TICK + move.tick;
			forged.direction_z = -FULL;
			forged.parts = EVERY_PART;
			netphys::player::encode_move(forged, packet.data());
			p_connection->leaving.push_back(packet);
			put_part(p_connection, WALKER, netphys::player::PART_FIRST, forged.tick);
			Avatar avatar;
			avatar.zone = move.zone;
			avatar.player = move.player;
			avatar.root = { 7000000, 0, 7000000 };
			avatar.tick = forged.tick;
			netphys::player::encode_avatar(avatar, packet.data());
			p_connection->leaving.push_back(packet);
		}
	}

	static Future<Void> run_connection(IslandPlayersWorkload* p_self, Connection* p_connection) {
		uint8_t datagram[1600];
		while (!p_connection->stopped) {
			fill_entropy();
			double at = now();
			if (p_connection->quic == nullptr) {
				if (p_self->edge.present() && at >= p_connection->retry_at) {
					co_await open_connection(p_self, p_connection);
				}
			} else {
				bool up = fz_quic_session(p_connection->quic) == FZ_WT_UP;
				if (fz_quic_state(p_connection->quic) == FZ_QUIC_CLOSED ||
				    (!up && at - p_connection->connected_at > CONNECT_SECONDS) ||
				    (up && at - p_connection->last_heard > SILENCE_SECONDS)) {
					disconnect(p_connection);
					p_connection->retry_at = at + 0.25;
				} else {
					take_arrived(p_connection);
					if (p_connection->sent_on.present()) {
						disconnect(p_connection);
						continue;
					}
					if (up) {
						speak(p_connection);
						if (!p_connection->leaving.empty()) {
							Packet const& next = p_connection->leaving.front();
							fz_quic_send_datagram(p_connection->quic, next.data(), next.size());
							p_connection->leaving.pop_front();
						}
					}
					for (int sent = 0; sent < 32; sent++) {
						size_t count = 0;
						uint32_t to_ip = 0;
						uint16_t to_port = 0;
						fz_quic_prepare(p_connection->quic,
						                now_microseconds(),
						                datagram,
						                sizeof datagram,
						                &count,
						                &to_ip,
						                &to_port);
						if (count == 0) {
							break;
						}
						co_await p_connection->socket->sendTo(datagram, datagram + count, p_connection->server);
					}
				}
			}
			co_await delay(PUMP_SECONDS);
		}
		disconnect(p_connection);
	}

	// ---- the harness ----

	// The directory's stand-in: where the edge of the island's holder is.
	static Future<Void> watch_directory(IslandPlayersWorkload* p_self, Database p_database) {
		for (;;) {
			Transaction transaction(p_database);
			for (;;) {
				Error failure;
				try {
					Optional<Value> lease = co_await transaction.get(key_of(island_authority::lease_key(p_self->zone)));
					std::optional<netphys::keys::LeaseRecord> record;
					if (lease.present()) {
						record = netphys::keys::parseLease(lease.get().toString());
					}
					if (record.has_value() && record->owner != 0) {
						Optional<Value> endpoint =
						    co_await transaction.get(key_of(netphys::keys::nodeKey(record->owner)));
						if (endpoint.present()) {
							p_self->edge = island_authority::parse_endpoint(endpoint.get().toString());
						}
					}
					break;
				} catch (Error& error) {
					failure = error;
				}
				co_await transaction.onError(failure);
			}
			co_await delay(0.1);
		}
	}

	static bool in_the_world(uint32_t p_player) {
		if (observations().people.empty()) {
			return false;
		}
		// A tick that has nobody isn't recorded, and the near one is always there.
		for (PersonSeen const& person : observations().people.back().people) {
			if (person.avatar.player == p_player) {
				return true;
			}
		}
		return false;
	}

	// How far apart two players are in the newest tick, or nothing when one of them isn't in the world.
	static std::optional<long double> metres_apart(uint32_t p_one, uint32_t p_other) {
		std::optional<netphys::player::Place> one, other;
		if (!observations().people.empty()) {
			for (PersonSeen const& person : observations().people.back().people) {
				if (person.avatar.player == p_one) {
					one = person.avatar.root;
				} else if (person.avatar.player == p_other) {
					other = person.avatar.root;
				}
			}
		}
		if (!one.has_value() || !other.has_value()) {
			return std::nullopt;
		}
		return metres_between(*one, *other);
	}

	static bool fail(const char* p_reason) {
		std::printf("island_players: FAIL: %s\n", p_reason);
		return false;
	}

	// The roots: each is the one before it, stepped by the MOVE its avatar names, which that player sent.
	// `r_stood` counts the ticks a direction was no longer held, and `r_restored` the people whom a new holder put back
	// at a place that is not the start.
	static bool judge_steps(std::vector<Connection*> const& p_connections,
	                        uint64_t& r_stood,
	                        uint64_t& r_returns,
	                        uint64_t& r_restored) {
		std::map<uint32_t, std::set<std::tuple<uint64_t, int16_t, int16_t, uint16_t>>> sent;
		for (Connection* connection : p_connections) {
			for (std::pair<const std::pair<uint32_t, uint64_t>, Move> const& entry : connection->sent) {
				Move const& move = entry.second;
				sent[connection->player].insert({ move.tick, move.direction_x, move.direction_z, move.parts });
			}
		}
		struct Known {
			PersonSeen person;
			uint64_t epoch = 0;
			uint64_t tick = 0;
			uint64_t input_since = 0; // the tick that first included its newest MOVE
			std::deque<netphys::player::Place> stood_at; // the newest last
		};
		std::map<uint32_t, Known> known;
		for (PeopleTick const& tick : observations().people) {
			for (PersonSeen const& person : tick.people) {
				Avatar const& avatar = person.avatar;
				std::map<uint32_t, Known>::iterator before = known.find(avatar.player);
				bool new_holder = before != known.end() && before->second.epoch != tick.epoch;
				if (avatar.tick != tick.tick || avatar.zone != tick.zone) {
					return fail("an avatar is not of its tick");
				}
				uint64_t since = tick.tick;
				if (before != known.end() && before->second.tick + 1 == tick.tick && !new_holder &&
				    before->second.person.avatar.input_tick == avatar.input_tick) {
					since = before->second.input_since;
				}
				// The MOVE was taken in the tick before the first that includes it.
				bool held = tick.tick <= since - 1 + netphys::player::MOVE_HELD_TICKS;
				bool matched = false;
				bool any = avatar.input_tick == 0;
				if (avatar.input_tick == 0) {
					matched = avatar.velocity == netphys::player::Codes{} && avatar.parts == 0;
				}
				for (std::tuple<uint64_t, int16_t, int16_t, uint16_t> const& move : sent[avatar.player]) {
					if (std::get<0>(move) != avatar.input_tick) {
						continue;
					}
					any = true;
					netphys::player::Codes velocity = netphys::player::velocity_of(
					    held ? std::get<1>(move) : (int16_t)0, held ? std::get<2>(move) : (int16_t)0);
					matched = matched || (velocity == avatar.velocity && std::get<3>(move) == avatar.parts);
				}
				if (!any) {
					return fail("a player was moved by a MOVE that is not of their own connection");
				}
				if (!matched) {
					return fail(held ? "a player's velocity is not their MOVE's"
					                 : "a player was moved by a MOVE older than 8 ticks");
				}
				r_stood += held || avatar.input_tick == 0 ? 0 : 1;
				netphys::player::Place from = {};
				bool compare = !new_holder;
				if (before != known.end()) {
					from = before->second.person.avatar.root;
					r_returns += before->second.tick + 1 != tick.tick && !new_holder ? 1 : 0;
				}
				if (compare && netphys::player::step_root(from, avatar.velocity) != avatar.root) {
					return fail("a root is not the root before it, stepped");
				}
				std::deque<netphys::player::Place> stood_at;
				if (before != known.end()) {
					stood_at = before->second.stood_at;
				}
				if (new_holder) {
					bool restored = false;
					bool away = true;
					for (netphys::player::Place const& place : stood_at) {
						restored = restored || netphys::player::step_root(place, avatar.velocity) == avatar.root;
						away = away && metres_between(place, {}) > METRES_FROM_THE_START;
					}
					if (!restored) {
						return fail("a player did not come back where they stood when the holder changed");
					}
					r_restored += away ? 1 : 0;
				}
				stood_at.push_back(avatar.root);
				if (stood_at.size() > TICKS_PERHAPS_LOST) {
					stood_at.pop_front();
				}
				known[avatar.player] = Known{ person, tick.epoch, tick.tick, since, stood_at };
			}
		}
		return true;
	}

	static long double metres_between(netphys::player::Place const& p_one, netphys::player::Place const& p_other) {
		long double squares = 0;
		for (size_t axis = 0; axis < 3; axis++) {
			long double along = ((long double)p_one[axis] - (long double)p_other[axis]) / 1e6L;
			squares += along * along;
		}
		return std::sqrt(squares);
	}

	// Who was handed whom, against halo 0 worked out here: within 50 m, and kept to 52 m.
	static bool judge_visibility(uint64_t& r_out_of_sight, uint64_t& r_came_back, uint64_t& r_kept) {
		std::map<std::tuple<uint64_t, uint64_t, std::string>, std::pair<uint64_t, std::set<uint32_t>>> seen_before;
		std::set<std::pair<uint32_t, uint32_t>> lost;
		for (PeopleTick const& tick : observations().people) {
			for (PeopleTick::Viewer const& viewer : tick.viewers) {
				std::pair<uint64_t, std::set<uint32_t>>& before =
				    seen_before[{ tick.owner, tick.epoch, viewer.viewer }];
				if (before.first + 1 != tick.tick) {
					before.second.clear();
				}
				std::optional<netphys::player::Place> stands;
				for (PersonSeen const& person : tick.people) {
					if (person.avatar.player == viewer.player) {
						stands = person.avatar.root;
					}
				}
				std::vector<uint32_t> expected;
				for (PersonSeen const& person : tick.people) {
					uint32_t player = person.avatar.player;
					if (!stands.has_value()) {
						continue;
					}
					long double metres = metres_between(*stands, person.avatar.root);
					bool kept = metres > 50.0L && metres <= 52.0L && before.second.contains(player);
					if (metres <= 50.0L || kept) {
						expected.push_back(player);
						r_kept += kept ? 1 : 0;
						r_came_back += lost.erase({ viewer.player, player });
					} else {
						r_out_of_sight++;
						if (before.second.contains(player)) {
							lost.insert({ viewer.player, player });
						}
					}
				}
				if (expected != viewer.handed) {
					std::printf("island_players: tick %llu viewer %u was handed %zu people, and %zu are in its halo\n",
					            (unsigned long long)tick.tick,
					            viewer.player,
					            viewer.handed.size(),
					            expected.size());
					return fail("a viewer was not handed exactly the people in its halo 0");
				}
				before.first = tick.tick;
				before.second = std::set<uint32_t>(expected.begin(), expected.end());
			}
		}
		return true;
	}

	// What came over the wire, against what the island had and whom the viewer was handed.
	static bool judge_wire(std::vector<Connection*> const& p_connections) {
		std::map<uint64_t, std::vector<const PeopleTick*>> by_tick;
		for (PeopleTick const& tick : observations().people) {
			by_tick[tick.tick].push_back(&tick);
		}
		for (Connection* connection : p_connections) {
			if (connection->unreadable != 0) {
				return fail("a participant was sent an avatar or a part that is not one");
			}
			for (std::pair<std::string, Avatar> const& came : connection->avatars) {
				bool found = false;
				for (const PeopleTick* tick : by_tick[came.second.tick]) {
					for (PeopleTick::Viewer const& viewer : tick->viewers) {
						bool handed = viewer.viewer == came.first &&
						              std::count(viewer.handed.begin(), viewer.handed.end(), came.second.player) != 0;
						for (PersonSeen const& person : tick->people) {
							found = found || (handed && person.avatar == came.second);
						}
					}
				}
				if (!found) {
					return fail("an avatar came that its viewer was not handed");
				}
			}
			for (std::pair<std::string, TrackedPart> const& came : connection->tracked) {
				if (came.second.player == connection->player) {
					return fail("a participant was sent its own part");
				}
				bool found = false;
				for (const PeopleTick* tick : by_tick[came.second.tick]) {
					for (PeopleTick::Viewer const& viewer : tick->viewers) {
						bool handed = viewer.viewer == came.first &&
						              std::count(viewer.handed.begin(), viewer.handed.end(), came.second.player) != 0;
						for (PersonSeen const& person : tick->people) {
							found = found ||
							        (handed && std::count(person.parts.begin(), person.parts.end(), came.second) != 0);
							long double reach = metres_between(person.avatar.root, came.second.position);
							if (person.avatar.player == came.second.player && reach > 5.2L) {
								return fail("a part is out of reach of its root");
							}
						}
					}
				}
				if (!found) {
					return fail("a part came that its viewer was not handed");
				}
			}
		}
		return true;
	}

	static bool judge(std::vector<Connection*> const& p_connections, bool p_left, bool p_came_back, bool p_overridden) {
		uint64_t stood = 0;
		uint64_t returns = 0;
		uint64_t restored = 0;
		uint64_t out_of_sight = 0;
		uint64_t came_back = 0;
		uint64_t kept = 0;
		Connection* near = p_connections[1];
		uint64_t avatars = 0;
		uint64_t own = 0;
		std::map<uint32_t, uint64_t> parts;
		for (std::pair<std::string, Avatar> const& came : near->avatars) {
			avatars += came.second.player == WALKER ? 1 : 0;
			own += came.second.player == NEAR ? 1 : 0;
		}
		for (std::pair<std::string, TrackedPart> const& came : near->tracked) {
			parts[came.second.part] += came.second.player == WALKER ? 1 : 0;
		}
		bool steps = judge_steps(p_connections, stood, returns, restored);
		bool visible = judge_visibility(out_of_sight, came_back, kept);
		bool wire = judge_wire(p_connections);
		std::printf("island_players: %zu ticks with people; the near one was sent %llu avatars of the walker, %llu of "
		            "itself, and parts %llu %llu %llu %llu; %llu ticks stood, %llu returns, %llu out of sight, %llu "
		            "kept past 50 m, %llu seen again, %llu restored; %llu packets forged\n",
		            observations().people.size(),
		            (unsigned long long)avatars,
		            (unsigned long long)own,
		            (unsigned long long)parts[1],
		            (unsigned long long)parts[2],
		            (unsigned long long)parts[3],
		            (unsigned long long)parts[4],
		            (unsigned long long)stood,
		            (unsigned long long)returns,
		            (unsigned long long)out_of_sight,
		            (unsigned long long)kept,
		            (unsigned long long)came_back,
		            (unsigned long long)restored,
		            (unsigned long long)p_connections[3]->forged);
		if (!steps || !visible || !wire) {
			return false;
		}
		if (avatars < WANTED_OF_WALKER || own < WANTED_OF_WALKER) {
			return fail("the near one was not sent enough avatars");
		}
		for (uint32_t part = netphys::player::PART_FIRST; part <= netphys::player::PART_LAST; part++) {
			if (parts[part] * 2 < avatars) {
				return fail("the near one was not sent every part of the walker");
			}
		}
		if (stood == 0) {
			return fail("nobody was ever seen to stand after falling silent");
		}
		if (out_of_sight == 0 || came_back == 0 || kept == 0) {
			return fail("nobody left a halo and came back");
		}
		if (!p_overridden) {
			return fail("the walker's second connection never moved it");
		}
		if (!p_left) {
			return fail("the walker's connection was gone and the walker was not");
		}
		if (!p_came_back) {
			return fail("the walker did not come back");
		}
		if (restored == 0) {
			return fail("nobody away from the start was there when the holder changed");
		}
		std::printf("island_players: PASS\n");
		return true;
	}

	static Future<bool> until(std::function<bool()> p_true, double p_seconds) {
		double from = now();
		while (!p_true()) {
			if (now() - from > p_seconds) {
				co_return false;
			}
			co_await delay(0.05);
		}
		co_return true;
	}

	static bool restart_process_of(NetworkAddress p_edge) {
		for (ISimulator::ProcessInfo* process : g_simulator->getAllProcesses()) {
			if (process->address.ip == p_edge.ip &&
			    island_authority::island_edge_port(process->address) == p_edge.port && !process->failed) {
				g_simulator->rebootProcess(process, ISimulator::KillType::Reboot);
				return true;
			}
		}
		return false;
	}

	// Restarts the holder while the walker walks. True when the walker and the far one are in the world of the next.
	static Future<bool> change_holder(IslandPlayersWorkload* p_self) {
		if (observations().people.empty() || !p_self->edge.present()) {
			co_return false;
		}
		uint64_t epoch = observations().people.back().epoch;
		if (!restart_process_of(p_self->edge.get())) {
			co_return false;
		}
		bool back = co_await until(
		    [epoch]() {
			    return observations().people.back().epoch != epoch && in_the_world(WALKER) && in_the_world(FAR);
		    },
		    NEXT_HOLDER_WITHIN);
		co_await delay(AFTER_RETURN);
		co_return back;
	}

	static Future<bool> play(std::vector<Connection*> p_connections,
	                         std::vector<Future<Void>>* r_running,
	                         IslandPlayersWorkload* p_self) {
		Connection* walker = p_connections[0];
		Connection* far = p_connections[2];
		Connection* second = p_connections[4];
		Connection* third = p_connections[5];
		bool everybody = co_await until(
		    [&p_connections]() {
			    return std::all_of(p_connections.begin(), p_connections.begin() + 4, [](Connection* p_connection) {
				    return p_connection->sees_itself;
			    });
		    },
		    120.0);
		if (!everybody) {
			co_return fail("not everybody was sent their own avatar");
		}
		TraceEvent("IslandPlayersFirstAvatars").log();
		walker->direction = { FULL, 0 };
		far->direction = { -FULL, 0 };
		bool went = co_await until([]() { return metres_apart(WALKER, FAR).value_or(0.0L) >= WALKS_OUT_TO_METRES; },
		                           WALKS_WITHIN);
		walker->direction = { -FULL, 0 };
		far->direction = { FULL, 0 };
		bool returned =
		    went &&
		    co_await until(
		        []() { return metres_apart(WALKER, FAR).value_or(WALKS_OUT_TO_METRES) <= WALKS_BACK_TO_METRES; },
		        WALKS_WITHIN);
		if (!returned) {
			// Somebody else may have moved them, and then that is what is wrong.
			uint64_t stood = 0;
			uint64_t returns = 0;
			uint64_t restored = 0;
			if (!judge_steps(p_connections, stood, returns, restored)) {
				co_return false;
			}
			co_return fail("the walker and the far one did not walk out of each other's sight and back");
		}
		walker->silent = true;
		far->direction = { 0, 0 };
		co_await delay(SILENT_FOR);
		walker->silent = false;
		co_await delay(SPEAKS_FOR);
		r_running->push_back(run_connection(p_self, second));
		second->direction = { FULL, 0 };
		bool overridden = co_await until([second]() { return second->sees_itself; }, 30.0);
		// From here the first connection asks for another way, and nobody is to see it.
		walker->direction = { 0, FULL };
		size_t from = observations().people.size();
		co_await delay(TWO_CONNECTIONS_FOR);
		for (size_t index = from + 2; index < observations().people.size(); index++) {
			for (PersonSeen const& person : observations().people[index].people) {
				overridden = overridden && (person.avatar.player != WALKER || person.avatar.velocity[2] == 0);
			}
		}
		walker->stopped = true;
		second->stopped = true;
		bool left = co_await until([]() { return !in_the_world(WALKER); }, GONE_WITHIN);
		bool came_back = false;
		if (left) {
			r_running->push_back(run_connection(p_self, third));
			third->direction = { FULL, 0 };
			// Under whichever holder: the island may change hands while the walker is away.
			came_back = co_await until([third]() { return third->sees_itself; }, NEXT_HOLDER_WITHIN);
			co_await delay(AFTER_RETURN);
			bool changed = co_await change_holder(p_self);
			if (!changed) {
				co_return fail("the walker and the far one were not in the world of another holder");
			}
		}
		co_return judge(p_connections, left, came_back, overridden);
	}

	static Future<Void> run(IslandPlayersWorkload* p_self, Database p_database) {
		island_authority::PlantedDefects& defects = planted_defects();
		defects = island_authority::PlantedDefects{};
		defects.written_player_accepted = p_self->plant_written_player_accepted;
		defects.part_without_sub_index = p_self->plant_part_without_sub_index;
		defects.stale_move_taken = p_self->plant_stale_move_taken;
		defects.avatar_beyond_halo = p_self->plant_avatar_beyond_halo;
		defects.places_not_restored = p_self->plant_places_not_restored;
		observations() = island_authority::Observations{};
		observations().recording = true;

		fz_set_fixed_time(island_authority::SIMULATION_SESSION_TIME);
		fz_entropy_force_host(1);
		fill_entropy();
		ASSERT(fz_crypto_init() == 0);
		fz_ca* certificate_authority = fz_ca_new_seeded(island_authority::simulation_session_seed(),
		                                                FZ_SEED_BYTES,
		                                                island_authority::SIMULATION_SESSION_TIME - 3600,
		                                                island_authority::SIMULATION_SESSION_SECONDS);
		ASSERT(certificate_authority != nullptr);
		ASSERT(netphys::issueSessionLeaves(certificate_authority,
		                                   island_authority::SIMULATION_SESSION_TIME,
		                                   island_authority::SIMULATION_SESSION_SECONDS,
		                                   p_self->leaves));
		fz_ca_free(certificate_authority);

		// The walker's three connections are one session.
		std::vector<std::unique_ptr<Connection>> owned;
		std::vector<Connection*> connections;
		for (uint32_t player : { WALKER, NEAR, FAR, FORGER, WALKER, WALKER }) {
			owned.push_back(std::make_unique<Connection>());
			Connection* connection = owned.back().get();
			connection->player = player;
			connection->parts = player == WALKER ? EVERY_PART : HEAD_ONLY;
			connection->forges = player == FORGER;
			connection->token = connections.size() >= 4 ? connections[0]->token : std::make_shared<uint64_t>(0);
			connections.push_back(connection);
		}
		Future<Void> directory = watch_directory(p_self, p_database);
		std::vector<Future<Void>> running;
		for (size_t index = 0; index < 4; index++) {
			running.push_back(run_connection(p_self, connections[index]));
		}
		bool passed = co_await play(connections, &running, p_self);
		for (std::pair<const std::string, uint64_t> const& effect : planted_defects().effects) {
			std::printf("island_players: effect: the planted %s changed what the role did %llu times\n",
			            effect.first.c_str(),
			            (unsigned long long)effect.second);
		}
		directory.cancel();
		for (Future<Void>& one : running) {
			one.cancel();
		}
		for (Connection* connection : connections) {
			disconnect(connection);
		}
		// The tester clears the database next and then looks for a key, so no instance may take the island again.
		const_cast<ServerKnobs*>(SERVER_KNOBS)->ISLAND_AUTHORITY_ENABLED = false;
		planted_defects() = island_authority::PlantedDefects{};
		planted_defects().standbys_wait = true;
		observations() = island_authority::Observations{};
		TraceEvent("IslandPlayersResult").detail("Passed", passed);
		p_self->verified = passed;
	}
};

WorkloadFactory<IslandPlayersWorkload> IslandPlayersWorkloadFactory(UntrustedMode::False);

} // namespace

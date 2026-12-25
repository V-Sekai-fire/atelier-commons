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
// With scenario = 'border' two islands have a holder each. One person in each island, neither with a cube, walk from 5
// m apart to 300 m and back; others stand beside them, in the middle distance, and as far away as the frame allows.
// Then one goes over to the other island and back, while the connection they leave still speaks. Success is what
// island_sight_judge.h says of all that everybody was told. At last the holder of one island is restarted while its
// person walks: the gap that the others see is printed, and the same judge must find it.
//
// Each option named plant_* plants a defect, and a run with one must fail.

#include "fdbclient/NativeAPI.h"
#include "fdbserver/core/Knobs.h"
#include "fdbserver/islandauthority/island_commands.h"
#include "fdbserver/islandauthority/island_players.h"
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
#include "island_sight_judge.h"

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

// The walker's script, in seconds from when everybody has seen themselves.
constexpr double TURNS_BACK_AT = 9.0;
constexpr double SILENT_FROM = 14.0;
constexpr double SPEAKS_AGAIN_AT = 16.0;
constexpr double SECOND_CONNECTION_AT = 18.0;
constexpr double VANISHES_AT = 21.0;
constexpr double GONE_WITHIN = 120.0;
constexpr double AFTER_RETURN = 3.0;
constexpr double NEXT_HOLDER_WITHIN = 120.0;
constexpr double HOLDER_GONE_SECONDS = 10.0;
constexpr double NEWCOMER_TOLD_WITHIN = 30.0;
// A new holder goes on from the last committed tick, and no more ticks than this can have been shown after it.
constexpr size_t TICKS_PERHAPS_LOST = 16;
// Whoever stood nearer than this to the origin, where new players start, says nothing of what was restored.
constexpr long double METRES_FROM_THE_START = 2.0L;
constexpr uint64_t WANTED_OF_ITSELF = 200;
// Somebody who goes on as they went is told of again once in 32 ticks.
constexpr uint64_t TICKS_AN_AVATAR = 40;

// The border: who is where, in metres from a place that is not where new players start.
constexpr uint32_t LEFT = 101;
constexpr uint32_t RIGHT = 202;
constexpr uint32_t MIDDLE = 303;
constexpr uint32_t DISTANT = 404;
constexpr uint32_t BESIDE = 505;
constexpr uint32_t NEWCOMER = 606;
constexpr uint32_t OTHER_ISLAND = 1;
constexpr uint32_t BEFORE_THE_RUN = 99; // the island, of no zone there is, that everybody is said to come from
struct Standing {
	uint32_t player;
	uint32_t zone;
	double x;
	double z;
};
constexpr Standing AT_THE_BORDER[] = { { LEFT, island_authority::ISLAND_ZONE, -2.5, 0 },
	                                   { RIGHT, OTHER_ISLAND, 2.5, 0 },
	                                   { MIDDLE, island_authority::ISLAND_ZONE, 0, 120 },
	                                   { DISTANT, OTHER_ISLAND, 900000000, 0 },
	                                   { BESIDE, OTHER_ISLAND, 0, 10 } };
constexpr double BORDER_METRES = 1000;
constexpr double WALK_OUT_SECONDS = 37.5; // at 4 m/s each: 300 m further apart
constexpr double SETTLE_SECONDS = 2.0;
// A keyframe of somebody who stands comes once a second.
constexpr double HEARD_OF_WITHIN_SECONDS = 1.5;
constexpr uint64_t CARRIED_STEPS = 320;
constexpr int TURNS = 20;
constexpr double TURN_SECONDS = 0.45;
constexpr double BOTH_SPEAK_SECONDS = 2.0;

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
	uint32_t zone = island_authority::ISLAND_ZONE;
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
	uint32_t carries = 0; // a cube it takes, and carries back and forth
	std::pair<int64_t, int64_t> carries_from = { 0, 0 };
	double next_grab = 0;
	uint64_t pushed = 0;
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
	std::string scenario;
	std::string plant_border; // which defect of the border's run is planted, by its name in PlantedDefects

	netphys::SessionLeaves leaves;
	std::map<uint32_t, NetworkAddress> edges; // by zone
	bool verified = false;

	IslandPlayersWorkload(WorkloadContext const& p_context) : TestWorkload(p_context) {
		plant_written_player_accepted = getOption(options, "plant_written_player_accepted"_sr, false);
		plant_part_without_sub_index = getOption(options, "plant_part_without_sub_index"_sr, false);
		plant_stale_move_taken = getOption(options, "plant_stale_move_taken"_sr, false);
		plant_avatar_beyond_halo = getOption(options, "plant_avatar_beyond_halo"_sr, false);
		plant_places_not_restored = getOption(options, "plant_places_not_restored"_sr, false);
		scenario = getOption(options, "scenario"_sr, "one_island"_sr).toString();
		plant_border = getOption(options, "plant_border"_sr, ""_sr).toString();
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
		p_connection->server = p_self->edges.at(p_connection->zone);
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
			if (island_authority::decode_session(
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
		part.zone = p_connection->zone;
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

	// Asks for its cube until the pushes that follow move it, and walks it 20 m along x and back at 4 m/s.
	static void carry(Connection* p_connection, double p_at) {
		if (p_connection->carries == 0) {
			return;
		}
		if (p_at >= p_connection->next_grab && !carries_it(p_connection)) {
			p_connection->next_grab = p_at + 0.5;
			netphys::WireRequest request;
			request.action = netphys::OP_GRAB;
			request.zone = p_connection->zone;
			request.gid = p_connection->carries;
			request.player = p_connection->player;
			uint8_t bytes[netphys::WIRE_REQUEST_BYTES];
			netphys::encodeRequest(request, bytes);
			fz_quic_send_datagram(p_connection->quic, bytes, sizeof bytes);
		}
		p_connection->pushed++;
		int64_t steps = (int64_t)(p_connection->pushed % CARRIED_STEPS);
		steps = std::min(steps, (int64_t)CARRIED_STEPS - steps);
		netphys::EntityPacket packet;
		packet.gid = p_connection->carries;
		packet.classOwner = ((uint32_t)netphys::CLASS_PROP << 24) | p_connection->player;
		packet.subIndex = p_connection->zone;
		packet.posUm[0] = p_connection->carries_from.first + steps * 125000;
		packet.posUm[2] = p_connection->carries_from.second;
		for (size_t index = 0; index < island_authority::PROP_TICK_BYTES; index++) {
			packet.payload[island_authority::PROP_TICK_IN_PAYLOAD + index] =
			    (uint8_t)(p_connection->pushed >> (8 * index));
		}
		Packet bytes;
		netphys::encodeEntityPacket(packet, bytes.data());
		p_connection->leaving.push_back(bytes);
	}
	static bool carries_it(Connection* p_connection) {
		std::vector<island_authority::TickPositions> const& positions = observations().positions;
		for (size_t index = positions.size(); index > 0; index--) {
			if (positions[index - 1].zone != p_connection->zone) {
				continue;
			}
			std::vector<island_authority::CubeSeen> const& cubes = positions[index - 1].cubes;
			return std::any_of(cubes.begin(), cubes.end(), [&](island_authority::CubeSeen const& p_cube) {
				return p_cube.gid == p_connection->carries && p_cube.controller == p_connection->player;
			});
		}
		return false;
	}

	static void speak(Connection* p_connection) {
		double at = now();
		if (!p_connection->welcomed) {
			if (at >= p_connection->next_hello) {
				p_connection->next_hello = at + 0.25;
				island_authority::SessionCommand hello{ p_connection->zone,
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
		move.zone = p_connection->zone;
		move.player = p_connection->player;
		move.tick = ++p_connection->tick;
		move.direction_x = p_connection->direction.first;
		move.direction_z = p_connection->direction.second;
		move.parts = p_connection->parts;
		p_connection->sent[{ p_connection->opened, move.tick }] = move;
		carry(p_connection, at);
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
				if (p_self->edges.contains(p_connection->zone) && at >= p_connection->retry_at) {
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
	static Future<Void> watch_directory(IslandPlayersWorkload* p_self, Database p_database, uint32_t p_zone) {
		for (;;) {
			Transaction transaction(p_database);
			for (;;) {
				Error failure;
				try {
					Optional<Value> lease = co_await transaction.get(key_of(island_authority::lease_key(p_zone)));
					std::optional<netphys::keys::LeaseRecord> record;
					if (lease.present()) {
						record = netphys::keys::parseLease(lease.get().toString());
					}
					if (record.has_value() && record->owner != 0) {
						Optional<Value> endpoint =
						    co_await transaction.get(key_of(netphys::keys::nodeKey(record->owner)));
						if (endpoint.present()) {
							Optional<NetworkAddress> edge = island_authority::parse_endpoint(endpoint.get().toString());
							if (edge.present()) {
								p_self->edges[p_zone] = edge.get();
							}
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
		std::set<std::tuple<std::string, uint32_t, uint64_t>> told; // the viewer, whom of, and at which tick
		std::set<std::tuple<std::string, uint32_t, uint64_t>> left; // and who was said to have left
		for (island_authority::SightOfTick const& sight : observations().sights) {
			for (island_authority::ToldOf const& one : sight.told) {
				if (one.person) {
					(one.left ? left : told).insert({ sight.viewer, one.number, one.tick });
				}
			}
		}
		for (Connection* connection : p_connections) {
			if (connection->unreadable != 0) {
				return fail("a participant was sent an avatar or a part that is not one");
			}
			for (std::pair<std::string, Avatar> const& came : connection->avatars) {
				bool found = came.second.parts == netphys::player::PARTS_LEFT &&
				             left.contains({ came.first, came.second.player, came.second.tick });
				for (const PeopleTick* tick : by_tick[came.second.tick]) {
					for (PeopleTick::Viewer const& viewer : tick->viewers) {
						bool handed = viewer.viewer == came.first &&
						              std::count(viewer.handed.begin(), viewer.handed.end(), came.second.player) != 0;
						// Past halo 0 no parts are sent, and the avatar says so.
						bool farther = !handed && came.second.parts == 0 &&
						               told.contains({ came.first, came.second.player, came.second.tick });
						for (PersonSeen const& person : tick->people) {
							Avatar avatar = person.avatar;
							avatar.parts = farther ? 0 : avatar.parts;
							found = found || ((handed || farther) && avatar == came.second);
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

	static bool judge(std::vector<Connection*> const& p_connections, bool p_left, bool p_overridden) {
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
		uint64_t handed = 0;
		for (PeopleTick const& tick : observations().people) {
			for (PeopleTick::Viewer const& viewer : tick.viewers) {
				bool sees = std::find(viewer.handed.begin(), viewer.handed.end(), WALKER) != viewer.handed.end();
				handed += viewer.player == NEAR && sees ? 1 : 0;
			}
		}
		if (avatars < handed / TICKS_AN_AVATAR || own < WANTED_OF_ITSELF) {
			return fail("the near one was not sent enough avatars");
		}
		for (uint32_t part = netphys::player::PART_FIRST; part <= netphys::player::PART_LAST; part++) {
			if (parts[part] < handed / TICKS_AN_AVATAR) {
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
		if (returns == 0) {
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
		if (observations().people.empty() || !p_self->edges.contains(island_authority::ISLAND_ZONE)) {
			co_return false;
		}
		uint64_t epoch = observations().people.back().epoch;
		if (!restart_process_of(p_self->edges.at(island_authority::ISLAND_ZONE))) {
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
		double started = now();
		walker->direction = { FULL, 0 };
		far->direction = { -FULL, 0 };
		co_await delayUntil(started + TURNS_BACK_AT);
		walker->direction = { -FULL, 0 };
		far->direction = { FULL, 0 };
		co_await delayUntil(started + SILENT_FROM);
		walker->silent = true;
		far->direction = { 0, 0 };
		co_await delayUntil(started + SPEAKS_AGAIN_AT);
		walker->silent = false;
		co_await delayUntil(started + SECOND_CONNECTION_AT);
		r_running->push_back(run_connection(p_self, second));
		second->direction = { FULL, 0 };
		bool overridden = co_await until([second]() { return second->sees_itself; }, 30.0);
		// From here the first connection asks for another way, and nobody is to see it.
		walker->direction = { 0, FULL };
		size_t from = observations().people.size();
		co_await delay(VANISHES_AT - SECOND_CONNECTION_AT);
		for (size_t index = from + 2; index < observations().people.size(); index++) {
			for (PersonSeen const& person : observations().people[index].people) {
				overridden = overridden && (person.avatar.player != WALKER || person.avatar.velocity[2] == 0);
			}
		}
		walker->stopped = true;
		second->stopped = true;
		bool left = co_await until([]() { return !in_the_world(WALKER); }, GONE_WITHIN);
		if (left) {
			r_running->push_back(run_connection(p_self, third));
			third->direction = { FULL, 0 };
			co_await until([third]() { return third->sees_itself; }, 30.0);
			co_await delay(AFTER_RETURN);
			bool changed = co_await change_holder(p_self);
			if (!changed) {
				co_return fail("the walker and the far one were not in the world of another holder");
			}
		}
		co_return judge(p_connections, left, overridden);
	}

	// ---- the border ----

	// Everybody has been in another island, and stood there where the run wants them. So they come in where they are to
	// be, by the way that anybody goes from one island to another.
	static Future<Void> place_everybody(Database p_database) {
		Transaction transaction(p_database);
		for (;;) {
			Error failure;
			try {
				for (Standing const& standing : AT_THE_BORDER) {
					island_authority::Visit visit{ 1, BEFORE_THE_RUN, 1 };
					netphys::player::Place place = { std::llround((BORDER_METRES + standing.x) * 1e6),
						                             0,
						                             std::llround((BORDER_METRES + standing.z) * 1e6) };
					std::string row = island_authority::visit_value(visit);
					std::string stood = island_authority::person_value(place);
					transaction.set(key_of(island_authority::visit_key(standing.player)), key_of(row));
					transaction.set(key_of(island_authority::person_key(BEFORE_THE_RUN, standing.player)),
					                key_of(stood));
				}
				co_await transaction.commit();
				co_return;
			} catch (Error& error) {
				failure = error;
			}
			co_await transaction.onError(failure);
		}
	}

	// Whether the newest tick of each island shows these people, and each of its viewers was told of all of them.
	static bool everybody_knows_everybody() {
		std::map<std::string, std::set<uint32_t>> knows;
		for (island_authority::SightOfTick const& sight : observations().sights) {
			std::set<uint32_t>& of_viewer = knows[sight.viewer];
			for (island_authority::ToldOf const& told : sight.told) {
				if (told.person) {
					of_viewer.insert(told.number);
				}
			}
		}
		int complete = 0;
		for (std::pair<const std::string, std::set<uint32_t>> const& viewer : knows) {
			complete += viewer.second.size() == std::size(AT_THE_BORDER) ? 1 : 0;
		}
		return complete >= (int)std::size(AT_THE_BORDER);
	}

	static Future<bool> play_border(IslandPlayersWorkload* p_self,
	                                std::vector<Connection*> p_connections,
	                                std::vector<Future<Void>>* r_running) {
		Connection* left = p_connections[0];
		Connection* right = p_connections[1];
		Connection* gone_over = p_connections[5];
		Connection* come_back = p_connections[6];
		// Nobody in the left island has a cube, so only the people there make this one near.
		Connection* beside = p_connections[4];
		beside->carries = 1;
		beside->carries_from = { std::llround((BORDER_METRES - 10) * 1e6), std::llround((BORDER_METRES + 10) * 1e6) };
		bool met = co_await until([beside]() { return everybody_knows_everybody() && carries_it(beside); }, 120.0);
		if (!met && p_self->plant_border.empty()) {
			co_return fail("not every viewer was told of everybody, in either island");
		}
		co_await delay(SETTLE_SECONDS);
		island_sight::Asked asked;
		asked.from = now();
		// They turn often while they are near each other: what is believed is wrong only where somebody turns.
		for (int turn = 0; turn < TURNS; turn++) {
			int16_t way = turn % 2 == 0 ? FULL : (int16_t)-FULL;
			left->direction = { 0, way };
			right->direction = { 0, (int16_t)-way };
			co_await delay(TURN_SECONDS);
		}
		left->direction = { -FULL, 0 };
		right->direction = { FULL, 0 };
		co_await delay(WALK_OUT_SECONDS);
		left->direction = { FULL, 0 };
		right->direction = { -FULL, 0 };
		co_await delay(WALK_OUT_SECONDS);
		left->direction = { 0, 0 };
		// The one on the right goes over, walking on. The connection they leave asks for another way until it is
		// closed.
		right->direction = { 0, FULL };
		asked.crossings[RIGHT] = 2;
		gone_over->direction = { 0, FULL };
		r_running->push_back(run_connection(p_self, gone_over));
		bool over = co_await until([gone_over]() { return gone_over->sees_itself; }, 30.0);
		right->direction = { FULL, 0 };
		co_await delay(BOTH_SPEAK_SECONDS);
		right->stopped = true;
		co_await delay(SETTLE_SECONDS);
		gone_over->direction = { 0, -FULL };
		come_back->direction = { 0, -FULL };
		r_running->push_back(run_connection(p_self, come_back));
		bool back = co_await until([come_back]() { return come_back->sees_itself; }, 30.0);
		co_await delay(BOTH_SPEAK_SECONDS);
		gone_over->stopped = true;
		co_await delay(SETTLE_SECONDS);
		beside->stopped = true;
		bool said = co_await until([]() { return said_to_have_left(LEFT, BESIDE, 0) && !in_the_world(BESIDE); },
		                           p_self->plant_border.empty() ? GONE_WITHIN : 20.0);
		co_await delay(SETTLE_SECONDS);
		asked.until = now();
		island_sight::Verdict verdict = island_sight::judge(observations(), asked);
		verdict.print("island_players: border");
		if (!over || !back) {
			co_return fail("nobody went over to the other island and back");
		}
		if (!verdict.good() || !said) {
			co_return fail("not everybody was shown to everybody, at the rate of their distance");
		}
		if (verdict.changes_of_ring < 8 || verdict.changes_of_island < 4 || verdict.told_across[0] == 0 ||
		    verdict.told_across[1] == 0 || verdict.told_across[2] == 0) {
			co_return fail("nobody walked through every ring and over the border");
		}
		// The people of a holder that ends stand where they were for the others, until the next holder has the island.
		come_back->direction = { FULL, 0 };
		uint64_t epoch = newest_epoch(OTHER_ISLAND);
		if (!restart_process_of(p_self->edges.at(OTHER_ISLAND))) {
			co_return fail("the other island's holder could not be restarted");
		}
		size_t from = observations().sights.size();
		double ended = now();
		bool again = co_await until(
		    [epoch, from]() { return newest_epoch(OTHER_ISLAND) != epoch && told_again_at(from, epoch) != 0; },
		    NEXT_HOLDER_WITHIN);
		co_await delay(AFTER_RETURN);
		asked.until = std::numeric_limits<double>::max();
		island_sight::Verdict with_the_gap = island_sight::judge(observations(), asked);
		bool found = with_the_gap.gaps_of_a_standing_island > verdict.gaps_of_a_standing_island;
		// What everybody was told is folded into the run's Unseed, by as many draws as this comes to.
		uint64_t sum = 0;
		for (island_authority::SightOfTick const& sight : observations().sights) {
			for (island_authority::ToldOf const& told : sight.told) {
				sum = sum * 31 + told.tick + told.number + (uint64_t)told.position[0] + (uint64_t)told.position[2];
			}
		}
		for (uint64_t draws = sum % 65521; draws > 0; draws--) {
			deterministicRandom()->randomUInt32();
		}
		double lease_seconds = (double)island_authority::LEASE_TERM_MILLISECONDS / 1000.0;
		std::printf(
		    "island_players: border: the holder of the other island was restarted while its person walked: they "
		    "were told of again %.2f s later, stood meanwhile, and the longest that a viewer beside them heard "
		    "nothing of them was %.2f s in the lease's %.0f s and %.2f s in all; the judge %s the wait\n",
		    told_again_at(from, epoch) - ended,
		    longest_unheard(LEFT, RIGHT, ended, ended + lease_seconds),
		    lease_seconds,
		    longest_unheard(LEFT, RIGHT, ended, now()),
		    found ? "saw" : "did not see");
		if (longest_unheard(LEFT, RIGHT, ended, ended + lease_seconds) > HEARD_OF_WITHIN_SECONDS ||
		    said_to_have_left(LEFT, RIGHT, ended)) {
			co_return fail("the people of a holder that ended were gone for the others before its lease was over");
		}
		if (!again) {
			co_return fail("nobody was shown again after the other island's holder was restarted");
		}
		if (!found) {
			co_return fail("the judge did not see the gap that a restarted holder makes");
		}
		// Once more, and now nobody takes the island. Its cubes stay where they were, also for somebody who comes after
		// its holder has been gone for 10 s.
		Connection* newcomer = p_connections[7];
		std::optional<netphys::player::Place> rests = newest_place_of(OTHER_ISLAND, beside->carries);
		uint64_t left_epoch = newest_epoch(island_authority::ISLAND_ZONE);
		planted_defects().standbys_wait = true;
		if (!rests.has_value() || !restart_process_of(p_self->edges.at(OTHER_ISLAND))) {
			co_return fail("the other island's holder could not be ended for good");
		}
		double gone_at = now();
		co_await delay(HOLDER_GONE_SECONDS);
		r_running->push_back(run_connection(p_self, newcomer));
		bool drawn = co_await until([&]() { return told_of_cube(NEWCOMER, OTHER_ISLAND, beside->carries, *rests); },
		                            NEWCOMER_TOLD_WITHIN);
		bool same_holder = newest_epoch(island_authority::ISLAND_ZONE) == left_epoch;
		planted_defects().standbys_wait = false;
		std::printf("island_players: border: the holder of the other island was gone for %.1f s, and somebody who came "
		            "then was %s of its cube where it was last seen\n",
		            now() - gone_at,
		            drawn ? "told" : "NOT told");
		if (!same_holder) {
			co_return fail("the left island's holder changed too, so the run says nothing of a dead holder's cubes");
		}
		if (!drawn) {
			co_return fail("the cube of a holder that died was gone for the others");
		}
		std::printf("island_players: PASS\n");
		co_return true;
	}

	static std::optional<netphys::player::Place> newest_place_of(uint32_t p_zone, uint32_t p_gid) {
		std::vector<island_authority::TickPositions> const& positions = observations().positions;
		for (size_t index = positions.size(); index > 0; index--) {
			for (island_authority::CubeSeen const& cube : positions[index - 1].cubes) {
				if (positions[index - 1].zone == p_zone && cube.gid == p_gid) {
					return netphys::player::Place{ cube.position[0], cube.position[1], cube.position[2] };
				}
			}
		}
		return std::nullopt;
	}
	static bool told_of_cube(uint32_t p_viewer,
	                         uint32_t p_zone,
	                         uint32_t p_gid,
	                         netphys::player::Place const& p_place) {
		for (island_authority::SightOfTick const& sight : observations().sights) {
			for (island_authority::ToldOf const& told : sight.told) {
				if (sight.player == p_viewer && !told.person && told.zone == p_zone && told.number == p_gid &&
				    told.position == p_place) {
					return true;
				}
			}
		}
		return false;
	}

	static uint64_t newest_epoch(uint32_t p_zone) {
		std::vector<island_authority::TickPositions> const& positions = observations().positions;
		for (size_t index = positions.size(); index > 0; index--) {
			if (positions[index - 1].zone == p_zone) {
				return positions[index - 1].epoch;
			}
		}
		return 0;
	}
	// When the one on the left was first told, since a sight, of the one on the right as a later holder than the one of
	// an epoch has them; or 0.
	static double told_again_at(size_t p_from, uint64_t p_epoch) {
		std::map<uint64_t, double> ticks; // of the later holder, by when they were
		for (size_t index = observations().positions.size(); index > 0; index--) {
			island_authority::TickPositions const& positions = observations().positions[index - 1];
			if (positions.zone == OTHER_ISLAND && positions.epoch == p_epoch) {
				break;
			}
			if (positions.zone == OTHER_ISLAND) {
				ticks[positions.tick] = positions.at;
			}
		}
		for (size_t index = p_from; index < observations().sights.size(); index++) {
			island_authority::SightOfTick const& sight = observations().sights[index];
			for (island_authority::ToldOf const& told : sight.told) {
				std::map<uint64_t, double>::const_iterator tick = ticks.find(told.tick);
				if (sight.player == LEFT && told.person && told.number == RIGHT && tick != ticks.end() &&
				    tick->second <= sight.at) {
					return sight.at;
				}
			}
		}
		return 0;
	}
	static bool said_to_have_left(uint32_t p_viewer, uint32_t p_player, double p_from) {
		for (island_authority::SightOfTick const& sight : observations().sights) {
			for (island_authority::ToldOf const& told : sight.told) {
				if (sight.player == p_viewer && sight.at >= p_from && told.left && told.number == p_player) {
					return true;
				}
			}
		}
		return false;
	}
	// The longest that a viewer was told nothing of a player between two moments, in seconds.
	static double longest_unheard(uint32_t p_viewer, uint32_t p_player, double p_from, double p_until) {
		double longest = 0;
		double last = p_from;
		for (island_authority::SightOfTick const& sight : observations().sights) {
			if (sight.player != p_viewer || sight.at < p_from || sight.at > p_until) {
				continue;
			}
			for (island_authority::ToldOf const& told : sight.told) {
				if (told.person && told.number == p_player) {
					longest = std::max(longest, sight.at - last);
					last = sight.at;
				}
			}
		}
		return std::max(longest, p_until - last);
	}

	void plant_at_the_border(island_authority::PlantedDefects& r_defects) const {
		const std::pair<const char*, bool island_authority::PlantedDefects::*> defects[] = {
			{ "far_unseen", &island_authority::PlantedDefects::far_unseen },
			{ "middle_ring_unseen", &island_authority::PlantedDefects::middle_ring_unseen },
			{ "last_numbers_starved", &island_authority::PlantedDefects::last_numbers_starved },
			{ "people_untold", &island_authority::PlantedDefects::people_untold },
			{ "silent_cubes_dropped", &island_authority::PlantedDefects::silent_cubes_dropped },
			{ "leaving_unsaid", &island_authority::PlantedDefects::leaving_unsaid },
			{ "near_by_cubes_alone", &island_authority::PlantedDefects::near_by_cubes_alone },
			{ "handed_over_never", &island_authority::PlantedDefects::handed_over_never },
			{ "crossing_forgets_place", &island_authority::PlantedDefects::crossing_forgets_place }
		};
		bool known = plant_border.empty();
		for (std::pair<const char*, bool island_authority::PlantedDefects::*> const& defect : defects) {
			if (plant_border == defect.first) {
				r_defects.*defect.second = true;
				known = true;
			}
		}
		ASSERT(known);
	}

	static Future<Void> run(IslandPlayersWorkload* p_self, Database p_database) {
		island_authority::PlantedDefects& defects = planted_defects();
		defects = island_authority::PlantedDefects{};
		defects.written_player_accepted = p_self->plant_written_player_accepted;
		defects.part_without_sub_index = p_self->plant_part_without_sub_index;
		defects.stale_move_taken = p_self->plant_stale_move_taken;
		defects.avatar_beyond_halo = p_self->plant_avatar_beyond_halo;
		defects.places_not_restored = p_self->plant_places_not_restored;
		bool border = p_self->scenario == "border";
		p_self->plant_at_the_border(defects);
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

		std::vector<std::unique_ptr<Connection>> owned;
		std::vector<Connection*> connections;
		if (border) {
			co_await place_everybody(p_database);
			std::vector<std::pair<uint32_t, uint32_t>> who; // the player, and the island they say HELLO to
			for (Standing const& standing : AT_THE_BORDER) {
				who.push_back({ standing.player, standing.zone });
			}
			who.push_back({ RIGHT, island_authority::ISLAND_ZONE });
			who.push_back({ RIGHT, OTHER_ISLAND });
			who.push_back({ NEWCOMER, island_authority::ISLAND_ZONE });
			for (std::pair<uint32_t, uint32_t> const& one : who) {
				owned.push_back(std::make_unique<Connection>());
				Connection* connection = owned.back().get();
				connection->player = one.first;
				connection->zone = one.second;
				connection->parts = HEAD_ONLY;
				connection->token = std::make_shared<uint64_t>(0);
				connections.push_back(connection);
			}
		}
		// The walker's three connections are one session.
		for (uint32_t player :
		     border ? std::vector<uint32_t>{} : std::vector<uint32_t>{ WALKER, NEAR, FAR, FORGER, WALKER, WALKER }) {
			owned.push_back(std::make_unique<Connection>());
			Connection* connection = owned.back().get();
			connection->player = player;
			connection->parts = player == WALKER ? EVERY_PART : HEAD_ONLY;
			connection->forges = player == FORGER;
			connection->token = connections.size() >= 4 ? connections[0]->token : std::make_shared<uint64_t>(0);
			connections.push_back(connection);
		}
		Future<Void> directory = watch_directory(p_self, p_database, island_authority::ISLAND_ZONE) ||
		                         watch_directory(p_self, p_database, OTHER_ISLAND);
		std::vector<Future<Void>> running;
		for (size_t index = 0; index < (border ? std::size(AT_THE_BORDER) : 4); index++) {
			running.push_back(run_connection(p_self, connections[index]));
		}
		bool passed =
		    border ? co_await play_border(p_self, connections, &running) : co_await play(connections, &running, p_self);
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

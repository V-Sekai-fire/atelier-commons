/*
 * island_relay.cpp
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

// The gate of the island authority's relay. Participants, each driven by a script, speak the public wire
// (NetphysWire.h) to the recruited role over simulated UDP: A grabs a cube and pushes its pose, and the others are
// sent it. A participant reads no row and has no route a person's client lacks. What it knows of the cluster is
// the role's address, which stands in for the directory and is the same for every participant.
//
// What a participant sees is judged by the visibility check: for every tick the island delivered and every
// viewer that was up, the viewer was handed that tick exactly once, after every earlier tick, and what it was
// handed is exactly what the oracle says it sees, at the position the island had at that tick. In this move the
// oracle's set is every cube that somebody holds. Each pose a participant accepts must be one it was handed.
//
// Success, in every scenario: the visibility check finds nothing; B accepts `states_wanted` poses of A's cube;
// no pose is stamped further past its committed tick than the durability window; and the committed sequence is
// the sequence of the committed span.
//   relay           then the role's process is restarted, and B accepts as many again from a role recruited anew.
//   two_holders     then the role's commits are stalled, a second holder takes the lease, and the role's late
//                   commit changes no row.
//   unknown_result  then commits land and report an unknown result, and B accepts as many again.
//   timed_out       then commits land and report that they ran out of time, and B accepts as many again.
// The harness that plays the second holder and reads rows is not a participant.
//
// The options late_joiner, loss, burst and commit_delay_seconds make the run a different situation, in which the
// verdict must be the same. Each option named plant_* plants a defect, and a run with one must fail.

#include "fdbclient/NativeAPI.h"
#include "fdbserver/core/Knobs.h"
#include "fdbserver/core/ServerDBInfo.h"
#include "fdbserver/islandauthority/island_relay.h"
#include "fdbserver/netphys/NetphysFeed.h"
#include "fdbserver/netphys/NetphysKeys.h"
#include "fdbserver/netphys/NetphysLease.h"
#include "fdbserver/netphys/RelEngine.h"
#include "fdbserver/netphys/NetphysWire.h"
#include "fdbserver/tester/workloads.h"
#include "fdbrpc/simulator.h"
#include "flow/ActorCollection.h"
#include "flow/IUDPSocket.h"
#include "flow/Trace.h"

#include "NetphysFlowTxn.h"

#include <cstdint>
#include <cstdio>
#include <map>
#include <memory>
#include <optional>
#include <set>
#include <string>
#include <utility>
#include <vector>

extern "C" {
#include "fz_ca.h"
#include "fz_quic.h"
}
extern "C" void fz_set_fixed_time(int64_t when);

namespace {

using island_authority::CommittedSpan;
using island_authority::CubeSeen;
using island_authority::ISLAND_ZONE;
using island_authority::observations;
using island_authority::planted_defects;
using island_authority::TickDelivery;
using island_authority::TickPositions;

// The names fz knows the two ends by. They are never on the wire.
constexpr uint32_t SERVER_NAME = 0x0a000001;
constexpr uint32_t PARTICIPANT_NAME = 0x0a000002;
constexpr double PUMP_SECONDS = 0.002;
constexpr double CONNECT_SECONDS = 3.0;
// A client that hears no heartbeat of its island for this long treats the authority as gone.
constexpr double SILENCE_SECONDS = 3.0;
constexpr int64_t INTRUDER_POSITION = -777000000;
constexpr uint64_t SECOND_HOLDER = 0x5ec0d401de7;
// The cube A holds and moves for the whole run, and the one it moves and lets go at the start, which is then a
// cube with a pose that nobody holds.
constexpr uint32_t HELD_CUBE = 1;
constexpr uint32_t RELEASED_CUBE = 2;
constexpr int RELEASED_CUBE_PUSHES = 8;
// A cube nobody holds, which B, who is granted nothing, asks to grab.
constexpr uint32_t FREE_CUBE = 3;

uint64_t now_microseconds() {
	return (uint64_t)(now() * 1e6);
}
uint64_t now_milliseconds() {
	return (uint64_t)(now() * 1000.0);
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

// One pose a participant accepted from its feed.
struct Accepted {
	UID role; // the role the session was made with
	std::string viewer; // the address the session came from
	uint64_t epoch = 0; // the newest epoch a heartbeat had told of
	uint64_t stamp = 0;
	int64_t position = 0;
	uint32_t owner = 0;
	uint32_t gid = 0;
};

struct Participant {
	// The script.
	uint32_t player = 0;
	bool moves_cubes = false; // A: move a cube and let it go, then hold the other and move it for good
	bool intrudes = false; // B: push a position for the cube A holds
	bool without_grab = false; // planted: A never grabs the cube it moves
	int pushes_a_tick = 1;
	double loss = 0; // the share of datagrams that never reach it
	double joins_at = 0;

	// The session.
	Reference<IUDPSocket> socket;
	fz_quic* quic = nullptr;
	NetworkAddress server;
	UID role;
	std::string viewer;
	Future<Void> receiver;
	double connected_at = 0;
	double last_heard = 0;
	double retry_at = 0;
	std::vector<std::vector<uint8_t>> arrived;

	// Where the script is.
	int step = 0; // 0 grab the cube to let go, 1 move it, 2 let it go, 3 grab the cube to keep, 4 move it
	bool asked = false; // the request of this step was sent
	bool answered = false; // the request of this step was answered COMMITTED
	int released_cube_pushes = 0;
	bool saw_released_cube = false;
	uint64_t pushed = 0;
	double next_request = 0;
	double next_push = 0;
	double next_intrusion = 0;

	// What it made of its feed. A pose older than the newest it has of a cube is dropped, as a client drops it;
	// when the heartbeat's epoch rises the island has a new holder, and the motion of the old one is forgotten.
	uint64_t epoch_seen = 0;
	std::map<uint32_t, uint64_t> newest_stamp;
	std::vector<Accepted> accepted;
	size_t accepted_of_held_cube = 0;
	uint64_t heartbeats = 0;
	uint64_t intrusions_seen = 0;
	uint64_t past_the_window = 0;
	uint64_t tick_zero = 0;
	uint64_t ungranted_grabs_committed = 0;
	uint64_t sessions = 0;
};

void collect_datagram(void* p_participant, const uint8_t* p_bytes, size_t p_count) {
	Participant* participant = (Participant*)p_participant;
	if (participant->loss > 0 && deterministicRandom()->random01() < participant->loss) {
		return;
	}
	participant->arrived.emplace_back(p_bytes, p_bytes + p_count);
}

struct RowsRead {
	std::string pose;
	uint64_t sequence = 0;
	CommittedSpan span;
	uint64_t lease_owner = 0;
};

// What the visibility check found.
struct VisVerdict {
	uint64_t ticks = 0;
	uint64_t viewer_ticks = 0;
	uint64_t left_out = 0; // a viewer that was up was not handed a tick
	uint64_t twice = 0; // a viewer was handed a tick more than once
	uint64_t stale = 0; // a viewer was handed a tick after a later one
	uint64_t wrong = 0; // what a viewer was handed is not what the oracle says it sees
	uint64_t skipped = 0; // the island's ticks have a gap
	uint64_t unknown = 0; // a participant accepted a pose it was never handed
	uint64_t tick_zero = 0; // a viewer was handed a state with no tick
	uint64_t misses() const { return left_out + twice + stale + wrong + skipped + unknown + tick_zero; }
};

// The oracle of this move: a viewer sees every cube that somebody holds, where the island had it at the tick.
std::vector<CubeSeen> oracle_sees(TickPositions const& p_positions, std::string const&) {
	std::vector<CubeSeen> seen;
	for (CubeSeen const& cube : p_positions.cubes) {
		if (cube.controller != 0) {
			seen.push_back(cube);
		}
	}
	return seen;
}

VisVerdict check_visibility(std::vector<Participant*> const& p_participants) {
	VisVerdict verdict;
	island_authority::Observations const& observed = observations();
	using TickOf = std::pair<uint64_t, uint64_t>; // epoch, tick
	std::map<std::pair<TickOf, std::string>, std::vector<const TickDelivery*>> handed;
	std::map<std::string, TickOf> newest;
	for (TickDelivery const& delivery : observed.deliveries) {
		TickOf at{ delivery.epoch, delivery.tick };
		if (delivery.tick == 0) {
			verdict.tick_zero++;
		}
		handed[{ at, delivery.viewer }].push_back(&delivery);
		std::map<std::string, TickOf>::iterator before = newest.find(delivery.viewer);
		if (before != newest.end() && at < before->second) {
			verdict.stale++;
		}
		if (before == newest.end() || before->second < at) {
			newest[delivery.viewer] = at;
		}
	}
	std::optional<TickOf> last;
	std::set<std::pair<TickOf, std::string>> expected;
	for (TickPositions const& positions : observed.positions) {
		TickOf at{ positions.epoch, positions.tick };
		verdict.ticks++;
		if (last.has_value() && last->first == at.first && at.second != last->second + 1) {
			verdict.skipped++;
		}
		last = at;
		for (std::string const& viewer : positions.viewers) {
			verdict.viewer_ticks++;
			expected.insert({ at, viewer });
			std::map<std::pair<TickOf, std::string>, std::vector<const TickDelivery*>>::iterator found =
			    handed.find({ at, viewer });
			if (found == handed.end()) {
				verdict.left_out++;
				continue;
			}
			if (found->second.size() > 1) {
				verdict.twice++;
			}
			std::vector<CubeSeen> sees = oracle_sees(positions, viewer);
			for (const TickDelivery* delivery : found->second) {
				if (delivery->cubes != sees) {
					verdict.wrong++;
				}
			}
		}
	}
	for (std::pair<const std::pair<TickOf, std::string>, std::vector<const TickDelivery*>> const& entry : handed) {
		if (!expected.contains(entry.first)) {
			verdict.wrong++; // handed to a viewer the island did not count as up, or for a tick it never had
		}
	}
	// What a participant accepted is something it was handed: that tick, that cube, that position.
	for (Participant* participant : p_participants) {
		for (Accepted const& state : participant->accepted) {
			bool was_handed = false;
			uint64_t tick = island_authority::tick_of_stamp(state.stamp);
			// The epoch of a pose is not on the wire, so any epoch's delivery of that tick to this viewer serves.
			for (std::map<std::pair<TickOf, std::string>, std::vector<const TickDelivery*>>::iterator entry =
			         handed.lower_bound({ TickOf{ 0, 0 }, std::string() });
			     entry != handed.end() && !was_handed;
			     ++entry) {
				if (entry->first.first.second != tick || entry->first.second != state.viewer) {
					continue;
				}
				for (const TickDelivery* delivery : entry->second) {
					for (CubeSeen const& cube : delivery->cubes) {
						was_handed = was_handed || (cube.gid == state.gid && cube.position[0] == state.position);
					}
				}
			}
			if (!was_handed) {
				verdict.unknown++;
			}
		}
	}
	return verdict;
}

} // namespace

struct IslandRelayWorkload : TestWorkload {
	static constexpr auto NAME = "IslandRelay";

	std::string scenario;
	int states_wanted;
	double phase_seconds;
	bool late_joiner;
	double loss;
	int burst;
	double commit_delay_seconds;
	std::string plant_miss;
	bool plant_relay_off;
	bool plant_recruitment_off;
	bool plant_unheld_position;
	bool plant_holder_unchecked;
	bool plant_lease_read_removed;
	bool plant_sequence_check_removed;
	bool plant_timeout_is_failure;
	bool plant_grant_check_skipped;

	bool verified = false;
	bool applied_twice_seen = false; // at some reading the committed sequence was not the committed span's
	netphys::SessionLeaves leaves;

	IslandRelayWorkload(WorkloadContext const& p_context) : TestWorkload(p_context) {
		scenario = getOption(options, "scenario"_sr, "relay"_sr).toString();
		states_wanted = getOption(options, "states_wanted"_sr, 64);
		phase_seconds = getOption(options, "phase_seconds"_sr, 120.0);
		late_joiner = getOption(options, "late_joiner"_sr, false);
		loss = getOption(options, "loss"_sr, 0.0);
		burst = getOption(options, "burst"_sr, 1);
		commit_delay_seconds = getOption(options, "commit_delay_seconds"_sr, 0.0);
		plant_miss = getOption(options, "plant_miss"_sr, ""_sr).toString();
		plant_relay_off = getOption(options, "plant_relay_off"_sr, false);
		plant_recruitment_off = getOption(options, "plant_recruitment_off"_sr, false);
		plant_unheld_position = getOption(options, "plant_unheld_position"_sr, false);
		plant_holder_unchecked = getOption(options, "plant_holder_unchecked"_sr, false);
		plant_lease_read_removed = getOption(options, "plant_lease_read_removed"_sr, false);
		plant_sequence_check_removed = getOption(options, "plant_sequence_check_removed"_sr, false);
		plant_timeout_is_failure = getOption(options, "plant_timeout_is_failure"_sr, false);
		plant_grant_check_skipped = getOption(options, "plant_grant_check_skipped"_sr, false);
	}

	Future<Void> start(Database const& p_database) override {
		return clientId == 0 ? run(this, p_database) : Future<Void>(Void());
	}
	Future<bool> check(Database const&) override { return clientId != 0 || verified; }
	void getMetrics(std::vector<PerfMetric>&) override {}

	// The run restarts the role's process itself, at a chosen moment.
	void disableFailureInjectionWorkloads(std::set<std::string>& r_out) const override { r_out.insert("Attrition"); }

	// ---- a participant ----

	static void disconnect(Participant* p_participant) {
		p_participant->receiver.cancel();
		if (p_participant->quic != nullptr) {
			fz_quic_free(p_participant->quic);
			p_participant->quic = nullptr;
		}
		if (p_participant->socket.isValid()) {
			p_participant->socket->close();
			p_participant->socket.clear();
		}
		p_participant->arrived.clear();
		p_participant->answered = false;
		p_participant->asked = false;
		if (p_participant->step == 4) {
			p_participant->step = 3; // a new session asks for its cube again; the hold itself is a row
		}
	}

	static Future<Void> receive_loop(Participant* p_participant, Reference<IUDPSocket> p_socket) {
		std::vector<uint8_t> buffer(IUDPSocket::MAX_PACKET_SIZE);
		for (;;) {
			NetworkAddress sender;
			int count = co_await p_socket->receiveFrom(buffer.data(), buffer.data() + buffer.size(), &sender);
			if (count <= 0 || p_participant->quic == nullptr) {
				continue;
			}
			fz_quic_incoming(p_participant->quic,
			                 buffer.data(),
			                 (size_t)count,
			                 SERVER_NAME,
			                 p_participant->server.port,
			                 PARTICIPANT_NAME,
			                 1,
			                 now_microseconds());
		}
	}

	static Future<Void> open_session(IslandRelayWorkload* p_self,
	                                 Participant* p_participant,
	                                 IslandAuthorityInterface p_role) {
		Reference<IUDPSocket> socket =
		    co_await INetworkConnections::net()->createUDPSocket(g_network->getLocalAddress().isV6());
		p_participant->socket = socket;
		p_participant->viewer = socket->localAddress().toString();
		p_participant->server =
		    NetworkAddress(p_role.address().ip, island_authority::island_edge_port(p_role.address()));
		p_participant->role = p_role.id();
		uint64_t at = now_microseconds();
		// fz builds no engine without a certificate. The role asks a participant for none, so this one is never
		// sent; the root is what a participant needs, to know the server.
		p_participant->quic =
		    fz_quic_new(0, p_self->leaves.clientCertificate, p_self->leaves.clientKey, p_self->leaves.root, at);
		ASSERT(p_participant->quic != nullptr);
		fz_quic_set_datagram_receiver(p_participant->quic, collect_datagram, p_participant);
		fz_quic_connect(p_participant->quic, SERVER_NAME, p_participant->server.port, netphys::SESSION_SERVER_NAME, at);
		p_participant->receiver = receive_loop(p_participant, socket);
		p_participant->connected_at = now();
		p_participant->last_heard = now();
		p_participant->sessions++;
	}

	static void take_arrived(Participant* p_participant) {
		for (std::vector<uint8_t> const& bytes : p_participant->arrived) {
			if (bytes.size() == (size_t)netphys::WIRE_REPLY_BYTES) {
				uint8_t outcome = 0;
				uint32_t gid = 0;
				uint32_t asked = p_participant->step <= 2 ? RELEASED_CUBE : HELD_CUBE;
				if (p_participant->intrudes) {
					if (netphys::decodeReply(bytes.data(), outcome, gid) && gid == FREE_CUBE && outcome == 0) {
						p_participant->ungranted_grabs_committed++;
					}
					continue;
				}
				// A reply names a cube and not the request it answers, so one that comes before this step asked
				// answers an earlier step's request.
				if (netphys::decodeReply(bytes.data(), outcome, gid) && gid == asked && outcome == 0 &&
				    p_participant->asked) {
					p_participant->answered = true;
				}
				continue;
			}
			if (bytes.size() < (size_t)netphys::ENTITY_PACKET_BYTES) {
				continue;
			}
			netphys::IslandHeartbeat heartbeat;
			if (netphys::decodeIslandHeartbeat(bytes.data(), bytes.size(), heartbeat)) {
				p_participant->last_heard = now();
				p_participant->heartbeats++;
				if (heartbeat.epoch > p_participant->epoch_seen) {
					p_participant->epoch_seen = heartbeat.epoch;
					p_participant->newest_stamp.clear();
				}
				continue;
			}
			netphys::EntityPacket packet;
			if (!netphys::decodeEntityPacket(bytes.data(), packet) ||
			    (packet.classOwner >> 24) != netphys::CLASS_PROP) {
				continue;
			}
			if (packet.posUm[0] == INTRUDER_POSITION) {
				p_participant->intrusions_seen++;
			}
			uint64_t committed_tick = 0;
			for (int index = 0; index < 8; index++) {
				committed_tick |= (uint64_t)packet.payload[index] << (8 * index);
			}
			uint64_t tick = island_authority::tick_of_stamp(packet.hlc);
			if (tick == 0) {
				p_participant->tick_zero++;
			}
			if (tick < committed_tick || tick - committed_tick > island_authority::DURABILITY_WINDOW_TICKS) {
				p_participant->past_the_window++;
			}
			std::map<uint32_t, uint64_t>::iterator newest = p_participant->newest_stamp.find(packet.gid);
			if (newest != p_participant->newest_stamp.end() && packet.hlc <= newest->second) {
				continue;
			}
			p_participant->newest_stamp[packet.gid] = packet.hlc;
			p_participant->accepted.push_back(Accepted{ p_participant->role,
			                                            p_participant->viewer,
			                                            p_participant->epoch_seen,
			                                            packet.hlc,
			                                            packet.posUm[0],
			                                            packet.classOwner & 0xffffff,
			                                            packet.gid });
			if (packet.gid == RELEASED_CUBE) {
				p_participant->saw_released_cube = true;
			}
			if (packet.gid == HELD_CUBE) {
				p_participant->accepted_of_held_cube++;
			}
		}
		p_participant->arrived.clear();
	}

	static bool send_request(Participant* p_participant, uint8_t p_action, uint32_t p_gid) {
		double at = now();
		if (at < p_participant->next_request) {
			return false;
		}
		netphys::WireRequest request;
		request.action = p_action;
		request.zone = ISLAND_ZONE;
		request.gid = p_gid;
		request.player = p_participant->player;
		uint8_t bytes[netphys::WIRE_REQUEST_BYTES];
		netphys::encodeRequest(request, bytes);
		fz_quic_send_datagram(p_participant->quic, bytes, sizeof bytes);
		p_participant->asked = true;
		p_participant->answered = false;
		p_participant->next_request = at + 0.5;
		return true;
	}

	static bool send_pose(Participant* p_participant, uint32_t p_gid, int64_t p_position) {
		netphys::EntityPacket packet;
		packet.gid = p_gid;
		packet.classOwner = ((uint32_t)netphys::CLASS_PROP << 24) | p_participant->player;
		packet.subIndex = ISLAND_ZONE;
		packet.posUm[0] = p_position;
		uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
		netphys::encodeEntityPacket(packet, bytes);
		return fz_quic_send_datagram(p_participant->quic, bytes, sizeof bytes) == 0;
	}

	// One datagram a turn: fz holds one outgoing datagram until its connection sends it.
	static void follow_script(Participant* p_participant) {
		double at = now();
		if (p_participant->intrudes) {
			if (send_request(p_participant, netphys::OP_GRAB, FREE_CUBE)) {
				return;
			}
			if (at >= p_participant->next_intrusion && send_pose(p_participant, HELD_CUBE, INTRUDER_POSITION)) {
				p_participant->next_intrusion = at + 0.1;
			}
			return;
		}
		if (!p_participant->moves_cubes) {
			return;
		}
		if (p_participant->without_grab && p_participant->step < 4) {
			p_participant->step = 4;
		}
		switch (p_participant->step) {
		case 0:
		case 3:
			if (p_participant->answered) {
				p_participant->answered = false;
				p_participant->asked = false;
				p_participant->next_request = 0;
				p_participant->step++;
			} else {
				send_request(p_participant, netphys::OP_GRAB, p_participant->step == 0 ? RELEASED_CUBE : HELD_CUBE);
			}
			break;
		case 1:
			// It moves the cube until its own feed shows the cube moved: a push that reached an island at its
			// durability bound moved nothing.
			if (p_participant->released_cube_pushes >= RELEASED_CUBE_PUSHES && p_participant->saw_released_cube) {
				p_participant->step = 2;
			} else if (at >= p_participant->next_push &&
			           send_pose(p_participant, RELEASED_CUBE, 5000 + p_participant->released_cube_pushes)) {
				p_participant->released_cube_pushes++;
				p_participant->next_push = at + island_authority::TICK_SECONDS;
			}
			break;
		case 2:
			if (p_participant->answered) {
				p_participant->answered = false;
				p_participant->asked = false;
				p_participant->next_request = 0;
				p_participant->step = 3;
			} else {
				send_request(p_participant, netphys::OP_RELEASE, RELEASED_CUBE);
			}
			break;
		default:
			if (at >= p_participant->next_push &&
			    send_pose(p_participant, HELD_CUBE, (int64_t)(p_participant->pushed + 1) * 1000)) {
				p_participant->pushed++;
				p_participant->next_push = at + island_authority::TICK_SECONDS / p_participant->pushes_a_tick;
			}
			break;
		}
	}

	static Future<Void> run_participant(IslandRelayWorkload* p_self, Participant* p_participant) {
		uint8_t datagram[1600];
		if (p_participant->joins_at > 0) {
			co_await delay(p_participant->joins_at);
		}
		for (;;) {
			fill_entropy();
			double at = now();
			if (p_participant->quic == nullptr) {
				Optional<IslandAuthorityInterface> role = p_self->dbInfo->get().islandAuthority;
				if (role.present() && at >= p_participant->retry_at) {
					co_await open_session(p_self, p_participant, role.get());
				}
			} else {
				bool up = fz_quic_session(p_participant->quic) == FZ_WT_UP;
				bool gone = fz_quic_state(p_participant->quic) == FZ_QUIC_CLOSED ||
				            (!up && at - p_participant->connected_at > CONNECT_SECONDS) ||
				            (up && at - p_participant->last_heard > SILENCE_SECONDS);
				if (gone) {
					disconnect(p_participant);
					p_participant->retry_at = at + 0.25;
				} else {
					take_arrived(p_participant);
					if (up) {
						follow_script(p_participant);
					}
					for (int sent = 0; sent < 32; sent++) {
						size_t count = 0;
						uint32_t to_ip = 0;
						uint16_t to_port = 0;
						fz_quic_prepare(p_participant->quic,
						                now_microseconds(),
						                datagram,
						                sizeof datagram,
						                &count,
						                &to_ip,
						                &to_port);
						if (count == 0) {
							break;
						}
						co_await p_participant->socket->sendTo(datagram, datagram + count, p_participant->server);
					}
				}
			}
			co_await delay(PUMP_SECONDS);
		}
	}

	// ---- the harness ----

	static Future<RowsRead> read_rows(Database p_database, uint32_t p_gid) {
		Transaction transaction(p_database);
		for (;;) {
			Error failure;
			try {
				RowsRead rows;
				Optional<Value> pose = co_await transaction.get(key_of(island_authority::pose_key(ISLAND_ZONE, p_gid)));
				Optional<Value> sequence =
				    co_await transaction.get(key_of(island_authority::sequence_key(ISLAND_ZONE)));
				Optional<Value> span = co_await transaction.get(key_of(island_authority::span_key(ISLAND_ZONE)));
				Optional<Value> lease = co_await transaction.get(key_of(island_authority::lease_key(ISLAND_ZONE)));
				if (pose.present()) {
					rows.pose = pose.get().toString();
				}
				if (sequence.present()) {
					rows.sequence = netphys::keys::parseU64(sequence.get().toString());
				}
				if (span.present()) {
					rows.span = island_authority::parse_span(span.get().toString()).value_or(CommittedSpan{});
				}
				if (lease.present()) {
					std::optional<netphys::keys::LeaseRecord> record =
					    netphys::keys::parseLease(lease.get().toString());
					rows.lease_owner = record.has_value() ? record->owner : 0;
				}
				co_return rows;
			} catch (Error& error) {
				failure = error;
			}
			co_await transaction.onError(failure);
		}
	}

	static Future<bool> row_present(Database p_database, std::string p_key) {
		Transaction transaction(p_database);
		for (;;) {
			Error failure;
			try {
				Optional<Value> row = co_await transaction.get(key_of(p_key));
				co_return row.present();
			} catch (Error& error) {
				failure = error;
			}
			co_await transaction.onError(failure);
		}
	}

	// What an operator's seeding does: the rows that say who may grab. They are written before any participant
	// starts, by the harness, as tools/seed.cpp writes them for the present program.
	static Future<Void> grant(Database p_database, uint32_t p_player) {
		std::string player = std::to_string(p_player);
		std::string zone = std::to_string(ISLAND_ZONE);
		Transaction transaction(p_database);
		for (;;) {
			Error failure;
			try {
				transaction.set(key_of(netphys::releng::encodeTuple({ "edb", "member", player, zone })), ""_sr);
				transaction.set(key_of(netphys::releng::encodeTuple({ "edbr", "member", zone, player })), ""_sr);
				transaction.set(key_of(netphys::releng::encodeTuple({ "edb", "may_grab", player, "cube" })), ""_sr);
				transaction.set(key_of(netphys::releng::encodeTuple({ "edbr", "may_grab", "cube", player })), ""_sr);
				co_await transaction.commit();
				co_return;
			} catch (Error& error) {
				failure = error;
			}
			co_await transaction.onError(failure);
		}
	}

	// A span applied twice leaves the sequence one past the span's until the holder is fenced by it and another
	// takes the island, so the rows are read all through the run and not only at its end.
	static Future<Void> watch_rows(IslandRelayWorkload* p_self, Database p_database) {
		for (;;) {
			RowsRead rows = co_await read_rows(p_database, HELD_CUBE);
			if (rows.sequence != rows.span.sequence && !p_self->applied_twice_seen) {
				p_self->applied_twice_seen = true;
				std::printf("island_relay %s: sequence %llu, span %llu\n",
				            p_self->scenario.c_str(),
				            (unsigned long long)rows.sequence,
				            (unsigned long long)rows.span.sequence);
			}
			co_await delay(0.05);
		}
	}

	static int64_t position_of(std::string const& p_pose) {
		uint64_t value = 0;
		for (size_t index = 0; index < 8 && index < p_pose.size(); index++) {
			value |= (uint64_t)(uint8_t)p_pose[index] << (8 * index);
		}
		return (int64_t)value;
	}

	static Future<Void> keep_lease(Database p_database, uint64_t p_epoch) {
		for (;;) {
			co_await delay(1.0);
			Transaction transaction(p_database);
			netphys::gate::FlowTxnAdapter adapter{ &transaction };
			co_await netphys::leaseRenew(adapter,
			                             ISLAND_ZONE,
			                             SECOND_HOLDER,
			                             p_epoch,
			                             now_milliseconds(),
			                             island_authority::LEASE_TERM_MILLISECONDS);
		}
	}

	static size_t accepted_from_another(Participant const& p_participant, UID p_first) {
		size_t count = 0;
		for (Accepted const& state : p_participant.accepted) {
			if (state.role != p_first && state.gid == HELD_CUBE) {
				count++;
			}
		}
		return count;
	}

	bool fail(const char* p_reason) {
		std::printf("island_relay %s: FAIL: %s\n", scenario.c_str(), p_reason);
		TraceEvent(SevWarnAlways, "IslandRelayFailed").detail("Scenario", scenario).detail("Reason", p_reason);
		return false;
	}

	static Future<bool> judge(IslandRelayWorkload* p_self,
	                          Database p_database,
	                          std::vector<Participant*> p_participants) {
		Participant* a = p_participants[0];
		Participant* b = p_participants[1];
		Future<Void> watching = watch_rows(p_self, p_database);
		double deadline = now() + 60.0;
		while (!p_self->dbInfo->get().islandAuthority.present()) {
			if (now() > deadline) {
				co_return p_self->fail("no island authority was recruited");
			}
			co_await delay(0.5);
		}

		// Phase 1, in every scenario: B is sent what A pushes.
		deadline = now() + p_self->phase_seconds;
		while (b->accepted_of_held_cube < (size_t)p_self->states_wanted) {
			if (now() > deadline) {
				co_return p_self->fail("B was not sent A's poses");
			}
			co_await delay(0.1);
		}
		UID first_role = b->accepted.back().role;

		if (!p_self->plant_miss.empty()) {
			// A planted miss shows by now. The run is judged here: found, it fails as it must; not found, it passes,
			// and a control that passes fails the gate.
			co_await delay(2.0);
			VisVerdict planted = check_visibility(p_participants);
			uint64_t seen_tick_zero = 0;
			for (Participant* participant : p_participants) {
				seen_tick_zero += participant->tick_zero;
			}
			std::printf("island_relay %s: planted %s: %llu left out, %llu twice, %llu stale, %llu wrong, %llu unknown, "
			            "%llu with tick 0 (%llu seen by participants)\n",
			            p_self->scenario.c_str(),
			            p_self->plant_miss.c_str(),
			            (unsigned long long)planted.left_out,
			            (unsigned long long)planted.twice,
			            (unsigned long long)planted.stale,
			            (unsigned long long)planted.wrong,
			            (unsigned long long)planted.unknown,
			            (unsigned long long)planted.tick_zero,
			            (unsigned long long)seen_tick_zero);
			bool found = (p_self->plant_miss == "viewer_left_out" && planted.left_out > 0) ||
			             (p_self->plant_miss == "tick_twice" && planted.twice > 0) ||
			             (p_self->plant_miss == "stale_after_newer" && planted.stale > 0) ||
			             (p_self->plant_miss == "unheld_cube" && planted.wrong > 0) ||
			             (p_self->plant_miss == "tick_zero" && planted.tick_zero > 0);
			if (found) {
				co_return p_self->fail("the visibility check found the planted miss");
			}
			std::printf("island_relay %s: the planted miss %s was NOT found\n",
			            p_self->scenario.c_str(),
			            p_self->plant_miss.c_str());
			co_return true;
		}

		if (p_self->scenario == "relay") {
			if (p_self->plant_recruitment_off) {
				const_cast<ServerKnobs*>(SERVER_KNOBS)->ISLAND_AUTHORITY_ENABLED = false;
			}
			Optional<IslandAuthorityInterface> role = p_self->dbInfo->get().islandAuthority;
			if (!role.present()) {
				co_return p_self->fail("the role was gone before it was stopped");
			}
			g_simulator->rebootProcess(g_simulator->getProcessByAddress(role.get().address()),
			                           ISimulator::KillType::Reboot);
			deadline = now() + p_self->phase_seconds;
			while (accepted_from_another(*b, first_role) < (size_t)p_self->states_wanted) {
				if (now() > deadline) {
					co_return p_self->fail("B was sent nothing by a role recruited after the restart");
				}
				co_await delay(0.1);
			}
		} else if (p_self->scenario == "two_holders") {
			planted_defects().commits_stalled = true;
			netphys::ClaimResult claim;
			deadline = now() + p_self->phase_seconds;
			for (;;) {
				Transaction transaction(p_database);
				netphys::gate::FlowTxnAdapter adapter{ &transaction };
				claim = co_await netphys::leaseClaim(
				    adapter, ISLAND_ZONE, SECOND_HOLDER, now_milliseconds(), island_authority::LEASE_TERM_MILLISECONDS);
				if (claim.claimed) {
					break;
				}
				if (now() > deadline) {
					planted_defects().commits_stalled = false;
					co_return p_self->fail("the second holder could not take the lease");
				}
				co_await delay(0.5);
			}
			Future<Void> renewing = keep_lease(p_database, claim.epoch);
			RowsRead before = co_await read_rows(p_database, HELD_CUBE);
			int64_t shown = 0;
			for (Accepted const& state : b->accepted) {
				if (state.gid == HELD_CUBE && state.position > shown) {
					shown = state.position;
				}
			}
			Optional<IslandAuthorityInterface> stalled = p_self->dbInfo->get().islandAuthority;
			planted_defects().commits_stalled = false;
			// The role's late commit goes now. Fenced, the role ends and another is recruited.
			deadline = now() + p_self->phase_seconds;
			bool ended = false;
			while (now() < deadline && !ended) {
				Optional<IslandAuthorityInterface> role = p_self->dbInfo->get().islandAuthority;
				ended = !stalled.present() || !role.present() || role.get().id() != stalled.get().id();
				if (!ended) {
					co_await delay(0.25);
				}
			}
			co_await delay(1.0);
			RowsRead after = co_await read_rows(p_database, HELD_CUBE);
			renewing.cancel();
			{
				Transaction transaction(p_database);
				netphys::gate::FlowTxnAdapter adapter{ &transaction };
				co_await netphys::leaseRelease(adapter, ISLAND_ZONE, SECOND_HOLDER, claim.epoch);
			}
			std::printf(
			    "island_relay two_holders: shown %lld, committed %lld before and %lld after; sequence %llu and %llu\n",
			    (long long)shown,
			    (long long)position_of(before.pose),
			    (long long)position_of(after.pose),
			    (unsigned long long)before.sequence,
			    (unsigned long long)after.sequence);
			if (shown <= position_of(before.pose)) {
				co_return p_self->fail(
				    "no motion was ahead of the rows when the lease was taken, so nothing was tried");
			}
			if (after.pose != before.pose || after.sequence != before.sequence ||
			    after.span.sequence != before.span.sequence) {
				co_return p_self->fail("the first holder's late commit changed rows");
			}
			if (after.lease_owner != SECOND_HOLDER) {
				co_return p_self->fail("the second holder lost the lease it was renewing");
			}
			if (!ended) {
				co_return p_self->fail("the fenced role did not end");
			}
		} else if (p_self->scenario == "unknown_result" || p_self->scenario == "timed_out") {
			size_t mark = b->accepted_of_held_cube;
			int& to_inject = p_self->scenario == "timed_out" ? planted_defects().timeouts_to_inject
			                                                 : planted_defects().unknown_results_to_inject;
			to_inject = 3;
			deadline = now() + p_self->phase_seconds;
			while (to_inject > 0 || b->accepted_of_held_cube < mark + (size_t)p_self->states_wanted) {
				if (now() > deadline) {
					co_return p_self->fail("B was not sent A's poses after the commits that landed unreported");
				}
				co_await delay(0.1);
			}
		} else {
			co_return p_self->fail("no such scenario");
		}

		// What holds in every scenario.
		VisVerdict verdict = check_visibility(p_participants);
		std::printf("island_relay %s: vis: %llu ticks, %llu viewer-ticks; %llu left out, %llu twice, %llu stale, "
		            "%llu wrong, %llu skipped, %llu unknown, %llu with tick 0\n",
		            p_self->scenario.c_str(),
		            (unsigned long long)verdict.ticks,
		            (unsigned long long)verdict.viewer_ticks,
		            (unsigned long long)verdict.left_out,
		            (unsigned long long)verdict.twice,
		            (unsigned long long)verdict.stale,
		            (unsigned long long)verdict.wrong,
		            (unsigned long long)verdict.skipped,
		            (unsigned long long)verdict.unknown,
		            (unsigned long long)verdict.tick_zero);
		if (verdict.misses() > 0) {
			co_return p_self->fail(
			    "the visibility check: what a viewer was handed is not what the oracle says it sees");
		}
		if (verdict.viewer_ticks < 2 * (uint64_t)p_self->states_wanted) {
			co_return p_self->fail("the visibility check judged too few ticks to mean anything");
		}
		for (Participant* participant : p_participants) {
			int64_t last = 0;
			UID last_role;
			for (Accepted const& state : participant->accepted) {
				if (state.gid != HELD_CUBE) {
					continue; // the cube A let go was held while it was delivered; the visibility check judges that
				}
				// A role that takes the island shows the cube where the rows have it, which is at or behind where the
				// role before had shown it. Within one role's feed the order is A's.
				if (state.role != last_role) {
					last_role = state.role;
					last = 0;
				}
				if (state.owner != a->player) {
					co_return p_self->fail("a participant accepted a pose that A does not own");
				}
				if (state.position < last) {
					co_return p_self->fail("a participant accepted A's poses out of the order A pushed them");
				}
				last = state.position;
			}
			if (participant->intrusions_seen > 0) {
				co_return p_self->fail("a position pushed by a participant that does not hold the cube was relayed");
			}
			if (participant->tick_zero > 0) {
				co_return p_self->fail("a participant was sent a state with tick 0");
			}
			if (participant->ungranted_grabs_committed > 0) {
				co_return p_self->fail("a participant that is granted nothing grabbed a cube that nobody holds");
			}
			if (participant->past_the_window > 0) {
				co_return p_self->fail("a pose was stamped further past its committed tick than the durability window");
			}
		}
		if (p_self->late_joiner && p_participants.back()->accepted_of_held_cube == 0) {
			co_return p_self->fail("the participant that joined late was sent nothing");
		}
		bool free_cube_held = co_await row_present(p_database, netphys::keys::authKey(9, ISLAND_ZONE, FREE_CUBE));
		if (free_cube_held) {
			co_return p_self->fail("the cube that only an ungranted participant asked for has a holder");
		}
		if (p_self->applied_twice_seen) {
			co_return p_self->fail("the committed sequence is not the committed span's: a span was applied twice");
		}
		for (int reading = 0; reading < 3; reading++) {
			RowsRead rows = co_await read_rows(p_database, HELD_CUBE);
			if (rows.sequence != rows.span.sequence) {
				std::printf("island_relay %s: sequence %llu, span %llu\n",
				            p_self->scenario.c_str(),
				            (unsigned long long)rows.sequence,
				            (unsigned long long)rows.span.sequence);
				co_return p_self->fail("the committed sequence is not the committed span's: a span was applied twice");
			}
			co_await delay(0.2);
		}
		std::printf("island_relay %s: PASS: B accepted %zu poses over %llu sessions; A pushed %llu\n",
		            p_self->scenario.c_str(),
		            b->accepted.size(),
		            (unsigned long long)b->sessions,
		            (unsigned long long)a->pushed);
		co_return true;
	}

	static Future<Void> run(IslandRelayWorkload* p_self, Database p_database) {
		island_authority::PlantedDefects& defects = planted_defects();
		defects = island_authority::PlantedDefects{};
		defects.relay_off = p_self->plant_relay_off;
		defects.holder_unchecked = p_self->plant_holder_unchecked;
		defects.lease_read_removed = p_self->plant_lease_read_removed;
		defects.sequence_check_removed = p_self->plant_sequence_check_removed;
		defects.timeout_is_failure = p_self->plant_timeout_is_failure;
		defects.grant_check_skipped = p_self->plant_grant_check_skipped;
		defects.miss_tick_zero = p_self->plant_miss == "tick_zero";
		defects.commit_delay_seconds = p_self->commit_delay_seconds;
		defects.miss_viewer_left_out = p_self->plant_miss == "viewer_left_out";
		defects.miss_tick_twice = p_self->plant_miss == "tick_twice";
		defects.miss_stale_after_newer = p_self->plant_miss == "stale_after_newer";
		defects.miss_unheld_cube = p_self->plant_miss == "unheld_cube";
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

		std::vector<std::unique_ptr<Participant>> owned;
		std::vector<Participant*> participants;
		for (int index = 0; index < (p_self->late_joiner ? 3 : 2); index++) {
			owned.push_back(std::make_unique<Participant>());
			participants.push_back(owned.back().get());
			owned.back()->player = 101 * (uint32_t)(index + 1);
			owned.back()->loss = p_self->loss;
		}
		participants[0]->moves_cubes = true;
		participants[0]->without_grab = p_self->plant_unheld_position;
		participants[0]->pushes_a_tick = p_self->burst;
		participants[1]->intrudes = true;
		if (p_self->late_joiner) {
			participants[2]->joins_at = 4.0;
		}

		// A is granted the cubes. B and the participant that joins late are granted nothing.
		co_await grant(p_database, participants[0]->player);
		std::vector<Future<Void>> running;
		for (Participant* participant : participants) {
			running.push_back(run_participant(p_self, participant));
		}
		bool passed = co_await judge(p_self, p_database, participants);
		for (size_t index = 0; index < participants.size(); index++) {
			running[index].cancel();
			disconnect(participants[index]);
		}
		// The tester clears the database next and then looks for a key. A role that ends on finding its lease
		// gone would be recruited again and would write a lease, so recruitment stops here.
		const_cast<ServerKnobs*>(SERVER_KNOBS)->ISLAND_AUTHORITY_ENABLED = false;
		planted_defects() = island_authority::PlantedDefects{};
		observations() = island_authority::Observations{};
		TraceEvent("IslandRelayResult")
		    .detail("Scenario", p_self->scenario)
		    .detail("Passed", passed)
		    .detail("Accepted", participants[1]->accepted.size())
		    .detail("Pushed", participants[0]->pushed)
		    .detail("Heartbeats", participants[1]->heartbeats);
		p_self->verified = passed;
	}
};

WorkloadFactory<IslandRelayWorkload> IslandRelayWorkloadFactory(UntrustedMode::False);

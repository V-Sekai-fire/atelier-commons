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
// (NetphysWire.h) over simulated UDP to the instances of the recruited role: in each zone, A grabs a cube and
// pushes its pose, and the others are sent it. A participant reads no row and has no route a person's client
// lacks. What it knows of the cluster is the address of the instance that holds its zone, which the harness
// reads from the lease and the instance's endpoint row, as the directory will; every participant asks the same.
//
// What a participant sees is judged by the visibility check: for every tick an island delivered and every
// viewer that was up, the viewer was handed that tick exactly once, after every earlier tick, and what it was
// handed is exactly what the oracle says it sees, at the position the island had at that tick. The oracle's set
// is every cube of the viewer's island that somebody holds. Each pose a participant accepts must be one it was
// handed, and no tick is delivered by an instance after another has taken its island.
//
// Success, in every scenario: the visibility check finds nothing; in each zone B accepts `states_wanted` poses
// of A's cube; no pose is stamped further past its committed tick than the durability window; each zone's
// committed sequence is the sequence of its committed span; and a zone's rows hold only its own cube's poses.
//   relay           then the process of zone 0's holder is restarted, and B accepts as many again from another.
//   two_holders     then the holder's commits are stalled, the harness takes the lease as a second holder, and
//                   the first one's late commit changes no row.
//   unknown_result  then commits land and report an unknown result, and B accepts as many again.
//   timed_out       then commits land and report that they ran out of time, and B accepts as many again.
//   two_zones       then a participant that names zone 1 to zone 0's holder is refused.
//   contend         then the holder's commits are stalled and another instance takes its island.
//   kill_each       then zone 0's holder is restarted, then zone 1's, then both, each while the other delivers.
// The harness that plays a second holder, reads rows and restarts processes is not a participant.
//
// The options zones, late_joiner, loss, burst and commit_delay_seconds make the run a different situation, in
// which the verdict must be the same. Each option named plant_* plants a defect, and a run with one must fail.

#include "fdbclient/NativeAPI.h"
#include "fdbserver/core/Knobs.h"
#include "fdbserver/core/ServerDBInfo.h"
#include "fdbserver/islandauthority/featuring.h"
#include "fdbserver/islandauthority/island_commands.h"
#include "fdbserver/islandauthority/island_relay.h"
#include "fdbserver/islandauthority/party_schedule.h"
#include "fdbserver/netphys/NetphysFeed.h"
#include "fdbserver/netphys/NetphysKeys.h"
#include "fdbserver/netphys/NetphysLease.h"
#include "fdbserver/netphys/NetphysVisCheck.h"
#include "fdbserver/netphys/NetphysWire.h"
#include "fdbserver/netphys/RelEngine.h"
#include "fdbserver/tester/workloads.h"
#include "fdbrpc/SimulatorProcessInfo.h"
#include "fdbrpc/simulator.h"
#include "flow/ActorCollection.h"
#include "flow/IUDPSocket.h"
#include "flow/Trace.h"

#include "contrib/fz/src/casync/casync_index.h"

#include "NetphysFlowTxn.h"

#include <cmath>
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
using island_authority::ISLAND_ZONE_COUNT;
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
// How long after an island has a new holder a state of the old one may still be on its way.
constexpr double HANDOVER_SECONDS = 1.0;
constexpr int64_t INTRUDER_POSITION = -777000000;
constexpr uint64_t SECOND_HOLDER = 0x5ec0d401de7;
// The cube A holds and moves for the whole run, and the one it moves and lets go at the start, which is then a
// cube with a pose that nobody holds.
constexpr uint32_t HELD_CUBE = 1;
constexpr uint32_t RELEASED_CUBE = 2;
constexpr int RELEASED_CUBE_PUSHES = 8;
// A cube nobody holds, which the intruder asks for under another's player number.
constexpr uint32_t IMPERSONATED_CUBE = 4;
// The answer DENIED, as the authority numbers its answers.
constexpr uint8_t ANSWER_DENIED = 1;
// A request with an identity is answered within this, or its session ends, while its island can answer: an action
// ahead of it and its own, each with its settling (2 s and 2 s), and the client's longest wait before it asks again.
constexpr double ANSWERED_WITHIN_SECONDS = 9.0;
// How long the run watches an island whose database is slower than a span commit's timeout.
constexpr double STALL_SECONDS = 30.0;
// A tick timer that fires late delivers its tick late: what a delivered tick may add to the age of its renewal.
constexpr int RENEWAL_SLACK_MILLISECONDS = 100;
constexpr double RENEWAL_AGE_MOST_MILLISECONDS = island_authority::LEASE_TERM_MILLISECONDS -
                                                 island_authority::LEASE_MARGIN_MILLISECONDS +
                                                 RENEWAL_SLACK_MILLISECONDS;
// A cube nobody holds, which B, who is granted nothing, asks to grab.
constexpr uint32_t FREE_CUBE = 3;
// The party in a test: the seed of its schedule, and a period of three seconds in place of a minute, so that a
// run sees it move several times.
constexpr uint64_t PARTY_SEED = 0x5eed0000c0ffee01ull;
constexpr uint64_t PARTY_TEST_EVERY_TICKS = 96;
// A's positions are a count of pushes in millimetres, with its zone in the micrometres: a pose says whose it is.
constexpr int64_t POSITION_STEP = 1000;
// A walking pace, as the load client's travel speed is: 5 m a second.
constexpr double WALK_MICROMETRES_A_SECOND = 5e6;
// Where a zone's participants stand when the script does not say: a kilometre along x for each zone, so that
// no cube of one island is within the halo of a viewer of another, and each island is judged by what it has.
constexpr int64_t ZONE_APART = 1000000000;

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

// A work for a test: 200 000 bytes that depend on one number, which is several chunks.
std::vector<uint8_t> work_of(uint8_t p_which) {
	std::vector<uint8_t> work(200000);
	uint32_t state = 0x9e3779b9u * (p_which + 1u);
	for (uint8_t& byte : work) {
		state = state * 1664525u + 1013904223u;
		byte = (uint8_t)(state >> 24);
	}
	return work;
}

// The content address of a work, as the content format fixes it: the work is cut into chunks by casync's
// chunker, each chunk is named by its SHA-512/256 digest, the chunks' names and sizes make the casync index, and
// the address is the SHA-512/256 digest of that index.
std::array<uint8_t, island_authority::CONTENT_ADDRESS_BYTES> content_address(std::vector<uint8_t> const& p_work) {
	std::vector<fabric::casync::CaibxChunk> chunks;
	for (fabric::casync::Span const& span : fabric::casync::chunk_spans(p_work)) {
		fabric::casync::CaibxChunk chunk;
		chunk.id = fabric::casync::sha512_256(p_work.data() + span.start, span.size);
		chunk.start = span.start;
		chunk.size = span.size;
		chunks.push_back(chunk);
	}
	fabric::casync::Bytes index = fabric::casync::write_caibx(chunks);
	return fabric::casync::sha512_256(index.data(), index.size());
}

Key key_of(std::string const& p_bytes) {
	return Key(StringRef((const uint8_t*)p_bytes.data(), p_bytes.size()));
}

// One pose a participant accepted from its feed.
struct Accepted {
	double at = 0;
	uint64_t owner = 0; // the instance its session's newest heartbeat named
	uint64_t epoch = 0;
	std::string viewer; // the address the session came from
	uint64_t stamp = 0;
	int64_t position = 0;
	uint32_t player = 0;
	uint32_t gid = 0;
};

struct Participant {
	// The script.
	uint32_t player = 0;
	uint32_t zone = 0; // the zone it names in what it sends
	uint32_t asks_directory_for = 0; // the zone whose holder it connects to; the same, but for the one that errs
	bool moves_cubes = false; // A: move a cube and let it go, then hold the other and move it for good
	bool intrudes = false; // B: push a position for the cube A holds, and ask for a cube it is not granted
	bool only_asks = false; // the one that names another zone: it asks to grab, and pushes
	bool without_grab = false; // planted: A never grabs the cube it moves
	uint32_t held_cube = HELD_CUBE; // the cube it holds and moves for good
	uint32_t released_cube = RELEASED_CUBE; // the cube it moves and lets go first
	bool releases_first = true;
	// Where it carries its cube, when it does not just count its pushes: from one place to another along x at
	// a walking pace, once, or there and back for good.
	bool walks = false;
	int64_t walks_from = 0;
	int64_t walks_to = 0;
	bool walks_back = false;
	double walk_started = 0;
	// The build it asks for, when it asks for one: a thing placed under a circle, crediting a creator name.
	uint32_t build_gid = 0; // 0: it builds nothing
	uint32_t build_circle = 0;
	uint32_t build_creator = 0;
	// The content address of the work it builds: the SHA-512/256 digest of the work's casync index.
	std::array<uint8_t, island_authority::CONTENT_ADDRESS_BYTES> build_content = {};
	int64_t build_position = 0;
	const bool* build_after = nullptr; // it waits for this to be true
	int build_answer = -1; // the authority's answer once it is COMMITTED or DENIED
	double next_build = 0;
	int pushes_a_tick = 1;
	double loss = 0; // the share of datagrams that never reach it
	double joins_at = 0;

	// The session.
	Reference<IUDPSocket> socket;
	fz_quic* quic = nullptr;
	NetworkAddress server;
	std::string viewer;
	Future<Void> receiver;
	double connected_at = 0;
	double last_heard = 0;
	uint64_t tick_heard = 0; // the island tick of the newest heartbeat
	double retry_at = 0;
	bool heard = false; // a heartbeat has come on this session, so its states can be told from an older holder's
	bool misdirected = false; // the instance it reached beats for another zone: the directory was behind
	std::vector<std::vector<uint8_t>> arrived;

	// Where the script is.
	int step = 0; // 0 grab the cube to let go, 1 move it, 2 let it go, 3 grab the cube to keep, 4 move it
	bool asked = false; // the request of this step was sent
	bool answered = false; // and was answered COMMITTED
	int released_cube_pushes = 0;
	bool saw_released_cube = false;
	uint64_t pushed = 0;
	double next_request = 0;
	double next_push = 0;
	double next_intrusion = 0;

	// What it made of its feed. A pose older than the newest it has of a cube is dropped, as a client drops it;
	// when the heartbeat's epoch rises the island has a new holder, and the motion of the old one is forgotten.
	uint64_t owner_heard = 0;
	uint64_t epoch_seen = 0;
	std::map<uint32_t, uint64_t> newest_stamp;
	std::vector<Accepted> accepted;
	size_t accepted_of_held_cube = 0;
	uint64_t heartbeats = 0;
	uint64_t intrusions_seen = 0;
	uint64_t past_the_window = 0;
	uint64_t tick_zero = 0;
	uint64_t other_zone_states = 0;
	uint64_t grabs_committed = 0; // answers COMMITTED to a participant that should get none
	uint64_t refused = 0; // answers that were not COMMITTED
	// The Like it is giving, one at a time, and the authority's answer once it is COMMITTED or DENIED.
	std::optional<island_authority::LikeCommand> like_asked;
	int like_answer = -1;
	double like_answered_at = 0;
	double next_like = 0;
	// The overlay it is asking to enter, one asking at a time, and the answer once it is COMMITTED or DENIED.
	std::optional<island_authority::EnterCommand> enter_asked;
	int enter_answer = -1;
	double next_enter = 0;
	uint32_t enters_asked = 0;
	// A request carries an identity, the same when it is sent again, and an answer is taken only when it repeats
	// the identity of the request this step sent. The intruder sends none, as a client of before does.
	bool identifies = true;
	uint32_t request_identity = 0;
	// How long it waits before it asks again, as the client does (client/cube_sandbox/round_trip.gd): what answers
	// take, smoothed, and four deviations, from 100 ms to 1 s, half a second before any answer was timed, and
	// doubled at each further asking until one is committed. Only a request sent once is a sample.
	double answers_take = 0;
	double answers_deviate = 0;
	int askings = 0; // since one was committed
	int sent_of_this = 0; // of the request it is waiting on
	double first_sent = 0;
	double waits_since = 0; // the wait for an answer counts from here: the first sending, or the end of a stall
	double longest_unanswered = 0;
	uint64_t requests_answered = 0;
	uint32_t grab_identity = 0; // of the grab of the cube it lets go
	uint8_t asked_action = 0;
	bool grab_sent_again = false; // in the step that lets the cube go
	const bool* requests_paused = nullptr; // an intruder asks for nothing while this is true
	bool released_again = false; // it has asked a second time, as a new request, to let go the cube it let go
	// The session: a connection says HELLO and is welcomed before it does anything else, and says HELLO with its
	// token on a later connection to go on with the same session.
	bool welcomed = false;
	uint64_t token = 0;
	double next_hello = 0;
	uint64_t served_by_another_zone = 0; // heartbeats of a zone it did not ask for, on a connection that was welcomed
	struct Redirected {
		double at = 0;
		island_authority::Redirect redirect;
	};
	std::vector<Redirected> redirects;
	Optional<NetworkAddress> redirected_to;
	// Its session ended in the middle of its script, and a new one started with its identities from 1 again.
	bool parts_before_keeping = true;
	bool parting = false;
	bool parted = false;
	std::vector<uint64_t> ended_tokens;
	size_t ended_read = 0;
	// The grab of the cube it keeps, acknowledged: when, to be held against the rows.
	std::vector<double> keeps_acknowledged;
	size_t keeps_read = 0;
	// A request answered as not done: when to look at the rows for it, and for which cube.
	std::vector<std::pair<double, uint32_t>> conflicts;
	size_t conflicts_read = 0;
	double conflict_pause = 0;
	// The intruder also asks for a free cube under the mover's player number.
	uint32_t impersonates = 0;
	bool impersonated_last = false;
	uint64_t impersonations_committed = 0;
	uint64_t free_releases_refused = 0;
	struct Acknowledged {
		std::string viewer;
		uint32_t gid = 0;
		uint8_t action = 0;
		bool identified = false;
		uint32_t identity = 0;
	};
	std::vector<Acknowledged> acknowledged;
	uint64_t answers_of_earlier_requests = 0; // COMMITTED, for this step's cube, and not this step's request
	std::vector<std::pair<double, uint32_t>> releases_acknowledged; // when, and of which cube
	size_t releases_read = 0;
	uint64_t sessions = 0;
	// The party as it was announced to this participant: each period once, when it is first heard.
	struct PartyHeard {
		double at = 0;
		uint64_t island_tick = 0; // the tick of the newest heartbeat heard then
		island_authority::PartyAnnouncement party;
	};
	std::vector<PartyHeard> parties;
	uint64_t party_went_back = 0; // a period more than one before the newest it had heard
	uint64_t party_changed = 0; // a period it had heard, at another point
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
	uint64_t lease_epoch = 0;
};

// Who the rows said held a zone, and since when the harness has known.
struct Holder {
	double since = 0;
	uint64_t owner = 0;
	uint64_t epoch = 0;
	Optional<NetworkAddress> edge;
};

// What the visibility check found.
struct VisVerdict {
	uint64_t ticks = 0;
	uint64_t viewer_ticks = 0;
	uint64_t left_out = 0; // a viewer that was up was not handed a tick
	uint64_t twice = 0; // a viewer was handed a tick more than once
	uint64_t stale = 0; // a viewer was handed a tick after a later one
	uint64_t wrong = 0; // a viewer was handed a cube of its island that it does not see, or a wrong position
	uint64_t peer_left_out = 0; // a viewer was not handed a cube of its own island that it sees
	uint64_t kept_beyond = 0; // a viewer was handed a held cube of its island that is past where it sees
	uint64_t across = 0; // a viewer was not handed a cube of another island that it sees
	uint64_t skipped = 0; // an island's ticks have a gap
	uint64_t unknown = 0; // a participant accepted a pose it was never handed
	uint64_t tick_zero = 0; // a viewer was handed a state with no tick
	uint64_t usurped = 0; // an instance delivered a tick after another had taken its island
	uint64_t resumed_wrong = 0; // a holder did not go on from the tick the rows had
	// How far the oracle was put to work: viewer-ticks in which it hid a held cube of the viewer's island, and
	// in which it kept one between 50 m and 52 m that the viewer had seen.
	uint64_t hid = 0;
	uint64_t kept_in_band = 0;
	// Every miss but the one at an island's boundary.
	uint64_t misses_within() const {
		return left_out + twice + stale + wrong + peer_left_out + kept_beyond + skipped + unknown + tick_zero +
		       usurped + resumed_wrong;
	}
	uint64_t misses() const { return misses_within() + across; }
};

// zone, epoch, tick
struct TickOf {
	uint32_t zone = 0;
	uint64_t epoch = 0;
	uint64_t tick = 0;
	auto operator<=>(TickOf const&) const = default;
};

netphys::vischeck::Point point_of(CubeSeen const& p_cube) {
	return netphys::vischeck::Point{ p_cube.position[0], p_cube.position[1], p_cube.position[2] };
}

// The oracle. The world is every island's cubes, each where its island had it at its newest tick. A viewer
// stands at the cube with the lowest gid that its player controls, and sees every held cube of the world within
// halo 0 of there by world-space distance (NetphysVisCheck.h: in at 50 m, kept to 52 m once seen), whichever
// island holds it. A viewer whose player controls no cube stands nowhere and sees the held cubes of its own
// island. `r_seen` is what the oracle said this viewer saw at its island's tick before, by zone and gid.
struct OracleSees {
	std::vector<CubeSeen> own; // of the viewer's island, by gid
	uint64_t across = 0; // of other islands
	uint64_t hid = 0;
	uint64_t kept_in_band = 0;
};
OracleSees oracle_sees(TickPositions const& p_island,
                       std::map<uint32_t, const TickPositions*> const& p_world,
                       uint32_t p_player,
                       std::set<std::pair<uint32_t, uint32_t>>& r_seen) {
	OracleSees sees;
	std::optional<netphys::vischeck::Point> stands;
	if (p_player != 0) {
		for (CubeSeen const& cube : p_island.cubes) {
			if (cube.controller == p_player) {
				stands = point_of(cube);
				break;
			}
		}
	}
	std::set<std::pair<uint32_t, uint32_t>> now_seen;
	for (std::pair<const uint32_t, const TickPositions*> const& island : p_world) {
		bool own = island.first == p_island.zone;
		for (CubeSeen const& cube : (own ? p_island : *island.second).cubes) {
			if (cube.controller == 0 && !cube.built) {
				continue;
			}
			bool seen = own;
			if (stands.has_value()) {
				bool before = r_seen.contains({ island.first, cube.gid });
				netphys::vischeck::Peer peer{ cube.gid, point_of(cube), 0, before };
				seen = netphys::vischeck::sees(*stands, peer, 0);
				if (seen && !netphys::vischeck::withinUm(*stands, peer.point, netphys::vischeck::HALO0_ENTER_UM)) {
					sees.kept_in_band++;
				}
			}
			if (!seen) {
				sees.hid += own ? 1 : 0;
				continue;
			}
			now_seen.insert({ island.first, cube.gid });
			if (own) {
				sees.own.push_back(cube);
			} else {
				sees.across++;
			}
		}
	}
	r_seen = now_seen;
	return sees;
}

VisVerdict check_visibility(std::vector<Participant*> const& p_participants,
                            std::vector<std::vector<Holder>> const& p_holders) {
	VisVerdict verdict;
	island_authority::Observations const& observed = observations();
	using Handed = std::map<std::pair<TickOf, std::string>, std::vector<const TickDelivery*>>;
	Handed handed;
	std::map<std::string, TickOf> newest;
	for (TickDelivery const& delivery : observed.deliveries) {
		TickOf at{ delivery.zone, delivery.epoch, delivery.tick };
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
	std::map<uint32_t, TickOf> last;
	std::map<uint32_t, const TickPositions*> world; // each island's newest tick, in the order the ticks were delivered
	// What the oracle said each viewer of an island saw at that island's tick before, under the same holder. A
	// viewer that was not up at that tick, and every viewer of a new holder, had seen nothing.
	std::map<uint32_t, std::map<std::string, std::set<std::pair<uint32_t, uint32_t>>>> seen_before;
	std::map<uint32_t, uint64_t> seen_under;
	std::set<std::pair<TickOf, std::string>> expected;
	for (TickPositions const& positions : observed.positions) {
		TickOf at{ positions.zone, positions.epoch, positions.tick };
		verdict.ticks++;
		std::map<uint32_t, TickOf>::iterator before = last.find(positions.zone);
		if (before != last.end()) {
			if (before->second.epoch == at.epoch && at.tick != before->second.tick + 1) {
				verdict.skipped++;
			}
			// A holder goes on from the last tick the rows have, which is at most the durability window behind
			// the last tick the holder before it delivered.
			if (before->second.epoch < at.epoch &&
			    (at.tick > before->second.tick + 1 ||
			     at.tick + island_authority::DURABILITY_WINDOW_TICKS < before->second.tick)) {
				verdict.resumed_wrong++;
			}
		}
		last[positions.zone] = at;
		world[positions.zone] = &positions;
		// The island had another holder by the rows for longer than a state takes to arrive.
		if (positions.zone < p_holders.size()) {
			for (Holder const& holder : p_holders[positions.zone]) {
				if (holder.epoch > positions.epoch && holder.owner != positions.owner &&
				    positions.at > holder.since + HANDOVER_SECONDS) {
					verdict.usurped++;
					break;
				}
			}
		}
		if (seen_under[positions.zone] != positions.owner) {
			seen_under[positions.zone] = positions.owner;
			seen_before[positions.zone].clear();
		}
		std::map<std::string, std::set<std::pair<uint32_t, uint32_t>>> seen_now;
		for (size_t index = 0; index < positions.viewers.size(); index++) {
			std::string const& viewer = positions.viewers[index];
			uint32_t player = index < positions.viewer_players.size() ? positions.viewer_players[index] : 0;
			verdict.viewer_ticks++;
			expected.insert({ at, viewer });
			std::set<std::pair<uint32_t, uint32_t>> seen = seen_before[positions.zone][viewer];
			OracleSees sees = oracle_sees(positions, world, player, seen);
			seen_now[viewer] = seen;
			verdict.across += sees.across;
			verdict.hid += sees.hid;
			verdict.kept_in_band += sees.kept_in_band;
			Handed::iterator found = handed.find({ at, viewer });
			if (found == handed.end()) {
				verdict.left_out++;
				continue;
			}
			if (found->second.size() > 1) {
				verdict.twice++;
			}
			for (const TickDelivery* delivery : found->second) {
				if (delivery->cubes == sees.own) {
					continue;
				}
				// Which way it is wrong: a cube it sees is missing, a held cube it does not see is there, or
				// something else is (a cube nobody holds, a position the island did not have).
				bool told = false;
				for (CubeSeen const& cube : sees.own) {
					bool there = false;
					for (CubeSeen const& given : delivery->cubes) {
						there = there || given == cube;
					}
					if (!there) {
						verdict.peer_left_out++;
						told = true;
					}
				}
				for (CubeSeen const& given : delivery->cubes) {
					bool seen_cube = false;
					bool held = false;
					for (CubeSeen const& cube : sees.own) {
						seen_cube = seen_cube || given == cube;
					}
					for (CubeSeen const& cube : positions.cubes) {
						held = held || (given == cube && (cube.controller != 0 || cube.built));
					}
					if (!seen_cube && held) {
						verdict.kept_beyond++;
						told = true;
					} else if (!seen_cube) {
						verdict.wrong++;
						told = true;
					}
				}
				if (!told) {
					verdict.wrong++;
				}
			}
		}
		seen_before[positions.zone] = seen_now;
	}
	for (Handed::value_type const& entry : handed) {
		if (!expected.contains(entry.first)) {
			verdict.wrong++; // handed to a viewer the island did not count as up, or for a tick it never had
		}
	}
	// What a participant accepted is something it was handed: that zone, that tick, that cube, that position.
	// The epoch of a pose is not on the wire, so any epoch's delivery of that tick to this viewer serves.
	std::map<std::pair<std::string, uint64_t>, std::vector<const TickDelivery*>> by_viewer_tick;
	for (TickDelivery const& delivery : observed.deliveries) {
		by_viewer_tick[{ delivery.viewer, delivery.tick }].push_back(&delivery);
	}
	for (Participant* participant : p_participants) {
		for (Accepted const& state : participant->accepted) {
			bool was_handed = false;
			std::map<std::pair<std::string, uint64_t>, std::vector<const TickDelivery*>>::iterator found =
			    by_viewer_tick.find({ state.viewer, island_authority::tick_of_stamp(state.stamp) });
			if (found != by_viewer_tick.end()) {
				for (const TickDelivery* delivery : found->second) {
					for (CubeSeen const& cube : delivery->cubes) {
						was_handed = was_handed || (delivery->zone == participant->asks_directory_for &&
						                            cube.gid == state.gid && cube.position[0] == state.position);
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
	int zones;
	int states_wanted;
	double phase_seconds;
	bool late_joiner;
	double loss;
	int burst;
	double commit_delay_seconds;
	int span_commit_timeout_ms;
	std::string plant_miss;
	bool plant_relay_off;
	bool plant_recruitment_off;
	bool plant_unheld_position;
	bool plant_holder_unchecked;
	bool plant_lease_read_removed;
	bool plant_sequence_check_removed;
	bool plant_timeout_is_failure;
	bool plant_grant_check_skipped;
	bool plant_relay_without_lease;
	bool plant_span_held_past_bound;
	bool wants_spans_waited;
	bool spans_sent_at_once;
	bool plant_release_without_pose;
	bool plant_quiet_late;
	bool plant_replies_unidentified;
	bool plant_free_release_refused;
	bool commit_delay_within_timeout;
	bool expect_stall;
	bool requests_paused = false; // the intruders ask for nothing for a while
	bool plant_wrong_zone_served;
	bool plant_identity_not_scoped;
	bool plant_written_player_accepted;
	bool plant_refusal_not_written;
	int actions_to_land_late;
	int actions_to_hold;
	bool plant_conflict_unsettled;
	bool held_is_quiet;
	uint64_t keeps_not_in_rows = 0; // a grab was acknowledged and the rows did not have the cube under its player
	uint64_t landed_after_refusal = 0; // a request was answered as not done and the rows then had it
	uint64_t rows_left_after_bye = 0; // a session ended and a row of it was still there
	bool stall_may_last;
	// A release that was acknowledged, and the cube's committed pose as it was read then.
	struct ReleaseRow {
		uint32_t zone = 0;
		uint32_t gid = 0;
		double acknowledged_at = 0;
		bool present = false;
		int64_t position[3] = { 0, 0, 0 };
		bool still_held = false; // the rows had the cube under the one who let it go
	};
	std::vector<ReleaseRow> release_rows;
	bool plant_build_before_commit;
	bool plant_like_counted_twice;
	bool plant_overlay_grant_unchecked;
	bool plant_like_before_commit;
	bool plant_circle_owner_unchecked;
	bool plant_work_circle_unchecked;
	bool plant_party_off_schedule;
	bool plant_party_restarts;
	bool first_build_committed = false;

	bool verified = false;
	bool applied_twice_seen = false; // at some reading a zone's committed sequence was not its committed span's
	netphys::SessionLeaves leaves;
	// The directory's stand-in: for each zone, every holder the rows have named, the newest last.
	std::vector<std::vector<Holder>> holders;

	IslandRelayWorkload(WorkloadContext const& p_context) : TestWorkload(p_context) {
		scenario = getOption(options, "scenario"_sr, "relay"_sr).toString();
		zones = getOption(options, "zones"_sr, 1);
		states_wanted = getOption(options, "states_wanted"_sr, 64);
		phase_seconds = getOption(options, "phase_seconds"_sr, 120.0);
		late_joiner = getOption(options, "late_joiner"_sr, false);
		loss = getOption(options, "loss"_sr, 0.0);
		burst = getOption(options, "burst"_sr, 1);
		commit_delay_seconds = getOption(options, "commit_delay_seconds"_sr, 0.0);
		span_commit_timeout_ms = getOption(options, "span_commit_timeout_ms"_sr, 0);
		plant_miss = getOption(options, "plant_miss"_sr, ""_sr).toString();
		plant_relay_off = getOption(options, "plant_relay_off"_sr, false);
		plant_recruitment_off = getOption(options, "plant_recruitment_off"_sr, false);
		plant_unheld_position = getOption(options, "plant_unheld_position"_sr, false);
		plant_holder_unchecked = getOption(options, "plant_holder_unchecked"_sr, false);
		plant_lease_read_removed = getOption(options, "plant_lease_read_removed"_sr, false);
		plant_sequence_check_removed = getOption(options, "plant_sequence_check_removed"_sr, false);
		plant_timeout_is_failure = getOption(options, "plant_timeout_is_failure"_sr, false);
		plant_grant_check_skipped = getOption(options, "plant_grant_check_skipped"_sr, false);
		plant_relay_without_lease = getOption(options, "plant_relay_without_lease"_sr, false);
		plant_span_held_past_bound = getOption(options, "plant_span_held_past_bound"_sr, false);
		wants_spans_waited = getOption(options, "wants_spans_waited"_sr, false);
		spans_sent_at_once = getOption(options, "spans_sent_at_once"_sr, false);
		plant_release_without_pose = getOption(options, "plant_release_without_pose"_sr, false);
		plant_quiet_late = getOption(options, "plant_quiet_late"_sr, false);
		plant_replies_unidentified = getOption(options, "plant_replies_unidentified"_sr, false);
		plant_free_release_refused = getOption(options, "plant_free_release_refused"_sr, false);
		commit_delay_within_timeout = getOption(options, "commit_delay_within_timeout"_sr, false);
		expect_stall = getOption(options, "expect_stall"_sr, false);
		plant_wrong_zone_served = getOption(options, "plant_wrong_zone_served"_sr, false);
		plant_identity_not_scoped = getOption(options, "plant_identity_not_scoped"_sr, false);
		plant_written_player_accepted = getOption(options, "plant_written_player_accepted"_sr, false);
		plant_refusal_not_written = getOption(options, "plant_refusal_not_written"_sr, false);
		actions_to_land_late = getOption(options, "actions_to_land_late"_sr, 0);
		actions_to_hold = getOption(options, "actions_to_hold"_sr, 0);
		held_is_quiet = getOption(options, "held_is_quiet"_sr, false);
		plant_conflict_unsettled = getOption(options, "plant_conflict_unsettled"_sr, false);
		stall_may_last = getOption(options, "stall_may_last"_sr, false);
		plant_build_before_commit = getOption(options, "plant_build_before_commit"_sr, false);
		plant_like_counted_twice = getOption(options, "plant_like_counted_twice"_sr, false);
		plant_overlay_grant_unchecked = getOption(options, "plant_overlay_grant_unchecked"_sr, false);
		plant_like_before_commit = getOption(options, "plant_like_before_commit"_sr, false);
		plant_circle_owner_unchecked = getOption(options, "plant_circle_owner_unchecked"_sr, false);
		plant_work_circle_unchecked = getOption(options, "plant_work_circle_unchecked"_sr, false);
		plant_party_off_schedule = getOption(options, "plant_party_off_schedule"_sr, false);
		plant_party_restarts = getOption(options, "plant_party_restarts"_sr, false);
		holders.resize(ISLAND_ZONE_COUNT);
	}

	Future<Void> start(Database const& p_database) override {
		return clientId == 0 ? run(this, p_database) : Future<Void>(Void());
	}
	Future<bool> check(Database const&) override { return clientId != 0 || verified; }
	void getMetrics(std::vector<PerfMetric>&) override {}

	// The run restarts the holders' processes itself, at chosen moments.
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

	static Future<Void> open_session(IslandRelayWorkload* p_self, Participant* p_participant, NetworkAddress p_edge) {
		Reference<IUDPSocket> socket =
		    co_await INetworkConnections::net()->createUDPSocket(g_network->getLocalAddress().isV6());
		p_participant->socket = socket;
		p_participant->viewer = socket->localAddress().toString();
		p_participant->server = p_edge;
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
		p_participant->heard = false;
		p_participant->misdirected = false;
		p_participant->welcomed = false;
		p_participant->next_hello = 0;
	}

	static void take_arrived(Participant* p_participant) {
		for (std::vector<uint8_t> const& bytes : p_participant->arrived) {
			island_authority::SessionCommand welcome;
			if (island_authority::decode_session(
			        bytes.data(), bytes.size(), island_authority::COMMAND_WELCOME, welcome)) {
				if (welcome.token == 0) {
					// The session is ended: a new one starts, and its identities start again.
					if (p_participant->parting) {
						p_participant->ended_tokens.push_back(p_participant->token);
						p_participant->parting = false;
						p_participant->parted = true;
						p_participant->request_identity = 0;
						p_participant->grab_identity = 0;
						p_participant->asked = false;
					}
					p_participant->token = 0;
					p_participant->welcomed = false;
				} else if (!p_participant->parting) {
					p_participant->token = welcome.token;
					p_participant->welcomed = true;
				}
				continue;
			}
			island_authority::Redirect redirect;
			if (island_authority::decode_redirect(bytes.data(), bytes.size(), redirect)) {
				if (p_participant->redirects.empty() || p_participant->redirects.back().redirect != redirect) {
					p_participant->redirects.push_back(Participant::Redirected{ now(), redirect });
				}
				// It goes where it was sent, and from then on asks the directory for the zone it names.
				p_participant->redirected_to = island_authority::parse_endpoint(redirect.endpoint);
				p_participant->asks_directory_for = redirect.zone;
				p_participant->misdirected = true;
				continue;
			}
			bool identified = bytes.size() == island_authority::IDENTIFIED_REPLY_BYTES;
			if (bytes.size() == (size_t)netphys::WIRE_REPLY_BYTES || identified) {
				uint8_t outcome = 0;
				uint32_t gid = 0;
				if (!netphys::decodeReply(bytes.data(), outcome, gid)) {
					continue;
				}
				uint32_t identity =
				    identified ? island_authority::identity_at(bytes.data() + netphys::WIRE_REPLY_BYTES) : 0;
				// The answer to an entering names the overlay where an answer names a cube.
				if (p_participant->enter_asked.has_value() && gid == p_participant->enter_asked->overlay) {
					// Only the answer that repeats this asking's identity is this asking's.
					if (outcome <= 1 && p_participant->enter_answer < 0 && identified &&
					    identity == p_participant->enter_asked->identity) {
						p_participant->enter_answer = outcome;
					}
					continue;
				}
				// An answer names a cube and nothing else, so every answer for the cube of the Like it last gave is
				// the Like's, an answer that comes late among them.
				if (p_participant->like_asked.has_value() && gid == p_participant->like_asked->gid) {
					if (outcome <= 1 && p_participant->like_answer < 0) {
						p_participant->like_answer = outcome;
						p_participant->like_answered_at = now();
					}
					continue;
				}
				if (!p_participant->welcomed && gid == 0) {
					// The answer to a HELLO that was not welcomed: not now, or the token names no session here.
					p_participant->refused += outcome != 0 ? 1 : 0;
					if (outcome == ANSWER_DENIED) {
						p_participant->token = 0;
					}
					continue;
				}
				if (p_participant->impersonates != 0 && gid == IMPERSONATED_CUBE) {
					p_participant->impersonations_committed += outcome == 0 ? 1 : 0;
					continue;
				}
				uint32_t asked_cube =
				    p_participant->step <= 2 ? p_participant->released_cube : p_participant->held_cube;
				if (p_participant->identifies && p_participant->asked && outcome == 2 && gid == asked_cube &&
				    (!identified || identity == p_participant->request_identity)) {
					// Not done, and it may be settled so for good: the same thing is asked as a new request.
					p_participant->conflicts.push_back({ now() + 1.0, gid });
					if (p_participant->conflict_pause >= 2.0) {
						// Looked at again just before it asks anew: a commit held for a second may land after the first
						// look.
						p_participant->conflicts.push_back({ now() + 1.9, gid });
					}
					p_participant->asked = false;
					// It asks no sooner than it would have had it heard nothing.
					p_participant->next_request =
					    std::max(p_participant->next_request, now() + p_participant->conflict_pause);
					time_answer(p_participant, false);
					continue;
				}
				if (p_participant->build_gid != 0 && gid == p_participant->build_gid) {
					if (outcome <= 1 && p_participant->build_answer < 0) {
						p_participant->build_answer = outcome;
					}
					continue;
				}
				if (outcome == ANSWER_DENIED && identified && identity == p_participant->request_identity &&
				    p_participant->step == 2 && p_participant->released_again && p_participant->asked) {
					// The second release was refused. It is counted, and the script goes on as if it were answered.
					p_participant->free_releases_refused++;
					p_participant->answered = true;
					continue;
				}
				if (outcome != 0) {
					p_participant->refused++;
					continue;
				}
				if (p_participant->intrudes || p_participant->only_asks) {
					p_participant->grabs_committed++;
					continue;
				}
				// A reply names a cube and not the request it answers, so one that comes before this step asked
				// answers an earlier step's request.
				uint32_t cube = p_participant->step <= 2 ? p_participant->released_cube : p_participant->held_cube;
				if (gid == cube && identified && identity != p_participant->request_identity) {
					p_participant->answers_of_earlier_requests++;
				}
				if (gid == cube && p_participant->asked &&
				    (!identified || identity == p_participant->request_identity)) {
					if (!p_participant->answered) {
						time_answer(p_participant, true);
						p_participant->acknowledged.push_back(Participant::Acknowledged{
						    p_participant->viewer, gid, p_participant->asked_action, identified, identity });
					}
					if (p_participant->step == 2 && !p_participant->answered) {
						p_participant->releases_acknowledged.push_back({ now(), gid });
					}
					if (p_participant->step == 3 && !p_participant->answered) {
						p_participant->keeps_acknowledged.push_back(now());
					}
					p_participant->answered = true;
				}
				continue;
			}
			if (bytes.size() < (size_t)netphys::ENTITY_PACKET_BYTES) {
				continue;
			}
			island_authority::PartyAnnouncement party;
			if (island_authority::decode_party(bytes.data(), bytes.size(), party)) {
				if (party.zone != p_participant->asks_directory_for || !p_participant->heard) {
					continue;
				}
				if (p_participant->parties.empty() || party.period > p_participant->parties.back().party.period) {
					p_participant->parties.push_back(
					    Participant::PartyHeard{ now(), p_participant->tick_heard, party });
				} else if (party.period + 1 < p_participant->parties.back().party.period) {
					p_participant->party_went_back++;
				} else if (party.period == p_participant->parties.back().party.period &&
				           (party.x != p_participant->parties.back().party.x ||
				            party.z != p_participant->parties.back().party.z ||
				            party.seed != p_participant->parties.back().party.seed)) {
					p_participant->party_changed++;
				}
				continue;
			}
			netphys::IslandHeartbeat heartbeat;
			if (netphys::decodeIslandHeartbeat(bytes.data(), bytes.size(), heartbeat)) {
				if (p_participant->welcomed && heartbeat.zone != p_participant->zone) {
					p_participant->served_by_another_zone++;
				}
				if (heartbeat.zone != p_participant->asks_directory_for) {
					// The address the directory gave now belongs to an instance that holds another island. An
					// instance serves its island to every session, so the heartbeat's zone is how a client knows.
					p_participant->misdirected = true;
					continue;
				}
				p_participant->last_heard = now();
				p_participant->heartbeats++;
				p_participant->owner_heard = heartbeat.owner;
				p_participant->tick_heard = heartbeat.tick;
				p_participant->heard = true;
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
			if (!p_participant->heard) {
				continue; // whose state it is, and of which epoch, is not known before the session's first
				          // heartbeat
			}
			if (packet.subIndex != p_participant->asks_directory_for) {
				p_participant->other_zone_states++;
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
			p_participant->accepted.push_back(Accepted{ now(),
			                                            p_participant->owner_heard,
			                                            p_participant->epoch_seen,
			                                            p_participant->viewer,
			                                            packet.hlc,
			                                            packet.posUm[0],
			                                            packet.classOwner & 0xffffff,
			                                            packet.gid });
			if (packet.gid == p_participant->released_cube) {
				p_participant->saw_released_cube = true;
			}
			if (packet.gid == HELD_CUBE) {
				p_participant->accepted_of_held_cube++;
			}
		}
		p_participant->arrived.clear();
	}

	static void send_identified(Participant* p_participant,
	                            netphys::WireRequest const& p_request,
	                            uint32_t p_identity) {
		uint8_t bytes[island_authority::IDENTIFIED_REQUEST_BYTES];
		netphys::encodeRequest(p_request, bytes);
		island_authority::put_identity(p_identity, bytes + netphys::WIRE_REQUEST_BYTES);
		fz_quic_send_datagram(
		    p_participant->quic, bytes, p_participant->identifies ? sizeof bytes : (size_t)netphys::WIRE_REQUEST_BYTES);
	}

	static double asks_again_after(Participant* p_participant) {
		if (!p_participant->identifies) {
			return 0.5;
		}
		double wait = p_participant->answers_take == 0
		                  ? 0.5
		                  : p_participant->answers_take + 4.0 * p_participant->answers_deviate + 0.013;
		wait = std::min(std::max(wait, 0.1), 1.0);
		return std::min(std::ldexp(wait, std::min(p_participant->askings, 8)), 1.0);
	}

	// An answer to the request it is waiting on.
	static void time_answer(Participant* p_participant, bool p_committed) {
		double took = now() - p_participant->first_sent;
		if (p_participant->sent_of_this == 1) {
			if (p_participant->answers_take == 0) {
				p_participant->answers_take = took;
				p_participant->answers_deviate = took / 2;
			} else {
				p_participant->answers_deviate +=
				    (std::fabs(took - p_participant->answers_take) - p_participant->answers_deviate) / 4;
				p_participant->answers_take += (took - p_participant->answers_take) / 8;
			}
		}
		if (p_committed) {
			p_participant->askings = 0;
		}
		p_participant->requests_answered++;
	}

	static bool send_request(Participant* p_participant, uint8_t p_action, uint32_t p_gid) {
		double at = now();
		if (at < p_participant->next_request) {
			return false;
		}
		if (!p_participant->asked) {
			p_participant->sent_of_this = 0;
			p_participant->first_sent = at;
			p_participant->waits_since = at;
			p_participant->request_identity++;
			if (p_action == netphys::OP_GRAB && p_gid == p_participant->released_cube) {
				p_participant->grab_identity = p_participant->request_identity;
			}
		}
		p_participant->asked_action = p_action;
		netphys::WireRequest request;
		request.action = p_action;
		request.zone = p_participant->zone;
		request.gid = p_gid;
		request.player = p_participant->player;
		send_identified(p_participant, request, p_participant->request_identity);
		p_participant->asked = true;
		p_participant->answered = false;
		p_participant->next_request = at + asks_again_after(p_participant);
		p_participant->sent_of_this++;
		p_participant->askings++;
		return true;
	}

	static bool send_pose(Participant* p_participant, uint32_t p_gid, int64_t p_position) {
		netphys::EntityPacket packet;
		packet.gid = p_gid;
		packet.classOwner = ((uint32_t)netphys::CLASS_PROP << 24) | p_participant->player;
		packet.subIndex = p_participant->zone;
		packet.posUm[0] = p_position;
		uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
		netphys::encodeEntityPacket(packet, bytes);
		return fz_quic_send_datagram(p_participant->quic, bytes, sizeof bytes) == 0;
	}

	// Where it has its cube now, on the grid of POSITION_STEP: a count of its pushes, or the place its walk has
	// reached.
	static int64_t carried_to(Participant* p_participant, double p_at) {
		if (!p_participant->walks) {
			return (int64_t)p_participant->zone * ZONE_APART + (int64_t)(p_participant->pushed + 1) * POSITION_STEP;
		}
		if (p_participant->walk_started == 0) {
			p_participant->walk_started = p_at;
		}
		double length = std::fabs((double)(p_participant->walks_to - p_participant->walks_from));
		double walked = (p_at - p_participant->walk_started) * WALK_MICROMETRES_A_SECOND;
		if (length == 0) {
			walked = 0;
		} else if (p_participant->walks_back) {
			walked = std::fmod(walked, 2 * length);
			walked = walked > length ? 2 * length - walked : walked;
		} else if (walked > length) {
			walked = length;
		}
		double place = (double)p_participant->walks_from +
		               (p_participant->walks_to >= p_participant->walks_from ? walked : -walked);
		return (int64_t)std::llround(place / POSITION_STEP) * POSITION_STEP;
	}

	static bool ask_to_enter(Participant* p_participant) {
		double at = now();
		if (!p_participant->enter_asked.has_value() || p_participant->enter_answer >= 0 ||
		    at < p_participant->next_enter) {
			return false;
		}
		uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
		island_authority::encode_enter(p_participant->enter_asked.value(), bytes);
		if (fz_quic_send_datagram(p_participant->quic, bytes, sizeof bytes) != 0) {
			return false;
		}
		p_participant->next_enter = at + 0.5;
		return true;
	}

	static bool ask_to_like(Participant* p_participant) {
		double at = now();
		if (!p_participant->like_asked.has_value() || p_participant->like_answer >= 0 ||
		    at < p_participant->next_like) {
			return false;
		}
		uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
		island_authority::encode_like(p_participant->like_asked.value(), bytes);
		if (fz_quic_send_datagram(p_participant->quic, bytes, sizeof bytes) != 0) {
			return false;
		}
		p_participant->next_like = at + 0.5;
		return true;
	}

	// One datagram a turn: fz holds one outgoing datagram until its connection sends it.
	static bool ask_to_build(Participant* p_participant) {
		double at = now();
		if (p_participant->build_gid == 0 || p_participant->build_answer >= 0 || at < p_participant->next_build ||
		    (p_participant->build_after != nullptr && !*p_participant->build_after) ||
		    (p_participant->moves_cubes && p_participant->step < 4)) {
			return false;
		}
		island_authority::BuildCommand build;
		build.zone = p_participant->zone;
		build.gid = p_participant->build_gid;
		build.player = p_participant->player;
		build.circle = p_participant->build_circle;
		build.creator = p_participant->build_creator;
		build.content = p_participant->build_content;
		build.position[0] = p_participant->build_position;
		uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
		island_authority::encode_build(build, bytes);
		if (fz_quic_send_datagram(p_participant->quic, bytes, sizeof bytes) != 0) {
			return false;
		}
		p_participant->next_build = at + 0.5;
		return true;
	}

	static void send_session(Participant* p_participant, uint32_t p_type) {
		island_authority::SessionCommand session;
		session.zone = p_participant->zone;
		session.player = p_participant->player;
		session.token = p_participant->token;
		uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
		island_authority::encode_session(p_type, session, bytes);
		fz_quic_send_datagram(p_participant->quic, bytes, sizeof bytes);
	}

	static void follow_script(Participant* p_participant) {
		double at = now();
		if (p_participant->parting) {
			if (at >= p_participant->next_hello) {
				send_session(p_participant, island_authority::COMMAND_BYE);
				p_participant->next_hello = at + 0.5;
			}
			return;
		}
		if (!p_participant->welcomed) {
			if (at >= p_participant->next_hello) {
				send_session(p_participant, island_authority::COMMAND_HELLO);
				p_participant->next_hello = at + 0.5;
			}
			return;
		}
		if (ask_to_build(p_participant)) {
			return;
		}
		if (ask_to_like(p_participant)) {
			return;
		}
		if (ask_to_enter(p_participant)) {
			return;
		}
		if (p_participant->intrudes || p_participant->only_asks) {
			if (p_participant->requests_paused != nullptr && *p_participant->requests_paused) {
				return;
			}
			if (p_participant->only_asks) {
				return; // it asked for a zone, was sent on to that zone's holder and welcomed, and that is all it does
			}
			if (p_participant->impersonates != 0 && !p_participant->impersonated_last &&
			    at >= p_participant->next_request) {
				// Under the mover's player number, which is granted: the session is the intruder's all the same.
				netphys::WireRequest request;
				request.action = netphys::OP_GRAB;
				request.zone = p_participant->zone;
				request.gid = IMPERSONATED_CUBE;
				request.player = p_participant->impersonates;
				uint8_t bytes[netphys::WIRE_REQUEST_BYTES];
				netphys::encodeRequest(request, bytes);
				fz_quic_send_datagram(p_participant->quic, bytes, sizeof bytes);
				p_participant->impersonated_last = true;
				p_participant->next_request = at + 0.25;
				return;
			}
			if (send_request(p_participant, netphys::OP_GRAB, p_participant->intrudes ? FREE_CUBE : HELD_CUBE)) {
				p_participant->impersonated_last = false;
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
		if (!p_participant->releases_first && p_participant->step < 3) {
			p_participant->step = 3;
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
				send_request(p_participant,
				             netphys::OP_GRAB,
				             p_participant->step == 0 ? p_participant->released_cube : p_participant->held_cube);
			}
			break;
		case 1:
			// It moves the cube until its own feed shows the cube moved: a push that reached an island at its
			// durability bound moved nothing.
			if (p_participant->released_cube_pushes >= RELEASED_CUBE_PUSHES && p_participant->saw_released_cube) {
				p_participant->step = 2;
			} else if (at >= p_participant->next_push &&
			           send_pose(p_participant,
			                     p_participant->released_cube,
			                     (int64_t)p_participant->zone * ZONE_APART + 5000000 +
			                         p_participant->released_cube_pushes * POSITION_STEP + p_participant->zone)) {
				p_participant->released_cube_pushes++;
				p_participant->next_push = at + island_authority::TICK_SECONDS;
			}
			break;
		case 2:
			if (p_participant->answered && !p_participant->released_again && p_participant->identifies) {
				// Once more, as a new request: nobody holds the cube now, and the answer is still that it is let go.
				p_participant->released_again = true;
				p_participant->answered = false;
				p_participant->asked = false;
				p_participant->next_request = 0;
			} else if (p_participant->answered) {
				p_participant->answered = false;
				p_participant->asked = false;
				p_participant->next_request = 0;
				p_participant->grab_sent_again = false;
				p_participant->released_again = false;
				p_participant->step = 3;
				if (p_participant->parts_before_keeping && !p_participant->parted) {
					p_participant->parting = true;
					p_participant->next_hello = 0;
				}
			} else {
				if (!p_participant->asked && !p_participant->grab_sent_again && at >= p_participant->next_request &&
				    p_participant->grab_identity != 0) {
					// The grab once more, a tick before the release, as a request sent again that comes late: its
					// answer is not the release's.
					p_participant->grab_sent_again = true;
					p_participant->next_request = at + island_authority::TICK_SECONDS;
					netphys::WireRequest again;
					again.action = netphys::OP_GRAB;
					again.zone = p_participant->zone;
					again.gid = p_participant->released_cube;
					again.player = p_participant->player;
					send_identified(p_participant, again, p_participant->grab_identity);
				}
				send_request(p_participant, netphys::OP_RELEASE, p_participant->released_cube);
			}
			break;
		default:
			if (at >= p_participant->next_push && send_pose(p_participant,
			                                                p_participant->held_cube,
			                                                carried_to(p_participant, at) + p_participant->zone)) {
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
				std::vector<Holder> const& named = p_self->holders[p_participant->asks_directory_for];
				if (p_participant->redirected_to.present() && at >= p_participant->retry_at) {
					NetworkAddress sent_to = p_participant->redirected_to.get();
					p_participant->redirected_to = Optional<NetworkAddress>();
					co_await open_session(p_self, p_participant, sent_to);
				} else if (!named.empty() && named.back().edge.present() && at >= p_participant->retry_at) {
					co_await open_session(p_self, p_participant, named.back().edge.get());
				}
			} else {
				bool up = fz_quic_session(p_participant->quic) == FZ_WT_UP;
				bool gone = fz_quic_state(p_participant->quic) == FZ_QUIC_CLOSED || p_participant->misdirected ||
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

	static Future<RowsRead> read_rows(Database p_database, uint32_t p_zone, uint32_t p_gid) {
		Transaction transaction(p_database);
		for (;;) {
			Error failure;
			try {
				RowsRead rows;
				Optional<Value> pose = co_await transaction.get(key_of(island_authority::pose_key(p_zone, p_gid)));
				Optional<Value> sequence = co_await transaction.get(key_of(island_authority::sequence_key(p_zone)));
				Optional<Value> span = co_await transaction.get(key_of(island_authority::span_key(p_zone)));
				Optional<Value> lease = co_await transaction.get(key_of(island_authority::lease_key(p_zone)));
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
					rows.lease_epoch = record.has_value() ? record->epoch : 0;
				}
				co_return rows;
			} catch (Error& error) {
				failure = error;
			}
			co_await transaction.onError(failure);
		}
	}

	static Future<Optional<Value>> read_row(Database p_database, std::string p_key) {
		Transaction transaction(p_database);
		for (;;) {
			Error failure;
			try {
				Optional<Value> row = co_await transaction.get(key_of(p_key));
				co_return row;
			} catch (Error& error) {
				failure = error;
			}
			co_await transaction.onError(failure);
		}
	}

	// The directory's stand-in, and the watch on the rows: who holds each zone and where its edge is, and
	// whether a zone's committed sequence is ever not its committed span's. A span applied twice leaves the
	// sequence one past the span's until the holder is fenced by it and another takes the island, so the rows
	// are read all through the run and not only at its end.
	// Reads a cube's committed pose as soon as its release is acknowledged. Nothing moves the cube between the
	// release and the next grab, so the row read then is the place the release left it at.
	static Future<Void> watch_releases(IslandRelayWorkload* p_self,
	                                   Database p_database,
	                                   std::vector<Participant*> p_participants) {
		for (;;) {
			for (Participant* participant : p_participants) {
				// A grab that was acknowledged is in the rows when the answer comes.
				while (participant->keeps_read < participant->keeps_acknowledged.size()) {
					participant->keeps_read++;
					uint32_t holder = co_await read_controller(p_database, participant->zone, participant->held_cube);
					p_self->keeps_not_in_rows += holder != participant->player ? 1 : 0;
				}
				// A request answered as not done is still not in the rows a second later, and later than that when the
				// participant has not asked again yet.
				while (participant->conflicts_read < participant->conflicts.size() &&
				       now() >= participant->conflicts[participant->conflicts_read].first) {
					uint32_t gid = participant->conflicts[participant->conflicts_read++].second;
					if (participant->step == 0 && !participant->asked) {
						uint32_t holder = co_await read_controller(p_database, participant->zone, gid);
						p_self->landed_after_refusal += holder == participant->player ? 1 : 0;
					}
				}
				// A session that ended has left no row: neither its own nor its first request's.
				while (participant->ended_read < participant->ended_tokens.size() && participant->welcomed) {
					uint64_t ended = participant->ended_tokens[participant->ended_read++];
					Optional<Value> session = co_await read_row(p_database, island_authority::session_key(ended));
					Optional<Value> request = co_await read_row(p_database, island_authority::request_key(ended, 1));
					p_self->rows_left_after_bye += (session.present() ? 1 : 0) + (request.present() ? 1 : 0);
				}
				while (participant->releases_read < participant->releases_acknowledged.size()) {
					std::pair<double, uint32_t> acknowledged =
					    participant->releases_acknowledged[participant->releases_read++];
					ReleaseRow row;
					row.zone = participant->zone;
					row.gid = acknowledged.second;
					row.acknowledged_at = acknowledged.first;
					Transaction transaction(p_database);
					for (;;) {
						Error failure;
						try {
							Optional<Value> controller =
							    co_await transaction.get(key_of(island_authority::controller_key(row.zone, row.gid)));
							row.still_held = controller.present() &&
							                 (uint32_t)netphys::keys::parseU64(
							                     netphys::gate::toByteString(controller.get())) == participant->player;
							Optional<Value> raw =
							    co_await transaction.get(key_of(island_authority::pose_key(row.zone, row.gid)));
							if (raw.present() && raw.get().size() >= 24) {
								row.present = true;
								for (int axis = 0; axis < 3; axis++) {
									uint64_t position = 0;
									for (int index = 0; index < 8; index++) {
										position |= (uint64_t)raw.get()[axis * 8 + index] << (8 * index);
									}
									row.position[axis] = (int64_t)position;
								}
							}
							break;
						} catch (Error& error) {
							failure = error;
						}
						co_await transaction.onError(failure);
					}
					p_self->release_rows.push_back(row);
				}
			}
			co_await delay(0.05);
		}
	}

	static Future<uint32_t> read_controller(Database p_database, uint32_t p_zone, uint32_t p_gid) {
		Transaction transaction(p_database);
		for (;;) {
			Error failure;
			try {
				Optional<Value> raw = co_await transaction.get(key_of(island_authority::controller_key(p_zone, p_gid)));
				co_return raw.present() ? (uint32_t)netphys::keys::parseU64(netphys::gate::toByteString(raw.get())) : 0;
			} catch (Error& error) {
				failure = error;
			}
			co_await transaction.onError(failure);
		}
	}

	// How long each request with an identity goes unanswered while its island can answer: while its connection is
	// welcomed and a span of the island landed in the last second. A session that ends takes its request with it.
	static Future<Void> watch_answers(std::vector<Participant*> p_participants) {
		std::map<uint32_t, double> landed; // by zone: the newest span's landing
		size_t read = 0;
		for (;;) {
			for (; read < observations().renewals.size(); read++) {
				landed[observations().renewals[read].zone] = observations().renewals[read].landed_at;
			}
			for (Participant* participant : p_participants) {
				bool waiting = participant->identifies && participant->asked && !participant->answered;
				std::map<uint32_t, double>::const_iterator newest = landed.find(participant->zone);
				bool stalled = newest == landed.end() || now() - newest->second > 1.0;
				if (!waiting || !participant->welcomed || stalled) {
					participant->waits_since = now();
				}
				participant->longest_unanswered =
				    std::max(participant->longest_unanswered, now() - participant->waits_since);
			}
			co_await delay(0.05);
		}
	}

	static Future<Void> watch_rows(IslandRelayWorkload* p_self, Database p_database) {
		for (;;) {
			for (uint32_t zone = 0; zone < ISLAND_ZONE_COUNT; zone++) {
				RowsRead rows = co_await read_rows(p_database, zone, HELD_CUBE);
				if (rows.sequence != rows.span.sequence && !p_self->applied_twice_seen) {
					p_self->applied_twice_seen = true;
					std::printf("island_relay %s: zone %u sequence %llu, span %llu\n",
					            p_self->scenario.c_str(),
					            zone,
					            (unsigned long long)rows.sequence,
					            (unsigned long long)rows.span.sequence);
				}
				std::vector<Holder>& named = p_self->holders[zone];
				if (rows.lease_owner != 0 && (named.empty() || named.back().owner != rows.lease_owner ||
				                              named.back().epoch != rows.lease_epoch)) {
					named.push_back(Holder{ now(), rows.lease_owner, rows.lease_epoch, Optional<NetworkAddress>() });
				}
				if (!named.empty() && !named.back().edge.present()) {
					Optional<Value> endpoint =
					    co_await read_row(p_database, netphys::keys::nodeKey(named.back().owner));
					if (endpoint.present()) {
						named.back().edge = island_authority::parse_endpoint(endpoint.get().toString());
					}
				}
			}
			co_await delay(0.05);
		}
	}

	// What an operator's seeding does: the rows that say who may grab. They are written before any participant
	// starts, by the harness, as tools/seed.cpp writes them for the present program.
	static Future<Void> grant(Database p_database, uint32_t p_player, uint32_t p_zone) {
		std::string player = std::to_string(p_player);
		std::string zone = std::to_string(p_zone);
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

	// One fact of the rules, with its reverse index, as an operator's seeding writes it.
	static Future<Void> grant_fact(Database p_database,
	                               std::string p_predicate,
	                               std::string p_first,
	                               std::string p_second) {
		Transaction transaction(p_database);
		for (;;) {
			Error failure;
			try {
				transaction.set(key_of(netphys::releng::encodeTuple({ "edb", p_predicate, p_first, p_second })), ""_sr);
				transaction.set(key_of(netphys::releng::encodeTuple({ "edbr", p_predicate, p_second, p_first })),
				                ""_sr);
				co_await transaction.commit();
				co_return;
			} catch (Error& error) {
				failure = error;
			}
			co_await transaction.onError(failure);
		}
	}

	// The party scenario, after B is being sent A's poses. The harness has written the schedule's seed, and an
	// instance reads the seed when it takes an island, so the holder is restarted first. From then on every
	// announcement a participant hears is the schedule's point for its period, its next move is at the tick the
	// period ends, and no period comes twice at two points. After a second restart the party goes on: the
	// holder that takes the island announces the period the island's tick is in, not a count from zero.
	static Future<bool> judge_party(IslandRelayWorkload* p_self,
	                                Database p_database,
	                                std::vector<Participant*> p_participants) {
		Participant* b = p_participants[1];
		bool resumed = co_await restart_holder_and_wait(p_self, { 0 }, { b });
		if (!resumed) {
			co_return false;
		}
		double judged_from = now() + 1.0;
		co_await delay(1.0);
		// What was heard before came from a holder that took the island before the seed was written.
		for (Participant* participant : p_participants) {
			participant->parties.clear();
			participant->party_changed = 0;
			participant->party_went_back = 0;
		}
		for (int half = 0; half < 2; half++) {
			uint64_t first = b->parties.empty() ? 0 : b->parties.back().party.period;
			double deadline = now() + p_self->phase_seconds;
			while (b->parties.empty() || b->parties.back().party.period < first + 3) {
				if (now() > deadline) {
					co_return p_self->fail("the party did not move three times");
				}
				co_await delay(0.1);
			}
			if (half == 0) {
				resumed = co_await restart_holder_and_wait(p_self, { 0 }, { b });
				if (!resumed) {
					co_return false;
				}
			}
		}
		uint64_t judged = 0;
		for (Participant* participant : p_participants) {
			if (participant->party_changed > 0) {
				co_return p_self->fail("one period of the party was announced at two points");
			}
			for (Participant::PartyHeard const& heard : participant->parties) {
				if (heard.at < judged_from) {
					continue;
				}
				judged++;
				party_schedule::Point point = party_schedule::point_of_period(PARTY_SEED, heard.party.period);
				if (heard.party.x != point.x || heard.party.z != point.z || heard.party.seed != PARTY_SEED ||
				    heard.party.radius_millimetres != (uint32_t)(party_schedule::RADIUS_UM / 1000)) {
					std::printf("island_relay party: period %llu announced at (%lld, %lld), the schedule gives "
					            "(%lld, %lld)\n",
					            (unsigned long long)heard.party.period,
					            (long long)heard.party.x,
					            (long long)heard.party.z,
					            (long long)point.x,
					            (long long)point.z);
					co_return p_self->fail("the party was announced where the seeded schedule does not put it");
				}
				// The next move is at the tick the period ends. The heartbeat's tick is the newest the participant
				// had heard, a few ticks before the announcement's own.
				int64_t next_move = (int64_t)heard.island_tick + heard.party.ticks_to_next_move;
				int64_t period_ends = (int64_t)((heard.party.period + 1) * PARTY_TEST_EVERY_TICKS);
				if (next_move < period_ends - 24 || next_move > period_ends + 24) {
					co_return p_self->fail(
					    "the party's period is not the one the island's tick is in: the count restarted");
				}
			}
			if (participant->party_went_back > 0) {
				co_return p_self->fail("the party's period went back by more than the durability window allows");
			}
		}
		Optional<Value> row = co_await read_row(p_database, island_authority::party_key(0));
		if (!row.present() || row.get().size() < 24) {
			co_return p_self->fail("the party has no row");
		}
		std::string value = row.get().toString();
		uint64_t period = netphys::keys::parseU64(std::string_view(value).substr(0, 8));
		party_schedule::Point committed{ (int64_t)netphys::keys::parseU64(std::string_view(value).substr(8, 8)),
			                             (int64_t)netphys::keys::parseU64(std::string_view(value).substr(16, 8)) };
		party_schedule::Point scheduled = party_schedule::point_of_period(PARTY_SEED, period);
		if (!(committed == scheduled) && !p_self->plant_party_restarts) {
			co_return p_self->fail("the party's row is not the seeded schedule's point for its period");
		}
		std::printf("island_relay party: %llu announcements judged, the row is at period %llu\n",
		            (unsigned long long)judged,
		            (unsigned long long)period);
		co_return judged >= 6 ? true : p_self->fail("too few announcements were heard to mean anything");
	}

	// The build scenario, after B is being sent A's poses. A's build under its own circle commits; B's under a
	// circle it does not own and the third participant's of a work already under A's circle commit nothing. The
	// committed build is in the island from a tick after its commit and in every tick after, another instance
	// has it from the rows, and a build that was not acknowledged is in no tick.
	// A participant gives a Like and waits for the answer: 0 given, 1 refused, -1 never answered.
	static Future<int> give_like(IslandRelayWorkload* p_self,
	                             Participant* p_giver,
	                             uint32_t p_gid,
	                             uint64_t p_commit_counter) {
		island_authority::LikeCommand like;
		like.zone = p_giver->zone;
		like.gid = p_gid;
		like.commit_counter = p_commit_counter;
		like.giver = p_giver->player;
		p_giver->like_answer = -1;
		p_giver->next_like = 0;
		p_giver->like_asked = like;
		double deadline = now() + p_self->phase_seconds;
		while (p_giver->like_answer < 0 && now() < deadline) {
			co_await delay(0.02);
		}
		co_return p_giver->like_answer;
	}

	static uint64_t number_in(Optional<Value> const& p_row) {
		return p_row.present() ? netphys::keys::parseU64(netphys::gate::toByteString(p_row.get())) : 0;
	}

	// The Like, on a committed build: given once by each giver, refused for what is not a build, in the rows when
	// it is acknowledged, and counted as often as there are givers. Then what the party would feature from the
	// rows as they are, by the rule the client selects with.
	static Future<bool> judge_likes(IslandRelayWorkload* p_self,
	                                Database p_database,
	                                Participant* p_first,
	                                Participant* p_second,
	                                Participant* p_builder,
	                                uint32_t p_build,
	                                uint64_t p_committed_tick) {
		int given = co_await give_like(p_self, p_first, p_build, 0);
		if (given != 0) {
			co_return p_self->fail("a Like for a committed build was not given");
		}
		Optional<Value> row =
		    co_await read_row(p_database, island_authority::like_key(p_first->zone, p_build, p_first->player));
		if (!row.present()) {
			co_return p_self->fail("a Like was acknowledged before it was committed");
		}
		// The same giver once more, as a new asking, then with the build's own commit counter.
		int again = co_await give_like(p_self, p_first, p_build, 0);
		int by_counter = co_await give_like(p_self, p_first, p_build, p_committed_tick);
		int second = co_await give_like(p_self, p_second, p_build, p_committed_tick);
		if (again != 0 || by_counter != 0 || second != 0) {
			co_return p_self->fail("a Like given again, or given by another, was not answered as given");
		}
		int not_a_build = co_await give_like(p_self, p_first, HELD_CUBE, 0);
		// By one that has given this build nothing, so that no late answer of an earlier Like is taken for this one's.
		int another_counter = co_await give_like(p_self, p_builder, p_build, p_committed_tick + 1);
		if (not_a_build != 1 || another_counter != 1) {
			co_return p_self->fail(
			    "a Like for what is not a build, or for another commit of the cube, was not refused");
		}
		uint64_t counted = number_in(co_await read_row(p_database, island_authority::like_count_key(0, p_build)));
		Optional<Value> of_first =
		    co_await read_row(p_database, island_authority::like_key(0, p_build, p_first->player));
		Optional<Value> of_second =
		    co_await read_row(p_database, island_authority::like_key(0, p_build, p_second->player));
		Optional<Value> of_cube = co_await read_row(p_database, island_authority::like_count_key(0, HELD_CUBE));
		uint64_t givers = (of_first.present() ? 1 : 0) + (of_second.present() ? 1 : 0);
		std::printf("island_relay %s: likes: %llu counted for %llu givers\n",
		            p_self->scenario.c_str(),
		            (unsigned long long)counted,
		            (unsigned long long)givers);
		if (givers != 2 || of_cube.present()) {
			co_return p_self->fail("the rows do not hold one Like for each giver and none for the cube");
		}
		if (counted != givers) {
			co_return p_self->fail("a Like was counted twice");
		}

		// The rows in the shapes the rule reads: a build's key is its cube and commit counter, its circle the number
		// in its row, its period the party's period at its tick.
		Optional<Value> built = co_await read_row(p_database, island_authority::build_key(0, p_build));
		std::optional<island_authority::BuildRow> build = island_authority::parse_build_row(built.get().toString());
		std::string key = "0:" + std::to_string(p_build) + "@" + std::to_string(build->tick);
		std::vector<featuring::Build> builds = { featuring::Build{
			key,
			std::to_string(build->build.circle),
			std::to_string(build->build.creator),
			(int64_t)(build->tick / island_authority::PARTY_EVERY_TICKS) } };
		std::vector<featuring::Like> likes = { featuring::Like{ key, (int64_t)number_in(of_first) },
			                                   featuring::Like{ key, (int64_t)number_in(of_second) } };
		int64_t period = (int64_t)number_in(of_second);
		std::vector<std::string> featured = featuring::featured_in(PARTY_SEED, period, builds, likes, {});
		if (featured != std::vector<std::string>{ key }) {
			co_return p_self->fail("the rule does not feature the one committed build from the rows");
		}
		co_return true;
	}

	// A participant asks to enter an overlay and waits for the answer: 0 entered, 1 refused, -1 never answered.
	static Future<int> ask_enter(IslandRelayWorkload* p_self, Participant* p_participant, uint32_t p_overlay) {
		island_authority::EnterCommand enter;
		enter.zone = p_participant->zone;
		enter.player = p_participant->player;
		enter.overlay = p_overlay;
		enter.identity = 0x70000000u + ++p_participant->enters_asked;
		p_participant->enter_answer = -1;
		p_participant->next_enter = 0;
		p_participant->enter_asked = enter;
		double deadline = now() + p_self->phase_seconds;
		while (p_participant->enter_answer < 0 && now() < deadline) {
			co_await delay(0.02);
		}
		co_return p_participant->enter_answer;
	}

	static Future<Void> revoke_fact(Database p_database,
	                                std::string p_predicate,
	                                std::string p_first,
	                                std::string p_second) {
		Transaction transaction(p_database);
		for (;;) {
			Error failure;
			try {
				transaction.clear(key_of(netphys::releng::encodeTuple({ "edb", p_predicate, p_first, p_second })));
				transaction.clear(key_of(netphys::releng::encodeTuple({ "edbr", p_predicate, p_second, p_first })));
				co_await transaction.commit();
				co_return;
			} catch (Error& error) {
				failure = error;
			}
			co_await transaction.onError(failure);
		}
	}

	// Which overlay the rows say a participant is on, and the tick it entered at; the default overlay with no row.
	static Future<std::pair<uint64_t, uint64_t>> membership_of(Database p_database, uint32_t p_player) {
		Optional<Value> row = co_await read_row(p_database, island_authority::membership_key(p_player));
		if (!row.present() || row.get().size() < 16) {
			co_return std::pair<uint64_t, uint64_t>{ island_authority::DEFAULT_OVERLAY, 0 };
		}
		std::string bytes = row.get().toString();
		co_return std::pair<uint64_t, uint64_t>{ netphys::keys::parseU64(bytes.substr(0, 8)),
			                                     netphys::keys::parseU64(bytes.substr(8, 8)) };
	}

	// Entering an overlay. A holds overlay 70, which is exposed in zone 0, and overlay 90, which is exposed only
	// in zone 1. B holds nothing.
	static Future<bool> judge_overlay(IslandRelayWorkload* p_self,
	                                  Database p_database,
	                                  Participant* a,
	                                  Participant* b) {
		const uint32_t here = 70;
		const uint32_t elsewhere = 90;
		std::string player = std::to_string(a->player);
		co_await grant_fact(p_database, "holds", player, std::to_string(here));
		co_await grant_fact(p_database, "exposed", std::to_string(here), std::to_string(a->zone));
		co_await grant_fact(p_database, "holds", player, std::to_string(elsewhere));
		co_await grant_fact(p_database, "exposed", std::to_string(elsewhere), std::to_string(a->zone + 1));

		int entered = co_await ask_enter(p_self, a, here);
		if (entered != 0) {
			co_return p_self->fail("an overlay that is held and exposed here was not entered");
		}
		std::pair<uint64_t, uint64_t> on = co_await membership_of(p_database, a->player);
		if (on.first != here) {
			co_return p_self->fail("an entering was acknowledged before it was committed");
		}
		int again = co_await ask_enter(p_self, a, here);
		std::pair<uint64_t, uint64_t> still = co_await membership_of(p_database, a->player);
		if (again != 0 || still != on) {
			co_return p_self->fail("entering the overlay a participant is on was refused, or wrote something");
		}
		int stranger = co_await ask_enter(p_self, b, here);
		std::pair<uint64_t, uint64_t> of_stranger = co_await membership_of(p_database, b->player);
		if (stranger != 1 || of_stranger.first != island_authority::DEFAULT_OVERLAY) {
			co_return p_self->fail("a participant entered an overlay it does not hold");
		}
		int not_here = co_await ask_enter(p_self, a, elsewhere);
		std::pair<uint64_t, uint64_t> after = co_await membership_of(p_database, a->player);
		if (not_here != 1 || after != on) {
			co_return p_self->fail("a participant entered an overlay that is not exposed where it is");
		}

		// A builds while it is on its overlay. The build's row says which overlay it belongs to, and that changes
		// nothing about who is handed it: sight is by distance and crosses overlays, so B, on the default overlay,
		// is handed the build.
		a->build_circle = 7;
		a->build_creator = 71;
		a->build_content = content_address(work_of(0xc1));
		a->build_position = 3000000;
		co_await grant_fact(p_database, "circle_owner", player, "7");
		a->build_gid = 10;
		double built_by = now() + p_self->phase_seconds;
		while (a->build_answer < 0 && now() < built_by) {
			co_await delay(0.1);
		}
		co_await delay(2.0);
		Optional<Value> built = co_await read_row(p_database, island_authority::build_key(a->zone, a->build_gid));
		std::optional<island_authority::BuildRow> build;
		if (built.present()) {
			build = island_authority::parse_build_row(built.get().toString());
		}
		if (a->build_answer != 0 || !build.has_value() || build->overlay != here) {
			co_return p_self->fail("a build does not belong to the overlay its maker was on");
		}
		bool handed = false;
		for (island_authority::TickDelivery const& delivery : observations().deliveries) {
			for (island_authority::CubeSeen const& cube : delivery.cubes) {
				handed = handed || (delivery.viewer == b->viewer && cube.gid == a->build_gid && cube.built);
			}
		}
		if (!handed) {
			co_return p_self->fail("a build was not handed to a participant that is on another overlay");
		}

		// Membership is a row: the instance that takes the island finds A where it was.
		bool resumed = co_await restart_holder_and_wait(p_self, { 0 }, { b });
		if (!resumed) {
			co_return false;
		}
		std::pair<uint64_t, uint64_t> restored = co_await membership_of(p_database, a->player);
		if (restored != on) {
			co_return p_self->fail("a participant was not on its overlay after another instance took the island");
		}
		int home = co_await ask_enter(p_self, a, island_authority::DEFAULT_OVERLAY);
		std::pair<uint64_t, uint64_t> at_home = co_await membership_of(p_database, a->player);
		if (home != 0 || at_home.first != island_authority::DEFAULT_OVERLAY) {
			co_return p_self->fail("the default overlay was not entered");
		}

		// With its grant row removed the same participant is refused the overlay it was on a moment ago. A late
		// answer to an earlier asking for this overlay is not this one's: it repeats another identity.
		co_await revoke_fact(p_database, "holds", player, std::to_string(here));
		int revoked = co_await ask_enter(p_self, a, here);
		std::pair<uint64_t, uint64_t> at_last = co_await membership_of(p_database, a->player);
		std::printf("island_relay %s: overlay: entered %d, again %d, without a grant %d, not exposed here %d, the "
		            "default %d, with the grant removed %d\n",
		            p_self->scenario.c_str(),
		            entered,
		            again,
		            stranger,
		            not_here,
		            home,
		            revoked);
		if (revoked != 1 || at_last.first != island_authority::DEFAULT_OVERLAY) {
			co_return p_self->fail("with its grant row removed a participant entered the overlay");
		}
		co_return true;
	}

	static Future<bool> judge_build(IslandRelayWorkload* p_self,
	                                Database p_database,
	                                std::vector<Participant*> p_participants) {
		Participant* a = p_participants[0];
		Participant* b = p_participants[1];
		Participant* other = p_participants.back();
		double deadline = now() + p_self->phase_seconds;
		while (a->build_answer < 0) {
			if (now() > deadline) {
				co_return p_self->fail("A's build was not answered");
			}
			co_await delay(0.1);
		}
		if (a->build_answer != 0) {
			co_return p_self->fail("A's build under the circle it owns was refused");
		}
		p_self->first_build_committed = true;
		while (b->build_answer < 0 || other->build_answer < 0) {
			if (now() > deadline) {
				co_return p_self->fail("a build was not answered");
			}
			co_await delay(0.1);
		}
		co_await delay(2.0);
		bool resumed = co_await restart_holder_and_wait(p_self, { 0 }, { b });
		if (!resumed) {
			co_return false;
		}
		co_await delay(2.0);

		Optional<Value> row = co_await read_row(p_database, island_authority::build_key(0, a->build_gid));
		std::optional<island_authority::BuildRow> committed;
		if (row.present()) {
			committed = island_authority::parse_build_row(row.get().toString());
		}
		if (!committed.has_value() || committed->build.circle != a->build_circle ||
		    committed->build.creator != a->build_creator || committed->build.player != a->player ||
		    committed->build.position[0] != a->build_position) {
			co_return p_self->fail("the rows do not hold A's build as it was asked for");
		}
		Optional<Value> of_b = co_await read_row(p_database, island_authority::build_key(0, b->build_gid));
		if (b->build_answer == 0 || of_b.present()) {
			co_return p_self->fail("a build by a participant that does not own the circle was committed");
		}
		Optional<Value> of_other = co_await read_row(p_database, island_authority::build_key(0, other->build_gid));
		if (other->build_answer == 0 || of_other.present()) {
			co_return p_self->fail("a work that is under one circle was committed under another");
		}
		Optional<Value> work = co_await read_row(p_database, island_authority::work_key(committed->build.content));
		if (!work.present() || netphys::keys::parseU64(work.get().toString()) != a->build_circle) {
			co_return p_self->fail("the work's row does not name A's circle");
		}

		double committed_at = 0;
		for (island_authority::BuildCommitted const& build : observations().builds) {
			if (build.gid == a->build_gid && committed_at == 0) {
				committed_at = build.at;
			}
		}
		bool seen = false;
		for (TickPositions const& positions : observations().positions) {
			if (positions.zone != a->zone) {
				continue;
			}
			bool has = false;
			for (CubeSeen const& cube : positions.cubes) {
				if (cube.gid == b->build_gid || cube.gid == other->build_gid) {
					co_return p_self->fail("a build that was never acknowledged was in a tick");
				}
				if (cube.gid == a->build_gid) {
					has = true;
					if (!cube.built || cube.position[0] != a->build_position) {
						co_return p_self->fail("the build was in a tick where it was not committed");
					}
				}
			}
			if (has && !seen) {
				seen = true;
				if (committed_at == 0 || positions.at <= committed_at) {
					co_return p_self->fail("a build was in a tick before its commit");
				}
			}
			if (seen && !has) {
				co_return p_self->fail("a committed build was missing from a later tick");
			}
		}
		if (!seen) {
			co_return p_self->fail("the committed build was in no tick");
		}
		bool liked = co_await judge_likes(p_self, p_database, b, other, a, a->build_gid, committed->tick);
		co_return liked;
	}

	static int64_t position_of(std::string const& p_pose) {
		uint64_t value = 0;
		for (size_t index = 0; index < 8 && index < p_pose.size(); index++) {
			value |= (uint64_t)(uint8_t)p_pose[index] << (8 * index);
		}
		return (int64_t)value;
	}

	static Future<Void> keep_lease(Database p_database, uint32_t p_zone, uint64_t p_epoch) {
		for (;;) {
			co_await delay(1.0);
			Transaction transaction(p_database);
			netphys::gate::FlowTxnAdapter adapter{ &transaction };
			co_await netphys::leaseRenew(
			    adapter, p_zone, SECOND_HOLDER, p_epoch, now_milliseconds(), island_authority::LEASE_TERM_MILLISECONDS);
		}
	}

	// Restarts the process whose edge is at this address. False when no process has it.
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

	// Restarts every process that hosts an instance, by the endpoint rows the instances wrote.
	static Future<Void> restart_every_instance(Database p_database) {
		Transaction transaction(p_database);
		RangeResult rows;
		for (;;) {
			Error failure;
			try {
				RangeResult read = co_await transaction.getRange(
				    KeyRangeRef(key_of(netphys::keys::authKey(netphys::keys::NODE_TAG, 0, 0)),
				                key_of(netphys::keys::authKey(netphys::keys::NODE_TAG, 0xffffffffu, 0xffffffffu))),
				    1000);
				rows = read;
				break;
			} catch (Error& error) {
				failure = error;
			}
			co_await transaction.onError(failure);
		}
		for (KeyValueRef const& row : rows) {
			Optional<NetworkAddress> edge = island_authority::parse_endpoint(row.value.toString());
			if (edge.present()) {
				restart_process_of(edge.get());
			}
		}
	}

	// The poses of a zone's cube that a participant accepted, after its first `p_from`, from an instance other
	// than `p_owner`.
	static size_t accepted_from_another(Participant const& p_participant, uint64_t p_owner, size_t p_from) {
		size_t count = 0;
		for (size_t index = p_from; index < p_participant.accepted.size(); index++) {
			Accepted const& state = p_participant.accepted[index];
			if (state.owner != p_owner && state.gid == HELD_CUBE) {
				count++;
			}
		}
		return count;
	}

	// The age of the newest landed renewal under a delivered tick, at its most: a renewal counts from when its
	// rows were first sent.
	static double oldest_renewal_milliseconds() {
		double oldest_renewal = 0;
		size_t renewal = 0;
		std::map<std::pair<uint32_t, uint64_t>, double> renewed_at; // by zone and epoch: the newest landed send
		for (island_authority::TickPositions const& positions : observations().positions) {
			while (renewal < observations().renewals.size() &&
			       observations().renewals[renewal].landed_at <= positions.at) {
				island_authority::Observations::Renewal const& landed = observations().renewals[renewal];
				renewed_at[{ landed.zone, landed.epoch }] = landed.sent_at;
				renewal++;
			}
			std::map<std::pair<uint32_t, uint64_t>, double>::iterator found =
			    renewed_at.find({ positions.zone, positions.epoch });
			if (found != renewed_at.end()) {
				oldest_renewal = std::max(oldest_renewal, positions.at - found->second);
			}
		}
		return oldest_renewal * 1000.0;
	}

	// Ticks that were delivered further past the last committed tick than the durability window.
	static uint64_t ticks_past_the_bound() {
		uint64_t past = 0;
		for (island_authority::TickPositions const& positions : observations().positions) {
			past += positions.tick > positions.committed_tick + island_authority::DURABILITY_WINDOW_TICKS ? 1 : 0;
		}
		return past;
	}

	bool fail(const char* p_reason) {
		// A span applied twice breaks whatever the run was waiting for, and is the reason whatever else is seen.
		if (applied_twice_seen) {
			p_reason = "the committed sequence is not the committed span's: a span was applied twice";
		} else if (oldest_renewal_milliseconds() > RENEWAL_AGE_MOST_MILLISECONDS) {
			p_reason = "a tick was delivered on a lease with less than its margin left";
		} else if (keeps_not_in_rows > 0) {
			p_reason = "a request was answered as committed that the rows do not have";
		} else if (landed_after_refusal > 0) {
			p_reason = "an action that was answered as not done landed afterwards";
		}
		std::printf("island_relay %s: FAIL: %s\n", scenario.c_str(), p_reason);
		TraceEvent(SevWarnAlways, "IslandRelayFailed").detail("Scenario", scenario).detail("Reason", p_reason);
		return false;
	}

	// Restarts the holder of a zone and waits until that zone's B has `states_wanted` poses from another
	// instance. False, with the reason printed, when it does not.
	static Future<bool> restart_holder_and_wait(IslandRelayWorkload* p_self,
	                                            std::vector<uint32_t> p_zones,
	                                            std::vector<Participant*> p_watchers) {
		std::vector<uint64_t> owners;
		std::vector<size_t> marks;
		for (size_t index = 0; index < p_zones.size(); index++) {
			std::vector<Holder> const& named = p_self->holders[p_zones[index]];
			if (named.empty() || !named.back().edge.present()) {
				co_return p_self->fail("a zone had no holder to restart");
			}
			owners.push_back(named.back().owner);
			marks.push_back(p_watchers[index]->accepted.size());
		}
		for (size_t index = 0; index < p_zones.size(); index++) {
			restart_process_of(p_self->holders[p_zones[index]].back().edge.get());
		}
		double deadline = now() + p_self->phase_seconds;
		for (;;) {
			bool all = true;
			for (size_t index = 0; index < p_zones.size(); index++) {
				all = all && accepted_from_another(*p_watchers[index], owners[index], marks[index]) >=
				                 (size_t)p_self->states_wanted;
			}
			if (all) {
				co_return true;
			}
			if (now() > deadline) {
				co_return p_self->fail("B was sent nothing by an instance that took the island after the restart");
			}
			co_await delay(0.1);
		}
	}

	// What is expected of an island whose database is slower than a span commit's timeout. It is not that B is
	// sent A's poses. It is that nothing is acknowledged that the rows do not have, that no tick goes past the
	// durability bound, that no participant is handed anything the oracle does not give it, and that requests are
	// refused. With p_landed_before not negative, no span commit may have landed since that many had. The reason
	// it is broken, or nothing.
	static Future<const char*> judge_stall(IslandRelayWorkload* p_self,
	                                       Database p_database,
	                                       std::vector<Participant*> p_participants,
	                                       int64_t p_landed_before) {
		uint64_t refused = 0;
		uint64_t not_in_rows = 0;
		uint64_t past_the_window = 0;
		for (Participant* participant : p_participants) {
			refused += participant->refused;
			past_the_window += participant->past_the_window;
		}
		uint64_t past_the_bound = ticks_past_the_bound();
		for (int zone = 0; zone < p_self->zones; zone++) {
			Participant* mover = p_participants[2 * zone];
			int step = mover->step;
			bool let_go = step >= 3 || (step == 2 && mover->released_again); // its release was answered
			uint32_t released = co_await read_controller(p_database, mover->zone, mover->released_cube);
			uint32_t held = co_await read_controller(p_database, mover->zone, mover->held_cube);
			if (mover->step != step || let_go != (step >= 3 || (step == 2 && mover->released_again))) {
				continue; // it was answered while the rows were read
			}
			// By the step the mover was at before the rows were read: what it was told is committed.
			if (mover->releases_first && step >= 1 && !let_go && released != mover->player) {
				not_in_rows++;
			}
			if (mover->releases_first && let_go && released == mover->player) {
				not_in_rows++;
			}
			if (step >= 4 && held != mover->player) {
				not_in_rows++;
			}
		}
		VisVerdict verdict = check_visibility(p_participants, p_self->holders);
		std::printf("island_relay %s: stall: %zu span commits landed, %llu requests refused, %llu acknowledged "
		            "and not in the rows, %llu ticks past the bound, %llu poses past the window, %llu misses of the "
		            "visibility check in %llu viewer-ticks\n",
		            p_self->scenario.c_str(),
		            observations().renewals.size() - (size_t)std::max<int64_t>(p_landed_before, 0),
		            (unsigned long long)refused,
		            (unsigned long long)not_in_rows,
		            (unsigned long long)past_the_bound,
		            (unsigned long long)past_the_window,
		            (unsigned long long)verdict.misses_within(),
		            (unsigned long long)verdict.viewer_ticks);
		if (p_landed_before >= 0 && observations().renewals.size() != (size_t)p_landed_before) {
			co_return "a span commit landed while the database was slower than its timeout";
		}
		if (not_in_rows > 0) {
			co_return "an action was acknowledged that the rows do not have";
		}
		if (past_the_bound > 0 || past_the_window > 0) {
			co_return "a tick was delivered past the durability bound";
		}
		if (verdict.misses_within() > 0) {
			co_return "the visibility check failed while the island was stalled";
		}
		if (refused == 0) {
			co_return "no request was refused while nothing could be committed";
		}
		co_return nullptr;
	}

	static Future<bool> judge(IslandRelayWorkload* p_self,
	                          Database p_database,
	                          std::vector<Participant*> p_participants) {
		// In zone z, A is participant 2z and B is 2z + 1.
		Participant* a = p_participants[0];
		Participant* b = p_participants[1];
		Future<Void> watching = watch_rows(p_self, p_database);
		Future<Void> watching_releases = watch_releases(p_self, p_database, p_participants);
		Future<Void> watching_answers = watch_answers(p_participants);

		if (p_self->expect_stall) {
			// The database is made slower than a span commit's timeout, so no span lands, and then lets go.
			// A commit that was on its way when the database slowed may still land in the first moment.
			co_await delay(1.0);
			int64_t landed_before = (int64_t)observations().renewals.size();
			co_await delay(STALL_SECONDS);
			const char* broken = co_await judge_stall(p_self, p_database, p_participants, landed_before);
			if (broken != nullptr) {
				co_return p_self->fail(broken);
			}
			planted_defects().commit_delay_seconds = 0; // the database recovers, and B is to be sent A's poses
		}

		// Phase 1, in every scenario: in each zone, B is sent what A pushes.
		double deadline = now() + 60.0 + p_self->phase_seconds;
		for (;;) {
			bool all = true;
			for (int zone = 0; zone < p_self->zones; zone++) {
				all = all && p_participants[2 * zone + 1]->accepted_of_held_cube >= (size_t)p_self->states_wanted;
			}
			if (all) {
				break;
			}
			if (now() > deadline && p_self->stall_may_last) {
				// The simulator's own database may stay slower than the timeout for the whole run. That is an
				// outcome this run expects, and it is judged as a stall and not as a relay.
				const char* broken = co_await judge_stall(p_self, p_database, p_participants, -1);
				if (broken != nullptr) {
					co_return p_self->fail(broken);
				}
				std::printf("island_relay %s: PASS: the expected outcome, a database slower than the span commit's "
				            "timeout for the whole run: the island stalled and broke no rule\n",
				            p_self->scenario.c_str());
				co_return true;
			}
			if (now() > deadline) {
				co_return p_self->fail("B was not sent A's poses");
			}
			co_await delay(0.1);
		}
		uint64_t first_owner = b->accepted.back().owner;

		if (!p_self->plant_miss.empty()) {
			// A planted miss shows by now. The run is judged here: found, it fails as it must; not found, it
			// passes, and a control that passes fails the gate.
			// An island that waits at its durability bound shows the miss when its tick next moves, so the judge
			// looks again until it is found or a phase has passed.
			VisVerdict planted;
			bool found = false;
			double judged_by = now() + p_self->phase_seconds;
			while (!found && now() < judged_by) {
				if (p_self->plant_miss == "unheld_cube") {
					// The miss needs a cube with a pose that nobody holds, under the holder of this moment. A release
					// can be committed while the pose that was shown never is, and the next holder then has the cube
					// with no pose. So A moves the cube and lets it go again each time the miss is looked for.
					a->step = 0;
					a->released_cube_pushes = 0;
					a->saw_released_cube = false;
					a->asked = false;
					a->answered = false;
					while (a->step < 3 && now() < judged_by) {
						co_await delay(0.1);
					}
				}
				co_await delay(2.0);
				planted = check_visibility(p_participants, p_self->holders);
				found = (p_self->plant_miss == "viewer_left_out" && planted.left_out > 0) ||
				        (p_self->plant_miss == "tick_twice" && planted.twice > 0) ||
				        (p_self->plant_miss == "stale_after_newer" && planted.stale > 0) ||
				        (p_self->plant_miss == "unheld_cube" && planted.wrong > 0) ||
				        (p_self->plant_miss == "tick_zero" && planted.tick_zero > 0);
			}
			if (p_self->plant_miss == "unheld_cube") {
				// Why a miss was not found, when it was not: whether any tick had a cube nobody holds to hand out.
				uint64_t ticks_with_unheld = 0;
				uint64_t ticks_planted = 0;
				for (island_authority::TickPositions const& positions : observations().positions) {
					bool unheld = false;
					for (island_authority::CubeSeen const& cube : positions.cubes) {
						unheld = unheld || (cube.controller == 0 && !cube.built);
					}
					ticks_with_unheld += unheld ? 1 : 0;
					ticks_planted += unheld && positions.tick % 32 < 4 && !positions.viewers.empty() ? 1 : 0;
				}
				std::printf(
				    "island_relay %s: %llu ticks had a cube nobody holds, %llu of them planted with a viewer up; "
				    "A is at step %d\n",
				    p_self->scenario.c_str(),
				    (unsigned long long)ticks_with_unheld,
				    (unsigned long long)ticks_planted,
				    a->step);
			}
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
				// With no instance recruited again, a restart of every instance leaves nobody to take the island.
				const_cast<ServerKnobs*>(SERVER_KNOBS)->ISLAND_AUTHORITY_ENABLED = false;
				co_await restart_every_instance(p_database);
			}
			bool resumed = co_await restart_holder_and_wait(p_self, { 0 }, { b });
			if (!resumed) {
				co_return false;
			}
		} else if (p_self->scenario == "two_holders") {
			// The harness is the second holder here, so the instances that stand by are told to wait.
			planted_defects().standbys_wait = true;
			planted_defects().stalled_owner = first_owner;
			// Nobody asks for anything meanwhile: an action reads the lease too, and one that found the lease taken
			// would end the first holder before its span commit could show what this scenario is about.
			p_self->requests_paused = true;
			uint64_t held_before = observations().commits_held;
			planted_defects().commits_stalled = true;
			netphys::ClaimResult claim;
			deadline = now() + p_self->phase_seconds;
			for (;;) {
				Transaction transaction(p_database);
				netphys::gate::FlowTxnAdapter adapter{ &transaction };
				claim = co_await netphys::leaseClaim(
				    adapter, 0, SECOND_HOLDER, now_milliseconds(), island_authority::LEASE_TERM_MILLISECONDS);
				if (claim.claimed) {
					break;
				}
				if (now() > deadline) {
					planted_defects().commits_stalled = false;
					planted_defects().standbys_wait = false;
					co_return p_self->fail("the second holder could not take the lease");
				}
				co_await delay(0.5);
			}
			Future<Void> renewing = keep_lease(p_database, 0, claim.epoch);
			// The first holder commits every tick, so by now a span commit of its has been stopped.
			co_await delay(0.5);
			bool span_held = observations().commits_held > held_before;
			RowsRead before = co_await read_rows(p_database, 0, HELD_CUBE);
			int64_t shown = 0;
			for (Accepted const& state : b->accepted) {
				if (state.gid == HELD_CUBE && state.position > shown) {
					shown = state.position;
				}
			}
			planted_defects().commits_stalled = false;
			// The first holder's late commit goes now. Give it the time a commit may take, and more.
			co_await delay(5.0);
			RowsRead after = co_await read_rows(p_database, 0, HELD_CUBE);
			renewing.cancel();
			{
				Transaction transaction(p_database);
				netphys::gate::FlowTxnAdapter adapter{ &transaction };
				co_await netphys::leaseRelease(adapter, 0, SECOND_HOLDER, claim.epoch);
			}
			planted_defects().standbys_wait = false;
			p_self->requests_paused = false;
			std::printf("island_relay two_holders: shown %lld, committed %lld before and %lld after; sequence %llu "
			            "and %llu\n",
			            (long long)shown,
			            (long long)position_of(before.pose),
			            (long long)position_of(after.pose),
			            (unsigned long long)before.sequence,
			            (unsigned long long)after.sequence);
			if (after.pose != before.pose || after.sequence != before.sequence ||
			    after.span.sequence != before.span.sequence) {
				co_return p_self->fail("the first holder's late commit changed rows");
			}
			// What makes the scenario say something is that a span commit of the first holder was waiting when the
			// lease was taken. That B had been shown motion ahead of the rows was asked before, and on a slow
			// database it often isn't so: the rows are as new as what was shown.
			if (!span_held) {
				co_return p_self->fail("no span commit was waiting when the lease was taken, so nothing was tried");
			}
			if (after.lease_owner != SECOND_HOLDER) {
				co_return p_self->fail("the second holder lost the lease it was renewing");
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
		} else if (p_self->scenario == "party") {
			bool partied = co_await judge_party(p_self, p_database, p_participants);
			if (!partied) {
				co_return false;
			}
		} else if (p_self->scenario == "overlay") {
			bool entered = co_await judge_overlay(p_self, p_database, a, b);
			if (!entered) {
				co_return false;
			}
		} else if (p_self->scenario == "build") {
			bool built = co_await judge_build(p_self, p_database, p_participants);
			if (!built) {
				co_return false;
			}
		} else if (p_self->scenario == "two_zones") {
			// The participant that names zone 1 said HELLO to zone 0's holder. It was sent on to zone 1's, by the id
			// in zone 1's lease and that instance's endpoint row, and is welcomed there.
			co_await delay(3.0);
			Participant* sent_on = p_participants.back();
			bool named = false;
			for (Participant::Redirected const& redirected : sent_on->redirects) {
				for (Holder const& holder : p_self->holders[1]) {
					named = named || (redirected.redirect.zone == 1 && redirected.redirect.owner == holder.owner &&
					                  holder.edge.present() &&
					                  island_authority::parse_endpoint(redirected.redirect.endpoint) == holder.edge);
				}
			}
			if (!p_self->plant_wrong_zone_served && (!named || !sent_on->welcomed)) {
				co_return p_self->fail(
				    "a connection that asked for another zone was not sent on to that zone's holder");
			}
		} else if (p_self->scenario == "contend") {
			// The holder of zone 0 cannot commit. Its lease passes, and an instance that stood by takes the island.
			planted_defects().stalled_owner = first_owner;
			planted_defects().relay_without_lease = p_self->plant_relay_without_lease;
			size_t mark = b->accepted.size();
			planted_defects().commits_stalled = true;
			deadline = now() + p_self->phase_seconds;
			while (accepted_from_another(*b, first_owner, mark) < (size_t)p_self->states_wanted) {
				if (now() > deadline) {
					break; // judged below: the planted control ends here, and the checks say why
				}
				co_await delay(0.1);
			}
			bool taken = accepted_from_another(*b, first_owner, mark) >= (size_t)p_self->states_wanted;
			planted_defects().commits_stalled = false;
			// The first holder's late commit goes now and is fenced.
			co_await delay(5.0);
			if (!taken && !p_self->plant_relay_without_lease) {
				co_return p_self->fail("no instance took the island of a holder that could not commit");
			}
		} else if (p_self->scenario == "kill_each") {
			Participant* b_one = p_participants[3];
			for (int turn = 0; turn < 3; turn++) {
				size_t mark_zero = b->accepted_of_held_cube;
				size_t mark_one = b_one->accepted_of_held_cube;
				bool resumed = false;
				if (turn == 0) {
					resumed = co_await restart_holder_and_wait(p_self, { 0 }, { b });
				} else if (turn == 1) {
					resumed = co_await restart_holder_and_wait(p_self, { 1 }, { b_one });
				} else {
					resumed = co_await restart_holder_and_wait(p_self, { 0, 1 }, { b, b_one });
				}
				if (!resumed) {
					co_return false;
				}
				// The island whose holder was left alone went on delivering.
				size_t other = turn == 0 ? b_one->accepted_of_held_cube - mark_one
				                         : (turn == 1 ? b->accepted_of_held_cube - mark_zero : 1);
				std::printf(
				    "island_relay kill_each: turn %d, the other island's B accepted %zu meanwhile\n", turn, other);
				if (other == 0) {
					co_return p_self->fail("the island whose holder was left alone delivered nothing meanwhile");
				}
			}
		} else {
			co_return p_self->fail("no such scenario");
		}

		// What holds in every scenario.
		VisVerdict verdict = check_visibility(p_participants, p_self->holders);
		std::printf(
		    "island_relay %s: vis: %llu ticks, %llu viewer-ticks; %llu left out, %llu twice, %llu stale, "
		    "%llu wrong, %llu peers left out, %llu kept beyond, %llu across islands, %llu skipped, %llu unknown, "
		    "%llu with tick 0, %llu usurped, %llu resumed wrong\n",
		    p_self->scenario.c_str(),
		    (unsigned long long)verdict.ticks,
		    (unsigned long long)verdict.viewer_ticks,
		    (unsigned long long)verdict.left_out,
		    (unsigned long long)verdict.twice,
		    (unsigned long long)verdict.stale,
		    (unsigned long long)verdict.wrong,
		    (unsigned long long)verdict.peer_left_out,
		    (unsigned long long)verdict.kept_beyond,
		    (unsigned long long)verdict.across,
		    (unsigned long long)verdict.skipped,
		    (unsigned long long)verdict.unknown,
		    (unsigned long long)verdict.tick_zero,
		    (unsigned long long)verdict.usurped,
		    (unsigned long long)verdict.resumed_wrong);
		if (verdict.usurped > 0) {
			co_return p_self->fail(
			    "the visibility check: an instance delivered ticks after another had taken its island");
		}
		if (verdict.misses_within() == 0 && verdict.across > 0) {
			co_return p_self->fail("the visibility check, at an island's boundary only: a viewer was not handed a cube "
			                       "of another island that it sees");
		}
		if (verdict.misses() > 0) {
			co_return p_self->fail(
			    "the visibility check: what a viewer was handed is not what the oracle says it sees");
		}
		if (verdict.viewer_ticks < 2 * (uint64_t)p_self->states_wanted) {
			co_return p_self->fail("the visibility check judged too few ticks to mean anything");
		}
		for (Participant* participant : p_participants) {
			uint32_t zone = participant->asks_directory_for;
			uint32_t owner_of_cube = p_participants[2 * zone]->player;
			int64_t last = 0;
			uint64_t last_owner = 0;
			for (Accepted const& state : participant->accepted) {
				// A state from an instance that the rows said had lost the island, long enough ago to have arrived.
				for (Holder const& holder : p_self->holders[zone]) {
					if (holder.epoch > state.epoch && holder.owner != state.owner &&
					    state.at > holder.since + HANDOVER_SECONDS + SILENCE_SECONDS) {
						co_return p_self->fail(
						    "a participant accepted a state from an instance that no longer held the island");
					}
				}
				if (state.gid != HELD_CUBE) {
					continue; // the cube A let go was held while it was delivered; the visibility check judges that
				}
				if (state.position % POSITION_STEP != (int64_t)zone && state.position != INTRUDER_POSITION) {
					co_return p_self->fail("a participant accepted a pose of another zone's cube");
				}
				// An instance that takes the island shows the cube where the rows have it, which is at or behind
				// where the one before had shown it. Within one instance's feed the order is A's.
				if (state.owner != last_owner) {
					last_owner = state.owner;
					last = 0;
				}
				if (state.player != owner_of_cube) {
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
			if (participant->grabs_committed > 0) {
				co_return p_self->fail(participant->only_asks
				                           ? "a participant that named another zone had a grab committed"
				                           : "a participant that is granted nothing grabbed a cube that nobody holds");
			}
			if (participant->past_the_window > 0) {
				co_return p_self->fail("a pose was stamped further past its committed tick than the durability window");
			}
		}
		// The next span is never kept back once the tick is at the bound, and no tick is delivered on a lease
		// with less than its margin left: the newest renewal a delivered tick stands on was sent at most the
		// lease's term less its margin before, with the tick periods a timer may run late.
		uint64_t spans_waited = 0;
		uint64_t idle_at_bound = 0;
		for (std::pair<const uint32_t, island_authority::Observations::Measured> const& zone :
		     observations().measured) {
			spans_waited += zone.second.spans_waited;
			idle_at_bound += zone.second.idle_at_bound;
		}
		double oldest_renewal = oldest_renewal_milliseconds() / 1000.0;
		std::printf("island_relay %s: bound: %llu spans waited for the bound, %llu tick periods idle at the bound; "
		            "the renewal under a delivered tick was at most %.0f ms old\n",
		            p_self->scenario.c_str(),
		            (unsigned long long)spans_waited,
		            (unsigned long long)idle_at_bound,
		            oldest_renewal * 1000.0);
		if (ticks_past_the_bound() > 0) {
			co_return p_self->fail("a tick was delivered past the durability bound");
		}
		if (idle_at_bound > 0) {
			co_return p_self->fail("a span was kept back after the tick had reached the durability bound");
		}
		if (oldest_renewal * 1000.0 > RENEWAL_AGE_MOST_MILLISECONDS) {
			co_return p_self->fail("a tick was delivered on a lease with less than its margin left");
		}
		if (p_self->wants_spans_waited && spans_waited == 0) {
			co_return p_self->fail("no span waited for the bound after a commit slower than the window");
		}
		// An answer a participant took for its request's is the answer to that request: by the identity the
		// answer repeated, or, for an answer with none, by its place among the answers sent for that cube.
		uint64_t answers_taken = 0;
		uint64_t answers_of_another = 0;
		uint64_t answers_set_aside = 0;
		uint64_t answers_unmatched = 0;
		for (Participant* participant : p_participants) {
			answers_set_aside += participant->answers_of_earlier_requests;
			for (Participant::Acknowledged const& taken : participant->acknowledged) {
				if (!taken.identified) {
					continue; // nothing ties it to the answer that was sent; what the rows had when it came is judged
				}
				answers_unmatched++;
				for (island_authority::Observations::Answer const& sent : observations().answers) {
					if (sent.viewer != taken.viewer || sent.gid != taken.gid || !sent.identified ||
					    sent.identity != taken.identity) {
						continue;
					}
					answers_taken++;
					answers_unmatched--;
					answers_of_another += sent.action != taken.action ? 1 : 0;
					break;
				}
			}
		}
		// A cube that was let go has a committed pose, and it is where the cube was shown when it was let go.
		uint64_t releases_checked = 0;
		uint64_t releases_misplaced = 0;
		uint64_t releases_not_committed = 0;
		for (ReleaseRow const& row : p_self->release_rows) {
			if (row.still_held) {
				releases_not_committed++;
				continue;
			}
			if (!row.present) {
				releases_checked++;
				releases_misplaced++;
				continue;
			}
			bool judged = false;
			for (island_authority::TickPositions const& positions : observations().positions) {
				if (judged || positions.at <= row.acknowledged_at || positions.zone != row.zone) {
					continue;
				}
				for (island_authority::CubeSeen const& cube : positions.cubes) {
					if (cube.gid != row.gid) {
						continue;
					}
					judged = true; // the first tick after: let go still, or taken again and not to be judged
					if (cube.controller == 0) {
						releases_checked++;
						releases_misplaced += cube.position[0] != row.position[0] ||
						                              cube.position[1] != row.position[1] ||
						                              cube.position[2] != row.position[2]
						                          ? 1
						                          : 0;
					}
				}
			}
		}
		std::printf("island_relay %s: answers: %llu taken, %llu of another request, %llu not found among those sent, "
		            "%llu of earlier requests set aside; releases: %llu judged, %llu "
		            "with no committed pose where the cube was shown\n",
		            p_self->scenario.c_str(),
		            (unsigned long long)answers_taken,
		            (unsigned long long)answers_of_another,
		            (unsigned long long)answers_unmatched,
		            (unsigned long long)answers_set_aside,
		            (unsigned long long)releases_checked,
		            (unsigned long long)releases_misplaced);
		double longest_unanswered = 0;
		uint64_t requests_answered = 0;
		uint64_t identities_used = 0;
		for (Participant* participant : p_participants) {
			longest_unanswered = std::max(longest_unanswered, participant->longest_unanswered);
			requests_answered += participant->requests_answered;
			identities_used += participant->identifies ? participant->request_identity : 0;
		}
		std::printf(
		    "island_relay %s: waits: %llu requests answered, %llu identities in use, the longest unanswered while "
		    "the island could answer %.1f s\n",
		    p_self->scenario.c_str(),
		    (unsigned long long)requests_answered,
		    (unsigned long long)identities_used,
		    longest_unanswered);
		if (longest_unanswered > ANSWERED_WITHIN_SECONDS) {
			co_return p_self->fail("a request with an identity was left unanswered while the island could answer");
		}
		uint64_t redirected = 0;
		uint64_t sessions_parted = 0;
		for (Participant* participant : p_participants) {
			redirected += participant->redirects.size();
			sessions_parted += participant->ended_tokens.size();
			if (participant->free_releases_refused > 0) {
				co_return p_self->fail("a release of a cube that nobody holds was refused");
			}
			if (participant->served_by_another_zone > 0) {
				co_return p_self->fail("a connection that asked for another zone was welcomed and served");
			}
			if (participant->impersonations_committed > 0) {
				co_return p_self->fail("a request was taken under a player number that is not its session's");
			}
		}
		std::printf("island_relay %s: sessions: %llu ended and started again, %llu rows left by them, %llu redirects, "
		            "%llu grabs acknowledged and not in the rows, %llu requests that landed after being refused, %llu "
		            "commits held and then refused\n",
		            p_self->scenario.c_str(),
		            (unsigned long long)sessions_parted,
		            (unsigned long long)p_self->rows_left_after_bye,
		            (unsigned long long)redirected,
		            (unsigned long long)p_self->keeps_not_in_rows,
		            (unsigned long long)p_self->landed_after_refusal,
		            (unsigned long long)observations().late_commits_refused);
		if (p_self->keeps_not_in_rows > 0) {
			co_return p_self->fail("a request was answered as committed that the rows do not have");
		}
		if (p_self->landed_after_refusal > 0 || observations().late_commits_landed > 0) {
			co_return p_self->fail("an action that was answered as not done landed afterwards");
		}
		if (p_self->rows_left_after_bye > 0) {
			co_return p_self->fail("a session ended and left a row");
		}
		if (p_self->actions_to_land_late > 0 && observations().late_commits_refused == 0) {
			co_return p_self->fail("no action's commit was held back, so nothing was settled");
		}
		if (releases_not_committed > 0) {
			co_return p_self->fail("a release was acknowledged before it was committed");
		}
		if (answers_of_another > 0 || answers_unmatched > 0) {
			co_return p_self->fail("an answer to one request was taken for the answer to another");
		}
		if (releases_misplaced > 0) {
			co_return p_self->fail("a release was acknowledged and the cube has no committed pose where it was shown");
		}
		// The one that joined late may have asked the directory while it still named a holder that was gone.
		deadline = now() + p_self->phase_seconds;
		while (p_self->late_joiner && p_participants.back()->accepted_of_held_cube == 0 && now() < deadline) {
			co_await delay(0.1);
		}
		if (p_self->late_joiner && p_participants.back()->accepted_of_held_cube == 0) {
			co_return p_self->fail("the participant that joined late was sent nothing");
		}
		if (p_self->applied_twice_seen) {
			co_return p_self->fail("the committed sequence is not the committed span's: a span was applied twice");
		}
		std::set<uint64_t> owners;
		for (int zone = 0; zone < p_self->zones; zone++) {
			Optional<Value> free_cube = co_await read_row(p_database, netphys::keys::authKey(9, zone, FREE_CUBE));
			if (free_cube.present()) {
				co_return p_self->fail("the cube that only an ungranted participant asked for has a holder");
			}
			RowsRead rows = co_await read_rows(p_database, zone, HELD_CUBE);
			if (rows.sequence != rows.span.sequence) {
				co_return p_self->fail("the committed sequence is not the committed span's: a span was applied twice");
			}
			// A zone's rows hold its own cube's poses and no other zone's.
			if (!rows.pose.empty() && position_of(rows.pose) % POSITION_STEP != zone) {
				co_return p_self->fail("a zone's rows hold a pose of another zone's cube");
			}
			if (rows.lease_owner != 0 && !owners.insert(rows.lease_owner).second) {
				co_return p_self->fail("one instance holds two zones");
			}
		}
		for (std::pair<const uint32_t, island_authority::Observations::Measured> const& zone :
		     observations().measured) {
			island_authority::Observations::Measured const& measured = zone.second;
			std::printf("island_relay %s: measure zone %u: %llu span commits sent, %llu timed out (%.0f%%); %llu "
			            "tick periods, "
			            "%llu ticks taken (time scale %.2f)\n",
			            p_self->scenario.c_str(),
			            zone.first,
			            (unsigned long long)measured.commits_sent,
			            (unsigned long long)measured.commits_timed_out,
			            measured.commits_sent == 0 ? 0.0 : 100.0 * measured.commits_timed_out / measured.commits_sent,
			            (unsigned long long)measured.timer_ticks,
			            (unsigned long long)measured.ticks_taken,
			            measured.timer_ticks == 0 ? 0.0 : (double)measured.ticks_taken / measured.timer_ticks);
			std::printf(
			    "island_relay %s: lane zone %u: %llu attempts; longer than 100 ms %llu, 250 ms %llu, 500 ms %llu, "
			    "1 s %llu; seconds in span commits %.1f, actions %.1f, reads %.1f, held %.1f\n",
			    p_self->scenario.c_str(),
			    zone.first,
			    (unsigned long long)measured.commit_attempts,
			    (unsigned long long)measured.commits_longer_than[0],
			    (unsigned long long)measured.commits_longer_than[1],
			    (unsigned long long)measured.commits_longer_than[2],
			    (unsigned long long)measured.commits_longer_than[3],
			    measured.commit_seconds,
			    measured.action_seconds,
			    measured.read_seconds,
			    measured.timer_ticks * island_authority::TICK_SECONDS);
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
		defects.commit_delay_seconds = p_self->commit_delay_seconds;
		defects.span_commit_timeout_milliseconds = p_self->span_commit_timeout_ms;
		defects.build_shown_before_commit = p_self->plant_build_before_commit;
		defects.like_duplicates_counted = p_self->plant_like_counted_twice;
		defects.wrong_zone_served = p_self->plant_wrong_zone_served;
		defects.identity_not_scoped = p_self->plant_identity_not_scoped;
		defects.written_player_accepted = p_self->plant_written_player_accepted;
		defects.refusal_not_written = p_self->plant_refusal_not_written;
		defects.actions_to_land_late = p_self->actions_to_land_late;
		defects.actions_to_hold = p_self->actions_to_hold;
		defects.held_is_quiet = p_self->held_is_quiet;
		defects.conflict_unsettled = p_self->plant_conflict_unsettled;
		defects.overlay_grant_unchecked = p_self->plant_overlay_grant_unchecked;
		defects.like_acknowledged_before_commit = p_self->plant_like_before_commit;
		defects.circle_owner_unchecked = p_self->plant_circle_owner_unchecked;
		defects.work_circle_unchecked = p_self->plant_work_circle_unchecked;
		defects.party_off_schedule = p_self->plant_party_off_schedule;
		defects.party_restarts = p_self->plant_party_restarts;
		if (p_self->scenario == "party") {
			defects.party_every_ticks = PARTY_TEST_EVERY_TICKS;
		}
		defects.span_held_past_bound = p_self->plant_span_held_past_bound;
		defects.spans_sent_at_once = p_self->spans_sent_at_once;
		defects.release_without_pose = p_self->plant_release_without_pose;
		defects.quiet_late = p_self->plant_quiet_late;
		defects.replies_unidentified = p_self->plant_replies_unidentified;
		defects.free_release_refused = p_self->plant_free_release_refused;
		defects.commit_delay_within_timeout = p_self->commit_delay_within_timeout;
		defects.miss_viewer_left_out = p_self->plant_miss == "viewer_left_out";
		defects.miss_tick_twice = p_self->plant_miss == "tick_twice";
		defects.miss_stale_after_newer = p_self->plant_miss == "stale_after_newer";
		defects.miss_unheld_cube = p_self->plant_miss == "unheld_cube";
		defects.miss_tick_zero = p_self->plant_miss == "tick_zero";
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

		if (p_self->zones < 1 || p_self->zones > (int)ISLAND_ZONE_COUNT) {
			p_self->zones = 1;
		}
		if (p_self->scenario == "two_zones" || p_self->scenario == "kill_each") {
			p_self->zones = 2;
		}
		// In zone z, A is participant 2z and B is 2z + 1. A is granted the cubes of its zone. Nobody else is
		// granted anything.
		std::vector<std::unique_ptr<Participant>> owned;
		std::vector<Participant*> participants;
		for (int zone = 0; zone < p_self->zones; zone++) {
			for (int which = 0; which < 2; which++) {
				owned.push_back(std::make_unique<Participant>());
				Participant* participant = owned.back().get();
				participants.push_back(participant);
				participant->player = (uint32_t)(1000 * zone + 101 * (which + 1));
				participant->zone = (uint32_t)zone;
				participant->asks_directory_for = (uint32_t)zone;
				participant->loss = p_self->loss;
				participant->moves_cubes = which == 0;
				participant->intrudes = which == 1;
				participant->identifies = which != 1;
				participant->requests_paused = &p_self->requests_paused;
				participant->conflict_pause =
				    p_self->actions_to_land_late > 0 || p_self->actions_to_hold > 0 ? 2.0 : 0.0;
				participant->impersonates = which == 1 ? (uint32_t)(1000 * zone + 101) : 0;
			}
			participants[2 * zone]->without_grab = p_self->plant_unheld_position;
			participants[2 * zone]->pushes_a_tick = p_self->burst;
			co_await grant(p_database, participants[2 * zone]->player, (uint32_t)zone);
		}
		if (p_self->scenario == "two_zones") {
			// It asks the directory for zone 0 and then names zone 1 in everything it sends. It is granted zone 1,
			// so only the zone it names to the wrong holder stands in its way.
			owned.push_back(std::make_unique<Participant>());
			Participant* participant = owned.back().get();
			participants.push_back(participant);
			participant->player = 909;
			participant->zone = 1;
			participant->asks_directory_for = 0;
			participant->only_asks = true;
			co_await grant(p_database, participant->player, 1);
		}
		if (p_self->scenario == "party") {
			// What an operator does at the start of a session: the seed of the party's schedule.
			Transaction seeding(p_database);
			for (;;) {
				Error failure;
				try {
					std::string seed = netphys::keys::valueU64(PARTY_SEED);
					seeding.set(key_of(island_authority::party_seed_key()), key_of(seed));
					co_await seeding.commit();
					break;
				} catch (Error& error) {
					failure = error;
				}
				co_await seeding.onError(failure);
			}
		}
		if (p_self->scenario == "build") {
			// A owns circle 7 and builds under it. B owns no circle and asks to build under circle 7. A third
			// participant owns circle 8 and, once A's build is committed, asks to build the same work under it.
			participants[0]->build_gid = 10;
			participants[0]->build_circle = 7;
			participants[0]->build_creator = 71;
			participants[0]->build_content = content_address(work_of(0xc1));
			participants[0]->build_position = 3000000;
			co_await grant_fact(p_database, "circle_owner", std::to_string(participants[0]->player), "7");
			participants[1]->build_gid = 11;
			participants[1]->build_circle = 7;
			participants[1]->build_creator = 72;
			participants[1]->build_content = content_address(work_of(0xc2));
			participants[1]->build_position = 4000000;
			owned.push_back(std::make_unique<Participant>());
			Participant* other = owned.back().get();
			participants.push_back(other);
			other->player = 404;
			other->build_gid = 12;
			other->build_circle = 8;
			other->build_creator = 81;
			// The same bytes as A's work, so the same address.
			other->build_content = content_address(work_of(0xc1));
			other->build_position = 5000000;
			other->build_after = &p_self->first_build_committed;
			co_await grant_fact(p_database, "circle_owner", "404", "8");
		}
		if (p_self->late_joiner) {
			owned.push_back(std::make_unique<Participant>());
			participants.push_back(owned.back().get());
			owned.back()->player = 303;
			owned.back()->loss = p_self->loss;
			owned.back()->joins_at = 4.0;
		}

		std::vector<Future<Void>> running;
		for (Participant* participant : participants) {
			running.push_back(run_participant(p_self, participant));
		}
		bool passed = co_await judge(p_self, p_database, participants);
		for (size_t index = 0; index < participants.size(); index++) {
			running[index].cancel();
			disconnect(participants[index]);
		}
		// The tester clears the database next and then looks for a key. An instance that ends on finding its lease
		// gone would be recruited again and would write a lease, so recruitment stops here.
		const_cast<ServerKnobs*>(SERVER_KNOBS)->ISLAND_AUTHORITY_ENABLED = false;
		planted_defects() = island_authority::PlantedDefects{};
		// And no instance that stood by takes the island the clearing frees.
		planted_defects().standbys_wait = true;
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

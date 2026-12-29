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

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <deque>
#include <functional>
#include <limits>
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

using island_authority::CommittedSpan;
using island_authority::CubeAcross;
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
constexpr double SAME_MOMENT_SECONDS = 0.001;
// Two ticks of an island further apart than this, and it stood in between.
constexpr double STOOD_SECONDS = 2.5 * island_authority::TICK_SECONDS;
// A neighbour's state is held for this long after it came. The holder counts ticks of its timer, which fire late and
// never early, from the one before the state came.
constexpr double HELD_SECONDS = island_authority::NEIGHBOUR_HELD_TICKS * island_authority::TICK_SECONDS;
constexpr double HELD_SLACK_SECONDS = island_authority::TICK_SECONDS + 0.1;
// An instance that has just taken an island has read its neighbours' rows after this long at most.
constexpr double FIRST_READING_SECONDS = 5.0;
// How long after an island has a new holder a state of the old one may still be on its way.
constexpr double HANDOVER_SECONDS = 1.0;
constexpr int64_t INTRUDER_POSITION = -777000000;
constexpr uint64_t SECOND_HOLDER = 0x5ec0d401de7;
// The cube A holds and moves for the whole run, and the one it moves and lets go at the start, which is then a
// cube with a pose that nobody holds.
constexpr uint32_t HELD_CUBE = 1;
constexpr uint32_t RELEASED_CUBE = 2;
constexpr int RELEASED_CUBE_PUSHES = 8;
// A player has one session, the one welcomed last, so everybody who is to see A is a player with a cube of their own.
constexpr uint32_t WATCHER_CUBE = 6;
constexpr uint32_t LATE_JOINER_CUBE = 7;
constexpr uint32_t COMES_BACK_CUBE = 8;
// A cube nobody holds, which the intruder asks for under another's player number.
constexpr uint32_t IMPERSONATED_CUBE = 4;
// The answer DENIED, as the authority numbers its answers.
constexpr uint8_t ANSWER_DENIED = 1;
// A request with an identity is answered within this, or its session ends, while its island can answer: an action
// ahead of it and its own, each with its settling (2 s and 2 s), and the client's longest wait before it asks again.
// Where a push has its sender's tick in the packet.
constexpr int PUSH_TICK_OFFSET = 62 + (int)island_authority::PROP_TICK_IN_PAYLOAD;
constexpr double ANSWERED_WITHIN_SECONDS = 9.0;
// The builds that a test puts in the rows have gids from this one on, and stand 100 km away.
constexpr uint32_t BUILT_BEFORE = 100000;
// A participant that pushes for cubes that never were counts up from this gid.
constexpr uint32_t STRAY_CUBE = 1000000;
constexpr int64_t BUILT_BEFORE_POSITION = 100000000000;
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

// One pose of a neighbouring island's cube that a participant accepted.
struct AcceptedAcross {
	std::string viewer;
	uint32_t zone = 0;
	uint32_t gid = 0;
	uint64_t stamp = 0; // of the neighbour's tick
	int64_t position = 0;
};

struct Participant {
	// The script.
	uint32_t player = 0;
	uint32_t zone = 0; // the zone it names in what it sends
	uint32_t asks_directory_for = 0; // the zone whose holder it connects to; the same, but for the one that errs
	bool moves_cubes = false; // A: move a cube and let it go, then hold the other and move it for good
	bool intrudes = false; // the intruder: push a position for the cube A holds, and ask for a cube it is not granted
	bool pushes_strays = false; // and pushes for cubes that never were, one after another
	uint64_t strays_pushed = 0;
	bool only_asks = false; // the one that names another zone: it asks to grab, and pushes
	bool without_grab = false; // planted: A never grabs the cube it moves
	uint32_t held_cube = HELD_CUBE; // the cube it holds and moves for good
	uint32_t released_cube = RELEASED_CUBE; // the cube it moves and lets go first
	bool releases_first = true;
	// Where it carries its cube, when it does not just count its pushes: from one place to another along x at
	// a walking pace, once, or there and back for good.
	int64_t zone_apart = ZONE_APART; // how far each zone's participants stand from the zone before
	bool walks = false;
	int64_t walks_from = 0;
	int64_t walks_to = 0;
	bool walks_back = false;
	const bool* jump_when = nullptr; // from when this is true its cube is somewhere else, in one push
	int64_t jumps_to = 0;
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
	uint64_t stamped = 0; // the tick it has written in its newest push: one more for each
	int byes_to_send = 0; // one in each step, from five seconds after it connected
	double pushes_late = 0; // the share of its pushes that leave one to three ticks late, behind newer ones
	double pushes_twice = 0; // the share that leave now and again one to three ticks later
	std::vector<std::pair<double, std::vector<uint8_t>>> pushes_kept; // when each is to leave
	double loss = 0; // the share of datagrams that never reach it
	double joins_at = 0;
	// It leaves its connection without a word, once when it holds its cube and once with its HELLO unanswered, and
	// opens another from the same address that says no HELLO: whatever that one is handed was the first one's.
	bool comes_back = false;
	bool stands_in = false; // the connection it has now is the second
	int came_back = 0;
	double stands_in_until = 0;
	uint64_t taken_for_another = 0;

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
	// Cubes of a neighbouring island. That island's epoch is not on this participant's wire, so it keeps the newest
	// tick by zone and cube. When the island has a new holder its ticks go back by at most the durability window, and
	// for that long the cube stands still here.
	std::map<std::pair<uint32_t, uint32_t>, uint64_t> newest_stamp_across;
	std::vector<AcceptedAcross> accepted_across;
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
	uint64_t across_beyond = 0; // it was handed a held cube of another island that is past where it sees
	uint64_t across_twice = 0; // it was handed a cube of another island more than once in a tick
	uint64_t across_wrong = 0; // it was handed a cube the other island did not have so at the tick it is stamped with
	uint64_t across_stale = 0; // the state it was handed of the other island is not the newest that had come
	uint64_t across_unsent = 0; // a holder did not send the state of a tick to an island that is near, whole
	uint64_t across_needless = 0; // a holder sent cubes to an island that has nothing near them
	uint64_t across_deposed = 0; // a state was handed that is of an instance which had lost its island
	uint64_t halo1_stale = 0; // the rows that say who is near were older than the durability window, or were never so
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
		       usurped + resumed_wrong + nowhere_handed;
	}
	// Viewer-ticks of viewers that stand nowhere while their island, or a neighbour whose state was there, had a cube
	// to show; and the cubes, of any island, that such a viewer was handed.
	uint64_t nowhere = 0;
	uint64_t nowhere_handed = 0;
	uint64_t misses_across() const {
		return across + across_beyond + across_twice + across_wrong + across_stale + across_unsent + across_needless +
		       across_deposed + halo1_stale + readings_overdue + readings_needless;
	}
	uint64_t misses() const { return misses_within() + misses_across(); }
	// That a run was at a boundary at all: viewer-ticks in which a viewer sees another island's cube, in which one
	// is kept past 50 m, and in which one comes in or goes out by distance. And how many messages the holders
	// sent each other.
	uint64_t across_seen = 0;
	uint64_t across_in_band = 0;
	uint64_t across_entered = 0;
	uint64_t across_left = 0;
	uint64_t messages = 0;
	uint64_t cubes_sent = 0;
	// For each delivered tick that has a neighbour's state: how many ticks that is behind the newest tick the
	// neighbour had shown its own viewers. More than one is late, and is laid to the messages the test held back, to
	// the simulated network, or to there being none: the neighbour has nothing near any more, or a new holder. And
	// viewer-ticks in which another island's cube was near by its newest tick, and no state of that island was there:
	// its holder silent, its message lost, or the exchange not open yet.
	std::vector<uint64_t> behind;
	uint64_t late_by_test = 0;
	uint64_t late_by_network = 0;
	uint64_t none_sent = 0;
	uint64_t without_state = 0;
	std::vector<double> without_state_at;
	// Of the messages, those that a jump alone was the cause of. And by ring: for how long a neighbour's nearest cube
	// stood in it, how often its rows were read then, and how often it came into it; and readings that came later than
	// their ring's period or oftener than it.
	uint64_t jump_messages = 0;
	double ring_seconds[island_authority::RING_MOST + 1] = {};
	uint64_t ring_readings[island_authority::RING_MOST + 1] = {};
	uint64_t ring_entered[island_authority::RING_MOST + 1] = {};
	// The times an island stood at its durability bound; longer times between two ticks that the bound doesn't
	// explain; and the readings made in a stand and on the first tick after one. Then every reading by whether it
	// could be held to its ring, and how much later than its period the latest came.
	uint64_t stands = 0;
	uint64_t gaps_unexplained = 0;
	uint64_t readings_standing = 0;
	uint64_t readings_after_stand = 0;
	uint64_t readings_judged = 0;
	uint64_t readings_unjudged = 0;
	uint64_t readings_unjudged_standing = 0;
	double reading_latest = 0;
	std::string first_overdue;
	uint64_t readings_overdue = 0;
	uint64_t readings_needless = 0;
	uint64_t rows_behind_most = 0;
	double reading_age_most = 0;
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

// The oracle. The world is every island's cubes, each where its own island had it: the viewer's island at the tick
// that is judged, and another island at the one of its ticks whose state was the newest to have come (check_visibility
// says which, by the messages that came), with the cubes that were near by halo 1. Where each cube was at that tick is
// the island's own record. So a distance is always from the viewer at the tick that is delivered to the cube at the
// tick that is stamped on it, and the 50 m and 52 m lines are drawn on that pair. A viewer stands at the cube with the
// lowest gid that its player controls, and sees every cube of the world, held or at rest, within halo 0 of there by
// world-space distance (NetphysVisCheck.h: in at 50 m, kept to 52 m once seen), whichever island holds it. A viewer
// whose player controls no cube stands nowhere and sees nothing. `r_seen` is what the oracle said
// this viewer saw at its island's tick before, by zone and gid.
struct OracleSees {
	std::vector<CubeSeen> own; // of the viewer's island, by gid
	std::vector<CubeAcross> across; // of other islands, by zone and gid
	std::set<std::pair<uint32_t, uint32_t>> across_hidden; // held cubes of other islands that it does not see
	uint64_t across_in_band = 0;
	uint64_t hid = 0;
	uint64_t kept_in_band = 0;
	bool nowhere = false; // the viewer stands nowhere, and there was something to hide from it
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
			bool seen = false;
			sees.nowhere = !stands.has_value();
			if (stands.has_value()) {
				bool before = r_seen.contains({ island.first, cube.gid });
				netphys::vischeck::Peer peer{ cube.gid, point_of(cube), 0, before };
				seen = netphys::vischeck::sees(*stands, peer, 0);
				if (seen && !netphys::vischeck::withinUm(*stands, peer.point, netphys::vischeck::HALO0_ENTER_UM)) {
					(own ? sees.kept_in_band : sees.across_in_band)++;
				}
			}
			if (!seen) {
				sees.hid += own ? 1 : 0;
				if (!own) {
					sees.across_hidden.insert({ island.first, cube.gid });
				}
				continue;
			}
			now_seen.insert({ island.first, cube.gid });
			if (own) {
				sees.own.push_back(cube);
			} else {
				sees.across.push_back(CubeAcross{ island.first, island.second->tick, cube });
			}
		}
	}
	r_seen = now_seen;
	return sees;
}

// What a viewer was handed of other islands, held against what the oracle says it sees of them.
void judge_across(std::vector<CubeAcross> const& p_handed,
                  OracleSees const& p_sees,
                  std::map<uint32_t, const TickPositions*> const& p_world,
                  VisVerdict& r_verdict) {
	for (CubeAcross const& cube : p_sees.across) {
		int64_t times = std::count(p_handed.begin(), p_handed.end(), cube);
		if (times == 0) {
			r_verdict.across++;
		} else if (times > 1) {
			r_verdict.across_twice++;
		}
	}
	for (CubeAcross const& given : p_handed) {
		if (std::find(p_sees.across.begin(), p_sees.across.end(), given) != p_sees.across.end()) {
			continue;
		}
		bool held = false;
		std::map<uint32_t, const TickPositions*>::const_iterator island = p_world.find(given.zone);
		if (island != p_world.end() && island->second->tick == given.tick) {
			for (CubeSeen const& cube : island->second->cubes) {
				held = held || cube == given.cube;
			}
		}
		(held ? r_verdict.across_beyond : r_verdict.across_wrong)++;
	}
}

std::vector<const TickPositions*>::const_iterator tick_after(std::vector<const TickPositions*> const& p_ticks,
                                                             double p_at) {
	return std::upper_bound(p_ticks.begin(), p_ticks.end(), p_at, [](double p_moment, const TickPositions* p_tick) {
		return p_moment < p_tick->at;
	});
}

// The newest tick an island had delivered at a moment, or 0.
uint64_t newest_tick_at(std::vector<const TickPositions*> const& p_ticks, double p_at) {
	std::vector<const TickPositions*>::const_iterator after = tick_after(p_ticks, p_at);
	return after == p_ticks.begin() ? 0 : (*std::prev(after))->tick;
}

// An island's cubes that are to be sent to another island, by gid: those within halo 1 of what its
// holder knew of the other's, and those that jumped lately.
std::vector<uint32_t> gids_near(TickPositions const& p_island,
                                TickPositions const& p_other,
                                std::set<uint32_t> const& p_jumped) {
	std::vector<uint32_t> near;
	for (CubeSeen const& cube : p_island.cubes) {
		bool is_near = p_jumped.contains(cube.gid);
		for (CubeSeen const& other : p_other.cubes) {
			is_near = is_near ||
			          netphys::vischeck::withinUm(point_of(cube), point_of(other), island_authority::HALO1_MICROMETRES);
		}
		if (is_near) {
			near.push_back(cube.gid);
		}
	}
	return near;
}

// The cubes of an island that the holder of another knew of: all that its rows had at a reading, and those that a
// live state had.
TickPositions known_cubes(const TickPositions* p_read,
                          const TickPositions* p_live,
                          std::vector<uint32_t> const& p_live_gids) {
	TickPositions known;
	if (p_read != nullptr) {
		known.cubes = p_read->cubes;
	}
	if (p_live != nullptr) {
		for (CubeSeen const& cube : p_live->cubes) {
			if (std::find(p_live_gids.begin(), p_live_gids.end(), cube.gid) != p_live_gids.end()) {
				known.cubes.push_back(cube);
			}
		}
	}
	return known;
}

// The ring that the nearest pair of the two islands' shown cubes is apart by.
uint32_t ring_between(TickPositions const& p_island, TickPositions const& p_known) {
	uint32_t ring = island_authority::RING_MOST;
	for (CubeSeen const& cube : p_island.cubes) {
		for (CubeSeen const& other : p_known.cubes) {
			ring = std::min(
			    ring, island_authority::ring_of(island_authority::micrometres_between(cube.position, other.position)));
		}
	}
	return ring;
}

// When each instance's island stood at its durability bound: from a tick that is the window past the last committed
// one, to the next tick it took. The tick before and the tick after are not of the stand.
struct Stands {
	std::map<uint64_t, std::vector<std::pair<double, double>>> of; // by instance, in the order of time
	uint64_t count = 0;
	uint64_t gaps_unexplained = 0;

	explicit Stands(island_authority::Observations const& p_observed) {
		std::map<uint64_t, const TickPositions*> last;
		for (TickPositions const& tick : p_observed.positions) {
			const TickPositions*& before = last[tick.owner];
			if (before != nullptr && tick.at - before->at > STOOD_SECONDS && before->epoch == tick.epoch &&
			    before->zone == tick.zone) {
				if (at_bound(*before)) {
					of[tick.owner].emplace_back(before->at, tick.at);
					count++;
				} else {
					gaps_unexplained++;
				}
			}
			before = &tick;
		}
		for (std::pair<const uint64_t, const TickPositions*> const& entry : last) {
			if (at_bound(*entry.second)) {
				of[entry.first].emplace_back(entry.second->at, std::numeric_limits<double>::max());
			}
		}
	}
	static bool at_bound(TickPositions const& p_tick) {
		return p_tick.tick >= p_tick.committed_tick + island_authority::DURABILITY_WINDOW_TICKS;
	}
	bool standing(uint64_t p_owner, double p_at) const {
		std::map<uint64_t, std::vector<std::pair<double, double>>>::const_iterator found = of.find(p_owner);
		return found != of.end() && std::any_of(found->second.begin(),
		                                        found->second.end(),
		                                        [p_at](std::pair<double, double> const& p_stand) {
			                                        return p_at > p_stand.first && p_at < p_stand.second;
		                                        });
	}
	bool first_after(uint64_t p_owner, double p_at) const {
		std::map<uint64_t, std::vector<std::pair<double, double>>>::const_iterator found = of.find(p_owner);
		return found != of.end() &&
		       std::any_of(found->second.begin(),
		                   found->second.end(),
		                   [p_at](std::pair<double, double> const& p_stand) { return p_at == p_stand.second; });
	}
};

// For each tick of an island, the cubes that jumped, or were first shown, in the last JUMP_TOLD_TICKS ticks under its
// holder, by the island's own record. The ticks before `r_from` are too near the start of the record to say.
std::map<TickOf, std::set<uint32_t>> jumped_lately(std::vector<const TickPositions*> const& p_ticks, TickOf& r_from) {
	std::map<TickOf, std::set<uint32_t>> lately;
	std::map<uint32_t, uint64_t> jumped_at;
	const TickPositions* before = nullptr;
	for (const TickPositions* tick : p_ticks) {
		if (before != nullptr && before->epoch != tick->epoch) {
			before = nullptr;
			jumped_at.clear();
		}
		for (CubeSeen const& cube : tick->cubes) {
			bool stood = false;
			for (size_t index = 0; before != nullptr && index < before->cubes.size(); index++) {
				CubeSeen const& was = before->cubes[index];
				stood = stood ||
				        (was.gid == cube.gid && island_authority::micrometres_between(was.position, cube.position) <=
				                                    (double)island_authority::WALKED_MOST_MICROMETRES_A_TICK);
			}
			if (!stood) {
				jumped_at[cube.gid] = tick->tick;
			}
			if (tick->tick < jumped_at[cube.gid] + island_authority::JUMP_TOLD_TICKS) {
				lately[{ tick->zone, tick->epoch, tick->tick }].insert(cube.gid);
			}
		}
		before = tick;
	}
	if (!p_ticks.empty()) {
		r_from = TickOf{ p_ticks.front()->zone,
			             p_ticks.front()->epoch,
			             p_ticks.front()->tick + island_authority::JUMP_TOLD_TICKS };
	}
	return lately;
}

// The newest state that has come of an island, whatever order they came in.
struct Newest {
	const island_authority::FeedArrival* state = nullptr;
	void take(const island_authority::FeedArrival* p_arrival) {
		if (state == nullptr || std::tie(p_arrival->epoch, p_arrival->tick) >= std::tie(state->epoch, state->tick)) {
			state = p_arrival;
		}
	}
};

// Holds each reading of a neighbour's rows to the ring the neighbour stood in, whether the reader's island stood still
// or not. The ring is worked out here, and what the reader took it for isn't asked: its cubes are those of the last
// tick it took, and stay there while it stands; the neighbour's are those of the rows that the reading before brought
// back and of the newest state that had come. A state that came in the very moment, or that is about to be dropped, may
// be known or not, so there is a nearest ring and a farthest.
void judge_readings(island_authority::Observations const& p_observed,
                    std::map<TickOf, const TickPositions*> const& p_delivered_at,
                    Stands const& p_stands,
                    VisVerdict& r_verdict) {
	using Holding = std::tuple<uint32_t, uint64_t, uint64_t>; // the island, its lease's epoch, and the instance
	std::map<Holding, std::vector<const TickPositions*>> own_ticks;
	for (TickPositions const& tick : p_observed.positions) {
		own_ticks[{ tick.zone, tick.epoch, tick.owner }].push_back(&tick);
	}
	std::map<std::pair<uint64_t, uint32_t>, std::vector<const island_authority::FeedArrival*>> came_to;
	for (island_authority::FeedArrival const& arrival : p_observed.arrivals) {
		came_to[{ arrival.to_owner, arrival.zone }].push_back(&arrival);
	}
	std::map<std::pair<Holding, uint32_t>, std::vector<const island_authority::RingReading*>> readings_of;
	for (island_authority::RingReading const& reading : p_observed.readings) {
		readings_of[{ Holding{ reading.of_zone, reading.of_epoch, reading.owner }, reading.zone }].push_back(&reading);
	}
	constexpr double TICK = island_authority::TICK_SECONDS;
	for (std::pair<const std::pair<Holding, uint32_t>, std::vector<const island_authority::RingReading*>> const& entry :
	     readings_of) {
		std::vector<const TickPositions*> const& own = own_ticks[entry.first.first];
		std::vector<const island_authority::FeedArrival*> const& came =
		    came_to[{ std::get<2>(entry.first.first), entry.first.second }];
		std::vector<const island_authority::RingReading*> const& readings = entry.second;
		const island_authority::RingReading* rows = nullptr; // the last one that was answered
		uint64_t newest_lease = 0;
		size_t arrived = 0;
		for (size_t index = 0; index < readings.size(); index++) {
			island_authority::RingReading const& before = *readings[index];
			rows = before.answered ? &before : rows;
			const island_authority::RingReading* next = index + 1 < readings.size() ? readings[index + 1] : nullptr;
			// With no reading after it, it is held to the last tick the island took: one was due by then or not.
			double until = next != nullptr ? next->asked_at : own.empty() ? 0 : own.back()->at;
			bool standing = p_stands.standing(before.owner, until);
			std::map<TickOf, const TickPositions*>::const_iterator read =
			    rows == nullptr ? p_delivered_at.end()
			                    : p_delivered_at.find({ entry.first.second, rows->epoch, rows->tick });
			if (own.empty() || own.front()->at > before.asked_at || read == p_delivered_at.end()) {
				// Before the instance's first tick, or the rows are of a tick from before the record began.
				r_verdict.readings_unjudged += next != nullptr ? 1 : 0;
				r_verdict.readings_unjudged_standing += next != nullptr && standing ? 1 : 0;
				continue;
			}
			// The nearest and the farthest ring at a moment.
			std::function<std::pair<uint32_t, uint32_t>(double)> rings_at = [&](double p_at) {
				std::vector<const TickPositions*>::const_iterator after =
				    std::upper_bound(own.begin(), own.end(), p_at, [](double p_moment, const TickPositions* p_tick) {
					    return p_moment < p_tick->at;
				    });
				TickPositions const& mine = after == own.begin() ? *own.front() : **std::prev(after);
				Newest certain;
				Newest possible;
				for (const island_authority::FeedArrival* arrival : came) {
					if (arrival->at > p_at || arrival->at < p_at - HELD_SECONDS - HELD_SLACK_SECONDS) {
						continue;
					}
					possible.take(arrival);
					if (arrival->at < p_at) {
						certain.take(arrival);
					}
				}
				uint32_t from_rows = ring_between(mine, known_cubes(read->second, nullptr, {}));
				uint32_t nearest = from_rows;
				uint32_t farthest = from_rows;
				bool holds = certain.state != nullptr && certain.state->epoch >= rows->lease_epoch &&
				             p_at - certain.state->at < HELD_SECONDS - TICK;
				for (Newest const& candidate : { certain, possible }) {
					if (candidate.state != nullptr) {
						std::map<TickOf, const TickPositions*>::const_iterator sent = p_delivered_at.find(
						    { candidate.state->zone, candidate.state->epoch, candidate.state->tick });
						if (sent != p_delivered_at.end()) {
							uint32_t with_it =
							    ring_between(mine, known_cubes(read->second, sent->second, candidate.state->gids));
							nearest = std::min(nearest, with_it);
							farthest = holds && candidate.state == certain.state ? with_it : farthest;
						}
					}
				}
				return std::pair<uint32_t, uint32_t>{ nearest, farthest };
			};
			// From the moment the reading before ended, at each tick and each state that came: the ring the neighbour
			// is known to have been in. A nearer one counts until the next reading, also when the state that told of
			// it has been dropped since.
			std::vector<double> moments;
			if (before.ended_at < until) {
				moments.push_back(before.ended_at);
			}
			for (const TickPositions* tick : own) {
				if (tick->at > before.ended_at && tick->at < until) {
					moments.push_back(tick->at);
				}
			}
			for (const island_authority::FeedArrival* arrival : came) {
				if (arrival->at > before.ended_at && arrival->at < until) {
					moments.push_back(arrival->at);
				}
			}
			std::sort(moments.begin(), moments.end());
			std::vector<std::pair<uint32_t, uint32_t>> rings;
			uint32_t nearest_of_all = rings_at(until).first;
			for (double moment : moments) {
				rings.push_back(rings_at(moment));
				nearest_of_all = std::min(nearest_of_all, rings.back().first);
			}
			// Early: a reading comes a period after the one before it, and a timer may have been a tick late once. What
			// has a newer lease than the rows had is read at once.
			for (; arrived < came.size() && came[arrived]->at <= until; arrived++) {
				newest_lease = std::max(newest_lease, came[arrived]->epoch);
			}
			if (next != nullptr) {
				r_verdict.readings_judged++;
				double least = (double)(island_authority::ring_every_ticks(nearest_of_all) - 1) * TICK;
				if (newest_lease <= rows->lease_epoch && until - before.asked_at + SAME_MOMENT_SECONDS < least) {
					r_verdict.readings_needless++;
				}
			}
			// Late: the next one is due a period of the nearest ring so far after the one before was asked for.
			uint32_t ring = island_authority::RING_MOST;
			for (size_t moment = 0; moment < moments.size(); moment++) {
				ring = std::min(ring, rings[moment].second);
				double due = std::max(moments[moment],
				                      before.asked_at + (double)island_authority::ring_every_ticks(ring) * TICK);
				if (moment + 1 < moments.size() && due > moments[moment + 1]) {
					continue; // a nearer ring may count before it is due
				}
				r_verdict.reading_latest = std::max(r_verdict.reading_latest, until - due);
				if (until - due > 2 * TICK + HELD_SLACK_SECONDS) {
					r_verdict.readings_overdue++;
					if (r_verdict.first_overdue.empty()) {
						r_verdict.first_overdue = format("zone %u's reading of zone %u asked for at %.3f as ring %u "
						                                 "and ended at %.3f was due again at "
						                                 "%.3f in ring %u, and %s at %.3f",
						                                 before.of_zone,
						                                 before.zone,
						                                 before.asked_at,
						                                 before.ring,
						                                 before.ended_at,
						                                 due,
						                                 ring,
						                                 next != nullptr ? "came" : "the island's last tick was",
						                                 until);
					}
				}
				break;
			}
		}
	}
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
	// Every tick an island delivered, to find the one a neighbour's state is of; and each island's ticks in the order
	// they were delivered, to find the newest one when a reading began.
	std::map<TickOf, const TickPositions*> delivered_at;
	std::map<uint32_t, std::vector<const TickPositions*>> delivered_in;
	for (TickPositions const& positions : observed.positions) {
		delivered_at[{ positions.zone, positions.epoch, positions.tick }] = &positions;
		delivered_in[positions.zone].push_back(&positions);
	}
	std::map<uint32_t, std::map<std::string, std::set<std::pair<uint32_t, uint32_t>>>> hidden_before;
	// The messages between holders. Each is held against the sender's own record: it has the cubes that were within
	// halo 1 of a cube of the island it goes to, by the reading that was made of it, and it has some.
	std::map<uint32_t, std::map<TickOf, std::set<uint32_t>>> jumped;
	std::map<uint32_t, TickOf> jumps_known_from;
	for (std::pair<const uint32_t, std::vector<const TickPositions*>> const& island : delivered_in) {
		jumped[island.first] = jumped_lately(island.second, jumps_known_from[island.first]);
	}
	std::map<std::tuple<uint32_t, uint64_t, uint64_t, uint32_t>, std::vector<uint32_t>> sent_first;
	std::set<std::pair<uint32_t, uint64_t>> held_by_test;
	for (island_authority::FeedMessage const& message : observed.messages) {
		verdict.messages++;
		verdict.cubes_sent += message.gids.size();
		sent_first.try_emplace({ message.zone, message.epoch, message.tick, message.to_zone }, message.gids);
		if (message.held_by_test) {
			held_by_test.insert({ message.zone, message.tick });
		}
		std::map<TickOf, const TickPositions*>::const_iterator shown =
		    delivered_at.find({ message.zone, message.epoch, message.tick });
		std::map<TickOf, const TickPositions*>::const_iterator read =
		    delivered_at.find({ message.to_zone, message.reading_epoch, message.reading_tick });
		std::map<TickOf, const TickPositions*>::const_iterator live =
		    delivered_at.find({ message.to_zone, message.live_epoch, message.live_tick });
		TickOf of_message{ message.zone, message.epoch, message.tick };
		if (shown == delivered_at.end() || of_message < jumps_known_from[message.zone]) {
			continue; // from before the record began, or too near its start to say what had jumped
		}
		TickPositions known = known_cubes(read == delivered_at.end() ? nullptr : read->second,
		                                  live == delivered_at.end() ? nullptr : live->second,
		                                  message.live_gids);
		std::vector<uint32_t> near = gids_near(*shown->second, known, jumped[message.zone][of_message]);
		verdict.jump_messages += near != gids_near(*shown->second, known, {}) ? 1 : 0;
		if (near.empty()) {
			verdict.across_needless++;
		} else if (message.gids != near) {
			verdict.across_unsent++;
		}
	}
	std::map<std::pair<uint64_t, uint32_t>, std::deque<const island_authority::FeedArrival*>> came_to;
	for (island_authority::FeedArrival const& arrival : observed.arrivals) {
		came_to[{ arrival.to_owner, arrival.zone }].push_back(&arrival);
	}
	std::map<std::pair<uint64_t, uint32_t>, std::pair<Newest, Newest>> newest_of;
	// The readings of each neighbour by each instance, in the order they were asked for.
	std::map<std::pair<uint64_t, uint32_t>, std::vector<const island_authority::RingReading*>> readings_of;
	for (island_authority::RingReading const& reading : observed.readings) {
		readings_of[{ reading.owner, reading.zone }].push_back(&reading);
	}
	std::map<std::pair<uint64_t, uint32_t>, size_t> reading_at;
	std::map<std::pair<uint64_t, uint32_t>, std::pair<double, uint32_t>> ring_before; // when, and which
	Stands stands(observed);
	verdict.stands = stands.count;
	verdict.gaps_unexplained = stands.gaps_unexplained;
	std::map<uint64_t, double> first_tick_of; // by instance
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
		std::map<uint32_t, const TickPositions*> world;
		world[positions.zone] = &positions;
		std::map<uint32_t, TickPositions> near_of; // each neighbour's cubes that its message had, where it had them
		std::set<uint32_t> stated;
		for (island_authority::NeighbourStated const& neighbour : positions.neighbours) {
			stated.insert(neighbour.zone);
			std::vector<const TickPositions*> const& ticks = delivered_in[neighbour.zone];
			// Halo 1: by the durability window an island's rows are at most that far behind what it has delivered at
			// any moment, and the reading is of the rows at a moment after it began.
			uint64_t newest_read = newest_tick_at(ticks, neighbour.read_started);
			uint64_t rows_behind = newest_read > neighbour.tick ? newest_read - neighbour.tick : 0;
			verdict.rows_behind_most = std::max(verdict.rows_behind_most, rows_behind);
			verdict.reading_age_most = std::max(verdict.reading_age_most, positions.at - neighbour.read_started);
			std::map<TickOf, const TickPositions*>::const_iterator read =
			    delivered_at.find({ neighbour.zone, neighbour.epoch, neighbour.tick });
			// The islands tick before the run begins to record. A state from then is one nobody can hold it against.
			bool recorded = !ticks.empty() && std::tie(neighbour.epoch, neighbour.tick) >=
			                                      std::tie(ticks.front()->epoch, ticks.front()->tick);
			if (rows_behind > island_authority::DURABILITY_WINDOW_TICKS || (recorded && read == delivered_at.end())) {
				verdict.halo1_stale++;
			}
			// Halo 0: the newest state that had come when this tick was delivered, by epoch and tick and not by when
			// it came. A state that came in the very moment of the tick may be in it or not.
			std::deque<const island_authority::FeedArrival*>& came = came_to[{ positions.owner, neighbour.zone }];
			std::pair<Newest, Newest>& newest_came = newest_of[{ positions.owner, neighbour.zone }];
			for (; !came.empty() && came.front()->at <= positions.at; came.pop_front()) {
				if (came.front()->at < positions.at) {
					newest_came.first.take(came.front());
				}
				newest_came.second.take(came.front());
			}
			const island_authority::FeedArrival* handed_from = nullptr;
			for (Newest const& candidate : { newest_came.first, newest_came.second }) {
				if (candidate.state != nullptr && neighbour.live && candidate.state->epoch == neighbour.live_epoch &&
				    candidate.state->tick == neighbour.live_tick) {
					handed_from = candidate.state;
				}
			}
			const island_authority::FeedArrival* certain = newest_came.first.state;
			// What came before the instance had the island isn't its to hand on. Its first tick is a period after that.
			std::map<uint64_t, double>::const_iterator first_tick = first_tick_of.find(positions.owner);
			double began_at = (first_tick == first_tick_of.end() ? positions.at : first_tick->second) -
			                  island_authority::TICK_SECONDS + SAME_MOMENT_SECONDS;
			// `first` is behind by what came in this moment, and catches up before the next tick.
			newest_came.first = newest_came.second;
			if (neighbour.live) {
				if (handed_from == nullptr || positions.at - handed_from->at > HELD_SECONDS + HELD_SLACK_SECONDS) {
					verdict.across_stale++;
				}
			} else if (certain != nullptr && certain->at > began_at && positions.at - certain->at < HELD_SECONDS &&
			           certain->epoch >= neighbour.lease_epoch) {
				verdict.across_stale++; // a state had come, was not too old, and was not handed
			}
			if (neighbour.live) {
				uint64_t newest_shown = newest_tick_at(ticks, positions.at);
				uint64_t behind = newest_shown > neighbour.live_tick ? newest_shown - neighbour.live_tick : 0;
				verdict.behind.push_back(behind);
				if (behind > 1) {
					// Why the newest of those between that were sent isn't here. One that was here is a miss.
					bool by_test = false;
					bool by_network = false;
					std::vector<const TickPositions*>::const_iterator between = tick_after(ticks, positions.at);
					std::advance(between, between - ticks.begin() > 1 ? -2 : -1);
					for (; (*between)->epoch == neighbour.live_epoch && (*between)->tick > neighbour.live_tick;
					     --between) {
						std::tuple<uint32_t, uint64_t, uint64_t, uint32_t> key{
							neighbour.zone, (*between)->epoch, (*between)->tick, positions.zone
						};
						if (sent_first.contains(key)) {
							bool held = held_by_test.contains({ neighbour.zone, (*between)->tick });
							by_test = by_test || held;
							by_network = by_network || !held;
						}
						if (between == ticks.begin()) {
							break;
						}
					}
					(by_test ? verdict.late_by_test : by_network ? verdict.late_by_network : verdict.none_sent)++;
				}
				if (neighbour.zone < p_holders.size()) {
					for (Holder const& holder : p_holders[neighbour.zone]) {
						if (holder.epoch > neighbour.live_epoch && positions.at > holder.since + HANDOVER_SECONDS) {
							verdict.across_deposed++;
							break;
						}
					}
				}
				std::map<TickOf, const TickPositions*>::const_iterator found =
				    delivered_at.find({ neighbour.zone, neighbour.live_epoch, neighbour.live_tick });
				if (found != delivered_at.end()) {
					TickPositions& shown = near_of[neighbour.zone];
					shown = *found->second;
					if (handed_from != nullptr) {
						std::erase_if(shown.cubes, [handed_from](CubeSeen const& p_cube) {
							return std::find(handed_from->gids.begin(), handed_from->gids.end(), p_cube.gid) ==
							       handed_from->gids.end();
						});
					}
					world[neighbour.zone] = &shown;
				} else {
					verdict.across_stale++; // a state the island never delivered
				}
			} else if (!ticks.empty() && newest_tick_at(ticks, positions.at) != 0) {
				// No state is there. Whether a viewer would have seen something of the island is counted, not judged.
				std::vector<const TickPositions*>::const_iterator after = tick_after(ticks, positions.at);
				TickPositions const& newest = **std::prev(after);
				for (uint32_t player : positions.viewer_players) {
					std::map<uint32_t, const TickPositions*> as_it_is{ { positions.zone, &positions },
						                                               { neighbour.zone, &newest } };
					std::set<std::pair<uint32_t, uint32_t>> nothing;
					if (!oracle_sees(positions, as_it_is, player, nothing).across.empty()) {
						verdict.without_state++;
						verdict.without_state_at.push_back(positions.at);
					}
				}
			}

			// What the holder knew of the neighbour at this tick. By it, what this tick is to be sent to the
			// neighbour's holder, and which ring the neighbour stands in.
			TickPositions known =
			    known_cubes(read == delivered_at.end() ? nullptr : read->second, nullptr, std::vector<uint32_t>());
			if (near_of.contains(neighbour.zone)) {
				known.cubes.insert(
				    known.cubes.end(), near_of[neighbour.zone].cubes.begin(), near_of[neighbour.zone].cubes.end());
			}
			if (neighbour.lease_owner != 0 && neighbour.lease_owner != positions.owner &&
			    !(at < jumps_known_from[positions.zone])) {
				std::vector<uint32_t> near = gids_near(positions, known, jumped[positions.zone][at]);
				std::map<std::tuple<uint32_t, uint64_t, uint64_t, uint32_t>, std::vector<uint32_t>>::const_iterator
				    sent = sent_first.find({ positions.zone, positions.epoch, positions.tick, neighbour.zone });
				if (!near.empty() && (sent == sent_first.end() || sent->second != near)) {
					verdict.across_unsent++;
				}
			}
			std::pair<uint64_t, uint32_t> pair{ positions.owner, neighbour.zone };
			uint32_t ring = ring_between(positions, known);
			std::map<std::pair<uint64_t, uint32_t>, std::pair<double, uint32_t>>::const_iterator was =
			    ring_before.find(pair);
			uint32_t slower = was == ring_before.end() ? ring : std::max(ring, was->second.second);
			if (was != ring_before.end()) {
				// The readings of a stand aren't counted with the ticks' own, and so its time isn't. Each of them is
				// held to its ring in judge_readings.
				if (!stands.first_after(positions.owner, positions.at)) {
					verdict.ring_seconds[std::min(ring, was->second.second)] += positions.at - was->second.first;
				}
			}
			verdict.ring_entered[ring] += was == ring_before.end() || was->second.second != ring ? 1 : 0;
			ring_before[pair] = { positions.at, ring };
			// The reading before this tick, when it had ended and another was asked for after: this tick came no later
			// than its ring's period after it.
			std::vector<const island_authority::RingReading*> const& readings = readings_of[pair];
			size_t& next = reading_at[pair];
			while (next < readings.size() && readings[next]->asked_at <= positions.at) {
				next++;
			}
			if (next > 0 && next < readings.size() && readings[next - 1]->ended_at < positions.at) {
				double most = (double)(island_authority::ring_every_ticks(slower) + 2) * island_authority::TICK_SECONDS;
				verdict.readings_overdue +=
				    positions.at - readings[next - 1]->asked_at > most + HELD_SLACK_SECONDS ? 1 : 0;
			}
		}
		// An instance that says nothing of an island has not looked yet, which it may only at its first ticks.
		first_tick_of.try_emplace(positions.owner, positions.at);
		if (stated.size() + 1 != ISLAND_ZONE_COUNT &&
		    positions.at - first_tick_of[positions.owner] > FIRST_READING_SECONDS) {
			verdict.halo1_stale++;
		}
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
			hidden_before[positions.zone].clear();
		}
		std::map<std::string, std::set<std::pair<uint32_t, uint32_t>>> hidden_now;
		std::map<std::string, std::set<std::pair<uint32_t, uint32_t>>> seen_now;
		for (size_t index = 0; index < positions.viewers.size(); index++) {
			std::string const& viewer = positions.viewers[index];
			uint32_t player = index < positions.viewer_players.size() ? positions.viewer_players[index] : 0;
			verdict.viewer_ticks++;
			expected.insert({ at, viewer });
			std::set<std::pair<uint32_t, uint32_t>> seen = seen_before[positions.zone][viewer];
			OracleSees sees = oracle_sees(positions, world, player, seen);
			seen_now[viewer] = seen;
			hidden_now[viewer] = sees.across_hidden;
			verdict.across_seen += sees.across.empty() ? 0 : 1;
			verdict.across_in_band += sees.across_in_band;
			for (CubeAcross const& cube : sees.across) {
				verdict.across_entered +=
				    hidden_before[positions.zone][viewer].contains({ cube.zone, cube.cube.gid }) ? 1 : 0;
			}
			for (std::pair<uint32_t, uint32_t> const& cube : sees.across_hidden) {
				verdict.across_left += seen_before[positions.zone][viewer].contains(cube) ? 1 : 0;
			}
			verdict.hid += sees.hid;
			verdict.kept_in_band += sees.kept_in_band;
			verdict.nowhere += sees.nowhere ? 1 : 0;
			Handed::iterator found = handed.find({ at, viewer });
			if (found == handed.end()) {
				verdict.left_out++;
				continue;
			}
			if (found->second.size() > 1) {
				verdict.twice++;
			}
			for (const TickDelivery* delivery : found->second) {
				verdict.nowhere_handed += sees.nowhere ? delivery->cubes.size() + delivery->across.size() : 0;
				if (delivery->tick == positions.tick) {
					judge_across(delivery->across, sees, world, verdict);
				}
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
						held = held || given == cube;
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
		hidden_before[positions.zone] = hidden_now;
	}
	// And the time an instance went on reading after the last tick it took, unless its island stood from then on.
	for (std::pair<const std::pair<uint64_t, uint32_t>, std::pair<double, uint32_t>> const& entry : ring_before) {
		std::vector<const island_authority::RingReading*> const& readings = readings_of[entry.first];
		if (!readings.empty() && readings.back()->asked_at > entry.second.first &&
		    !stands.standing(entry.first.first, readings.back()->asked_at)) {
			verdict.ring_seconds[entry.second.second] += readings.back()->asked_at - entry.second.first;
		}
	}
	for (island_authority::RingReading const& reading : observed.readings) {
		if (stands.standing(reading.owner, reading.asked_at)) {
			verdict.readings_standing++;
		} else if (stands.first_after(reading.owner, reading.asked_at)) {
			verdict.readings_after_stand++;
		} else {
			verdict.ring_readings[std::min(reading.ring, island_authority::RING_MOST)]++;
		}
	}
	judge_readings(observed, delivered_at, stands, verdict);
	for (uint32_t ring = 1; ring <= island_authority::RING_MOST; ring++) {
		// Once a period, once more each time a neighbour comes into the ring, and what a new lease asks for.
		double most = verdict.ring_seconds[ring] /
		              ((double)island_authority::ring_every_ticks(ring) * island_authority::TICK_SECONDS);
		if ((double)verdict.ring_readings[ring] > most + (double)verdict.ring_entered[ring] + 10.0) {
			verdict.readings_needless++;
		}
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
	// And a neighbour's cube that a participant accepted: by its own island, that island's tick and its place.
	using AcrossKey = std::tuple<std::string, uint32_t, uint32_t, uint64_t, int64_t>;
	std::set<AcrossKey> handed_across;
	for (TickDelivery const& delivery : observed.deliveries) {
		for (CubeAcross const& across : delivery.across) {
			handed_across.insert(
			    { delivery.viewer, across.zone, across.cube.gid, across.tick, across.cube.position[0] });
		}
		for (CubeSeen const& cube : delivery.cubes) {
			handed_across.insert({ delivery.viewer, delivery.zone, cube.gid, delivery.tick, cube.position[0] });
		}
	}
	for (Participant* participant : p_participants) {
		for (AcceptedAcross const& state : participant->accepted_across) {
			if (!handed_across.contains({ state.viewer,
			                              state.zone,
			                              state.gid,
			                              island_authority::tick_of_stamp(state.stamp),
			                              state.position })) {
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
	// The boundary situations: how far apart the zones' participants stand, who walks and from where to where, how
	// long the two-zones scenario watches, which zone's holder the kill-one scenario restarts, and whether the
	// simulator's own kills are let in.
	double zone_apart_metres;
	std::string walker;
	double walk_from_metres;
	double walk_to_metres;
	double linger_seconds;
	int kill_zone;
	bool attrition;
	// What the viewer's crossing is to have shown for the run to say anything: "never", "sees", "enters" or
	// "leaves" another island's cube. Empty asks for nothing.
	std::string wants_across;
	// Both movers jump at one moment, once the run has seen them where they start: each to its place, or nowhere when
	// both are 0. How many ticks each may then go without the other; and whether the messages of the jump are lost.
	double jump_viewer_to_metres;
	double jump_peer_to_metres;
	int seen_within_ticks;
	bool jump_lost;
	bool plant_jump_untold;
	int plant_read_as_ring;
	int plant_read_as_ring_standing;
	bool plant_ring_forgotten;
	bool plant_reading_missed_standing;
	bool plant_reading_missed_after_stand;
	std::vector<const char*> planted; // the defects this run plants, by the names their effects are counted under
	std::map<std::string, uint64_t> effects_judged; // the effects when the last judgement of a planted miss began
	bool jump_now = false;
	double jumped_at = 0;
	double feed_dropped;
	double feed_delayed;
	bool feed_outages;
	bool plant_deposed_accepted;
	bool plant_arrival_order;
	int states_wanted;
	double phase_seconds;
	bool plant_lease_in_ticks;
	double timer_late_seconds;
	double restore_delay_seconds;
	int restores_to_delay;
	bool plant_restoring_unrenewed;
	bool plant_first_page_only;
	bool wants_same_holder; // the island is restored by the instance that claimed it, however long that takes
	int builds_before; // so many builds are in zone 0's rows before the role first takes it
	bool strays; // B pushes for cubes that never were
	bool plant_unknown_cubes_read;
	bool commit_fails; // a span commit of the holder ends in an error that no retry mends
	bool plant_failures_unheard;
	bool comes_back;
	bool plant_connection_by_address;
	bool late_joiner;
	double loss;
	int burst;
	int stray_byes;
	double pushes_late;
	double pushes_twice;
	double commit_delay_seconds;
	int span_commit_timeout_ms;
	std::string plant_miss;
	bool plant_relay_off;
	bool plant_recruitment_off;
	bool plant_unheld_position;
	bool plant_byes_unbounded;
	bool plant_action_age_unbounded;
	bool plant_holder_unchecked;
	bool plant_push_order_unchecked;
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
	bool handed_of_deposed = false; // a viewer was handed a state of an instance that had lost its island
	bool applied_twice_seen = false; // at some reading a zone's committed sequence was not its committed span's
	netphys::SessionLeaves leaves;
	// The directory's stand-in: for each zone, every holder the rows have named, the newest last.
	std::vector<std::vector<Holder>> holders;

	IslandRelayWorkload(WorkloadContext const& p_context) : TestWorkload(p_context) {
		scenario = getOption(options, "scenario"_sr, "relay"_sr).toString();
		zones = getOption(options, "zones"_sr, 1);
		zone_apart_metres = getOption(options, "zone_apart_metres"_sr, (double)ZONE_APART / 1e6);
		walker = getOption(options, "walker"_sr, ""_sr).toString();
		walk_from_metres = getOption(options, "walk_from_metres"_sr, 0.0);
		walk_to_metres = getOption(options, "walk_to_metres"_sr, 0.0);
		linger_seconds = getOption(options, "linger_seconds"_sr, 3.0);
		kill_zone = getOption(options, "kill_zone"_sr, 0);
		attrition = getOption(options, "attrition"_sr, false);
		jump_viewer_to_metres = getOption(options, "jump_viewer_to_metres"_sr, 0.0);
		jump_peer_to_metres = getOption(options, "jump_peer_to_metres"_sr, 0.0);
		seen_within_ticks = getOption(options, "seen_within_ticks"_sr, 0);
		jump_lost = getOption(options, "jump_lost"_sr, false);
		plant_jump_untold = getOption(options, "plant_jump_untold"_sr, false);
		plant_read_as_ring = getOption(options, "plant_read_as_ring"_sr, 0);
		plant_read_as_ring_standing = getOption(options, "plant_read_as_ring_standing"_sr, 0);
		plant_ring_forgotten = getOption(options, "plant_ring_forgotten"_sr, false);
		plant_reading_missed_standing = getOption(options, "plant_reading_missed_standing"_sr, false);
		plant_reading_missed_after_stand = getOption(options, "plant_reading_missed_after_stand"_sr, false);
		feed_dropped = getOption(options, "feed_dropped"_sr, 0.0);
		feed_delayed = getOption(options, "feed_delayed"_sr, 0.0);
		feed_outages = getOption(options, "feed_outages"_sr, false);
		plant_arrival_order = getOption(options, "plant_arrival_order"_sr, false);
		plant_deposed_accepted = getOption(options, "plant_deposed_accepted"_sr, false);
		wants_across = getOption(options, "wants_across"_sr, ""_sr).toString();
		states_wanted = getOption(options, "states_wanted"_sr, 64);
		phase_seconds = getOption(options, "phase_seconds"_sr, 120.0);
		plant_lease_in_ticks = getOption(options, "plant_lease_in_ticks"_sr, false);
		timer_late_seconds = getOption(options, "timer_late_seconds"_sr, 0.0);
		restore_delay_seconds = getOption(options, "restore_delay_seconds"_sr, 0.0);
		restores_to_delay = getOption(options, "restores_to_delay"_sr, 0);
		plant_restoring_unrenewed = getOption(options, "plant_restoring_unrenewed"_sr, false);
		plant_first_page_only = getOption(options, "plant_first_page_only"_sr, false);
		wants_same_holder = getOption(options, "wants_same_holder"_sr, false);
		builds_before = getOption(options, "builds_before"_sr, 0);
		strays = getOption(options, "strays"_sr, false);
		plant_unknown_cubes_read = getOption(options, "plant_unknown_cubes_read"_sr, false);
		commit_fails = getOption(options, "commit_fails"_sr, false);
		plant_failures_unheard = getOption(options, "plant_failures_unheard"_sr, false);
		comes_back = getOption(options, "comes_back"_sr, false);
		plant_connection_by_address = getOption(options, "plant_connection_by_address"_sr, false);
		late_joiner = getOption(options, "late_joiner"_sr, false);
		loss = getOption(options, "loss"_sr, 0.0);
		burst = getOption(options, "burst"_sr, 1);
		stray_byes = getOption(options, "stray_byes"_sr, 0);
		pushes_late = getOption(options, "pushes_late"_sr, 0.0);
		pushes_twice = getOption(options, "pushes_twice"_sr, 0.0);
		commit_delay_seconds = getOption(options, "commit_delay_seconds"_sr, 0.0);
		span_commit_timeout_ms = getOption(options, "span_commit_timeout_ms"_sr, 0);
		plant_miss = getOption(options, "plant_miss"_sr, ""_sr).toString();
		plant_relay_off = getOption(options, "plant_relay_off"_sr, false);
		plant_recruitment_off = getOption(options, "plant_recruitment_off"_sr, false);
		plant_unheld_position = getOption(options, "plant_unheld_position"_sr, false);
		plant_byes_unbounded = getOption(options, "plant_byes_unbounded"_sr, false);
		plant_action_age_unbounded = getOption(options, "plant_action_age_unbounded"_sr, false);
		plant_holder_unchecked = getOption(options, "plant_holder_unchecked"_sr, false);
		plant_push_order_unchecked = getOption(options, "plant_push_order_unchecked"_sr, false);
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
	void disableFailureInjectionWorkloads(std::set<std::string>& r_out) const override {
		if (!attrition) {
			r_out.insert("Attrition");
		}
	}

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
		p_participant->pushes_kept.clear();
		p_participant->answered = false;
		p_participant->asked = false;
		p_participant->stands_in = false;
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

	static void open_connection(IslandRelayWorkload* p_self, Participant* p_participant) {
		uint64_t at = now_microseconds();
		// fz builds no engine without a certificate. The role asks a participant for none, so this one is never
		// sent; the root is what a participant needs, to know the server.
		p_participant->quic =
		    fz_quic_new(0, p_self->leaves.clientCertificate, p_self->leaves.clientKey, p_self->leaves.root, at);
		ASSERT(p_participant->quic != nullptr);
		fz_quic_set_datagram_receiver(p_participant->quic, collect_datagram, p_participant);
		fz_quic_connect(p_participant->quic, SERVER_NAME, p_participant->server.port, netphys::SESSION_SERVER_NAME, at);
		p_participant->connected_at = now();
		p_participant->last_heard = now();
		p_participant->sessions++;
		p_participant->heard = false;
		p_participant->misdirected = false;
		p_participant->welcomed = false;
		p_participant->next_hello = 0;
	}

	// The connection it has is dropped with nothing said, and another opened on the same socket.
	static void come_back(IslandRelayWorkload* p_self, Participant* p_participant) {
		fz_quic_free(p_participant->quic);
		p_participant->arrived.clear();
		p_participant->token = 0;
		open_connection(p_self, p_participant);
		p_participant->came_back++;
		p_participant->stands_in = true;
		p_participant->stands_in_until = now() + 2.0;
	}

	static Future<Void> open_session(IslandRelayWorkload* p_self, Participant* p_participant, NetworkAddress p_edge) {
		Reference<IUDPSocket> socket =
		    co_await INetworkConnections::net()->createUDPSocket(g_network->getLocalAddress().isV6());
		p_participant->socket = socket;
		p_participant->viewer = socket->localAddress().toString();
		p_participant->server = p_edge;
		open_connection(p_self, p_participant);
		p_participant->receiver = receive_loop(p_participant, socket);
	}

	static void take_arrived(Participant* p_participant) {
		for (std::vector<uint8_t> const& bytes : p_participant->arrived) {
			if (p_participant->stands_in) {
				// It has said no HELLO, so what is the island's is not for it: only the edge's word to everybody.
				island_authority::SessionCommand welcomed;
				netphys::EntityPacket packet;
				bool handed = netphys::decodeEntityPacket(bytes.data(), packet) &&
				              (packet.classOwner >> 24) == netphys::CLASS_PROP &&
				              bytes.size() >= (size_t)netphys::ENTITY_PACKET_BYTES;
				bool welcome_came = island_authority::decode_session(
				    bytes.data(), bytes.size(), island_authority::COMMAND_WELCOME, welcomed);
				p_participant->taken_for_another += handed || welcome_came ? 1 : 0;
				p_participant->last_heard = now();
				continue;
			}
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
				p_participant->redirected_to =
				    island_authority::parse_endpoint(island_authority::endpoint_of(redirect));
				p_participant->asks_directory_for = redirect.zone;
				p_participant->misdirected = true;
				continue;
			}
			bool identified = bytes.size() == island_authority::IDENTIFIED_REPLY_BYTES;
			if (bytes.size() == (size_t)netphys::WIRE_REPLY_BYTES || identified) {
				uint8_t outcome = 0;
				uint32_t gid = 0;
				if (!netphys::decodeReply(bytes.data(), outcome, gid) || outcome == netphys::ANSWER_PENDING) {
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
				if (p_participant->identifies && p_participant->asked &&
				    (outcome == 2 || outcome == netphys::ANSWER_BUSY) && gid == asked_cube &&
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
				if (heartbeat.tick < heartbeat.durableTick ||
				    heartbeat.tick - heartbeat.durableTick > island_authority::DURABILITY_WINDOW_TICKS) {
					p_participant->past_the_window++;
				}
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
				// A neighbouring island's cube, which this participant sees across the boundary.
				uint64_t& newest = p_participant->newest_stamp_across[{ packet.subIndex, packet.gid }];
				if (packet.hlc > newest) {
					newest = packet.hlc;
					p_participant->accepted_across.push_back(AcceptedAcross{
					    p_participant->viewer, packet.subIndex, packet.gid, packet.hlc, packet.posUm[0] });
				}
				continue;
			}
			if (packet.posUm[0] == INTRUDER_POSITION) {
				p_participant->intrusions_seen++;
			}
			uint64_t tick = island_authority::tick_of_stamp(packet.hlc);
			uint64_t written =
			    island_authority::get_u64(packet.payload.data() + island_authority::PROP_TICK_IN_PAYLOAD);
			if (tick == 0 || written != tick) {
				p_participant->tick_zero++;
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

	// A connection holds one datagram that waits to leave, so one is sent in a step.
	static bool send_kept_push(Participant* p_participant) {
		for (size_t index = 0; index < p_participant->pushes_kept.size(); index++) {
			std::pair<double, std::vector<uint8_t>> const& kept = p_participant->pushes_kept[index];
			if (now() >= kept.first) {
				fz_quic_send_datagram(p_participant->quic, kept.second.data(), kept.second.size());
				p_participant->pushes_kept.erase(p_participant->pushes_kept.begin() + index);
				return true;
			}
		}
		return false;
	}

	static bool send_pose(Participant* p_participant, uint32_t p_gid, int64_t p_position) {
		netphys::EntityPacket packet;
		packet.gid = p_gid;
		packet.classOwner = ((uint32_t)netphys::CLASS_PROP << 24) | p_participant->player;
		packet.subIndex = p_participant->zone;
		packet.posUm[0] = p_position;
		p_participant->stamped++;
		for (size_t index = 0; index < island_authority::PROP_TICK_BYTES; index++) {
			packet.payload[island_authority::PROP_TICK_IN_PAYLOAD + index] =
			    (uint8_t)(p_participant->stamped >> (8 * index));
		}
		uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
		netphys::encodeEntityPacket(packet, bytes);
		if (p_participant->pushes_late > 0 || p_participant->pushes_twice > 0) {
			double drawn = deterministicRandom()->random01();
			if (drawn < p_participant->pushes_late + p_participant->pushes_twice) {
				double leaves_at = now() + deterministicRandom()->randomInt(1, 4) * island_authority::TICK_SECONDS;
				std::vector<uint8_t> kept(bytes, bytes + sizeof bytes);
				if (drawn >= p_participant->pushes_late && deterministicRandom()->coinflip()) {
					// A careless copy says no tick, and is older than what has been taken all the same.
					std::fill_n(kept.end() - (netphys::ENTITY_PACKET_BYTES - PUSH_TICK_OFFSET),
					            island_authority::PROP_TICK_BYTES,
					            (uint8_t)0);
				}
				p_participant->pushes_kept.emplace_back(leaves_at, std::move(kept));
			}
			if (drawn < p_participant->pushes_late) {
				return true;
			}
		}
		return fz_quic_send_datagram(p_participant->quic, bytes, sizeof bytes) == 0;
	}

	// Where it has its cube now, on the grid of POSITION_STEP: a count of its pushes, or the place its walk has
	// reached.
	static int64_t carried_to(Participant* p_participant, double p_at) {
		if (p_participant->jump_when != nullptr && *p_participant->jump_when) {
			return p_participant->jumps_to + (int64_t)(p_participant->pushed + 1) * POSITION_STEP;
		}
		if (!p_participant->walks) {
			return (int64_t)p_participant->zone * p_participant->zone_apart +
			       (int64_t)(p_participant->pushed + 1) * POSITION_STEP;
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

	// A BYE for a session that doesn't exist: an action that waits for the island's lane.
	static void send_stray_bye(Participant* p_participant) {
		island_authority::SessionCommand session;
		session.zone = p_participant->zone;
		session.player = p_participant->player;
		session.token = (uint64_t)p_participant->byes_to_send;
		uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
		island_authority::encode_session(island_authority::COMMAND_BYE, session, bytes);
		fz_quic_send_datagram(p_participant->quic, bytes, sizeof bytes);
		p_participant->byes_to_send--;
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
		if (p_participant->stands_in) {
			return;
		}
		if (p_participant->parting) {
			if (at >= p_participant->next_hello) {
				send_session(p_participant, island_authority::COMMAND_BYE);
				p_participant->next_hello = at + 0.5;
			}
			return;
		}
		if (p_participant->byes_to_send > 0 && at >= p_participant->connected_at + 5.0) {
			send_stray_bye(p_participant);
			return;
		}
		if (!p_participant->welcomed) {
			if (at >= p_participant->next_hello) {
				send_session(p_participant, island_authority::COMMAND_HELLO);
				p_participant->next_hello = at + 0.5;
			}
			return;
		}
		if (send_kept_push(p_participant)) {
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
			if (p_participant->pushes_strays) {
				// Each for a cube that never was, as fast as it can.
				send_pose(p_participant, STRAY_CUBE + (uint32_t)p_participant->strays_pushed++, INTRUDER_POSITION);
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
			planted_defects().took_effect("unheld_position"); // the grab it would make is left out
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
			                     (int64_t)p_participant->zone * p_participant->zone_apart + 5000000 +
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
					bool greeted = p_participant->welcomed;
					if (up) {
						follow_script(p_participant);
					}
					bool leaves = p_participant->comes_back && up && !p_participant->stands_in &&
					              (p_participant->came_back % 2 == 0 ? greeted && p_participant->step == 4
					                                                 : p_participant->next_hello > at);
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
					if (leaves) {
						come_back(p_self, p_participant);
					} else if (p_participant->stands_in && now() > p_participant->stands_in_until) {
						disconnect(p_participant);
						p_participant->retry_at = now() + 0.25;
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

	// Builds in zone 0's rows, as if they had been made long ago.
	static Future<Void> place_builds(Database p_database, int p_count) {
		Transaction transaction(p_database);
		for (;;) {
			Error failure;
			try {
				for (int index = 0; index < p_count; index++) {
					island_authority::BuildCommand build;
					build.gid = BUILT_BEFORE + (uint32_t)index;
					build.player = 101;
					build.circle = 7;
					build.creator = 71;
					build.position[0] = BUILT_BEFORE_POSITION + index * 1000000;
					std::string row = island_authority::build_row(build, 0, 0);
					// The pose's row begins with its three coordinates.
					std::string pose(island_authority::POSE_BYTES, '\0');
					std::memcpy(pose.data(), build.position, sizeof build.position);
					transaction.set(key_of(island_authority::build_key(0, build.gid)), key_of(row));
					transaction.set(key_of(island_authority::pose_key(0, build.gid)), key_of(pose));
				}
				co_await transaction.commit();
				co_return;
			} catch (Error& error) {
				failure = error;
			}
			co_await transaction.onError(failure);
		}
	}

	// One fact of the rules, with its reverse index, as an operator's seeding writes it.
	// Makes a participant a player who may hold cubes in its zone, and who stands at the cube it is to carry.
	static Future<Void> stand_with_a_cube(Database p_database,
	                                      Participant* p_participant,
	                                      uint32_t p_player,
	                                      uint32_t p_gid) {
		p_participant->player = p_player;
		p_participant->moves_cubes = true;
		p_participant->releases_first = false;
		p_participant->held_cube = p_gid;
		co_await grant(p_database, p_player, p_participant->zone);
	}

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
		Participant* b = watcher_of(p_self, p_participants, 0);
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
	// in zone 1. The stranger holds none of them, and stands beside A.
	static Future<bool> judge_overlay(IslandRelayWorkload* p_self,
	                                  Database p_database,
	                                  Participant* a,
	                                  Participant* b,
	                                  Participant* p_stranger) {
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
		int stranger = co_await ask_enter(p_self, p_stranger, here);
		std::pair<uint64_t, uint64_t> of_stranger = co_await membership_of(p_database, p_stranger->player);
		if (stranger != 1 || of_stranger.first != island_authority::DEFAULT_OVERLAY) {
			co_return p_self->fail("a participant entered an overlay it does not hold");
		}
		int not_here = co_await ask_enter(p_self, a, elsewhere);
		std::pair<uint64_t, uint64_t> after = co_await membership_of(p_database, a->player);
		if (not_here != 1 || after != on) {
			co_return p_self->fail("a participant entered an overlay that is not exposed where it is");
		}

		// A builds while it is on its overlay. The build's row says which overlay it belongs to, and that changes
		// nothing about who is handed it: sight is by distance and crosses overlays, so the stranger, on the default
		// overlay, is handed the build.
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
				handed = handed || (delivery.viewer == p_stranger->viewer && cube.gid == a->build_gid && cube.built);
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
		Participant* watcher = watcher_of(p_self, p_participants, 0);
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
		bool resumed = co_await restart_holder_and_wait(p_self, { 0 }, { watcher });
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
		// An epoch's claim comes before every tick delivered under it.
		for (island_authority::Observations::Renewal const& claim : observations().claims) {
			renewed_at[{ claim.zone, claim.epoch }] = claim.sent_at;
		}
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
		} else if (handed_of_deposed) {
			p_reason = "a viewer was handed a state of an instance that had lost its island";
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

	static Participant* watcher_of(IslandRelayWorkload* p_self,
	                               std::vector<Participant*> const& p_participants,
	                               int p_zone) {
		return p_participants[2 * p_self->zones + p_zone];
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
		Participant* a = p_participants[0]; // the mover of zone 0
		Participant* b = watcher_of(p_self, p_participants, 0);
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
				all = all &&
				      watcher_of(p_self, p_participants, zone)->accepted_of_held_cube >= (size_t)p_self->states_wanted;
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
				if (p_self->plant_miss == "resting_cube") {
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
				p_self->effects_judged = planted_defects().effects;
				planted = check_visibility(p_participants, p_self->holders);
				found = (p_self->plant_miss == "viewer_left_out" && planted.left_out > 0) ||
				        (p_self->plant_miss == "tick_twice" && planted.twice > 0) ||
				        (p_self->plant_miss == "stale_after_newer" && planted.stale > 0) ||
				        (p_self->plant_miss == "resting_cube" && planted.peer_left_out > 0) ||
				        (p_self->plant_miss == "tick_zero" && planted.tick_zero > 0) ||
				        (p_self->plant_miss == "beyond_kept" && planted.kept_beyond > 0) ||
				        (p_self->plant_miss == "nowhere_sees" && planted.nowhere_handed > 0) ||
				        (p_self->plant_miss == "nowhere_sees_across" && planted.across_beyond > 0) ||
				        (p_self->plant_miss == "across_left_out" && planted.across > 0) ||
				        (p_self->plant_miss == "across_band_dropped" && planted.across > 0) ||
				        (p_self->plant_miss == "across_beyond_kept" && planted.across_beyond > 0) ||
				        (p_self->plant_miss == "across_twice" && planted.across_twice > 0) ||
				        (p_self->plant_miss == "across_two_ticks_late" && planted.across_wrong > 0) ||
				        (p_self->plant_miss == "across_from_rows" && planted.across_stale > 0) ||
				        (p_self->plant_miss == "across_feed_late" && planted.across_unsent > 0) ||
				        (p_self->plant_miss == "across_arrival_order" && planted.across_stale > 0) ||
				        (p_self->plant_miss == "across_held_on" && planted.across_stale > 0) ||
				        (p_self->plant_miss == "across_own_tick" && planted.across_wrong > 0);
			}
			if (p_self->plant_miss == "resting_cube") {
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
			std::printf("island_relay %s: planted %s, across islands: %llu left out, %llu kept beyond, %llu twice, "
			            "%llu wrong, %llu stale, %llu unsent\n",
			            p_self->scenario.c_str(),
			            p_self->plant_miss.c_str(),
			            (unsigned long long)planted.across,
			            (unsigned long long)planted.across_beyond,
			            (unsigned long long)planted.across_twice,
			            (unsigned long long)planted.across_wrong,
			            (unsigned long long)planted.across_stale,
			            (unsigned long long)planted.across_unsent);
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
				planted_defects().took_effect("recruitment_off");
			}
			if (p_self->timer_late_seconds > 0) {
				// The holder's own clock stops for longer than its lease lasts, and an instance that stood by takes the
				// island meanwhile. No process is restarted.
				size_t mark = b->accepted.size();
				planted_defects().timer_late_seconds = p_self->timer_late_seconds;
				deadline = now() + p_self->phase_seconds;
				while (accepted_from_another(*b, first_owner, mark) < (size_t)p_self->states_wanted) {
					if (now() > deadline) {
						co_return p_self->fail("no instance took the island of a holder whose clock had stopped");
					}
					co_await delay(0.1);
				}
			}
			if (p_self->commit_fails) {
				uint64_t ended_before = observations().islands_ended[0];
				planted_defects().commits_to_fail = 1;
				deadline = now() + 30.0;
				while (observations().islands_ended[0] == ended_before) {
					if (now() > deadline) {
						co_return p_self->fail("an instance went on after a commit of its had failed for good");
					}
					co_await delay(0.1);
				}
				// Another has the island now, and the directory names it before it is restarted below.
				co_await delay(5.0);
			}
			planted_defects().restores_to_delay = p_self->restores_to_delay;
			size_t claims_before = observations().claims.size();
			bool resumed = co_await restart_holder_and_wait(p_self, { 0 }, { b });
			if (!resumed) {
				co_return false;
			}
			// The instances hold zone 1 too, which is another island with epochs of its own.
			size_t claimed = 0;
			std::set<uint64_t> epochs;
			for (size_t index = claims_before; index < observations().claims.size(); index++) {
				if (observations().claims[index].zone == 0) {
					claimed++;
					epochs.insert(observations().claims[index].epoch);
				}
			}
			std::printf("island_relay %s: restore: after the restart the island was claimed %llu times, and its lease "
			            "renewed %zu times while its rows were read back\n",
			            p_self->scenario.c_str(),
			            (unsigned long long)epochs.size(),
			            claimed - epochs.size());
			// One that lost the island before it delivered a tick lost it while it read. A later change of holder is
			// the database's doing: where no commit lands for a lease's term, the lease passes.
			std::set<uint64_t> lost_unread = epochs;
			if (!lost_unread.empty()) {
				lost_unread.erase(std::prev(lost_unread.end()));
			}
			for (TickPositions const& positions : observations().positions) {
				if (positions.zone == 0) {
					lost_unread.erase(positions.epoch);
				}
			}
			if (p_self->wants_same_holder && (epochs.empty() || !lost_unread.empty())) {
				co_return p_self->fail("an island was taken from an instance that was reading it back");
			}
			if (p_self->builds_before > 0) {
				// The tick the new holder delivered last has every build that was in the rows.
				int built = 0;
				for (TickPositions const& positions : observations().positions) {
					if (positions.zone == 0) {
						built = (int)std::count_if(
						    positions.cubes.begin(), positions.cubes.end(), [](CubeSeen const& p_cube) {
							    return p_cube.built && p_cube.gid >= BUILT_BEFORE;
						    });
					}
				}
				std::printf("island_relay %s: restore: %d of %d builds are in the island after the restart\n",
				            p_self->scenario.c_str(),
				            built,
				            p_self->builds_before);
				if (built != p_self->builds_before) {
					co_return p_self->fail("an island was taken with fewer cubes than its rows have");
				}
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
			bool entered = co_await judge_overlay(p_self, p_database, a, b, p_participants.back());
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
			if (p_self->jump_viewer_to_metres != 0 || p_self->jump_peer_to_metres != 0) {
				co_await delay(3.0);
				p_self->jumped_at = now();
				p_self->jump_now = true;
				if (p_self->jump_lost) {
					// Longer than a jump is told for.
					planted_defects().feed_down = true;
					co_await delay(2 * (double)island_authority::JUMP_TOLD_TICKS * island_authority::TICK_SECONDS);
					planted_defects().feed_down = false;
				}
			}
			co_await delay(p_self->linger_seconds);
			Participant* sent_on = p_participants.back();
			bool named = false;
			// Where no commit lands for longer than the lease allows, the holders go quiet and every participant opens
			// its session again. One that is doing so at this moment is given the time a first session has.
			double sent_on_by = now() + p_self->phase_seconds;
			while (true) {
				for (Participant::Redirected const& redirected : sent_on->redirects) {
					for (Holder const& holder : p_self->holders[1]) {
						named = named || (redirected.redirect.zone == 1 && redirected.redirect.owner == holder.owner &&
						                  holder.edge.present() &&
						                  island_authority::parse_endpoint(
						                      island_authority::endpoint_of(redirected.redirect)) == holder.edge);
					}
				}
				if ((named && sent_on->welcomed) || p_self->plant_wrong_zone_served || now() > sent_on_by) {
					break;
				}
				co_await delay(0.1);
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
		} else if (p_self->scenario == "kill_one") {
			// One island's holder is restarted while the other island goes on: the viewer's or the peer's.
			Participant* watcher = watcher_of(p_self, p_participants, p_self->kill_zone);
			bool resumed = co_await restart_holder_and_wait(p_self, { (uint32_t)p_self->kill_zone }, { watcher });
			if (!resumed) {
				co_return false;
			}
			co_await delay(p_self->linger_seconds);
		} else if (p_self->scenario == "kill_each") {
			Participant* b_one = watcher_of(p_self, p_participants, 1);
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
		p_self->handed_of_deposed = verdict.across_deposed > 0;
		if (p_self->handed_of_deposed) {
			co_return p_self->fail("a viewer was handed a state of an instance that had lost its island");
		}
		if (verdict.usurped > 0) {
			co_return p_self->fail(
			    "the visibility check: an instance delivered ticks after another had taken its island");
		}
		uint64_t accepted_across = 0;
		for (Participant* participant : p_participants) {
			accepted_across += participant->accepted_across.size();
		}
		std::printf(
		    "island_relay %s: across: %llu left out, %llu kept beyond, %llu twice, %llu wrong, %llu stale, %llu "
		    "unsent, %llu needless, %llu deposed, %llu of halo 1; %llu viewer-ticks saw another island's cube, "
		    "%llu in the band, %llu came in, %llu went out; %llu accepted\n",
		    p_self->scenario.c_str(),
		    (unsigned long long)verdict.across,
		    (unsigned long long)verdict.across_beyond,
		    (unsigned long long)verdict.across_twice,
		    (unsigned long long)verdict.across_wrong,
		    (unsigned long long)verdict.across_stale,
		    (unsigned long long)verdict.across_unsent,
		    (unsigned long long)verdict.across_needless,
		    (unsigned long long)verdict.across_deposed,
		    (unsigned long long)verdict.halo1_stale,
		    (unsigned long long)verdict.across_seen,
		    (unsigned long long)verdict.across_in_band,
		    (unsigned long long)verdict.across_entered,
		    (unsigned long long)verdict.across_left,
		    (unsigned long long)accepted_across);
		std::sort(verdict.behind.begin(), verdict.behind.end());
		std::printf(
		    "island_relay %s: feed: %llu messages with %llu cubes; a neighbour's state was %llu ticks behind in "
		    "the median and %llu at the worst, over %zu ticks; %llu late by the test's doing, %llu by the "
		    "network's and %llu with none sent; %llu viewer-ticks with no state of a cube that was near; halo 1's rows "
		    "at most %llu "
		    "ticks behind, read at most %.0f ms before\n",
		    p_self->scenario.c_str(),
		    (unsigned long long)verdict.messages,
		    (unsigned long long)verdict.cubes_sent,
		    (unsigned long long)(verdict.behind.empty() ? 0 : verdict.behind[verdict.behind.size() / 2]),
		    (unsigned long long)(verdict.behind.empty() ? 0 : verdict.behind.back()),
		    verdict.behind.size(),
		    (unsigned long long)verdict.late_by_test,
		    (unsigned long long)verdict.late_by_network,
		    (unsigned long long)verdict.none_sent,
		    (unsigned long long)verdict.without_state,
		    (unsigned long long)verdict.rows_behind_most,
		    verdict.reading_age_most * 1000.0);
		uint64_t behind_by[3] = { 0, 0, 0 }; // not at all, one tick, and more
		for (uint64_t behind : verdict.behind) {
			behind_by[std::min<uint64_t>(behind, 2)]++;
		}
		std::printf("island_relay %s: behind: %llu ticks had the neighbour's newest state, %llu the one before it and "
		            "%llu an older one that was held\n",
		            p_self->scenario.c_str(),
		            (unsigned long long)behind_by[0],
		            (unsigned long long)behind_by[1],
		            (unsigned long long)behind_by[2]);
		for (uint32_t ring = 1; ring <= island_authority::RING_MOST; ring++) {
			if (verdict.ring_seconds[ring] >= 1.0) {
				std::printf("island_relay %s: ring %u: %.0f s, %llu readings, %.2f a second of %.2f at most\n",
				            p_self->scenario.c_str(),
				            ring,
				            verdict.ring_seconds[ring],
				            (unsigned long long)verdict.ring_readings[ring],
				            (double)verdict.ring_readings[ring] / verdict.ring_seconds[ring],
				            (double)island_authority::TICK_HZ / (double)island_authority::ring_every_ticks(ring));
			}
		}
		std::printf("island_relay %s: ring readings: %llu late for their ring, %llu rings read oftener than their "
		            "period; %llu messages were sent for a jump alone\n",
		            p_self->scenario.c_str(),
		            (unsigned long long)verdict.readings_overdue,
		            (unsigned long long)verdict.readings_needless,
		            (unsigned long long)verdict.jump_messages);
		std::printf("island_relay %s: stands: %llu at the bound, with %llu readings in them and %llu on the first tick "
		            "after; %llu readings held to their ring, %llu that could not be, %llu of those in a stand; the "
		            "latest %.0f ms past its period; %llu longer gaps that the bound does not explain\n",
		            p_self->scenario.c_str(),
		            (unsigned long long)verdict.stands,
		            (unsigned long long)verdict.readings_standing,
		            (unsigned long long)verdict.readings_after_stand,
		            (unsigned long long)verdict.readings_judged,
		            (unsigned long long)verdict.readings_unjudged,
		            (unsigned long long)verdict.readings_unjudged_standing,
		            verdict.reading_latest * 1000.0,
		            (unsigned long long)verdict.gaps_unexplained);
		if (!verdict.first_overdue.empty()) {
			std::printf(
			    "island_relay %s: the first late one: %s\n", p_self->scenario.c_str(), verdict.first_overdue.c_str());
		}
		if (p_self->jumped_at > 0) {
			uint64_t unseen = 0;
			for (double at : verdict.without_state_at) {
				unseen += at > p_self->jumped_at ? 1 : 0;
			}
			std::printf(
			    "island_relay %s: jump: the two viewers went %llu viewer-ticks without the other, of %d each at "
			    "most\n",
			    p_self->scenario.c_str(),
			    (unsigned long long)unseen,
			    p_self->seen_within_ticks);
			if (unseen > 2 * (uint64_t)p_self->seen_within_ticks) {
				co_return p_self->fail("a cube that jumped near a viewer was not handed to it in time");
			}
		}
		if (verdict.misses() > 0 && verdict.misses() == verdict.readings_overdue + verdict.readings_needless) {
			co_return p_self->fail("a neighbour's rows were not read at the pace of the ring it stands in");
		}
		// What was delivered is folded into the run's Unseed: as many numbers are drawn as its digest says, so a run
		// that delivered anything else ends on another.
		std::string delivered;
		for (TickDelivery const& delivery : observations().deliveries) {
			delivered += delivery.viewer + netphys::keys::valueU64(delivery.tick);
			for (CubeAcross const& across : delivery.across) {
				delivered += netphys::keys::valueU64(across.tick) + netphys::keys::valueU32(across.cube.gid) +
				             netphys::keys::valueU64((uint64_t)across.cube.position[0]);
			}
		}
		std::array<uint8_t, 32> digest = fabric::casync::sha512_256((const uint8_t*)delivered.data(), delivered.size());
		for (int draws = digest[0] * 256 + digest[1]; draws > 0; draws--) {
			deterministicRandom()->randomUInt32();
		}
		if (verdict.misses_within() == 0 && verdict.misses_across() > 0) {
			co_return p_self->fail("the visibility check, at an island's boundary only: what a viewer was handed of "
			                       "another island is not what the oracle says it sees");
		}
		if (verdict.misses() > 0) {
			co_return p_self->fail(
			    "the visibility check: what a viewer was handed is not what the oracle says it sees");
		}
		if ((p_self->wants_across == "never" &&
		     (verdict.across_seen > 0 || verdict.messages > verdict.jump_messages)) ||
		    (p_self->wants_across == "sees" && (verdict.across_seen == 0 || accepted_across == 0)) ||
		    (p_self->wants_across == "enters" && (verdict.across_entered == 0 || accepted_across == 0)) ||
		    (p_self->wants_across == "leaves" && (verdict.across_left == 0 || verdict.across_in_band == 0))) {
			co_return p_self->fail("the run was not at the boundary it is about, so it says nothing of it");
		}
		std::printf("island_relay %s: nowhere: %llu viewer-ticks of viewers that stand nowhere, who were handed %llu "
		            "cubes\n",
		            p_self->scenario.c_str(),
		            (unsigned long long)verdict.nowhere,
		            (unsigned long long)verdict.nowhere_handed);
		if (verdict.nowhere < (uint64_t)p_self->states_wanted) {
			co_return p_self->fail("too few ticks had a viewer that stands nowhere to say what it is handed");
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
				// A mover that walks back along x pushes the other way.
				Participant* mover = p_participants[2 * zone];
				bool backwards = mover->walks && mover->walks_to < mover->walks_from;
				if (last != 0 && (backwards ? state.position > last : state.position < last)) {
					co_return p_self->fail("a participant accepted A's poses out of the order A pushed them");
				}
				last = state.position;
			}
			if (participant->intrusions_seen > 0) {
				co_return p_self->fail("a position pushed by a participant that does not hold the cube was relayed");
			}
			if (participant->comes_back) {
				std::printf(
				    "island_relay %s: sessions: a participant came back %d times from the address it had, and was "
				    "taken for the one before %llu times\n",
				    p_self->scenario.c_str(),
				    participant->came_back,
				    (unsigned long long)participant->taken_for_another);
				if (participant->taken_for_another > 0) {
					co_return p_self->fail("a new connection was taken for the one before it at its address");
				}
				if (participant->came_back < 4) {
					co_return p_self->fail("no participant came back from the address it had, so nothing was tried");
				}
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
		uint64_t pushes_moved = 0;
		uint64_t pushes_behind = 0;
		uint64_t most_waiting = 0;
		uint64_t oldest_begun = 0;
		uint64_t cubes_read = 0;
		for (std::pair<const uint32_t, island_authority::Observations::Measured> const& zone :
		     observations().measured) {
			spans_waited += zone.second.spans_waited;
			idle_at_bound += zone.second.idle_at_bound;
			cubes_read += zone.second.cubes_read;
			pushes_moved += zone.second.pushes_moved;
			pushes_behind += zone.second.pushes_behind;
			most_waiting = std::max(most_waiting, zone.second.most_waiting);
			oldest_begun = std::max(oldest_begun, zone.second.oldest_begun);
		}
		double oldest_renewal = oldest_renewal_milliseconds() / 1000.0;
		std::printf("island_relay %s: bound: %llu spans waited for the bound, %llu tick periods idle at the bound; "
		            "the renewal under a delivered tick was at most %.0f ms old\n",
		            p_self->scenario.c_str(),
		            (unsigned long long)spans_waited,
		            (unsigned long long)idle_at_bound,
		            oldest_renewal * 1000.0);
		std::printf("island_relay %s: pushes: %llu moved a cube, %llu came after a newer one\n",
		            p_self->scenario.c_str(),
		            (unsigned long long)pushes_moved,
		            (unsigned long long)pushes_behind);
		std::printf(
		    "island_relay %s: queue: at most %llu actions waited at once, and one began after %.0f ms at most\n",
		    p_self->scenario.c_str(),
		    (unsigned long long)most_waiting,
		    1000.0 * oldest_begun * island_authority::TICK_SECONDS);
		if (p_self->strays) {
			// Only an action whose outcome is not known has a cube read back, and few of a run's end so.
			uint64_t pushed = p_participants[1]->strays_pushed;
			std::printf("island_relay %s: strays: %llu pushes for cubes that never were, %llu cubes read back\n",
			            p_self->scenario.c_str(),
			            (unsigned long long)pushed,
			            (unsigned long long)cubes_read);
			if (pushed < 1000) {
				co_return p_self->fail("too few pushes for cubes that never were, so nothing was tried");
			}
			if (cubes_read > 50) {
				co_return p_self->fail("a push for a cube that has no rows had them read");
			}
		}
		if (most_waiting > island_authority::PENDING_ACTIONS_MOST) {
			co_return p_self->fail("more actions waited at once than the queue may hold");
		}
		if (oldest_begun * 1000 >
		    (uint64_t)island_authority::ACTION_AGE_MOST_MILLISECONDS * island_authority::TICK_HZ) {
			co_return p_self->fail("an action began after it had waited longer than an action may");
		}
		if ((p_self->pushes_late > 0 || p_self->pushes_twice > 0) && pushes_behind == 0) {
			co_return p_self->fail("no push came after a newer one, though pushes were sent late");
		}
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
		defects.byes_unbounded = p_self->plant_byes_unbounded;
		defects.action_age_unbounded = p_self->plant_action_age_unbounded;
		defects.holder_unchecked = p_self->plant_holder_unchecked;
		defects.push_order_unchecked = p_self->plant_push_order_unchecked;
		defects.lease_read_removed = p_self->plant_lease_read_removed;
		defects.sequence_check_removed = p_self->plant_sequence_check_removed;
		defects.timeout_is_failure = p_self->plant_timeout_is_failure;
		defects.grant_check_skipped = p_self->plant_grant_check_skipped;
		defects.commit_delay_seconds = p_self->commit_delay_seconds;
		defects.span_commit_timeout_milliseconds = p_self->span_commit_timeout_ms;
		defects.build_shown_before_commit = p_self->plant_build_before_commit;
		defects.like_duplicates_counted = p_self->plant_like_counted_twice;
		defects.wrong_zone_served = p_self->plant_wrong_zone_served;
		defects.lease_counted_in_ticks = p_self->plant_lease_in_ticks;
		defects.restore_delay_seconds = p_self->restore_delay_seconds;
		defects.restoring_unrenewed = p_self->plant_restoring_unrenewed;
		defects.first_page_only = p_self->plant_first_page_only;
		defects.rows_page_bytes = p_self->builds_before > 0 ? 10000 : 0;
		defects.unknown_cubes_read = p_self->plant_unknown_cubes_read;
		defects.failures_unheard = p_self->plant_failures_unheard;
		defects.connection_by_address = p_self->plant_connection_by_address;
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
		defects.miss_resting_cube = p_self->plant_miss == "resting_cube";
		defects.miss_tick_zero = p_self->plant_miss == "tick_zero";
		defects.miss_beyond_kept = p_self->plant_miss == "beyond_kept";
		defects.miss_nowhere_sees = p_self->plant_miss == "nowhere_sees" || p_self->plant_miss == "nowhere_sees_across";
		defects.miss_across_left_out = p_self->plant_miss == "across_left_out";
		defects.miss_across_beyond_kept = p_self->plant_miss == "across_beyond_kept";
		defects.miss_across_band_dropped = p_self->plant_miss == "across_band_dropped";
		defects.miss_across_twice = p_self->plant_miss == "across_twice";
		defects.miss_across_two_ticks_late = p_self->plant_miss == "across_two_ticks_late";
		defects.miss_across_from_rows = p_self->plant_miss == "across_from_rows";
		defects.miss_across_feed_late = p_self->plant_miss == "across_feed_late";
		defects.miss_across_arrival_order = p_self->plant_arrival_order || p_self->plant_miss == "across_arrival_order";
		defects.miss_across_held_on = p_self->plant_miss == "across_held_on";
		defects.deposed_accepted = p_self->plant_deposed_accepted;
		defects.jump_untold = p_self->plant_jump_untold;
		defects.read_as_ring = p_self->plant_read_as_ring;
		defects.read_as_ring_standing = p_self->plant_read_as_ring_standing;
		defects.ring_forgotten = p_self->plant_ring_forgotten;
		defects.reading_missed_standing = p_self->plant_reading_missed_standing;
		defects.reading_missed_after_stand = p_self->plant_reading_missed_after_stand;
		defects.feed_dropped = p_self->feed_dropped;
		defects.feed_delayed = p_self->feed_delayed;
		defects.feed_outages = p_self->feed_outages;
		defects.miss_across_own_tick = p_self->plant_miss == "across_own_tick";
		for (std::pair<bool, const char*> const& defect :
		     { std::pair<bool, const char*>{ p_self->plant_recruitment_off, "recruitment_off" },
		       std::pair<bool, const char*>{ p_self->plant_unheld_position, "unheld_position" },
		       std::pair<bool, const char*>{ p_self->plant_relay_without_lease, "relay_without_lease" },
		       std::pair<bool, const char*>{ p_self->plant_relay_off, "relay_off" },
		       std::pair<bool, const char*>{ p_self->plant_byes_unbounded, "byes_unbounded" },
		       std::pair<bool, const char*>{ p_self->plant_action_age_unbounded, "action_age_unbounded" },
		       std::pair<bool, const char*>{ p_self->plant_holder_unchecked, "holder_unchecked" },
		       std::pair<bool, const char*>{ p_self->plant_push_order_unchecked, "push_order_unchecked" },
		       std::pair<bool, const char*>{ p_self->plant_lease_read_removed, "lease_read_removed" },
		       std::pair<bool, const char*>{ p_self->plant_sequence_check_removed, "sequence_check_removed" },
		       std::pair<bool, const char*>{ p_self->plant_timeout_is_failure, "timeout_is_failure" },
		       std::pair<bool, const char*>{ p_self->plant_grant_check_skipped, "grant_check_skipped" },
		       std::pair<bool, const char*>{ p_self->plant_build_before_commit, "build_shown_before_commit" },
		       std::pair<bool, const char*>{ p_self->plant_like_counted_twice, "like_duplicates_counted" },
		       std::pair<bool, const char*>{ p_self->plant_wrong_zone_served, "wrong_zone_served" },
		       std::pair<bool, const char*>{ p_self->plant_lease_in_ticks, "lease_counted_in_ticks" },
		       std::pair<bool, const char*>{ p_self->plant_restoring_unrenewed, "restoring_unrenewed" },
		       std::pair<bool, const char*>{ p_self->plant_first_page_only, "first_page_only" },
		       std::pair<bool, const char*>{ p_self->plant_unknown_cubes_read, "unknown_cubes_read" },
		       std::pair<bool, const char*>{ p_self->plant_failures_unheard, "failures_unheard" },
		       std::pair<bool, const char*>{ p_self->plant_connection_by_address, "connection_by_address" },
		       std::pair<bool, const char*>{ p_self->plant_identity_not_scoped, "identity_not_scoped" },
		       std::pair<bool, const char*>{ p_self->plant_written_player_accepted, "written_player_accepted" },
		       std::pair<bool, const char*>{ p_self->plant_refusal_not_written, "refusal_not_written" },
		       std::pair<bool, const char*>{ p_self->plant_conflict_unsettled, "conflict_unsettled" },
		       std::pair<bool, const char*>{ p_self->plant_overlay_grant_unchecked, "overlay_grant_unchecked" },
		       std::pair<bool, const char*>{ p_self->plant_like_before_commit, "like_acknowledged_before_commit" },
		       std::pair<bool, const char*>{ p_self->plant_circle_owner_unchecked, "circle_owner_unchecked" },
		       std::pair<bool, const char*>{ p_self->plant_work_circle_unchecked, "work_circle_unchecked" },
		       std::pair<bool, const char*>{ p_self->plant_party_off_schedule, "party_off_schedule" },
		       std::pair<bool, const char*>{ p_self->plant_party_restarts, "party_restarts" },
		       std::pair<bool, const char*>{ p_self->plant_span_held_past_bound, "span_held_past_bound" },
		       std::pair<bool, const char*>{ p_self->plant_release_without_pose, "release_without_pose" },
		       std::pair<bool, const char*>{ p_self->plant_quiet_late, "quiet_late" },
		       std::pair<bool, const char*>{ p_self->plant_replies_unidentified, "replies_unidentified" },
		       std::pair<bool, const char*>{ p_self->plant_free_release_refused, "free_release_refused" },
		       std::pair<bool, const char*>{ p_self->plant_deposed_accepted, "deposed_accepted" },
		       std::pair<bool, const char*>{ p_self->plant_jump_untold, "jump_untold" },
		       std::pair<bool, const char*>{ p_self->plant_read_as_ring != 0, "read_as_ring" },
		       std::pair<bool, const char*>{ p_self->plant_read_as_ring_standing != 0, "read_as_ring_standing" },
		       std::pair<bool, const char*>{ p_self->plant_ring_forgotten, "ring_forgotten" },
		       std::pair<bool, const char*>{ p_self->plant_reading_missed_standing, "reading_missed_standing" },
		       std::pair<bool, const char*>{ p_self->plant_reading_missed_after_stand, "reading_missed_after_stand" },
		       std::pair<bool, const char*>{ defects.miss_viewer_left_out, "miss_viewer_left_out" },
		       std::pair<bool, const char*>{ defects.miss_tick_twice, "miss_tick_twice" },
		       std::pair<bool, const char*>{ defects.miss_stale_after_newer, "miss_stale_after_newer" },
		       std::pair<bool, const char*>{ defects.miss_resting_cube, "miss_resting_cube" },
		       std::pair<bool, const char*>{ defects.miss_tick_zero, "miss_tick_zero" },
		       std::pair<bool, const char*>{ defects.miss_beyond_kept, "miss_beyond_kept" },
		       std::pair<bool, const char*>{ defects.miss_nowhere_sees, "miss_nowhere_sees" },
		       std::pair<bool, const char*>{ defects.miss_across_left_out, "miss_across_left_out" },
		       std::pair<bool, const char*>{ defects.miss_across_beyond_kept, "miss_across_beyond_kept" },
		       std::pair<bool, const char*>{ defects.miss_across_band_dropped, "miss_across_band_dropped" },
		       std::pair<bool, const char*>{ defects.miss_across_twice, "miss_across_twice" },
		       std::pair<bool, const char*>{ defects.miss_across_two_ticks_late, "miss_across_two_ticks_late" },
		       std::pair<bool, const char*>{ defects.miss_across_from_rows, "miss_across_from_rows" },
		       std::pair<bool, const char*>{ defects.miss_across_feed_late, "miss_across_feed_late" },
		       std::pair<bool, const char*>{ defects.miss_across_arrival_order, "miss_across_arrival_order" },
		       std::pair<bool, const char*>{ defects.miss_across_held_on, "miss_across_held_on" },
		       std::pair<bool, const char*>{ defects.miss_across_own_tick, "miss_across_own_tick" } }) {
			if (defect.first) {
				p_self->planted.push_back(defect.second);
			}
		}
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
		if (p_self->scenario == "two_zones" || p_self->scenario == "kill_each" || p_self->scenario == "kill_one") {
			p_self->zones = 2;
		}
		// In zone z, A is participant 2z and the intruder is 2z + 1. A is granted the cubes of its zone. The intruder
		// is granted nothing and holds nothing, so it stands nowhere and is to be handed nothing. After them comes each
		// zone's B: another player, who carries a cube of their own along A's path.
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
				participant->zone_apart = (int64_t)std::llround(p_self->zone_apart_metres * 1e6);
				if (which == 0 && (p_self->jump_viewer_to_metres != 0 || p_self->jump_peer_to_metres != 0)) {
					participant->jump_when = &p_self->jump_now;
					participant->jumps_to = (int64_t)std::llround(
					    (zone == 0 ? p_self->jump_viewer_to_metres : p_self->jump_peer_to_metres) * 1e6);
				}
				// The viewer is zone 0's mover and the peer is zone 1's: one of them may walk.
				if (which == 0 &&
				    ((zone == 0 && p_self->walker == "viewer") || (zone == 1 && p_self->walker == "peer"))) {
					participant->walks = true;
					participant->walks_from = (int64_t)std::llround(p_self->walk_from_metres * 1e6);
					participant->walks_to = (int64_t)std::llround(p_self->walk_to_metres * 1e6);
				}
				participant->conflict_pause =
				    p_self->actions_to_land_late > 0 || p_self->actions_to_hold > 0 ? 2.0 : 0.0;
				participant->impersonates = which == 1 ? (uint32_t)(1000 * zone + 101) : 0;
			}
			participants[2 * zone]->without_grab = p_self->plant_unheld_position;
			participants[2 * zone + 1]->pushes_strays = p_self->strays;
			participants[2 * zone]->pushes_a_tick = p_self->burst;
			participants[2 * zone]->pushes_late = p_self->pushes_late;
			participants[2 * zone + 1]->byes_to_send = zone == 0 ? p_self->stray_byes : 0;
			participants[2 * zone]->pushes_twice = p_self->pushes_twice;
			co_await grant(p_database, participants[2 * zone]->player, (uint32_t)zone);
		}
		for (int zone = 0; zone < p_self->zones; zone++) {
			owned.push_back(std::make_unique<Participant>());
			Participant* watcher = owned.back().get();
			participants.push_back(watcher);
			watcher->zone = (uint32_t)zone;
			watcher->asks_directory_for = (uint32_t)zone;
			watcher->loss = p_self->loss;
			co_await stand_with_a_cube(p_database, watcher, (uint32_t)(1000 * zone + 303), WATCHER_CUBE);
			Participant* mover = participants[2 * zone];
			watcher->zone_apart = mover->zone_apart;
			watcher->jump_when = mover->jump_when;
			watcher->jumps_to = mover->jumps_to;
			watcher->walks = mover->walks;
			watcher->walks_from = mover->walks_from;
			watcher->walks_to = mover->walks_to;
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
		if (p_self->builds_before > 0) {
			co_await place_builds(p_database, p_self->builds_before);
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
		if (p_self->scenario == "overlay") {
			// It stays on the default overlay and stands beside A with a cube of its own.
			owned.push_back(std::make_unique<Participant>());
			Participant* neighbour = owned.back().get();
			participants.push_back(neighbour);
			co_await stand_with_a_cube(p_database, neighbour, 606, 5);
		}
		if (p_self->comes_back) {
			owned.push_back(std::make_unique<Participant>());
			participants.push_back(owned.back().get());
			owned.back()->comes_back = true;
			co_await stand_with_a_cube(p_database, owned.back().get(), 808, COMES_BACK_CUBE);
		}
		if (p_self->late_joiner) {
			owned.push_back(std::make_unique<Participant>());
			participants.push_back(owned.back().get());
			owned.back()->loss = p_self->loss;
			co_await stand_with_a_cube(p_database, owned.back().get(), 707, LATE_JOINER_CUBE);
			owned.back()->joins_at = 4.0;
		}

		std::vector<Future<Void>> running;
		for (Participant* participant : participants) {
			running.push_back(run_participant(p_self, participant));
		}
		bool passed = co_await judge(p_self, p_database, participants);
		std::map<std::string, uint64_t> const& effects =
		    p_self->plant_miss.empty() ? planted_defects().effects : p_self->effects_judged;
		for (const char* name : p_self->planted) {
			std::map<std::string, uint64_t>::const_iterator effect = effects.find(name);
			std::printf("island_relay %s: effect: the planted %s changed what the role did %llu times\n",
			            p_self->scenario.c_str(),
			            name,
			            (unsigned long long)(effect == effects.end() ? 0 : effect->second));
		}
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
		    .detail("Accepted", participants[2 * p_self->zones]->accepted.size())
		    .detail("Pushed", participants[0]->pushed)
		    .detail("Heartbeats", participants[1]->heartbeats);
		p_self->verified = passed;
	}
};

WorkloadFactory<IslandRelayWorkload> IslandRelayWorkloadFactory(UntrustedMode::False);

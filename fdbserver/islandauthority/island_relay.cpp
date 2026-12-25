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

// The shell of the island's machine (island_machine.h): it carries out what the machine asks for, and what a
// transaction or the edge gives back goes into the machine's mailbox. A transaction is started here and never
// awaited here, so the machine keeps taking pushes while one is in flight.

#include "fdbclient/NativeAPI.h"
#include "fdbrpc/fdbrpc.h"
#include "fdbserver/islandauthority/IslandAuthority.h"
#include "fdbserver/islandauthority/island_discovery.h"
#include "fdbserver/islandauthority/island_interest.h"
#include "fdbserver/islandauthority/island_machine.h"
#include "fdbserver/islandauthority/island_players.h"
#include "fdbserver/islandauthority/island_relay.h"
#include "fdbserver/netphys/INetphysTxn.h"
#include "fdbserver/netphys/NetphysCore.h"
#include "fdbserver/netphys/NetphysFeed.h"
#include "fdbserver/netphys/NetphysKeys.h"
#include "fdbserver/netphys/NetphysLease.h"
#include "fdbserver/netphys/NetphysRoute.h"
#include "fdbserver/netphys/NetphysScene.h"
#include "fdbserver/netphys/NetphysWire.h"
#include "fdbserver/netphys/RelEngine.h"
#include "fdbserver/netphys/people_intents.h"
#include "fdbserver/spatial_fabric/state_machine.h"
#include "fdbserver/workloads/NetphysFlowEdge.h"
#include "fdbserver/workloads/NetphysFlowTxn.h"
#include "flow/ActorCollection.h"
#include "flow/CoroUtils.h"
#include "flow/IRandom.h"
#include "flow/IUDPSocket.h"
#include "flow/Trace.h"
#include "flow/flow.h"
#include "flow/Platform.h"
#include "flow/network.h"

#include <openssl/rand.h>

#include <array>
#include <bit>
#include <cmath>
#include <cstdlib>
#include <cstring>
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

namespace island_authority {

namespace {

using Event = IslandMachine::Event;
using EventKind = IslandMachine::EventKind;
using Action = IslandMachine::Action;
using ActionKind = IslandMachine::ActionKind;

constexpr double EDGE_WAKE_MOST_SECONDS = 0.05;
constexpr uint32_t EDGE_LOCAL_NAME = 0x7f000001;
// Rows are read in pages of this many bytes, to the last: it bounds what one read carries, not how many there are.
constexpr int ROWS_PAGE_BYTES = 250000;
// How often an instance that is still reading its island back renews the lease, and how long it waits for that.
constexpr uint64_t RESTORING_RENEWS_EVERY_MILLISECONDS = LEASE_TERM_MILLISECONDS / 3;
constexpr int64_t RESTORING_RENEWAL_TIMEOUT_MILLISECONDS = LEASE_TERM_MILLISECONDS / 3;

uint64_t now_milliseconds() {
	return (uint64_t)(g_network->now() * 1000.0);
}

// fz draws from a pool the host fills. Under the simulator the host is the run's own generator. On a real
// network it is the server's cryptographic generator, the one its own TLS draws from.
void fill_entropy() {
	while (fz_entropy_pool_left() < 4096) {
		uint32_t drawn = 0;
		if (g_network->isSimulated()) {
			drawn = deterministicRandom()->randomUInt32();
		} else if (RAND_bytes((unsigned char*)&drawn, 4) != 1) {
			break;
		}
		if (fz_entropy_feed((const unsigned char*)&drawn, 4) != 0) {
			break;
		}
	}
}

bool is_loopback(IPAddress const& p_address) {
	if (p_address.isV6()) {
		IPAddress::IPAddressStore one{};
		one[15] = 1;
		return p_address.toV6() == one;
	}
	return p_address.toV4() >> 24 == 127;
}

// A session's token, never 0. Whoever has it has the session, and a client sees what the run's own generator gives.
// So on a real network it comes from the generator that TLS draws its keys from.
uint64_t draw_token() {
	uint64_t drawn = 0;
	if (g_network->isSimulated()) {
		drawn = deterministicRandom()->randomUInt64();
	} else if (RAND_bytes((unsigned char*)&drawn, sizeof drawn) != 1) {
		throw internal_error();
	}
	return drawn | 1;
}

// Thirteen days: a browser takes a certificate it is given the hash of only when it is valid for fourteen at most.
constexpr int64_t REAL_SESSION_SECONDS = 1123200;
constexpr double REAL_RENEW_SECONDS = REAL_SESSION_SECONDS / 2.0;

// The edge on a real network: off unless a port is set. The settings are read from the environment of the server
// process when an island's edge starts.
//   ISLAND_AUTHORITY_EDGE_PORT               the first UDP port; a zone's edge listens on this port plus its place
//   ISLAND_AUTHORITY_DISCOVERY_PORT          the first TCP port of the discovery (island_discovery.h), by the same
//                                            rule; there is none when it is not set
//   ISLAND_AUTHORITY_EDGE_SEED_FILE          a file of at least 32 bytes that seeds the session certificates; it
//                                            is a secret, and it is never in the tree
//   ISLAND_AUTHORITY_EDGE_CLIENT_DIRECTORY   where the root and a client's certificate and key are written for a
//                                            client to read, under zone-N; nothing is written when it is not set
//   ISLAND_AUTHORITY_EDGE_RENEW_SECONDS      how often the certificates are made again, for a test
// A session's player is the one its HELLO names, and nothing proves it yet. So the edge opens on a loopback address
// and on no other: an instance whose server has another address fails when it starts, and holds no island.
struct RealEdge {
	double renew_seconds = REAL_RENEW_SECONDS;
	int port = 0;
	int discovery_port = 0;
	std::string seed_file;
	std::string client_directory;
};
RealEdge real_edge() {
	RealEdge settings;
	const char* port = std::getenv("ISLAND_AUTHORITY_EDGE_PORT");
	const char* discovery_port = std::getenv("ISLAND_AUTHORITY_DISCOVERY_PORT");
	const char* seed_file = std::getenv("ISLAND_AUTHORITY_EDGE_SEED_FILE");
	const char* client_directory = std::getenv("ISLAND_AUTHORITY_EDGE_CLIENT_DIRECTORY");
	settings.port = port == nullptr ? 0 : std::atoi(port);
	settings.discovery_port = discovery_port == nullptr ? 0 : std::atoi(discovery_port);
	settings.seed_file = seed_file == nullptr ? "" : seed_file;
	settings.client_directory = client_directory == nullptr ? "" : client_directory;
	const char* renew_seconds = std::getenv("ISLAND_AUTHORITY_EDGE_RENEW_SECONDS");
	if (renew_seconds != nullptr && std::atof(renew_seconds) > 0) {
		settings.renew_seconds = std::min(std::atof(renew_seconds), REAL_RENEW_SECONDS);
	}
	if (settings.port <= 0 || settings.port > 65000 || settings.seed_file.empty()) {
		settings.port = 0;
	}
	if (settings.discovery_port < 0 || settings.discovery_port > 65000) {
		settings.discovery_port = 0;
	}
	return settings;
}
// A viewer that sees nothing of a neighbour, or stands nowhere, has nothing here.
using SeenAcross = std::set<std::pair<uint32_t, uint32_t>>; // by zone and gid

Key key_of(std::string const& p_bytes) {
	return Key(StringRef((const uint8_t*)p_bytes.data(), p_bytes.size()));
}

std::string pose_value(netphys::EntityPacket const& p_pose) {
	std::string value(POSE_BYTES, '\0');
	for (int axis = 0; axis < 3; axis++) {
		for (int index = 0; index < 8; index++) {
			value[axis * 8 + index] = (char)((uint64_t)p_pose.posUm[axis] >> (8 * index));
		}
		value[24 + axis * 2] = (char)((uint16_t)p_pose.vel[axis] & 0xff);
		value[25 + axis * 2] = (char)((uint16_t)p_pose.vel[axis] >> 8);
		value[30 + axis * 2] = (char)((uint16_t)p_pose.rot[axis] & 0xff);
		value[31 + axis * 2] = (char)((uint16_t)p_pose.rot[axis] >> 8);
	}
	return value;
}

// Whether the rules and facts prove predicate(first, second). A search that did not run to its end proves nothing.
Future<bool> holds(netphys::gate::FlowTxnAdapter& r_rows,
                   std::string p_predicate,
                   std::string p_first,
                   std::string p_second) {
	std::vector<std::vector<netphys::ByteString>> proofs;
	bool complete = false;
	co_await netphys::RelEngine<netphys::gate::FlowTxnAdapter>::queryComplete(
	    r_rows,
	    netphys::ByteView(p_predicate),
	    { netphys::ByteString(p_first), netphys::ByteString(p_second) },
	    proofs,
	    complete);
	co_return complete && !proofs.empty();
}

// One question of the rules: do the rules and facts prove predicate(first, second)?
struct RulesQuestion {
	std::string predicate;
	std::string first;
	std::string second;
};

// The one path by which an action asks the rules. The grants are rows another writer changes, so every question
// is read in the transaction that commits the action it is asked for. Every question must be proved.
Future<bool> rules_allow(netphys::gate::FlowTxnAdapter& r_rows, std::vector<RulesQuestion> p_questions) {
	for (RulesQuestion const& question : p_questions) {
		bool proved = co_await holds(r_rows, question.predicate, question.first, question.second);
		if (!proved) {
			co_return false;
		}
	}
	co_return true;
}

netphys::EntityPacket pose_of(const uint8_t* p_value) {
	netphys::EntityPacket pose;
	for (int axis = 0; axis < 3; axis++) {
		uint64_t position = 0;
		for (int index = 0; index < 8; index++) {
			position |= (uint64_t)p_value[axis * 8 + index] << (8 * index);
		}
		pose.posUm[axis] = (int64_t)position;
		pose.vel[axis] = (int16_t)((uint16_t)p_value[24 + axis * 2] | ((uint16_t)p_value[25 + axis * 2] << 8));
		pose.rot[axis] = (int16_t)((uint16_t)p_value[30 + axis * 2] | ((uint16_t)p_value[31 + axis * 2] << 8));
	}
	return pose;
}

std::string shown_value(IslandMachine::CubeState const& p_cube) {
	return netphys::keys::valueU32(p_cube.controller) + std::string(1, p_cube.built ? '\1' : '\0') +
	       pose_value(p_cube.pose);
}

// A cube of a zone, but for its gid, from what its shown row holds, as a packet such as its island delivers.
IslandMachine::CubeState shown_cube(uint32_t p_zone, const uint8_t* p_value) {
	IslandMachine::CubeState cube;
	cube.controller = (uint32_t)netphys::keys::parseU64(std::string_view((const char*)p_value, 4));
	cube.built = p_value[4] != 0;
	cube.pose = pose_of(p_value + 5);
	cube.pose.classOwner = ((uint32_t)netphys::CLASS_PROP << 24) | (cube.controller & 0xffffff);
	cube.pose.subIndex = p_zone;
	return cube;
}

// Reads the cubes a zone's shown rows have, by gid.
std::vector<IslandMachine::CubeState> shown_cubes(uint32_t p_zone, std::vector<KeyValue> const& p_rows) {
	std::vector<IslandMachine::CubeState> cubes;
	std::string prefix = shown_prefix(p_zone);
	for (KeyValueRef const& row : p_rows) {
		if (row.key.size() != (int)shown_key(p_zone, 0).size() || row.value.size() < (int)SHOWN_ROW_BYTES) {
			continue;
		}
		IslandMachine::CubeState cube = shown_cube(p_zone, row.value.begin());
		for (char digit : netphys::releng::decodeTrailingElement(netphys::gate::toByteString(row.key), prefix)) {
			cube.pose.gid = cube.pose.gid * 10 + (uint32_t)(digit - '0');
		}
		cubes.push_back(cube);
	}
	return cubes;
}

// The authority's commit of an action, fenced: the lease is read in the transaction that commits, so a holder
// whose island was taken commits nothing. It is reported as a conflict to the code it is handed to, and as
// `fenced` to the caller.
struct FencedTransaction : netphys::gate::FlowTxnAdapter {
	std::string lease;
	uint64_t owner = 0;
	uint64_t epoch = 0;
	bool fenced = false;
	// What the action asks of the rules before it commits. An action that is refused commits nothing.
	std::vector<RulesQuestion> questions;
	bool ungranted = false;
	// Planted: what a defect does not ask. It is asked here all the same, so that it is known when the answer was no.
	std::vector<RulesQuestion> unasked;
	const char* unasked_by = nullptr;
	// Rows written with the action, in its transaction.
	std::vector<std::pair<std::string, std::string>> rows;
	// A test's injection: the commit says it is about to go, and waits to be let.
	Promise<Void>* about_to_commit = nullptr;
	Future<Void> let_commit;

	Future<netphys::Unit> commit() {
		Optional<Value> raw = co_await transaction->get(key_of(lease));
		std::optional<netphys::keys::LeaseRecord> record;
		if (raw.present()) {
			record = netphys::keys::parseLease(netphys::gate::toByteString(raw.get()));
		}
		if (!record.has_value() || record->owner != owner || record->epoch != epoch) {
			fenced = true;
			throw not_committed();
		}
		if (!questions.empty()) {
			netphys::gate::FlowTxnAdapter& rows = *this;
			bool granted = co_await rules_allow(rows, questions);
			if (!granted) {
				ungranted = true;
				throw not_committed();
			}
		}
		if (!unasked.empty()) {
			netphys::gate::FlowTxnAdapter& rows = *this;
			bool granted = co_await rules_allow(rows, unasked);
			if (!granted) {
				planted_defects().took_effect(unasked_by);
			}
		}
		for (std::pair<std::string, std::string> const& row : rows) {
			transaction->set(key_of(row.first), key_of(row.second));
		}
		if (about_to_commit != nullptr) {
			Promise<Void>* said = about_to_commit;
			about_to_commit = nullptr;
			said->send(Void());
			co_await let_commit;
		}
		co_await transaction->commit();
		co_return netphys::Unit{};
	}
};

// A state on its way between two holders: which island and tick it is, whose lease it was shown under, and each cube
// as its gid and what its shown row would hold.
struct ShownState {
	constexpr static FileIdentifier file_identifier = 4710340;
	uint32_t zone = 0;
	uint64_t owner = 0;
	uint64_t epoch = 0;
	uint64_t tick = 0;
	uint64_t committed_tick = 0;
	std::string cubes;

	template <class Ar>
	void serialize(Ar& r_archive) {
		serializer(r_archive, zone, owner, epoch, tick, committed_tick, cubes);
	}
};
// What a holder tells another of its island: each cube as in a ShownState, and each person as their visit and a count
// of parts, and then their avatar and those parts as the packets that say them.
struct IslandToldState {
	constexpr static FileIdentifier file_identifier = 4710342;
	uint32_t zone = 0;
	uint64_t owner = 0;
	uint64_t epoch = 0;
	uint64_t tick = 0;
	bool whole = false;
	uint64_t clock = 0;
	uint64_t echo = 0;
	uint64_t echo_held = 0;
	std::string cubes;
	std::string people;

	template <class Ar>
	void serialize(Ar& r_archive) {
		serializer(r_archive, zone, owner, epoch, tick, whole, clock, echo, echo_held, cubes, people);
	}
};
struct IslandFeed {
	constexpr static FileIdentifier file_identifier = 4710341;
	RequestStream<ShownState> shown;
	RequestStream<IslandToldState> told;

	template <class Ar>
	void serialize(Ar& r_archive) {
		serializer(r_archive, shown, told);
	}
};

// What a packet says of a cube but for its tick.
struct CubeSaid {
	uint32_t controller = 0;
	std::array<int64_t, 3> position = {};
	std::array<int64_t, 3> velocity = {};
	std::array<int64_t, 3> rotation = {};
	bool operator==(CubeSaid const&) const = default;
};

struct IslandShell {
	Database database;
	UID id;
	uint32_t zone = ISLAND_ZONE;
	uint32_t place = 0; // the zone's, by its row: which of the edge's ports it is
	uint64_t owner = 0;
	Reference<IslandLeaseHeld> lease_held;
	PromiseStream<Event> mailbox;

	Reference<netphys_flow::UdpEdge> edge;
	std::unique_ptr<netphys::SessionLeaves> leaves;
	netphys::SessionCredentials credentials;
	std::string certificate_hash; // of the certificate a new session is shown, on a real network
	std::unique_ptr<netphys::SpaceFeed> feed;
	AsyncTrigger feed_changed;
	uint64_t heartbeat_sent_microseconds = 0;
	uint64_t party_sent_microseconds = 0;
	uint64_t timer_ticks_seen = 0; // the tick periods of this holder already counted in a measurement
	uint64_t spans_waited_seen = 0;
	uint64_t pushes_moved_seen = 0;
	uint64_t pushes_behind_seen = 0;
	uint64_t idle_at_bound_seen = 0;
	double span_first_sent = 0; // when the rows of the span commit in flight were first sent
	uint64_t party_seed = 0; // the seed the island's party is on, written with its row
	Action last_tick; // the tick delivered before this one, for the planted stale delivery
	std::map<uint64_t, std::vector<CubeSeen>> last_handed; // and what each session was handed in it
	// What each session that was up was handed in the last tick: the cubes it keeps out to 52 m.
	std::map<uint64_t, std::set<uint32_t>> seen_by_session;

	std::map<uint64_t, std::set<uint32_t>> seen_people_by_session; // the same, of the people
	std::map<uint64_t, SeenAcross> seen_across_by_session; // the same, of the neighbouring islands' cubes
	// The neighbours' states of the last ticks delivered, the newest last, for the planted late one.
	std::deque<std::vector<IslandMachine::NeighbourLive>> live_before;
	// What each viewer has been told of, near and far, by its session; and of each person, which island's tick it was.
	struct Viewer {
		netphys::sight::Sight<CubeSaid> sight;
		std::map<uint32_t, netphys::intents::Told> people; // by player
		std::map<uint32_t, uint64_t> left_at; // by player: the step at which they were found to have left
		std::set<uint32_t> with_parts; // whose tracked parts it is sent
	};
	std::map<std::pair<uint32_t, uint32_t>, netphys::intents::PartTold> parts_told; // by player and part
	std::set<std::pair<uint32_t, uint32_t>> parts_due; // in this step, to whoever has had them
	std::map<uint64_t, Viewer> viewers;
	uint64_t steps = 0; // ticks delivered, which go on when the island's ticks are counted from another holder's
	IslandFeed feed_in; // where the holders of neighbouring islands send
	std::map<uint64_t, IslandFeed> feeds; // and where each of them takes it, by its id, as its row has it

	// Last, so that the transactions in flight stop before what they post to is gone.
	ActorCollection in_flight{ false };
	std::set<uint64_t> redirecting; // the connections whose redirect is being read
	// The connection at each address: its engine, which session of that engine it is, and the number it is known by
	// here. A number is given once. So what was asked by a connection that is gone, or is still on its way to it, is
	// never another's that has its address since.
	struct Connection {
		fz_quic* quic = nullptr;
		uint64_t opened = 0;
		uint64_t number = 0;
	};
	std::map<uint64_t, Connection> connections; // by address
	uint64_t connections_numbered = 0;

	uint64_t number_of(netphys::SpaceSession const& p_session) const {
		std::map<uint64_t, Connection>::const_iterator known = connections.find(address_of(p_session));
		return known == connections.end() ? 0 : known->second.number;
	}
	netphys::SpaceSession* session_numbered(uint64_t p_number) {
		for (std::map<uint64_t, netphys::SpaceSession>::iterator entry = feed->begin(); entry != feed->end(); ++entry) {
			if (p_number != 0 && number_of(entry->second) == p_number) {
				return &entry->second;
			}
		}
		return nullptr;
	}
	static uint64_t address_of(netphys::SpaceSession const& p_session) {
		return ((uint64_t)p_session.ip << 16) | p_session.port;
	}

	Future<Void> perform(const Action& p_action, std::vector<Event>& r_next);
};

// Where this process's edge listens. The simulator marks an address public, and a participant that reads the
// address from the directory gets it so.
NetworkAddress edge_address() {
	NetworkAddress local = g_network->getLocalAddress();
	return NetworkAddress(local.ip, island_edge_port(local), true, false);
}

// A transaction of the island, bounded: its result, or nothing when the time it may take has passed. The native
// transaction has no timeout of its own (the option of that name belongs to the layer above it), so the island
// races the transaction with the clock. A transaction that is dropped this way may still land: nothing is known of
// it, and it is never read as failed.
template <class T>
Future<Optional<T>> within(Future<T> p_transaction, int64_t p_milliseconds) {
	Optional<T> result;
	co_await Choose()
	    .When(p_transaction, [&result](T const& p_value) { result = p_value; })
	    .When(delay((double)p_milliseconds / 1000.0), [](Void const&) {})
	    .run();
	co_return result;
}

// The rows from p_begin to before p_end that one page holds.
Future<RangeResult> read_page(Transaction* p_transaction, Key p_begin, Key p_end) {
	int bytes = planted_defects().rows_page_bytes != 0 ? planted_defects().rows_page_bytes : ROWS_PAGE_BYTES;
	RangeResult page = co_await p_transaction->getRange(KeyRangeRef(p_begin, p_end),
	                                                    GetRangeLimits(GetRangeLimits::ROW_LIMIT_UNLIMITED, bytes));
	co_return page;
}

// Adds a page to the rows, and moves p_begin past it. False when it was the last page.
bool take_page(RangeResult const& p_page, std::vector<KeyValue>& r_rows, Key& r_begin) {
	for (KeyValueRef const& row : p_page) {
		r_rows.push_back(row);
	}
	if (p_page.more && planted_defects().first_page_only) {
		planted_defects().took_effect("first_page_only");
		return false;
	}
	if (p_page.more && !p_page.empty()) {
		r_begin = keyAfter(p_page.back().key);
	}
	return p_page.more;
}

// Every row under a prefix as one transaction sees them. A page that fails throws, for the caller to begin again.
Future<std::vector<KeyValue>> rows_in(Transaction* p_transaction, std::string p_prefix) {
	std::string prefix_end = netphys::releng::strinc(p_prefix);
	Key begin = key_of(p_prefix);
	Key end = key_of(prefix_end);
	std::vector<KeyValue> rows;
	for (;;) {
		RangeResult page = co_await read_page(p_transaction, begin, end);
		if (!take_page(page, rows, begin)) {
			co_return rows;
		}
	}
}

Future<RangeResult> read_page_alone(IslandShell* p_shell, Key p_begin, Key p_end) {
	Transaction transaction(p_shell->database);
	for (;;) {
		Error failure;
		try {
			RangeResult page = co_await read_page(&transaction, p_begin, p_end);
			co_return page;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error;
		}
		co_await transaction.onError(failure);
	}
}

// Every row under a prefix, each page in a transaction of its own, so that an island may have more rows than one
// transaction can live to read. The rows must not change meanwhile. Those of an island that was just claimed don't:
// whoever writes them reads the lease, and conflicts with the claim.
Future<std::vector<KeyValue>> rows_of(IslandShell* p_shell, std::string p_prefix) {
	std::string prefix_end = netphys::releng::strinc(p_prefix);
	Key begin = key_of(p_prefix);
	Key end = key_of(prefix_end);
	std::vector<KeyValue> rows;
	for (;;) {
		Optional<RangeResult> page =
		    co_await within(read_page_alone(p_shell, begin, end), RESTORE_TIMEOUT_MILLISECONDS);
		if (page.present() && !take_page(page.get(), rows, begin)) {
			co_return rows;
		}
	}
}

// What a holder reads when it takes an island: the tick it resumes from, which is the last one a commit covered,
// and its cubes where the rows have them. The motion the holder before had shown and not committed is gone, and
// nothing else is.
Future<Event> restore_island(IslandShell* p_shell) {
	CommittedSpan span;
	std::vector<std::pair<uint32_t, netphys::EntityPacket>> restored;
	bool started = false;
	std::vector<uint32_t> restored_built;
	std::vector<std::pair<uint32_t, uint32_t>> restored_held;
	std::vector<std::pair<uint32_t, netphys::player::Place>> restored_places;
	uint64_t party_seed = 0;
	uint64_t party_period = 0;
	party_schedule::Point party_point;

	std::vector<KeyValue> controllers = co_await rows_of(p_shell, zone_prefix(CONTROLLER_TAG, p_shell->zone));
	std::map<uint32_t, uint32_t> controller_of; // by gid
	for (KeyValue const& row : controllers) {
		if (row.key.size() == (int)controller_key(p_shell->zone, 0).size()) {
			uint32_t gid = (uint32_t)netphys::keys::parseU64(netphys::gate::toByteString(row.key.substr(5, 4)));
			controller_of[gid] = (uint32_t)netphys::keys::parseU64(netphys::gate::toByteString(row.value));
		}
	}
	std::map<uint32_t, uint32_t> const holds = controller_of;
	std::vector<KeyValue> poses = co_await rows_of(p_shell, zone_prefix(POSE_TAG, p_shell->zone));
	for (KeyValue const& row : poses) {
		if (row.key.size() != (int)pose_key(p_shell->zone, 0).size() || row.value.size() < (int)POSE_BYTES) {
			continue;
		}
		netphys::EntityPacket pose = pose_of(row.value.begin());
		pose.gid = (uint32_t)netphys::keys::parseU64(netphys::gate::toByteString(row.key.substr(5, 4)));
		pose.subIndex = p_shell->zone;
		std::map<uint32_t, uint32_t>::iterator held = controller_of.find(pose.gid);
		uint32_t controller = held == controller_of.end() ? 0 : held->second;
		pose.classOwner = ((uint32_t)netphys::CLASS_PROP << 24) | (controller & 0xffffff);
		restored.emplace_back(controller, pose);
		if (held != controller_of.end()) {
			controller_of.erase(held);
		}
	}
	std::vector<KeyValue> builds = co_await rows_of(p_shell, builds_prefix(p_shell->zone));
	for (KeyValue const& row : builds) {
		std::optional<BuildRow> parsed = parse_build_row(netphys::gate::toByteString(row.value));
		if (parsed.has_value()) {
			restored_built.push_back(parsed->build.gid);
		}
	}
	std::string people_rows = people_prefix(p_shell->zone);
	std::vector<KeyValue> people = co_await rows_of(p_shell, people_rows);
	for (KeyValue const& row : people) {
		std::optional<netphys::player::Place> root = parse_person(netphys::gate::toByteString(row.value));
		if (!root.has_value()) {
			continue;
		}
		uint32_t player = 0;
		for (char digit : netphys::releng::decodeTrailingElement(netphys::gate::toByteString(row.key), people_rows)) {
			player = player * 10 + (uint32_t)(digit - '0');
		}
		restored_places.push_back({ player, *root });
	}
	std::vector<KeyValue> shown = co_await rows_of(p_shell, shown_prefix(p_shell->zone));
	std::vector<IslandMachine::CubeState> restored_shown = shown_cubes(p_shell->zone, shown);
	// The builds, for an island that starts in its scene: a build may have committed before the island's first span.
	std::vector<std::pair<uint32_t, netphys::EntityPacket>> built_poses;
	for (std::pair<uint32_t, netphys::EntityPacket> const& cube : restored) {
		if (std::find(restored_built.begin(), restored_built.end(), cube.second.gid) != restored_built.end()) {
			built_poses.push_back(cube);
		}
	}
	Transaction read(p_shell->database);
	netphys::gate::FlowTxnAdapter reader{ &read };
	std::vector<netphys::player::Place> start_points;
	for (;;) {
		Error failure;
		try {
			started = false;
			Optional<Value> raw = co_await read.get(key_of(span_key(p_shell->zone)));
			if (raw.present()) {
				span = parse_span(netphys::gate::toByteString(raw.get())).value_or(CommittedSpan{});
			}
			// An island that never committed a span starts in its scene (NetphysScene.h), when it has one, whatever
			// poses a seeding left. A later holder goes on from the poses.
			std::vector<netphys::scene::Place> places = co_await netphys::scene::readScene(reader, p_shell->zone);
			start_points = start_points_about(places);
			if (!raw.present()) {
				started = !places.empty();
				if (started) {
					restored = built_poses;
					controller_of = holds;
					for (std::pair<uint32_t, netphys::EntityPacket> const& cube : built_poses) {
						controller_of.erase(cube.second.gid);
					}
				}
				for (netphys::scene::Place const& place : places) {
					if (std::find(restored_built.begin(), restored_built.end(), place.gid) != restored_built.end()) {
						continue;
					}
					netphys::EntityPacket pose;
					pose.gid = place.gid;
					pose.subIndex = p_shell->zone;
					std::copy(std::begin(place.micrometres), std::end(place.micrometres), std::begin(pose.posUm));
					netphys::encodeRotSwingTwist(place.quat, pose.rot);
					std::map<uint32_t, uint32_t>::iterator held = controller_of.find(place.gid);
					uint32_t controller = held == controller_of.end() ? 0 : held->second;
					pose.classOwner = ((uint32_t)netphys::CLASS_PROP << 24) | (controller & 0xffffff);
					restored.emplace_back(controller, pose);
					controller_of.erase(place.gid);
				}
			}
			Optional<Value> seed = co_await read.get(key_of(party_seed_key()));
			party_seed = seed.present() ? netphys::keys::parseU64(netphys::gate::toByteString(seed.get())) : 0;
			Optional<Value> party = co_await read.get(key_of(party_key(p_shell->zone)));
			bool on_this_seed = false;
			if (party.present() && party.get().size() >= 24) {
				std::string value = netphys::gate::toByteString(party.get());
				party_period = netphys::keys::parseU64(std::string_view(value).substr(0, 8));
				party_point.x = (int64_t)netphys::keys::parseU64(std::string_view(value).substr(8, 8));
				party_point.z = (int64_t)netphys::keys::parseU64(std::string_view(value).substr(16, 8));
				uint64_t seed_of_row =
				    value.size() >= 32 ? netphys::keys::parseU64(std::string_view(value).substr(24, 8)) : 0;
				on_this_seed = seed_of_row == party_seed;
			}
			// With no row the party is at period 0. A point that was reached under another seed is not on this
			// seed's schedule: the period stands, and the point is this seed's for it.
			if (!on_this_seed) {
				party_point = party_schedule::point_of_period(party_seed, party_period);
			}
			break;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error;
		}
		co_await read.onError(failure);
	}
	Event event;
	event.kind = EventKind::claimed;
	event.zone = p_shell->zone;
	event.committed_tick = span.last_tick;
	event.started = started;
	event.restored = std::move(restored);
	restored_held.assign(controller_of.begin(), controller_of.end());
	event.restored_held = std::move(restored_held);
	event.restored_built = std::move(restored_built);
	event.restored_shown = std::move(restored_shown);
	event.restored_places = std::move(restored_places);
	event.start_points = std::move(start_points);
	event.shown_epoch = span.shown_epoch;
	event.party_seed = party_seed;
	event.party_period = party_period;
	event.party_point = party_point;
	co_return event;
}

// Where this instance takes its neighbours' states, for their holders: written before it holds anything.
Future<Void> publish_feed(IslandShell* p_shell) {
	ProtocolVersion version = currentProtocolVersion();
	version.addObjectSerializerFlag();
	Value feed = ObjectWriter::toValue(p_shell->feed_in, IncludeVersion(version));
	Transaction transaction(p_shell->database);
	for (;;) {
		Error failure;
		try {
			transaction.set(key_of(feed_key(p_shell->owner)), feed);
			co_await transaction.commit();
			co_return;
		} catch (Error& error) {
			failure = error;
		}
		co_await transaction.onError(failure);
	}
}

// Every zone there is, in the order of the rows.
Future<std::vector<IslandZone>> read_zones(Database p_database) {
	std::vector<IslandZone> zones;
	Transaction transaction(p_database);
	for (;;) {
		Error failure;
		try {
			std::vector<KeyValue> rows = co_await rows_in(&transaction, zones_prefix());
			zones.clear();
			for (KeyValue const& row : rows) {
				std::optional<IslandZone> zone =
				    parse_zone_row(netphys::gate::toByteString(row.key), netphys::gate::toByteString(row.value));
				if (zone.has_value()) {
					zones.push_back(zone.value());
				}
			}
			break;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error;
		}
		co_await transaction.onError(failure);
	}
	if (zones.empty()) {
		for (uint32_t zone = 0; zone < ISLAND_ZONE_COUNT; zone++) {
			zones.push_back(IslandZone{ zone, zone });
		}
	}
	co_return zones;
}

// Reading an island back may take longer than its lease lasts, so the lease is renewed meanwhile. Ends when the
// lease is another's.
Future<Void> renew_while_restoring(IslandShell* p_shell, uint64_t p_epoch, uint64_t* r_renewed_at) {
	const PlantedDefects& defects = planted_defects();
	Transaction transaction(p_shell->database);
	netphys::gate::FlowTxnAdapter adapter{ &transaction };
	for (;;) {
		co_await delay((double)RESTORING_RENEWS_EVERY_MILLISECONDS / 1000.0);
		if (defects.restoring_unrenewed) {
			defects.took_effect("restoring_unrenewed");
			continue;
		}
		uint64_t sent = now_milliseconds();
		Optional<int> renewed = co_await within(
		    netphys::leaseRenew(adapter, p_shell->zone, p_shell->owner, p_epoch, sent, LEASE_TERM_MILLISECONDS),
		    RESTORING_RENEWAL_TIMEOUT_MILLISECONDS);
		transaction.reset();
		if (renewed.present() && renewed.get() == netphys::LEASE_FENCED) {
			co_return;
		}
		if (renewed.present() && renewed.get() == netphys::LEASE_COMMITTED) {
			*r_renewed_at = sent;
			if (observations().recording) {
				observations().claims.push_back(
				    Observations::Renewal{ p_shell->zone, p_shell->owner, p_epoch, (double)sent / 1000.0, now() });
			}
		}
	}
}

Future<Event> restore_delayed(IslandShell* p_shell) {
	int& delays = planted_defects().restores_to_delay;
	if (delays != 0) {
		delays -= delays > 0 ? 1 : 0;
		co_await delay(planted_defects().restore_delay_seconds);
	}
	Event event = co_await restore_island(p_shell);
	co_return event;
}

// Asks for each island in turn until one is free, and takes it. r_zones is every zone there was then.
Future<netphys::ClaimResult> claim_free_island(IslandShell* p_shell,
                                               uint64_t* r_claimed_at,
                                               std::vector<IslandZone>* r_zones) {
	Transaction transaction(p_shell->database);
	netphys::gate::FlowTxnAdapter adapter{ &transaction };
	// It asks for its own zone first, by its id, so that instances that start together spread over the zones.
	netphys::ClaimResult claim;
	std::vector<IslandZone> zones;
	for (;;) {
		// Read again at each pass, so that a standby takes a zone whose row was written after it started.
		std::vector<IslandZone> there_are = co_await read_zones(p_shell->database);
		zones = there_are;
		size_t first = (size_t)(p_shell->owner % zones.size());
		for (size_t offset = 0; offset < zones.size() && !claim.claimed; offset++) {
			if (planted_defects().standbys_wait) {
				break;
			}
			IslandZone const candidate = zones[(first + offset) % zones.size()];
			uint32_t zone = candidate.zone;
			try {
				*r_claimed_at = now_milliseconds(); // the lease's term counts from here
				Optional<netphys::ClaimResult> answered = co_await within(
				    netphys::leaseClaim(adapter, zone, p_shell->owner, *r_claimed_at, LEASE_TERM_MILLISECONDS),
				    RESTORE_TIMEOUT_MILLISECONDS);
				if (answered.present()) {
					claim = answered.get();
				}
				if (claim.claimed) {
					p_shell->zone = zone;
					p_shell->place = candidate.place;
				}
			} catch (Error& error) {
				// A claim that ran out of time may have landed all the same. A later one takes the island again,
				// at once or when that term has passed, under a new epoch.
				if (error.code() != error_code_timed_out && error.code() != error_code_transaction_timed_out) {
					throw;
				}
			}
			transaction.reset();
		}
		if (claim.claimed) {
			*r_zones = zones;
			co_return claim;
		}
		co_await delay(0.5); // a standby: every zone has a holder whose lease has not passed
	}
}

Future<Void> claim_island(IslandShell* p_shell) {
	{
		Transaction transaction(p_shell->database);
		netphys::gate::FlowTxnAdapter adapter{ &transaction };
		if (g_network->isSimulated()) {
			// Where this instance's edge is, for the directory: written before it holds anything, so that every
			// instance is listed, a standby too.
			std::string endpoint = endpoint_value(edge_address());
			co_await netphys::nodeEndpointPublish(adapter, p_shell->owner, netphys::ByteView(endpoint));
		}
		co_await publish_feed(p_shell);
	}
	netphys::ClaimResult claim;
	uint64_t renewed_at = 0;
	std::vector<IslandZone> zones;
	Optional<Event> read;
	while (!read.present()) {
		claim = co_await claim_free_island(p_shell, &renewed_at, &zones);
		p_shell->lease_held->zone = p_shell->zone;
		p_shell->lease_held->epoch = claim.epoch;
		p_shell->lease_held->held = true;
		if (observations().recording) {
			observations().claims.push_back(Observations::Renewal{
			    p_shell->zone, p_shell->owner, claim.epoch, (double)renewed_at / 1000.0, now() });
		}
		Future<Void> lost = renew_while_restoring(p_shell, claim.epoch, &renewed_at);
		co_await Choose()
		    .When(restore_delayed(p_shell), [&read](Event const& p_read) { read = p_read; })
		    .When(lost, [](Void const&) {})
		    .run();
		if (!read.present()) {
			p_shell->lease_held->held = false;
			TraceEvent("IslandAuthority_LostWhileRestoring", p_shell->id)
			    .detail("Zone", p_shell->zone)
			    .detail("Epoch", claim.epoch);
		}
	}
	Event event = read.get();
	event.epoch = claim.epoch;
	event.sequence = claim.tick;
	for (IslandZone const& zone : zones) {
		event.zones.push_back(zone.zone);
	}
	event.lease_renewed_at = renewed_at;
	p_shell->party_seed = event.party_seed;
	TraceEvent("IslandAuthority_Claimed", p_shell->id)
	    .detail("Zone", p_shell->zone)
	    .detail("Owner", p_shell->owner)
	    .detail("Epoch", claim.epoch)
	    .detail("Sequence", claim.tick)
	    .detail("Tick", event.committed_tick);
	p_shell->mailbox.send(event);
}

// The neighbouring islands as their rows have them, all in one transaction: the span says which tick, the shown rows
// are what was delivered at it, and the lease says who holds the island and so where a state is sent. Nothing is
// written.
Future<Event> read_neighbours_in_transaction(IslandShell* p_shell, std::vector<std::pair<uint32_t, uint32_t>> p_rings) {
	Transaction transaction(p_shell->database);
	Event event;
	event.kind = EventKind::neighbours_read;
	for (;;) {
		Error failure;
		try {
			event.neighbours.clear();
			double started = now();
			for (std::pair<uint32_t, uint32_t> const& to_read : p_rings) {
				uint32_t zone = to_read.first;
				Future<Optional<Value>> span_row = transaction.get(key_of(span_key(zone)));
				Future<std::vector<KeyValue>> shown_rows = rows_in(&transaction, shown_prefix(zone));
				Future<Optional<Value>> lease_row = transaction.get(key_of(lease_key(zone)));
				Optional<Value> raw = co_await span_row;
				Optional<Value> lease = co_await lease_row;
				std::vector<KeyValue> rows = co_await shown_rows;
				CommittedSpan span;
				if (raw.present()) {
					span = parse_span(netphys::gate::toByteString(raw.get())).value_or(CommittedSpan{});
				}
				IslandMachine::NeighbourReading reading;
				reading.zone = zone;
				reading.epoch = span.shown_epoch;
				// A span of a holder that has not delivered a tick, on an island where none was ever delivered.
				reading.tick = span.shown_epoch == 0 ? 0 : span.last_tick;
				reading.started = started;
				reading.cubes = shown_cubes(zone, rows);
				std::optional<netphys::keys::LeaseRecord> record;
				if (lease.present()) {
					record = netphys::keys::parseLease(netphys::gate::toByteString(lease.get()));
				}
				if (record.has_value()) {
					reading.lease_epoch = record->epoch;
					if (record->owner != 0 && !p_shell->feeds.contains(record->owner)) {
						Optional<Value> feed = co_await transaction.get(key_of(feed_key(record->owner)));
						if (feed.present()) {
							ObjectReader reader(feed.get().begin(), IncludeVersion());
							IslandFeed theirs;
							reader.deserialize(theirs);
							p_shell->feeds[record->owner] = theirs;
						}
					}
					reading.lease_owner = p_shell->feeds.contains(record->owner) ? record->owner : 0;
				}
				event.neighbours.push_back(std::move(reading));
			}
			event.outcome = ANSWER_COMMITTED;
			co_return event;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error;
		}
		co_await transaction.onError(failure);
	}
}

Future<Void> read_neighbours(IslandShell* p_shell, Action p_action) {
	// Recorded when it is asked for, so that one that never ends is on the record too.
	size_t recorded_from = observations().readings.size();
	bool recorded = observations().recording;
	if (recorded) {
		for (std::pair<uint32_t, uint32_t> const& to_read : p_action.rings) {
			RingReading reading;
			reading.owner = p_shell->owner;
			reading.zone = to_read.first;
			reading.ring = to_read.second;
			reading.asked_at = now();
			reading.of_zone = p_shell->zone;
			reading.of_epoch = p_shell->lease_held->epoch;
			observations().readings.push_back(reading);
		}
	}
	Optional<Event> read =
	    co_await within(read_neighbours_in_transaction(p_shell, p_action.rings), ACTION_TIMEOUT_MILLISECONDS);
	if (recorded && observations().readings.size() >= recorded_from + p_action.rings.size()) {
		for (size_t index = 0; index < p_action.rings.size(); index++) {
			RingReading& reading = observations().readings[recorded_from + index];
			reading.ended_at = now();
			if (read.present()) {
				for (IslandMachine::NeighbourReading const& rows : read.get().neighbours) {
					if (rows.zone == reading.zone) {
						reading.answered = true;
						reading.epoch = rows.epoch;
						reading.tick = rows.tick;
						reading.lease_epoch = rows.lease_epoch;
					}
				}
			}
		}
	}
	Event event;
	if (read.present()) {
		event = read.get();
	} else {
		event.kind = EventKind::neighbours_read;
		event.outcome = ANSWER_UNKNOWN;
	}
	p_shell->mailbox.send(event);
}

// An action's transaction. It answers COMMITTED, DENIED or CONFLICT when that is known. When it ends any other
// way, out of time among them, it may still land, and the machine is told that nothing is known.
// The session a request's row is under. Planted: the player, as before sessions, so that a new session's first
// identity is another session's.
uint64_t identity_scope(Action const& p_action) {
	return planted_defects().identity_not_scoped ? p_action.request.player : p_action.token;
}

Future<Event> answer_action(IslandShell* p_shell,
                            Action p_action,
                            Promise<Void>* p_about_to_commit = nullptr,
                            Future<Void> p_let_commit = Void()) {
	Transaction transaction(p_shell->database);
	FencedTransaction adapter;
	adapter.about_to_commit = p_about_to_commit;
	adapter.let_commit = p_let_commit;
	adapter.transaction = &transaction;
	adapter.lease = lease_key(p_shell->zone);
	adapter.owner = p_shell->owner;
	adapter.epoch = p_action.epoch;
	for (netphys::EntityPacket const& pose : p_action.poses) {
		adapter.rows.push_back({ pose_key(p_shell->zone, pose.gid), pose_value(pose) });
	}
	bool takes = p_action.request.action == netphys::OP_GRAB || p_action.request.action == netphys::OP_TAKE;
	if (takes) {
		std::string player = std::to_string(p_action.request.player);
		adapter.unasked_by = "grant_check_skipped";
		std::vector<RulesQuestion>& asked = planted_defects().grant_check_skipped ? adapter.unasked : adapter.questions;
		asked.push_back(RulesQuestion{ "may_grab", player, "cube" });
		asked.push_back(RulesQuestion{ "member", player, std::to_string(p_shell->zone) });
	}
	netphys::CubeAuthority committed;
	Event event;
	event.kind = EventKind::applied;
	event.session = p_action.session;
	event.request = p_action.request;
	event.gid = p_action.request.gid;
	event.identified = p_action.identified;
	event.request_identity = p_action.request_identity;
	if (p_action.identified) {
		std::string request = request_key(identity_scope(p_action), p_action.request_identity);
		uint8_t before = 0;
		for (;;) {
			Error failure;
			try {
				Optional<Value> row = co_await transaction.get(key_of(request));
				before = row.present() ? request_state(netphys::gate::toByteString(row.get()), now_milliseconds()) : 0;
				if (!planted_defects().identity_not_scoped) {
					break;
				}
				if (before == 0) {
					planted_defects().identity_of[request] = p_action.token;
				} else if (planted_defects().identity_of[request] != p_action.token) {
					planted_defects().took_effect("identity_not_scoped"); // the row is another session's request
				}
				break;
			} catch (Error& error) {
				failure = error;
			}
			co_await transaction.onError(failure);
		}
		if (before != 0) {
			// The same request, sent again: it committed, or it was refused when its commit ran out of time.
			event.outcome = before == REQUEST_COMMITTED ? ANSWER_COMMITTED : ANSWER_BUSY;
			event.repeated = true;
			co_return event;
		}
		adapter.rows.push_back({ request, request_value(REQUEST_COMMITTED, now_milliseconds()) });
	}
	try {
		event.outcome = co_await netphys::rebacApply(adapter,
		                                             p_shell->zone,
		                                             p_action.request.gid,
		                                             p_action.request.player,
		                                             (int)p_action.request.action,
		                                             &committed);
	} catch (Error& error) {
		if (error.code() == error_code_actor_cancelled) {
			throw;
		}
		TraceEvent("IslandAuthority_ActionUnknown", p_shell->id).errorUnsuppressed(error).detail("Gid", event.gid);
		event.outcome = ANSWER_UNKNOWN;
	}
	if (adapter.ungranted) {
		event.outcome = netphys::OUT_DENIED;
	}
	// A release of a cube that nobody holds changes nothing and is answered as done: whoever asks wanted the cube
	// let go, and it is. A release is refused only when another holds the cube. The hold has no term here yet; when
	// it has one, a release that comes after the term is this case.
	if (event.outcome == netphys::OUT_DENIED && p_action.request.action == netphys::OP_RELEASE) {
		try {
			Optional<Value> holder = co_await transaction.get(key_of(controller_key(p_shell->zone, event.gid)));
			bool free = !holder.present() || netphys::keys::parseU64(netphys::gate::toByteString(holder.get())) == 0;
			if (free && planted_defects().free_release_refused) {
				planted_defects().took_effect("free_release_refused");
			} else if (free) {
				event.outcome = ANSWER_COMMITTED;
				event.repeated = true;
			}
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
		}
	}
	event.controller = committed.owner;
	event.fenced = adapter.fenced;
	TraceEvent("IslandAuthority_Action", p_shell->id)
	    .detail("Action", (int)p_action.request.action)
	    .detail("Gid", event.gid)
	    .detail("Player", p_action.request.player)
	    .detail("Outcome", event.outcome)
	    .detail("Ungranted", adapter.ungranted);
	co_return event;
}

// What became of a request whose commit ran out of time or ended unknown. Its row is read: COMMITTED, and the
// action landed; REFUSED, and it was settled before. With no row, REFUSED is written, and the commit that is still
// on its way, which read the row as absent, conflicts with it and writes nothing. The answer is then certain:
// committed, or not done. It returns the state the row has, or 0 when this transaction too ends unknown.
Future<uint8_t> settle_request(IslandShell* p_shell, Action p_action) {
	std::string request = request_key(identity_scope(p_action), p_action.request_identity);
	Transaction transaction(p_shell->database);
	for (;;) {
		Error failure;
		try {
			Optional<Value> row = co_await transaction.get(key_of(request));
			uint8_t state =
			    row.present() ? request_state(netphys::gate::toByteString(row.get()), now_milliseconds()) : 0;
			if (state != 0) {
				co_return state;
			}
			if (planted_defects().refusal_not_written) {
				planted_defects().took_effect("refusal_not_written");
				co_return REQUEST_REFUSED; // planted: said, and not written
			}
			std::string refused = request_value(REQUEST_REFUSED, now_milliseconds());
			transaction.set(key_of(request), key_of(refused));
			co_await transaction.commit();
			co_return REQUEST_REFUSED;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error;
		}
		co_await transaction.onError(failure);
	}
}

Future<Void> apply_action(IslandShell* p_shell, Action p_action) {
	double started = now();
	if (p_action.identified && planted_defects().actions_to_hold > 0) {
		co_await delay(1.0); // a test's injection: longer than a client waits before it sends the request again
	}
	Optional<Event> answered;
	bool late = p_action.identified && planted_defects().actions_to_land_late > 0;
	Promise<Void> about_to_commit;
	Promise<Void> let_commit;
	Future<Event> landing_late;
	if (late) {
		// A test's injection: the action's commit is held as if it were lost on its way, the action is settled as
		// one that ran out of time, and only then is the commit let go.
		planted_defects().actions_to_land_late--;
		landing_late = answer_action(p_shell, p_action, &about_to_commit, let_commit.getFuture());
		Optional<Void> reached = co_await within(about_to_commit.getFuture(), ACTION_TIMEOUT_MILLISECONDS);
		if (!reached.present() || landing_late.isReady()) {
			late = false;
			let_commit.send(Void());
			Event ended = co_await landing_late;
			answered = ended;
		}
	} else {
		Optional<Event> ended = co_await within(answer_action(p_shell, p_action), ACTION_TIMEOUT_MILLISECONDS);
		answered = ended;
	}
	if (observations().recording) {
		observations().measured[p_shell->zone].action_seconds += now() - started;
	}
	Event event;
	if (answered.present()) {
		event = answered.get();
	} else {
		event.kind = EventKind::applied;
		event.session = p_action.session;
		event.request = p_action.request;
		event.gid = p_action.request.gid;
		event.identified = p_action.identified;
		event.request_identity = p_action.request_identity;
		event.outcome = ANSWER_UNKNOWN;
	}
	// A conflict is certain of this transaction and not of a copy of the request that waits in the queue, so it is
	// settled like one that ended unknown.
	bool of_this_alone = event.outcome == ANSWER_CONFLICT && !event.repeated && !event.fenced;
	if (of_this_alone && p_action.identified && planted_defects().conflict_unsettled) {
		planted_defects().took_effect("conflict_unsettled");
	}
	bool unsettled = event.outcome == ANSWER_UNKNOWN || (of_this_alone && !planted_defects().conflict_unsettled);
	if (unsettled && p_action.identified) {
		event.outcome = ANSWER_UNKNOWN;
		Optional<uint8_t> settled = co_await within(settle_request(p_shell, p_action), ACTION_TIMEOUT_MILLISECONDS);
		if (settled.present() && settled.get() != 0) {
			event.outcome = settled.get() == REQUEST_COMMITTED ? ANSWER_COMMITTED : ANSWER_BUSY;
			event.repeated = true;
			event.reload = settled.get() == REQUEST_COMMITTED;
		}
	}
	if (p_action.identified && planted_defects().actions_to_hold > 0) {
		planted_defects().actions_to_hold--;
	}
	if (late) {
		let_commit.send(Void());
		Event ended = co_await landing_late;
		TraceEvent("IslandAuthority_LateCommit", p_shell->id).detail("Gid", event.gid).detail("Outcome", ended.outcome);
		if (observations().recording) {
			if (ended.outcome == ANSWER_COMMITTED) {
				observations().late_commits_landed++;
			} else {
				observations().late_commits_refused++;
			}
		}
		if (ended.outcome == ANSWER_COMMITTED) {
			event.reload = true; // it landed after all: only where the refusal was not written
			event.repeated = true;
		}
	}
	p_shell->mailbox.send(event);
}

// A session made or resumed, in one transaction. A HELLO with no token makes a session: a token is drawn and its
// row written, with the player the HELLO wrote and this zone. A HELLO with a token finds the session's row: the
// player is the row's, and a row of another zone, or none, is refused.
Future<Event> greet_in_transaction(IslandShell* p_shell, Action p_action) {
	SessionCommand asked = p_action.session_command;
	Transaction transaction(p_shell->database);
	FencedTransaction adapter;
	adapter.transaction = &transaction;
	adapter.lease = lease_key(p_shell->zone);
	adapter.owner = p_shell->owner;
	adapter.epoch = p_action.epoch;
	Event event;
	event.kind = EventKind::greeted;
	event.session = p_action.session;
	event.session_command = asked;
	event.session_command.zone = p_shell->zone;
	event.outcome = ANSWER_UNKNOWN;
	uint64_t drawn = draw_token();
	for (;;) {
		Error failure;
		try {
			uint32_t player = asked.player;
			uint64_t token = asked.token != 0 ? asked.token : drawn;
			if (asked.token != 0) {
				Optional<Value> row = co_await transaction.get(key_of(session_key(asked.token)));
				std::string bytes = row.present() ? netphys::gate::toByteString(row.get()) : std::string();
				if (bytes.size() < 16 ||
				    netphys::keys::parseU64(std::string_view(bytes).substr(8, 8)) != p_shell->zone) {
					event.outcome = netphys::OUT_DENIED;
					break;
				}
				player = (uint32_t)netphys::keys::parseU64(std::string_view(bytes).substr(0, 8));
				event.session_command.player = player;
			}
			Optional<Value> visited = co_await transaction.get(key_of(visit_key(player)));
			Visit visit = visited.present() ? parse_visit(netphys::gate::toByteString(visited.get())) : Visit{};
			bool same = visit.count != 0 && visit.zone == p_shell->zone && visit.token == token;
			event.stood.reset();
			if (visit.count != 0 && visit.zone != p_shell->zone) {
				Optional<Value> stood = co_await transaction.get(key_of(person_key(visit.zone, player)));
				if (stood.present()) {
					event.stood = parse_person(netphys::gate::toByteString(stood.get()));
				}
			}
			event.visit = visit.count + (same ? 0 : 1);
			if (same && asked.token != 0) {
				event.outcome = ANSWER_COMMITTED;
				break;
			}
			std::string now_in = visit_value(Visit{ event.visit, p_shell->zone, token });
			transaction.set(key_of(visit_key(player)), key_of(now_in));
			if (asked.token == 0) {
				event.session_command.token = drawn;
				std::string row = netphys::keys::valueU64(player) + netphys::keys::valueU64(p_shell->zone);
				transaction.set(key_of(session_key(drawn)), key_of(row));
			}
			co_await adapter.commit();
			event.outcome = ANSWER_COMMITTED;
			break;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			if (error.code() == error_code_not_committed) {
				break;
			}
			if (error.code() == error_code_transaction_timed_out || error.code() == error_code_timed_out) {
				break;
			}
			failure = error;
		}
		co_await adapter.onError(failure.code());
	}
	event.fenced = adapter.fenced;
	co_return event;
}

Future<Void> commit_greet(IslandShell* p_shell, Action p_action) {
	Optional<Event> answered = co_await within(greet_in_transaction(p_shell, p_action), ACTION_TIMEOUT_MILLISECONDS);
	Event event;
	if (answered.present()) {
		event = answered.get();
	} else {
		event.kind = EventKind::greeted;
		event.session = p_action.session;
		event.outcome = ANSWER_UNKNOWN;
	}
	p_shell->mailbox.send(event);
}

// A session ended: its row and every row of its requests are removed in one transaction.
Future<Event> part_in_transaction(IslandShell* p_shell, Action p_action) {
	uint64_t token = p_action.session_command.token;
	Transaction transaction(p_shell->database);
	FencedTransaction adapter;
	adapter.transaction = &transaction;
	adapter.lease = lease_key(p_shell->zone);
	adapter.owner = p_shell->owner;
	adapter.epoch = p_action.epoch;
	Event event;
	event.kind = EventKind::parted;
	event.session = p_action.session;
	event.session_command = p_action.session_command;
	event.outcome = ANSWER_UNKNOWN;
	for (;;) {
		Error failure;
		try {
			std::string requests = requests_prefix(token);
			std::string requests_end = netphys::releng::strinc(requests);
			transaction.clear(key_of(session_key(token)));
			transaction.clear(KeyRangeRef(key_of(requests), key_of(requests_end)));
			co_await adapter.commit();
			event.outcome = ANSWER_COMMITTED;
			break;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			if (error.code() == error_code_not_committed || error.code() == error_code_transaction_timed_out ||
			    error.code() == error_code_timed_out) {
				break;
			}
			failure = error;
		}
		co_await adapter.onError(failure.code());
	}
	event.fenced = adapter.fenced;
	co_return event;
}

Future<Void> commit_part(IslandShell* p_shell, Action p_action) {
	Optional<Event> answered = co_await within(part_in_transaction(p_shell, p_action), ACTION_TIMEOUT_MILLISECONDS);
	Event event;
	if (answered.present()) {
		event = answered.get();
	} else {
		event.kind = EventKind::parted;
		event.session = p_action.session;
		event.outcome = ANSWER_UNKNOWN;
	}
	p_shell->mailbox.send(event);
}

// The requests' rows that are past their age are removed: a batch of the first rows, whichever session they are of.
constexpr int SWEEP_ROWS_MOST = 500;
Future<Event> sweep_in_transaction(IslandShell* p_shell, Action p_action) {
	Transaction transaction(p_shell->database);
	FencedTransaction adapter;
	adapter.transaction = &transaction;
	adapter.lease = lease_key(p_shell->zone);
	adapter.owner = p_shell->owner;
	adapter.epoch = p_action.epoch;
	Event event;
	event.kind = EventKind::swept;
	event.outcome = ANSWER_UNKNOWN;
	for (;;) {
		Error failure;
		try {
			std::string requests = all_requests_prefix();
			std::string requests_end = netphys::releng::strinc(requests);
			RangeResult rows =
			    co_await transaction.getRange(KeyRangeRef(key_of(requests), key_of(requests_end)), SWEEP_ROWS_MOST);
			int removed = 0;
			for (KeyValueRef const& row : rows) {
				if (request_state(netphys::gate::toByteString(row.value), now_milliseconds()) == 0) {
					transaction.clear(row.key);
					removed++;
				}
			}
			if (removed > 0) {
				co_await adapter.commit();
			}
			event.outcome = ANSWER_COMMITTED;
			break;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			if (error.code() == error_code_not_committed || error.code() == error_code_transaction_timed_out ||
			    error.code() == error_code_timed_out) {
				break;
			}
			failure = error;
		}
		co_await adapter.onError(failure.code());
	}
	event.fenced = adapter.fenced;
	co_return event;
}

Future<Void> commit_sweep(IslandShell* p_shell, Action p_action) {
	Optional<Event> answered = co_await within(sweep_in_transaction(p_shell, p_action), ACTION_TIMEOUT_MILLISECONDS);
	Event event;
	if (answered.present()) {
		event = answered.get();
	} else {
		event.kind = EventKind::swept;
		event.outcome = ANSWER_UNKNOWN;
	}
	p_shell->mailbox.send(event);
}

// A connection asked for a zone that this instance does not hold. It is told whose the zone is: the id in the
// zone's lease, and that instance's endpoint row. The rows are read now, and not kept.
Future<Void> redirect_session(IslandShell* p_shell, uint64_t p_session, uint32_t p_zone) {
	Redirect redirect;
	redirect.zone = p_zone;
	Transaction transaction(p_shell->database);
	netphys::gate::FlowTxnAdapter adapter{ &transaction };
	for (;;) {
		Error failure;
		try {
			Optional<Value> raw = co_await transaction.get(key_of(lease_key(p_zone)));
			std::optional<netphys::keys::LeaseRecord> record;
			if (raw.present()) {
				record = netphys::keys::parseLease(netphys::gate::toByteString(raw.get()));
			}
			redirect.owner = record.has_value() ? record->owner : 0;
			if (redirect.owner != 0) {
				std::optional<netphys::ByteString> endpoint =
				    co_await netphys::nodeEndpointRead(adapter, redirect.owner);
				if (endpoint.has_value()) {
					set_endpoint(redirect, *endpoint);
				}
			}
			break;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error;
		}
		co_await transaction.onError(failure);
	}
	p_shell->redirecting.erase(p_session);
	if (p_shell->feed == nullptr) {
		co_return;
	}
	uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
	encode_redirect(redirect, bytes);
	netphys::SpaceSession* session = p_shell->session_numbered(p_session);
	if (session != nullptr) {
		p_shell->feed->sendTo(*session, bytes, sizeof bytes, netphys_flow::nowUs());
	}
}

// A build's transaction. In it: the lease is this holder's; the place is free; the work is under no other circle;
// the rules say the player owns the circle; then the build's row, the work's row and the pose. The same build
// sent again finds its own row and is answered as committed, so an attempt that ran out of time and landed
// all the same costs nothing.
Future<Event> build_in_transaction(IslandShell* p_shell, Action p_action) {
	const PlantedDefects& defects = planted_defects();
	BuildCommand const& build = p_action.build_command;
	Transaction transaction(p_shell->database);
	FencedTransaction adapter;
	adapter.transaction = &transaction;
	adapter.lease = lease_key(p_shell->zone);
	adapter.owner = p_shell->owner;
	adapter.epoch = p_action.epoch;
	adapter.unasked_by = "circle_owner_unchecked";
	(defects.circle_owner_unchecked ? adapter.unasked : adapter.questions)
	    .push_back(RulesQuestion{ "circle_owner", std::to_string(build.player), std::to_string(build.circle) });
	std::string row = build_row(build, p_action.tick, 0);
	netphys::EntityPacket pose;
	pose.gid = build.gid;
	for (int axis = 0; axis < 3; axis++) {
		pose.posUm[axis] = build.position[axis];
	}
	Event event;
	event.kind = EventKind::built;
	event.session = p_action.session;
	event.build_command = build;
	event.outcome = ANSWER_UNKNOWN;
	for (;;) {
		Error failure;
		try {
			Optional<Value> placed = co_await transaction.get(key_of(build_key(p_shell->zone, build.gid)));
			if (placed.present()) {
				bool same = placed.get().size() >= (int)BUILD_RUN_BYTES &&
				            std::memcmp(placed.get().begin(), row.data(), BUILD_RUN_BYTES) == 0;
				event.outcome = same ? ANSWER_COMMITTED : (int)netphys::OUT_DENIED;
				break;
			}
			// A build belongs to the overlay its maker is on when it is committed.
			Optional<Value> on = co_await transaction.get(key_of(membership_key(build.player)));
			uint32_t overlay = on.present() ? (uint32_t)netphys::keys::parseU64(netphys::gate::toByteString(on.get()))
			                                : DEFAULT_OVERLAY;
			row = build_row(build, p_action.tick, overlay);
			Optional<Value> held = co_await transaction.get(key_of(controller_key(p_shell->zone, build.gid)));
			Optional<Value> work = co_await transaction.get(key_of(work_key(build.content)));
			bool other_circle = work.present() && (uint32_t)netphys::keys::parseU64(
			                                          netphys::gate::toByteString(work.get())) != build.circle;
			if (held.present() || (other_circle && !defects.work_circle_unchecked)) {
				event.outcome = netphys::OUT_DENIED;
				break;
			}
			if (other_circle) {
				defects.took_effect("work_circle_unchecked");
			}
			transaction.set(key_of(build_key(p_shell->zone, build.gid)), key_of(row));
			if (!work.present()) {
				std::string circle = netphys::keys::valueU32(build.circle);
				transaction.set(key_of(work_key(build.content)), key_of(circle));
			}
			std::string placed_at = pose_value(pose);
			transaction.set(key_of(pose_key(p_shell->zone, build.gid)), key_of(placed_at));
			co_await adapter.commit();
			event.outcome = ANSWER_COMMITTED;
			break;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			if (error.code() == error_code_not_committed) {
				event.outcome = adapter.ungranted ? (int)netphys::OUT_DENIED : ANSWER_CONFLICT;
				break;
			}
			if (error.code() == error_code_transaction_timed_out || error.code() == error_code_timed_out) {
				break; // it may still land: nothing is known
			}
			failure = error;
		}
		co_await adapter.onError(failure.code());
	}
	event.fenced = adapter.fenced;
	TraceEvent("IslandAuthority_Build", p_shell->id)
	    .detail("Gid", build.gid)
	    .detail("Player", build.player)
	    .detail("Circle", build.circle)
	    .detail("Outcome", event.outcome)
	    .detail("Refused", adapter.ungranted);
	co_return event;
}

// A Like's transaction: the build is in the rows, the giver has not given it one, and then the Like's row and the
// build's count are written together. A giver's second Like finds its row and is answered as given, and nothing
// is written. Nothing here takes a Like back.
Future<Event> like_in_transaction(IslandShell* p_shell, Action p_action) {
	const PlantedDefects& defects = planted_defects();
	LikeCommand const& like = p_action.like_command;
	Transaction transaction(p_shell->database);
	FencedTransaction adapter;
	adapter.transaction = &transaction;
	adapter.lease = lease_key(p_shell->zone);
	adapter.owner = p_shell->owner;
	adapter.epoch = p_action.epoch;
	Event event;
	event.kind = EventKind::liked;
	event.session = p_action.session;
	event.like_command = like;
	event.outcome = ANSWER_UNKNOWN;
	if (defects.like_acknowledged_before_commit) {
		co_await delay(1.0); // planted, with the answer that went early: the commit comes well after it
	}
	for (;;) {
		Error failure;
		try {
			Optional<Value> built = co_await transaction.get(key_of(build_key(p_shell->zone, like.gid)));
			std::optional<BuildRow> build;
			if (built.present()) {
				build = parse_build_row(built.get().toString());
			}
			if (!build.has_value() || (like.commit_counter != 0 && like.commit_counter != build->tick)) {
				event.outcome = netphys::OUT_DENIED;
				break;
			}
			Optional<Value> given = co_await transaction.get(key_of(like_key(p_shell->zone, like.gid, like.giver)));
			if (given.present() && !defects.like_duplicates_counted) {
				event.outcome = ANSWER_COMMITTED;
				break;
			}
			if (given.present()) {
				defects.took_effect("like_duplicates_counted");
			}
			Optional<Value> counted = co_await transaction.get(key_of(like_count_key(p_shell->zone, like.gid)));
			uint64_t count =
			    counted.present() ? netphys::keys::parseU64(netphys::gate::toByteString(counted.get())) : 0;
			std::string period = netphys::keys::valueU64(p_action.party_period);
			std::string more = netphys::keys::valueU64(count + 1);
			transaction.set(key_of(like_key(p_shell->zone, like.gid, like.giver)), key_of(period));
			transaction.set(key_of(like_count_key(p_shell->zone, like.gid)), key_of(more));
			co_await adapter.commit();
			event.outcome = ANSWER_COMMITTED;
			break;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			if (error.code() == error_code_not_committed) {
				event.outcome = ANSWER_CONFLICT;
				break;
			}
			if (error.code() == error_code_transaction_timed_out || error.code() == error_code_timed_out) {
				break; // it may still land: nothing is known
			}
			failure = error;
		}
		co_await adapter.onError(failure.code());
	}
	event.fenced = adapter.fenced;
	TraceEvent("IslandAuthority_Like", p_shell->id)
	    .detail("Gid", like.gid)
	    .detail("Giver", like.giver)
	    .detail("Outcome", event.outcome);
	co_return event;
}

Future<Void> commit_like(IslandShell* p_shell, Action p_action) {
	double started = now();
	Optional<Event> answered = co_await within(like_in_transaction(p_shell, p_action), ACTION_TIMEOUT_MILLISECONDS);
	if (observations().recording) {
		observations().measured[p_shell->zone].action_seconds += now() - started;
	}
	Event event;
	if (answered.present()) {
		event = answered.get();
	} else {
		event.kind = EventKind::liked;
		event.session = p_action.session;
		event.like_command = p_action.like_command;
		event.outcome = ANSWER_UNKNOWN;
	}
	p_shell->mailbox.send(event);
}

// Entering an overlay, in one transaction. The participant's row says which overlay it is on; entering that one
// does nothing and is answered as done. Otherwise the rules are asked two things, in this transaction: that the
// participant holds the overlay, and that the overlay is exposed in the island the participant is on. The default
// overlay is everywhere and everyone holds it, so nothing is asked for it. Then the row is written.
Future<Event> enter_in_transaction(IslandShell* p_shell, Action p_action) {
	EnterCommand const& enter = p_action.enter_command;
	Transaction transaction(p_shell->database);
	FencedTransaction adapter;
	adapter.transaction = &transaction;
	adapter.lease = lease_key(p_shell->zone);
	adapter.owner = p_shell->owner;
	adapter.epoch = p_action.epoch;
	if (enter.overlay != DEFAULT_OVERLAY) {
		std::string overlay = std::to_string(enter.overlay);
		adapter.unasked_by = "overlay_grant_unchecked";
		(planted_defects().overlay_grant_unchecked ? adapter.unasked : adapter.questions)
		    .push_back(RulesQuestion{ "holds", std::to_string(enter.player), overlay });
		adapter.questions.push_back(RulesQuestion{ "exposed", overlay, std::to_string(p_shell->zone) });
	}
	Event event;
	event.kind = EventKind::entered;
	event.session = p_action.session;
	event.enter_command = enter;
	event.outcome = ANSWER_UNKNOWN;
	for (;;) {
		Error failure;
		try {
			Optional<Value> row = co_await transaction.get(key_of(membership_key(enter.player)));
			uint64_t on =
			    row.present() ? netphys::keys::parseU64(netphys::gate::toByteString(row.get())) : DEFAULT_OVERLAY;
			if (on == enter.overlay) {
				event.outcome = ANSWER_COMMITTED;
				break;
			}
			std::string membership = netphys::keys::valueU64(enter.overlay) + netphys::keys::valueU64(p_action.tick);
			transaction.set(key_of(membership_key(enter.player)), key_of(membership));
			co_await adapter.commit();
			event.outcome = ANSWER_COMMITTED;
			break;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			if (error.code() == error_code_not_committed) {
				event.outcome = adapter.ungranted ? (int)netphys::OUT_DENIED : ANSWER_CONFLICT;
				break;
			}
			if (error.code() == error_code_transaction_timed_out || error.code() == error_code_timed_out) {
				break; // it may still land: nothing is known
			}
			failure = error;
		}
		co_await adapter.onError(failure.code());
	}
	event.fenced = adapter.fenced;
	TraceEvent("IslandAuthority_Enter", p_shell->id)
	    .detail("Player", enter.player)
	    .detail("Overlay", enter.overlay)
	    .detail("Outcome", event.outcome)
	    .detail("Refused", adapter.ungranted);
	co_return event;
}

Future<Void> commit_enter(IslandShell* p_shell, Action p_action) {
	double started = now();
	Optional<Event> answered = co_await within(enter_in_transaction(p_shell, p_action), ACTION_TIMEOUT_MILLISECONDS);
	if (observations().recording) {
		observations().measured[p_shell->zone].action_seconds += now() - started;
	}
	Event event;
	if (answered.present()) {
		event = answered.get();
	} else {
		event.kind = EventKind::entered;
		event.session = p_action.session;
		event.enter_command = p_action.enter_command;
		event.outcome = ANSWER_UNKNOWN;
	}
	p_shell->mailbox.send(event);
}

Future<Void> commit_build(IslandShell* p_shell, Action p_action) {
	double started = now();
	Optional<Event> answered = co_await within(build_in_transaction(p_shell, p_action), ACTION_TIMEOUT_MILLISECONDS);
	if (observations().recording) {
		observations().measured[p_shell->zone].action_seconds += now() - started;
	}
	Event event;
	if (answered.present()) {
		event = answered.get();
	} else {
		event.kind = EventKind::built;
		event.session = p_action.session;
		event.build_command = p_action.build_command;
		event.outcome = ANSWER_UNKNOWN;
	}
	if (event.outcome == ANSWER_COMMITTED && observations().recording) {
		observations().builds.push_back(BuildCommitted{ p_shell->zone, p_action.build_command.gid, now() });
	}
	p_shell->mailbox.send(event);
}

Future<Event> read_cube(IslandShell* p_shell, uint32_t p_gid) {
	Transaction transaction(p_shell->database);
	Event event;
	event.kind = EventKind::loaded;
	event.gid = p_gid;
	for (;;) {
		Error failure;
		try {
			Optional<Value> raw = co_await transaction.get(key_of(controller_key(p_shell->zone, p_gid)));
			event.controller =
			    raw.present() ? (uint32_t)netphys::keys::parseU64(netphys::gate::toByteString(raw.get())) : 0;
			break;
		} catch (Error& error) {
			failure = error;
		}
		if (failure.code() == error_code_transaction_timed_out) {
			transaction.reset();
		} else {
			co_await transaction.onError(failure);
		}
	}
	co_return event;
}

Future<Void> load_cube(IslandShell* p_shell, uint32_t p_gid) {
	double started = now();
	for (;;) {
		Optional<Event> read = co_await within(read_cube(p_shell, p_gid), RESTORE_TIMEOUT_MILLISECONDS);
		if (observations().recording) {
			observations().measured[p_shell->zone].read_seconds += now() - started;
			observations().measured[p_shell->zone].cubes_read++;
			started = now();
		}
		if (read.present()) {
			p_shell->mailbox.send(read.get());
			co_return;
		}
	}
}

// The write-behind commit. In one transaction: the lease is still this holder's at this epoch, or nothing is
// written; the committed sequence is the one this attempt advances from, or, when these rows were sent before,
// one past it, which means they landed; then the rows, the span, the sequence and the renewed lease.
//
// LEASE_CONFLICT means "not known to have landed": a conflict, or out of time. The caller sends the same rows
// again, and the sequence read tells a late landing from none.
Future<int> commit_span(IslandShell* p_shell, Action p_action) {
	const PlantedDefects& defects = planted_defects();
	if (defects.commit_delay_seconds > 0 && defects.commit_delay_within_timeout) {
		co_await delay(defects.commit_delay_seconds);
	}
	Transaction transaction(p_shell->database);
	bool unknown_result = false;
	bool blind = false; // planted: write whatever the sequence is
	for (;;) {
		Error failure;
		try {
			if (observations().recording) {
				observations().measured[p_shell->zone].commits_sent++;
			}
			bool unread_loss = false; // planted: the lease is another's, and no conflict is asked for on it
			if (defects.lease_read_removed) {
				Optional<Value> raw = co_await transaction.get(key_of(lease_key(p_shell->zone)), Snapshot::True);
				std::optional<netphys::keys::LeaseRecord> record;
				if (raw.present()) {
					record = netphys::keys::parseLease(netphys::gate::toByteString(raw.get()));
				}
				unread_loss = !record.has_value() || record->owner != p_shell->owner || record->epoch != p_action.epoch;
			} else {
				Optional<Value> raw = co_await transaction.get(key_of(lease_key(p_shell->zone)));
				std::optional<netphys::keys::LeaseRecord> record;
				if (raw.present()) {
					record = netphys::keys::parseLease(netphys::gate::toByteString(raw.get()));
				}
				if (!record.has_value() || record->owner != p_shell->owner || record->epoch != p_action.epoch) {
					co_return netphys::LEASE_FENCED;
				}
			}
			Optional<Value> raw_sequence = co_await transaction.get(key_of(sequence_key(p_shell->zone)));
			uint64_t durable =
			    raw_sequence.present() ? netphys::keys::parseU64(netphys::gate::toByteString(raw_sequence.get())) : 0;
			if (durable != p_action.sequence && !defects.sequence_check_removed && !blind) {
				if (durable == p_action.sequence + 1 && (p_action.resend || unknown_result)) {
					co_return netphys::LEASE_COMMITTED;
				}
				co_return netphys::LEASE_FENCED;
			}
			for (netphys::EntityPacket const& pose : p_action.poses) {
				std::string value = pose_value(pose);
				transaction.set(key_of(pose_key(p_shell->zone, pose.gid)), key_of(value));
			}
			for (IslandMachine::ShownChange const& change : p_action.shown_changes) {
				Key row = key_of(shown_key(p_shell->zone, change.gid));
				if (change.shown) {
					std::string value = shown_value(change.cube);
					transaction.set(row, key_of(value));
				} else {
					transaction.clear(row);
				}
			}
			for (std::pair<uint32_t, netphys::player::Place> const& root : p_action.roots) {
				std::string place = person_value(root.second);
				transaction.set(key_of(person_key(p_shell->zone, root.first)), key_of(place));
			}
			std::string span = span_value(p_action.span);
			transaction.set(key_of(span_key(p_shell->zone)), key_of(span));
			std::string advanced = netphys::keys::valueU64(durable + 1);
			if (p_action.party_moved) {
				std::string party = party_value(
				    p_action.party_period, p_action.party_point.x, p_action.party_point.z, p_shell->party_seed);
				transaction.set(key_of(party_key(p_shell->zone)), key_of(party));
			}
			transaction.set(key_of(sequence_key(p_shell->zone)), key_of(advanced));
			if (!defects.lease_read_removed) {
				std::string renewed = netphys::keys::leaseValue(
				    p_shell->owner, p_action.epoch, now_milliseconds() + LEASE_TERM_MILLISECONDS);
				transaction.set(key_of(lease_key(p_shell->zone)), key_of(renewed));
			}
			co_await transaction.commit();
			if (unread_loss) {
				defects.took_effect("lease_read_removed");
			}
			if (durable != p_action.sequence) {
				defects.took_effect(blind ? "timeout_is_failure" : "sequence_check_removed");
			}
			if (planted_defects().unknown_results_to_inject > 0) {
				planted_defects().unknown_results_to_inject--;
				throw commit_unknown_result();
			}
			if (planted_defects().timeouts_to_inject > 0) {
				planted_defects().timeouts_to_inject--;
				throw transaction_timed_out();
			}
			co_return netphys::LEASE_COMMITTED;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			if (observations().recording &&
			    (error.code() == error_code_transaction_timed_out || error.code() == error_code_timed_out)) {
				observations().measured[p_shell->zone].commits_timed_out++;
			}
			if (error.code() == error_code_transaction_timed_out && defects.timeout_is_failure) {
				blind = true;
			} else if (error.code() == error_code_not_committed || error.code() == error_code_timed_out ||
			           error.code() == error_code_transaction_timed_out) {
				co_return netphys::LEASE_CONFLICT;
			}
			if (error.code() == error_code_commit_unknown_result) {
				unknown_result = true;
			}
			failure = error;
		}
		if (blind) {
			transaction.reset();
		} else {
			co_await transaction.onError(failure);
		}
	}
}

Future<Void> commit_behind(IslandShell* p_shell, Action p_action) {
	if (!p_action.resend) {
		p_shell->span_first_sent = now();
	}
	if (planted_defects().commits_to_fail > 0) {
		planted_defects().commits_to_fail--;
		if (planted_defects().failures_unheard) {
			planted_defects().took_effect("failures_unheard");
		}
		throw operation_failed();
	}
	if (planted_defects().commit_delay_seconds > 0 && !planted_defects().commit_delay_within_timeout) {
		co_await delay(planted_defects().commit_delay_seconds);
	}
	bool held = false;
	while (planted_defects().commits_stalled &&
	       (planted_defects().stalled_owner == 0 || planted_defects().stalled_owner == p_shell->owner)) {
		if (!held && observations().recording) {
			observations().commits_held++;
		}
		held = true;
		co_await delay(0.05);
	}
	int64_t milliseconds = planted_defects().span_commit_timeout_milliseconds != 0
	                           ? planted_defects().span_commit_timeout_milliseconds
	                           : SPAN_COMMIT_TIMEOUT_MILLISECONDS;
	double started = now();
	Optional<int> landed = co_await within(commit_span(p_shell, p_action), milliseconds);
	if (observations().recording) {
		Observations::Measured& measured = observations().measured[p_shell->zone];
		double took = now() - started;
		measured.commit_attempts++;
		measured.commit_seconds += took;
		const double longer_than[4] = { 0.1, 0.25, 0.5, 1.0 };
		for (int index = 0; index < 4; index++) {
			measured.commits_longer_than[index] += took > longer_than[index] ? 1 : 0;
		}
	}
	// Out of time: the commit may still land, so the span is kept as it is and sent again.
	int outcome = landed.present() ? landed.get() : (int)netphys::LEASE_CONFLICT;
	if (outcome == netphys::LEASE_COMMITTED && observations().recording) {
		observations().renewals.push_back(
		    Observations::Renewal{ p_shell->zone, p_shell->owner, p_action.epoch, p_shell->span_first_sent, now() });
	}
	if (!landed.present() && observations().recording) {
		observations().measured[p_shell->zone].commits_timed_out++;
	}
	if (outcome == netphys::LEASE_FENCED) {
		p_shell->lease_held->held = false;
		TraceEvent("IslandAuthority_Fenced", p_shell->id)
		    .detail("Zone", p_shell->zone)
		    .detail("Epoch", p_action.epoch)
		    .detail("Sequence", p_action.sequence);
	}
	Event event;
	event.kind = EventKind::committed;
	event.outcome = outcome;
	p_shell->mailbox.send(event);
}

CubeSeen seen_of(IslandMachine::CubeState const& p_cube) {
	CubeSeen seen;
	seen.gid = p_cube.pose.gid;
	seen.controller = p_cube.controller;
	seen.built = p_cube.built;
	for (int axis = 0; axis < 3; axis++) {
		seen.position[axis] = p_cube.pose.posUm[axis];
	}
	return seen;
}

CubeSaid said_of(IslandMachine::CubeState const& p_cube) {
	CubeSaid said;
	said.controller = p_cube.controller;
	for (size_t axis = 0; axis < 3; axis++) {
		said.position[axis] = p_cube.pose.posUm[axis];
		said.velocity[axis] = p_cube.pose.vel[axis];
		said.rotation[axis] = p_cube.pose.rot[axis];
	}
	return said;
}

// A cube's packet for one viewer, stamped with a tick of the island it is of.
void put_cube(netphys::SpaceSession& r_session, netphys::EntityPacket p_packet, uint64_t p_tick) {
	p_packet.hlc = stamp_of(p_tick, 0);
	put_u64(p_packet.payload.data() + PROP_TICK_IN_PAYLOAD, p_tick);
	uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
	netphys::encodeEntityPacket(p_packet, bytes);
	r_session.outbox.putState(
	    netphys::SessionOutbox::Entity{ p_packet.classOwner >> 24, p_packet.subIndex, p_packet.gid },
	    bytes,
	    sizeof bytes);
}

// Hands one viewer the cubes of a tick that it is to see, stamped with the tick.
void deliver_to(IslandShell* p_shell,
                netphys::SpaceSession& r_session,
                Action const& p_tick,
                uint64_t p_stamp_tick,
                std::vector<CubeSeen> const& p_handed,
                std::vector<CubeAcross> const& p_across) {
	TickDelivery delivery;
	delivery.zone = p_shell->zone;
	delivery.owner = p_shell->owner;
	delivery.epoch = p_tick.epoch;
	delivery.tick = p_stamp_tick;
	delivery.viewer = p_shell->edge->peer_names.address(r_session.ip, r_session.port).toString();
	for (CubeSeen const& handed : p_handed) {
		for (IslandMachine::CubeState const& cube : p_tick.cubes) {
			if (cube.pose.gid != handed.gid) {
				continue;
			}
			put_cube(r_session, cube.pose, p_stamp_tick);
		}
		delivery.cubes.push_back(handed);
	}
	// A neighbour's cube says its own island, and that island's tick.
	for (CubeAcross const& across : p_across) {
		for (IslandMachine::NeighbourLive const& neighbour : p_tick.live) {
			if (neighbour.zone != across.zone) {
				continue;
			}
			for (IslandMachine::CubeState const& cube : neighbour.cubes) {
				if (cube.pose.gid != across.cube.gid) {
					continue;
				}
				netphys::EntityPacket packet = cube.pose;
				for (int axis = 0; axis < 3; axis++) {
					packet.posUm[axis] = across.cube.position[axis];
				}
				put_cube(r_session, packet, across.tick);
			}
		}
	}
	delivery.across = p_across;
	if (!delivery.cubes.empty() || !delivery.across.empty()) {
		fz_quic_datagram_ready(r_session.quic);
	}
	if (observations().recording) {
		observations().deliveries.push_back(std::move(delivery));
	}
}

// What a viewer is handed of the neighbouring islands in a tick. `r_seen` is what it was handed of them the tick
// before, and becomes what it is handed now.
std::vector<CubeAcross> across_for(IslandShell* p_shell,
                                   Action const& p_tick,
                                   std::optional<netphys::vischeck::Point> const& p_viewer,
                                   SeenAcross& r_seen) {
	const PlantedDefects& defects = planted_defects();
	std::vector<CubeAcross> across;
	SeenAcross now_seen;
	for (IslandMachine::NeighbourLive const& neighbour : p_tick.live) {
		std::vector<CubeSeen> cubes;
		for (IslandMachine::CubeState const& cube : neighbour.cubes) {
			cubes.push_back(seen_of(cube));
		}
		SeenAcross before = defects.miss_across_band_dropped ? SeenAcross{} : r_seen;
		SeenAcross not_kept;
		if (defects.miss_across_band_dropped &&
		    neighbour_sees(p_viewer, neighbour.zone, cubes, r_seen, not_kept).size() !=
		        neighbour_sees(p_viewer, neighbour.zone, cubes, before, not_kept).size()) {
			defects.took_effect("miss_across_band_dropped");
		}
		std::vector<CubeSeen> handed = neighbour_sees(p_viewer, neighbour.zone, cubes, before, now_seen);
		if (defects.miss_across_beyond_kept) {
			if (handed != cubes) {
				defects.took_effect("miss_across_beyond_kept");
			}
			handed = cubes; // planted: distance is not asked
		}
		if (defects.miss_nowhere_sees && !p_viewer.has_value()) {
			if (!cubes.empty()) {
				defects.took_effect("miss_nowhere_sees");
			}
			handed = cubes;
		}
		if (defects.miss_across_left_out) {
			if (!handed.empty()) {
				defects.took_effect("miss_across_left_out");
			}
			continue;
		}
		for (CubeSeen& cube : handed) {
			if (defects.miss_across_two_ticks_late && p_shell->live_before.size() == 3) {
				for (IslandMachine::NeighbourLive const& older : p_shell->live_before.front()) {
					for (IslandMachine::CubeState const& was : older.cubes) {
						if (older.zone == neighbour.zone && was.pose.gid == cube.gid) {
							if (cube != seen_of(was)) {
								defects.took_effect("miss_across_two_ticks_late");
							}
							cube = seen_of(was); // planted: as it was two ticks before
						}
					}
				}
			}
			across.push_back(
			    CubeAcross{ neighbour.zone, defects.miss_across_own_tick ? p_tick.tick : neighbour.tick, cube });
			if (defects.miss_across_own_tick && p_tick.tick != neighbour.tick) {
				defects.took_effect("miss_across_own_tick");
			}
			if (defects.miss_across_twice) {
				defects.took_effect("miss_across_twice");
				across.push_back(across.back());
			}
		}
	}
	r_seen = now_seen;
	return across;
}

// The square of how far somebody is from the nearest of these places, when they may be in halo 0 of it.
std::optional<int64_t> squared_near(std::vector<netphys::vischeck::Point> const& p_places,
                                    netphys::player::Place const& p_root) {
	std::optional<int64_t> least;
	netphys::vischeck::Point point = netphys::people::point_of_root(p_root);
	for (netphys::vischeck::Point const& place : p_places) {
		if (netphys::vischeck::withinUm(place, point, netphys::sight::RING_KEEP_UM[0])) {
			int64_t x = place.x - point.x;
			int64_t y = place.y - point.y;
			int64_t z = place.z - point.z;
			int64_t squared = x * x + y * y + z * z;
			least = least.has_value() ? std::min(*least, squared) : squared;
		}
	}
	return least;
}

// Everything else there is, however far, each at the rate of its ring (netphys/sight_rings.h): what is past halo 0 in
// this island, and in the others the people, near and far, and the cubes that were not handed as near. What was handed
// already is only noted. A viewer that stands nowhere is sent nothing.
void hand_the_rest(IslandShell* p_shell,
                   netphys::SpaceSession& r_session,
                   Action const& p_tick,
                   uint32_t p_player,
                   std::vector<netphys::vischeck::Point> const& p_places,
                   std::vector<CubeSeen> const& p_handed,
                   std::vector<CubeAcross> const& p_across,
                   SightOfTick& r_told) {
	using netphys::sight::Kind;
	using netphys::sight::Thing;
	const PlantedDefects& defects = planted_defects();
	IslandShell::Viewer& viewer = p_shell->viewers[p_shell->number_of(r_session)];
	std::set<std::pair<uint32_t, uint32_t>> handed; // by zone and gid
	for (CubeSeen const& cube : p_handed) {
		handed.insert({ p_shell->zone, cube.gid });
	}
	for (CubeAcross const& cube : p_across) {
		handed.insert({ cube.zone, cube.cube.gid });
	}
	std::set<Thing> there_is;
	bool sent = false;
	std::function<bool(uint32_t, uint32_t, uint32_t)> planted_away =
	    [&defects](uint32_t p_ring, uint32_t p_number, uint32_t p_highest) {
		    const char* defect = nullptr;
		    if (defects.far_unseen && p_ring > 0) {
			    defect = "far_unseen";
		    } else if (defects.middle_ring_unseen && p_ring == 1) {
			    defect = "middle_ring_unseen";
		    } else if (defects.last_numbers_starved && p_ring > 0 && p_number == p_highest) {
			    defect = "last_numbers_starved";
		    }
		    if (defect != nullptr) {
			    defects.took_effect(defect);
		    }
		    return defect != nullptr;
	    };
	uint32_t highest_player = 0;
	for (PersonSeen const& person : p_tick.people) {
		highest_player = std::max(highest_player, person.avatar.player);
	}
	for (std::pair<const uint32_t, IslandMachine::IslandAbroad> const& island : p_tick.abroad) {
		if (!island.second.people.empty()) {
			highest_player = std::max(highest_player, island.second.people.rbegin()->first);
		}
	}
	uint64_t now_microseconds = netphys_flow::nowUs();
	std::function<void(netphys::player::Avatar const&, uint32_t, bool)> put_avatar =
	    [&](netphys::player::Avatar const& p_avatar, uint32_t p_ring, bool p_left) {
		    uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
		    netphys::player::encode_avatar(p_avatar, bytes);
		    r_session.outbox.putState(
		        netphys::SessionOutbox::Entity{ netphys::player::CLASS_AVATAR, p_avatar.zone, p_avatar.player },
		        bytes,
		        sizeof bytes,
		        p_ring == 0   ? netphys::SendRank::person_near
		        : p_ring == 1 ? netphys::SendRank::person
		                      : netphys::SendRank::person_far,
		        now_microseconds);
		    sent = true;
		    size_t parts = p_left ? 0 : std::popcount(p_avatar.parts);
		    r_told.told.push_back(ToldOf{
		        true, p_avatar.zone, p_avatar.tick, p_avatar.player, p_avatar.root, p_avatar.velocity, parts, p_left });
	    };
	std::vector<int64_t> near;
	std::function<void(PersonSeen const&)> look_how_near = [&](PersonSeen const& p_person) {
		std::optional<int64_t> squared = squared_near(p_places, p_person.avatar.root);
		if (p_person.avatar.player != p_player && squared.has_value()) {
			near.push_back(*squared);
		}
	};
	for (PersonSeen const& person : p_tick.people) {
		look_how_near(person);
	}
	for (std::pair<const uint32_t, IslandMachine::IslandAbroad> const& island : p_tick.abroad) {
		for (std::pair<const uint32_t, IslandMachine::PersonThere> const& person : island.second.people) {
			look_how_near(person.second.person);
		}
	}
	std::sort(near.begin(), near.end());
	constexpr int64_t ANYBODY = std::numeric_limits<int64_t>::max();
	int64_t gets_parts = near.size() > PARTS_FOR_NEAREST ? near[PARTS_FOR_NEAREST - 1] : ANYBODY;
	int64_t keeps_parts = near.size() > PARTS_KEPT_FOR_NEAREST ? near[PARTS_KEPT_FOR_NEAREST - 1] : ANYBODY;
	std::set<uint32_t> people_there;
	std::function<void(PersonSeen const&, uint64_t)> look_at_person = [&](PersonSeen const& p_person,
	                                                                      uint64_t p_epoch) {
		if (p_places.empty()) {
			return;
		}
		netphys::player::Avatar avatar = p_person.avatar;
		people_there.insert(avatar.player);
		viewer.left_at.erase(avatar.player);
		if (avatar.player == p_player) {
			put_avatar(avatar, 0, false); // always: a client counts the ticks by it, and judges its own steps
			return;
		}
		netphys::intents::Told& told = viewer.people[avatar.player];
		uint32_t ring = netphys::sight::ring_seen(p_places,
		                                          netphys::people::point_of_root(avatar.root),
		                                          told.known() ? std::optional<uint32_t>(told.ring) : std::nullopt);
		std::optional<int64_t> squared = squared_near(p_places, avatar.root);
		bool had_parts = viewer.with_parts.contains(avatar.player);
		bool parts = ring == 0 && squared.has_value() && *squared <= (had_parts ? keeps_parts : gets_parts);
		if (!parts) {
			avatar.parts = 0; // a client keeps the last pose of a part that an avatar names, and none come
		}
		bool goes = told.look(ring, netphys::intents::State{ avatar, p_epoch }, p_shell->steps) &&
		            !planted_away(ring, avatar.player, highest_player);
		if (goes) {
			put_avatar(avatar, ring, false);
		}
		if (!parts) {
			viewer.with_parts.erase(avatar.player);
			return;
		}
		viewer.with_parts.insert(avatar.player);
		for (netphys::player::TrackedPart const& part : p_person.parts) {
			if (had_parts && !goes && !p_shell->parts_due.contains({ part.player, part.part })) {
				continue;
			}
			uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
			netphys::player::encode_tracked_part(part, bytes);
			if (defects.part_without_sub_index) {
				defects.took_effect("part_without_sub_index");
			}
			r_session.outbox.putState(netphys::SessionOutbox::Entity{ netphys::player::CLASS_TRACKED_PART,
			                                                          part.zone,
			                                                          part.player,
			                                                          defects.part_without_sub_index ? 0 : part.part },
			                          bytes,
			                          sizeof bytes,
			                          netphys::SendRank::parts,
			                          now_microseconds);
			sent = true;
		}
	};
	// Whoever is in no island now has left. A holder that is gone, or silent, says nothing of the kind: its people are
	// kept in `abroad`.
	std::function<void()> say_who_left = [&]() {
		std::erase_if(viewer.people, [&](std::pair<const uint32_t, netphys::intents::Told>& p_known) {
			if (people_there.contains(p_known.first)) {
				return false;
			}
			viewer.with_parts.erase(p_known.first);
			uint64_t left_at = viewer.left_at.emplace(p_known.first, p_shell->steps).first->second;
			if (p_shell->steps > left_at + netphys::intents::LEFT_TOLD_STEPS) {
				viewer.left_at.erase(p_known.first);
				return true;
			}
			netphys::intents::State state = p_known.second.last();
			uint64_t tick = p_tick.tick;
			if (state.avatar.zone != p_shell->zone) {
				std::map<uint32_t, IslandMachine::IslandAbroad>::const_iterator island =
				    p_tick.abroad.find(state.avatar.zone);
				tick = island == p_tick.abroad.end() ? state.avatar.tick : island->second.newest.second;
			}
			state.avatar = netphys::intents::believed(state, std::max(tick, state.avatar.tick));
			state.avatar.hlc = stamp_of(state.avatar.tick, 0);
			state.avatar.velocity = {};
			state.avatar.parts = netphys::player::PARTS_LEFT;
			if (p_known.second.look(p_known.second.ring, state, p_shell->steps)) {
				if (defects.leaving_unsaid) {
					defects.took_effect("leaving_unsaid");
				} else {
					put_avatar(state.avatar, p_known.second.ring, true);
				}
			}
			return false;
		});
	};
	std::function<void(IslandMachine::CubeState const&, uint32_t, uint64_t, uint32_t)> look_at_cube =
	    [&](IslandMachine::CubeState const& p_cube, uint32_t p_zone, uint64_t p_tick_there, uint32_t p_highest) {
		    Thing thing{ Kind::cube, p_zone, p_cube.pose.gid };
		    there_is.insert(thing);
		    std::optional<uint32_t> ring = viewer.sight.look(
		        p_places,
		        thing,
		        netphys::vischeck::Point{ p_cube.pose.posUm[0], p_cube.pose.posUm[1], p_cube.pose.posUm[2] },
		        said_of(p_cube),
		        p_shell->steps);
		    bool near = handed.contains({ p_zone, p_cube.pose.gid });
		    if (!near && (!ring.has_value() || planted_away(*ring, p_cube.pose.gid, p_highest))) {
			    return;
		    }
		    if (!near) {
			    put_cube(r_session, p_cube.pose, p_tick_there);
			    sent = true;
		    }
		    r_told.told.push_back(ToldOf{ false,
		                                  p_zone,
		                                  p_tick_there,
		                                  p_cube.pose.gid,
		                                  { p_cube.pose.posUm[0], p_cube.pose.posUm[1], p_cube.pose.posUm[2] },
		                                  {},
		                                  0,
		                                  false });
	    };
	for (PersonSeen const& person : p_tick.people) {
		look_at_person(person, p_tick.epoch);
	}
	uint32_t highest_cube = p_tick.cubes.empty() ? 0 : p_tick.cubes.back().pose.gid;
	for (IslandMachine::CubeState const& cube : p_tick.cubes) {
		look_at_cube(cube, p_shell->zone, p_tick.tick, highest_cube);
	}
	for (std::pair<const uint32_t, IslandMachine::IslandAbroad> const& island : p_tick.abroad) {
		for (std::pair<const uint32_t, IslandMachine::PersonThere> const& person : island.second.people) {
			look_at_person(person.second.person, person.second.epoch);
		}
		uint32_t highest = island.second.cubes.empty() ? 0 : island.second.cubes.rbegin()->first;
		for (std::pair<const uint32_t, IslandMachine::CubeThere> const& cube : island.second.cubes) {
			look_at_cube(cube.second.cube, island.first, cube.second.tick, highest);
		}
	}
	if (p_places.empty()) {
		viewer.people.clear();
		viewer.left_at.clear();
		viewer.with_parts.clear();
	}
	say_who_left();
	viewer.sight.forget_if([&there_is](Thing const& p_thing) { return !there_is.contains(p_thing); });
	if (sent) {
		fz_quic_datagram_ready(r_session.quic);
	}
}

void deliver_tick(IslandShell* p_shell, Action const& p_delivered) {
	const PlantedDefects& defects = planted_defects();
	Action p_tick = p_delivered;
	if (defects.miss_across_from_rows) {
		p_tick.live.clear(); // planted: what the rows have, in place of what its holder sent
		for (IslandMachine::NeighbourReading const& reading : p_tick.neighbours) {
			IslandMachine::NeighbourLive state;
			state.zone = reading.zone;
			state.owner = reading.lease_owner;
			state.epoch = reading.epoch;
			state.tick = reading.tick;
			state.committed_tick = reading.tick;
			state.cubes = reading.cubes;
			if (!state.cubes.empty()) {
				p_tick.live.push_back(state);
			}
		}
		bool alike = p_tick.live.size() == p_delivered.live.size();
		for (size_t index = 0; alike && index < p_tick.live.size(); index++) {
			alike = p_tick.live[index].epoch == p_delivered.live[index].epoch &&
			        p_tick.live[index].tick == p_delivered.live[index].tick;
		}
		if (!alike) {
			defects.took_effect("miss_across_from_rows");
		}
	}
	for (IslandMachine::NeighbourLive const& state : p_tick.live) {
		if (state.kept_by != nullptr) {
			defects.took_effect(state.kept_by);
		}
	}
	p_shell->live_before.push_back(p_tick.live);
	if (p_shell->live_before.size() > 3) {
		p_shell->live_before.pop_front();
	}
	// A planted miss shows in four ticks of every 32.
	bool planted_now = p_tick.tick % 32 < 4;
	TickPositions positions;
	positions.at = now();
	positions.zone = p_shell->zone;
	positions.owner = p_shell->owner;
	positions.epoch = p_tick.epoch;
	positions.tick = p_tick.tick;
	positions.committed_tick = p_tick.committed_tick;
	std::vector<CubeSeen> cubes;
	for (IslandMachine::CubeState const& cube : p_tick.cubes) {
		cubes.push_back(seen_of(cube));
	}
	positions.cubes = cubes;
	for (PersonSeen const& person : p_tick.people) {
		positions.people.push_back({ person.avatar.player, person.avatar.root });
	}
	p_shell->steps++;
	std::set<uint64_t> sessions_up;
	for (IslandMachine::NeighbourReading const& neighbour : p_tick.neighbours) {
		NeighbourStated stated;
		stated.zone = neighbour.zone;
		stated.epoch = neighbour.epoch;
		stated.tick = neighbour.tick;
		stated.read_started = neighbour.started;
		stated.lease_owner = neighbour.lease_owner;
		stated.lease_epoch = neighbour.lease_epoch;
		for (IslandMachine::NeighbourLive const& state : p_tick.live) {
			if (state.zone == neighbour.zone) {
				stated.live = true;
				stated.live_epoch = state.epoch;
				stated.live_tick = state.tick;
			}
		}
		positions.neighbours.push_back(stated);
	}
	if (p_shell->feed == nullptr) {
		// The edge is not open: nobody is handed the tick. It is the island's all the same, and its rows will have it.
		if (observations().recording) {
			observations().positions.push_back(std::move(positions));
		}
		return;
	}
	std::map<uint64_t, uint32_t> players(p_tick.players.begin(), p_tick.players.end());
	std::map<uint64_t, std::set<uint32_t>> seen_now;
	std::map<uint64_t, SeenAcross> seen_across_now;
	std::map<uint64_t, std::set<uint32_t>> seen_people_now;
	PeopleTick people_tick{ now(), p_shell->zone, p_shell->owner, p_tick.epoch, p_tick.tick, p_tick.people, {} };
	p_shell->parts_due.clear();
	std::set<std::pair<uint32_t, uint32_t>> parts_there;
	std::function<void(PersonSeen const&)> look_at_parts = [&](PersonSeen const& p_person) {
		for (netphys::player::TrackedPart const& part : p_person.parts) {
			parts_there.insert({ part.player, part.part });
			if (p_shell->parts_told[{ part.player, part.part }].look(part, p_shell->steps)) {
				p_shell->parts_due.insert({ part.player, part.part });
			}
		}
	};
	for (PersonSeen const& person : p_tick.people) {
		look_at_parts(person);
	}
	for (std::pair<const uint32_t, IslandMachine::IslandAbroad> const& island : p_tick.abroad) {
		for (std::pair<const uint32_t, IslandMachine::PersonThere> const& person : island.second.people) {
			look_at_parts(person.second.person);
		}
	}
	std::erase_if(
	    p_shell->parts_told,
	    [&parts_there](std::pair<const std::pair<uint32_t, uint32_t>, netphys::intents::PartTold> const& p_known) {
		    return !parts_there.contains(p_known.first);
	    });
	int viewer = 0;
	for (std::map<uint64_t, netphys::SpaceSession>::iterator entry = p_shell->feed->begin();
	     entry != p_shell->feed->end();
	     ++entry) {
		if (fz_quic_session(entry->second.quic) != FZ_WT_UP) {
			continue;
		}
		uint64_t session = p_shell->number_of(entry->second);
		std::map<uint64_t, uint32_t>::iterator acts_for = players.find(session);
		if (acts_for == players.end()) {
			continue; // not welcomed: it is handed nothing
		}
		uint32_t player = acts_for->second;
		positions.viewers.push_back(p_shell->edge->peer_names.address(entry->second.ip, entry->second.port).toString());
		positions.viewer_players.push_back(player);
		// What the viewer was handed last tick decides what it keeps past 50 m. A session that was not up last
		// tick was handed nothing.
		std::set<uint32_t> seen = p_shell->seen_by_session[session];
		// A person stands at their root. Who is no person stands at a cube they hold.
		std::optional<netphys::vischeck::Point> stands = netphys::people::person_stands(player, p_tick.people);
		if (!stands.has_value()) {
			stands = viewer_stands(player, cubes);
		}
		std::set<uint32_t> seen_people = p_shell->seen_people_by_session[session];
		std::vector<netphys::vischeck::Point> places;
		if (stands.has_value()) {
			places.push_back(*stands);
		}
		std::vector<PersonSeen> handed_people =
		    netphys::people::people_seen(places, p_tick.people, seen_people, people_defects(defects));
		seen_people_now[session] = seen_people;
		std::vector<CubeSeen> handed;
		if (defects.miss_beyond_kept && planted_now) {
			handed = cubes; // planted: distance is not asked
			if (handed != island_sees(stands, cubes, seen)) {
				defects.took_effect("miss_beyond_kept");
			}
		} else {
			handed = island_sees(stands, cubes, seen);
		}
		if (defects.miss_nowhere_sees && !stands.has_value()) {
			handed = cubes;
			if (!handed.empty()) {
				defects.took_effect("miss_nowhere_sees");
			}
		}
		seen_now[session] = seen;
		SeenAcross seen_across = p_shell->seen_across_by_session[session];
		std::vector<CubeAcross> across = across_for(p_shell, p_tick, stands, seen_across);
		seen_across_now[session] = seen_across;
		viewer++;
		if (defects.relay_off || (defects.miss_viewer_left_out && planted_now && viewer == 1)) {
			defects.took_effect(defects.relay_off ? "relay_off" : "miss_viewer_left_out");
			continue;
		}
		if (defects.miss_resting_cube && planted_now &&
		    std::erase_if(handed, [](CubeSeen const& p_cube) { return p_cube.controller == 0 && !p_cube.built; }) > 0) {
			defects.took_effect("miss_resting_cube");
		}
		deliver_to(
		    p_shell, entry->second, p_tick, defects.miss_tick_zero && planted_now ? 0 : p_tick.tick, handed, across);
		sessions_up.insert(session);
		SightOfTick sight{
			now(), p_shell->zone, p_shell->owner, p_tick.epoch, p_tick.tick, positions.viewers.back(), player, {}
		};
		hand_the_rest(p_shell, entry->second, p_tick, player, places, handed, across, sight);
		if (observations().recording) {
			observations().sights.push_back(std::move(sight));
		}
		PeopleTick::Viewer viewer_handed{ positions.viewers.back(), player, {} };
		for (PersonSeen const& person : handed_people) {
			viewer_handed.handed.push_back(person.avatar.player);
		}
		people_tick.viewers.push_back(std::move(viewer_handed));
		if (defects.miss_tick_zero && planted_now) {
			defects.took_effect("miss_tick_zero");
		}
		if (defects.miss_tick_twice && planted_now) {
			defects.took_effect("miss_tick_twice");
			deliver_to(p_shell, entry->second, p_tick, p_tick.tick, handed, across);
		}
		if (defects.miss_stale_after_newer && planted_now && p_shell->last_tick.tick != 0) {
			defects.took_effect("miss_stale_after_newer");
			deliver_to(
			    p_shell, entry->second, p_shell->last_tick, p_shell->last_tick.tick, p_shell->last_handed[session], {});
		}
		p_shell->last_handed[session] = handed;
	}
	std::erase_if(p_shell->viewers, [&sessions_up](std::pair<const uint64_t, IslandShell::Viewer> const& p_viewer) {
		return !sessions_up.contains(p_viewer.first);
	});
	p_shell->seen_by_session = seen_now;
	p_shell->seen_across_by_session = seen_across_now;
	p_shell->seen_people_by_session = seen_people_now;
	if (observations().recording && !people_tick.people.empty()) {
		observations().people.push_back(std::move(people_tick));
	}
	if (observations().recording) {
		observations().positions.push_back(std::move(positions));
	}
	p_shell->last_tick = p_tick;
	p_shell->feed->flush(netphys_flow::nowUs());
}

template <class State>
Future<Void> send_late(RequestStream<State> p_stream, State p_state, double p_seconds) {
	co_await delay(p_seconds);
	p_stream.send(p_state);
}

// One message to a neighbour's holder. It is sent once: a newer one replaces it, and a lost one is not missed.
void send_shown(IslandShell* p_shell, Action const& p_action) {
	const PlantedDefects& defects = planted_defects();
	ShownState state;
	state.zone = p_action.state.zone;
	state.owner = p_action.state.owner;
	state.epoch = p_action.state.epoch;
	state.tick = p_action.state.tick;
	state.committed_tick = p_action.state.committed_tick;
	FeedMessage message;
	for (IslandMachine::CubeState const& cube : p_action.state.cubes) {
		state.cubes += netphys::keys::valueU32(cube.pose.gid) + shown_value(cube);
		message.gids.push_back(cube.pose.gid);
	}
	bool dropped = defects.feed_down || (defects.feed_outages && std::fmod(now(), 4.0) < 0.5);
	dropped = dropped || (defects.feed_dropped > 0 && deterministicRandom()->random01() < defects.feed_dropped);
	double late = 0;
	if (defects.feed_delayed > 0 && deterministicRandom()->random01() < defects.feed_delayed) {
		late = TICK_SECONDS * (1.0 + 3.0 * deterministicRandom()->random01());
	}
	if (observations().recording) {
		message.zone = state.zone;
		message.owner = state.owner;
		message.epoch = state.epoch;
		message.tick = state.tick;
		message.to_zone = p_action.to.zone;
		message.at = now();
		message.reading_epoch = p_action.to.epoch;
		message.reading_tick = p_action.to.tick;
		for (IslandMachine::NeighbourLive const& known : p_action.live) {
			message.live_epoch = known.epoch;
			message.live_tick = known.tick;
			for (IslandMachine::CubeState const& cube : known.cubes) {
				message.live_gids.push_back(cube.pose.gid);
			}
		}
		message.held_by_test = dropped || late > 0;
		observations().messages.push_back(std::move(message));
	}
	if (dropped) {
		return;
	}
	RequestStream<ShownState> stream = p_shell->feeds.at(p_action.to.lease_owner).shown;
	if (late > 0) {
		p_shell->in_flight.add(send_late(stream, state, late));
	} else {
		stream.send(state);
	}
}

// To another holder, what this island has. The same messages are lost and late as those of send_shown.
void tell_island(IslandShell* p_shell, Action const& p_action) {
	const PlantedDefects& defects = planted_defects();
	IslandMachine::IslandTold const& told = p_action.told;
	IslandToldState state;
	state.zone = told.zone;
	state.owner = told.owner;
	state.epoch = told.epoch;
	state.tick = told.tick;
	state.whole = told.whole;
	state.clock = told.clock;
	state.echo = told.echo;
	state.echo_held = told.echo_held;
	for (IslandMachine::CubeState const& cube : told.cubes) {
		state.cubes += netphys::keys::valueU32(cube.pose.gid) + shown_value(cube);
	}
	for (IslandMachine::PersonThere const& person : told.people) {
		uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
		netphys::player::encode_avatar(person.person.avatar, bytes);
		state.people += netphys::keys::valueU64(person.visit) + std::string(1, (char)person.person.parts.size()) +
		                std::string((const char*)bytes, sizeof bytes);
		for (netphys::player::TrackedPart const& part : person.person.parts) {
			netphys::player::encode_tracked_part(part, bytes);
			state.people += std::string((const char*)bytes, sizeof bytes);
		}
	}
	bool dropped = defects.feed_down || (defects.feed_outages && std::fmod(now(), 4.0) < 0.5);
	dropped = dropped || (defects.feed_dropped > 0 && deterministicRandom()->random01() < defects.feed_dropped);
	if (dropped) {
		return;
	}
	RequestStream<IslandToldState> stream = p_shell->feeds.at(p_action.to.lease_owner).told;
	if (defects.feed_delayed > 0 && deterministicRandom()->random01() < defects.feed_delayed) {
		double late = TICK_SECONDS * (1.0 + 3.0 * deterministicRandom()->random01());
		p_shell->in_flight.add(send_late(stream, state, late));
	} else {
		stream.send(state);
	}
}

// What was told of people, or nothing of any of them when it is not whole.
std::vector<IslandMachine::PersonThere> people_told(std::string const& p_bytes) {
	constexpr size_t PACKET_BYTES = netphys::ENTITY_PACKET_BYTES;
	std::vector<IslandMachine::PersonThere> people;
	for (size_t at = 0; at < p_bytes.size();) {
		if (p_bytes.size() - at < 9 + PACKET_BYTES) {
			return {};
		}
		IslandMachine::PersonThere person;
		person.visit = netphys::keys::parseU64(std::string_view(p_bytes).substr(at, 8));
		size_t parts = (uint8_t)p_bytes[at + 8];
		at += 9;
		const uint8_t* bytes = (const uint8_t*)p_bytes.data();
		if (p_bytes.size() - at < (1 + parts) * PACKET_BYTES ||
		    !netphys::player::decode_avatar(bytes + at, PACKET_BYTES, person.person.avatar)) {
			return {};
		}
		at += PACKET_BYTES;
		for (size_t index = 0; index < parts; index++, at += PACKET_BYTES) {
			netphys::player::TrackedPart part;
			if (!netphys::player::decode_tracked_part(bytes + at, PACKET_BYTES, part)) {
				return {};
			}
			person.person.parts.push_back(part);
		}
		people.push_back(std::move(person));
	}
	return people;
}

// What other holders tell of their islands, into the machine's mailbox.
Future<Void> take_told(IslandShell* p_shell) {
	FutureStream<IslandToldState> states = p_shell->feed_in.told.getFuture();
	constexpr size_t CUBE_BYTES = 4 + SHOWN_ROW_BYTES;
	for (;;) {
		IslandToldState state = co_await states;
		if (state.cubes.size() % CUBE_BYTES != 0) {
			continue;
		}
		Event event;
		event.kind = EventKind::island_told;
		event.told.zone = state.zone;
		event.told.owner = state.owner;
		event.told.epoch = state.epoch;
		event.told.tick = state.tick;
		event.told.whole = state.whole;
		event.told.clock = state.clock;
		event.told.echo = state.echo;
		event.told.echo_held = state.echo_held;
		for (size_t at = 0; at < state.cubes.size(); at += CUBE_BYTES) {
			const uint8_t* bytes = (const uint8_t*)state.cubes.data() + at;
			IslandMachine::CubeState cube = shown_cube(state.zone, bytes + 4);
			cube.pose.gid = (uint32_t)netphys::keys::parseU64(std::string_view((const char*)bytes, 4));
			event.told.cubes.push_back(cube);
		}
		event.told.people = people_told(state.people);
		p_shell->mailbox.send(event);
	}
}

// The states that the holders of neighbouring islands send, into the machine's mailbox.
Future<Void> take_feed(IslandShell* p_shell) {
	FutureStream<ShownState> states = p_shell->feed_in.shown.getFuture();
	constexpr size_t CUBE_BYTES = 4 + SHOWN_ROW_BYTES;
	for (;;) {
		ShownState state = co_await states;
		if (state.cubes.size() % CUBE_BYTES != 0) {
			continue;
		}
		Event event;
		event.kind = EventKind::neighbour_shown;
		event.live.zone = state.zone;
		event.live.owner = state.owner;
		event.live.epoch = state.epoch;
		event.live.tick = state.tick;
		event.live.committed_tick = state.committed_tick;
		FeedArrival arrival;
		for (size_t at = 0; at < state.cubes.size(); at += CUBE_BYTES) {
			const uint8_t* bytes = (const uint8_t*)state.cubes.data() + at;
			IslandMachine::CubeState cube = shown_cube(state.zone, bytes + 4);
			cube.pose.gid = (uint32_t)netphys::keys::parseU64(std::string_view((const char*)bytes, 4));
			event.live.cubes.push_back(cube);
			arrival.gids.push_back(cube.pose.gid);
		}
		if (observations().recording) {
			arrival.to_owner = p_shell->owner;
			arrival.zone = state.zone;
			arrival.epoch = state.epoch;
			arrival.tick = state.tick;
			arrival.at = now();
			observations().arrivals.push_back(std::move(arrival));
		}
		p_shell->mailbox.send(event);
	}
}

Future<Void> IslandShell::perform(const Action& p_action, std::vector<Event>&) {
	uint64_t now_microseconds = netphys_flow::nowUs();
	switch (p_action.kind) {
	case ActionKind::claim:
		in_flight.add(claim_island(this));
		break;
	case ActionKind::build:
		in_flight.add(commit_build(this, p_action));
		break;
	case ActionKind::like:
		in_flight.add(commit_like(this, p_action));
		break;
	case ActionKind::enter:
		in_flight.add(commit_enter(this, p_action));
		break;
	case ActionKind::greet:
		in_flight.add(commit_greet(this, p_action));
		break;
	case ActionKind::part:
		in_flight.add(commit_part(this, p_action));
		break;
	case ActionKind::sweep:
		in_flight.add(commit_sweep(this, p_action));
		break;
	case ActionKind::redirect:
		if (!redirecting.contains(p_action.session)) {
			redirecting.insert(p_action.session);
			in_flight.add(redirect_session(this, p_action.session, p_action.session_command.zone));
		}
		break;
	case ActionKind::welcome:
		if (feed != nullptr) {
			uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
			encode_session(COMMAND_WELCOME, p_action.session_command, bytes);
			netphys::SpaceSession* session = session_numbered(p_action.session);
			if (session != nullptr) {
				feed->sendTo(*session, bytes, sizeof bytes, now_microseconds);
			}
		}
		break;
	case ActionKind::apply:
		in_flight.add(apply_action(this, p_action));
		break;
	case ActionKind::load:
		in_flight.add(load_cube(this, p_action.gid));
		break;
	case ActionKind::send_shown:
		send_shown(this, p_action);
		break;
	case ActionKind::tell_island:
		tell_island(this, p_action);
		break;
	case ActionKind::read_neighbours:
		in_flight.add(read_neighbours(this, p_action));
		break;
	case ActionKind::commit:
		in_flight.add(commit_behind(this, p_action));
		break;
	case ActionKind::reply:
		if (feed != nullptr) {
			uint8_t bytes[IDENTIFIED_REPLY_BYTES];
			netphys::encodeReply((uint8_t)p_action.outcome, p_action.gid, bytes);
			put_identity(p_action.request_identity, bytes + netphys::WIRE_REPLY_BYTES);
			bool identified = p_action.identified && !planted_defects().replies_unidentified;
			size_t size = identified ? IDENTIFIED_REPLY_BYTES : (size_t)netphys::WIRE_REPLY_BYTES;
			netphys::SpaceSession* session = session_numbered(p_action.session);
			if (session != nullptr) {
				feed->sendTo(*session, bytes, size, now_microseconds);
				if (identified != p_action.identified) {
					planted_defects().took_effect("replies_unidentified");
				}
				if (observations().recording) {
					observations().answers.push_back(
					    Observations::Answer{ edge->peer_names.address(session->ip, session->port).toString(),
					                          p_action.gid,
					                          p_action.answers,
					                          p_action.outcome,
					                          identified,
					                          p_action.request_identity });
				}
			}
		}
		break;
	case ActionKind::announce:
		// As the heartbeat goes: to every session that is up, at most once in a heartbeat's period, and the newest
		// replaces one that has not left yet.
		if (feed != nullptr && (party_sent_microseconds == 0 ||
		                        now_microseconds - party_sent_microseconds >= netphys::ISLAND_HEARTBEAT_PERIOD_US)) {
			PartyAnnouncement party;
			party.zone = zone;
			party.period = p_action.party_period;
			party.x = p_action.party_point.x;
			party.z = p_action.party_point.z;
			party.seed = party_seed;
			party.radius_millimetres = (uint32_t)(party_schedule::RADIUS_UM / 1000);
			party.ticks_to_next_move =
			    p_action.party_next_tick > p_action.tick ? (uint32_t)(p_action.party_next_tick - p_action.tick) : 0;
			uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
			encode_party(party, bytes);
			for (std::map<uint64_t, netphys::SpaceSession>::iterator entry = feed->begin(); entry != feed->end();
			     ++entry) {
				if (fz_quic_session(entry->second.quic) == FZ_WT_UP) {
					entry->second.outbox.putState(
					    netphys::SessionOutbox::Entity{ netphys::CLASS_COMMAND, zone, COMMAND_PARTY },
					    bytes,
					    sizeof bytes);
					fz_quic_datagram_ready(entry->second.quic);
				}
			}
			party_sent_microseconds = now_microseconds;
			feed->flush(now_microseconds);
		}
		break;
	case ActionKind::deliver:
		if (observations().recording) {
			observations().measured[zone].ticks_taken++;
		}
		deliver_tick(this, p_action);
		break;
	case ActionKind::beat:
		if (observations().recording) {
			observations().measured[zone].timer_ticks += p_action.tick - timer_ticks_seen;
			observations().measured[zone].spans_waited += p_action.spans_waited - spans_waited_seen;
			observations().measured[zone].idle_at_bound += p_action.idle_at_bound - idle_at_bound_seen;
			island_authority::Observations::Measured& measured = observations().measured[zone];
			measured.most_waiting = std::max(measured.most_waiting, p_action.most_waiting);
			measured.oldest_begun = std::max(measured.oldest_begun, p_action.oldest_begun);
			observations().measured[zone].pushes_moved += p_action.pushes_moved - pushes_moved_seen;
			observations().measured[zone].pushes_behind += p_action.pushes_behind - pushes_behind_seen;
		}
		timer_ticks_seen = p_action.tick;
		spans_waited_seen = p_action.spans_waited;
		idle_at_bound_seen = p_action.idle_at_bound;
		pushes_moved_seen = p_action.pushes_moved;
		pushes_behind_seen = p_action.pushes_behind;
		if (feed != nullptr) {
			feed->beatIsland(p_action.heartbeat, heartbeat_sent_microseconds, now_microseconds);
		}
		break;
	case ActionKind::fenced:
		lease_held->held = false;
		break;
	case ActionKind::set_tick_timer:
		break;
	}
	return Void();
}

void forget_connection(IslandShell* p_shell, uint64_t p_number) {
	Event reset;
	reset.kind = EventKind::session_reset;
	reset.session = p_number;
	p_shell->mailbox.send(reset);
}

// Gives each new connection its number, and tells the machine of those that are gone. A new connection has said no
// HELLO, and what another at its address was welcomed as is not its.
void number_connections(IslandShell* p_shell) {
	const PlantedDefects& defects = planted_defects();
	std::map<uint64_t, IslandShell::Connection> present;
	for (std::map<uint64_t, netphys::SpaceSession>::iterator entry = p_shell->feed->begin();
	     entry != p_shell->feed->end();
	     ++entry) {
		uint64_t address = IslandShell::address_of(entry->second);
		IslandShell::Connection now_there{ entry->second.quic, fz_quic_sessions_opened(entry->second.quic), 0 };
		std::map<uint64_t, IslandShell::Connection>::const_iterator known = p_shell->connections.find(address);
		bool same_engine = known != p_shell->connections.end() && known->second.quic == now_there.quic;
		// The first session of an engine is of the connection that was numbered when the engine was made.
		bool same = same_engine && (known->second.opened == now_there.opened || known->second.opened == 0);
		if (same_engine && !same && defects.connection_by_address) {
			defects.took_effect("connection_by_address");
			same = true;
		}
		if (same) {
			now_there.number = known->second.number;
		} else {
			now_there.number = ++p_shell->connections_numbered;
			entry->second.outbox = netphys::SessionOutbox{}; // what waited there was for the one before
		}
		present[address] = now_there;
	}
	for (std::pair<const uint64_t, IslandShell::Connection> const& known : p_shell->connections) {
		std::map<uint64_t, IslandShell::Connection>::const_iterator still = present.find(known.first);
		if (still == present.end() || still->second.number != known.second.number) {
			forget_connection(p_shell, known.second.number);
		}
	}
	p_shell->connections = present;
}

// What a turn of the edge does after a datagram or a timer: the sessions' packets out, the closed sessions
// freed, and each datagram a session received into the machine's mailbox as a request or a push.
void service_edge(IslandShell* p_shell) {
	netphys::SpaceFeed* feed = p_shell->feed.get();
	number_connections(p_shell);
	feed->flush(netphys_flow::nowUs());
	if (feed->reapClosed() > 0) {
		number_connections(p_shell);
	}
	size_t came_up = feed->takeSessionsUp();
	if (came_up > 0) {
		TraceEvent("IslandAuthority_SessionsUp", p_shell->id)
		    .detail("CameUp", came_up)
		    .detail("Sessions", feed->size());
	}
	std::vector<netphys::SessionDatagram> datagrams = feed->takeDatagrams();
	for (netphys::SessionDatagram const& datagram : datagrams) {
		Event event;
		event.session = p_shell->number_of(*datagram.session);
		if (netphys::player::decode_move(datagram.bytes.data(), datagram.bytes.size(), event.move)) {
			event.kind = EventKind::move;
		} else if (netphys::player::decode_tracked_part(datagram.bytes.data(), datagram.bytes.size(), event.part)) {
			event.kind = EventKind::tracked_part;
		} else if (command_type(datagram.bytes.data(), datagram.bytes.size()) == COMMAND_BUILD) {
			if (!decode_build(datagram.bytes.data(), datagram.bytes.size(), event.build_command)) {
				continue;
			}
			event.kind = EventKind::build;
		} else if (command_type(datagram.bytes.data(), datagram.bytes.size()) == COMMAND_LIKE) {
			if (!decode_like(datagram.bytes.data(), datagram.bytes.size(), event.like_command)) {
				continue;
			}
			event.kind = EventKind::like;
		} else if (command_type(datagram.bytes.data(), datagram.bytes.size()) == COMMAND_HELLO) {
			if (!decode_session(datagram.bytes.data(), datagram.bytes.size(), COMMAND_HELLO, event.session_command)) {
				continue;
			}
			event.kind = EventKind::hello;
		} else if (command_type(datagram.bytes.data(), datagram.bytes.size()) == COMMAND_BYE) {
			if (!decode_session(datagram.bytes.data(), datagram.bytes.size(), COMMAND_BYE, event.session_command)) {
				continue;
			}
			event.kind = EventKind::bye;
		} else if (command_type(datagram.bytes.data(), datagram.bytes.size()) == COMMAND_ENTER) {
			if (!decode_enter(datagram.bytes.data(), datagram.bytes.size(), event.enter_command)) {
				continue;
			}
			event.kind = EventKind::enter;
		} else if (datagram.bytes.size() >= (size_t)netphys::ENTITY_PACKET_BYTES) {
			if (!netphys::decodeEntityPacket(datagram.bytes.data(), event.packet)) {
				continue;
			}
			event.kind = EventKind::push;
		} else if (datagram.bytes.size() >= (size_t)netphys::WIRE_REQUEST_BYTES) {
			if (!netphys::decodeRequest(datagram.bytes.data(), event.request)) {
				continue;
			}
			if (datagram.bytes.size() == IDENTIFIED_REQUEST_BYTES) {
				event.identified = true;
				event.request_identity = identity_at(datagram.bytes.data() + netphys::WIRE_REQUEST_BYTES);
			}
			event.kind = EventKind::request;
		} else {
			continue;
		}
		p_shell->mailbox.send(event);
	}
	p_shell->feed_changed.trigger();
}

Future<Void> edge_receive_loop(IslandShell* p_shell) {
	Reference<netphys_flow::UdpEdge> edge = p_shell->edge;
	for (;;) {
		NetworkAddress sender;
		int count = co_await edge->socket->receiveFrom(
		    edge->receiveBuffer.data(), edge->receiveBuffer.data() + edge->receiveBuffer.size(), &sender);
		if (count <= 0) {
			continue;
		}
		fill_entropy();
		p_shell->feed->receive(edge->receiveBuffer.data(),
		                       (size_t)count,
		                       edge->peer_names.name(sender),
		                       sender.port,
		                       p_shell->credentials,
		                       netphys_flow::nowUs());
		service_edge(p_shell);
	}
}

// The QUIC timers of every session: handshake resends, acknowledgements, idle closes.
Future<Void> edge_timer_loop(IslandShell* p_shell) {
	for (;;) {
		double wait =
		    (double)p_shell->feed->untilNextWakeUs(netphys_flow::nowUs(), (uint64_t)(EDGE_WAKE_MOST_SECONDS * 1e6)) /
		    1e6;
		co_await Choose()
		    .When(delay(wait), [](Void const&) {})
		    .When(p_shell->feed_changed.onTrigger(), [](Void const&) {})
		    .run();
		fill_entropy();
		service_edge(p_shell);
	}
}

// Closes the edge when the actor that serves it ends, however it ends: the simulator keeps a bound socket, and
// the address it is bound to, until the socket is closed.
struct EdgeCloser {
	IslandShell* shell;
	explicit EdgeCloser(IslandShell* p_shell) : shell(p_shell) {}
	EdgeCloser(EdgeCloser const&) = delete;
	EdgeCloser& operator=(EdgeCloser const&) = delete;
	~EdgeCloser() {
		shell->feed.reset();
		if (shell->edge.isValid() && shell->edge->socket.isValid()) {
			shell->edge->socket->close();
		}
		shell->edge.clear();
	}
};

Future<Void> publish_endpoint(Database p_database, uint64_t p_owner, std::string p_endpoint) {
	Transaction transaction(p_database);
	netphys::gate::FlowTxnAdapter adapter{ &transaction };
	co_await netphys::nodeEndpointPublish(adapter, p_owner, netphys::ByteView(p_endpoint));
}

// A file that only its owner may read: a client's private key.
void write_secret(std::string const& p_path, std::string const& p_text) {
	mode_t before = umask(077);
	std::remove(p_path.c_str());
	writeFile(p_path, p_text);
	umask(before);
}

// Makes the certificates of the edge from the seed, and has every session that connects from now on shown the new
// ones. One seed gives one root, so a client that trusts the root needs nothing new.
void issue_certificates(IslandShell* p_shell,
                        RealEdge const& p_settings,
                        std::string const& p_seed,
                        int64_t p_time,
                        int64_t p_seconds) {
	fz_set_fixed_time(p_time);
	fill_entropy();
	if (fz_crypto_init() != 0) {
		throw internal_error();
	}
	std::unique_ptr<netphys::SessionLeaves> leaves = std::make_unique<netphys::SessionLeaves>();
	const unsigned char* seed =
	    g_network->isSimulated() ? simulation_session_seed() : (const unsigned char*)p_seed.data();
	fz_ca* certificate_authority = fz_ca_new_seeded(seed, FZ_SEED_BYTES, p_time - 3600, p_seconds);
	bool issued = certificate_authority != nullptr &&
	              netphys::issueSessionLeaves(certificate_authority, p_time, p_seconds, *leaves);
	if (certificate_authority != nullptr) {
		fz_ca_free(certificate_authority);
	}
	if (!issued) {
		throw internal_error();
	}
	p_shell->leaves = std::move(leaves);
	// A participant presents no certificate: it is told apart by what it is granted, not by a file it shares
	// with the server.
	p_shell->credentials = netphys::SessionCredentials{
		p_shell->leaves->serverCertificate, p_shell->leaves->serverKey, p_shell->leaves->root, false
	};
	if (!g_network->isSimulated()) {
		p_shell->certificate_hash = certificate_hash(p_shell->leaves->serverCertificate);
	}
	if (!p_settings.client_directory.empty()) {
		// A directory for each zone: two islands of one process issue their certificates apart.
		std::string directory = p_settings.client_directory + "/zone-" + std::to_string(p_shell->zone);
		platform::createDirectory(directory);
		writeFile(directory + "/root.pem", p_shell->leaves->root);
		writeFile(directory + "/server-cert.pem", p_shell->leaves->serverCertificate);
		writeFile(directory + "/client-cert.pem", p_shell->leaves->clientCertificate);
		write_secret(directory + "/client-key.pem", p_shell->leaves->clientKey);
	}
}

// Renews the certificates long before they run out. A session that is up keeps the ones it was made with.
Future<Void> renew_certificates(IslandShell* p_shell,
                                RealEdge p_settings,
                                std::string p_seed,
                                NetworkAddress p_edge,
                                uint16_t p_discovery_port) {
	for (;;) {
		co_await publish_endpoint(
		    p_shell->database, p_shell->owner, endpoint_value(p_edge, p_discovery_port, p_shell->certificate_hash));
		co_await delay(p_settings.renew_seconds);
		issue_certificates(p_shell, p_settings, p_seed, (int64_t)timer(), REAL_SESSION_SECONDS);
		TraceEvent("IslandAuthority_CertificateRenewed", p_shell->id).detail("Hash", p_shell->certificate_hash);
	}
}

Future<Void> serve_edge(IslandShell* p_shell) {
	// Under the simulator the certificates come from a constant and a fixed time, and the edge opens at once at
	// a port made from the process's. On a real network they come from the seed file and the wall clock, and the
	// edge opens when the island is held, at the port of its zone: one process may hold several islands.
	bool simulated = g_network->isSimulated();
	RealEdge settings = simulated ? RealEdge() : real_edge();
	std::string seed;
	int64_t session_time = SIMULATION_SESSION_TIME;
	int64_t session_seconds = SIMULATION_SESSION_SECONDS;
	if (!simulated) {
		while (!p_shell->lease_held->held) {
			co_await delay(0.1);
		}
		seed = readFileBytes(settings.seed_file, 4096);
		if (seed.size() < FZ_SEED_BYTES) {
			throw io_error();
		}
		session_time = (int64_t)timer();
		session_seconds = REAL_SESSION_SECONDS;
	}
	fz_entropy_force_host(1);
	issue_certificates(p_shell, settings, seed, session_time, session_seconds);

	NetworkAddress local = g_network->getLocalAddress();
	NetworkAddress address =
	    simulated ? edge_address() : NetworkAddress(local.ip, (uint16_t)(settings.port + p_shell->place), true, false);
	EdgeCloser closer(p_shell);
	p_shell->edge = makeReference<netphys_flow::UdpEdge>();
	Reference<IUDPSocket> socket = co_await INetworkConnections::net()->createUDPSocket(local.isV6());
	p_shell->edge->socket = socket;
	p_shell->edge->socket->bind(address);
	p_shell->feed = netphys_flow::openSpaceFeed(p_shell->edge, EDGE_LOCAL_NAME, address.port);
	number_connections(p_shell); // an edge that was started again has none of those before
	TraceEvent("IslandAuthority_EdgeServing", p_shell->id).detail("Address", address.toString());

	ActorCollection loops(false);
	loops.add(netphys_flow::sendLoop(p_shell->edge, p_shell->feed.get()));
	loops.add(edge_receive_loop(p_shell));
	loops.add(edge_timer_loop(p_shell));
	if (!simulated) {
		uint16_t discovery_port =
		    settings.discovery_port == 0 ? 0 : (uint16_t)(settings.discovery_port + p_shell->place);
		if (discovery_port != 0) {
			loops.add(serve_discovery(
			    p_shell->database, NetworkAddress(local.ip, discovery_port, true, false), &p_shell->certificate_hash));
		}
		loops.add(renew_certificates(p_shell, settings, seed, address, discovery_port));
	}
	co_await loops.getResult();
}

// An edge that fails is started again; the island, its lease and its commits do not depend on it.
Future<Void> supervise_edge(IslandShell* p_shell) {
	for (;;) {
		Error failure;
		try {
			co_await serve_edge(p_shell);
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error;
		}
		TraceEvent(SevWarnAlways, "IslandAuthority_EdgeStopped", p_shell->id).errorUnsuppressed(failure);
		co_await delay(1.0);
	}
}

} // namespace

Future<Void> run_island(Database p_database, IslandAuthorityInterface p_interface, Reference<IslandLeaseHeld> p_held) {
	IslandShell shell;
	shell.database = p_database;
	shell.id = p_interface.id();
	shell.owner = p_interface.leaseOwnerId();
	shell.lease_held = p_held;
	p_held->owner = shell.owner;

	NetworkAddress local = g_network->getLocalAddress();
	if (!g_network->isSimulated() && real_edge().port != 0 && !is_loopback(local.ip)) {
		TraceEvent(SevError, "IslandAuthority_EdgeNotLoopback", shell.id).detail("Address", local);
		throw invalid_option_value();
	}

	IslandMachine machine;
	machine.zone = shell.zone;
	machine.owner = shell.owner;
	machine.defects = &planted_defects();

	// Outside the simulator there is no edge unless its port and its seed file are set.
	Future<Void> edge =
	    g_network->isSimulated() || real_edge().port != 0 ? supervise_edge(&shell) : Future<Void>(Never());
	Future<Void> neighbours = take_feed(&shell) || take_told(&shell);
	Future<Void> island = spatial_fabric::run_state_machine(&machine, shell.mailbox.getFuture(), &shell);
	Event start;
	start.kind = EventKind::start;
	shell.mailbox.send(start);

	// A transaction that fails for good leaves the machine waiting for its outcome for ever, so an error in any of
	// these ends the instance: it gives its lease back, and another is recruited.
	const PlantedDefects& defects = planted_defects();
	Error failure;
	try {
		co_await Choose()
		    .When(island, [](Void const&) {})
		    .When(edge, [](Void const&) {})
		    .When(defects.failures_unheard ? Never() : neighbours, [](Void const&) {})
		    .When(defects.failures_unheard ? Never() : shell.in_flight.getResult(), [](Void const&) {})
		    .run();
	} catch (Error& error) {
		if (error.code() == error_code_actor_cancelled) {
			throw;
		}
		failure = error;
	}
	if (failure.isValid()) {
		TraceEvent(SevWarnAlways, "IslandAuthority_Failed", shell.id).errorUnsuppressed(failure);
	}
	observations().islands_ended++;
	TraceEvent("IslandAuthority_IslandEnded", shell.id)
	    .detail("Moved", machine.moved)
	    .detail("Refused", machine.refused)
	    .detail("HeldBack", machine.held_back)
	    .detail("PushesBehind", machine.pushes_behind)
	    .detail("AgedOut", machine.aged_out)
	    .detail("Sequence", machine.sequence)
	    .detail("Tick", machine.tick)
	    .detail("CommittedTick", machine.committed_tick);
}

} // namespace island_authority

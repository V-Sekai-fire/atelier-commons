/*
 * NetphysFeed.h — the WebTransport sessions of the space on one node.
 *
 * netphysd holds one fz server engine per peer address and streams every island it hosts to every
 * session that is up, with each island's heartbeat. The table is sans-io like fz: the host passes
 * datagrams and time in, and a sender puts outgoing datagrams on its wire (a UDP socket in netphysd, an
 * in-memory network in the gate).
 */
#ifndef FDBSERVER_NETPHYS_NETPHYSFEED_H
#define FDBSERVER_NETPHYS_NETPHYSFEED_H
#pragma once

#include "fdbserver/netphys/NetphysLease.h"
#include "fdbserver/netphys/NetphysWire.h"

#include "fz_ca.h"
#include "fz_quic.h"

#include <array>
#include <compare>
#include <cstddef>
#include <cstdint>
#include <deque>
#include <functional>
#include <map>
#include <optional>
#include <set>
#include <vector>

namespace netphys {

inline constexpr const char* SESSION_SERVER_NAME = "server.fdb.fabric.internal";
inline constexpr const char* SESSION_CLIENT_NAME = "client.fdb.fabric.internal";

// A server leaf and a client leaf from the session CA, as PEM text.
struct SessionLeaves {
	char root[8192] = {};
	char serverCertificate[8192] = {};
	char serverKey[8192] = {};
	char clientCertificate[8192] = {};
	char clientKey[8192] = {};
};

// Issue both leaves from p_ca, valid from a minute before p_now for p_seconds.
bool issueSessionLeaves(fz_ca* p_ca, int64_t p_now, int64_t p_seconds, SessionLeaves& r_leaves);

// The leaf a new session presents. A rotated leaf applies to the sessions made after the rotation.
struct SessionCredentials {
	const char* certificatePem = nullptr;
	const char* keyPem = nullptr;
	const char* rootPem = nullptr;
	bool requireClientCertificate = true;
};

// The page stops waiting for a reply REPLY_TIMEOUT_MS after its request (hidama-fdb net/transport.mjs), so a
// reply that has not gone by then is dropped.
inline constexpr uint64_t REPLY_LIFETIME_US = 1500000;

// What a session still owes its peer, taken one datagram at a time as its connection sends.
//
// A state is latest-wins. The outbox holds at most one datagram per entity (a cube by its zone and gid, a
// person's part by its number too, an island's heartbeat by its zone), a newer one replaces it in place, and the entity
// that has waited longest goes first. So it never holds more datagrams than there are entities, and never sends a state
// that a newer one replaced. A reply goes ahead of every state, in the order of the replies, and is dropped once it is
// REPLY_LIFETIME_US old.
//
// On a link that takes less than all of it, what is near goes before what is far, and people before cubes; but whatever
// has waited longer than its patience goes before that, so that everything comes more seldom and nothing stays away.
enum class SendRank : uint8_t { first, person_near, parts, person, person_far, cube_near, cube, cube_far };
inline constexpr size_t SEND_RANKS = 8;
// With the steps between two sends of its ring (sight_rings.h) a person waits at most sixteen steps of 1/32 s. The
// first rank needs none: it is never behind another.
inline constexpr uint64_t PATIENCE_US[SEND_RANKS] = { 0, 375000, 4000000, 375000, 250000, 4000000, 6000000, 8000000 };

// All of the parts, or all of the cubes, lose their patience in the same step. One datagram in this many is theirs
// then, so that they don't push a step's people out.
inline constexpr uint32_t PATIENCE_SHARE = 4;

class SessionOutbox {
public:
	struct Entity {
		uint32_t kind = 0; // the class byte
		uint32_t zone = 0;
		uint32_t gid = 0;
		uint32_t sub_index = 0; // which part of a person: their parts share one gid
		std::strong_ordering operator<=>(Entity const&) const = default;
	};

	void putState(Entity const& p_entity,
	              const uint8_t* p_bytes,
	              size_t p_count,
	              SendRank p_rank = SendRank::first,
	              uint64_t p_nowUs = 0);
	void putReply(const uint8_t* p_bytes, size_t p_count, uint64_t p_nowUs);
	// The next datagram into r_out when it fits in p_capacity: its length, or 0.
	size_t take(uint8_t* r_out, size_t p_capacity, uint64_t p_nowUs);
	size_t pendingStates() const { return states.size(); }
	size_t pendingReplies() const { return replies.size(); }
	bool empty() const { return states.empty() && replies.empty(); }

	// The avatars that were put, those that a newer one replaced before they went, and those that the connection took.
	struct Counts {
		uint64_t put = 0;
		uint64_t replaced = 0;
		uint64_t taken = 0;
	} avatars;

private:
	struct PendingState {
		SendRank rank = SendRank::first;
		uint64_t number = 0; // of its place in the rank
		uint64_t sinceUs = 0;
		uint8_t count = 0;
		std::array<uint8_t, ENTITY_PACKET_BYTES> bytes;
	};
	struct Place {
		Entity entity;
		uint64_t number = 0;
		uint64_t sinceUs = 0;
	};
	// The rank whose first place goes next. Something is waiting.
	size_t nextRank(uint64_t p_nowUs);
	struct PendingReply {
		uint64_t queuedUs = 0;
		std::vector<uint8_t> bytes;
	};

	std::map<Entity, PendingState> states;
	std::array<std::deque<Place>, SEND_RANKS> order; // who has waited longest first; some have left for another rank
	uint64_t places = 0;
	uint32_t sincePatience = PATIENCE_SHARE; // datagrams since one of parts or cubes went out of turn
	std::deque<PendingReply> replies; // in the order they were put
};

class SpaceFeed;

struct SpaceSession {
	fz_quic* quic = nullptr;
	SpaceFeed* feed = nullptr;
	uint64_t key = 0;
	uint32_t ip = 0;
	uint16_t port = 0;
	SessionOutbox outbox;
	uint64_t stream = UINT64_MAX; // the one that the client opened for its requests
	std::vector<uint8_t> coming; // on it, of a message that is not whole yet
};

// A datagram a session that is up received, for the host to serve.
struct SessionDatagram {
	SpaceSession* session = nullptr;
	std::vector<uint8_t> bytes;
	std::optional<uint32_t> request = std::nullopt; // its number, when it came on the stream
};

// A message on the stream has its length before it, in two bytes, the higher first. A command packet is as long as
// always; a request has its number after it, and so has its answer, and what is said later of what it asked for.
inline constexpr size_t STREAM_REQUEST_BYTES = WIRE_REQUEST_BYTES + 4;
inline constexpr size_t STREAM_ANSWER_BYTES = WIRE_REPLY_BYTES + 4;

using DatagramSender = std::function<void(uint32_t p_toIp, uint16_t p_toPort, const uint8_t* p_bytes, size_t p_count)>;
// Pull mode: a session has a packet to send, which the host takes with SpaceFeed::prepare.
using DatagramsReady = std::function<void()>;

// How often a node tells every session that it still steps an island. A client that hears none for a
// zone in three periods treats the island's authority as gone.
inline constexpr uint64_t ISLAND_HEARTBEAT_PERIOD_US = 125000;

// What a node says of an island it steps. Under a lease (p_lease) that is the lease's epoch and the
// chain's committed tick, which carries on across a takeover; without one, epoch 0 and the node's own
// count of ticks. Frames go out only after their tick commits, so the tick is also the durable tick.
inline IslandHeartbeat islandHeartbeat(uint32_t p_zone,
                                       uint64_t p_node,
                                       IslandTickChain const* p_lease,
                                       uint64_t p_simTicks) {
	IslandHeartbeat heartbeat;
	heartbeat.zone = p_zone;
	heartbeat.owner = p_node;
	heartbeat.tick = p_simTicks;
	if (p_lease != nullptr) {
		heartbeat.epoch = p_lease->epoch;
		heartbeat.tick = p_lease->tick;
	}
	heartbeat.durableTick = heartbeat.tick;
	return heartbeat;
}

// How long a connection of which nothing comes lasts. Its end is the end of the session, and of the person in it.
inline constexpr uint64_t SESSION_IDLE_MS = 10000;

class SpaceFeed {
public:
	SpaceFeed(uint32_t p_localIp, uint16_t p_localPort, DatagramSender p_send);
	// Pull mode: nothing is sealed into a packet before the host's socket can take it, so a state waits in its
	// session's outbox, where a newer one replaces it, and a reply is dropped there once it is too old.
	SpaceFeed(uint32_t p_localIp, uint16_t p_localPort, DatagramsReady p_ready);
	~SpaceFeed();
	SpaceFeed(const SpaceFeed&) = delete;
	SpaceFeed& operator=(const SpaceFeed&) = delete;

	// Hand one inbound datagram to its peer's session. True when the datagram made a new session.
	bool receive(const uint8_t* p_bytes,
	             size_t p_count,
	             uint32_t p_fromIp,
	             uint16_t p_fromPort,
	             SessionCredentials const& p_credentials,
	             uint64_t p_nowUs);

	// Free the sessions whose connection has closed, and return how many. Call once per loop turn,
	// outside every loop over the sessions: nothing else frees a session.
	size_t reapClosed();

	// How many sessions came up since the last call. Call after reapClosed.
	size_t takeSessionsUp();

	// The datagrams the sessions that are up received since the last call, in the order they arrived. Call
	// after reapClosed: each names a session that is held.
	std::vector<SessionDatagram> takeDatagrams();
	// Take out, of the datagrams that wait for takeDatagrams, those that p_take says it has served. Unlike
	// takeDatagrams it may be called while the datagrams of an earlier call are being served.
	void serveDatagrams(std::function<bool(uint64_t p_session, const uint8_t* p_bytes, size_t p_count)> const& p_take);

	// A cube's state, to every session that is up.
	void publishPacket(EntityPacket const& p_packet, uint64_t p_nowUs);
	// A reply, to one session.
	void sendTo(SpaceSession& p_session, const uint8_t* p_bytes, size_t p_count, uint64_t p_nowUs);
	// The answer to a request, the way it came: on the stream with its number, where it can not be lost, or as a
	// datagram.
	void answer(SpaceSession& p_session,
	            const uint8_t (&p_reply)[WIRE_REPLY_BYTES],
	            std::optional<uint32_t> p_request,
	            uint64_t p_nowUs);
	// End a session: its peer is told on the wire now, and reapClosed frees it.
	void endSession(uint64_t p_session, uint64_t p_nowUs);
	// An island's heartbeat, to every session that is up, when one is due: none since the island came up
	// (r_sentUs 0) or the last ISLAND_HEARTBEAT_PERIOD_US ago. Call it after the frames of each tick the
	// island commits, so a node that stops stepping it stops beating. True when the heartbeat went.
	bool beatIsland(IslandHeartbeat const& p_heartbeat, uint64_t& r_sentUs, uint64_t p_nowUs);
	// Put every datagram the sessions have ready on the wire, timers included. In pull mode, tell the host.
	void flush(uint64_t p_nowUs);
	// Pull mode: the next packet of the sessions, taken in turn, into r_out: its length, or 0 when none has one.
	size_t prepare(uint64_t p_nowUs, uint8_t* r_out, size_t p_capacity, uint32_t* r_toIp, uint16_t* r_toPort);

	// What became of a datagram that the session sent, by its bytes. Called inside receive, flush and prepare, so it
	// may not free a session.
	std::function<void(uint64_t p_session, const uint8_t* p_bytes, size_t p_count, bool p_arrived)> fate;

	// How many packets one flush takes from a session. What is left waits for the next, so this must be more than a
	// turn makes: a control sets it lower.
	int packetsAFlush = 1024;
	bool bundling = true; // off: a packet carries one datagram, for the control of a proof. For the sessions made after

	// Microseconds until the earliest session timer, at most p_capUs.
	uint64_t untilNextWakeUs(uint64_t p_nowUs, uint64_t p_capUs);

	size_t size() const { return sessions.size(); }
	bool empty() const { return sessions.empty(); }
	std::map<uint64_t, SpaceSession>::iterator begin() { return sessions.begin(); }
	std::map<uint64_t, SpaceSession>::iterator end() { return sessions.end(); }
	std::map<uint64_t, SpaceSession>::iterator find(uint64_t p_session) { return sessions.find(p_session); }

private:
	struct Arrival {
		uint64_t sessionKey = 0;
		std::vector<uint8_t> bytes;
		std::optional<uint32_t> request = std::nullopt;
	};

	// fz's receiver: every datagram the session in receive() takes, appended in arrival order.
	static void collectDatagram(void* p_feed, const uint8_t* p_bytes, size_t p_count);
	static void hearStream(void* p_session, uint64_t p_stream, const uint8_t* p_bytes, size_t p_count, int p_ended);
	static void hearFate(void* p_session, const uint8_t* p_bytes, size_t p_count, int p_arrived);
	// An entity's state, into the outbox of every session that is up.
	void publishState(SessionOutbox::Entity const& p_entity, const uint8_t* p_bytes, size_t p_count, uint64_t p_nowUs);
	// The session's outbox has a datagram for its connection.
	static void offer(SpaceSession& p_session, uint64_t p_nowUs);
	// fz's source: the next datagram of the session's outbox, as its connection sends.
	static size_t pullDatagram(void* p_session, uint64_t p_nowUs, uint8_t* r_out, size_t p_capacity, int* r_more);
	void flushSession(SpaceSession& p_session, uint64_t p_nowUs);

	uint32_t localIp = 0;
	uint16_t localPort = 0;
	DatagramSender send;
	DatagramsReady ready;
	uint64_t preparedKey = 0; // the session prepare took a packet from last
	std::map<uint64_t, SpaceSession> sessions; // keyed by the peer's ip:port
	std::vector<Arrival> arrivals;
	std::set<uint64_t> sessionsUp; // the sessions takeSessionsUp has counted
	uint64_t receivingKey = 0; // the session fz_quic_incoming is feeding
};

} // namespace netphys

#endif // FDBSERVER_NETPHYS_NETPHYSFEED_H

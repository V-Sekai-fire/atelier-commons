/*
 * NetphysFeed.cpp — the session table (NetphysFeed.h). Links fz only.
 */
#include "fdbserver/netphys/NetphysFeed.h"

#include "fdbserver/netphys/player_packets.h"

#include <cstring>
#include <utility>

namespace netphys {

namespace {

bool issueLeaf(fz_ca* p_ca,
               const char* p_name,
               int64_t p_now,
               int64_t p_seconds,
               char* r_certificate,
               size_t p_certificateCapacity,
               char* r_key,
               size_t p_keyCapacity) {
	char request[8192];
	fz_key* key = fz_key_new();
	if (key == nullptr) {
		return false;
	}
	bool issued = fz_key_csr_pem(key, p_name, request, sizeof request) >= 0 &&
	              fz_key_pem(key, r_key, p_keyCapacity) >= 0 &&
	              fz_ca_issue(p_ca, request, p_name, p_now - 60, p_seconds, r_certificate, p_certificateCapacity) >= 0;
	fz_key_free(key);
	return issued;
}

} // namespace

bool issueSessionLeaves(fz_ca* p_ca, int64_t p_now, int64_t p_seconds, SessionLeaves& r_leaves) {
	return fz_ca_root_pem(p_ca, r_leaves.root, sizeof r_leaves.root) >= 0 &&
	       issueLeaf(p_ca,
	                 SESSION_SERVER_NAME,
	                 p_now,
	                 p_seconds,
	                 r_leaves.serverCertificate,
	                 sizeof r_leaves.serverCertificate,
	                 r_leaves.serverKey,
	                 sizeof r_leaves.serverKey) &&
	       issueLeaf(p_ca,
	                 SESSION_CLIENT_NAME,
	                 p_now,
	                 p_seconds,
	                 r_leaves.clientCertificate,
	                 sizeof r_leaves.clientCertificate,
	                 r_leaves.clientKey,
	                 sizeof r_leaves.clientKey);
}

SpaceFeed::SpaceFeed(uint32_t p_localIp, uint16_t p_localPort, DatagramSender p_send)
  : localIp(p_localIp), localPort(p_localPort), send(std::move(p_send)) {}

SpaceFeed::SpaceFeed(uint32_t p_localIp, uint16_t p_localPort, DatagramsReady p_ready)
  : localIp(p_localIp), localPort(p_localPort), ready(std::move(p_ready)) {}

SpaceFeed::~SpaceFeed() {
	for (std::pair<const uint64_t, SpaceSession>& entry : sessions) {
		fz_quic_free(entry.second.quic);
	}
}

bool SpaceFeed::receive(const uint8_t* p_bytes,
                        size_t p_count,
                        uint32_t p_fromIp,
                        uint16_t p_fromPort,
                        SessionCredentials const& p_credentials,
                        uint64_t p_nowUs) {
	uint64_t key = ((uint64_t)p_fromIp << 16) | p_fromPort;
	auto found = sessions.find(key);
	bool created = false;
	if (found == sessions.end()) {
		SpaceSession session;
		session.ip = p_fromIp;
		session.port = p_fromPort;
		session.quic =
		    fz_quic_new(1, p_credentials.certificatePem, p_credentials.keyPem, p_credentials.rootPem, p_nowUs);
		if (session.quic == nullptr) {
			return false;
		}
		fz_quic_set_require_client_cert(session.quic, p_credentials.requireClientCertificate ? 1 : 0);
		fz_quic_set_bundling(session.quic, bundling ? 1 : 0);
		fz_quic_set_datagram_receiver(session.quic, &SpaceFeed::collectDatagram, this);
		fz_quic_set_idle_time(session.quic, SESSION_IDLE_MS);
		session.feed = this;
		session.key = key;
		found = sessions.emplace(key, session).first;
		fz_quic_set_datagram_fate(found->second.quic, &SpaceFeed::hearFate, &found->second);
		fz_quic_set_stream_receiver(found->second.quic, &SpaceFeed::hearStream, &found->second);
		fz_quic_set_datagram_source(found->second.quic, &SpaceFeed::pullDatagram, &found->second);
		created = true;
	}
	receivingKey = key;
	fz_quic_incoming(found->second.quic, p_bytes, p_count, p_fromIp, p_fromPort, localIp, localPort, p_nowUs);
	return created;
}

size_t SpaceFeed::reapClosed() {
	size_t freed = 0;
	for (auto entry = sessions.begin(); entry != sessions.end();) {
		if (fz_quic_state(entry->second.quic) == FZ_QUIC_CLOSED) {
			fz_quic_free(entry->second.quic);
			sessionsUp.erase(entry->first);
			entry = sessions.erase(entry);
			freed++;
		} else {
			++entry;
		}
	}
	return freed;
}

size_t SpaceFeed::takeSessionsUp() {
	size_t cameUp = 0;
	for (std::pair<const uint64_t, SpaceSession>& entry : sessions) {
		if (fz_quic_session(entry.second.quic) == FZ_WT_UP && sessionsUp.insert(entry.first).second) {
			cameUp++;
		}
	}
	return cameUp;
}

void SpaceFeed::collectDatagram(void* p_feed, const uint8_t* p_bytes, size_t p_count) {
	SpaceFeed* feed = static_cast<SpaceFeed*>(p_feed);
	feed->arrivals.push_back(Arrival{ feed->receivingKey, std::vector<uint8_t>(p_bytes, p_bytes + p_count) });
}

// A client has one stream. A second one, and a message of a length that nobody sends, end the stream they came on.
void SpaceFeed::hearStream(void* p_session, uint64_t p_stream, const uint8_t* p_bytes, size_t p_count, int p_ended) {
	SpaceSession& session = *static_cast<SpaceSession*>(p_session);
	if (session.stream == UINT64_MAX) {
		session.stream = p_stream;
	}
	if (session.stream != p_stream) {
		if (p_ended == 0) {
			fz_quic_end_stream(session.quic, p_stream);
		}
		return;
	}
	session.coming.insert(session.coming.end(), p_bytes, p_bytes + p_count);
	size_t at = 0;
	while (session.coming.size() - at >= 2) {
		size_t length = (size_t)session.coming[at] << 8 | session.coming[at + 1];
		if (length != (size_t)ENTITY_PACKET_BYTES && length != STREAM_REQUEST_BYTES) {
			fz_quic_end_stream(session.quic, p_stream);
			p_ended = 1;
			break;
		}
		if (session.coming.size() - at - 2 < length) {
			break;
		}
		const uint8_t* message = session.coming.data() + at + 2;
		if (length ==
		    STREAM_REQUEST_BYTES) { // the other is a HELLO, which asks nothing of a host without zones to give
			const uint8_t* number = message + WIRE_REQUEST_BYTES;
			session.feed->arrivals.push_back(Arrival{ session.key,
			                                          std::vector<uint8_t>(message, message + WIRE_REQUEST_BYTES),
			                                          (uint32_t)number[0] << 24 | (uint32_t)number[1] << 16 |
			                                              (uint32_t)number[2] << 8 | number[3] });
		}
		at += 2 + length;
	}
	session.coming.erase(session.coming.begin(), session.coming.begin() + (std::ptrdiff_t)at);
	if (p_ended != 0) {
		session.stream = UINT64_MAX;
		session.coming.clear();
	}
}

void SpaceFeed::hearFate(void* p_session, const uint8_t* p_bytes, size_t p_count, int p_arrived) {
	SpaceSession const& session = *static_cast<SpaceSession*>(p_session);
	if (session.feed->fate) {
		session.feed->fate(session.key, p_bytes, p_count, p_arrived != 0);
	}
}

std::vector<SessionDatagram> SpaceFeed::takeDatagrams() {
	std::vector<SessionDatagram> datagrams;
	datagrams.reserve(arrivals.size());
	for (Arrival& arrival : arrivals) {
		auto found = sessions.find(arrival.sessionKey);
		if (found != sessions.end() && fz_quic_session(found->second.quic) == FZ_WT_UP) {
			datagrams.push_back(SessionDatagram{ &found->second, std::move(arrival.bytes), arrival.request });
		}
	}
	arrivals.clear();
	return datagrams;
}

void SpaceFeed::serveDatagrams(std::function<bool(uint64_t, const uint8_t*, size_t)> const& p_take) {
	std::erase_if(arrivals, [&](Arrival const& p_arrival) {
		std::map<uint64_t, SpaceSession>::const_iterator found = sessions.find(p_arrival.sessionKey);
		return found != sessions.end() && fz_quic_session(found->second.quic) == FZ_WT_UP &&
		       p_take(p_arrival.sessionKey, p_arrival.bytes.data(), p_arrival.bytes.size());
	});
}

void SessionOutbox::putState(Entity const& p_entity,
                             const uint8_t* p_bytes,
                             size_t p_count,
                             SendRank p_rank,
                             uint64_t p_nowUs) {
	if (p_count > (size_t)ENTITY_PACKET_BYTES) {
		return; // no state is longer
	}
	bool avatar = p_entity.kind == player::CLASS_AVATAR;
	avatars.put += avatar ? 1 : 0;
	std::pair<std::map<Entity, PendingState>::iterator, bool> found = states.try_emplace(p_entity);
	PendingState& pending = found.first->second;
	if (found.second) {
		pending.sinceUs = p_nowUs;
	} else {
		avatars.replaced += avatar ? 1 : 0;
	}
	if (found.second || pending.rank != p_rank) {
		pending.rank = p_rank;
		pending.number = ++places;
		order[(size_t)p_rank].push_back(Place{ p_entity, pending.number, pending.sinceUs });
	}
	pending.count = (uint8_t)p_count;
	std::memcpy(pending.bytes.data(), p_bytes, p_count);
}

size_t SessionOutbox::nextRank(uint64_t p_nowUs) {
	size_t next = SEND_RANKS;
	size_t impatient = SEND_RANKS;
	double longest = 1;
	for (size_t rank = 0; rank < SEND_RANKS; rank++) {
		std::deque<Place>& waiting = order[rank];
		while (!waiting.empty()) {
			std::map<Entity, PendingState>::const_iterator state = states.find(waiting.front().entity);
			if (state != states.end() && state->second.number == waiting.front().number) {
				break;
			}
			waiting.pop_front();
		}
		if (waiting.empty()) {
			continue;
		}
		next = std::min(next, rank);
		bool person = rank == (size_t)SendRank::person_near || rank == (size_t)SendRank::person ||
		              rank == (size_t)SendRank::person_far;
		if (PATIENCE_US[rank] != 0 && (person || sincePatience >= PATIENCE_SHARE) &&
		    p_nowUs > waiting.front().sinceUs) {
			double waited = (double)(p_nowUs - waiting.front().sinceUs) / (double)PATIENCE_US[rank];
			if (waited >= longest) {
				longest = waited;
				impatient = rank;
			}
		}
	}
	bool outOfTurn = next != 0 && impatient != SEND_RANKS && impatient != next;
	sincePatience = outOfTurn ? 1 : sincePatience + 1;
	return outOfTurn ? impatient : next;
}

void SessionOutbox::putReply(const uint8_t* p_bytes, size_t p_count, uint64_t p_nowUs) {
	replies.push_back(PendingReply{ p_nowUs, std::vector<uint8_t>(p_bytes, p_bytes + p_count) });
}

size_t SessionOutbox::take(uint8_t* r_out, size_t p_capacity, uint64_t p_nowUs) {
	while (!replies.empty() && p_nowUs - replies.front().queuedUs >= REPLY_LIFETIME_US) {
		replies.pop_front();
	}
	bool reply = !replies.empty();
	if (!reply && states.empty()) {
		return 0;
	}
	if (reply) {
		std::vector<uint8_t> const& next = replies.front().bytes;
		size_t count = next.size();
		if (count > p_capacity) {
			return 0;
		}
		std::memcpy(r_out, next.data(), count);
		replies.pop_front();
		return count;
	}
	std::deque<Place>& waiting = order[nextRank(p_nowUs)];
	std::map<Entity, PendingState>::iterator state = states.find(waiting.front().entity);
	size_t count = state->second.count;
	if (count > p_capacity) {
		return 0;
	}
	std::memcpy(r_out, state->second.bytes.data(), count);
	avatars.taken += state->first.kind == player::CLASS_AVATAR ? 1 : 0;
	states.erase(state);
	waiting.pop_front();
	return count;
}

void SpaceFeed::publishState(SessionOutbox::Entity const& p_entity,
                             const uint8_t* p_bytes,
                             size_t p_count,
                             uint64_t p_nowUs) {
	for (std::pair<const uint64_t, SpaceSession>& entry : sessions) {
		if (fz_quic_session(entry.second.quic) == FZ_WT_UP) {
			entry.second.outbox.putState(p_entity, p_bytes, p_count);
			offer(entry.second, p_nowUs);
		}
	}
	flush(p_nowUs);
}

void SpaceFeed::publishPacket(EntityPacket const& p_packet, uint64_t p_nowUs) {
	uint8_t bytes[ENTITY_PACKET_BYTES];
	encodeEntityPacket(p_packet, bytes);
	publishState(SessionOutbox::Entity{ p_packet.classOwner >> 24, p_packet.subIndex, p_packet.gid },
	             bytes,
	             ENTITY_PACKET_BYTES,
	             p_nowUs);
}

bool SpaceFeed::beatIsland(IslandHeartbeat const& p_heartbeat, uint64_t& r_sentUs, uint64_t p_nowUs) {
	if (r_sentUs != 0 && p_nowUs - r_sentUs < ISLAND_HEARTBEAT_PERIOD_US) {
		return false; // a later tick's heartbeat, which is newer, goes instead
	}
	uint8_t bytes[ENTITY_PACKET_BYTES];
	encodeIslandHeartbeat(p_heartbeat, bytes);
	publishState(SessionOutbox::Entity{ CLASS_COMMAND, p_heartbeat.zone, 0 }, bytes, ENTITY_PACKET_BYTES, p_nowUs);
	r_sentUs = p_nowUs;
	return true;
}

void SpaceFeed::sendTo(SpaceSession& p_session, const uint8_t* p_bytes, size_t p_count, uint64_t p_nowUs) {
	p_session.outbox.putReply(p_bytes, p_count, p_nowUs);
	offer(p_session, p_nowUs);
	flushSession(p_session, p_nowUs);
}

void SpaceFeed::answer(SpaceSession& p_session,
                       const uint8_t (&p_reply)[WIRE_REPLY_BYTES],
                       std::optional<uint32_t> p_request,
                       uint64_t p_nowUs) {
	if (!p_request.has_value()) {
		sendTo(p_session, p_reply, sizeof p_reply, p_nowUs);
		return;
	}
	if (p_session.stream == UINT64_MAX) {
		return; // the client gave the stream up, and waits for nothing on it
	}
	uint8_t message[2 + STREAM_ANSWER_BYTES] = { 0, STREAM_ANSWER_BYTES };
	std::copy(p_reply, p_reply + sizeof p_reply, message + 2);
	for (size_t index = 0; index < 4; index++) {
		message[2 + WIRE_REPLY_BYTES + index] = (uint8_t)(*p_request >> (24 - 8 * index));
	}
	fz_quic_send_on_stream(p_session.quic, p_session.stream, message, sizeof message);
	flushSession(p_session, p_nowUs);
}

void SpaceFeed::endSession(uint64_t p_session, uint64_t p_nowUs) {
	std::map<uint64_t, SpaceSession>::iterator found = sessions.find(p_session);
	if (found != sessions.end()) {
		fz_quic_close(found->second.quic);
		flushSession(found->second, p_nowUs);
	}
}

void SpaceFeed::offer(SpaceSession& p_session, uint64_t /*p_nowUs*/) {
	fz_quic_datagram_ready(p_session.quic);
}

size_t SpaceFeed::pullDatagram(void* p_session, uint64_t p_nowUs, uint8_t* r_out, size_t p_capacity, int* r_more) {
	SessionOutbox& outbox = static_cast<SpaceSession*>(p_session)->outbox;
	size_t count = outbox.take(r_out, p_capacity, p_nowUs);
	*r_more = outbox.empty() ? 0 : 1;
	return count;
}

void SpaceFeed::flush(uint64_t p_nowUs) {
	for (std::pair<const uint64_t, SpaceSession>& entry : sessions) {
		flushSession(entry.second, p_nowUs);
	}
}

void SpaceFeed::flushSession(SpaceSession& p_session, uint64_t p_nowUs) {
	if (!send) {
		ready();
		return;
	}
	uint8_t buffer[2048];
	for (int round = 0; round < packetsAFlush; round++) {
		size_t count = 0;
		uint32_t toIp = 0;
		uint16_t toPort = 0;
		fz_quic_prepare(p_session.quic, p_nowUs, buffer, sizeof buffer, &count, &toIp, &toPort);
		if (count == 0) {
			break;
		}
		send(toIp, toPort, buffer, count);
	}
}

size_t SpaceFeed::prepare(uint64_t p_nowUs, uint8_t* r_out, size_t p_capacity, uint32_t* r_toIp, uint16_t* r_toPort) {
	// By key, not by iterator: reapClosed may have erased the session taken last.
	auto entry = sessions.upper_bound(preparedKey);
	for (size_t tried = 0; tried < sessions.size(); tried++, ++entry) {
		if (entry == sessions.end()) {
			entry = sessions.begin();
		}
		size_t count = 0;
		fz_quic_prepare(entry->second.quic, p_nowUs, r_out, p_capacity, &count, r_toIp, r_toPort);
		if (count != 0) {
			preparedKey = entry->first;
			return count;
		}
	}
	return 0;
}

uint64_t SpaceFeed::untilNextWakeUs(uint64_t p_nowUs, uint64_t p_capUs) {
	uint64_t waitUs = p_capUs;
	for (std::pair<const uint64_t, SpaceSession>& entry : sessions) {
		uint64_t wakeUs = fz_quic_next_wake(entry.second.quic, p_nowUs);
		if (wakeUs > p_nowUs && wakeUs - p_nowUs < waitUs) {
			waitUs = wakeUs - p_nowUs;
		}
	}
	return waitUs;
}

} // namespace netphys

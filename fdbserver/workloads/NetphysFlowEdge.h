/*
 * NetphysFlowEdge.h — the space's UDP edge on Flow's network: the socket, the send actor, and the SpaceFeed that
 * fills it. netphysd_flow, its edge gate (NetphysFlowEdgeProof.cpp) and the recruited island authority share it.
 *
 * SPDX-License-Identifier: Apache-2.0
 */
#pragma once

#include "flow/IUDPSocket.h"
#include "flow/flow.h"
#include "flow/genericactors.h"

#include "fdbserver/netphys/NetphysFeed.h"

#include <array>
#include <cstdint>
#include <map>
#include <memory>
#include <utility>
#include <vector>

namespace netphys_flow {

// fz names a peer by an IPv4 address and a port. A peer whose address is wider gets an address from 240.0.0.0/4,
// which is never routed, and the table remembers which address it stands for. A peer whose address is more than
// its IPv4 address and port say (the simulator marks an address public) is remembered as it was received, so
// that a packet goes back to exactly where one came from. An entry is never dropped: the simulator's clusters
// are the only ones with such peers today.
struct PeerNames {
	static constexpr uint32_t FIRST_NAME = 0xf0000000u;
	std::map<IPAddress, uint32_t> name_of;
	std::vector<IPAddress> address_of;
	std::map<std::pair<uint32_t, uint16_t>, NetworkAddress> received_as;

	uint32_t name(NetworkAddress const& p_sender) {
		uint32_t named = 0;
		if (p_sender.ip.isV4()) {
			named = p_sender.ip.toV4();
		} else {
			std::map<IPAddress, uint32_t>::iterator found = name_of.find(p_sender.ip);
			if (found != name_of.end()) {
				named = found->second;
			} else {
				named = FIRST_NAME + (uint32_t)address_of.size();
				address_of.push_back(p_sender.ip);
				name_of.emplace(p_sender.ip, named);
			}
		}
		if (p_sender != NetworkAddress(named, p_sender.port)) {
			received_as[{ named, p_sender.port }] = p_sender;
		}
		return named;
	}
	NetworkAddress address(uint32_t p_ip, uint16_t p_port) const {
		std::map<std::pair<uint32_t, uint16_t>, NetworkAddress>::const_iterator found =
		    received_as.find({ p_ip, p_port });
		if (found != received_as.end()) {
			return found->second;
		}
		return NetworkAddress(p_ip, p_port);
	}
};

inline uint64_t nowUs() {
	return (uint64_t)(now() * 1e6);
}

// The space's UDP edge. Net2 gives asio the caller's buffer and asio writes or reads it later, so the edge owns
// both: the receive buffer, and the one outgoing packet, until its send completes. The socket closes before the
// edge is freed, after which asio touches neither.
//
// No queue sits between the feed and the socket. One send is in flight at a time, and the next packet is sealed
// only when it completes, from what the sessions' outboxes hold then: a cube's newest state (latest-wins by zone
// and gid), replies first, and no reply older than the client's reply timeout (REPLY_LIFETIME_US).
struct UdpEdge : ReferenceCounted<UdpEdge> {
	Reference<IUDPSocket> socket;
	std::array<uint8_t, 2048> receiveBuffer{};
	std::array<uint8_t, 2048> sendBuffer{};
	AsyncTrigger sendWanted;
	PeerNames peer_names;
};

// The space's SpaceFeed, in pull mode: the edge's send loop takes its packets.
inline std::unique_ptr<netphys::SpaceFeed> openSpaceFeed(Reference<UdpEdge> p_edge,
                                                         uint32_t p_localIp,
                                                         uint16_t p_localPort) {
	return std::make_unique<netphys::SpaceFeed>(
	    p_localIp, p_localPort, netphys::DatagramsReady([p_edge]() { p_edge->sendWanted.trigger(); }));
}

inline Future<Void> sendLoop(Reference<UdpEdge> p_edge, netphys::SpaceFeed* p_feed) {
	for (;;) {
		uint32_t toIp = 0;
		uint16_t toPort = 0;
		size_t count = p_feed->prepare(nowUs(), p_edge->sendBuffer.data(), p_edge->sendBuffer.size(), &toIp, &toPort);
		if (count == 0) {
			co_await p_edge->sendWanted.onTrigger();
			continue;
		}
		try {
			// A full kernel send buffer drops the packet; QUIC sends its frames again.
			co_await p_edge->socket->sendTo(
			    p_edge->sendBuffer.data(), p_edge->sendBuffer.data() + count, p_edge->peer_names.address(toIp, toPort));
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
		}
	}
}

} // namespace netphys_flow

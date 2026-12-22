/*
 * datagram_carrier.h
 *
 * This source file is part of the FoundationDB open source project
 *
 * Copyright 2013-2026 Apple Inc. and the FoundationDB project authors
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

// The unreliable WebTransport carrier's end, the same object at the client and at the server: Engine.IO
// packets in and out on one side, datagrams of bounded size on the other. It numbers what it sends, cuts it
// into fragments and joins what arrives (datagram_fragment.h). It sends nothing twice and knows nothing of
// what a packet means: surviving loss is the session's and the client's work (session.h,
// socket_io_client.h).
#ifndef FDBSERVER_SPATIAL_FABRIC_DATAGRAM_CARRIER_H
#define FDBSERVER_SPATIAL_FABRIC_DATAGRAM_CARRIER_H

#include "fdbserver/spatial_fabric/datagram_fragment.h"

#include <cstdint>
#include <string>
#include <string_view>
#include <vector>

namespace spatial_fabric {

class DatagramEnd {
public:
	DatagramEnd(size_t maximum_datagram, size_t maximum_message, double timeout_seconds)
	  : maximum_datagram(maximum_datagram), reassembler(maximum_message, 64, timeout_seconds) {}

	// The datagrams that carry one packet. None when the packet cannot be carried.
	std::vector<std::string> wrap(std::string_view packet) {
		if (plant_no_fragments && packet.size() + DATAGRAM_FRAGMENT_HEADER > maximum_datagram) {
			return std::vector<std::string>();
		}
		return split_into_datagrams(next_number++, packet, maximum_datagram);
	}

	// True, with the packet, when this datagram completes one.
	bool unwrap(std::string_view datagram, double now, std::string& packet) {
		return reassembler.add(datagram, now, packet);
	}

	// A gate's planted defect: a packet larger than one datagram is not sent at all.
	bool plant_no_fragments = false;

private:
	size_t maximum_datagram;
	uint16_t next_number = 0;
	DatagramReassembler reassembler;
};

} // namespace spatial_fabric

#endif

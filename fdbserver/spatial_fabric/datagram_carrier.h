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
// into fragments and joins what arrives (datagram_fragment.h). It sends nothing twice: surviving loss is the
// session's and the client's work (session.h, socket_io_client.h). The one thing it knows of a packet is
// whether it is an answer, because an answer sent again must go out under the number it first had.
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
		// An answer sent again is the same message, and goes out under the number it had: the pieces of the
		// repeat then add to the pieces the other end already holds, and an end that has the whole answer
		// drops the repeat. Only answers are treated so. A request sent again must reach the session, which
		// is what answers it again, and a ping is a new ping each time.
		bool is_answer =
		    packet.size() > 2 && packet[0] == '4' && packet[1] == '3' && packet[2] >= '0' && packet[2] <= '9';
		if (is_answer) {
			for (const SentAnswer& sent : answers) {
				if (sent.packet == packet) {
					return split_into_datagrams(sent.number, packet, maximum_datagram);
				}
			}
			if (answers.size() < ANSWERS_KEPT) {
				answers.push_back(SentAnswer{ std::string(packet), next_number });
			} else {
				answers[answers_next] = SentAnswer{ std::string(packet), next_number };
				answers_next = (answers_next + 1) % ANSWERS_KEPT;
			}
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
	struct SentAnswer {
		std::string packet;
		uint16_t number;
	};
	// As many as the session keeps to answer again with (SessionOptions::replay_capacity's default).
	static constexpr size_t ANSWERS_KEPT = 64;

	size_t maximum_datagram;
	uint16_t next_number = 0;
	std::vector<SentAnswer> answers;
	size_t answers_next = 0;
	DatagramReassembler reassembler;
};

} // namespace spatial_fabric

#endif

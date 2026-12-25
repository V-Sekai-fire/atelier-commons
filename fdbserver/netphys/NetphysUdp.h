/*
 * NetphysUdp.h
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

// The kernel's part in what a UDP host loses: its buffers, the packets it refuses, and those it drops unseen.
#ifndef FDBSERVER_NETPHYS_NETPHYSUDP_H
#define FDBSERVER_NETPHYS_NETPHYSUDP_H

#include "fdbserver/netphys/NetphysHost.h"

#ifdef __linux__
#include <linux/sock_diag.h>
#endif

#include <cstddef>
#include <cstdint>
#include <deque>
#include <optional>
#include <vector>

namespace netphys {

// While the guest steps nobody reads the socket. Two dozen people send some thousand packets in that time, and the
// kernel counts a small one as 768 bytes.
inline constexpr int UDP_BUFFER_BYTES = 8 << 20;

// Asks for a buffer each way, and returns what the kernel granted: at most rmem_max and wmem_max, counted twice.
inline int widen_socket_buffer(int p_socket, int p_option, int p_bytes) {
	int granted = 0;
	socklen_t length = sizeof granted;
	if (p_bytes > 0) {
		setsockopt(p_socket, SOL_SOCKET, p_option, (char const*)&p_bytes, sizeof p_bytes);
	}
	getsockopt(p_socket, SOL_SOCKET, p_option, (char*)&granted, &length);
	return granted;
}

// How many packets the kernel has dropped because the socket's buffer was full, or nothing where it doesn't say.
inline std::optional<uint32_t> socket_drops(int p_socket) {
#if defined(__linux__) && defined(SO_MEMINFO)
	uint32_t memory[SK_MEMINFO_VARS] = {};
	socklen_t length = sizeof memory;
	if (getsockopt(p_socket, SOL_SOCKET, SO_MEMINFO, memory, &length) == 0 &&
	    length > SK_MEMINFO_DROPS * sizeof(uint32_t)) {
		return memory[SK_MEMINFO_DROPS];
	}
#endif
	(void)p_socket;
	return std::nullopt;
}

// The packets that the kernel would not take yet, in their order. A QUIC packet that is thrown away here counts as lost
// on the way, and halves its session's window.
class RefusedPackets {
public:
	static constexpr size_t PACKETS_MOST = 8192;

	struct Packet {
		uint32_t ip = 0;
		uint16_t port = 0;
		std::vector<uint8_t> bytes;
	};

	uint64_t refused = 0;
	uint64_t thrown_away = 0; // too many waited

	// p_send(ip, port, bytes, count) says whether the kernel took the packet. A packet goes behind those that wait.
	template <class Send>
	void send(uint32_t p_ip, uint16_t p_port, const uint8_t* p_bytes, size_t p_count, Send const& p_send) {
		if (send_waiting(p_send) && p_send(p_ip, p_port, p_bytes, p_count)) {
			return;
		}
		refused++;
		if (waiting.size() >= PACKETS_MOST) {
			thrown_away++;
			return;
		}
		waiting.push_back(Packet{ p_ip, p_port, std::vector<uint8_t>(p_bytes, p_bytes + p_count) });
	}

	// Whether none waits any more.
	template <class Send>
	bool send_waiting(Send const& p_send) {
		while (!waiting.empty()) {
			Packet const& next = waiting.front();
			if (!p_send(next.ip, next.port, next.bytes.data(), next.bytes.size())) {
				return false;
			}
			waiting.pop_front();
		}
		return true;
	}

	bool empty() const { return waiting.empty(); }

private:
	std::deque<Packet> waiting;
};

} // namespace netphys

#endif

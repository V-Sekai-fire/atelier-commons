/*
 * datagram_fragment.h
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

// One Engine.IO packet carried over unreliable datagrams of bounded size.
//
// Each datagram is a six-byte header and a piece of the packet, all big-endian:
//
//   u16 message number   wraps; names the packet the piece belongs to
//   u16 fragment index   0 .. count-1
//   u16 fragment count   1 .. 65535, the same in every piece of one message
//
// Nothing is retransmitted here. A message that gains no piece for its whole time is dropped, and the layer
// above repeats what it still needs (see session.h). A repeat sent under the same message number adds to
// the pieces already held, so a large message gets through a lossy carrier over several repeats. A datagram that
// arrives twice must not deliver its message twice, so the numbers of the messages last delivered are remembered.
#ifndef FDBSERVER_SPATIAL_FABRIC_DATAGRAM_FRAGMENT_H
#define FDBSERVER_SPATIAL_FABRIC_DATAGRAM_FRAGMENT_H

#include <cstdint>
#include <string>
#include <string_view>
#include <vector>

namespace spatial_fabric {

constexpr size_t DATAGRAM_FRAGMENT_HEADER = 6;

// Splits `message` into datagrams of at most `maximum_datagram` bytes. Returns no datagrams when the
// message needs more than 65535 pieces or `maximum_datagram` leaves no room for payload.
inline std::vector<std::string> split_into_datagrams(uint16_t message_number,
                                                     std::string_view message,
                                                     size_t maximum_datagram) {
	std::vector<std::string> datagrams;
	if (maximum_datagram <= DATAGRAM_FRAGMENT_HEADER) {
		return datagrams;
	}
	size_t piece = maximum_datagram - DATAGRAM_FRAGMENT_HEADER;
	size_t count = message.empty() ? 1 : (message.size() + piece - 1) / piece;
	if (count > 65535) {
		return datagrams;
	}
	datagrams.reserve(count);
	for (size_t index = 0; index < count; index++) {
		std::string datagram;
		datagram.reserve(maximum_datagram);
		datagram += static_cast<char>(message_number >> 8);
		datagram += static_cast<char>(message_number & 0xFF);
		datagram += static_cast<char>(index >> 8);
		datagram += static_cast<char>(index & 0xFF);
		datagram += static_cast<char>(count >> 8);
		datagram += static_cast<char>(count & 0xFF);
		datagram.append(message.substr(index * piece, piece));
		datagrams.push_back(std::move(datagram));
	}
	return datagrams;
}

class DatagramReassembler {
public:
	// `maximum_message` bounds one reassembled packet; `maximum_pending` bounds how many may be partly
	// held; `timeout_seconds` is how long a partly held one waits for its missing pieces.
	DatagramReassembler(size_t maximum_message, size_t maximum_pending, double timeout_seconds)
	  : maximum_message(maximum_message), maximum_pending(maximum_pending), timeout_seconds(timeout_seconds) {}

	// Returns true and fills `message` when this datagram completes one. A malformed, duplicate or
	// over-limit datagram is dropped without a word: on this carrier that is what loss looks like.
	bool add(std::string_view datagram, double now, std::string& message) {
		expire(now);
		if (datagram.size() < DATAGRAM_FRAGMENT_HEADER) {
			return false;
		}
		uint16_t number = read_u16(datagram, 0);
		uint16_t index = read_u16(datagram, 2);
		uint16_t count = read_u16(datagram, 4);
		std::string_view piece = datagram.substr(DATAGRAM_FRAGMENT_HEADER);
		if (count == 0 || index >= count || was_delivered(number)) {
			return false;
		}
		if (count == 1) {
			if (piece.size() > maximum_message) {
				return false;
			}
			message = std::string(piece);
			remember_delivered(number);
			return true;
		}
		Pending* entry = find_pending(number);
		if (entry == nullptr) {
			// The count alone bounds the memory an entry can claim before any byte of it is checked.
			if (pending.size() >= maximum_pending || static_cast<size_t>(count) > maximum_message) {
				return false;
			}
			Pending fresh;
			fresh.number = number;
			fresh.deadline = now + timeout_seconds;
			fresh.pieces.resize(count);
			fresh.present.assign(count, false);
			pending.push_back(std::move(fresh));
			entry = &pending.back();
		}
		if (entry->pieces.size() != count || entry->present[index]) {
			return false;
		}
		if (entry->size + piece.size() > maximum_message) {
			erase_pending(number);
			return false;
		}
		entry->pieces[index] = std::string(piece);
		entry->present[index] = true;
		// A message that is still gaining pieces is still arriving: its time runs from the last one. A sender
		// that repeats a message under the same number fills in what was lost, however many repeats it takes.
		entry->deadline = now + timeout_seconds;
		entry->size += piece.size();
		entry->held++;
		if (entry->held < count) {
			return false;
		}
		message.clear();
		message.reserve(entry->size);
		for (const std::string& part : entry->pieces) {
			message += part;
		}
		erase_pending(number);
		remember_delivered(number);
		return true;
	}

	size_t pending_count() const { return pending.size(); }

private:
	struct Pending {
		uint16_t number = 0;
		double deadline = 0;
		size_t size = 0;
		size_t held = 0;
		std::vector<std::string> pieces;
		std::vector<bool> present;
	};

	static uint16_t read_u16(std::string_view bytes, size_t offset) {
		return static_cast<uint16_t>((static_cast<uint8_t>(bytes[offset]) << 8) |
		                             static_cast<uint8_t>(bytes[offset + 1]));
	}

	Pending* find_pending(uint16_t number) {
		for (Pending& entry : pending) {
			if (entry.number == number) {
				return &entry;
			}
		}
		return nullptr;
	}

	void erase_pending(uint16_t number) {
		for (size_t index = 0; index < pending.size(); index++) {
			if (pending[index].number == number) {
				pending.erase(pending.begin() + static_cast<std::ptrdiff_t>(index));
				return;
			}
		}
	}

	void expire(double now) {
		for (size_t index = 0; index < pending.size();) {
			if (pending[index].deadline <= now) {
				pending.erase(pending.begin() + static_cast<std::ptrdiff_t>(index));
			} else {
				index++;
			}
		}
	}

	bool was_delivered(uint16_t number) const {
		for (uint16_t seen : delivered) {
			if (seen == number) {
				return true;
			}
		}
		return false;
	}

	// A window far shorter than the 65536 numbers before one comes round again, so a number is forgotten
	// long before the sender reuses it.
	void remember_delivered(uint16_t number) {
		if (delivered.size() < DELIVERED_WINDOW) {
			delivered.push_back(number);
			return;
		}
		delivered[delivered_next] = number;
		delivered_next = (delivered_next + 1) % DELIVERED_WINDOW;
	}

	static constexpr size_t DELIVERED_WINDOW = 256;
	size_t maximum_message;
	size_t maximum_pending;
	double timeout_seconds;
	std::vector<Pending> pending;
	std::vector<uint16_t> delivered;
	size_t delivered_next = 0;
};

} // namespace spatial_fabric

#endif

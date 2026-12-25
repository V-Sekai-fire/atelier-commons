/*
 * map_host.h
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

// The host of the map guest: one action, one fresh machine, one transaction.
//
// The map's logic is not here. What an action means is in the guest (guest/map_guest.c), and what the map
// allows is in the rules the guest asks (map_rules.h). The host does four things: turns the action's JSON
// into a flat request the guest can read without a parser, runs the guest on the interpreter
// (fdbserver/netphys/FlowRV.h) under limits, serves its calls against the transaction, and hands back the
// result text. There is one version of it, over a FoundationDB transaction: a role runs it against the
// cluster and a gate runs it against the simulator's cluster, the same code on the same storage.
//
// The guest's calls (a7 names the call; arguments in a0..a4; the answer in a0):
//
//   1 get     (key, key length, out, capacity)        the value's full length, or -1 when absent
//   2 set     (key, key length, value, value length)  0
//   3 clear   (key, key length)                       0
//   4 range   (begin, begin length, end, end length, limit)   rows found, or -1 when the limit was filled: there
//                                                     is then a row at least, and more may follow the last
//   5 query   (pattern, pattern length)               answers found, or -1 when the search was incomplete
//   6 next    (out, capacity)                         the next row's full length, or -1 when none is left
//   8 format  (double bits, out, capacity)            the length of the number's text, as JavaScript writes it
//   9 event   (text, text length)                     0; appends to the map's event log if the run is kept
//  10 number  (text, text length, out)                0 with the double the text writes as eight bytes at out,
//                                                     or -1 when the text is no number a double holds. The
//                                                     guest takes no string for a number, and calls this
//                                                     only in the build planted to
//  11 add, 12 subtract, 13 multiply, 14 divide  (left bits, right bits, out)
//                                                     0 with the nearest double to the result as eight bytes at
//                                                     out, or -1 when it is not finite or the divisor is zero
//  15 square root  (double bits, unused, out)         the same, or -1 for a negative number
//  16 compare (left bits, right bits)                 0 when left is less, 1 when they are equal, 2 when greater
//  17 single  (double bits, out)                      0 with the nearest single, as the double it widens to, or
//                                                     -1 when the number is too large for a single
//  18 single sent  (double bits, out)                 0 with the number a client reads from the stock database's
//                                                     text of that single
//  19 sine, 20 cosine, 21 arcsine  (double bits, out) 0 with the nearest double to the result as eight bytes at
//                                                     out, or -1 where map_trigonometry.h has no answer: a sine
//                                                     or a cosine past four, an arcsine past one
//  22 expect (key, key length, end, end length, limit)   0; the guest is about to get `key`, or, when end length is
//                                                     not 0, to ask for that range with that limit. It is read
//                                                     now, so that the guest does not wait for one read before it
//                                                     asks for the next
//  93 exit   (result length, keep)                   ends the run; the result is in the output buffer, and
//                                                     the run's writes are kept only when keep is not zero
//
// A write is held here until the guest exits cleanly and is laid over every later read of the same run, so
// the guest reads its own writes. On a fault, on an exhausted limit, or on a bad call, nothing the guest
// wrote reaches the transaction and the action fails. The caller commits, and on a conflict runs the whole
// action again on a new machine: a guest is never resumed across a retry.
//
// Every length the guest supplies is checked against a limit before it is used. The interpreter's own
// bounds check adds an address to a length and can wrap.
#ifndef FDBSERVER_SPATIAL_FABRIC_MAP_HOST_H
#define FDBSERVER_SPATIAL_FABRIC_MAP_HOST_H

#include "fdbserver/netphys/FlowRV.h"
#include "fdbserver/netphys/INetphysTxn.h"
#include "fdbserver/netphys/RelEngine.h"
#include "fdbserver/spatial_fabric/canonical_json.h"
#include "fdbserver/spatial_fabric/map_trigonometry.h"
#include "fdbserver/spatial_fabric/object_json.h"
#include "fdbclient/NativeAPI.h"
#include "flow/flow.h"

#include "rapidjson/document.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <map>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace spatial_fabric {

constexpr uint8_t MAP_FIELD_NULL = 0;
constexpr uint8_t MAP_FIELD_NUMBER = 1;
constexpr uint8_t MAP_FIELD_STRING = 2;

struct MapField {
	std::string name;
	uint8_t kind = MAP_FIELD_NULL;
	double number = 0;
	bool is_integer = false;
	int64_t integer = 0;
	std::string text;
};

struct MapRequest {
	std::string action;
	int64_t persona = 0; // 0 is nobody; the session sets it at login
	std::vector<MapField> fields;
};

struct MapLimits {
	uint64_t instructions = 200000000; // an object with 4500 children takes about 95 million to read
	uint64_t calls = 200000;
	uint64_t memory = uint64_t(32) * 1024 * 1024; // above the image: input, output and stack
	uint64_t output = uint64_t(4) * 1024 * 1024;
	uint64_t key = 10000;
	uint64_t value = 90000;
	int range_rows = 10000;
	uint64_t expected = 1000; // reads under way that no call has asked for yet; one more is left to its own call
	int query_fuel = 100000;
	// A gate's planted defects: the run's events are not appended; the run's writes are not applied.
	bool plant_drop_events = false;
	bool plant_drop_writes = false;
	// Another: a single is sent as its own digits, 0.30000001192092896 for the single nearest 0.3.
	bool plant_single_as_stored = false;
	// Another: the sine is given where the cosine is asked for, and the cosine for the sine.
	bool plant_exchanged_sine_cosine = false;
	// Another: the guest's answer comes back cut short, so that it is no JSON; and with the second, the run's writes
	// are applied before that is seen.
	bool plant_cut_answer = false;
	bool plant_apply_unread = false;
	// Seconds each read of a key or a range waits first, as over a slow link to the storage.
	double plant_read_delay = 0;
};

enum class MapFailure { none, bad_guest, fault, out_of_fuel, bad_call, bad_result };

struct MapOutcome {
	MapFailure failure = MapFailure::none;
	std::string result; // the action's answer, JSON text
	uint64_t instructions = 0;
	uint64_t calls = 0;
	uint64_t reads_alone = 0; // reads the guest waited for without having said that it would need them
	std::vector<std::pair<std::string, std::optional<std::string>>> writes; // what was applied, in key order
	std::vector<std::string> events; // what was appended to the event log, in the order the guest made them
};

// What the stock service answers when an action cannot be run at all.
inline const char* MAP_FAILED_RESULT = "{\"nResult\":-1,\"aResultSet\":[]}";

// The action's data, a flat JSON object, as fields. A member that is neither a finite number, a string nor
// null makes the request unusable, which the stock service answers as a failure to compose its call.
inline bool map_request_from_json(std::string_view action,
                                  std::string_view object_json,
                                  int64_t persona,
                                  MapRequest& request,
                                  uint64_t* comparisons = nullptr) {
	request = MapRequest();
	request.action = std::string(action);
	request.persona = persona;
	rapidjson::Document document;
	document.Parse<JAVASCRIPT_PARSE>(object_json.data(), object_json.size());
	if (document.HasParseError() || !document.IsObject()) {
		return false;
	}
	// From the last member to the first, so that the one kept of a name written twice is its last, as in JavaScript.
	// The fields are then put back in the order they were written.
	NamePlaces places(comparisons);
	for (rapidjson::Value::ConstMemberIterator member = document.MemberEnd(); member != document.MemberBegin();) {
		--member;
		MapField field;
		field.name = std::string(member->name.GetString(), member->name.GetStringLength());
		if (member->value.IsNull()) {
			field.kind = MAP_FIELD_NULL;
		} else if (member->value.IsString()) {
			field.kind = MAP_FIELD_STRING;
			field.text = std::string(member->value.GetString(), member->value.GetStringLength());
		} else if (member->value.IsNumber()) {
			field.kind = MAP_FIELD_NUMBER;
			field.number = member->value.GetDouble();
			if (!std::isfinite(field.number)) {
				return false;
			}
			// A number is a double, as in JavaScript: 5, 5.0 and 5e0 are the same integer, and an integer too
			// large for a double to hold exactly is not one.
			field.is_integer = js_safe_integer(field.number, field.integer);
		} else {
			return false;
		}
		std::string_view name(member->name.GetString(), member->name.GetStringLength());
		if (places.first_place(name, request.fields.size()) == request.fields.size()) {
			request.fields.push_back(std::move(field));
		}
	}
	std::reverse(request.fields.begin(), request.fields.end());
	return true;
}

inline void append_u16(std::string& out, uint16_t value) {
	out += static_cast<char>(value & 0xFF);
	out += static_cast<char>(value >> 8);
}

inline void append_u32(std::string& out, uint32_t value) {
	for (int shift = 0; shift < 32; shift += 8) {
		out += static_cast<char>((value >> shift) & 0xFF);
	}
}

inline void append_u64(std::string& out, uint64_t value) {
	for (int shift = 0; shift < 64; shift += 8) {
		out += static_cast<char>((value >> shift) & 0xFF);
	}
}

// The request as the guest reads it, little-endian:
//   u32 "MSFQ"; i64 persona; u16 action length, action; u16 field count; then per field
//   u16 name length, name; u8 kind; a number adds f64 bits; a string adds u32 length, bytes.
inline std::string encode_map_request(const MapRequest& request) {
	std::string out = "MSFQ";
	append_u64(out, static_cast<uint64_t>(request.persona));
	append_u16(out, static_cast<uint16_t>(request.action.size()));
	out += request.action;
	append_u16(out, static_cast<uint16_t>(request.fields.size()));
	for (const MapField& field : request.fields) {
		append_u16(out, static_cast<uint16_t>(field.name.size()));
		out += field.name;
		out += static_cast<char>(field.kind);
		if (field.kind == MAP_FIELD_NUMBER) {
			uint64_t bits = 0;
			std::memcpy(&bits, &field.number, sizeof(bits));
			append_u64(out, bits);
		} else if (field.kind == MAP_FIELD_STRING) {
			append_u32(out, static_cast<uint32_t>(field.text.size()));
			out += field.text;
		}
	}
	return out;
}

// The interpreter wants a driver for the clock and entropy of its Linux shim. The map guest is given
// neither: it makes none of those calls, and a guest that could read a clock would not replay.
// The transaction the host runs over: FoundationDB's, in the shape the relational engine reads by, with
// every key under `prefix`. The prefix is how two maps live in one cluster; the guest and the rules never
// see it. `transaction` must outlive every call made through this.
// The event log is every change to the map in the order the cluster committed them: a key is this prefix and
// then the commit's ten-byte versionstamp and the event's two-byte number within its commit. The head is set
// with every append, for the processes that serve the map to watch. Neither is read or written by an action,
// so two actions never conflict over the log.
inline std::string map_event_log_prefix() {
	return netphys::releng::encodeTuple({ "msf", "event" });
}

inline std::string map_event_head_key() {
	return netphys::releng::encodeTuple({ "msf", "event_head" });
}

struct MapTransaction {
	Transaction* transaction = nullptr;
	std::string prefix;

	template <class T>
	using Result = Future<T>;
	using Error = ::Error;
	static int code(::Error const& error) { return error.code(); }

	Key full_key(netphys::ByteView key) const {
		std::string joined = prefix;
		joined.append(key);
		return Key(StringRef(reinterpret_cast<const uint8_t*>(joined.data()), joined.size()));
	}

	Future<std::optional<netphys::ByteString>> get(netphys::ByteView key) {
		Key full = full_key(key);
		Optional<Value> value = co_await transaction->get(full);
		if (value.present()) {
			co_return std::optional<netphys::ByteString>(
			    netphys::ByteString(reinterpret_cast<const char*>(value.get().begin()), value.get().size()));
		}
		co_return std::optional<netphys::ByteString>();
	}

	Future<netphys::RangeResult> getRange(netphys::ByteView begin, netphys::ByteView end, int limit) {
		Key full_begin = full_key(begin);
		Key full_end = full_key(end);
		size_t skip = prefix.size();
		::RangeResult rows = co_await transaction->getRange(KeyRangeRef(full_begin, full_end), limit);
		netphys::RangeResult out;
		out.reserve(rows.size());
		for (KeyValueRef const& row : rows) {
			out.push_back(netphys::KeyValue{
			    netphys::ByteString(reinterpret_cast<const char*>(row.key.begin()) + skip, row.key.size() - skip),
			    netphys::ByteString(reinterpret_cast<const char*>(row.value.begin()), row.value.size()) });
		}
		co_return out;
	}

	void set(netphys::ByteView key, netphys::ByteView value) {
		transaction->set(full_key(key), Value(StringRef(reinterpret_cast<const uint8_t*>(value.data()), value.size())));
	}
	void clear(netphys::ByteView key) { transaction->clear(full_key(key)); }

	// Appends to the event log at this transaction's place in the commit order.
	void append_event(netphys::ByteView text, uint16_t number) {
		std::string key = prefix + map_event_log_prefix();
		uint32_t stamp_offset = static_cast<uint32_t>(key.size());
		key.append(10, '\0');
		key.push_back(static_cast<char>(number >> 8));
		key.push_back(static_cast<char>(number & 0xFF));
		for (int byte = 0; byte < 4; byte++) {
			key.push_back(static_cast<char>((stamp_offset >> (8 * byte)) & 0xFF));
		}
		transaction->atomicOp(Key(StringRef(reinterpret_cast<const uint8_t*>(key.data()), key.size())),
		                      Value(StringRef(reinterpret_cast<const uint8_t*>(text.data()), text.size())),
		                      MutationRef::SetVersionstampedKey);
	}

	void mark_event_head() {
		// Ten bytes the commit fills in, and the four-byte offset of them.
		const std::string stamp(14, '\0');
		transaction->atomicOp(full_key(map_event_head_key()),
		                      Value(StringRef(reinterpret_cast<const uint8_t*>(stamp.data()), stamp.size())),
		                      MutationRef::SetVersionstampedValue);
	}

	Future<netphys::Unit> commit() {
		co_await transaction->commit();
		co_return netphys::Unit{};
	}

	Future<netphys::Unit> onError(int error_code) {
		co_await transaction->onError(::Error::fromCode(error_code));
		co_return netphys::Unit{};
	}

	void reset() { transaction->reset(); }
};

struct MapNoDriver final : netphys::IIoDriver {
	uint64_t now_us() override { return 0; }
	void entropy_feed(const uint8_t*, size_t) override {}
	void random_fill(uint8_t* buffer, size_t count) override { std::memset(buffer, 0, count); }
	size_t udp_poll(uint32_t*, uint16_t*, uint8_t*, size_t) override { return 0; }
	void udp_send(uint32_t, uint16_t, const uint8_t*, size_t) override {}
};

struct MapRun {
	netphys::FlowRV machine;
	std::map<std::string, std::optional<std::string>> pending; // nullopt is a clear
	std::vector<std::string> events;
	std::vector<std::string> cursor;
	size_t cursor_next = 0;
	uint64_t arena_end = 0;
	// Reads sent ahead of their calls, under the bytes that name them, and how many were sent by their own calls.
	std::map<std::string, Future<std::optional<std::string>>> expected_values;
	std::map<std::string, Future<netphys::RangeResult>> expected_ranges;
	uint64_t reads_alone = 0;

	static std::string range_name(const std::string& begin, const std::string& end, int limit) {
		std::string name;
		append_u32(name, static_cast<uint32_t>(limit));
		append_u32(name, static_cast<uint32_t>(begin.size()));
		return name + begin + end;
	}

	// Copies `length` guest bytes at `address` out, refusing a length over `limit` before touching memory.
	bool copy_in(uint64_t address, uint64_t length, uint64_t limit, std::string& out) {
		if (length > limit || address < machine.memBase || address > arena_end || length > arena_end - address) {
			return false;
		}
		out.resize(length);
		return length == 0 || machine.readGuest(address, out.data(), length);
	}

	// Copies as much of `bytes` as fits in the guest's `capacity` bytes at `address`.
	bool copy_out(uint64_t address, uint64_t capacity, std::string_view bytes) {
		uint64_t count = bytes.size() < capacity ? bytes.size() : capacity;
		if (address < machine.memBase || address > arena_end || count > arena_end - address) {
			return false;
		}
		return count == 0 || machine.writeGuest(address, bytes.data(), count);
	}
};

inline void append_row_column(std::string& row, std::string_view column) {
	append_u32(row, static_cast<uint32_t>(column.size()));
	row.append(column);
}

// A query pattern as the guest writes it: u8 predicate length, predicate, u8 argument count, then per
// argument u8 bound, and when bound u16 length and bytes.
inline bool decode_query_pattern(std::string_view bytes,
                                 std::string& predicate,
                                 std::vector<std::optional<std::string>>& pattern) {
	size_t offset = 0;
	if (bytes.size() < 2) {
		return false;
	}
	size_t predicate_length = static_cast<uint8_t>(bytes[offset++]);
	if (bytes.size() - offset < predicate_length + 1) {
		return false;
	}
	predicate = std::string(bytes.substr(offset, predicate_length));
	offset += predicate_length;
	size_t count = static_cast<uint8_t>(bytes[offset++]);
	for (size_t index = 0; index < count; index++) {
		if (offset >= bytes.size()) {
			return false;
		}
		bool bound = bytes[offset++] != 0;
		if (!bound) {
			pattern.emplace_back();
			continue;
		}
		if (bytes.size() - offset < 2) {
			return false;
		}
		size_t length =
		    static_cast<uint8_t>(bytes[offset]) | (static_cast<size_t>(static_cast<uint8_t>(bytes[offset + 1])) << 8);
		offset += 2;
		if (bytes.size() - offset < length) {
			return false;
		}
		pattern.emplace_back(std::string(bytes.substr(offset, length)));
		offset += length;
	}
	return offset == bytes.size();
}

// The double a JSON number's text writes, as JavaScript reads it. False when the text is not one, or is one too
// large for a double.
inline bool parse_js_number(const std::string& text, double& number) {
	if (text.empty() || text.find_first_not_of("0123456789+-.eE") != std::string::npos) {
		return false;
	}
	char* end = nullptr;
	number = std::strtod(text.c_str(), &end);
	return end == text.c_str() + text.size() && std::isfinite(number);
}

inline std::string double_bytes(double number) {
	uint64_t bits = 0;
	std::memcpy(&bits, &number, sizeof(bits));
	std::string bytes;
	append_u64(bytes, bits);
	return bytes;
}

// Calls 11 to 15: add, subtract, multiply, divide, square root (of `left`). False for what the stock database
// refuses: a result that is not finite, a division by zero, the root of a negative number.
inline bool map_arithmetic(uint64_t call, double left, double right, double& result) {
	switch (call) {
	case 11:
		result = left + right;
		break;
	case 12:
		result = left - right;
		break;
	case 13:
		result = left * right;
		break;
	case 14:
		if (right == 0) {
			return false;
		}
		result = left / right;
		break;
	default:
		if (left < 0) {
			return false;
		}
		result = std::sqrt(left);
		break;
	}
	return std::isfinite(result);
}

// The single nearest a finite double, ties to even. False when it is past the largest single: at or beyond the
// middle of that one and the next power of two, where rounding gives infinity.
inline bool nearest_single(double number, float& single) {
	const double largest = 0x1.fffffep+127; // 2^128 - 2^104
	const double overflow = 0x1.ffffffp+127; // 2^128 - 2^103
	double magnitude = std::fabs(number);
	if (magnitude >= overflow) {
		return false;
	}
	single = magnitude > largest ? static_cast<float>(largest) : static_cast<float>(magnitude);
	single = std::signbit(number) ? -single : single;
	return true;
}

// What a client reads where the stock database writes a single (its Format_Float): the widened single's fewest
// digits, rounded with a half going away from zero to six of them, or to seven or eight when the shorter text
// does not read back as the same single, or to nine unchecked. The number a client holds is the double that
// text reads as: for the single nearest 0.3 the text is 3e-1, and the number is the double 0.3.
inline double single_sent(float single) {
	if (single == 0) {
		return 0;
	}
	double magnitude = std::fabs(static_cast<double>(single));
	char digits[40];
	int length = 0;
	int decimal_exponent = 0;
	shortest_digits<double>(magnitude, digits, length, decimal_exponent);
	unsigned long long whole = 0;
	for (int index = 0; index < length; index++) {
		whole = whole * 10 + static_cast<unsigned long long>(digits[index] - '0');
	}
	double sent = magnitude;
	for (int kept = 6; kept <= 9; kept++) {
		unsigned long long rounded = whole;
		int exponent = decimal_exponent;
		if (length > kept) {
			unsigned long long cut = 1;
			for (int place = kept; place < length; place++) {
				cut *= 10;
			}
			rounded = (whole + cut / 2) / cut;
			exponent += length - kept;
		}
		std::string text = std::to_string(rounded) + "e" + std::to_string(exponent);
		sent = std::strtod(text.c_str(), nullptr);
		float read = 0;
		if (kept == 9 || (nearest_single(sent, read) && std::fabs(read) == std::fabs(single))) {
			break;
		}
	}
	return std::signbit(single) ? -sent : sent;
}

// Serves one call. Returns false when the call is malformed, which ends the run.
inline Future<bool> serve_map_call(MapTransaction& transaction,
                                   MapRun& run,
                                   const MapLimits& limits,
                                   bool& exited,
                                   uint64_t& result_length,
                                   bool& keep_writes) {
	netphys::FlowRV& machine = run.machine;
	uint64_t call = static_cast<uint64_t>(machine.x[17]);
	uint64_t a0 = static_cast<uint64_t>(machine.x[10]);
	uint64_t a1 = static_cast<uint64_t>(machine.x[11]);
	uint64_t a2 = static_cast<uint64_t>(machine.x[12]);
	uint64_t a3 = static_cast<uint64_t>(machine.x[13]);
	uint64_t a4 = static_cast<uint64_t>(machine.x[14]);
	int64_t answer = 0;
	std::string key;
	std::string value;
	if (limits.plant_read_delay > 0 && (call == 1 || call == 4)) {
		co_await delay(limits.plant_read_delay);
	}
	switch (call) {
	case 1: {
		if (!run.copy_in(a0, a1, limits.key, key)) {
			co_return false;
		}
		std::optional<std::string> found;
		std::map<std::string, std::optional<std::string>>::const_iterator own = run.pending.find(key);
		if (own != run.pending.end()) {
			found = own->second;
		} else {
			Future<std::optional<std::string>> read;
			std::map<std::string, Future<std::optional<std::string>>>::iterator sent = run.expected_values.find(key);
			if (sent != run.expected_values.end()) {
				read = sent->second;
				run.expected_values.erase(sent);
			} else {
				read = transaction.get(key);
				run.reads_alone++;
			}
			found = co_await read;
		}
		if (!found.has_value()) {
			answer = -1;
		} else {
			if (!run.copy_out(a2, a3, found.value())) {
				co_return false;
			}
			answer = static_cast<int64_t>(found.value().size());
		}
		break;
	}
	case 2:
		if (!run.copy_in(a0, a1, limits.key, key) || !run.copy_in(a2, a3, limits.value, value)) {
			co_return false;
		}
		run.pending[key] = value;
		break;
	case 3:
		if (!run.copy_in(a0, a1, limits.key, key)) {
			co_return false;
		}
		run.pending[key] = std::nullopt;
		break;
	case 4: {
		std::string end;
		if (!run.copy_in(a0, a1, limits.key, key) || !run.copy_in(a2, a3, limits.key, end) || a4 == 0 ||
		    a4 > static_cast<uint64_t>(limits.range_rows)) {
			co_return false;
		}
		int limit = static_cast<int>(a4);
		bool filled = true;
		std::map<std::string, std::string> merged;
		// A full page goes no further than its last stored row, and is never handed over empty: the guest goes on from
		// the last row it was given.
		while (filled && merged.empty()) {
			Future<netphys::RangeResult> read;
			std::map<std::string, Future<netphys::RangeResult>>::iterator sent =
			    run.expected_ranges.find(MapRun::range_name(key, end, limit));
			if (sent != run.expected_ranges.end()) {
				read = sent->second;
				run.expected_ranges.erase(sent);
			} else {
				read = transaction.getRange(key, end, limit);
				run.reads_alone++;
			}
			netphys::RangeResult stored = co_await read;
			filled = static_cast<int>(stored.size()) >= limit;
			for (const netphys::KeyValue& row : stored) {
				merged[row.key] = row.value;
			}
			const std::string page_end = filled ? stored.back().key + '\0' : end;
			// The run's own writes laid over what is stored, in key order.
			for (std::map<std::string, std::optional<std::string>>::const_iterator write = run.pending.lower_bound(key);
			     write != run.pending.end() && write->first < page_end;
			     ++write) {
				if (write->second.has_value()) {
					merged[write->first] = write->second.value();
				} else {
					merged.erase(write->first);
				}
			}
			key = page_end;
		}
		run.cursor.clear();
		run.cursor_next = 0;
		for (const std::pair<const std::string, std::string>& row : merged) {
			std::string encoded;
			append_row_column(encoded, row.first);
			append_row_column(encoded, row.second);
			run.cursor.push_back(std::move(encoded));
		}
		answer = filled ? -1 : static_cast<int64_t>(run.cursor.size());
		break;
	}
	case 5: {
		std::string predicate;
		std::vector<std::optional<std::string>> pattern;
		if (!run.copy_in(a0, a1, limits.key, key) || !decode_query_pattern(key, predicate, pattern)) {
			co_return false;
		}
		std::vector<std::vector<std::string>> solutions;
		bool complete = false;
		co_await netphys::RelEngine<MapTransaction>::queryComplete(
		    transaction, predicate, pattern, solutions, complete, limits.query_fuel);
		run.cursor.clear();
		run.cursor_next = 0;
		for (const std::vector<std::string>& solution : solutions) {
			std::string encoded;
			for (const std::string& column : solution) {
				append_row_column(encoded, column);
			}
			run.cursor.push_back(std::move(encoded));
		}
		// An incomplete search is not a short answer. The guest gets -1 and must fail the action.
		answer = complete ? static_cast<int64_t>(run.cursor.size()) : -1;
		break;
	}
	case 6:
		if (run.cursor_next >= run.cursor.size()) {
			answer = -1;
		} else {
			const std::string& row = run.cursor[run.cursor_next++];
			if (!run.copy_out(a0, a1, row)) {
				co_return false;
			}
			answer = static_cast<int64_t>(row.size());
		}
		break;
	case 8: {
		double number = 0;
		std::memcpy(&number, &a0, sizeof(number));
		if (!std::isfinite(number)) {
			co_return false;
		}
		std::string text = format_js_number(number);
		if (!run.copy_out(a1, a2, text)) {
			co_return false;
		}
		answer = static_cast<int64_t>(text.size());
		break;
	}
	case 9:
		if (!run.copy_in(a0, a1, limits.value, value) || run.events.size() >= 0xFFFF) {
			co_return false;
		}
		// An event goes to clients as JavaScript would write it, whatever spacing the guest gave it.
		if (!canonical_json(value, key)) {
			co_return false;
		}
		run.events.push_back(std::move(key));
		break;
	case 10: {
		// The guest has no floating point, so the build of it planted to take a string for a number has the
		// text read here. It has already held the text to the form of a JSON number; a text that is not one
		// is refused all the same.
		if (!run.copy_in(a0, a1, limits.key, value)) {
			co_return false;
		}
		double number = 0;
		if (!parse_js_number(value, number)) {
			answer = -1;
			break;
		}
		uint64_t bits = 0;
		std::memcpy(&bits, &number, sizeof(bits));
		key.clear();
		append_u64(key, bits);
		if (!run.copy_out(a2, key.size(), key)) {
			co_return false;
		}
		break;
	}
	case 11:
	case 12:
	case 13:
	case 14:
	case 15: {
		// One step of arithmetic, rounded once to the nearest double. The guest makes one call a step, so a sum
		// of products is rounded where the guest's text of it says, and nothing here is fused or reordered.
		double left = 0;
		double right = 0;
		std::memcpy(&left, &a0, sizeof(left));
		std::memcpy(&right, &a1, sizeof(right));
		if (!std::isfinite(left) || !std::isfinite(right)) {
			co_return false;
		}
		double result = 0;
		if (!map_arithmetic(call, left, right, result)) {
			answer = -1;
			break;
		}
		if (!run.copy_out(a2, sizeof(result), double_bytes(result))) {
			co_return false;
		}
		break;
	}
	case 16: {
		double left = 0;
		double right = 0;
		std::memcpy(&left, &a0, sizeof(left));
		std::memcpy(&right, &a1, sizeof(right));
		if (!std::isfinite(left) || !std::isfinite(right)) {
			co_return false;
		}
		answer = left < right ? 0 : left == right ? 1 : 2;
		break;
	}
	case 17:
	case 18: {
		double number = 0;
		std::memcpy(&number, &a0, sizeof(number));
		if (!std::isfinite(number)) {
			co_return false;
		}
		float single = 0;
		if (!nearest_single(number, single)) {
			answer = -1;
			break;
		}
		double result = call == 17 || limits.plant_single_as_stored ? static_cast<double>(single) : single_sent(single);
		if (!run.copy_out(a1, sizeof(result), double_bytes(result))) {
			co_return false;
		}
		break;
	}
	case 19:
	case 20:
	case 21: {
		// Worked in whole numbers and asked of no library, so the answer is the same on every machine.
		double number = 0;
		std::memcpy(&number, &a0, sizeof(number));
		if (!std::isfinite(number)) {
			co_return false;
		}
		uint64_t asked = call != 21 && limits.plant_exchanged_sine_cosine ? 39 - call : call;
		double result = 0;
		bool answered = asked == 19   ? map_sine(number, result)
		                : asked == 20 ? map_cosine(number, result)
		                              : map_arcsine(number, result);
		if (!answered) {
			answer = -1;
			break;
		}
		if (!run.copy_out(a1, sizeof(result), double_bytes(result))) {
			co_return false;
		}
		break;
	}
	case 22: {
		std::string end;
		if (!run.copy_in(a0, a1, limits.key, key) || !run.copy_in(a2, a3, limits.key, end) ||
		    (!end.empty() && (a4 == 0 || a4 > static_cast<uint64_t>(limits.range_rows)))) {
			co_return false;
		}
		if (run.expected_values.size() + run.expected_ranges.size() >= limits.expected) {
			break;
		}
		if (end.empty()) {
			if (run.expected_values.find(key) == run.expected_values.end()) {
				run.expected_values[key] = transaction.get(key);
			}
			break;
		}
		const std::string name = MapRun::range_name(key, end, static_cast<int>(a4));
		if (run.expected_ranges.find(name) == run.expected_ranges.end()) {
			run.expected_ranges[name] = transaction.getRange(key, end, static_cast<int>(a4));
		}
		break;
	}
	case 93:
		exited = true;
		result_length = a0;
		keep_writes = a1 != 0;
		break;
	default:
		co_return false;
	}
	machine.x[10] = answer;
	machine.pc += 4;
	co_return true;
}

// An answer as JavaScript would write it. An object in a result row is JSON text inside a string, `Object`; that
// text is rewritten the same way, so nothing the map sends has a form of its own. False when the answer, or an
// `Object` in it, is not JSON.
inline bool canonical_answer(std::string_view answer, std::string& out) {
	rapidjson::Document document;
	document.Parse<JAVASCRIPT_PARSE>(answer.data(), answer.size());
	if (document.HasParseError() || !document.IsObject()) {
		return false;
	}
	rapidjson::Value::MemberIterator sets = document.FindMember("aResultSet");
	if (sets != document.MemberEnd() && sets->value.IsArray()) {
		for (rapidjson::Value& rows : sets->value.GetArray()) {
			if (!rows.IsArray()) {
				continue;
			}
			for (rapidjson::Value& row : rows.GetArray()) {
				if (!row.IsObject()) {
					continue;
				}
				rapidjson::Value::MemberIterator object = row.FindMember("Object");
				if (object == row.MemberEnd() || !object->value.IsString()) {
					continue;
				}
				std::string text;
				if (!canonical_json(std::string_view(object->value.GetString(), object->value.GetStringLength()),
				                    text)) {
					return false;
				}
				object->value.SetString(
				    text.data(), static_cast<rapidjson::SizeType>(text.size()), document.GetAllocator());
			}
		}
	}
	out.clear();
	return append_canonical_json(out, document);
}

// Runs `request` on a fresh machine loaded with `guest`. On success the guest's writes have been applied
// to `transaction`, which the caller commits. On any failure nothing has been applied and the result is
// the stock failure answer. The queries the guest makes read facts through `transaction` and do not see
// the run's own uncommitted fact writes; the guest passes proposed values as bound arguments instead.
inline Future<MapOutcome> run_map_action(MapTransaction& transaction,
                                         const std::vector<uint8_t>& guest,
                                         MapRequest request,
                                         MapLimits limits) {
	MapOutcome outcome;
	outcome.result = MAP_FAILED_RESULT;
	MapRun run;
	MapNoDriver driver;
	run.machine.STACK_BYTES = limits.memory;
	if (!run.machine.loadElf(guest)) {
		outcome.failure = MapFailure::bad_guest;
		co_return outcome;
	}
	run.machine.begin(driver);
	run.arena_end = run.machine.memBase + run.machine.mem.size();
	std::string input = encode_map_request(request);
	uint64_t input_address = run.machine.brkBase;
	uint64_t output_address = (input_address + input.size() + 0xFFF) & ~uint64_t(0xFFF);
	// The stack sits at the top of the arena and grows down; half the room above the image is left to it.
	if (input.size() + limits.output + 0x2000 > limits.memory / 2 ||
	    !run.copy_out(input_address, input.size(), input)) {
		outcome.failure = MapFailure::bad_guest;
		co_return outcome;
	}
	run.machine.x[10] = static_cast<int64_t>(input_address);
	run.machine.x[11] = static_cast<int64_t>(input.size());
	run.machine.x[12] = static_cast<int64_t>(output_address);
	run.machine.x[13] = static_cast<int64_t>(limits.output);

	bool exited = false;
	uint64_t result_length = 0;
	bool keep_writes = false;
	while (!exited) {
		if (run.machine.instrs >= limits.instructions || outcome.calls >= limits.calls) {
			outcome.failure = MapFailure::out_of_fuel;
			break;
		}
		// A long stretch of guest arithmetic must not hold the event loop: other actors run between slices.
		if ((run.machine.instrs & 0xFFFF) == 0xFFFF) {
			co_await yield();
		}
		netphys::FlowRV::StepR step = run.machine.step();
		if (step == netphys::FlowRV::HALT) {
			outcome.failure = MapFailure::fault;
			break;
		}
		if (step == netphys::FlowRV::ECALL) {
			outcome.calls++;
			bool served = co_await serve_map_call(transaction, run, limits, exited, result_length, keep_writes);
			if (!served) {
				outcome.failure = MapFailure::bad_call;
				break;
			}
		}
	}
	outcome.instructions = run.machine.instrs;
	outcome.reads_alone = run.reads_alone;
	if (outcome.failure != MapFailure::none) {
		co_return outcome;
	}
	std::string result;
	if (result_length == 0 || !run.copy_in(output_address, result_length, limits.output, result)) {
		outcome.failure = MapFailure::bad_result;
		co_return outcome;
	}
	if (limits.plant_cut_answer) {
		result.pop_back();
	}
	// What the guest answered goes out as JavaScript would write it, and so does each object inside it. Seen to
	// first: once a write is applied the caller commits it, and an answer that cannot be sent must leave none.
	std::string answer;
	bool readable = canonical_answer(result, answer);
	if (!readable && !limits.plant_apply_unread) {
		outcome.failure = MapFailure::bad_result;
		co_return outcome;
	}
	// An action that answered with errors wrote nothing that may stand: its writes go no further than here. The
	// guest asks to keep the writes of one refusal, the one that used an index and wrote nothing else.
	if (!keep_writes) {
		run.pending.clear();
		run.events.clear();
	}
	if (limits.plant_drop_events) {
		run.events.clear();
	}
	if (limits.plant_drop_writes) {
		run.pending.clear();
	}
	for (const std::pair<const std::string, std::optional<std::string>>& write : run.pending) {
		if (write.second.has_value()) {
			transaction.set(write.first, write.second.value());
		} else {
			transaction.clear(write.first);
		}
		outcome.writes.emplace_back(write.first, write.second);
	}
	for (size_t number = 0; number < run.events.size(); number++) {
		transaction.append_event(run.events[number], static_cast<uint16_t>(number));
	}
	if (!run.events.empty()) {
		transaction.mark_event_head();
	}
	outcome.events = std::move(run.events);
	if (!readable) {
		outcome.failure = MapFailure::bad_result;
		co_return outcome;
	}
	outcome.result = std::move(answer);
	co_return outcome;
}

} // namespace spatial_fabric

#endif

/*
 * gate_support.h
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

// What the spatial fabric gate's suites share: the tally of checks and planted controls, reads and writes
// of a map's keys, and a WebSocket connection to a hub with no socket under it.
//
// Every suite runs against the cluster it is given and no other store. In the simulator that is the
// simulated cluster, commits, recoveries, injected faults and all.
#ifndef FDBSERVER_SPATIAL_FABRIC_SUITES_GATE_SUPPORT_H
#define FDBSERVER_SPATIAL_FABRIC_SUITES_GATE_SUPPORT_H

#include "fdbserver/spatial_fabric/map_dispatch.h"
#include "fdbserver/spatial_fabric/map_rules.h"
#include "fdbserver/spatial_fabric/socket_io_client.h"
#include "fdbserver/spatial_fabric/web_socket_carrier.h"

#include "fdbclient/NativeAPI.h"
#include "flow/IRandom.h"
#include "flow/Trace.h"
#include "flow/flow.h"

#include <cstdio>
#include <string>
#include <utility>
#include <vector>

namespace spatial_fabric {

// A check must hold. A control is an input with a defect planted in it, which the code under test must
// refuse: a control that is not caught is a gate that cannot see.
struct GateReport {
	size_t checks = 0;
	size_t failed = 0;
	size_t controls = 0;
	size_t controls_failed = 0;

	void check(const std::string& name, bool held) {
		checks++;
		if (!held) {
			failed++;
			std::printf("FAIL    %s\n", name.c_str());
			TraceEvent(SevWarnAlways, "SpatialFabricGateCheckFailed").detail("Name", name);
		}
	}

	void check_text(const std::string& name, const std::string& got, const std::string& expected) {
		checks++;
		if (got != expected) {
			failed++;
			std::printf(
			    "FAIL    %s\n        got      %s\n        expected %s\n", name.c_str(), got.c_str(), expected.c_str());
			// A trace field is cut at 495 bytes; the whole text is on standard output.
			TraceEvent(SevWarnAlways, "SpatialFabricGateCheckFailed")
			    .detail("Name", name)
			    .detail("Got", got.substr(0, 400))
			    .detail("Expected", expected.substr(0, 400));
		}
	}

	void control(const std::string& name, bool caught) {
		controls++;
		if (!caught) {
			controls_failed++;
			std::printf("CONTROL PASSED (it must not): %s\n", name.c_str());
			TraceEvent(SevWarnAlways, "SpatialFabricGateControlPassed").detail("Name", name);
		}
	}

	bool passed() const { return failed == 0 && controls_failed == 0 && checks > 0; }
};

using KeyValues = std::vector<std::pair<std::string, std::string>>;

inline Future<Void> put_map_rows(Database database, std::string prefix, std::vector<MapRow> rows) {
	// Batches well under a transaction's size limit.
	size_t next = 0;
	while (next < rows.size()) {
		size_t end = next + 200 < rows.size() ? next + 200 : rows.size();
		Transaction transaction(database);
		MapTransaction writer{ &transaction, prefix };
		for (;;) {
			int failure = 0;
			try {
				for (size_t index = next; index < end; index++) {
					writer.set(rows[index].key, rows[index].value);
				}
				co_await writer.commit();
				break;
			} catch (Error& error) {
				if (error.code() == error_code_actor_cancelled) {
					throw;
				}
				failure = error.code();
			}
			co_await writer.onError(failure);
		}
		next = end;
	}
	co_return;
}

inline Future<Void> clear_map_key(Database database, std::string prefix, std::string key) {
	Transaction transaction(database);
	MapTransaction writer{ &transaction, prefix };
	for (;;) {
		int failure = 0;
		try {
			writer.clear(key);
			co_await writer.commit();
			co_return;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error.code();
		}
		co_await writer.onError(failure);
	}
}

// Every key and value under `prefix` whose key, past the prefix, starts with `within`. In key order.
inline Future<KeyValues> read_map_keys(Database database, std::string prefix, std::string within) {
	KeyValues all;
	std::string begin = within;
	std::string end = within.empty() ? std::string("\xff") : netphys::releng::strinc(within);
	Transaction transaction(database);
	MapTransaction reader{ &transaction, prefix };
	for (;;) {
		int failure = 0;
		try {
			netphys::RangeResult rows = co_await reader.getRange(begin, end, 1000);
			for (netphys::KeyValue& row : rows) {
				all.emplace_back(std::move(row.key), std::move(row.value));
			}
			if (rows.size() < 1000) {
				co_return all;
			}
			begin = all.back().first + '\0';
			continue;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error.code();
		}
		co_await reader.onError(failure);
		all.clear();
		begin = within;
	}
}

// Runs one action as the persona given and commits what it wrote: what a hub does, without a session.
inline Future<MapOutcome> act_on_map(Database database,
                                     std::string prefix,
                                     const std::vector<uint8_t>* guest,
                                     std::string action,
                                     std::string data,
                                     int64_t persona,
                                     MapLimits limits) {
	MapRequest request;
	MapOutcome outcome;
	if (!map_request_from_json(action, data, persona, request)) {
		outcome.failure = MapFailure::bad_call;
		outcome.result = MAP_FAILED_RESULT;
		co_return outcome;
	}
	// A commit whose outcome is unknown may have landed, and the simulator makes that happen. The answer is
	// kept under a key written with the action, as a hub keeps a session's, so the retry returns it instead
	// of running the action a second time.
	static uint64_t next_tag = 0;
	std::string done_key = netphys::releng::encodeTuple({ "msf", "done", "gate", decimal_text(next_tag++, 20) });
	Transaction transaction(database);
	MapTransaction writer{ &transaction, prefix };
	for (;;) {
		int failure = 0;
		try {
			std::optional<std::string> done = co_await writer.get(done_key);
			if (done.has_value()) {
				outcome.result = done.value();
				co_return outcome;
			}
			MapOutcome ran = co_await run_map_action(writer, *guest, request, limits);
			if (!ran.writes.empty()) {
				writer.set(done_key, ran.result);
				co_await writer.commit();
			}
			co_return ran;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error.code();
		}
		co_await writer.onError(failure);
	}
}

// The rules, the fixed table, and the root the stock install makes.
inline Future<Void> seed_map(Database database,
                             std::string prefix,
                             const std::vector<uint8_t>* guest,
                             std::string seed_data) {
	co_await put_map_rows(database, prefix, map_rule_rows());
	co_await put_map_rows(database, prefix, map_table_rows());
	MapOutcome seeded = co_await act_on_map(database, prefix, guest, "msf:seed", seed_data, 0, MapLimits());
	ASSERT(seeded.result == "{\"nResult\":0,\"aResultSet\":[]}");
	co_return;
}

// ---- a WebSocket connection to a hub, with the bytes handed across in memory ---------------------------
// The server end, the hub and the session are the real ones. Only the socket is missing: the simulator
// lets a process listen on its own port and no other, so the listening socket belongs to the role.

struct PipeConnection {
	MapHub* hub;
	MapClient client;
	WebSocketServerEnd server;
	bool opened = false;
	bool cut = false; // the far end is unreachable from now on

	PipeConnection(MapHub* hub, std::string name, SessionOptions options)
	  : hub(hub), client(name + "-engine", name + "-socket", options), server(options.maximum_payload) {}
};

inline void flush_pipe(PipeConnection* connection) {
	for (const std::string& packet : connection->client.outbox) {
		connection->server.send_packet(packet);
	}
	connection->client.outbox.clear();
}

// Hands bytes to the server end and lets the hub act on what they hold. Returns what the server wrote back.
inline Future<std::string> pipe_to_server(PipeConnection* connection, std::string bytes) {
	if (connection->cut) {
		co_return std::string();
	}
	ServerInput input = connection->server.on_bytes(bytes);
	for (HttpRequest& request : input.files) {
		UpstreamFile file = co_await serve_map_file(connection->hub, request);
		const char* reason = file.status == 200   ? "OK"
		                     : file.status == 404 ? "Not Found"
		                     : file.status == 405 ? "Method Not Allowed"
		                                          : "Bad Gateway";
		connection->server.respond(file.status, reason, file.content_type, file.body);
	}
	if (connection->server.upgraded() && !connection->opened) {
		connection->opened = true;
		open_map_client(connection->hub, &connection->client, now());
	}
	for (std::string& packet : input.packets) {
		co_await dispatch_map_packet(connection->hub, &connection->client, packet, now());
	}
	flush_pipe(connection);
	std::string written = connection->server.take_outbound();
	co_return written;
}

// What the server has to say unasked: the events pushed since the last bytes went either way.
inline std::string drain_pipe(PipeConnection* connection) {
	if (connection->cut) {
		return std::string();
	}
	flush_pipe(connection);
	return connection->server.take_outbound();
}

// A client on the other end of a pipe.
struct PipeClient {
	PipeConnection* connection;
	WebSocketClientEnd carrier;
	SocketIoClient client;
	bool cut_bytes = true; // hand the stream across in pieces cut at seeded points

	explicit PipeClient(PipeConnection* connection) : connection(connection), carrier(1048576), client(false, 1.0) {}
};

inline void draw_mask(uint8_t* mask) {
	uint32_t drawn = deterministicRandom()->randomUInt32();
	for (int index = 0; index < 4; index++) {
		mask[index] = static_cast<uint8_t>(drawn >> (8 * index));
	}
}

// One turn: what the client has to send crosses to the server, and what the server wrote crosses back.
inline Future<Void> turn_pipe_client(PipeClient* self) {
	for (const std::string& packet : self->client.take_outbox()) {
		uint8_t mask[4];
		draw_mask(mask);
		self->carrier.send_packet(packet, mask);
	}
	std::string outgoing = self->carrier.take_outbound();
	std::string incoming;
	size_t offset = 0;
	while (offset < outgoing.size()) {
		// A stream has no message boundaries: a frame's header and an HTTP head must survive any cut.
		size_t piece = self->cut_bytes ? static_cast<size_t>(deterministicRandom()->randomInt(1, 40)) : outgoing.size();
		std::string answer = co_await pipe_to_server(self->connection, outgoing.substr(offset, piece));
		incoming += answer;
		offset += piece;
	}
	incoming += drain_pipe(self->connection);
	offset = 0;
	while (offset < incoming.size()) {
		size_t piece = self->cut_bytes ? static_cast<size_t>(deterministicRandom()->randomInt(1, 40)) : incoming.size();
		for (const std::string& packet : self->carrier.on_bytes(std::string_view(incoming).substr(offset, piece))) {
			self->client.on_packet(packet, now());
		}
		offset += piece;
	}
	co_return;
}

inline Future<bool> connect_pipe_client(PipeClient* self) {
	std::string key;
	for (int index = 0; index < 4; index++) {
		uint32_t drawn = deterministicRandom()->randomUInt32();
		key.append(reinterpret_cast<const char*>(&drawn), 4);
	}
	self->carrier.start("map.test", key);
	self->client.start(now());
	for (int turn = 0; turn < 50 && !self->client.connected(); turn++) {
		co_await turn_pipe_client(self);
		if (self->carrier.failed() || self->carrier.closed()) {
			co_return false;
		}
	}
	co_return self->client.connected();
}

// Asks and waits for the answer. Empty when none comes.
inline Future<std::string> ask_over_pipe(PipeClient* self, std::string action, std::string data) {
	uint64_t identifier = self->client.emit(action, data, now());
	for (int turn = 0; turn < 50; turn++) {
		co_await turn_pipe_client(self);
		const ClientRequest* request = self->client.find(identifier);
		if (request != nullptr && request->answered) {
			co_return request->result;
		}
		if (self->carrier.failed() || self->carrier.closed()) {
			break;
		}
	}
	co_return std::string();
}

} // namespace spatial_fabric

#endif

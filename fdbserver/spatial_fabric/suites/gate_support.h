/*
 * gate_support.h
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

// What the spatial fabric gate's suites share: the tally of checks and planted controls, reads and writes
// of a map's keys, and a WebSocket connection to a hub with no socket under it.
//
// Every suite runs against the cluster it is given and no other store. In the simulator that is the
// simulated cluster, commits, recoveries, injected faults and all.
#ifndef FDBSERVER_SPATIAL_FABRIC_SUITES_GATE_SUPPORT_H
#define FDBSERVER_SPATIAL_FABRIC_SUITES_GATE_SUPPORT_H

#include "fdbserver/spatial_fabric/map_connection.h"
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
			if (!ran.writes.empty() || !ran.events.empty()) {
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

// `parent` names the object to open in: "twRMRootIx" or "twRMCObjectIx".
inline std::string celestial_open_data(const std::string& parent, const std::string& name, int type) {
	return "{\"" + parent + "\":1,\"Name_wsRMCObjectId\":\"" + name + "\",\"Type_bType\":" + std::to_string(type) +
	       ",\"Type_bSubtype\":0,\"Type_bFiction\":0,"
	       "\"Owner_twRPersonaIx\":1,\"Resource_qwResource\":0,\"Resource_sName\":\"\",\"Resource_sReference\":\"\","
	       "\"Transform_Position_dX\":0,\"Transform_Position_dY\":0,\"Transform_Position_dZ\":0,"
	       "\"Transform_Rotation_dX\":0,\"Transform_Rotation_dY\":0,\"Transform_Rotation_dZ\":0,"
	       "\"Transform_Rotation_dW\":1,\"Transform_Scale_dX\":1,\"Transform_Scale_dY\":1,\"Transform_Scale_dZ\":1,"
	       "\"Orbit_Spin_dttxPeriod\":0,\"Orbit_Spin_dttxOrigin\":0,\"Orbit_Spin_dA\":0,\"Orbit_Spin_dB\":0,"
	       "\"Bound_dX\":7500000000000,\"Bound_dY\":7500000000000,\"Bound_dZ\":7500000000000,"
	       "\"Properties_fMass\":0,\"Properties_fGravity\":0,\"Properties_fColor\":0,\"Properties_fBrightness\":-1,"
	       "\"Properties_fReflectivity\":-1}";
}

// `count` more children of an object, numbered from `first`, each a copy of `source`'s row. For reads only: a copy
// has no facts.
inline Future<Void> copy_children(Database database,
                                  std::string prefix,
                                  uint64_t parent_class,
                                  uint64_t parent_index,
                                  uint64_t child_class,
                                  uint64_t source,
                                  uint64_t first,
                                  uint64_t count) {
	const std::string child_text = decimal_text(child_class, 2);
	std::string source_key = netphys::releng::encodeTuple({ "msf", "object", child_text, decimal_text(source, 20) });
	KeyValues row = co_await read_map_keys(database, prefix, source_key);
	ASSERT(row.size() == 1);
	std::vector<MapRow> rows;
	for (uint64_t index = first; index < first + count; index++) {
		const std::string index_text = decimal_text(index, 20);
		rows.push_back(
		    MapRow{ netphys::releng::encodeTuple({ "msf", "object", child_text, index_text }), row[0].second });
		rows.push_back(MapRow{ netphys::releng::encodeTuple({ "msf",
		                                                      "child",
		                                                      decimal_text(parent_class, 2),
		                                                      decimal_text(parent_index, 20),
		                                                      child_text,
		                                                      index_text }),
		                       std::string() });
	}
	co_await put_map_rows(database, prefix, rows);
	co_return;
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
	WebSocketServerConnection server;
	bool cut = false; // the far end is unreachable from now on
	std::string written; // every byte the server end wrote
	PromiseStream<std::string> writes; // and each write as it was made, for a caller with no client end
	Address<std::string> to_client;

	PipeConnection(MapHub* hub, std::string name, SessionOptions options) : server(hub, name, options) {
		server.write = [this](std::string bytes) {
			if (cut) {
				return;
			}
			written += bytes;
			if (to_client) {
				to_client(std::move(bytes));
			} else {
				writes.send(std::move(bytes));
			}
		};
		server.start();
	}
	PipeConnection(const PipeConnection&) = delete;

	void deliver(std::string bytes) {
		if (!cut) {
			server.deliver(std::move(bytes));
		}
	}

	bool closed() const { return server.machine.state == WebSocketServerEnd::State::closed; }
};

// Bytes with no client end behind them, and what the server end wrote back to the first of them.
inline Future<std::string> raw_exchange(PipeConnection* connection, std::string bytes) {
	FutureStream<std::string> writes = connection->writes.getFuture();
	connection->deliver(std::move(bytes));
	std::string answer;
	Future<Void> deadline = delay(60.0);
	co_await Choose()
	    .When(writes, [&answer](std::string const& written) { answer = written; })
	    .When(deadline, [](Void const&) {})
	    .run();
	co_return answer;
}

// A client on the other end of a pipe.
struct PipeClient {
	PipeConnection* connection;
	ClientSession client;
	WebSocketClientLink carrier;
	std::vector<std::string> refreshes; // the text of each `refresh` pushed, in the order they came
	// Everything the server sent that a client acts on, in the order it came: true with an answer, false with a
	// refresh.
	std::vector<std::pair<bool, std::string>> observed;
	bool cut_bytes = true; // hand the stream across in pieces cut at seeded points

	explicit PipeClient(PipeConnection* connection) : connection(connection), client(false, 1.0), carrier(&client) {
		// A stream has no message boundaries: a frame's header and an HTTP head must survive any cut.
		carrier.write = [this](std::string bytes) {
			for (std::string& piece : pieces_of(bytes)) {
				this->connection->deliver(std::move(piece));
			}
		};
		connection->to_client = [this](std::string bytes) {
			for (std::string& piece : pieces_of(bytes)) {
				carrier.deliver(std::move(piece));
			}
		};
		client.refreshed = [this](std::string text) {
			observed.emplace_back(false, text);
			refreshes.push_back(std::move(text));
		};
		client.answered = [this](std::string text) { observed.emplace_back(true, std::move(text)); };
	}
	PipeClient(const PipeClient&) = delete;
	~PipeClient() { connection->to_client = nullptr; }

	std::vector<std::string> pieces_of(const std::string& bytes) const {
		std::vector<std::string> pieces;
		size_t offset = 0;
		while (offset < bytes.size()) {
			size_t piece = cut_bytes ? static_cast<size_t>(deterministicRandom()->randomInt(1, 40)) : bytes.size();
			pieces.push_back(bytes.substr(offset, piece));
			offset += piece;
		}
		return pieces;
	}

	std::vector<std::string> take_refreshes() {
		std::vector<std::string> taken;
		taken.swap(refreshes);
		return taken;
	}
};

inline Future<bool> connect_pipe_client(PipeClient* self) {
	self->carrier.start("map.test");
	bool up = false;
	Future<Void> connected = self->client.first_connected.getFuture();
	Future<Void> ended = self->carrier.ended.getFuture();
	Future<Void> deadline = delay(60.0);
	co_await Choose()
	    .When(connected, [&up](Void const&) { up = true; })
	    .When(ended, [](Void const&) {})
	    .When(deadline, [](Void const&) {})
	    .run();
	// Go on from the event loop, not from inside the actor that said so.
	co_await delay(0);
	co_return up;
}

// Asks and waits for the answer. Empty when none comes.
inline Future<std::string> ask_over_pipe(PipeClient* self, std::string action, std::string data) {
	return ask_client(&self->client, std::move(action), std::move(data), 60.0);
}

} // namespace spatial_fabric

#endif

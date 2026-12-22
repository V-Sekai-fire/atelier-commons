/*
 * map_dispatch.h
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

// From a session to the map guest and back: the part both carriers share and neither owns.
//
// A hub is one map: a database, a key prefix, the guest, and the sessions connected to it. A carrier hands
// it the packets of a session; the hub runs what they ask and puts the packets to send back in the
// session's outbox, for the carrier to deliver.
//
// A request that asks for an answer is run at most once however the commit goes. Its answer is written
// under ("msf","done",session,id) in the transaction that runs it, and every attempt looks there first: a
// commit whose outcome is unknown is retried, and the retry finds the answer instead of running the action
// again.
//
// With an upstream origin set, the hub is an overlay over it: an action on an object the hub holds is run
// here, and every other action is forwarded and its answer passed back. See upstream_origin.h.
#ifndef FDBSERVER_SPATIAL_FABRIC_MAP_DISPATCH_H
#define FDBSERVER_SPATIAL_FABRIC_MAP_DISPATCH_H

#include "fdbserver/spatial_fabric/map_host.h"
#include "fdbserver/spatial_fabric/session.h"
#include "fdbserver/spatial_fabric/upstream_origin.h"

#include "fdbclient/NativeAPI.h"
#include "flow/flow.h"

#include <cstdint>
#include <cstdio>
#include <string>
#include <string_view>
#include <vector>

namespace spatial_fabric {

struct MapClient {
	Session session;
	int64_t persona = 0;
	std::vector<std::string> outbox; // Engine.IO packets for the carrier to deliver, in order
	bool closed = false;
	UpstreamSession* upstream = nullptr; // this client's own session at the upstream origin, once it needs one

	MapClient(std::string engine_identifier, std::string socket_identifier, SessionOptions options)
	  : session(std::move(engine_identifier), std::move(socket_identifier), options) {}
};

struct MapHub {
	Database database;
	std::string prefix;
	std::vector<uint8_t> guest;
	std::string admin_key;
	MapLimits limits;
	std::vector<MapClient*> clients;
	UpstreamOrigin* upstream = nullptr; // null: this map stands alone

	uint64_t last_event = 0;
	bool publishing = false;
	bool publish_again = false;

	// What the gates count, and the defects they plant. Empty in service.
	std::string plant;
	uint64_t actions_run = 0;
	uint64_t actions_forwarded = 0;
	uint64_t events_pushed = 0;
};

inline std::string decimal_text(uint64_t value, int width) {
	char text[32];
	std::snprintf(text, sizeof(text), "%0*llu", width, static_cast<unsigned long long>(value));
	return text;
}

inline void take_session_outputs(MapClient* client,
                                 std::vector<SessionOutput>& outputs,
                                 std::vector<SessionOutput>& dispatches) {
	for (SessionOutput& output : outputs) {
		if (output.kind == SessionOutputKind::send) {
			client->outbox.push_back(std::move(output.packet));
		} else if (output.kind == SessionOutputKind::close) {
			client->closed = true;
		} else {
			dispatches.push_back(std::move(output));
		}
	}
}

inline void open_map_client(MapHub* hub, MapClient* client, double now) {
	std::vector<SessionOutput> outputs = client->session.open(now);
	std::vector<SessionOutput> dispatches;
	take_session_outputs(client, outputs, dispatches);
	hub->clients.push_back(client);
}

inline void close_map_client(MapHub* hub, MapClient* client) {
	client->closed = true;
	for (size_t index = 0; index < hub->clients.size(); index++) {
		if (hub->clients[index] == client) {
			hub->clients.erase(hub->clients.begin() + static_cast<std::ptrdiff_t>(index));
			return;
		}
	}
}

// Sends every event past the last one sent to every connected session, in order. One pass runs at a time;
// a call that arrives during a pass asks for another, so no event waits for the next action.
inline Future<Void> publish_map_events(MapHub* hub) {
	if (hub->publishing) {
		hub->publish_again = true;
		co_return;
	}
	hub->publishing = true;
	bool again = true;
	while (again) {
		hub->publish_again = false;
		std::string begin = netphys::releng::encodeTuple({ "msf", "event", decimal_text(hub->last_event + 1, 20) });
		std::string end = netphys::releng::strinc(netphys::releng::encodeTuple({ "msf", "event" }));
		Transaction transaction(hub->database);
		MapTransaction reader{ &transaction, hub->prefix };
		netphys::RangeResult rows;
		for (;;) {
			int failure = 0;
			try {
				netphys::RangeResult read = co_await reader.getRange(begin, end, 1000);
				rows = std::move(read);
				break;
			} catch (Error& error) {
				if (error.code() == error_code_actor_cancelled) {
					hub->publishing = false;
					throw;
				}
				failure = error.code();
			}
			co_await reader.onError(failure);
		}
		for (const netphys::KeyValue& row : rows) {
			// The key ends in the sequence's twenty digits and the element's closing zero.
			if (row.key.size() < 21) {
				continue;
			}
			uint64_t sequence = 0;
			for (size_t digit = row.key.size() - 21; digit < row.key.size() - 1; digit++) {
				sequence = sequence * 10 + static_cast<uint64_t>(row.key[digit] - '0');
			}
			hub->last_event = sequence;
			bool dropped = hub->plant == "drop_second_event" && hub->events_pushed == 1;
			hub->events_pushed++;
			if (dropped) {
				continue;
			}
			for (MapClient* client : hub->clients) {
				std::vector<SessionOutput> outputs = client->session.push("refresh", row.value);
				std::vector<SessionOutput> dispatches;
				take_session_outputs(client, outputs, dispatches);
			}
		}
		again = hub->publish_again || rows.size() >= 1000;
	}
	hub->publishing = false;
	co_return;
}

// Sends an action on to the upstream origin over the client's own session there. What the upstream pushes
// for that client is relayed to it as it arrives, beside this map's own events.
inline Future<std::string> forward_map_action(MapHub* hub,
                                              MapClient* client,
                                              std::string action,
                                              std::string data_json) {
	UpstreamRelay relay = [client, hub](const std::string& event) {
		if (hub->plant == "drop_relay") {
			return;
		}
		std::vector<SessionOutput> outputs = client->session.push("refresh", event);
		std::vector<SessionOutput> dispatches;
		take_session_outputs(client, outputs, dispatches);
	};
	std::string answer = co_await forward_upstream_action(hub->upstream, client->upstream, relay, action, data_json);
	co_return answer;
}

// Takes in whatever the upstream has pushed for each client since it last heard from it. Call with the
// hub's tick: a client that asks nothing must still be told what changed upstream.
inline Future<Void> poll_map_upstream(MapHub* hub) {
	if (hub->upstream == nullptr) {
		co_return;
	}
	std::vector<MapClient*> clients = hub->clients;
	for (MapClient* client : clients) {
		if (client->upstream == nullptr || client->upstream->failed) {
			continue;
		}
		UpstreamRelay relay = [client, hub](const std::string& event) {
			if (hub->plant == "drop_relay") {
				return;
			}
			std::vector<SessionOutput> outputs = client->session.push("refresh", event);
			std::vector<SessionOutput> dispatches;
			take_session_outputs(client, outputs, dispatches);
		};
		co_await turn_upstream_session(client->upstream, relay);
	}
	co_return;
}

// A file of the map. The value under ("msf","file",path) is the content type, a line feed, then the bytes.
// A file this map does not hold is the upstream's, when there is one.
inline Future<UpstreamFile> serve_map_file(MapHub* hub, HttpRequest request) {
	UpstreamFile file;
	file.status = 404;
	if (request.method != "GET") {
		file.status = 405;
		co_return file;
	}
	if (hub->upstream != nullptr && hub->plant == "upstream_first") {
		UpstreamFile theirs = co_await fetch_upstream_file(hub->upstream, request.target);
		if (theirs.status == 200) {
			co_return theirs;
		}
	}
	std::string key = netphys::releng::encodeTuple({ "msf", "file", request.path });
	Transaction transaction(hub->database);
	MapTransaction reader{ &transaction, hub->prefix };
	std::optional<std::string> held;
	for (;;) {
		int failure = 0;
		try {
			std::optional<std::string> read = co_await reader.get(key);
			held = std::move(read);
			break;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error.code();
		}
		co_await reader.onError(failure);
	}
	if (held.has_value()) {
		size_t line = held.value().find('\n');
		file.status = 200;
		file.content_type = held.value().substr(0, line);
		file.body = line == std::string::npos ? std::string() : held.value().substr(line + 1);
		co_return file;
	}
	if (hub->upstream != nullptr) {
		UpstreamFile theirs = co_await fetch_upstream_file(hub->upstream, request.target);
		co_return theirs;
	}
	co_return file;
}

// The index of the object an action acts on, and its class: what decides whether this hub holds it.
// Returns false for an action that names none (which is then run here).
inline bool action_target(std::string_view action, const MapRequest& request, uint16_t& object_class, int64_t& index) {
	struct Handler {
		const char* prefix;
		uint16_t object_class;
		const char* parameter;
	};
	static const Handler handlers[] = { { "RMRoot:", 70, "twRMRootIx" },
		                                { "RMCObject:", 71, "twRMCObjectIx" },
		                                { "RMTObject:", 72, "twRMTObjectIx" },
		                                { "RMPObject:", 73, "twRMPObjectIx" } };
	for (const Handler& handler : handlers) {
		if (action.rfind(handler.prefix, 0) != 0) {
			continue;
		}
		for (const MapField& field : request.fields) {
			if (field.name == handler.parameter && field.kind == MAP_FIELD_NUMBER && field.is_integer) {
				object_class = handler.object_class;
				index = field.integer;
				return true;
			}
		}
	}
	return false;
}

// Runs one action for one session and returns its answer. `has_identifier` says the client wants the answer
// and will repeat the request under `identifier` until it has it.
inline Future<std::string> run_map_request(MapHub* hub,
                                           MapClient* client,
                                           std::string action,
                                           std::string argument,
                                           bool has_argument,
                                           bool has_identifier,
                                           uint64_t identifier) {
	std::string data = "{}";
	if (hub->plant == "no_replay") {
		// The planted defect, in full: no kept answer here either, so a repeated request runs again.
		has_identifier = false;
	}
	// An action whose name begins "msf:" is the host's own (the seed) and is not for a socket to ask.
	if ((has_argument && !normalize_action_data(argument, data)) || action.rfind("msf:", 0) == 0) {
		co_return std::string("{\"nResult\":-1}");
	}
	MapRequest request;
	if (!map_request_from_json(action, data, client->persona, request)) {
		co_return std::string(MAP_FAILED_RESULT);
	}
	std::string done_key =
	    netphys::releng::encodeTuple({ "msf", "done", client->session.identifier(), decimal_text(identifier, 20) });
	uint16_t target_class = 0;
	int64_t target_index = 0;
	bool has_target = action_target(action, request, target_class, target_index);

	Transaction transaction(hub->database);
	MapTransaction writer{ &transaction, hub->prefix };
	for (;;) {
		int failure = 0;
		try {
			if (has_identifier) {
				std::optional<std::string> done = co_await writer.get(done_key);
				if (done.has_value()) {
					co_return done.value();
				}
			}
			if (hub->upstream != nullptr && has_target && target_index > 0) {
				// The overlay's one rule: what this map holds, it answers; everything else is the upstream's.
				std::optional<std::string> held = co_await writer.get(
				    netphys::releng::encodeTuple({ "msf",
				                                   "object",
				                                   decimal_text(target_class, 2),
				                                   decimal_text(static_cast<uint64_t>(target_index), 20) }));
				bool forward = !held.has_value() || hub->plant == "forward_everything";
				if (hub->plant == "upstream_first") {
					// The planted defect: the upstream is asked first and its answer taken when it has one.
					std::string theirs = co_await forward_map_action(hub, client, action, data);
					if (theirs.rfind("{\"nResult\":0", 0) == 0) {
						co_return theirs;
					}
					forward = false;
				}
				if (forward) {
					hub->actions_forwarded++;
					std::string answer = co_await forward_map_action(hub, client, action, data);
					co_return answer;
				}
			}
			hub->actions_run++;
			MapOutcome outcome = co_await run_map_action(writer, hub->guest, request, hub->limits);
			if (!outcome.writes.empty()) {
				if (has_identifier) {
					writer.set(done_key, outcome.result);
				}
				co_await writer.commit();
			}
			co_return outcome.result;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error.code();
		}
		co_await writer.onError(failure);
	}
}

inline std::string login_answer(MapHub* hub, MapClient* client, const std::string& argument, bool has_argument) {
	std::string data;
	rapidjson::Document document;
	if (has_argument && normalize_action_data(argument, data)) {
		document.Parse(data.data(), data.size());
	}
	if (!document.IsObject() || !document.HasMember("acToken64U_RP1") || !document["acToken64U_RP1"].IsString()) {
		return "{\"nResult\":-1}";
	}
	std::string token(document["acToken64U_RP1"].GetString(), document["acToken64U_RP1"].GetStringLength());
	if (hub->admin_key.empty() || token != hub->admin_key) {
		return "{\"nResult\":-1}";
	}
	client->persona = 1;
	std::string answer = "{\"nResult\":0,\"sSessionToken\":";
	append_json_string(answer, token);
	answer += "}";
	return answer;
}

// Takes one Engine.IO packet a carrier received for `client`, and does what it asks.
inline Future<Void> dispatch_map_packet(MapHub* hub, MapClient* client, std::string packet, double now) {
	std::vector<SessionOutput> outputs = client->session.on_packet(packet, now);
	std::vector<SessionOutput> dispatches;
	take_session_outputs(client, outputs, dispatches);
	for (SessionOutput& request : dispatches) {
		std::string answer;
		if (request.action == "login") {
			answer = login_answer(hub, client, request.argument, request.has_argument);
			if (hub->upstream != nullptr) {
				// Logged in here, there, or both: the answer is success if either took the key.
				std::string login_data = "{}";
				if (request.has_argument) {
					normalize_action_data(request.argument, login_data);
				}
				std::string theirs = co_await forward_map_action(hub, client, "login", login_data);
				if (answer == "{\"nResult\":-1}" && theirs.rfind("{\"nResult\":0", 0) == 0) {
					answer = theirs;
				}
			}
		} else if (request.action == "logout") {
			client->persona = 0;
			answer = "{\"nResult\":0}";
		} else {
			std::string result = co_await run_map_request(hub,
			                                              client,
			                                              request.action,
			                                              request.argument,
			                                              request.has_argument,
			                                              request.wants_acknowledgement,
			                                              request.acknowledgement_identifier);
			answer = std::move(result);
		}
		if (request.wants_acknowledgement) {
			std::vector<SessionOutput> answered = client->session.complete(request.acknowledgement_identifier, answer);
			std::vector<SessionOutput> none;
			take_session_outputs(client, answered, none);
		}
		co_await publish_map_events(hub);
	}
	co_return;
}

// The ping and the timeout of every session. Call about once a second.
inline void tick_map_hub(MapHub* hub, double now) {
	for (MapClient* client : hub->clients) {
		std::vector<SessionOutput> outputs = client->session.on_tick(now);
		std::vector<SessionOutput> dispatches;
		take_session_outputs(client, outputs, dispatches);
	}
}

} // namespace spatial_fabric

#endif

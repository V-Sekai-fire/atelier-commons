/*
 * map_dispatch.h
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

// From a session to the map guest and back: the part both carriers share and neither owns.
//
// A hub is one process's hold on one map: a database, a key prefix, the guest, and the sessions connected
// through this process. Any number of hubs, in any number of processes, may serve the same map. What they
// share is in the cluster and nowhere else:
//
//  - An action is one transaction. It reads the map, writes the map, appends its events to the event log
//    and records its answer, or does none of these.
//  - The event log is keyed by versionstamp, so its order is the order the cluster committed in. Each hub's
//    EventFollower watches the log's head and reads on from where it was, so a session hears of a change
//    whichever hub's client made it.
//  - A request that asks for an answer is run at most once however the commit goes, and however often the
//    client repeats it. Its answer is written under ("msf","done",session,id) in the transaction that runs
//    it, and every attempt looks there first. An answer longer than a value is kept in parts.
//
// Every actor here is a state machine with a mailbox (state_machine.h). A carrier puts the packets of a
// session in the session's mailbox and is handed the packets to send back.
//
// With an upstream origin set, the hub is an overlay over it: an action on an object the hub holds is run
// here, and every other action is forwarded and its answer passed back. See upstream_origin.h.
#ifndef FDBSERVER_SPATIAL_FABRIC_MAP_DISPATCH_H
#define FDBSERVER_SPATIAL_FABRIC_MAP_DISPATCH_H

#include "fdbserver/spatial_fabric/map_host.h"
#include "fdbserver/spatial_fabric/session.h"
#include "fdbserver/spatial_fabric/state_machine.h"
#include "fdbserver/spatial_fabric/upstream_origin.h"

#include "fdbclient/NativeAPI.h"
#include "flow/flow.h"

#include <cmath>
#include <cstdint>
#include <cstdio>
#include <memory>
#include <string>
#include <string_view>
#include <vector>

namespace spatial_fabric {

inline std::string decimal_text(uint64_t value, int width) {
	char text[32];
	std::snprintf(text, sizeof(text), "%0*llu", width, static_cast<unsigned long long>(value));
	return text;
}

// What `observe` is told of an action. A credential must not reach a log, so nothing a client wrote is in it:
// not the argument, whose bytes alone are counted, and not a name that is no action of the map's. Of a login the
// answer is left out too, because it holds the session's token.
inline std::string observed_action(std::string_view action, size_t argument_bytes, std::string_view answer) {
	if (action == "login") {
		return std::string("action login -> ") + (answer.rfind("{\"nResult\":0,", 0) == 0 ? "taken" : "refused");
	}
	bool known = action == "logout" || action == "subscribe" || action == "unsubscribe";
	for (std::string_view handler : { "RMRoot:", "RMCObject:", "RMTObject:", "RMPObject:" }) {
		known = known || action.rfind(handler, 0) == 0;
	}
	std::string told = "action ";
	told += known ? action.substr(0, 64) : std::string_view("(unknown)");
	told += " with " + std::to_string(argument_bytes) + " bytes -> ";
	told += answer.substr(0, 120);
	return told;
}

struct LogRow {
	std::string place; // the commit's ten bytes and the event's two
	std::string text;
};

// Follows the map's event log for the sessions of one hub.
class EventFollower {
public:
	// waiting: a watch is on the log's head. reading: the log is being read on from `after`.
	enum class State { waiting, reading };
	enum class EventKind { changed, sync, join, leave, read };
	struct Event {
		EventKind kind = EventKind::changed;
		int64_t version = 0; // sync: the version the log must be read through. read: the version it was read at.
		uint64_t session = 0;
		Address<SocketIoServer::Event> mailbox; // join
		std::vector<LogRow> rows; // read: what was appended past `after`, in order
		std::string place; // read: where the log ended, when the follower had not yet a place in it
	};
	enum class ActionKind { read, deliver };
	struct Action {
		ActionKind kind = ActionKind::read;
		bool placed = false; // read: `after` is a place; otherwise only find where the log ends
		std::string after;
		Address<SocketIoServer::Event> to; // deliver
		SocketIoServer::Event event;
	};

	State state = State::waiting;
	bool stopped() const { return false; }
	uint64_t events_pushed = 0;
	// A gate's planted defect: the second event is sent to nobody.
	bool plant_drop_second_event = false;

	static bool timer_request(const Action&, int&, double&) { return false; }
	static Event timeout_event(int) { return Event(); }

	std::vector<Action> handle_event(const Event& event) {
		std::vector<Action> actions;
		switch (event.kind) {
		case EventKind::join: {
			sessions.push_back(Listener{ event.session, event.mailbox });
			// What was appended before now is not this session's to hear.
			actions.push_back(deliver(event.mailbox, through_event()));
			return actions;
		}
		case EventKind::leave:
			for (size_t index = 0; index < sessions.size(); index++) {
				if (sessions[index].session == event.session) {
					sessions.erase(sessions.begin() + static_cast<std::ptrdiff_t>(index));
					break;
				}
			}
			return actions;
		case EventKind::sync:
			// Already read that far: the sessions were told so when it was.
			if (event.version <= through) {
				return actions;
			}
			[[fallthrough]];
		case EventKind::changed: {
			state = State::reading;
			Action read;
			read.kind = ActionKind::read;
			read.placed = placed;
			read.after = after;
			actions.push_back(std::move(read));
			return actions;
		}
		case EventKind::read:
			break;
		}
		if (!placed) {
			placed = true;
			after = event.place;
		}
		for (const LogRow& row : event.rows) {
			after = row.place;
			bool dropped = plant_drop_second_event && events_pushed == 1;
			events_pushed++;
			if (dropped) {
				continue;
			}
			SocketIoServer::Event told;
			told.kind = SocketIoServer::EventKind::log_event;
			told.place = row.place;
			told.text = row.text;
			for (const Listener& listener : sessions) {
				actions.push_back(deliver(listener.mailbox, told));
			}
		}
		if (event.version > through) {
			through = event.version;
		}
		for (const Listener& listener : sessions) {
			actions.push_back(deliver(listener.mailbox, through_event()));
		}
		state = State::waiting;
		return actions;
	}

private:
	struct Listener {
		uint64_t session;
		Address<SocketIoServer::Event> mailbox;
	};

	static Action deliver(Address<SocketIoServer::Event> to, SocketIoServer::Event event) {
		Action action;
		action.kind = ActionKind::deliver;
		action.to = std::move(to);
		action.event = std::move(event);
		return action;
	}

	SocketIoServer::Event through_event() const {
		SocketIoServer::Event event;
		event.kind = SocketIoServer::EventKind::log_through;
		event.version = through;
		return event;
	}

	std::vector<Listener> sessions;
	bool placed = false;
	std::string after;
	int64_t through = 0;
};

// Wakes the follower when the log's head has changed. A watch that fails is tried again after a pause, by way
// of a read that sets another.
inline Future<Void> notify_log_changed(Future<Void> changed, PromiseStream<EventFollower::Event> mailbox) {
	bool failed = false;
	try {
		co_await changed;
	} catch (Error& error) {
		if (error.code() == error_code_actor_cancelled) {
			throw;
		}
		failed = true;
	}
	if (failed) {
		co_await delay(1.0);
	}
	mailbox.send(EventFollower::Event());
	co_return;
}

struct MapHub {
	Database database;
	std::string prefix;
	std::vector<uint8_t> guest;
	std::string admin_key;
	MapLimits limits;
	UpstreamOrigin* upstream = nullptr; // null: this map stands alone
	// Told of every file asked for and every action run, with how it was answered. May be unset.
	Address<std::string> observe;

	EventFollower follower;
	PromiseStream<EventFollower::Event> follower_mailbox;
	Future<Void> follower_actor;
	Future<Void> watching;
	bool started = false;
	uint64_t next_session = 0;

	// What the gates count, and the defects they plant. Empty in service.
	std::string plant;
	uint64_t actions_run = 0;
	uint64_t actions_forwarded = 0;

	MapHub() = default;
	MapHub(const MapHub&) = delete;
	~MapHub() {
		watching.cancel();
		follower_actor.cancel();
	}

	void start() {
		if (started) {
			return;
		}
		started = true;
		follower.plant_drop_second_event = plant == "drop_second_event";
		follower_actor = run_state_machine(&follower, follower_mailbox.getFuture(), this);
		// The first read only finds where the log ends, and sets the watch.
		follower_mailbox.send(EventFollower::Event());
	}

	Future<Void> perform(const EventFollower::Action& action, std::vector<EventFollower::Event>& next) {
		if (action.kind == EventFollower::ActionKind::deliver) {
			action.to(action.event);
			co_return;
		}
		EventFollower::Event read;
		read.kind = EventFollower::EventKind::read;
		const std::string log = map_event_log_prefix();
		Transaction transaction(database);
		MapTransaction reader{ &transaction, prefix };
		for (;;) {
			int failure = 0;
			try {
				read.rows.clear();
				Key head_key = reader.full_key(map_event_head_key());
				Optional<Value> head = co_await transaction.get(head_key);
				if (!action.placed) {
					// Past every event of the head's commit: its two-byte numbers are all below this.
					read.place = head.present() ? head.get().toString().substr(0, LOG_PLACE_BYTES) + "\xff\xff"
					                            : std::string(LOG_PLACE_BYTES + 2, '\0');
				} else {
					std::string begin = log + action.after + '\0';
					const std::string end = netphys::releng::strinc(log);
					for (;;) {
						netphys::RangeResult rows = co_await reader.getRange(begin, end, 1000);
						for (netphys::KeyValue& row : rows) {
							if (row.key.size() == log.size() + LOG_PLACE_BYTES + 2) {
								read.rows.push_back(LogRow{ row.key.substr(log.size()), std::move(row.value) });
							}
							begin = row.key + '\0';
						}
						if (rows.size() < 1000) {
							break;
						}
					}
				}
				Version version = co_await transaction.getReadVersion();
				read.version = version;
				if (plant != "no_watch") {
					// Set against the head as this read saw it, so nothing appended since can be missed.
					Future<Void> changed = transaction.watch(makeReference<Watch>(head_key, head));
					co_await transaction.commit();
					watching = notify_log_changed(changed, follower_mailbox);
				}
				break;
			} catch (Error& error) {
				if (error.code() == error_code_actor_cancelled) {
					throw;
				}
				failure = error.code();
			}
			co_await reader.onError(failure);
		}
		next.push_back(std::move(read));
		co_return;
	}
};

// The most bytes this map puts in one value, below FoundationDB's 100,000: a file or an answer longer than that is
// kept in parts.
constexpr size_t MAP_PART_BYTES = 80000;

// A file of the map. The value under ("msf","file",path) is the content type, a line feed, then the bytes, or
// the first of them: a file too long for one value goes on under ("msf","file_part",path,number), in order.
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
	const std::string parts = netphys::releng::encodeTuple({ "msf", "file_part", request.path });
	for (;;) {
		int failure = 0;
		try {
			std::optional<std::string> read = co_await reader.get(key);
			held = std::move(read);
			if (held.has_value()) {
				std::string begin = parts;
				for (;;) {
					netphys::RangeResult rows = co_await reader.getRange(begin, netphys::releng::strinc(parts), 16);
					for (const netphys::KeyValue& row : rows) {
						held.value() += row.value;
						begin = row.key + '\0';
					}
					if (rows.size() < 16) {
						break;
					}
				}
			}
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
		if (hub->observe) {
			// The path without the query, which can hold a token.
			hub->observe("forwarded " + request.path + " -> " + std::to_string(theirs.status) + " " +
			             theirs.content_type + " " + std::to_string(theirs.body.size()) + " bytes");
		}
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

// The server end of one session at a hub: the two machines of session.h, each with its actor and mailbox.
// The carrier calls `start` when it is up and `deliver` with each packet that arrives, and is handed what to
// send through `transmit`.
struct MapSession {
	MapHub* hub;
	uint64_t number = 0;
	std::string name; // names the session's kept answers
	EngineIoServer engine;
	SocketIoServer socket;
	PromiseStream<EngineIoServer::Event> engine_mailbox;
	PromiseStream<SocketIoServer::Event> socket_mailbox;
	Address<std::string> transmit; // Engine.IO packets, to the carrier
	Address<bool> closed; // told once, when the session is over; may be unset
	std::shared_ptr<UpstreamSession> upstream; // this client's own session at the upstream origin, once it needs one
	Future<Void> engine_actor;
	Future<Void> socket_actor;
	bool started = false;

	MapSession(MapHub* hub, std::string engine_identifier, std::string socket_identifier, SessionOptions options)
	  : hub(hub), name(engine_identifier), engine(engine_identifier, options), socket(socket_identifier, options) {}
	MapSession(const MapSession&) = delete;
	~MapSession() {
		if (started) {
			EventFollower::Event leave;
			leave.kind = EventFollower::EventKind::leave;
			leave.session = number;
			hub->follower_mailbox.send(leave);
		}
		socket_actor.cancel();
		engine_actor.cancel();
	}

	void start() {
		if (started) {
			return;
		}
		started = true;
		hub->start();
		number = hub->next_session++;
		engine_actor = run_state_machine(&engine, engine_mailbox.getFuture(), this);
		socket_actor = run_state_machine(&socket, socket_mailbox.getFuture(), this);
		EventFollower::Event join;
		join.kind = EventFollower::EventKind::join;
		join.session = number;
		PromiseStream<SocketIoServer::Event> to_socket = socket_mailbox;
		join.mailbox = [to_socket](SocketIoServer::Event event) mutable { to_socket.send(std::move(event)); };
		hub->follower_mailbox.send(join);
		EngineIoServer::Event up;
		up.kind = EngineIoServer::EventKind::carrier_up;
		engine_mailbox.send(up);
	}

	void deliver(std::string packet) {
		EngineIoServer::Event event;
		event.kind = EngineIoServer::EventKind::packet;
		event.text = std::move(packet);
		engine_mailbox.send(event);
	}

	void to_engine(EngineIoServer::EventKind kind, std::string text) {
		EngineIoServer::Event event;
		event.kind = kind;
		event.text = std::move(text);
		engine_mailbox.send(event);
	}

	Future<Void> perform(const EngineIoServer::Action& action, std::vector<EngineIoServer::Event>&) {
		switch (action.kind) {
		case EngineIoServer::ActionKind::transmit:
			if (transmit) {
				transmit(action.text);
			}
			break;
		case EngineIoServer::ActionKind::message: {
			SocketIoServer::Event event;
			event.kind = SocketIoServer::EventKind::message;
			event.text = action.text;
			socket_mailbox.send(event);
			break;
		}
		case EngineIoServer::ActionKind::closed:
			socket_mailbox.send(SocketIoServer::Event());
			if (closed) {
				closed(true);
			}
			break;
		case EngineIoServer::ActionKind::timer:
			break;
		}
		return Void();
	}

	Future<Void> perform(const SocketIoServer::Action& action, std::vector<SocketIoServer::Event>& next);
};

struct RequestOutcome {
	std::string answer;
	std::string place; // where the answer goes in the event log's order; empty when it has no place there
	int64_t version = 0;
	bool forwarded = false; // the upstream gave it
};

// The place of an answer that changed nothing: after every event committed at or before the version it read.
inline Future<Void> place_at_read(Transaction* transaction, RequestOutcome* outcome) {
	Version read = co_await transaction->getReadVersion();
	uint64_t next = static_cast<uint64_t>(read) + 1;
	outcome->place.assign(LOG_PLACE_BYTES, '\0');
	for (int byte = 0; byte < 8; byte++) {
		outcome->place[byte] = static_cast<char>((next >> (8 * (7 - byte))) & 0xFF);
	}
	outcome->version = read;
	co_return;
}

// A long answer is more than one value holds, so it is kept in parts: the first under `done_key`, and each after it
// under that key with the part's number as one more element, which sorts them in order right behind it.
inline void keep_answer(MapTransaction& writer,
                        const std::string& done_key,
                        const std::string& answer,
                        size_t part_bytes) {
	writer.set(done_key, answer.substr(0, part_bytes));
	for (size_t offset = part_bytes, number = 1; offset < answer.size(); offset += part_bytes, number++) {
		writer.set(done_key + netphys::releng::encodeTuple({ decimal_text(number, 20) }),
		           answer.substr(offset, part_bytes));
	}
}

// The answer kept under `done_key`, or nothing.
inline Future<std::optional<std::string>> kept_answer(MapTransaction* reader, std::string done_key) {
	std::optional<std::string> answer;
	const std::string end = netphys::releng::strinc(done_key);
	std::string begin = done_key;
	for (;;) {
		netphys::RangeResult rows = co_await reader->getRange(begin, end, 16);
		for (const netphys::KeyValue& row : rows) {
			answer = answer.value_or(std::string()) + row.value;
			begin = row.key + '\0';
		}
		if (rows.size() < 16) {
			co_return answer;
		}
	}
}

// Waits as the error asks before the transaction is tried again. False when trying again would fail the same way.
inline Future<bool> may_retry(MapTransaction* transaction, int failure) {
	try {
		co_await transaction->onError(failure);
	} catch (Error& error) {
		if (error.code() == error_code_actor_cancelled) {
			throw;
		}
		TraceEvent(SevWarnAlways, "SpatialFabricNotCommitted").error(error);
		co_return false;
	}
	co_return true;
}

// Keeps the answer the upstream gave, so that the request, if the client repeats it, is not forwarded again.
// It is a transaction of its own, after the fact: an upstream cannot be made part of this map's commit. An answer
// that cannot be kept is still the client's: the upstream has already done what it says.
inline Future<Void> keep_forwarded_answer(MapHub* hub, std::string done_key, std::string answer) {
	Transaction transaction(hub->database);
	MapTransaction writer{ &transaction, hub->prefix };
	for (;;) {
		int failure = 0;
		try {
			// The planted defect: one value, however long.
			keep_answer(writer, done_key, answer, hub->plant == "whole_answers" ? answer.size() : MAP_PART_BYTES);
			co_await writer.commit();
			co_return;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error.code();
		}
		bool again = co_await may_retry(&writer, failure);
		if (!again) {
			co_return;
		}
	}
}

// Sends an action on to the upstream origin over the session's own session there. What the upstream pushes
// for that client is put in the session's mailbox as it arrives, beside this map's own events.
inline Future<std::string> forward_map_action(MapSession* session, std::string action, std::string data_json) {
	MapHub* hub = session->hub;
	PromiseStream<SocketIoServer::Event> to_socket = session->socket_mailbox;
	bool drop = hub->plant == "drop_relay";
	Address<std::string> relay = [to_socket, drop](std::string text) mutable {
		if (drop) {
			return;
		}
		// An upstream writes as it likes. What is passed on is written as JavaScript would write it.
		std::string written;
		if (!canonical_json(text, written)) {
			return;
		}
		SocketIoServer::Event event;
		event.kind = SocketIoServer::EventKind::relay;
		event.text = std::move(written);
		to_socket.send(event);
	};
	std::string answer = co_await forward_upstream_action(hub->upstream, &session->upstream, relay, action, data_json);
	std::string written;
	if (!canonical_answer(answer, written)) {
		co_return std::string(MAP_FAILED_RESULT);
	}
	co_return written;
}

// How many runs of one action may outlast the age FoundationDB serves reads at. Such a run is started over, for a
// slow moment of the cluster passes; but an action that needs that long needs it every time, so in the end it is
// answered as one that could not be run. An action's answer is all of one version, so it is not read on from a later.
constexpr int MAXIMUM_RUNS_TOO_OLD = 5;

// Runs one action for one session and returns its answer and the answer's place. `has_identifier` says the
// client wants the answer and will repeat the request under `identifier` until it has it.
inline Future<RequestOutcome> run_map_request(MapSession* session,
                                              SocketIoServer::Action asked,
                                              bool hosts_own = false) {
	MapHub* hub = session->hub;
	RequestOutcome outcome;
	std::string data = "{}";
	// The planted defect, in full: no kept answer, so a repeated request runs again.
	bool keeps_answer = asked.has_identifier && hub->plant != "no_replay";
	// An action whose name begins "msf:" is the host's own (the seed, say) and is not for a socket to ask.
	if ((asked.has_argument && !normalize_action_data(asked.argument, data)) ||
	    (!hosts_own && asked.action.rfind("msf:", 0) == 0)) {
		outcome.answer = "{\"nResult\":-1}";
		co_return outcome;
	}
	MapRequest request;
	if (!map_request_from_json(asked.action, data, asked.persona, request)) {
		outcome.answer = MAP_FAILED_RESULT;
		co_return outcome;
	}
	std::string done_key =
	    netphys::releng::encodeTuple({ "msf", "done", session->name, decimal_text(asked.identifier, 20) });
	uint16_t target_class = 0;
	int64_t target_index = 0;
	bool has_target = action_target(asked.action, request, target_class, target_index);

	Transaction transaction(hub->database);
	MapTransaction writer{ &transaction, hub->prefix };
	int runs_too_old = 0;
	for (;;) {
		int failure = 0;
		try {
			if (keeps_answer) {
				std::optional<std::string> done = co_await kept_answer(&writer, done_key);
				if (done.has_value()) {
					outcome.answer = done.value();
					co_await place_at_read(&transaction, &outcome);
					co_return outcome;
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
					std::string theirs = co_await forward_map_action(session, asked.action, data);
					if (theirs.rfind("{\"nResult\":0", 0) == 0) {
						outcome.answer = theirs;
						outcome.forwarded = true;
						co_return outcome;
					}
					forward = false;
				}
				if (forward) {
					hub->actions_forwarded++;
					std::string answer = co_await forward_map_action(session, asked.action, data);
					if (keeps_answer && answer != MAP_FAILED_RESULT) {
						co_await keep_forwarded_answer(hub, done_key, answer);
					}
					outcome.answer = answer;
					outcome.forwarded = true;
					co_return outcome;
				}
			}
			hub->actions_run++;
			MapOutcome ran = co_await run_map_action(writer, hub->guest, request, hub->limits);
			if (!ran.writes.empty() || !ran.events.empty()) {
				if (keeps_answer) {
					keep_answer(writer, done_key, ran.result, MAP_PART_BYTES);
				}
				Future<Standalone<StringRef>> stamp = transaction.getVersionstamp();
				co_await writer.commit();
				Standalone<StringRef> stamped = co_await stamp;
				// Its own events are at this place, and so go after the answer.
				outcome.place = stamped.toString().substr(0, LOG_PLACE_BYTES);
				outcome.version = transaction.getCommittedVersion();
			} else {
				co_await place_at_read(&transaction, &outcome);
			}
			outcome.answer = ran.result;
			co_return outcome;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error.code();
		}
		bool again = failure != error_code_transaction_too_old || ++runs_too_old != MAXIMUM_RUNS_TOO_OLD ||
		             hub->plant == "endless_runs";
		if (again && hub->plant == "unanswered_failure") {
			co_await writer.onError(failure);
		} else if (again) {
			again = co_await may_retry(&writer, failure);
		}
		if (!again) {
			// Nothing of this run was committed.
			outcome = RequestOutcome();
			outcome.answer = MAP_FAILED_RESULT;
			co_return outcome;
		}
	}
}

// True, with the answer, when the key is this map's.
inline bool login_answer(MapHub* hub, const std::string& argument, bool has_argument, std::string& answer) {
	std::string data;
	rapidjson::Document document;
	if (has_argument && normalize_action_data(argument, data)) {
		document.Parse<JAVASCRIPT_PARSE>(data.data(), data.size());
	}
	answer = "{\"nResult\":-1}";
	if (!document.IsObject() || !document.HasMember("acToken64U_RP1") || !document["acToken64U_RP1"].IsString()) {
		return false;
	}
	std::string token(document["acToken64U_RP1"].GetString(), document["acToken64U_RP1"].GetStringLength());
	if (hub->admin_key.empty() || token != hub->admin_key) {
		return false;
	}
	answer = "{\"nResult\":0,\"sSessionToken\":";
	append_json_string(answer, token);
	answer += "}";
	return true;
}

// The read that `subscribe` runs: the `update` of the class the request names, with the request's `twObjectIx`
// as its index. The class is a number, and its text is none. False when it names none of the four classes. On a
// map that stands alone the reads of a celestial and a terrestrial object go to the guest under names of the
// host's own. Over an upstream origin they go by their stock names, and the overlay's rule sends each to
// whichever holds its object.
inline bool subscribe_read(const std::string& data, bool has_upstream, std::string& action, std::string& read_data) {
	struct ClassRead {
		const char* object_class;
		const char* action;
		const char* own_action;
		const char* parameter;
	};
	static const ClassRead reads[] = { { "70", "RMRoot:update", "RMRoot:update", "twRMRootIx" },
		                               { "71", "RMCObject:update", "msf:celestial_update", "twRMCObjectIx" },
		                               { "72", "RMTObject:update", "msf:terrestrial_update", "twRMTObjectIx" },
		                               { "73", "RMPObject:update", "RMPObject:update", "twRMPObjectIx" } };
	rapidjson::Document document;
	document.Parse<JAVASCRIPT_PARSE>(data.data(), data.size());
	if (document.HasParseError() || !document.IsObject()) {
		return false;
	}
	// A name written twice has its last value, as in JavaScript.
	const rapidjson::Value* object_class = nullptr;
	const rapidjson::Value* index = nullptr;
	for (rapidjson::Value::ConstMemberIterator member = document.MemberBegin(); member != document.MemberEnd();
	     ++member) {
		std::string_view name(member->name.GetString(), member->name.GetStringLength());
		if (name == "wClass_Object") {
			object_class = &member->value;
		} else if (name == "twObjectIx") {
			index = &member->value;
		}
	}
	std::string key;
	if (object_class != nullptr && object_class->IsNumber() && std::isfinite(object_class->GetDouble())) {
		key = format_js_number(object_class->GetDouble());
	}
	for (const ClassRead& read : reads) {
		if (key != read.object_class) {
			continue;
		}
		action = has_upstream ? read.action : read.own_action;
		read_data = "{";
		if (index != nullptr) {
			append_json_string(read_data, read.parameter);
			read_data += ':';
			if (!append_canonical_json(read_data, *index)) {
				return false;
			}
		}
		read_data += '}';
		return true;
	}
	return false;
}

inline Future<Void> MapSession::perform(const SocketIoServer::Action& action,
                                        std::vector<SocketIoServer::Event>& next) {
	switch (action.kind) {
	case SocketIoServer::ActionKind::send:
		to_engine(EngineIoServer::EventKind::send, action.text);
		co_return;
	case SocketIoServer::ActionKind::reopen:
		to_engine(EngineIoServer::EventKind::reopen, std::string());
		co_return;
	case SocketIoServer::ActionKind::close:
		to_engine(EngineIoServer::EventKind::close, std::string());
		co_return;
	case SocketIoServer::ActionKind::sync: {
		EventFollower::Event sync;
		sync.kind = EventFollower::EventKind::sync;
		sync.version = action.version;
		hub->follower_mailbox.send(sync);
		co_return;
	}
	case SocketIoServer::ActionKind::run:
		break;
	}
	SocketIoServer::Event done;
	bool forwarded = false;
	done.kind = SocketIoServer::EventKind::done;
	done.has_identifier = action.has_identifier;
	done.identifier = action.identifier;
	if (action.action == "login") {
		bool ours = login_answer(hub, action.argument, action.has_argument, done.text);
		if (ours) {
			done.sets_persona = true;
			done.persona = 1;
		}
		// This map's own key is not sent to another origin. A login this map does not take is the upstream's to judge.
		if (hub->upstream != nullptr && (!ours || hub->plant == "forward_own_key")) {
			std::string login_data = "{}";
			if (action.has_argument) {
				normalize_action_data(action.argument, login_data);
			}
			std::string theirs = co_await forward_map_action(this, "login", login_data);
			forwarded = true;
			if (!ours && theirs.rfind("{\"nResult\":0", 0) == 0) {
				done.text = theirs;
			}
		}
	} else if (action.action == "logout") {
		// The planted defect: the session stays who it was.
		done.sets_persona = hub->plant != "logout_keeps_persona";
		done.persona = 0;
		done.text = "{\"nResult\":0}";
	} else if (action.action == "unsubscribe") {
		// Every session is sent every event, so there is nothing to end.
		done.text = "{\"nResult\":0,\"aResultSet\":[]}";
	} else if (action.action == "subscribe") {
		std::string data = "{}";
		SocketIoServer::Action read = action;
		read.has_argument = true;
		if ((action.has_argument && !normalize_action_data(action.argument, data)) ||
		    !subscribe_read(data, hub->upstream != nullptr, read.action, read.argument)) {
			done.text = "{\"nResult\":-1}";
		} else {
			RequestOutcome outcome = co_await run_map_request(this, read, true);
			forwarded = outcome.forwarded;
			done.version = outcome.version;
			done.place = std::move(outcome.place);
			if (outcome.answer.rfind("{\"nResult\":0,", 0) == 0) {
				// The state goes out as `recover`, and the answer that follows it is empty. The planted defect
				// sends the answer alone.
				done.has_recover = hub->plant != "no_recover";
				done.recover = std::move(outcome.answer);
				done.text = "{\"nResult\":0,\"aResultSet\":[]}";
			} else {
				done.text = std::move(outcome.answer);
			}
		}
	} else {
		RequestOutcome outcome = co_await run_map_request(this, action);
		done.text = std::move(outcome.answer);
		done.version = outcome.version;
		forwarded = outcome.forwarded;
		// The planted defect: an answer is sent the moment it is had, whatever the log has yet to say.
		if (hub->plant != "unordered_answers") {
			done.place = std::move(outcome.place);
		}
	}
	if (hub->observe) {
		// The planted defects: the argument as it came, and the answer as it goes.
		hub->observe(hub->plant == "observe_argument" ? action.action + " " + action.argument.substr(0, 200)
		             : hub->plant == "observe_answer"
		                 ? action.action + " " + done.text.substr(0, 120)
		                 : observed_action(action.action, action.argument.size(), done.text));
	}
	if (forwarded) {
		// What the upstream pushed before it answered is already in the mailbox. The answer goes in behind it, so
		// the client is told of the upstream's changes in the order the upstream made them.
		socket_mailbox.send(std::move(done));
	} else {
		next.push_back(std::move(done));
	}
	co_return;
}

// The rows that hold a file: the first with its content type, and as many parts as its length needs.
inline std::vector<std::pair<std::string, std::string>> map_file_rows(const std::string& path,
                                                                      const std::string& content_type,
                                                                      const std::string& bytes) {
	const size_t part_bytes = MAP_PART_BYTES;
	std::vector<std::pair<std::string, std::string>> rows;
	rows.emplace_back(netphys::releng::encodeTuple({ "msf", "file", path }),
	                  content_type + "\n" + bytes.substr(0, part_bytes));
	for (size_t offset = part_bytes, number = 1; offset < bytes.size(); offset += part_bytes, number++) {
		rows.emplace_back(netphys::releng::encodeTuple({ "msf", "file_part", path, decimal_text(number, 20) }),
		                  bytes.substr(offset, part_bytes));
	}
	return rows;
}

} // namespace spatial_fabric

#endif

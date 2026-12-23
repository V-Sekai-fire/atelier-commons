/*
 * session.h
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

// The server end of one session, as two state machines (state_machine.h), with no carrier in either. A
// WebSocket connection and a WebTransport datagram session both drive these same machines, so the two
// carriers cannot differ in what they answer.
//
//   EngineIoServer   the Engine.IO layer: the open packet, the ping and its timeout, and messages passed up
//   SocketIoServer   the Socket.IO layer: the connect, the requests, and what is sent back in what order
//
// SocketIoServer is where the one order a client sees is made. It runs one request at a time. A request's
// answer comes back with its place in the map's event log, and is held until every event before that place
// has been sent; an event at or past that place is sent after it. So a client is never told of a change
// after an answer that already showed it, nor shown an answer older than a change it was already told of.
//
// The carrier may deliver a packet twice, or not at all. A request that arrives again is run again like any
// other, and what makes that safe is not here: the answer to a request that wrote is kept in the cluster with
// what it wrote, and the repeat is given that answer (map_dispatch.h).
#ifndef FDBSERVER_SPATIAL_FABRIC_SESSION_H
#define FDBSERVER_SPATIAL_FABRIC_SESSION_H

#include "fdbserver/spatial_fabric/engine_io.h"
#include "fdbserver/spatial_fabric/socket_io.h"

#include <cstdint>
#include <deque>
#include <string>
#include <string_view>
#include <vector>

namespace spatial_fabric {

struct SessionOptions {
	uint32_t ping_interval_milliseconds = 25000;
	uint32_t ping_timeout_milliseconds = 20000;
	uint32_t maximum_payload = 1000000;
	// For a carrier that can lose packets. A client that has not seen the open packet sends its connect anyway,
	// and every connect is then answered with the open packet first. A ping that may be lost, or its pong, is
	// sent again until something is heard, and anything heard from the client is taken for the pong.
	bool lossy_carrier = false;
	uint32_t ping_again_milliseconds = 1000;
};

class EngineIoServer {
public:
	// waiting: the carrier is not up. open: nothing is owed. awaiting_pong: a ping is out.
	enum class State { waiting, open, awaiting_pong, closed };
	enum class EventKind { carrier_up, packet, send, reopen, ping_due, ping_again, pong_due, close };
	struct Event {
		EventKind kind = EventKind::close;
		std::string text; // packet: one Engine.IO packet from the carrier. send: a message's data to send.
	};
	// transmit: a packet for the carrier. message: a message's data for the layer above. closed: this session
	// is over, said once.
	enum class ActionKind { transmit, message, closed, timer };
	struct Action {
		ActionKind kind = ActionKind::closed;
		std::string text;
		int timer = 0;
		double seconds = 0;
	};
	enum Timer { PING_TIMER = 1, PONG_TIMER = 2, PING_AGAIN_TIMER = 3 };

	EngineIoServer(std::string identifier, SessionOptions options)
	  : identifier(std::move(identifier)), options(options) {}

	State state = State::waiting;
	bool stopped() const { return state == State::closed; }

	static bool timer_request(const Action& action, int& timer, double& seconds) {
		timer = action.timer;
		seconds = action.seconds;
		return action.kind == ActionKind::timer;
	}

	static Event timeout_event(int timer) {
		Event event;
		event.kind = timer == PING_TIMER         ? EventKind::ping_due
		             : timer == PING_AGAIN_TIMER ? EventKind::ping_again
		                                         : EventKind::pong_due;
		return event;
	}

	std::vector<Action> handle_event(const Event& event) {
		std::vector<Action> actions;
		if (state == State::closed) {
			return actions;
		}
		switch (event.kind) {
		case EventKind::carrier_up:
			if (state == State::waiting) {
				state = State::open;
				actions.push_back(transmit(open_packet()));
				actions.push_back(start(PING_TIMER, options.ping_interval_milliseconds / 1000.0));
			}
			return actions;
		case EventKind::close:
			return close(actions);
		case EventKind::reopen:
			if (state != State::waiting) {
				actions.push_back(transmit(open_packet()));
			}
			return actions;
		case EventKind::send:
			if (state != State::waiting) {
				actions.push_back(transmit(encode_engine_io_packet(EngineIoType::message, event.text)));
			}
			return actions;
		case EventKind::ping_due:
			// The server is the one that pings in protocol 4. A ping is not sent over one still unanswered.
			actions.push_back(start(PING_TIMER, options.ping_interval_milliseconds / 1000.0));
			if (state == State::open) {
				state = State::awaiting_pong;
				actions.push_back(transmit(encode_engine_io_packet(EngineIoType::ping, "")));
				actions.push_back(start(PONG_TIMER, options.ping_timeout_milliseconds / 1000.0));
				if (options.lossy_carrier) {
					actions.push_back(start(PING_AGAIN_TIMER, options.ping_again_milliseconds / 1000.0));
				}
			}
			return actions;
		case EventKind::ping_again:
			if (state == State::awaiting_pong) {
				actions.push_back(transmit(encode_engine_io_packet(EngineIoType::ping, "")));
				actions.push_back(start(PING_AGAIN_TIMER, options.ping_again_milliseconds / 1000.0));
			}
			return actions;
		case EventKind::pong_due:
			if (state == State::awaiting_pong) {
				return close(actions);
			}
			return actions;
		case EventKind::packet:
			break;
		}
		if (state == State::waiting) {
			return actions;
		}
		EngineIoPacket packet;
		if (event.text.size() > options.maximum_payload || !parse_engine_io_packet(event.text, packet)) {
			return close(actions);
		}
		if (state == State::awaiting_pong && (options.lossy_carrier || packet.type == EngineIoType::pong)) {
			state = State::open;
			actions.push_back(start(PONG_TIMER, -1));
			actions.push_back(start(PING_AGAIN_TIMER, -1));
		}
		switch (packet.type) {
		case EngineIoType::pong:
			return actions;
		case EngineIoType::ping:
			// A probe of this carrier.
			actions.push_back(transmit(encode_engine_io_packet(EngineIoType::pong, packet.data)));
			return actions;
		case EngineIoType::close:
			return close(actions);
		case EngineIoType::message: {
			Action message;
			message.kind = ActionKind::message;
			message.text = std::move(packet.data);
			actions.push_back(std::move(message));
			return actions;
		}
		default:
			return actions;
		}
	}

private:
	static Action transmit(std::string packet) {
		Action action;
		action.kind = ActionKind::transmit;
		action.text = std::move(packet);
		return action;
	}

	static Action start(int timer, double seconds) {
		Action action;
		action.kind = ActionKind::timer;
		action.timer = timer;
		action.seconds = seconds;
		return action;
	}

	std::vector<Action>& close(std::vector<Action>& actions) {
		state = State::closed;
		Action action;
		action.kind = ActionKind::closed;
		actions.push_back(std::move(action));
		return actions;
	}

	std::string open_packet() const {
		return encode_engine_io_open(
		    identifier, options.ping_interval_milliseconds, options.ping_timeout_milliseconds, options.maximum_payload);
	}

	std::string identifier;
	SessionOptions options;
};

// A place in the map's event log is the ten bytes of a versionstamp, which order as the commits did. An
// event's place has two more bytes, its number among the events of its commit.
constexpr size_t LOG_PLACE_BYTES = 10;

class SocketIoServer {
public:
	// awaiting_connect: the client has not connected to the namespace. idle: nothing is being run.
	// running: a request is being run. releasing: its answer is held for the events before it.
	enum class State { awaiting_connect, idle, running, releasing, closed };
	enum class EventKind { message, done, log_event, log_through, relay, engine_closed };
	struct Event {
		EventKind kind = EventKind::engine_closed;
		// message: a Socket.IO packet. done: the answer, JSON. log_event, relay: an event's text.
		std::string text;
		// log_event: the event's place. done: the place the answer goes before; empty for an answer that has no
		// place in this map's log.
		std::string place;
		// log_through: every event committed at or before this version has been put in this mailbox.
		// done: the version the log must have been read through before the answer may go.
		int64_t version = 0;
		bool has_identifier = false;
		uint64_t identifier = 0;
		bool sets_persona = false;
		int64_t persona = 0;
		// done: an object's state, sent as `recover` just before the answer.
		bool has_recover = false;
		std::string recover;
	};
	// send: a Socket.IO packet for the layer below. reopen: send the open packet again. run: run a request and
	// come back with `done`. sync: ask for the log to be read through `version`. close: end the session.
	enum class ActionKind { send, reopen, run, sync, close };
	struct Action {
		ActionKind kind = ActionKind::close;
		std::string text;
		std::string action;
		bool has_argument = false;
		std::string argument;
		bool has_identifier = false;
		uint64_t identifier = 0;
		int64_t persona = 0;
		int64_t version = 0;
	};

	SocketIoServer(std::string identifier, SessionOptions options)
	  : identifier(std::move(identifier)), options(options) {}

	State state = State::awaiting_connect;
	bool stopped() const { return state == State::closed; }

	static bool timer_request(const Action&, int&, double&) { return false; }
	static Event timeout_event(int) { return Event(); }

	std::vector<Action> handle_event(const Event& event) {
		std::vector<Action> actions;
		if (state == State::closed) {
			return actions;
		}
		switch (event.kind) {
		case EventKind::engine_closed:
			state = State::closed;
			return actions;
		case EventKind::message:
			// One request at a time: what arrives while one is in hand waits its turn, in the order it came.
			if (state == State::running || state == State::releasing) {
				postponed.push_back(event.text);
			} else {
				on_message(event.text, actions);
			}
			return actions;
		case EventKind::done:
			if (state != State::running) {
				return actions;
			}
			if (event.sets_persona) {
				persona = event.persona;
			}
			if (!event.has_identifier) {
				if (event.has_recover) {
					push("recover", event.recover, actions);
				}
				become_idle(actions);
				return actions;
			}
			held_has_recover = event.has_recover;
			held_recover = event.recover;
			held_answer = answer_packet(event.identifier, event.text);
			held_place = event.place;
			held_version = event.version;
			if (held_place.empty() || held_version <= through) {
				release(actions);
			} else {
				state = State::releasing;
				Action sync;
				sync.kind = ActionKind::sync;
				sync.version = held_version;
				actions.push_back(std::move(sync));
			}
			return actions;
		case EventKind::log_through:
			if (event.version > through) {
				through = event.version;
			}
			if (state == State::releasing && held_version <= through) {
				release(actions);
			}
			return actions;
		case EventKind::log_event:
			if (state == State::releasing && event.place.compare(0, LOG_PLACE_BYTES, held_place) >= 0) {
				// The answer, then the event, and only then the next request: an event does not wait on one.
				send_held(actions);
				push("refresh", event.text, actions);
				become_idle(actions);
			} else {
				push("refresh", event.text, actions);
			}
			return actions;
		case EventKind::relay:
			push("refresh", event.text, actions);
			return actions;
		}
		return actions;
	}

private:
	static Action send(std::string packet) {
		Action action;
		action.kind = ActionKind::send;
		action.text = std::move(packet);
		return action;
	}

	static std::string answer_packet(uint64_t identifier, std::string_view result_json) {
		SocketIoPacket packet;
		packet.type = SocketIoType::acknowledgement;
		packet.has_identifier = true;
		packet.identifier = identifier;
		packet.data = encode_socket_io_acknowledgement_data(result_json);
		return encode_socket_io_packet(packet);
	}

	void close(std::vector<Action>& actions) {
		state = State::closed;
		Action action;
		action.kind = ActionKind::close;
		actions.push_back(std::move(action));
	}

	// An event of the map, such as `refresh`. Nothing is sent before the client has connected.
	void push(std::string_view name, const std::string& text, std::vector<Action>& actions) {
		if (state == State::awaiting_connect) {
			return;
		}
		SocketIoPacket packet;
		packet.type = SocketIoType::event;
		packet.data = encode_socket_io_event_data(name, text);
		actions.push_back(send(encode_socket_io_packet(packet)));
	}

	// The held answer, with the state it stands for sent first, as the stock service sends `recover`.
	void send_held(std::vector<Action>& actions) {
		if (held_has_recover) {
			push("recover", held_recover, actions);
			held_has_recover = false;
			held_recover.clear();
		}
		actions.push_back(send(std::move(held_answer)));
		held_answer.clear();
	}

	void release(std::vector<Action>& actions) {
		send_held(actions);
		become_idle(actions);
	}

	void become_idle(std::vector<Action>& actions) {
		state = State::idle;
		while (state == State::idle && !postponed.empty()) {
			std::string text = std::move(postponed.front());
			postponed.pop_front();
			on_message(text, actions);
		}
	}

	void on_message(const std::string& text, std::vector<Action>& actions) {
		SocketIoPacket packet;
		if (!parse_socket_io_packet(text, packet)) {
			close(actions);
			return;
		}
		if (packet.name_space != "/") {
			SocketIoPacket refusal;
			refusal.type = SocketIoType::connect_error;
			refusal.name_space = packet.name_space;
			refusal.data = "{\"message\":\"Invalid namespace\"}";
			actions.push_back(send(encode_socket_io_packet(refusal)));
			return;
		}
		switch (packet.type) {
		case SocketIoType::connect: {
			if (state == State::awaiting_connect) {
				state = State::idle;
			}
			if (options.lossy_carrier) {
				Action reopen;
				reopen.kind = ActionKind::reopen;
				actions.push_back(std::move(reopen));
			}
			SocketIoPacket answer;
			answer.type = SocketIoType::connect;
			answer.data = "{\"sid\":";
			append_json_string(answer.data, identifier);
			answer.data += "}";
			actions.push_back(send(encode_socket_io_packet(answer)));
			return;
		}
		case SocketIoType::disconnect:
			close(actions);
			return;
		case SocketIoType::event: {
			if (state == State::awaiting_connect) {
				return;
			}
			SocketIoEvent event;
			if (!parse_socket_io_event(packet.data, event)) {
				close(actions);
				return;
			}
			state = State::running;
			Action run;
			run.kind = ActionKind::run;
			run.action = std::move(event.name);
			run.has_argument = event.has_argument;
			run.argument = std::move(event.argument);
			run.has_identifier = packet.has_identifier;
			run.identifier = packet.identifier;
			run.persona = persona;
			actions.push_back(std::move(run));
			return;
		}
		default:
			return;
		}
	}

	std::string identifier;
	SessionOptions options;
	int64_t persona = 0;
	int64_t through = 0;
	std::deque<std::string> postponed;
	std::string held_answer;
	bool held_has_recover = false;
	std::string held_recover;
	std::string held_place;
	int64_t held_version = 0;
};

} // namespace spatial_fabric

#endif

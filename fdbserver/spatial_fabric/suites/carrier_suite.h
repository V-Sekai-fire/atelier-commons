/*
 * carrier_suite.h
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

// One script, two carriers. A client connects, reads, logs in, opens forty-two objects and renames one,
// while a second client only listens; every answer and every event is compared with expected_texts.h.
//
//   web_socket                the script over the WebSocket carrier, the stream cut at seeded points
//   web_transport_unreliable  the script over two real QUIC engines on the simulator's UDP sockets, with
//                             packets lost and datagram messages repeated and held back
//
// What each suite plants, and what must then fail, is listed at its head.
#ifndef FDBSERVER_SPATIAL_FABRIC_SUITES_CARRIER_SUITE_H
#define FDBSERVER_SPATIAL_FABRIC_SUITES_CARRIER_SUITE_H

#include "fdbserver/spatial_fabric/datagram_carrier.h"
#include "fdbserver/spatial_fabric/expected_texts.h"
#include "fdbserver/spatial_fabric/suites/gate_support.h"

#include "flow/IUDPSocket.h"

#include <deque>
#include <functional>
#include <memory>
#include <set>

extern "C" {
#include "fz_ca.h"
#include "fz_quic.h"
}
extern "C" void fz_set_fixed_time(int64_t when);

namespace spatial_fabric {

constexpr int SCRIPT_OBJECTS = 42;
inline const char* GATE_ADMIN_KEY = "gate-key";

// How the script reaches a hub. The two carriers fill this in; the script does not know which it is on.
struct CarrierDriver {
	std::function<Future<std::string>(std::string, std::string)> ask; // the acting client
	std::function<Future<std::string>(std::string, std::string)> listener_ask; // the listening client
	std::function<Future<std::vector<std::string>>()> listener_events; // the refresh texts it took since last asked
	bool lossy = false; // events may be missing, repeated or out of order
	bool recovery = true; // the listener reads the root again on a gap, and when idle
};

inline std::string expected_full_root(int objects) {
	std::string text =
	    "{\"nResult\":0,\"aResultSet\":[[" + expected_object_row(expected_root_text(objects)) + "],[],[],[";
	for (int index = 1; index <= objects; index++) {
		if (index != 1) {
			text += ",";
		}
		// The first object was renamed, which is its one event.
		text += expected_object_row(
		    expected_physical_text(index, 16, index == 1 ? 1 : 0, expected_members(index == 1 ? "Seat" : "Stool"), 0));
	}
	return text + "]]}";
}

inline Future<Void> run_carrier_script(Database database,
                                       std::string prefix,
                                       const std::vector<uint8_t>* guest,
                                       CarrierDriver* driver,
                                       GateReport* report) {
	const std::string open = expected_open_data("Stool");
	const std::string root_read = "{\"twRMRootIx\":1}";
	RootFollower follower(1);

	// The listener learns the root before anything changes, as a client that follows a map does.
	std::string first = co_await driver->listener_ask("RMRoot:update", root_read);
	follower.apply_root(first);
	report->check("the listener reads the root", !follower.needs_read && follower.state() == "root@0");

	std::string answer = co_await driver->ask("RMRoot:update", root_read);
	report->check_text("the root, read by a client that has not logged in",
	                   answer,
	                   "{\"nResult\":0,\"aResultSet\":[[" + expected_object_row(expected_root_text(0)) +
	                       "],[],[],[]]}");
	// A stock client may hand the data over as a string holding the JSON.
	answer = co_await driver->ask("RMRoot:update", "\"{\\\"twRMRootIx\\\":1}\"");
	report->check_text("the same, with the data as a string",
	                   answer,
	                   "{\"nResult\":0,\"aResultSet\":[[" + expected_object_row(expected_root_text(0)) +
	                       "],[],[],[]]}");
	answer = co_await driver->ask("login", "{\"acToken64U_RP1\":\"not the key\"}");
	report->check_text("a wrong key does not log in", answer, "{\"nResult\":-1}");
	answer = co_await driver->ask("RMRoot:rmpobject_open", open);
	report->check_text("so an open is refused", answer, expected_error(1, "twRPersonaIx is invalid"));
	answer = co_await driver->ask("login", std::string("{\"acToken64U_RP1\":\"") + GATE_ADMIN_KEY + "\"}");
	report->check_text(
	    "the key logs in", answer, std::string("{\"nResult\":0,\"sSessionToken\":\"") + GATE_ADMIN_KEY + "\"}");
	answer = co_await driver->ask("RMRoot:nothing", "{}");
	report->check_text("an action there is none of", answer, "{\"nResult\":-1}");
	answer = co_await driver->ask("msf:seed", "{}");
	report->check_text("the host's own action is not a socket's to ask", answer, "{\"nResult\":-1}");

	std::set<std::string> opened;
	for (int index = 1; index <= 2; index++) {
		answer = co_await driver->ask("RMRoot:rmpobject_open", open);
		opened.insert(answer);
		report->check_text("an open's answer",
		                   answer,
		                   "{\"nResult\":0,\"aResultSet\":[[{\"twRMPObjectIx\":" + std::to_string(index) + "}]]}");
	}
	answer = co_await driver->ask("RMPObject:name", "{\"twRMPObjectIx\":1,\"Name_wsRMPObjectId\":\"Seat\"}");
	report->check_text("a rename's answer", answer, "{\"nResult\":0,\"aResultSet\":[]}");
	answer = co_await driver->ask("RMPObject:update", "{\"twRMPObjectIx\":1}");
	report->check_text("the renamed object",
	                   answer,
	                   "{\"nResult\":0,\"aResultSet\":[[" +
	                       expected_object_row(expected_physical_text(1, 32, 1, expected_members("Seat"), 0)) +
	                       "],[]]}");
	for (int index = 3; index <= SCRIPT_OBJECTS; index++) {
		answer = co_await driver->ask("RMRoot:rmpobject_open", open);
		opened.insert(answer);
	}
	// Each open ran once: forty-two different indexes came back, and the store holds forty-two objects.
	report->check("forty-two opens gave forty-two different answers",
	              opened.size() == static_cast<size_t>(SCRIPT_OBJECTS));
	KeyValues objects =
	    co_await read_map_keys(database, prefix, netphys::releng::encodeTuple({ "msf", "object", "73" }));
	report->check("the store holds exactly forty-two objects", objects.size() == static_cast<size_t>(SCRIPT_OBJECTS));

	answer = co_await driver->ask("RMRoot:update", root_read);
	std::string full = expected_full_root(SCRIPT_OBJECTS);
	report->check("the root's answer is larger than one datagram", full.size() > 1200);
	report->check_text("the root with all forty-two children", answer, full);

	// What the listener was told.
	RootFollower truth(1);
	MapOutcome direct = co_await act_on_map(database, prefix, guest, "RMRoot:update", root_read, 0, MapLimits());
	truth.apply_root(direct.result);
	std::vector<std::string> events = co_await driver->listener_events();
	if (!driver->lossy) {
		report->check("the listener was sent every event", events.size() == static_cast<size_t>(SCRIPT_OBJECTS) + 1);
		if (events.size() >= 4) {
			report->check_text("the first event", events[0], expected_open_event(1, 0, expected_members("Stool")));
			report->check_text("the second event", events[1], expected_open_event(2, 1, expected_members("Stool")));
			report->check_text("the third event", events[2], expected_name_event(1, 0, "Seat"));
			report->check_text("the fourth event", events[3], expected_open_event(3, 2, expected_members("Stool")));
		}
	}
	for (const std::string& event : events) {
		follower.on_refresh(event);
	}
	if (!driver->lossy) {
		report->check("on a reliable carrier nothing was missed", !follower.needs_read);
	}
	// On a lossy carrier the listener reads the root again when it saw a gap, and once more when things
	// have gone quiet, since a lost last event leaves no gap to see.
	for (int round = 0; driver->lossy && driver->recovery && round < 3; round++) {
		std::string read = co_await driver->listener_ask("RMRoot:update", root_read);
		follower.apply_root(read);
		std::vector<std::string> late = co_await driver->listener_events();
		for (const std::string& event : late) {
			follower.on_refresh(event);
		}
		if (!follower.needs_read) {
			break;
		}
	}
	report->check_text("the listener holds what the store holds", follower.state(), truth.state());
	co_return;
}

// ---- web_socket ------------------------------------------------------------------------------------------
// Plants: `unmasked` (the acting client sends frames with no mask, so the server closes it and the script
// fails), `wrong_accept` (the server answers the upgrade with another key's accept value, so the client
// refuses the connection), `drop_second_event` (the hub drops one event, so the listener is missing it).

inline Future<std::string> raw_request(MapHub* hub, std::string bytes) {
	PipeConnection connection(hub, "raw", SessionOptions());
	std::string answer = co_await raw_exchange(&connection, bytes);
	co_return answer;
}

inline Future<Void> run_web_socket_suite(Database database,
                                         const std::vector<uint8_t>* guest,
                                         std::string plant,
                                         GateReport* report) {
	const std::string prefix = "web_socket/";
	co_await seed_map(database, prefix, guest, "{}");
	MapHub hub;
	hub.database = database;
	hub.prefix = prefix;
	hub.guest = *guest;
	hub.admin_key = GATE_ADMIN_KEY;
	hub.plant = plant == "drop_second_event" ? plant : "";

	SessionOptions options;
	PipeConnection actor_connection(&hub, "actor", options);
	PipeConnection listener_connection(&hub, "listener", options);
	PipeClient actor(&actor_connection);
	PipeClient listener(&listener_connection);
	actor.carrier.machine.plant_unmasked = plant == "unmasked";
	actor_connection.server.machine.plant_wrong_accept = plant == "wrong_accept";

	bool actor_up = co_await connect_pipe_client(&actor);
	bool listener_up = co_await connect_pipe_client(&listener);
	report->check("both clients connect", actor_up && listener_up);
	if (actor_up && listener_up) {
		CarrierDriver driver;
		driver.ask = [&actor](std::string action, std::string data) { return ask_over_pipe(&actor, action, data); };
		driver.listener_ask = [&listener](std::string action, std::string data) {
			return ask_over_pipe(&listener, action, data);
		};
		driver.listener_events = [&listener]() -> Future<std::vector<std::string>> {
			// An answer comes after every event before it, so a read of the listener's own brings it up to date.
			co_await ask_over_pipe(&listener, "RMRoot:update", "{\"twRMRootIx\":1}");
			co_return listener.take_refreshes();
		};
		co_await run_carrier_script(database, prefix, guest, &driver, report);
		report->check("a reliable carrier sent nothing twice",
		              actor.client.machine.resend_count() == 0 && listener.client.machine.resend_count() == 0);
	}

	// The same handshake and a read with the stream handed across in pieces cut at seeded points.
	{
		PipeConnection connection(&hub, "bytewise", options);
		PipeClient client(&connection);
		bool up = co_await connect_pipe_client(&client);
		std::string answer;
		if (up) {
			std::string read = co_await ask_over_pipe(&client, "RMRoot:update", "{\"twRMRootIx\":999}");
			answer = std::move(read);
		}
		report->check_text(
		    "a stream cut at seeded points reads the same", answer, expected_error(3, "Root does not exist"));

		// A WebSocket ping is answered with a pong carrying its payload; a close is answered and ends it.
		size_t before = connection.written.size();
		client.carrier.send_frame(WEB_SOCKET_PING, "hi");
		co_await delay(1.0);
		report->check_text("a ping is answered",
		                   connection.written.substr(before),
		                   encode_web_socket_frame(WEB_SOCKET_PONG, "hi", nullptr));
		before = connection.written.size();
		client.carrier.send_frame(WEB_SOCKET_CLOSE, "");
		co_await delay(1.0);
		report->check("a close is answered and ends the connection",
		              connection.closed() && connection.written.size() > before);
	}

	// Planted controls: each of these must be refused.
	{
		PipeConnection connection(&hub, "unmasked", options);
		PipeClient client(&connection);
		client.carrier.machine.plant_unmasked = true;
		bool up = co_await connect_pipe_client(&client);
		report->control("a client whose frames have no mask", !up && connection.closed());
	}
	{
		PipeConnection connection(&hub, "accept", options);
		connection.server.machine.plant_wrong_accept = true;
		PipeClient client(&connection);
		bool up = co_await connect_pipe_client(&client);
		report->control("a server that answers with another key's accept value",
		                !up && client.carrier.machine.state == WebSocketClientEnd::State::failed);
	}
	const std::string upgrade_headers =
	    "Host: map.test\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 13\r\n"
	    "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n\r\n";
	std::string polled =
	    co_await raw_request(&hub, "GET /socket.io/?EIO=4&transport=polling HTTP/1.1\r\n" + upgrade_headers);
	report->control("long-polling on the Socket.IO path", polled.rfind("HTTP/1.1 400 ", 0) == 0);
	std::string old =
	    co_await raw_request(&hub, "GET /socket.io/?EIO=3&transport=websocket HTTP/1.1\r\n" + upgrade_headers);
	report->control("an older Engine.IO protocol", old.rfind("HTTP/1.1 400 ", 0) == 0);
	std::string plain =
	    co_await raw_request(&hub, "GET /socket.io/?EIO=4&transport=websocket HTTP/1.1\r\nHost: map.test\r\n\r\n");
	report->control("the Socket.IO path with no upgrade", plain.rfind("HTTP/1.1 400 ", 0) == 0);
	std::string elsewhere =
	    co_await raw_request(&hub, "GET /socket.io/other?EIO=4&transport=websocket HTTP/1.1\r\n" + upgrade_headers);
	report->control("an upgrade on another path is a file that is not there", elsewhere.rfind("HTTP/1.1 404 ", 0) == 0);
	{
		SessionOptions small = options;
		small.maximum_payload = 64;
		PipeConnection connection(&hub, "small", small);
		PipeClient client(&connection);
		bool up = co_await connect_pipe_client(&client);
		std::string answer = co_await ask_over_pipe(
		    &client, "RMRoot:update", "{\"twRMRootIx\":1,\"padding\":\"" + std::string(200, 'x') + "\"}");
		report->control("a frame over the size limit", up && answer.empty() && connection.closed());
	}
	co_return;
}

// ---- web_transport_unreliable --------------------------------------------------------------------------------
// Plants: `no_replay` (a repeated request runs again, so an open makes two objects), `no_recovery` (the
// listener never reads the root again, so it falls behind), `no_fragments` (an answer larger than one
// datagram is never sent), `dead_network` (nothing is delivered, so there is no session), `wrong_path` (the
// client asks for a path the server does not serve).

struct QuicCredentials {
	char root[4096];
	char server_certificate[4096];
	char server_key[4096];
	char client_certificate[4096];
	char client_key[4096];
};

inline void feed_quic_entropy() {
	while (fz_entropy_pool_left() < 4096) {
		uint32_t drawn = deterministicRandom()->randomUInt32();
		if (fz_entropy_feed(reinterpret_cast<const unsigned char*>(&drawn), 4) != 0) {
			break;
		}
	}
}

inline bool issue_quic_leaf(fz_ca* authority, const char* name, int64_t when, char* certificate, char* key) {
	char request[4096];
	fz_key* pair = fz_key_new();
	bool made = pair != nullptr && fz_key_csr_pem(pair, name, request, sizeof request) >= 0 &&
	            fz_key_pem(pair, key, 4096) >= 0 &&
	            fz_ca_issue(authority, request, name, when - 60, FZ_MAX_SECONDS, certificate, 4096) >= 0;
	if (pair != nullptr) {
		fz_key_free(pair);
	}
	return made;
}

struct QuicLossyNetwork {
	double loss = 0; // of each UDP packet, either way
	double repeat = 0.1; // of each datagram message, delivered twice
	double hold = 0.1; // of each datagram message, delivered after the ones that follow it
};

// Keeps a link connected, as a client on a lossy network must. A QUIC connection that loses too many of its
// packets gives up, in the handshake or long after it, and both ends close. The client then connects again
// and its Socket.IO session carries on: the server end of the link still holds the session, so what was
// asked and not answered is asked again and answered once.
class QuicSupervisor {
public:
	// connecting: a QUIC connection is being made, and the session over it. up: the session answers.
	// backing_off: the connection is lost, and a moment is left before the next, as a client leaves one.
	enum class State { down, backing_off, connecting, up, given_up };
	enum class EventKind { start, engine_closed, session_up, session_refused, stalled, retry, connect_failed };
	struct Event {
		EventKind kind = EventKind::start;
	};
	enum class ActionKind { connect, reset_client, gave_up, timer };
	struct Action {
		ActionKind kind = ActionKind::connect;
		int timer = 0;
		double seconds = 0;
	};
	static constexpr int STALL_TIMER = 1;
	static constexpr int RETRY_TIMER = 2;
	// Bounded, so that a network that delivers nothing ends in "no session" and not in a run that never ends.
	static constexpr int MOST_CONNECTIONS = 40;

	State state = State::down;
	int connections = 0; // how many QUIC connections it has taken
	bool stopped() const { return state == State::given_up; }

	static bool timer_request(const Action& action, int& timer, double& seconds) {
		timer = action.timer;
		seconds = action.seconds;
		return action.kind == ActionKind::timer;
	}

	static Event timeout_event(int timer) {
		Event event;
		event.kind = timer == STALL_TIMER ? EventKind::stalled : EventKind::retry;
		return event;
	}

	std::vector<Action> handle_event(const Event& event) {
		std::vector<Action> actions;
		if (state == State::given_up) {
			return actions;
		}
		switch (event.kind) {
		case EventKind::session_up:
			if (state == State::connecting) {
				state = State::up;
				actions.push_back(timer(STALL_TIMER, -1));
			}
			return actions;
		case EventKind::connect_failed:
		case EventKind::session_refused:
			// The server will not serve this path. That is an answer, not a loss: asking again gets it again.
			return give_up(actions);
		case EventKind::start:
			if (state != State::down) {
				return actions;
			}
			break;
		case EventKind::stalled:
			if (state != State::connecting) {
				return actions;
			}
			[[fallthrough]];
		case EventKind::engine_closed:
			if (state == State::backing_off) {
				return actions;
			}
			state = State::backing_off;
			actions.push_back(timer(STALL_TIMER, -1));
			actions.push_back(timer(RETRY_TIMER, 0.05));
			return actions;
		case EventKind::retry:
			if (state != State::backing_off) {
				return actions;
			}
			break;
		}
		if (connections >= MOST_CONNECTIONS) {
			return give_up(actions);
		}
		bool again = connections > 0;
		connections++;
		state = State::connecting;
		Action connect;
		connect.kind = ActionKind::connect;
		actions.push_back(connect);
		if (again) {
			Action reset;
			reset.kind = ActionKind::reset_client;
			actions.push_back(reset);
		}
		actions.push_back(timer(STALL_TIMER, 60.0));
		return actions;
	}

private:
	static Action timer(int which, double seconds) {
		Action action;
		action.kind = ActionKind::timer;
		action.timer = which;
		action.seconds = seconds;
		return action;
	}

	std::vector<Action>& give_up(std::vector<Action>& actions) {
		state = State::given_up;
		Action action;
		action.kind = ActionKind::gave_up;
		actions.push_back(action);
		return actions;
	}
};

struct QuicLink;

// What an engine's datagram callback is given: the link, and which end of it the engine is.
struct QuicInbox {
	QuicLink* link = nullptr;
	bool at_server = false;
};

// One client and the server engine that serves it, each on its own simulated UDP socket.
struct QuicLink {
	fz_quic* client_engine = nullptr;
	fz_quic* server_engine = nullptr;
	Reference<IUDPSocket> client_socket;
	Reference<IUDPSocket> server_socket;
	NetworkAddress client_address;
	NetworkAddress server_address;
	QuicLossyNetwork network;
	std::deque<std::string> client_sending; // what each engine has yet to take
	std::deque<std::string> server_sending;
	// What was made to send before the WebTransport session was up. An engine is offered nothing until it is: a
	// datagram for a session the server has not accepted is a protocol error, and closes the connection.
	std::deque<std::string> client_waiting;
	std::deque<std::string> server_waiting;
	QuicInbox client_inbox;
	QuicInbox server_inbox;
	DatagramActor client_end;
	ClientSession client;
	DatagramServerSession server;
	std::vector<std::string> refreshes; // the text of each `refresh` the client was pushed
	std::vector<Future<Void>> held; // datagram messages on their way late
	QuicSupervisor supervisor;
	PromiseStream<QuicSupervisor::Event> supervisor_mailbox;
	Future<Void> supervisor_actor;
	Promise<Void> gave_up;
	Future<Void> telling;
	bool closed_told = false; // the supervisor has been told how this connection ended
	bool stopped = false;
	Future<Void> actors;
	const QuicCredentials* credentials = nullptr;
	std::string client_path;

	QuicLink(MapHub* hub, std::string name, SessionOptions options, double resend_seconds)
	  : client_end(FZ_WT_DATAGRAM_MAX, options.maximum_payload, 5.0), client(true, resend_seconds),
	    server(hub, name, options, FZ_WT_DATAGRAM_MAX) {
		client_inbox.link = this;
		server_inbox.link = this;
		server_inbox.at_server = true;
	}
	QuicLink(const QuicLink&) = delete;

	~QuicLink() {
		stopped = true;
		telling.cancel();
		supervisor_actor.cancel();
		actors.cancel();
		held.clear();
		if (client_engine != nullptr) {
			fz_quic_free(client_engine);
		}
		if (server_engine != nullptr) {
			fz_quic_free(server_engine);
		}
	}

	std::vector<std::string> take_refreshes() {
		std::vector<std::string> taken;
		taken.swap(refreshes);
		return taken;
	}

	// A datagram message an engine took, handed to the end it is for.
	void arrived(bool at_server, std::string datagram) {
		if (!at_server) {
			client_end.mailbox.send(DatagramEvent{ false, std::move(datagram) });
			return;
		}
		// A datagram here means the WebTransport session is up, which is when the Socket.IO session may begin.
		server.session.start();
		server.deliver(std::move(datagram));
	}

	Future<Void> perform(const QuicSupervisor::Action& action, std::vector<QuicSupervisor::Event>& next);
};

inline Future<Void> hold_datagram(QuicLink* link, bool at_server, std::string datagram) {
	co_await delay(0.05);
	link->arrived(at_server, std::move(datagram));
	co_return;
}

// Called by an engine with each datagram message it took. Some are handed on twice and some late: the
// simulator's own UDP does neither.
inline void quic_received(void* context, const uint8_t* bytes, size_t count) {
	QuicInbox* inbox = static_cast<QuicInbox*>(context);
	QuicLink* link = inbox->link;
	if (link->stopped) {
		return;
	}
	std::string datagram(reinterpret_cast<const char*>(bytes), count);
	if (deterministicRandom()->random01() < link->network.repeat) {
		link->arrived(inbox->at_server, datagram);
	}
	if (deterministicRandom()->random01() < link->network.hold) {
		if (link->held.size() > 256) {
			link->held.erase(link->held.begin(), link->held.begin() + 128);
		}
		link->held.push_back(hold_datagram(link, inbox->at_server, std::move(datagram)));
	} else {
		link->arrived(inbox->at_server, std::move(datagram));
	}
}

inline size_t quic_source(void* context, uint64_t, uint8_t* out, size_t capacity, int* more) {
	std::deque<std::string>* sending = static_cast<std::deque<std::string>*>(context);
	*more = 0;
	if (sending->empty() || sending->front().size() > capacity) {
		return 0;
	}
	size_t count = sending->front().size();
	std::memcpy(out, sending->front().data(), count);
	sending->pop_front();
	*more = sending->empty() ? 0 : 1;
	return count;
}

inline uint64_t quic_now() {
	return static_cast<uint64_t>(now() * 1e6);
}

const uint32_t QUIC_LOOPBACK = 0x7f000001;

inline Future<Void> quic_drain(fz_quic* engine, Reference<IUDPSocket> socket, NetworkAddress peer) {
	uint8_t packet[1600];
	for (int round = 0; round < 64; round++) {
		size_t count = 0;
		uint32_t to_address = 0;
		uint16_t to_port = 0;
		fz_quic_prepare(engine, quic_now(), packet, sizeof packet, &count, &to_address, &to_port);
		if (count == 0) {
			break;
		}
		co_await socket->sendTo(packet, packet + count, peer);
	}
	co_return;
}

// Takes UDP packets off one socket into its engine, losing some: the simulator's own UDP never drops.
inline Future<Void> quic_receive(QuicLink* link, bool at_server) {
	std::vector<uint8_t> buffer(IUDPSocket::MAX_PACKET_SIZE);
	Reference<IUDPSocket> socket = at_server ? link->server_socket : link->client_socket;
	for (;;) {
		NetworkAddress sender;
		int count = co_await socket->receiveFrom(&buffer[0], &buffer[0] + buffer.size(), &sender);
		if (count <= 0 || link->stopped) {
			continue;
		}
		if (deterministicRandom()->random01() < link->network.loss) {
			continue;
		}
		fz_quic_incoming(at_server ? link->server_engine : link->client_engine,
		                 &buffer[0],
		                 static_cast<size_t>(count),
		                 QUIC_LOOPBACK,
		                 at_server ? link->client_address.port : link->server_address.port,
		                 QUIC_LOOPBACK,
		                 at_server ? link->server_address.port : link->client_address.port,
		                 quic_now());
	}
}

// Tells the supervisor from a stack of its own. A send runs a waiting actor at once, and what the supervisor does
// with this is cancel the pump and free the engines: it must not be running inside the pump when it does.
inline Future<Void> tell_supervisor(PromiseStream<QuicSupervisor::Event> supervisor, QuicSupervisor::EventKind kind) {
	co_await delay(0);
	QuicSupervisor::Event event;
	event.kind = kind;
	supervisor.send(event);
	co_return;
}

inline void offer_datagrams(fz_quic* engine, std::deque<std::string>& waiting, std::deque<std::string>& sending) {
	if (fz_quic_session(engine) != FZ_WT_UP) {
		return;
	}
	while (!waiting.empty()) {
		sending.push_back(std::move(waiting.front()));
		waiting.pop_front();
	}
	if (!sending.empty()) {
		fz_quic_datagram_ready(engine);
	}
}

// The engines are not actors: they are asked what they have to send. This is the one loop that asks, and
// that tells the supervisor when an engine has closed.
inline Future<Void> quic_pump(QuicLink* link) {
	for (;;) {
		feed_quic_entropy();
		offer_datagrams(link->client_engine, link->client_waiting, link->client_sending);
		offer_datagrams(link->server_engine, link->server_waiting, link->server_sending);
		co_await quic_drain(link->client_engine, link->client_socket, link->server_address);
		co_await quic_drain(link->server_engine, link->server_socket, link->client_address);
		if (!link->closed_told && (fz_quic_state(link->client_engine) == FZ_QUIC_CLOSED ||
		                           fz_quic_state(link->server_engine) == FZ_QUIC_CLOSED)) {
			link->closed_told = true;
			link->telling = tell_supervisor(link->supervisor_mailbox, QuicSupervisor::EventKind::engine_closed);
		} else if (!link->closed_told && fz_quic_session(link->client_engine) == FZ_WT_REFUSED) {
			link->closed_told = true;
			link->telling = tell_supervisor(link->supervisor_mailbox, QuicSupervisor::EventKind::session_refused);
		}
		co_await delay(0.001);
	}
}

// One QUIC connection for the link: new engines on the link's sockets, and the actors that drive them.
inline bool quic_connect(QuicLink* link) {
	link->actors.cancel();
	if (link->client_engine != nullptr) {
		fz_quic_free(link->client_engine);
		fz_quic_free(link->server_engine);
		link->client_engine = nullptr;
		link->server_engine = nullptr;
	}
	link->client_sending.clear();
	link->server_sending.clear();
	link->client_waiting.clear();
	link->server_waiting.clear();
	link->closed_told = false;
	uint64_t started = quic_now();
	const QuicCredentials* credentials = link->credentials;
	link->server_engine =
	    fz_quic_new(1, credentials->server_certificate, credentials->server_key, credentials->root, started);
	link->client_engine =
	    fz_quic_new(0, credentials->client_certificate, credentials->client_key, credentials->root, started);
	if (link->server_engine == nullptr || link->client_engine == nullptr) {
		return false;
	}
	fz_quic_set_path(link->server_engine, "/map");
	fz_quic_set_path(link->client_engine, link->client_path.c_str());
	fz_quic_set_datagram_receiver(link->server_engine, quic_received, &link->server_inbox);
	fz_quic_set_datagram_receiver(link->client_engine, quic_received, &link->client_inbox);
	fz_quic_set_datagram_source(link->server_engine, quic_source, &link->server_sending);
	fz_quic_set_datagram_source(link->client_engine, quic_source, &link->client_sending);
	fz_quic_connect(
	    link->client_engine, QUIC_LOOPBACK, link->server_address.port, "server.zone.fabric.internal", started);
	link->actors = quic_receive(link, true) && quic_receive(link, false) && quic_pump(link);
	return true;
}

inline Future<Void> QuicLink::perform(const QuicSupervisor::Action& action, std::vector<QuicSupervisor::Event>& next) {
	switch (action.kind) {
	case QuicSupervisor::ActionKind::connect:
		if (!quic_connect(this)) {
			QuicSupervisor::Event failed;
			failed.kind = QuicSupervisor::EventKind::connect_failed;
			next.push_back(failed);
		}
		break;
	case QuicSupervisor::ActionKind::reset_client: {
		SocketIoClient::Event reset;
		reset.kind = SocketIoClient::EventKind::carrier_reset;
		client.mailbox.send(reset);
		break;
	}
	case QuicSupervisor::ActionKind::gave_up:
		if (gave_up.canBeSet()) {
			gave_up.send(Void());
		}
		break;
	case QuicSupervisor::ActionKind::timer:
		break;
	}
	return Void();
}

inline Future<bool> start_quic_link(QuicLink* link,
                                    const QuicCredentials* credentials,
                                    uint16_t server_port,
                                    std::string client_path) {
	IPAddress local = g_network->getLocalAddress().ip;
	link->server_address = NetworkAddress(local, server_port, true, false);
	link->client_address = NetworkAddress(local, static_cast<uint16_t>(server_port + 1), true, false);
	Reference<IUDPSocket> server_socket =
	    co_await INetworkConnections::net()->createUDPSocket(link->server_address.isV6());
	link->server_socket = server_socket;
	link->server_socket->bind(link->server_address);
	Reference<IUDPSocket> client_socket =
	    co_await INetworkConnections::net()->createUDPSocket(link->client_address.isV6());
	link->client_socket = client_socket;
	link->client_socket->bind(link->client_address);
	link->credentials = credentials;
	link->client_path = client_path;

	// The client's side: its Socket.IO machine over a datagram end over the client engine.
	PromiseStream<SocketIoClient::Event> to_client = link->client.mailbox;
	link->client_end.start(
	    [to_client](std::string packet) mutable {
		    SocketIoClient::Event event;
		    event.kind = SocketIoClient::EventKind::packet;
		    event.text = std::move(packet);
		    to_client.send(event);
	    },
	    [link](std::string datagram) { link->client_waiting.push_back(std::move(datagram)); });
	PromiseStream<DatagramEvent> to_client_end = link->client_end.mailbox;
	link->client.transmit = [to_client_end](std::string packet) mutable {
		to_client_end.send(DatagramEvent{ true, std::move(packet) });
	};
	link->client.refreshed = [link](std::string text) { link->refreshes.push_back(std::move(text)); };
	PromiseStream<QuicSupervisor::Event> to_supervisor = link->supervisor_mailbox;
	link->client.connected = [to_supervisor](bool) mutable {
		QuicSupervisor::Event up;
		up.kind = QuicSupervisor::EventKind::session_up;
		to_supervisor.send(up);
	};
	// The server's side: what a role's edge does for one session.
	link->server.attach([link](std::string datagram) { link->server_waiting.push_back(std::move(datagram)); });

	link->client.start();
	link->supervisor_actor = run_state_machine(&link->supervisor, link->supervisor_mailbox.getFuture(), link);
	link->supervisor_mailbox.send(QuicSupervisor::Event());

	// Up means the Socket.IO session is: QUIC, the WebTransport session, and the connect and its answer.
	bool up = false;
	Future<Void> connected = link->client.first_connected.getFuture();
	Future<Void> gave_up = link->gave_up.getFuture();
	Future<Void> deadline = delay(600.0);
	co_await Choose()
	    .When(connected, [&up](Void const&) { up = true; })
	    .When(gave_up, [](Void const&) {})
	    .When(deadline, [](Void const&) {})
	    .run();
	// Go on from the event loop: this was woken from inside an engine's callback, and what follows may free the
	// engine.
	co_await delay(0);
	if (!up) {
		// Which layer did not come up says where to look: QUIC, the WebTransport session, or Socket.IO.
		std::printf("        web_transport link down after %d connections: quic client %d server %d, session client %d "
		            "server %d\n",
		            link->supervisor.connections,
		            link->client_engine == nullptr ? -1 : fz_quic_state(link->client_engine),
		            link->server_engine == nullptr ? -1 : fz_quic_state(link->server_engine),
		            link->client_engine == nullptr ? -1 : fz_quic_session(link->client_engine),
		            link->server_engine == nullptr ? -1 : fz_quic_session(link->server_engine));
	}
	co_return up;
}

inline Future<std::string> ask_over_quic(QuicLink* link, std::string action, std::string data) {
	return ask_client(&link->client, std::move(action), std::move(data), 300.0);
}

inline Future<Void> run_web_transport_phase(Database database,
                                            const std::vector<uint8_t>* guest,
                                            const QuicCredentials* credentials,
                                            std::string plant,
                                            double loss,
                                            uint16_t port,
                                            GateReport* report) {
	const std::string label = std::to_string(static_cast<int>(loss * 100)) + "% loss";
	const std::string prefix = "web_transport_unreliable/" + std::to_string(static_cast<int>(loss * 100)) + "/";
	co_await seed_map(database, prefix, guest, "{}");
	MapHub hub;
	hub.database = database;
	hub.prefix = prefix;
	hub.guest = *guest;
	hub.admin_key = GATE_ADMIN_KEY;
	hub.plant = plant == "no_replay" ? plant : "";

	SessionOptions options;
	options.lossy_carrier = true;
	// With nothing lost, nothing may need sending twice: a client that never re-sends must still finish.
	double resend_seconds = loss == 0 ? 1e9 : 1.0;
	std::unique_ptr<QuicLink> actor = std::make_unique<QuicLink>(&hub, "actor", options, resend_seconds);
	std::unique_ptr<QuicLink> listener = std::make_unique<QuicLink>(&hub, "listener", options, resend_seconds);
	actor->network.loss = listener->network.loss = plant == "dead_network" ? 1.0 : loss;
	actor->server.end.end.plant_no_fragments = plant == "no_fragments";

	bool actor_up = co_await start_quic_link(actor.get(), credentials, port, plant == "wrong_path" ? "/zone" : "/map");
	bool listener_up = co_await start_quic_link(listener.get(), credentials, static_cast<uint16_t>(port + 2), "/map");
	report->check(label + ": both clients have a session", actor_up && listener_up);
	if (!actor_up || !listener_up) {
		co_return;
	}
	QuicLink* acting = actor.get();
	QuicLink* listening = listener.get();
	CarrierDriver driver;
	driver.lossy = true;
	driver.recovery = plant != "no_recovery";
	driver.ask = [acting](std::string action, std::string data) { return ask_over_quic(acting, action, data); };
	driver.listener_ask = [listening](std::string action, std::string data) {
		return ask_over_quic(listening, action, data);
	};
	driver.listener_events = [listening]() -> Future<std::vector<std::string>> {
		// Long enough for a held datagram to be let go and a late one to land.
		co_await delay(2.0);
		co_return listening->take_refreshes();
	};
	GateReport phase;
	co_await run_carrier_script(database, prefix, guest, &driver, &phase);
	bool answered = true;
	for (const ClientRequest& request : acting->client.machine.all_requests()) {
		answered = answered && request.answered;
	}
	phase.check("every request was answered", answered);
	if (loss == 0) {
		phase.check("with nothing lost, nothing was sent twice",
		            acting->client.machine.resend_count() == 0 && listening->client.machine.resend_count() == 0);
	}
	std::printf(
	    "        web_transport_unreliable at %s: %zu checks, %zu failed; client re-sent %llu, events pushed %llu\n",
	    label.c_str(),
	    phase.checks,
	    phase.failed,
	    static_cast<unsigned long long>(acting->client.machine.resend_count()),
	    static_cast<unsigned long long>(hub.follower.events_pushed));
	report->checks += phase.checks;
	report->failed += phase.failed;
	co_return;
}

inline Future<Void> run_web_transport_unreliable_suite(Database database,
                                                       const std::vector<uint8_t>* guest,
                                                       std::string plant,
                                                       GateReport* report) {
	const int64_t fixed_time = 1700000000;
	fz_set_fixed_time(fixed_time);
	fz_entropy_force_host(1);
	feed_quic_entropy();
	std::unique_ptr<QuicCredentials> credentials = std::make_unique<QuicCredentials>();
	fz_ca* authority = fz_crypto_init() == 0 ? fz_ca_new(fixed_time - 3600, 86400) : nullptr;
	bool issued = authority != nullptr && fz_ca_root_pem(authority, credentials->root, sizeof credentials->root) >= 0 &&
	              issue_quic_leaf(authority,
	                              "server.zone.fabric.internal",
	                              fixed_time,
	                              credentials->server_certificate,
	                              credentials->server_key) &&
	              issue_quic_leaf(authority,
	                              "client.zone.fabric.internal",
	                              fixed_time,
	                              credentials->client_certificate,
	                              credentials->client_key);
	report->check("the test certificates are issued", issued);
	if (issued) {
		uint16_t port = static_cast<uint16_t>(deterministicRandom()->randomInt(5000, 5800));
		int phase = 0;
		for (double loss : { 0.0, 0.2, 0.5 }) {
			co_await run_web_transport_phase(
			    database, guest, credentials.get(), plant, loss, static_cast<uint16_t>(port + 10 * phase), report);
			phase++;
		}
	}
	if (authority != nullptr) {
		fz_ca_free(authority);
	}

	// Planted controls on the carrier's own pieces, beside the plants above.
	DatagramEnd end(FZ_WT_DATAGRAM_MAX, 1000000, 5.0);
	std::vector<std::string> pieces = end.wrap(std::string(5000, 'x'));
	bool bounded = pieces.size() == 5;
	for (const std::string& piece : pieces) {
		bounded = bounded && piece.size() <= FZ_WT_DATAGRAM_MAX;
	}
	report->check("a packet is cut into datagrams no larger than the engine carries", bounded);
	DatagramEnd unfragmented(FZ_WT_DATAGRAM_MAX, 1000000, 5.0);
	unfragmented.plant_no_fragments = true;
	report->control("with fragmenting off a large packet is not sent",
	                unfragmented.wrap(std::string(5000, 'x')).empty());
	co_return;
}

} // namespace spatial_fabric

#endif

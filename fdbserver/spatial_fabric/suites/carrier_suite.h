/*
 * carrier_suite.h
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
	report->check_text("an action there is none of", answer, MAP_FAILED_RESULT);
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
		report->check("the listener was sent every event", events.size() == static_cast<size_t>(SCRIPT_OBJECTS + 1));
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
	std::string answer = co_await pipe_to_server(&connection, bytes);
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
	actor.carrier.plant_unmasked = plant == "unmasked";
	actor_connection.server.plant_wrong_accept = plant == "wrong_accept";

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
			co_await turn_pipe_client(&listener);
			std::vector<std::string> texts;
			for (const SocketIoEvent& event : listener.client.take_events()) {
				if (event.name == "refresh") {
					texts.push_back(event.argument);
				}
			}
			co_return texts;
		};
		co_await run_carrier_script(database, prefix, guest, &driver, report);
		report->check("a reliable carrier sent nothing twice",
		              actor.client.resend_count() == 0 && listener.client.resend_count() == 0);
	}

	// The same handshake and a read with the stream handed across one byte at a time.
	{
		PipeConnection connection(&hub, "bytewise", options);
		PipeClient client(&connection);
		client.cut_bytes = true;
		bool up = co_await connect_pipe_client(&client);
		std::string answer;
		if (up) {
			std::string read = co_await ask_over_pipe(&client, "RMRoot:update", "{\"twRMRootIx\":999}");
			answer = std::move(read);
		}
		report->check_text(
		    "a stream cut at seeded points reads the same", answer, expected_error(3, "Root does not exist"));

		// A WebSocket ping is answered with a pong carrying its payload; a close is answered and ends it.
		uint8_t mask[4];
		draw_mask(mask);
		client.carrier.send_frame(WEB_SOCKET_PING, "hi", mask);
		std::string ponged = co_await pipe_to_server(&connection, client.carrier.take_outbound());
		report->check_text("a ping is answered", ponged, encode_web_socket_frame(WEB_SOCKET_PONG, "hi", nullptr));
		client.carrier.send_frame(WEB_SOCKET_CLOSE, "", mask);
		std::string closing = co_await pipe_to_server(&connection, client.carrier.take_outbound());
		report->check("a close is answered and ends the connection", connection.server.closed() && !closing.empty());
	}

	// Planted controls: each of these must be refused.
	{
		PipeConnection connection(&hub, "unmasked", options);
		PipeClient client(&connection);
		client.carrier.plant_unmasked = true;
		bool up = co_await connect_pipe_client(&client);
		report->control("a client whose frames have no mask", !up && connection.server.closed());
	}
	{
		PipeConnection connection(&hub, "accept", options);
		connection.server.plant_wrong_accept = true;
		PipeClient client(&connection);
		bool up = co_await connect_pipe_client(&client);
		report->control("a server that answers with another key's accept value", !up && client.carrier.failed());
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
		report->control("a frame over the size limit", up && answer.empty() && connection.server.closed());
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

// One client and the server engine that serves it, each on its own simulated UDP socket.
struct QuicLink {
	fz_quic* client_engine = nullptr;
	fz_quic* server_engine = nullptr;
	Reference<IUDPSocket> client_socket;
	Reference<IUDPSocket> server_socket;
	NetworkAddress client_address;
	NetworkAddress server_address;
	QuicLossyNetwork network;
	std::deque<std::string> client_sending;
	std::deque<std::string> server_sending;
	std::vector<std::string> client_received;
	std::vector<std::string> server_received;
	DatagramEnd client_end;
	DatagramEnd server_end;
	SocketIoClient client;
	MapClient map_client;
	MapHub* hub;
	bool server_opened = false;
	bool stopped = false;
	int connections = 0; // how many QUIC connections it took to get the session up
	Future<Void> actors;
	Future<Void> supervisor;
	const QuicCredentials* credentials = nullptr;
	std::string client_path;
	double connected_at = 0;

	QuicLink(MapHub* hub, std::string name, SessionOptions options, double resend_seconds)
	  : client_end(FZ_WT_DATAGRAM_MAX, options.maximum_payload, 5.0),
	    server_end(FZ_WT_DATAGRAM_MAX, options.maximum_payload, 5.0), client(true, resend_seconds),
	    map_client(name + "-engine", name + "-socket", options), hub(hub) {}

	~QuicLink() {
		stopped = true;
		supervisor.cancel();
		actors.cancel();
		if (client_engine != nullptr) {
			fz_quic_free(client_engine);
		}
		if (server_engine != nullptr) {
			fz_quic_free(server_engine);
		}
	}
};

inline void quic_received(void* context, const uint8_t* bytes, size_t count) {
	static_cast<std::vector<std::string>*>(context)->emplace_back(reinterpret_cast<const char*>(bytes), count);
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

// The datagram messages an engine took, in the order to act on them: some twice, some held to the end.
inline std::vector<std::string> disorder(std::vector<std::string>& received, const QuicLossyNetwork& network) {
	std::vector<std::string> ordered;
	std::vector<std::string> held;
	for (std::string& datagram : received) {
		if (deterministicRandom()->random01() < network.repeat) {
			ordered.push_back(datagram);
		}
		if (deterministicRandom()->random01() < network.hold) {
			held.push_back(std::move(datagram));
		} else {
			ordered.push_back(std::move(datagram));
		}
	}
	received.clear();
	for (std::string& datagram : held) {
		ordered.push_back(std::move(datagram));
	}
	return ordered;
}

inline void queue_packets(std::vector<std::string> packets,
                          DatagramEnd& end,
                          std::deque<std::string>& sending,
                          fz_quic* engine) {
	for (const std::string& packet : packets) {
		for (std::string& datagram : end.wrap(packet)) {
			sending.push_back(std::move(datagram));
		}
	}
	if (!sending.empty()) {
		fz_quic_datagram_ready(engine);
	}
}

// The server's side of a link: what a role's edge does for one session.
inline Future<Void> quic_serve(QuicLink* link) {
	for (;;) {
		if (!link->server_opened && fz_quic_session(link->server_engine) == FZ_WT_UP) {
			link->server_opened = true;
			open_map_client(link->hub, &link->map_client, now());
		}
		std::vector<std::string> datagrams = disorder(link->server_received, link->network);
		for (const std::string& datagram : datagrams) {
			std::string packet;
			if (link->server_opened && link->server_end.unwrap(datagram, now(), packet)) {
				co_await dispatch_map_packet(link->hub, &link->map_client, packet, now());
			}
		}
		std::vector<std::string> outgoing;
		outgoing.swap(link->map_client.outbox);
		queue_packets(std::move(outgoing), link->server_end, link->server_sending, link->server_engine);
		co_await delay(0.002);
	}
}

// The client's side of a link.
inline Future<Void> quic_client(QuicLink* link) {
	for (;;) {
		std::vector<std::string> datagrams = disorder(link->client_received, link->network);
		for (const std::string& datagram : datagrams) {
			std::string packet;
			if (link->client_end.unwrap(datagram, now(), packet)) {
				link->client.on_packet(packet, now());
			}
		}
		if (fz_quic_session(link->client_engine) == FZ_WT_UP) {
			link->client.on_tick(now());
			queue_packets(link->client.take_outbox(), link->client_end, link->client_sending, link->client_engine);
		}
		co_await delay(0.002);
	}
}

inline Future<Void> quic_pump(QuicLink* link) {
	for (;;) {
		feed_quic_entropy();
		co_await quic_drain(link->client_engine, link->client_socket, link->server_address);
		co_await quic_drain(link->server_engine, link->server_socket, link->client_address);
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
	link->client_received.clear();
	link->server_received.clear();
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
	fz_quic_set_datagram_receiver(link->server_engine, quic_received, &link->server_received);
	fz_quic_set_datagram_receiver(link->client_engine, quic_received, &link->client_received);
	fz_quic_set_datagram_source(link->server_engine, quic_source, &link->server_sending);
	fz_quic_set_datagram_source(link->client_engine, quic_source, &link->client_sending);
	fz_quic_connect(
	    link->client_engine, QUIC_LOOPBACK, link->server_address.port, "server.zone.fabric.internal", started);
	link->actors = quic_receive(link, true) && quic_receive(link, false) && quic_pump(link) && quic_serve(link) &&
	               quic_client(link);
	link->connections++;
	link->connected_at = now();
	return true;
}

// Keeps the link connected, as a client on a lossy network must. A QUIC connection that loses too many of
// its packets gives up, in the handshake or long after it, and both ends close. The client then connects
// again and its Socket.IO session carries on: the server end of the link still holds the session, so what
// was asked and not answered is asked again and answered once.
inline Future<Void> quic_supervise(QuicLink* link) {
	for (;;) {
		bool down = link->client_engine == nullptr || fz_quic_state(link->client_engine) == FZ_QUIC_CLOSED ||
		            fz_quic_state(link->server_engine) == FZ_QUIC_CLOSED;
		bool stalled = !link->client.connected() && now() - link->connected_at > 60.0;
		if (down || stalled) {
			// Bounded, so that a network that delivers nothing ends in "no session" and not in a run that never ends.
			if (link->connections >= 40 || !quic_connect(link)) {
				co_return;
			}
			link->client.carrier_reset(now());
		}
		co_await delay(0.05);
	}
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
	link->client.start(now());
	link->supervisor = quic_supervise(link);

	// Up means the Socket.IO session is: QUIC, the WebTransport session, and the connect and its answer.
	double deadline = now() + 600.0;
	while (now() < deadline && !link->client.connected()) {
		co_await delay(0.01);
	}
	if (!link->client.connected()) {
		// Which layer did not come up says where to look: QUIC, the WebTransport session, or Socket.IO.
		std::printf("        web_transport link down after %d connections: quic client %d server %d, session client %d "
		            "server %d\n",
		            link->connections,
		            link->client_engine == nullptr ? -1 : fz_quic_state(link->client_engine),
		            link->server_engine == nullptr ? -1 : fz_quic_state(link->server_engine),
		            link->client_engine == nullptr ? -1 : fz_quic_session(link->client_engine),
		            link->server_engine == nullptr ? -1 : fz_quic_session(link->server_engine));
	}
	co_return link->client.connected();
}

inline Future<std::string> ask_over_quic(QuicLink* link, std::string action, std::string data) {
	uint64_t identifier = link->client.emit(action, data, now());
	double deadline = now() + 300.0;
	while (now() < deadline) {
		const ClientRequest* request = link->client.find(identifier);
		if (request != nullptr && request->answered) {
			co_return request->result;
		}
		co_await delay(0.01);
	}
	co_return std::string();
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
	options.open_with_every_connect = true;
	options.plant_no_replay = plant == "no_replay";
	// With nothing lost, nothing may need sending twice: a client that never re-sends must still finish.
	double resend_seconds = loss == 0 ? 1e9 : 1.0;
	std::unique_ptr<QuicLink> actor = std::make_unique<QuicLink>(&hub, "actor", options, resend_seconds);
	std::unique_ptr<QuicLink> listener = std::make_unique<QuicLink>(&hub, "listener", options, resend_seconds);
	actor->network.loss = listener->network.loss = plant == "dead_network" ? 1.0 : loss;
	actor->server_end.plant_no_fragments = plant == "no_fragments";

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
		std::vector<std::string> texts;
		for (const SocketIoEvent& event : listening->client.take_events()) {
			if (event.name == "refresh") {
				texts.push_back(event.argument);
			}
		}
		co_return texts;
	};
	GateReport phase;
	co_await run_carrier_script(database, prefix, guest, &driver, &phase);
	bool answered = true;
	for (const ClientRequest& request : acting->client.all_requests()) {
		answered = answered && request.answered;
	}
	phase.check("every request was answered", answered);
	if (loss == 0) {
		phase.check("with nothing lost, nothing was sent twice",
		            acting->client.resend_count() == 0 && listening->client.resend_count() == 0);
	}
	std::printf(
	    "        web_transport_unreliable at %s: %zu checks, %zu failed; client re-sent %llu, events pushed %llu\n",
	    label.c_str(),
	    phase.checks,
	    phase.failed,
	    static_cast<unsigned long long>(acting->client.resend_count()),
	    static_cast<unsigned long long>(hub.events_pushed));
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

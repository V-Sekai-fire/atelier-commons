/*
 * map_connection.h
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

// One client's connection to a hub, as actors, with no socket in it.
//
//   WebSocketServerConnection   bytes in, bytes out: the WebSocket carrier's server end over a session, and
//                               the map's files for a request that is not the upgrade
//   DatagramServerSession       datagrams in, datagrams out: the unreliable carrier's end over a session
//
// Whoever has the socket gives the connection an address to write to and calls `deliver` with what arrives.
#ifndef FDBSERVER_SPATIAL_FABRIC_MAP_CONNECTION_H
#define FDBSERVER_SPATIAL_FABRIC_MAP_CONNECTION_H

#include "fdbserver/spatial_fabric/datagram_carrier.h"
#include "fdbserver/spatial_fabric/account_routes.h"
#include "fdbserver/spatial_fabric/map_dispatch.h"
#include "fdbserver/spatial_fabric/web_socket_carrier.h"

#include <string>
#include <vector>

namespace spatial_fabric {

// Whom an address counts as: itself, and of IPv6 the network of 64 bits that one subscriber is given.
inline std::string asker_of_address(const IPAddress& address) {
	if (address.isV4()) {
		return address.toString();
	}
	const IPAddress::IPAddressStore& bytes = address.toV6();
	return encode_hex(std::string_view(reinterpret_cast<const char*>(bytes.data()), 8));
}

// Who sent a request: the address in the header the operator said to trust, or else the far end.
inline std::string asker_of_request(const std::string& address_header,
                                    const HttpRequest& request,
                                    const std::string& far_end) {
	const std::string* stated = address_header.empty() ? nullptr : find_header(request, address_header);
	if (stated != nullptr) {
		Optional<IPAddress> address = IPAddress::parse(*stated);
		if (address.present()) {
			return asker_of_address(address.get());
		}
	}
	return far_end;
}

struct WebSocketServerConnection {
	MapHub* hub;
	MapSession session;
	WebSocketServerEnd machine;
	PromiseStream<WebSocketServerEnd::Event> mailbox;
	Address<std::string> write; // bytes, to the client
	std::string asker; // whom the far end counts as (asker_of_address)
	Future<Void> actor;

	WebSocketServerConnection(MapHub* hub, std::string name, SessionOptions options)
	  : hub(hub), session(hub, name + "-engine", name + "-socket", options), machine(options.maximum_payload) {}
	WebSocketServerConnection(const WebSocketServerConnection&) = delete;
	~WebSocketServerConnection() { actor.cancel(); }

	void start() {
		PromiseStream<WebSocketServerEnd::Event> to_carrier = mailbox;
		session.transmit = [to_carrier](std::string packet) mutable {
			WebSocketServerEnd::Event event;
			event.kind = WebSocketServerEnd::EventKind::send;
			event.text = std::move(packet);
			to_carrier.send(event);
		};
		session.closed = [to_carrier](bool) mutable { to_carrier.send(WebSocketServerEnd::Event()); };
		actor = run_state_machine(&machine, mailbox.getFuture(), this);
	}

	void deliver(std::string bytes) {
		WebSocketServerEnd::Event event;
		event.kind = WebSocketServerEnd::EventKind::bytes;
		event.text = std::move(bytes);
		mailbox.send(event);
	}

	Future<Void> perform(const WebSocketServerEnd::Action& action, std::vector<WebSocketServerEnd::Event>& next) {
		switch (action.kind) {
		case WebSocketServerEnd::ActionKind::write:
			if (write) {
				write(action.text);
			}
			co_return;
		case WebSocketServerEnd::ActionKind::packet:
			session.deliver(action.text);
			co_return;
		case WebSocketServerEnd::ActionKind::upgraded:
			session.start();
			co_return;
		case WebSocketServerEnd::ActionKind::closed:
			session.to_engine(EngineIoServer::EventKind::close, std::string());
			co_return;
		case WebSocketServerEnd::ActionKind::file:
			break;
		}
		if (hub->accounts.enabled && account_route_claims(action.request.path)) {
			HttpRequest asked = action.request;
			asked.asker = asker_of_request(hub->accounts.address_header, asked, asker);
			RouteResponse answer = co_await serve_account_request(hub, asked);
			if (hub->observe) {
				hub->observe("route " + action.request.method + " " + action.request.path + " -> " +
				             std::to_string(answer.status));
			}
			WebSocketServerEnd::Event respond;
			respond.kind = WebSocketServerEnd::EventKind::respond;
			respond.status = answer.status;
			respond.reason = http_reason(answer.status);
			respond.content_type = std::move(answer.content_type);
			respond.headers = std::move(answer.headers);
			respond.text = std::move(answer.body);
			next.push_back(std::move(respond));
			co_return;
		}
		UpstreamFile file = co_await serve_map_file(hub, action.request);
		if (hub->observe) {
			hub->observe("file " + action.request.method + " " + action.request.path + " -> " +
			             std::to_string(file.status));
		}
		WebSocketServerEnd::Event respond;
		respond.kind = WebSocketServerEnd::EventKind::respond;
		respond.status = file.status;
		respond.reason = file.status == 200   ? "OK"
		                 : file.status == 404 ? "Not Found"
		                 : file.status == 405 ? "Method Not Allowed"
		                                      : "Bad Gateway";
		respond.content_type = std::move(file.content_type);
		if (file.from_upstream) {
			respond.headers.push_back(HttpHeader{ "X-Content-Type-Options", "nosniff" });
			// A page of the upstream's is given an origin of its own by the browser. Its scripts run, and none can ask
			// this host who is signed in, or approve a device, as the person at the browser.
			if (hub->accounts.enabled && hub->plant != "upstream_unsandboxed") {
				respond.headers.push_back(HttpHeader{ "Content-Security-Policy", "sandbox allow-scripts" });
			}
		}
		respond.text = std::move(file.body);
		next.push_back(std::move(respond));
		co_return;
	}
};

struct DatagramServerSession {
	MapSession session;
	DatagramActor end;

	DatagramServerSession(MapHub* hub, std::string name, SessionOptions options, size_t maximum_datagram)
	  : session(hub, name + "-engine", name + "-socket", options), end(maximum_datagram, options.maximum_payload, 5.0) {
	}

	// `write` is handed each datagram to send.
	void attach(Address<std::string> write) {
		PromiseStream<DatagramEvent> to_end = end.mailbox;
		session.transmit = [to_end](std::string packet) mutable {
			to_end.send(DatagramEvent{ true, std::move(packet) });
		};
		MapSession* up = &session;
		end.start([up](std::string packet) { up->deliver(std::move(packet)); }, std::move(write));
	}

	void deliver(std::string datagram) { end.mailbox.send(DatagramEvent{ false, std::move(datagram) }); }
};

} // namespace spatial_fabric

#endif

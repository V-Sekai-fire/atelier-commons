/*
 * upstream_origin.h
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

// The upstream origin a map can be laid over: another map service, reached as any client reaches one.
//
// A map with an upstream answers what it holds and forwards everything else (map_dispatch.h). Forwarding
// is nothing new: an action goes to the upstream as a Socket.IO request over the WebSocket carrier, a file
// as an HTTP GET, both through the client code a browser uses. Each of this map's clients has its own
// session at the upstream, so that what the upstream knows of a client (whether it logged in) is that
// client's, and the events the upstream pushes reach the client they are for.
//
// A map with no upstream sends nothing anywhere. This is the one place a request leaves the cluster, and
// it goes only to the origin the operator named.
//
// The bytes travel over a ByteLink. A role makes one from a connection to the origin's address; the
// overlay gate makes one that leads to a second map in the same cluster.
#ifndef FDBSERVER_SPATIAL_FABRIC_UPSTREAM_ORIGIN_H
#define FDBSERVER_SPATIAL_FABRIC_UPSTREAM_ORIGIN_H

#include "fdbserver/spatial_fabric/http_request.h"
#include "fdbserver/spatial_fabric/socket_io_client.h"
#include "fdbserver/spatial_fabric/web_socket_carrier.h"

#include "flow/IRandom.h"
#include "flow/flow.h"

#include <cstdint>
#include <functional>
#include <memory>
#include <string>
#include <vector>

namespace spatial_fabric {

struct ByteLink {
	virtual ~ByteLink() = default;
	// Hands bytes to the origin. Ready when the origin has them.
	virtual Future<Void> write(std::string bytes) = 0;
	// What the origin has sent since the last call.
	virtual Future<std::string> take() = 0;
	virtual bool closed() = 0;
};

struct UpstreamFile {
	int status = 502;
	std::string content_type;
	std::string body;
};

struct UpstreamSession {
	std::unique_ptr<ByteLink> link;
	WebSocketClientEnd carrier;
	SocketIoClient client;
	bool failed = false;

	UpstreamSession() : carrier(1048576), client(false, 1.0) {}
};

struct UpstreamOrigin {
	// Opens a link to the origin, or returns null when it cannot be reached.
	std::function<ByteLink*()> connect;
	std::string host;
	double timeout_seconds = 5.0;
	std::vector<std::unique_ptr<UpstreamSession>> sessions;
};

// What every event the origin pushes for a client is handed to.
using UpstreamRelay = std::function<void(const std::string&)>;

// One turn of a session: what the client has to send goes out, what the origin sent comes in, and the
// origin's events are relayed.
inline Future<Void> turn_upstream_session(UpstreamSession* session, UpstreamRelay relay) {
	for (const std::string& packet : session->client.take_outbox()) {
		uint32_t drawn = deterministicRandom()->randomUInt32();
		const uint8_t mask[4] = { static_cast<uint8_t>(drawn),
			                      static_cast<uint8_t>(drawn >> 8),
			                      static_cast<uint8_t>(drawn >> 16),
			                      static_cast<uint8_t>(drawn >> 24) };
		session->carrier.send_packet(packet, mask);
	}
	std::string outgoing = session->carrier.take_outbound();
	if (!outgoing.empty()) {
		co_await session->link->write(outgoing);
	}
	std::string incoming = co_await session->link->take();
	for (const std::string& packet : session->carrier.on_bytes(incoming)) {
		session->client.on_packet(packet, now());
	}
	for (const SocketIoEvent& event : session->client.take_events()) {
		if (event.name == "refresh" && event.has_argument) {
			relay(event.argument);
		}
	}
	if (session->carrier.failed() || session->carrier.closed() || session->link->closed()) {
		session->failed = true;
	}
	co_return;
}

// The answer the origin gives to `action`, or the stock failure answer when the origin cannot be reached,
// closes, or does not answer in time. `session` is the client's own; it is made here on first use and
// made again after a failure.
inline Future<std::string> forward_upstream_action(UpstreamOrigin* origin,
                                                   UpstreamSession*& session,
                                                   UpstreamRelay relay,
                                                   std::string action,
                                                   std::string data_json) {
	const std::string failed_answer = "{\"nResult\":-1,\"aResultSet\":[]}";
	if (session == nullptr || session->failed) {
		ByteLink* link = origin->connect ? origin->connect() : nullptr;
		if (link == nullptr) {
			co_return failed_answer;
		}
		origin->sessions.push_back(std::make_unique<UpstreamSession>());
		session = origin->sessions.back().get();
		session->link.reset(link);
		std::string key;
		for (int index = 0; index < 4; index++) {
			uint32_t drawn = deterministicRandom()->randomUInt32();
			key.append(reinterpret_cast<const char*>(&drawn), 4);
		}
		session->carrier.start(origin->host, key);
		session->client.start(now());
	}
	UpstreamSession* held = session;
	uint64_t identifier = held->client.emit(action, data_json, now());
	double deadline = now() + origin->timeout_seconds;
	for (;;) {
		co_await turn_upstream_session(held, relay);
		const ClientRequest* request = held->client.find(identifier);
		if (request != nullptr && request->answered) {
			co_return request->result;
		}
		if (held->failed || now() >= deadline) {
			held->failed = true;
			co_return failed_answer;
		}
		co_await delay(0.01);
	}
}

// A file from the origin. 502 when the origin cannot be reached or answers with something that is not a
// whole response.
inline Future<UpstreamFile> fetch_upstream_file(UpstreamOrigin* origin, std::string target) {
	UpstreamFile file;
	std::unique_ptr<ByteLink> link(origin->connect ? origin->connect() : nullptr);
	if (!link) {
		co_return file;
	}
	co_await link->write(format_http_get(origin->host, target));
	std::string received;
	double deadline = now() + origin->timeout_seconds;
	for (;;) {
		std::string more = co_await link->take();
		received += more;
		HttpResponse response = parse_http_response(received);
		if (response.status == ParseStatus::complete) {
			file.status = response.code;
			file.body = std::move(response.body);
			for (const HttpHeader& header : response.headers) {
				if (header.name == "content-type") {
					file.content_type = header.value;
				}
			}
			co_return file;
		}
		if (response.status == ParseStatus::invalid || link->closed() || now() >= deadline) {
			co_return file;
		}
		co_await delay(0.01);
	}
}

} // namespace spatial_fabric

#endif

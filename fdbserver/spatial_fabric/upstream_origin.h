/*
 * upstream_origin.h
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

// The upstream origin a map can be laid over: another map service, reached as any client reaches one.
//
// A map with an upstream answers what it holds and forwards everything else (map_dispatch.h). Forwarding
// is nothing new: an action goes to the upstream as a Socket.IO request over the WebSocket carrier, a file
// as an HTTP GET, both through the client code a browser uses (map_client.h). Each of this map's clients has
// its own session at the upstream, so that what the upstream knows of a client (whether it logged in) is
// that client's, and the events the upstream pushes reach the client they are for.
//
// A map with no upstream sends nothing anywhere. This is the one place a request leaves the cluster, and
// it goes only to the origin the operator named.
//
// The bytes travel over a ByteLink. A role makes one from a connection to the origin's address; the
// overlay gate makes one that leads to a second map in the same cluster.
#ifndef FDBSERVER_SPATIAL_FABRIC_UPSTREAM_ORIGIN_H
#define FDBSERVER_SPATIAL_FABRIC_UPSTREAM_ORIGIN_H

#include "fdbserver/spatial_fabric/http_request.h"
#include "fdbserver/spatial_fabric/map_client.h"

#include "flow/CoroUtils.h"
#include "flow/flow.h"

#include <cstdint>
#include <functional>
#include <memory>
#include <string>
#include <vector>

namespace spatial_fabric {

struct ByteLink {
	virtual ~ByteLink() = default;
	// Hands bytes to the origin.
	virtual void write(std::string bytes) = 0;
};

struct UpstreamFile {
	int status = 502;
	std::string content_type;
	std::string body;
	bool from_upstream = false; // not this map's own: nothing here vouches for it
};

struct UpstreamOrigin {
	// Opens a link to the origin; what the origin sends is handed to `from_origin`. Null when the origin cannot
	// be reached.
	std::function<std::shared_ptr<ByteLink>(Address<std::string> from_origin)> connect;
	std::string host;
	double timeout_seconds = 5.0;
	size_t maximum_file = 67108864; // the longest file taken from the origin
};

// One of this map's clients, as the origin sees it.
struct UpstreamSession {
	ClientSession client;
	WebSocketClientLink carrier;
	std::shared_ptr<ByteLink> link;
	bool failed = false; // it did not answer in time; the next request opens another

	UpstreamSession() : client(false, 1.0), carrier(&client) {}
};

// The answer the origin gives to `action`, or the stock failure answer when the origin cannot be reached,
// closes, or does not answer in time. `session` is the client's own; it is made here on first use and
// made again after a failure. Every event the origin pushes for the client is handed to `relay`, from the
// moment the session is made and for as long as it lives.
inline Future<std::string> forward_upstream_action(UpstreamOrigin* origin,
                                                   std::shared_ptr<UpstreamSession>* session,
                                                   Address<std::string> relay,
                                                   std::string action,
                                                   std::string data_json) {
	const std::string failed_answer = "{\"nResult\":-1,\"aResultSet\":[]}";
	if (!*session || (*session)->failed || (*session)->carrier.ended.isSet()) {
		std::shared_ptr<UpstreamSession> made = std::make_shared<UpstreamSession>();
		PromiseStream<WebSocketClientEnd::Event> to_carrier = made->carrier.mailbox;
		Address<std::string> from_origin = [to_carrier](std::string bytes) mutable {
			WebSocketClientEnd::Event event;
			event.kind = WebSocketClientEnd::EventKind::bytes;
			event.text = std::move(bytes);
			to_carrier.send(event);
		};
		made->link = origin->connect ? origin->connect(from_origin) : std::shared_ptr<ByteLink>();
		if (!made->link) {
			co_return failed_answer;
		}
		std::shared_ptr<ByteLink> link = made->link;
		made->carrier.write = [link](std::string bytes) { link->write(std::move(bytes)); };
		made->client.refreshed = relay;
		made->carrier.start(origin->host);
		*session = made;
	}
	// Held here, so that a session replaced while this request waits is not let go under it.
	std::shared_ptr<UpstreamSession> held = *session;
	std::string answer = co_await ask_client(&held->client, action, data_json, origin->timeout_seconds);
	if (answer.empty()) {
		held->failed = true;
		co_return failed_answer;
	}
	co_return answer;
}

// One request on a link of its own, and the origin's whole answer. Its status is not `complete` when the origin
// cannot be reached, does not answer in time, or answers with something else.
inline Future<HttpResponse> exchange_with_origin(UpstreamOrigin* origin, std::string request) {
	HttpResponse response;
	PromiseStream<std::string> arrived;
	Address<std::string> from_origin = [arrived](std::string bytes) mutable { arrived.send(std::move(bytes)); };
	std::shared_ptr<ByteLink> link = origin->connect ? origin->connect(from_origin) : std::shared_ptr<ByteLink>();
	if (!link) {
		co_return response;
	}
	link->write(std::move(request));
	std::string received;
	Future<Void> deadline = delay(origin->timeout_seconds);
	FutureStream<std::string> pieces = arrived.getFuture();
	for (;;) {
		bool late = false;
		co_await Choose()
		    .When(pieces, [&received](std::string const& piece) { received += piece; })
		    .When(deadline, [&late](Void const&) { late = true; })
		    .run();
		if (late) {
			co_return HttpResponse();
		}
		// Woken from inside the link's own actor: go on from the event loop, since returning lets the link go.
		co_await delay(0);
		response = parse_http_response(received, 16384, origin->maximum_file);
		if (response.status == ParseStatus::complete) {
			co_return response;
		}
		if (response.status == ParseStatus::invalid) {
			co_return HttpResponse();
		}
	}
}

// A file from the origin. 502 when the origin cannot be reached or answers with something that is not a
// whole response.
inline Future<UpstreamFile> fetch_upstream_file(UpstreamOrigin* origin, std::string target) {
	UpstreamFile file;
	HttpResponse response = co_await exchange_with_origin(origin, format_http_get(origin->host, target));
	if (response.status != ParseStatus::complete) {
		co_return file;
	}
	file.status = response.code;
	file.body = std::move(response.body);
	for (const HttpHeader& header : response.headers) {
		if (header.name == "content-type") {
			file.content_type = header.value;
		}
	}
	co_return file;
}

} // namespace spatial_fabric

#endif

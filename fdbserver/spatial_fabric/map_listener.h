/*
 * map_listener.h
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

// A hub on a real port: the map's files and its Socket.IO service, to whoever connects.
//
// This is all the socket there is. A connection that is accepted becomes a WebSocketServerConnection
// (map_connection.h), which is the same object the gates drive over a pipe; here two actors stand where the
// pipe stood, one handing it the bytes that arrive and one writing the bytes it gives back.
//
// An address marked TLS is served over TLS with the process's own certificate and key, as any connection of
// the process is.
#ifndef FDBSERVER_SPATIAL_FABRIC_MAP_LISTENER_H
#define FDBSERVER_SPATIAL_FABRIC_MAP_LISTENER_H

#include "fdbserver/spatial_fabric/map_connection.h"

#include "flow/IConnection.h"
#include "flow/Net2Packet.h"
#include "flow/flow.h"
#include "flow/genericactors.h"
#include "flow/network.h"
#include "flow/serialize.h"

#include <memory>
#include <string>
#include <vector>

namespace spatial_fabric {

// Writes what the server end has to say, in order. A null in the stream is the end: the connection is closed
// once everything before it has been written.
inline Future<Void> write_map_connection(Reference<IConnection> connection, FutureStream<std::string> outgoing) {
	for (;;) {
		std::string bytes;
		co_await Choose().When(outgoing, [&bytes](std::string const& next) { bytes = next; }).run();
		if (bytes.empty()) {
			co_return;
		}
		UnsentPacketQueue queue;
		PacketWriter writer(queue.getWriteBuffer(bytes.size()), nullptr, Unversioned());
		writer.serializeBytes(
		    StringRef(reinterpret_cast<const uint8_t*>(bytes.data()), static_cast<int>(bytes.size())));
		queue.setWriteBuffer(writer.finish());
		while (!queue.empty()) {
			int sent = connection->write(queue.getUnsent());
			queue.sent(sent);
			if (queue.empty()) {
				break;
			}
			co_await connection->onWritable();
			co_await yield(TaskPriority::WriteSocket);
		}
	}
}

inline Future<Void> serve_map_connection(MapHub* hub, Reference<IConnection> connection, SessionOptions options) {
	// The name of a session names its kept answers in the cluster, so it must be no other process's either.
	std::shared_ptr<WebSocketServerConnection> server =
	    std::make_shared<WebSocketServerConnection>(hub, deterministicRandom()->randomUniqueID().toString(), options);
	server->asker = asker_of_address(connection->getPeerAddress().ip);
	PromiseStream<std::string> outgoing;
	server->write = [outgoing](std::string bytes) mutable { outgoing.send(std::move(bytes)); };
	bool failed = false;
	Future<Void> writing;
	try {
		co_await connection->acceptHandshake();
		writing = write_map_connection(connection, outgoing.getFuture());
		server->start();
		std::vector<uint8_t> buffer(65536);
		while (server->machine.state != WebSocketServerEnd::State::closed) {
			int count = connection->read(&buffer[0], &buffer[0] + buffer.size());
			if (count > 0) {
				server->deliver(std::string(reinterpret_cast<const char*>(&buffer[0]), static_cast<size_t>(count)));
				// The server end acts on them from the event loop's next turn, not inside this read.
				co_await delay(0);
				continue;
			}
			co_await connection->onReadable();
		}
		// What the server end wrote as it closed is still to go out.
		outgoing.send(std::string());
		co_await timeout(writing, 5.0, Void());
	} catch (Error& error) {
		if (error.code() == error_code_actor_cancelled) {
			throw;
		}
		failed = true;
	}
	if (failed) {
		// The far end is gone: the session above must know, or it would wait for its ping's timeout.
		server->session.to_engine(EngineIoServer::EventKind::close, std::string());
	}
	writing.cancel();
	connection->close();
	co_return;
}

// A link to an upstream origin over a connection of this process: the overlay's way out (upstream_origin.h).
// With `tls`, the origin is authenticated by its certificate chain and its name, as any external server is.
struct ConnectionLink final : ByteLink {
	PromiseStream<std::string> outgoing;
	Future<Void> actor;

	ConnectionLink(std::string host, std::string service, bool tls, Address<std::string> from_origin) {
		actor = run(std::move(host), std::move(service), tls, outgoing.getFuture(), std::move(from_origin));
	}
	~ConnectionLink() override { actor.cancel(); }

	void write(std::string bytes) override { outgoing.send(std::move(bytes)); }

	static Future<Void> run(std::string host,
	                        std::string service,
	                        bool tls,
	                        FutureStream<std::string> outgoing,
	                        Address<std::string> from_origin) {
		// An origin that cannot be reached, or that closes, says nothing more: whoever asked times out.
		try {
			std::vector<NetworkAddress> addresses =
			    co_await INetworkConnections::net()->resolveTCPEndpoint(host, service);
			if (addresses.empty()) {
				co_return;
			}
			NetworkAddress address(addresses[0].ip, addresses[0].port, true, tls);
			Reference<IConnection> connection =
			    co_await INetworkConnections::net()->connectExternalWithHostname(address, host);
			co_await connection->connectHandshake();
			Future<Void> writing = write_map_connection(connection, outgoing);
			std::vector<uint8_t> buffer(65536);
			for (;;) {
				int count = connection->read(&buffer[0], &buffer[0] + buffer.size());
				if (count > 0) {
					from_origin(std::string(reinterpret_cast<const char*>(&buffer[0]), static_cast<size_t>(count)));
					continue;
				}
				co_await connection->onReadable();
			}
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
		}
		co_return;
	}
};

// Serves until cancelled. Each connection has its own actor; one that ends is forgotten.
inline Future<Void> listen_for_map(MapHub* hub, NetworkAddress address, SessionOptions options) {
	Reference<IListener> listener = INetworkConnections::net()->listen(address);
	ActorCollection connections(false);
	for (;;) {
		Reference<IConnection> connection = co_await listener->accept();
		if (connection) {
			connections.add(serve_map_connection(hub, connection, options));
		}
	}
}

} // namespace spatial_fabric

#endif

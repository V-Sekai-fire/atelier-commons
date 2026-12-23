/*
 * map_client.h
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

// A client's end of a session as actors: the machines of socket_io_client.h and web_socket_carrier.h, each
// run by an actor with a mailbox, and joined by addresses.
//
//   ClientSession         the Socket.IO client. Ask it with ask_client; it says what the server pushed.
//   WebSocketClientLink   the WebSocket carrier under a ClientSession, over bytes.
//
// Neither owns a socket. Whoever has the bytes (a connection, or a gate's pipe) gives the link an address to
// write to and puts what arrives in the link's mailbox.
#ifndef FDBSERVER_SPATIAL_FABRIC_MAP_CLIENT_H
#define FDBSERVER_SPATIAL_FABRIC_MAP_CLIENT_H

#include "fdbserver/spatial_fabric/socket_io_client.h"
#include "fdbserver/spatial_fabric/state_machine.h"
#include "fdbserver/spatial_fabric/web_socket_carrier.h"

#include "flow/IRandom.h"
#include "flow/flow.h"
#include "flow/genericactors.h"

#include <cstdint>
#include <map>
#include <string>
#include <vector>

namespace spatial_fabric {

struct ClientSession {
	SocketIoClient machine;
	PromiseStream<SocketIoClient::Event> mailbox;
	Address<std::string> transmit; // Engine.IO packets, to the carrier
	Address<std::string> refreshed; // the text of each `refresh` the server pushed; may be unset
	Address<std::string> recovered; // the text of each `recover` the server pushed; may be unset
	Address<bool> connected; // told each time the connect is answered; may be unset
	Address<std::string> answered; // each answer as it arrives, before its asker has it; may be unset
	Promise<Void> first_connected;
	std::map<uint64_t, Promise<std::string>> waiting; // the askers, by acknowledgement id
	uint64_t next_identifier = 0;
	Future<Void> actor;

	ClientSession(bool lossy, double resend_seconds) : machine(lossy, resend_seconds) {}
	ClientSession(const ClientSession&) = delete;
	~ClientSession() { actor.cancel(); }

	void start() {
		actor = run_state_machine(&machine, mailbox.getFuture(), this);
		mailbox.send(SocketIoClient::Event());
	}

	Future<Void> perform(const SocketIoClient::Action& action, std::vector<SocketIoClient::Event>&) {
		switch (action.kind) {
		case SocketIoClient::ActionKind::transmit:
			if (transmit) {
				transmit(action.text);
			}
			break;
		case SocketIoClient::ActionKind::answer: {
			if (answered) {
				answered(action.text);
			}
			std::map<uint64_t, Promise<std::string>>::iterator asker = waiting.find(action.identifier);
			if (asker != waiting.end()) {
				// Taken out first: the send runs the asker at once, and the asker may ask again before it returns.
				Promise<std::string> answer = asker->second;
				waiting.erase(asker);
				answer.send(action.text);
			}
			break;
		}
		case SocketIoClient::ActionKind::pushed:
			if (action.text == "refresh" && action.has_data && refreshed) {
				refreshed(action.data);
			} else if (action.text == "recover" && action.has_data && recovered) {
				recovered(action.data);
			}
			break;
		case SocketIoClient::ActionKind::connected:
			if (first_connected.canBeSet()) {
				first_connected.send(Void());
			}
			if (connected) {
				connected(true);
			}
			break;
		case SocketIoClient::ActionKind::timer:
			break;
		}
		return Void();
	}
};

// Asks, and waits for the answer as long as `seconds`. Empty when none came in that time.
inline Future<std::string> ask_client(ClientSession* session, std::string action, std::string data, double seconds) {
	SocketIoClient::Event emit;
	emit.kind = SocketIoClient::EventKind::emit;
	emit.identifier = session->next_identifier++;
	emit.text = std::move(action);
	emit.data = std::move(data);
	Promise<std::string> answer;
	session->waiting[emit.identifier] = answer;
	session->mailbox.send(emit);
	std::string result = co_await timeout(answer.getFuture(), seconds, std::string());
	session->waiting.erase(emit.identifier);
	// The answer was sent from inside the session's actor, and whatever carried the packet to it. The asker goes on
	// from the event loop, so that nothing it then does (ending the session, say) happens inside them.
	co_await delay(0);
	co_return result;
}

inline void draw_mask(uint8_t* mask) {
	uint32_t drawn = deterministicRandom()->randomUInt32();
	for (int index = 0; index < 4; index++) {
		mask[index] = static_cast<uint8_t>(drawn >> (8 * index));
	}
}

struct WebSocketClientLink {
	WebSocketClientEnd machine;
	PromiseStream<WebSocketClientEnd::Event> mailbox;
	Address<std::string> write; // bytes, to the far end
	ClientSession* session;
	Promise<Void> ended; // the connection failed or was closed
	Future<Void> actor;

	explicit WebSocketClientLink(ClientSession* session) : machine(1048576), session(session) {}
	WebSocketClientLink(const WebSocketClientLink&) = delete;
	~WebSocketClientLink() { actor.cancel(); }

	// Puts the bytes that arrived in the mailbox.
	void deliver(std::string bytes) {
		WebSocketClientEnd::Event event;
		event.kind = WebSocketClientEnd::EventKind::bytes;
		event.text = std::move(bytes);
		mailbox.send(event);
	}

	// A frame of the caller's own making, such as a WebSocket ping.
	void send_frame(uint8_t opcode, std::string payload) {
		WebSocketClientEnd::Event event;
		event.kind = WebSocketClientEnd::EventKind::frame;
		event.opcode = opcode;
		event.text = std::move(payload);
		draw_mask(event.mask);
		mailbox.send(event);
	}

	void start(std::string host) {
		PromiseStream<WebSocketClientEnd::Event> to_link = mailbox;
		session->transmit = [to_link](std::string packet) mutable {
			WebSocketClientEnd::Event event;
			event.kind = WebSocketClientEnd::EventKind::send;
			event.text = std::move(packet);
			draw_mask(event.mask);
			to_link.send(event);
		};
		actor = run_state_machine(&machine, mailbox.getFuture(), this);
		// The session first: a send runs a waiting actor at once, so the server's first packet can be on its way
		// back before the send below returns.
		session->start();
		WebSocketClientEnd::Event begin;
		begin.kind = WebSocketClientEnd::EventKind::start;
		begin.text = std::move(host);
		for (int index = 0; index < 4; index++) {
			uint32_t drawn = deterministicRandom()->randomUInt32();
			begin.key.append(reinterpret_cast<const char*>(&drawn), 4);
		}
		mailbox.send(begin);
	}

	Future<Void> perform(const WebSocketClientEnd::Action& action, std::vector<WebSocketClientEnd::Event>&) {
		switch (action.kind) {
		case WebSocketClientEnd::ActionKind::write:
			if (write) {
				write(action.text);
			}
			break;
		case WebSocketClientEnd::ActionKind::packet: {
			SocketIoClient::Event event;
			event.kind = SocketIoClient::EventKind::packet;
			event.text = action.text;
			session->mailbox.send(event);
			break;
		}
		case WebSocketClientEnd::ActionKind::ended:
			if (ended.canBeSet()) {
				ended.send(Void());
			}
			break;
		}
		return Void();
	}
};

} // namespace spatial_fabric

#endif

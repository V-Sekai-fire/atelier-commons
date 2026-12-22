/*
 * session.h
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

// The server end of one Socket.IO session, with no carrier in it: Engine.IO packets in, Engine.IO packets
// and actions to run out. A WebSocket connection and a WebTransport datagram session both drive this same
// object, so the two carriers cannot differ in what they answer.
//
// The carrier may deliver a packet twice, or not at all. Two things here make that safe:
//
//  - An event that asks for an acknowledgement is run once per acknowledgement id. While it runs, a repeat
//    is ignored; once answered, a repeat is answered again from the replay table without running anything.
//    A client that loses an answer therefore repeats the request under the same id, and an action that
//    creates something creates it once.
//  - The handshake answers are the same however often they are asked for.
//
// The caller must hand `complete` the result of every dispatched action it means to answer, in any order.
#ifndef FDBSERVER_SPATIAL_FABRIC_SESSION_H
#define FDBSERVER_SPATIAL_FABRIC_SESSION_H

#include "fdbserver/spatial_fabric/engine_io.h"
#include "fdbserver/spatial_fabric/socket_io.h"

#include <cstdint>
#include <string>
#include <string_view>
#include <vector>

namespace spatial_fabric {

struct SessionOptions {
	uint32_t ping_interval_milliseconds = 25000;
	uint32_t ping_timeout_milliseconds = 20000;
	uint32_t maximum_payload = 1000000;
	// Acknowledgement ids rise by one per request, so this many answers cover a client that has that many
	// requests outstanding at once. Past that the oldest entry is forgotten, and a repeat of it would run
	// again.
	size_t replay_capacity = 64;
	// For a carrier that can lose the open packet: a client that has not seen it sends its connect anyway,
	// and every connect is then answered with the open packet first.
	bool open_with_every_connect = false;
	// A gate's planted defect: a repeated request is run again, as if no answer had been kept.
	bool plant_no_replay = false;
};

enum class SessionOutputKind { send, dispatch, close };

struct SessionOutput {
	SessionOutputKind kind = SessionOutputKind::send;
	std::string packet; // send: one Engine.IO packet for the carrier
	std::string action; // dispatch: the event name
	bool has_argument = false;
	std::string argument; // dispatch: JSON text of the first argument
	bool wants_acknowledgement = false;
	uint64_t acknowledgement_identifier = 0;
};

class Session {
public:
	Session(std::string engine_identifier, std::string socket_identifier, SessionOptions options)
	  : engine_identifier(std::move(engine_identifier)), socket_identifier(std::move(socket_identifier)),
	    options(options) {}

	// The first packet of a session, sent as soon as the carrier is up.
	std::vector<SessionOutput> open(double now) {
		std::vector<SessionOutput> outputs;
		last_heard = now;
		next_ping = now + options.ping_interval_milliseconds / 1000.0;
		outputs.push_back(send(open_packet()));
		return outputs;
	}

	std::vector<SessionOutput> on_packet(std::string_view text, double now) {
		std::vector<SessionOutput> outputs;
		if (closed_flag) {
			return outputs;
		}
		EngineIoPacket engine_packet;
		if (text.size() > options.maximum_payload || !parse_engine_io_packet(text, engine_packet)) {
			return close(outputs);
		}
		last_heard = now;
		switch (engine_packet.type) {
		case EngineIoType::pong:
			awaiting_pong = false;
			return outputs;
		case EngineIoType::ping:
			// A probe of this carrier; the server is the one that pings in protocol 4.
			outputs.push_back(send(encode_engine_io_packet(EngineIoType::pong, engine_packet.data)));
			return outputs;
		case EngineIoType::close:
			return close(outputs);
		case EngineIoType::message:
			on_message(engine_packet.data, outputs);
			return outputs;
		default:
			return outputs;
		}
	}

	// The answer to a dispatched action. Returns nothing when the id is unknown or already answered.
	std::vector<SessionOutput> complete(uint64_t acknowledgement_identifier, std::string_view result_json) {
		std::vector<SessionOutput> outputs;
		if (closed_flag) {
			return outputs;
		}
		for (ReplayEntry& entry : replay) {
			if (entry.identifier != acknowledgement_identifier || !entry.in_flight) {
				continue;
			}
			SocketIoPacket packet;
			packet.type = SocketIoType::acknowledgement;
			packet.has_identifier = true;
			packet.identifier = acknowledgement_identifier;
			packet.data = encode_socket_io_acknowledgement_data(result_json);
			entry.in_flight = false;
			entry.packet = encode_engine_io_packet(EngineIoType::message, encode_socket_io_packet(packet));
			outputs.push_back(send(entry.packet));
			return outputs;
		}
		return outputs;
	}

	// An event from the server, such as `refresh`. Nothing is sent before the client has connected.
	std::vector<SessionOutput> push(std::string_view event_name, std::string_view argument_json) {
		std::vector<SessionOutput> outputs;
		if (closed_flag || !connected_flag) {
			return outputs;
		}
		SocketIoPacket packet;
		packet.type = SocketIoType::event;
		packet.data = encode_socket_io_event_data(event_name, argument_json);
		outputs.push_back(send(encode_engine_io_packet(EngineIoType::message, encode_socket_io_packet(packet))));
		return outputs;
	}

	// Call at least as often as the shorter of the two ping times.
	std::vector<SessionOutput> on_tick(double now) {
		std::vector<SessionOutput> outputs;
		if (closed_flag) {
			return outputs;
		}
		if (awaiting_pong && now >= pong_deadline) {
			return close(outputs);
		}
		if (!awaiting_pong && now >= next_ping) {
			awaiting_pong = true;
			pong_deadline = now + options.ping_timeout_milliseconds / 1000.0;
			next_ping = now + options.ping_interval_milliseconds / 1000.0;
			outputs.push_back(send(encode_engine_io_packet(EngineIoType::ping, "")));
		}
		return outputs;
	}

	bool connected() const { return connected_flag && !closed_flag; }
	bool closed() const { return closed_flag; }
	double last_heard_at() const { return last_heard; }
	const std::string& identifier() const { return engine_identifier; }

private:
	struct ReplayEntry {
		uint64_t identifier = 0;
		bool in_flight = false;
		std::string packet;
	};

	static SessionOutput send(std::string packet) {
		SessionOutput output;
		output.kind = SessionOutputKind::send;
		output.packet = std::move(packet);
		return output;
	}

	std::string open_packet() const {
		return encode_engine_io_open(engine_identifier,
		                             options.ping_interval_milliseconds,
		                             options.ping_timeout_milliseconds,
		                             options.maximum_payload);
	}

	std::vector<SessionOutput>& close(std::vector<SessionOutput>& outputs) {
		closed_flag = true;
		SessionOutput output;
		output.kind = SessionOutputKind::close;
		outputs.push_back(std::move(output));
		return outputs;
	}

	void on_message(std::string_view data, std::vector<SessionOutput>& outputs) {
		SocketIoPacket packet;
		if (!parse_socket_io_packet(data, packet)) {
			close(outputs);
			return;
		}
		if (packet.name_space != "/") {
			SocketIoPacket refusal;
			refusal.type = SocketIoType::connect_error;
			refusal.name_space = packet.name_space;
			refusal.data = "{\"message\":\"Invalid namespace\"}";
			outputs.push_back(send(encode_engine_io_packet(EngineIoType::message, encode_socket_io_packet(refusal))));
			return;
		}
		switch (packet.type) {
		case SocketIoType::connect: {
			connected_flag = true;
			if (options.open_with_every_connect) {
				outputs.push_back(send(open_packet()));
			}
			SocketIoPacket answer;
			answer.type = SocketIoType::connect;
			answer.data = "{\"sid\":";
			append_json_string(answer.data, socket_identifier);
			answer.data += "}";
			outputs.push_back(send(encode_engine_io_packet(EngineIoType::message, encode_socket_io_packet(answer))));
			return;
		}
		case SocketIoType::disconnect:
			close(outputs);
			return;
		case SocketIoType::event:
			on_event(packet, outputs);
			return;
		default:
			return;
		}
	}

	void on_event(const SocketIoPacket& packet, std::vector<SessionOutput>& outputs) {
		if (!connected_flag) {
			return;
		}
		SocketIoEvent event;
		if (!parse_socket_io_event(packet.data, event)) {
			close(outputs);
			return;
		}
		if (packet.has_identifier && options.plant_no_replay) {
			for (size_t index = 0; index < replay.size();) {
				if (replay[index].identifier == packet.identifier) {
					replay.erase(replay.begin() + static_cast<std::ptrdiff_t>(index));
					replay_next = 0;
				} else {
					index++;
				}
			}
		}
		if (packet.has_identifier) {
			for (const ReplayEntry& entry : replay) {
				if (entry.identifier != packet.identifier) {
					continue;
				}
				if (!entry.in_flight) {
					outputs.push_back(send(entry.packet));
				}
				return;
			}
			ReplayEntry fresh;
			fresh.identifier = packet.identifier;
			fresh.in_flight = true;
			if (replay.size() < options.replay_capacity) {
				replay.push_back(std::move(fresh));
			} else {
				replay[replay_next] = std::move(fresh);
				replay_next = (replay_next + 1) % options.replay_capacity;
			}
		}
		SessionOutput output;
		output.kind = SessionOutputKind::dispatch;
		output.action = std::move(event.name);
		output.has_argument = event.has_argument;
		output.argument = std::move(event.argument);
		output.wants_acknowledgement = packet.has_identifier;
		output.acknowledgement_identifier = packet.identifier;
		outputs.push_back(std::move(output));
	}

	std::string engine_identifier;
	std::string socket_identifier;
	SessionOptions options;
	bool connected_flag = false;
	bool closed_flag = false;
	bool awaiting_pong = false;
	double last_heard = 0;
	double next_ping = 0;
	double pong_deadline = 0;
	std::vector<ReplayEntry> replay;
	size_t replay_next = 0;
};

} // namespace spatial_fabric

#endif

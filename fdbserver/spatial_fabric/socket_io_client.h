/*
 * socket_io_client.h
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

// The client end of a Socket.IO session as a state machine (state_machine.h), with no carrier in it:
// Engine.IO packets in, Engine.IO packets out. The gates' clients, the overlay's upstream session and the
// headless browser are all this machine.
//
// On a carrier that loses packets (`lossy`), it does what design/PROTOCOL.md asks of a client: it sends its
// connect until it is answered, and sends a request again, under the same acknowledgement id, until that
// request is answered. Each of those is a timer, and so an event. On a carrier that does not lose packets it
// never sends anything twice.
//
// RootFollower is the other half of surviving loss: it follows a root and its children by the events it is
// pushed, and says when it must read the root again because an event went missing.
#ifndef FDBSERVER_SPATIAL_FABRIC_SOCKET_IO_CLIENT_H
#define FDBSERVER_SPATIAL_FABRIC_SOCKET_IO_CLIENT_H

#include "fdbserver/spatial_fabric/engine_io.h"
#include "fdbserver/spatial_fabric/socket_io.h"

#include "rapidjson/document.h"

#include <cstdint>
#include <map>
#include <string>
#include <string_view>
#include <vector>

namespace spatial_fabric {

struct ClientRequest {
	uint64_t identifier = 0;
	std::string packet;
	bool sent = false;
	bool answered = false;
	int answers = 0; // how many times an answer for this id arrived
};

class SocketIoClient {
public:
	// idle: not started. connecting: the connect is not yet answered. connected: requests go out.
	enum class State { idle, connecting, connected };
	enum class EventKind { start, packet, emit, carrier_reset, timeout };
	struct Event {
		EventKind kind = EventKind::start;
		std::string text; // packet: one Engine.IO packet. emit: the action's name.
		std::string data; // emit: the action's data, JSON
		uint64_t identifier = 0; // emit: the acknowledgement id, which the asker chose and no other request has
		int timer = 0;
	};
	// transmit: a packet for the carrier. answer: the result of the request `identifier`, said once.
	// pushed: an event from the server. connected: the connect was answered.
	enum class ActionKind { transmit, answer, pushed, connected, timer };
	struct Action {
		ActionKind kind = ActionKind::connected;
		std::string text; // transmit: the packet. answer: the result, JSON. pushed: the event's name.
		std::string data; // pushed: the event's first argument, JSON
		bool has_data = false;
		uint64_t identifier = 0;
		int timer = 0;
		double seconds = 0;
	};
	// The connect's timer. A request's timer is this plus one plus its identifier.
	static constexpr int CONNECT_TIMER = 0;

	SocketIoClient(bool lossy, double resend_seconds) : lossy(lossy), resend_seconds(resend_seconds) {}

	State state = State::idle;
	bool stopped() const { return false; }

	static bool timer_request(const Action& action, int& timer, double& seconds) {
		timer = action.timer;
		seconds = action.seconds;
		return action.kind == ActionKind::timer;
	}

	static Event timeout_event(int timer) {
		Event event;
		event.kind = EventKind::timeout;
		event.timer = timer;
		return event;
	}

	std::vector<Action> handle_event(const Event& event) {
		std::vector<Action> actions;
		switch (event.kind) {
		case EventKind::start:
		case EventKind::carrier_reset:
			// A new carrier under the same session: the client connects again, and when it is answered every
			// request not yet answered is asked again under the id it had, so the server answers it once
			// however many carriers it took. On a reliable carrier the connect waits for the open packet, as
			// the Socket.IO client's does.
			state = State::connecting;
			if (lossy) {
				send_connect(actions);
			}
			return actions;
		case EventKind::emit: {
			ClientRequest request;
			request.identifier = event.identifier;
			SocketIoPacket packet;
			packet.type = SocketIoType::event;
			packet.has_identifier = true;
			packet.identifier = event.identifier;
			packet.data = encode_socket_io_event_data(event.text, event.data);
			request.packet = encode_engine_io_packet(EngineIoType::message, encode_socket_io_packet(packet));
			requests.push_back(std::move(request));
			if (state == State::connected) {
				send_request(requests.back(), actions);
			}
			return actions;
		}
		case EventKind::timeout:
			if (event.timer == CONNECT_TIMER) {
				if (state == State::connecting) {
					resends++;
					send_connect(actions);
				}
				return actions;
			}
			for (ClientRequest& request : requests) {
				if (timer_of(request) == event.timer && request.sent && !request.answered &&
				    state == State::connected) {
					resends++;
					send_request(request, actions);
				}
			}
			return actions;
		case EventKind::packet:
			on_packet(event.text, actions);
			return actions;
		}
		return actions;
	}

	// What a gate reads once its script is over.
	uint64_t resend_count() const { return resends; }
	const std::vector<ClientRequest>& all_requests() const { return requests; }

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

	static int timer_of(const ClientRequest& request) {
		return CONNECT_TIMER + 1 + static_cast<int>(request.identifier);
	}

	void send_connect(std::vector<Action>& actions) {
		actions.push_back(transmit("40"));
		if (lossy) {
			actions.push_back(start(CONNECT_TIMER, resend_seconds));
		}
	}

	void send_request(ClientRequest& request, std::vector<Action>& actions) {
		request.sent = true;
		actions.push_back(transmit(request.packet));
		if (lossy) {
			actions.push_back(start(timer_of(request), resend_seconds));
		}
	}

	void on_packet(const std::string& text, std::vector<Action>& actions) {
		EngineIoPacket engine_packet;
		if (!parse_engine_io_packet(text, engine_packet)) {
			return;
		}
		if (engine_packet.type == EngineIoType::open) {
			if (state == State::connecting && !lossy) {
				send_connect(actions);
			}
			return;
		}
		if (engine_packet.type == EngineIoType::ping) {
			actions.push_back(transmit(encode_engine_io_packet(EngineIoType::pong, engine_packet.data)));
			return;
		}
		if (engine_packet.type != EngineIoType::message) {
			return;
		}
		SocketIoPacket packet;
		if (!parse_socket_io_packet(engine_packet.data, packet)) {
			return;
		}
		if (packet.type == SocketIoType::connect) {
			if (state != State::connecting) {
				return;
			}
			state = State::connected;
			actions.push_back(start(CONNECT_TIMER, -1));
			Action connected;
			connected.kind = ActionKind::connected;
			actions.push_back(std::move(connected));
			for (ClientRequest& request : requests) {
				if (!request.answered) {
					send_request(request, actions);
				}
			}
		} else if (packet.type == SocketIoType::acknowledgement && packet.has_identifier) {
			for (ClientRequest& request : requests) {
				if (request.identifier != packet.identifier) {
					continue;
				}
				request.answers++;
				if (request.answered) {
					continue;
				}
				request.answered = true;
				actions.push_back(start(timer_of(request), -1));
				Action answer;
				answer.kind = ActionKind::answer;
				answer.identifier = request.identifier;
				// The data is a one-element list holding the result.
				answer.text = packet.data.size() >= 2 ? packet.data.substr(1, packet.data.size() - 2) : std::string();
				actions.push_back(std::move(answer));
			}
		} else if (packet.type == SocketIoType::event) {
			SocketIoEvent event;
			if (parse_socket_io_event(packet.data, event)) {
				Action pushed;
				pushed.kind = ActionKind::pushed;
				pushed.text = std::move(event.name);
				pushed.has_data = event.has_argument;
				pushed.data = std::move(event.argument);
				actions.push_back(std::move(pushed));
			}
		}
	}

	bool lossy;
	double resend_seconds;
	uint64_t resends = 0;
	std::vector<ClientRequest> requests;
};

struct FollowedObject {
	std::string name;
	uint64_t events = 0;
};

// A root and its physical children, kept up to date from `refresh` events. Each object's events are
// numbered by twEventIz, so an event numbered past the next one expected means one was lost: the follower
// then asks to read the root again (`needs_read`), and takes that read with `apply_root`.
class RootFollower {
public:
	explicit RootFollower(uint64_t root_index) : root_index(root_index) {}

	void on_refresh(std::string_view event_json) {
		rapidjson::Document event;
		event.Parse<JAVASCRIPT_PARSE>(event_json.data(), event_json.size());
		if (event.HasParseError() || !event.IsObject() || !event.HasMember("pControl") ||
		    !event["pControl"].IsObject() || !event.HasMember("sType") || !event["sType"].IsString()) {
			needs_read = true;
			return;
		}
		const rapidjson::Value& control = event["pControl"];
		if (!is_pair(control, "Self") || !is_pair(control, "Child") || !control.HasMember("twEventIz") ||
		    !control["twEventIz"].IsUint64()) {
			needs_read = true;
			return;
		}
		uint64_t object_class = control["Self"]["wClass"].GetUint64();
		uint64_t index = control["Self"]["twObjectIx"].GetUint64();
		uint64_t child_index = control["Child"]["twObjectIx"].GetUint64();
		uint64_t numbered = control["twEventIz"].GetUint64();
		std::string type(event["sType"].GetString(), event["sType"].GetStringLength());
		if (object_class == 70 && index == root_index) {
			if (numbered < root_events) {
				return; // one already taken, come again or come late
			}
			if (numbered > root_events) {
				needs_read = true;
				return;
			}
			root_events++;
			if (type == "RMPOBJECT_OPEN") {
				FollowedObject child;
				child.name = name_in(event, "pChild");
				children[child_index] = child;
			} else if (type == "RMPOBJECT_CLOSE") {
				children.erase(child_index);
			}
			return;
		}
		if (object_class != 73) {
			return;
		}
		if (!children.contains(index) || numbered > children[index].events) {
			needs_read = true;
			return;
		}
		FollowedObject& found = children[index];
		if (numbered < found.events) {
			return;
		}
		found.events++;
		if (type == "NAME") {
			found.name = name_in(event, "pObject");
		}
	}

	// Takes the answer to RMRoot:update. A read older than what has been followed since is not taken.
	void apply_root(std::string_view result_json) {
		rapidjson::Document result;
		result.Parse<JAVASCRIPT_PARSE>(result_json.data(), result_json.size());
		if (result.HasParseError() || !result.IsObject() || !result.HasMember("nResult") ||
		    result["nResult"].GetInt() != 0 || !result["aResultSet"].IsArray() || result["aResultSet"].Size() != 4 ||
		    result["aResultSet"][0].Size() != 1) {
			return;
		}
		rapidjson::Document root;
		if (!parse_object(result["aResultSet"][0][0], root)) {
			return;
		}
		uint64_t read_events = root["ObjectHead"]["twEventIz"].GetUint64();
		if (read_events < root_events) {
			needs_read = true;
			return;
		}
		std::map<uint64_t, FollowedObject> read_children;
		const rapidjson::Value& rows = result["aResultSet"][3];
		for (rapidjson::SizeType row = 0; row < rows.Size(); row++) {
			rapidjson::Document object;
			if (!parse_object(rows[row], object)) {
				return;
			}
			FollowedObject child;
			if (!object.HasMember("wsName") || !object["wsName"].IsString()) {
				return;
			}
			child.name = std::string(object["wsName"].GetString(), object["wsName"].GetStringLength());
			child.events = object["ObjectHead"]["twEventIz"].GetUint64();
			uint64_t index = object["ObjectHead"]["Self"]["twObjectIx"].GetUint64();
			// An object followed past this read keeps what it was followed to.
			bool followed_past = children.contains(index) && children.at(index).events > child.events;
			read_children[index] = followed_past ? children.at(index) : child;
		}
		root_events = read_events;
		children = std::move(read_children);
		needs_read = false;
	}

	// One line that is equal for two followers exactly when they hold the same root and children.
	std::string state() const {
		std::string text = "root@" + std::to_string(root_events);
		for (const std::pair<const uint64_t, FollowedObject>& child : children) {
			text +=
			    ";" + std::to_string(child.first) + "=" + child.second.name + "@" + std::to_string(child.second.events);
		}
		return text;
	}

	bool needs_read = true; // nothing is known until the root has been read once
	uint64_t root_index;
	uint64_t root_events = 0;
	std::map<uint64_t, FollowedObject> children;

private:
	static std::string name_in(const rapidjson::Value& event, const char* member) {
		if (event.HasMember(member) && event[member].IsObject() && event[member].HasMember("wsName") &&
		    event[member]["wsName"].IsString()) {
			return std::string(event[member]["wsName"].GetString(), event[member]["wsName"].GetStringLength());
		}
		return std::string();
	}

	// An object's class and index, as `Self`, `Child` and `Parent` hold them.
	static bool is_pair(const rapidjson::Value& holder, const char* member) {
		return holder.IsObject() && holder.HasMember(member) && holder[member].IsObject() &&
		       holder[member].HasMember("wClass") && holder[member]["wClass"].IsUint64() &&
		       holder[member].HasMember("twObjectIx") && holder[member]["twObjectIx"].IsUint64();
	}

	static bool parse_object(const rapidjson::Value& row, rapidjson::Document& object) {
		if (!row.IsObject() || !row.HasMember("Object") || !row["Object"].IsString()) {
			return false;
		}
		object.Parse<JAVASCRIPT_PARSE>(row["Object"].GetString(), row["Object"].GetStringLength());
		return !object.HasParseError() && object.IsObject() && object.HasMember("ObjectHead") &&
		       is_pair(object["ObjectHead"], "Self") && object["ObjectHead"].HasMember("twEventIz") &&
		       object["ObjectHead"]["twEventIz"].IsUint64();
	}
};

} // namespace spatial_fabric

#endif

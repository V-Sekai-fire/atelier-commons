/*
 * socket_io_client.h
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

// The client end of a Socket.IO session, with no carrier in it: Engine.IO packets in, Engine.IO packets
// out. The gates' clients, the overlay's upstream session and the headless browser are all this object.
//
// On a carrier that loses packets (`lossy`), it does what design/PROTOCOL.md asks of a client: it sends
// its connect until it is answered, and sends a request again, under the same acknowledgement id, until
// that request is answered. On a carrier that does not, it never sends anything twice.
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
	double last_sent = 0;
	bool sent = false;
	bool answered = false;
	int answers = 0; // how many times an answer for this id arrived
	std::string result;
};

class SocketIoClient {
public:
	SocketIoClient(bool lossy, double resend_seconds) : lossy(lossy), resend_seconds(resend_seconds) {}

	// On a lossy carrier the connect goes out at once, and again until answered. On a reliable one it waits
	// for the open packet, as the Socket.IO client does.
	void start(double now) {
		started = true;
		if (lossy) {
			send_connect(now);
		}
	}

	// Queues a request and returns its acknowledgement id.
	uint64_t emit(std::string_view action, std::string_view data_json, double now) {
		ClientRequest request;
		request.identifier = next_identifier++;
		SocketIoPacket packet;
		packet.type = SocketIoType::event;
		packet.has_identifier = true;
		packet.identifier = request.identifier;
		packet.data = encode_socket_io_event_data(action, data_json);
		request.packet = encode_engine_io_packet(EngineIoType::message, encode_socket_io_packet(packet));
		requests.push_back(std::move(request));
		flush(now);
		return requests.back().identifier;
	}

	void on_packet(std::string_view text, double now) {
		EngineIoPacket engine_packet;
		if (!parse_engine_io_packet(text, engine_packet)) {
			return;
		}
		if (engine_packet.type == EngineIoType::open) {
			opened = true;
			if (!connected_flag && !lossy) {
				send_connect(now);
			}
			return;
		}
		if (engine_packet.type == EngineIoType::ping) {
			outbox.push_back(encode_engine_io_packet(EngineIoType::pong, engine_packet.data));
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
			connected_flag = true;
			flush(now);
		} else if (packet.type == SocketIoType::acknowledgement && packet.has_identifier) {
			for (ClientRequest& request : requests) {
				if (request.identifier != packet.identifier) {
					continue;
				}
				request.answers++;
				if (!request.answered) {
					request.answered = true;
					// The data is a one-element list holding the result.
					request.result =
					    packet.data.size() >= 2 ? packet.data.substr(1, packet.data.size() - 2) : std::string();
				}
			}
		} else if (packet.type == SocketIoType::event) {
			SocketIoEvent event;
			if (parse_socket_io_event(packet.data, event)) {
				events.push_back(std::move(event));
			}
		}
	}

	// The carrier under this session was lost and a new one is up. The session is the same one: the client
	// connects again, and every request not yet answered is asked again under the id it had, so the server
	// answers it once however many carriers it took.
	void carrier_reset(double now) {
		connected_flag = false;
		opened = false;
		for (ClientRequest& request : requests) {
			if (request.sent && !request.answered) {
				request.last_sent = now - resend_seconds;
			}
		}
		if (started && lossy) {
			send_connect(now);
		}
	}

	// Sends again what a lossy carrier may have lost. Does nothing on a reliable one.
	void on_tick(double now) {
		if (!lossy || !started) {
			return;
		}
		if (!connected_flag) {
			if (now - connect_sent >= resend_seconds) {
				send_connect(now);
				resends++;
			}
			return;
		}
		for (ClientRequest& request : requests) {
			if (request.sent && !request.answered && now - request.last_sent >= resend_seconds) {
				outbox.push_back(request.packet);
				request.last_sent = now;
				resends++;
			}
		}
	}

	std::vector<std::string> take_outbox() {
		std::vector<std::string> taken;
		taken.swap(outbox);
		return taken;
	}

	std::vector<SocketIoEvent> take_events() {
		std::vector<SocketIoEvent> taken;
		taken.swap(events);
		return taken;
	}

	const ClientRequest* find(uint64_t identifier) const {
		for (const ClientRequest& request : requests) {
			if (request.identifier == identifier) {
				return &request;
			}
		}
		return nullptr;
	}

	bool connected() const { return connected_flag; }
	bool saw_open() const { return opened; }
	uint64_t resend_count() const { return resends; }
	const std::vector<ClientRequest>& all_requests() const { return requests; }

private:
	void send_connect(double now) {
		outbox.push_back("40");
		connect_sent = now;
	}

	void flush(double now) {
		if (!connected_flag) {
			return;
		}
		for (ClientRequest& request : requests) {
			if (!request.sent) {
				outbox.push_back(request.packet);
				request.sent = true;
				request.last_sent = now;
			}
		}
	}

	bool lossy;
	double resend_seconds;
	bool started = false;
	bool opened = false;
	bool connected_flag = false;
	double connect_sent = 0;
	uint64_t next_identifier = 0;
	uint64_t resends = 0;
	std::vector<ClientRequest> requests;
	std::vector<std::string> outbox;
	std::vector<SocketIoEvent> events;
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
		event.Parse(event_json.data(), event_json.size());
		if (event.HasParseError() || !event.IsObject() || !event.HasMember("pControl") ||
		    !event["pControl"].IsObject() || !event.HasMember("sType") || !event["sType"].IsString()) {
			needs_read = true;
			return;
		}
		const rapidjson::Value& control = event["pControl"];
		if (!control.HasMember("wClass_Object") || !control.HasMember("twObjectIx") ||
		    !control.HasMember("twEventIz") || !control.HasMember("twChildIx")) {
			needs_read = true;
			return;
		}
		uint64_t object_class = control["wClass_Object"].GetUint64();
		uint64_t index = control["twObjectIx"].GetUint64();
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
				children[control["twChildIx"].GetUint64()] = child;
			}
			return;
		}
		if (object_class != 73) {
			return;
		}
		std::map<uint64_t, FollowedObject>::iterator found = children.find(index);
		if (found == children.end() || numbered > found->second.events) {
			needs_read = true;
			return;
		}
		if (numbered < found->second.events) {
			return;
		}
		found->second.events++;
		if (type == "NAME") {
			found->second.name = name_in(event, "pObject");
		}
	}

	// Takes the answer to RMRoot:update. A read older than what has been followed since is not taken.
	void apply_root(std::string_view result_json) {
		rapidjson::Document result;
		result.Parse(result_json.data(), result_json.size());
		if (result.HasParseError() || !result.IsObject() || !result.HasMember("nResult") ||
		    result["nResult"].GetInt() != 0 || !result["aResultSet"].IsArray() || result["aResultSet"].Size() != 4 ||
		    result["aResultSet"][0].Size() != 1) {
			return;
		}
		rapidjson::Document root;
		if (!parse_object(result["aResultSet"][0][0], root)) {
			return;
		}
		uint64_t read_events = root["pObjectHead"]["twEventIz"].GetUint64();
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
			child.name = std::string(object["pName"]["wsRMPObjectId"].GetString(),
			                         object["pName"]["wsRMPObjectId"].GetStringLength());
			child.events = object["pObjectHead"]["twEventIz"].GetUint64();
			uint64_t index = object["pObjectHead"]["twObjectIx"].GetUint64();
			std::map<uint64_t, FollowedObject>::const_iterator known = children.find(index);
			// An object followed past this read keeps what it was followed to.
			read_children[index] =
			    known != children.end() && known->second.events > child.events ? known->second : child;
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
		if (event.HasMember(member) && event[member].IsObject() && event[member].HasMember("pName") &&
		    event[member]["pName"].IsObject() && event[member]["pName"].HasMember("wsRMPObjectId") &&
		    event[member]["pName"]["wsRMPObjectId"].IsString()) {
			return std::string(event[member]["pName"]["wsRMPObjectId"].GetString(),
			                   event[member]["pName"]["wsRMPObjectId"].GetStringLength());
		}
		return std::string();
	}

	static bool parse_object(const rapidjson::Value& row, rapidjson::Document& object) {
		if (!row.IsObject() || !row.HasMember("Object") || !row["Object"].IsString()) {
			return false;
		}
		object.Parse(row["Object"].GetString(), row["Object"].GetStringLength());
		return !object.HasParseError() && object.IsObject() && object.HasMember("pObjectHead") &&
		       object["pObjectHead"].IsObject() && object["pObjectHead"].HasMember("twEventIz") &&
		       object["pObjectHead"].HasMember("twObjectIx");
	}
};

} // namespace spatial_fabric

#endif

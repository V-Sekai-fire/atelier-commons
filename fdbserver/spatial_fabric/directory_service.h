/*
 * directory_service.h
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

// Joining a world through the map: GET /api/v1/directory/<class>/<index>. The object is the map's, so the map
// guest reads it, as it reads every object, and asks the rules where the zone it names is open. A client that
// has walked the map to an object asks this once and connects to what it is told.
//
// Reading needs no session, as reading the map needs none: what may be done in a zone is decided there.
#ifndef FDBSERVER_SPATIAL_FABRIC_DIRECTORY_SERVICE_H
#define FDBSERVER_SPATIAL_FABRIC_DIRECTORY_SERVICE_H

#include "fdbserver/spatial_fabric/directory_zone.h"
#include "fdbserver/spatial_fabric/http_route.h"
#include "fdbserver/spatial_fabric/map_dispatch.h"

#include "flow/flow.h"

#include <cstdint>
#include <string>

namespace spatial_fabric {

// What the guest answers a directory read it refuses with (guest/map_guest.c, directory_join).
constexpr int64_t DIRECTORY_NO_OBJECT = 3;
constexpr int64_t DIRECTORY_NO_ZONE = 101;
constexpr int64_t DIRECTORY_CLOSED = 102;

inline RouteResponse directory_answer(const std::string& result) {
	rapidjson::Document document;
	document.Parse<JAVASCRIPT_PARSE>(result.data(), result.size());
	const rapidjson::Value* row = nullptr;
	if (!document.HasParseError() && document.IsObject() && document.HasMember("aResultSet") &&
	    document["aResultSet"].IsArray() && document["aResultSet"].Size() == 1 && document["aResultSet"][0].IsArray() &&
	    document["aResultSet"][0].Size() == 1 && document["aResultSet"][0][0].IsObject()) {
		row = &document["aResultSet"][0][0];
	}
	if (row == nullptr) {
		return json_refusal(500, "The map could not be read", "internal");
	}
	switch (row_integer(*row, "dwError", 0)) {
	case 0:
		break;
	case DIRECTORY_NO_OBJECT:
		return json_refusal(404, "No such object", "not_found");
	case DIRECTORY_NO_ZONE:
		return json_refusal(404, "The object names no zone", "no_zone");
	case DIRECTORY_CLOSED:
		return json_refusal(503, "The zone is not open", "zone_closed");
	default:
		return json_refusal(400, "Bad request", "bad_request");
	}
	std::string zone;
	std::string address;
	if (!row_text(*row, "sZone", zone) || !row_text(*row, "sAddress", address)) {
		return json_refusal(500, "The map could not be read", "internal");
	}
	JsonObjectText body;
	body.string("zone", zone);
	body.json("address", address);
	RouteResponse response = json_response(200, body.done());
	response.headers.push_back(HttpHeader{ "Cache-Control", "no-store" });
	return response;
}

inline Future<RouteResponse> serve_directory_join(MapHub* hub, std::string object_class, std::string object_index) {
	MapRequest request;
	request.action = "msf:directory_join";
	const std::pair<const char*, std::string> given[] = { { "wClass", object_class },
		                                                  { "twObjectIx", object_index },
		                                                  { "tmNow", std::to_string(int64_t(now() * 1000.0)) } };
	for (const std::pair<const char*, std::string>& member : given) {
		MapField field;
		field.name = member.first;
		field.kind = MAP_FIELD_NUMBER;
		field.is_integer = !member.second.empty() && member.second.size() <= 15 &&
		                   member.second.find_first_not_of("0123456789") == std::string::npos;
		if (!field.is_integer) {
			co_return json_refusal(400, "Bad request", "bad_request");
		}
		field.integer = std::strtoll(member.second.c_str(), nullptr, 10);
		field.number = static_cast<double>(field.integer);
		request.fields.push_back(std::move(field));
	}
	Transaction transaction(hub->database);
	MapTransaction reader{ &transaction, hub->prefix };
	for (;;) {
		int failure = 0;
		try {
			MapOutcome ran = co_await run_map_action(reader, hub->guest, request, hub->limits);
			co_return directory_answer(ran.result);
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error.code();
		}
		co_await reader.onError(failure);
	}
}

} // namespace spatial_fabric

#endif

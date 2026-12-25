/*
 * overlay_suite.h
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

// One map laid over another. Two hubs in this one cluster, under two key prefixes: `upper` has `lower` set
// as its upstream origin and reaches it as any client would, over the WebSocket carrier. Both are the real
// hub on the real storage; there is no stand-in for somebody else's server here, and so nothing in this
// suite says anything about a stock one.
//
// The rule under test: a map answers what it holds and forwards everything else, writes included.
//
// Plants, each of which must fail the run: `no_upstream` (the upper map stands alone, so the lower's
// objects do not exist), `upstream_first` (the upstream is asked first, so a file both hold is the
// lower's), `drop_relay` (the lower's events are not passed on), `forward_everything` (the upper forwards
// what it holds too), `index_base_one` (the upper numbers its objects from 1, into the lower's range).
#ifndef FDBSERVER_SPATIAL_FABRIC_SUITES_OVERLAY_SUITE_H
#define FDBSERVER_SPATIAL_FABRIC_SUITES_OVERLAY_SUITE_H

#include "fdbserver/spatial_fabric/expected_texts.h"
#include "fdbserver/spatial_fabric/suites/gate_support.h"

#include <memory>

namespace spatial_fabric {

// Where a map laid over another begins its own indexes: above anything the upstream has given out, and
// within what a JavaScript client reads exactly.
constexpr uint64_t OVERLAY_INDEX_BASE = uint64_t(1) << 40;

// A link to the lower hub: the upper's bytes are handed to a server end there, and what that end writes is
// handed back.
struct PipeLink final : ByteLink {
	PipeConnection connection;
	const bool* cut;

	PipeLink(MapHub* lower, std::string name, const bool* cut, Address<std::string> from_origin)
	  : connection(lower, name, SessionOptions()), cut(cut) {
		connection.to_client = [cut, from_origin](std::string bytes) {
			if (!*cut) {
				from_origin(std::move(bytes));
			}
		};
	}

	void write(std::string bytes) override {
		if (!*cut) {
			connection.deliver(std::move(bytes));
		}
	}
};

inline Future<HttpResponse> get_file(MapHub* hub, std::string path) {
	PipeConnection connection(hub, "file", SessionOptions());
	std::string answer = co_await raw_exchange(&connection, format_http_get("map.test", path));
	co_return parse_http_response(answer);
}

inline std::string header_of(const HttpResponse& response, const std::string& name) {
	for (const HttpHeader& header : response.headers) {
		if (header.name == name) {
			return header.value;
		}
	}
	return std::string();
}

inline MapRow file_row(const std::string& path, const std::string& content_type, const std::string& body) {
	return MapRow{ netphys::releng::encodeTuple({ "msf", "file", path }), content_type + "\n" + body };
}

inline Future<Void> run_overlay_suite(Database database,
                                      const std::vector<uint8_t>* guest,
                                      std::string plant,
                                      GateReport* report) {
	const std::string lower_prefix = "overlay/lower/";
	const std::string upper_prefix = "overlay/upper/";
	const std::string base_text = std::to_string(OVERLAY_INDEX_BASE);
	// The upper map's first object, as its root's answer names it: inside the `Object` string of a listed child.
	const std::string listed_first = "\\\"Self\\\":{\\\"wClass\\\":73,\\\"twObjectIx\\\":" + base_text + "}";

	co_await seed_map(database, lower_prefix, guest, "{}");
	// Rows are built into named lists before a co_await: a braced list written inside one is a temporary the
	// compiler warns it may let go of too soon.
	std::vector<MapRow> lower_files = { file_row("/lower.txt", "text/plain", "held by the lower map"),
		                                file_row("/both.txt", "text/plain", "the lower map's copy") };
	co_await put_map_rows(database, lower_prefix, lower_files);
	if (plant != "index_base_one") {
		std::vector<MapRow> base_row;
		base_row.push_back(
		    MapRow{ netphys::releng::encodeTuple({ "msf", "index_base" }), decimal_text(OVERLAY_INDEX_BASE, 20) });
		co_await put_map_rows(database, upper_prefix, base_row);
	}
	// The upper map's own root is numbered from its base: root 1 is the lower's, and a local root 1 would hide it.
	co_await seed_map(database, upper_prefix, guest, "{\"twRMRootIx\":" + base_text + "}");
	std::vector<MapRow> upper_files = { file_row("/upper.txt", "text/plain", "held by the upper map"),
		                                file_row("/both.txt", "text/plain", "the upper map's copy") };
	co_await put_map_rows(database, upper_prefix, upper_files);

	MapHub lower;
	lower.database = database;
	lower.prefix = lower_prefix;
	lower.guest = *guest;
	lower.admin_key = "lower-key";

	bool cut = false;
	int links = 0;
	UpstreamOrigin origin;
	origin.host = "lower.test";
	origin.connect = [&lower, &cut, &links](Address<std::string> from_origin) -> std::shared_ptr<ByteLink> {
		if (cut) {
			return std::shared_ptr<ByteLink>();
		}
		return std::make_shared<PipeLink>(&lower, "from-upper-" + std::to_string(links++), &cut, from_origin);
	};

	MapHub upper;
	upper.database = database;
	upper.prefix = upper_prefix;
	upper.guest = *guest;
	upper.admin_key = "upper-key";
	upper.upstream = plant == "no_upstream" ? nullptr : &origin;
	upper.plant = plant == "upstream_first" || plant == "drop_relay" || plant == "forward_everything" ? plant : "";

	// Files: held here, held there, held by both, held by neither.
	HttpResponse file = co_await get_file(&upper, "/upper.txt");
	report->check("a file the upper map holds is its own", file.code == 200 && file.body == "held by the upper map");
	file = co_await get_file(&upper, "/lower.txt");
	report->check("a file only the lower map holds arrives through the upper, byte for byte",
	              file.code == 200 && file.body == "held by the lower map" &&
	                  header_of(file, "content-type") == "text/plain");
	file = co_await get_file(&upper, "/both.txt");
	report->check_text("a file both hold is the upper map's", file.body, "the upper map's copy");
	file = co_await get_file(&upper, "/neither.txt");
	report->check("a file neither holds is not found", file.code == 404);

	SessionOptions options;
	PipeConnection connection(&upper, "client", options);
	PipeClient client(&connection);
	PipeConnection direct_connection(&lower, "direct", options);
	PipeClient direct(&direct_connection);
	bool up = co_await connect_pipe_client(&client);
	bool direct_up = co_await connect_pipe_client(&direct);
	report->check("a client connects to the upper map, and one to the lower", up && direct_up);
	if (!up || !direct_up) {
		co_return;
	}

	// Logged in at the lower through the upper, and at the upper itself.
	std::string answer = co_await ask_over_pipe(&client, "login", "{\"acToken64U_RP1\":\"lower-key\"}");
	report->check_text(
	    "the lower map's key logs in through the upper", answer, "{\"nResult\":0,\"sSessionToken\":\"lower-key\"}");
	answer = co_await ask_over_pipe(&client, "login", "{\"acToken64U_RP1\":\"upper-key\"}");
	report->check_text(
	    "the upper map's key logs in at the upper", answer, "{\"nResult\":0,\"sSessionToken\":\"upper-key\"}");
	answer = co_await ask_over_pipe(&direct, "login", "{\"acToken64U_RP1\":\"lower-key\"}");

	// An object of the lower map, read through the upper.
	const std::string lower_root = "{\"twRMRootIx\":1}";
	std::string theirs = co_await ask_over_pipe(&direct, "RMRoot:update", lower_root);
	answer = co_await ask_over_pipe(&client, "RMRoot:update", lower_root);
	report->check_text("the lower map's root through the upper is the answer the lower gives", answer, theirs);
	report->check_text("and is the root as written",
	                   answer,
	                   "{\"nResult\":0,\"aResultSet\":[[" + expected_object_row(expected_root_text(0)) +
	                       "],[],[],[]]}");

	// A write to the lower map's object is the lower map's write.
	answer = co_await ask_over_pipe(&client, "RMRoot:rmpobject_open", expected_open_data("Stool"));
	report->check_text("an open under the lower map's root is answered by the lower",
	                   answer,
	                   "{\"nResult\":0,\"aResultSet\":[[{\"twRMPObjectIx\":1}]]}");
	KeyValues lower_objects =
	    co_await read_map_keys(database, lower_prefix, netphys::releng::encodeTuple({ "msf", "object", "73" }));
	KeyValues upper_objects =
	    co_await read_map_keys(database, upper_prefix, netphys::releng::encodeTuple({ "msf", "object", "73" }));
	report->check("it is in the lower map's keys and not in the upper's",
	              lower_objects.size() == 1 && upper_objects.empty());

	// An object the upper map holds is answered here, and the lower is asked nothing.
	uint64_t lower_ran = lower.actions_run;
	std::string local_open = expected_open_data("Stool");
	local_open.replace(local_open.find("\"twRMRootIx\":1"), 14, "\"twRMRootIx\":" + base_text);
	answer = co_await ask_over_pipe(&client, "RMRoot:rmpobject_open", local_open);
	report->check_text("an open under the upper map's root is numbered from the upper's base",
	                   answer,
	                   "{\"nResult\":0,\"aResultSet\":[[{\"twRMPObjectIx\":" + base_text + "}]]}");
	upper_objects =
	    co_await read_map_keys(database, upper_prefix, netphys::releng::encodeTuple({ "msf", "object", "73" }));
	lower_objects =
	    co_await read_map_keys(database, lower_prefix, netphys::releng::encodeTuple({ "msf", "object", "73" }));
	report->check("it is in the upper map's keys and the lower's are as they were",
	              upper_objects.size() == 1 && lower_objects.size() == 1);
	answer = co_await ask_over_pipe(&client, "RMRoot:update", "{\"twRMRootIx\":" + base_text + "}");
	report->check("the upper map's root lists it", answer.find(listed_first) != std::string::npos);
	report->check("the lower map was asked nothing for either", lower.actions_run == lower_ran);

	// What changes in the lower map reaches the upper map's client, in order, beside the upper's own events.
	answer = co_await ask_over_pipe(&direct, "RMRoot:rmpobject_open", expected_open_data("Stool"));
	// An answer comes after every event before it, on each side: a read of each map through the upper brings
	// the client up to date with both.
	co_await ask_over_pipe(&client, "RMRoot:update", lower_root);
	co_await ask_over_pipe(&client, "RMRoot:update", "{\"twRMRootIx\":" + base_text + "}");
	std::vector<std::string> from_lower;
	size_t own = 0;
	for (const std::string& event : client.take_refreshes()) {
		if (event.find("\"pControl\":{\"Self\":{\"wClass\":70,\"twObjectIx\":1},") != std::string::npos) {
			from_lower.push_back(event);
		} else {
			own++;
		}
	}
	report->check("the client was told of the upper map's own open", own == 1);
	report->check("and of both opens in the lower map", from_lower.size() == 2);
	if (from_lower.size() == 2) {
		report->check_text(
		    "the lower map's first event", from_lower[0], expected_open_event(1, 0, expected_members("Stool")));
		report->check_text(
		    "the lower map's second event", from_lower[1], expected_open_event(2, 1, expected_members("Stool")));
	}

	// A terrestrial object in each map, and a `subscribe` through the upper map to each: the state pushed as `recover`
	// is the object's, from the map that holds it.
	answer = co_await ask_over_pipe(&direct, "RMRoot:rmtobject_open", expected_terrestrial_open_data("1", "Shore"));
	report->check_text("a terrestrial object opens in the lower map",
	                   answer,
	                   "{\"nResult\":0,\"aResultSet\":[[{\"twRMTObjectIx\":1}]]}");
	answer =
	    co_await ask_over_pipe(&client, "RMRoot:rmtobject_open", expected_terrestrial_open_data(base_text, "Island"));
	report->check_text(
	    "and one in the upper map", answer, "{\"nResult\":0,\"aResultSet\":[[{\"twRMTObjectIx\":" + base_text + "}]]}");
	std::vector<std::string> recovers;
	client.client.recovered = [&recovers](std::string text) { recovers.push_back(std::move(text)); };
	struct Held {
		std::string where;
		std::string root;
		std::string index;
		std::string name;
	};
	const std::vector<Held> held = { { "the upper map holds", base_text, base_text, "Island" },
		                             { "only the lower map holds", "1", "1", "Shore" } };
	for (const Held& object : held) {
		recovers.clear();
		lower_ran = lower.actions_run;
		answer =
		    co_await ask_over_pipe(&client, "subscribe", "{\"wClass_Object\":72,\"twObjectIx\":" + object.index + "}");
		report->check_text("a subscribe to a terrestrial object " + object.where + " is acknowledged",
		                   answer,
		                   "{\"nResult\":0,\"aResultSet\":[]}");
		report->check_text("its recover, sent before that, is the object",
		                   recovers.size() == 1 ? recovers[0] : std::to_string(recovers.size()) + " recovers",
		                   "{\"nResult\":0,\"aResultSet\":[[" +
		                       expected_object_row(expected_terrestrial_text(object.root, object.index, object.name)) +
		                       "],[]]}");
		report->check("and the lower map was asked only for its own",
		              (lower.actions_run != lower_ran) == (object.root == "1"));
	}
	client.client.recovered = nullptr;

	// The lower map out of reach: what is forwarded fails as it is said to, and what is held goes on.
	cut = true;
	answer = co_await ask_over_pipe(&client, "RMRoot:update", lower_root);
	report->check_text("with the lower map out of reach a forwarded action fails", answer, MAP_FAILED_RESULT);
	file = co_await get_file(&upper, "/lower.txt");
	report->check("and a forwarded file is a bad gateway", file.code == 502);
	file = co_await get_file(&upper, "/upper.txt");
	answer = co_await ask_over_pipe(&client, "RMRoot:update", "{\"twRMRootIx\":" + base_text + "}");
	report->check("while what the upper map holds is still served",
	              file.code == 200 && answer.find(listed_first) != std::string::npos);

	// A map with no upstream forwards nothing: the control that the overlay is what made the above work.
	MapHub alone;
	alone.database = database;
	alone.prefix = upper_prefix;
	alone.guest = *guest;
	PipeConnection alone_connection(&alone, "alone", options);
	PipeClient alone_client(&alone_connection);
	bool alone_up = co_await connect_pipe_client(&alone_client);
	answer = co_await ask_over_pipe(&alone_client, "RMRoot:update", lower_root);
	report->control("with no upstream, the lower map's root does not exist",
	                alone_up && answer == expected_error(3, "Root does not exist") && alone.actions_forwarded == 0);
	file = co_await get_file(&alone, "/lower.txt");
	report->control("and its file is not found", file.code == 404);
	co_return;
}

} // namespace spatial_fabric

#endif

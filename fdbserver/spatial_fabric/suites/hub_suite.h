/*
 * hub_suite.h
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

// What a hub must do whatever it is sent: keep credentials out of what it tells its operator and of what it
// sends to another origin, and answer the heaviest message a client may send.
#ifndef FDBSERVER_SPATIAL_FABRIC_SUITES_HUB_SUITE_H
#define FDBSERVER_SPATIAL_FABRIC_SUITES_HUB_SUITE_H

#include "fdbserver/spatial_fabric/expected_texts.h"
#include "fdbserver/spatial_fabric/suites/gate_support.h"
#include "fdbserver/spatial_fabric/suites/overlay_suite.h"

namespace spatial_fabric {

inline bool any_holds(const std::vector<std::string>& lines, const std::string& text) {
	for (const std::string& line : lines) {
		if (line.find(text) != std::string::npos) {
			return true;
		}
	}
	return false;
}

// Every way a client can put the key in a request, and every line the hub then tells its operator. `lower` is the
// upstream; a key that logs in here must not reach it.
inline Future<Void> check_credentials(Database database,
                                      std::string prefix,
                                      const std::vector<uint8_t>* guest,
                                      std::string plant,
                                      GateReport* report) {
	const std::string key = "the-administrators-key";
	const std::string wrong = "a-key-of-another-place";
	std::vector<std::string> observed;
	std::vector<std::string> observed_below;
	MapHub lower;
	lower.database = database;
	lower.prefix = prefix + "lower/";
	lower.guest = *guest;
	lower.admin_key = "the-lower-maps-key";
	lower.observe = [&observed_below](std::string line) { observed_below.push_back(std::move(line)); };
	bool cut = false;
	UpstreamOrigin origin;
	origin.host = "lower.test";
	origin.connect = [&lower, &cut](Address<std::string> from_origin) -> std::shared_ptr<ByteLink> {
		return std::make_shared<PipeLink>(&lower, "from-hub", &cut, from_origin);
	};
	MapHub hub;
	hub.database = database;
	hub.prefix = prefix;
	hub.guest = *guest;
	hub.admin_key = key;
	hub.upstream = &origin;
	hub.plant = plant;
	hub.observe = [&observed](std::string line) { observed.push_back(std::move(line)); };
	PipeConnection connection(&hub, "credentials", SessionOptions());
	PipeClient client(&connection);
	bool up = co_await connect_pipe_client(&client);
	report->check("a client connects to the observed hub", up);
	if (!up) {
		co_return;
	}
	const std::string offered = "{\"acToken64U_RP1\":\"" + key + "\"}";
	std::string answer = co_await ask_over_pipe(&client, "login", offered);
	report->check_text("the key logs in", answer, "{\"nResult\":0,\"sSessionToken\":\"" + key + "\"}");
	std::string quoted;
	append_json_string(quoted, offered);
	answer = co_await ask_over_pipe(&client, "login", quoted);
	report->check_text(
	    "and does as a text that holds the object", answer, "{\"nResult\":0,\"sSessionToken\":\"" + key + "\"}");
	report->check("a login this map takes is not sent to the upstream",
	              observed_below.empty() && lower.next_session == 0);
	answer = co_await ask_over_pipe(&client, "login", "{\"acToken64U_RP1\":\"" + wrong + "\"}");
	report->check_text("another key is refused", answer, "{\"nResult\":-1}");
	report->check("and is the upstream's to judge", observed_below.size() == 1);
	answer = co_await ask_over_pipe(&client, "login", "{\"acToken64U_RP1\":\"the-lower-maps-key\"}");
	report->check_text(
	    "the upstream's key logs in there", answer, "{\"nResult\":0,\"sSessionToken\":\"the-lower-maps-key\"}");
	// What a client in error may send: the key under a name that is no action, as an action's name, beside an
	// action's own data, and in a file's query.
	co_await ask_over_pipe(&client, "Login", offered);
	co_await ask_over_pipe(&client, key, "{}");
	co_await ask_over_pipe(&client, "RMRoot:update", "{\"twRMRootIx\":1,\"acToken64U_RP1\":\"" + key + "\"}");
	co_await ask_over_pipe(&client, "logout", offered);
	co_await get_file(&hub, "/none.txt?token=" + key);
	report->check("the hub told its operator of every request", observed.size() >= 9);
	for (const std::string& credential : { key, wrong, std::string("the-lower-maps-key") }) {
		report->check("no line the hub tells holds a credential",
		              !any_holds(observed, credential) && !any_holds(observed_below, credential));
	}
	report->check("a login is told of as taken or refused, and no more",
	              !observed.empty() && observed[0] == "action login -> taken");
	co_return;
}

// The heaviest texts a message can hold, from a client that has not logged in: data as deep as it goes, and as many
// names as fit. Each has its answer, and the hub is there afterwards.
inline Future<Void> check_heavy_messages(Database database,
                                         std::string prefix,
                                         const std::vector<uint8_t>* guest,
                                         GateReport* report) {
	MapHub hub;
	hub.database = database;
	hub.prefix = prefix;
	hub.guest = *guest;
	hub.admin_key = "the-administrators-key";
	PipeConnection connection(&hub, "heavy", SessionOptions());
	PipeClient client(&connection);
	client.cut_bytes = false;
	bool up = co_await connect_pipe_client(&client);
	report->check("a client connects to send heavy messages", up);
	if (!up) {
		co_return;
	}
	const size_t depth = 499000;
	const std::string deep = std::string(depth, '[') + std::string(depth, ']');
	std::string answer = co_await ask_over_pipe(&client, "login", deep);
	report->check_text("a login with lists as deep as a message allows", answer, "{\"nResult\":-1}");
	answer = co_await ask_over_pipe(&client, "login", "{\"acToken64U_RP1\":" + deep + "}");
	report->check_text("a key that is lists as deep", answer, "{\"nResult\":-1}");
	answer = co_await ask_over_pipe(&client, "RMRoot:update", "{\"twRMRootIx\":" + deep + "}");
	report->check_text("an action's field that is lists as deep", answer, MAP_FAILED_RESULT);

	std::string names = "{\"twRMRootIx\":5";
	for (int number = 0; number < 80000; number++) {
		names += ",\"n" + std::to_string(number) + "\":0";
	}
	names += ",\"twRMRootIx\":1}";
	uint64_t comparisons = 0;
	MapRequest request;
	bool made = map_request_from_json("RMRoot:update", names, 0, request, &comparisons);
	report->check("a name written twice among eighty thousand has its last value, in its last place",
	              made && request.fields.size() == 80001 && request.fields.back().name == "twRMRootIx" &&
	                  request.fields.back().integer == 1 && request.fields.front().name == "n0");
	// Seventeen levels hold them, and a tree may be twice as deep.
	report->check("and they are told apart in few comparisons", comparisons > 80000 && comparisons < 80002 * 35);
	answer = co_await ask_over_pipe(&client, "login", names);
	report->check_text("a login with eighty thousand names", answer, "{\"nResult\":-1}");
	answer = co_await ask_over_pipe(&client, "RMRoot:update", "{\"twRMRootIx\":999}");
	report->check_text("the session goes on", answer, expected_error(3, "Root does not exist"));
	co_return;
}

// An action whose reads outlast the age the cluster serves reads at, whenever it is run: it has an answer, and the
// session goes on. The planted defect starts it over for ever.
inline Future<Void> check_long_read(Database database,
                                    std::string prefix,
                                    const std::vector<uint8_t>* guest,
                                    std::string plant,
                                    GateReport* report) {
	MapHub hub;
	hub.database = database;
	hub.prefix = prefix;
	hub.guest = *guest;
	hub.plant = plant;
	// Four reads, half a minute in all.
	hub.limits.plant_read_delay = 8.0;
	PipeConnection connection(&hub, "long", SessionOptions());
	PipeClient client(&connection);
	bool up = co_await connect_pipe_client(&client);
	report->check("a client connects to read for long", up);
	if (!up) {
		co_return;
	}
	std::string answer = co_await ask_client(&client.client, "RMRoot:update", "{\"twRMRootIx\":1}", 1000.0);
	report->check_text(
	    "a read that is always too old is answered as one that could not be run", answer, MAP_FAILED_RESULT);
	report->check("after as many runs as it may have", hub.actions_run == MAXIMUM_RUNS_TOO_OLD);
	hub.limits.plant_read_delay = 0;
	answer = co_await ask_over_pipe(&client, "RMRoot:update", "{\"twRMRootIx\":1}");
	report->check("the next read of the session is answered", answer.rfind("{\"nResult\":0,", 0) == 0);
	co_return;
}

inline Future<Void> run_hub_suite(Database database,
                                  const std::vector<uint8_t>* guest,
                                  std::string plant,
                                  GateReport* report) {
	const std::string prefix = "hub/";
	co_await seed_map(database, prefix, guest, "{}");
	co_await seed_map(database, prefix + "lower/", guest, "{}");
	co_await check_credentials(database, prefix, guest, plant, report);
	co_await check_heavy_messages(database, prefix, guest, report);
	co_await check_long_read(database, prefix, guest, plant, report);
	co_return;
}

} // namespace spatial_fabric

#endif

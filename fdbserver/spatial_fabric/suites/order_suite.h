/*
 * order_suite.h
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

// Two hubs on one map, as two processes that serve it would be, and one order for what their clients see.
//
// A hub holds nothing of the map but its place in the event log, so two of them share nothing but the
// cluster. One client acts through the first hub while another, at the second, reads the root over and over.
// What each was sent is kept in the order it came, answers and events together, and judged:
//
//  - a client of one hub is told of a change made through the other without asking anything;
//  - every read shows exactly the changes its client had been told of before it: not one more, which would
//    be an answer sent ahead of an earlier event, and not one fewer, which would be an event sent ahead of
//    an answer too old to show it;
//  - an action's answer comes before its own event.
//
// Plants, each of which must fail the run: `no_watch` (the second hub sets no watch on the log, so its client
// hears nothing until it asks), `unordered_answers` (the second hub sends an answer the moment it has it).
#ifndef FDBSERVER_SPATIAL_FABRIC_SUITES_ORDER_SUITE_H
#define FDBSERVER_SPATIAL_FABRIC_SUITES_ORDER_SUITE_H

#include "fdbserver/spatial_fabric/expected_texts.h"
#include "fdbserver/spatial_fabric/suites/carrier_suite.h"
#include "fdbserver/spatial_fabric/suites/gate_support.h"

#include "rapidjson/document.h"

namespace spatial_fabric {

constexpr int ORDER_OPENS = 24;

// The root's count of events in an answer to RMRoot:update, or -1 when the answer is not one.
inline int64_t root_events_in(const std::string& answer) {
	rapidjson::Document result;
	result.Parse<JAVASCRIPT_PARSE>(answer.data(), answer.size());
	if (result.HasParseError() || !result.IsObject() || !result.HasMember("aResultSet") ||
	    !result["aResultSet"].IsArray() || result["aResultSet"].Size() != 4 || result["aResultSet"][0].Size() != 1 ||
	    !result["aResultSet"][0][0].IsObject() || !result["aResultSet"][0][0].HasMember("Object")) {
		return -1;
	}
	rapidjson::Document root;
	root.Parse<JAVASCRIPT_PARSE>(result["aResultSet"][0][0]["Object"].GetString(),
	                             result["aResultSet"][0][0]["Object"].GetStringLength());
	if (root.HasParseError() || !root.IsObject() || !root.HasMember("ObjectHead") || !root["ObjectHead"].IsObject() ||
	    !root["ObjectHead"].HasMember("twEventIz") || !root["ObjectHead"]["twEventIz"].IsInt64()) {
		return -1;
	}
	return root["ObjectHead"]["twEventIz"].GetInt64();
}

inline bool is_root_event(const std::string& event) {
	rapidjson::Document parsed;
	parsed.Parse<JAVASCRIPT_PARSE>(event.data(), event.size());
	return !parsed.HasParseError() && parsed.IsObject() && parsed.HasMember("pControl") &&
	       parsed["pControl"].IsObject() && parsed["pControl"].HasMember("Self") &&
	       parsed["pControl"]["Self"].IsObject() && parsed["pControl"]["Self"].HasMember("wClass") &&
	       parsed["pControl"]["Self"]["wClass"].IsInt() && parsed["pControl"]["Self"]["wClass"].GetInt() == 70;
}

inline Future<Void> open_many(PipeClient* actor, int count, int* opened) {
	for (int index = 0; index < count; index++) {
		std::string answer = co_await ask_over_pipe(actor, "RMRoot:rmpobject_open", expected_open_data("Stool"));
		if (answer.rfind("{\"nResult\":0,", 0) == 0) {
			(*opened)++;
		}
	}
	co_return;
}

inline Future<Void> run_order_suite(Database database,
                                    const std::vector<uint8_t>* guest,
                                    std::string plant,
                                    GateReport* report) {
	const std::string prefix = "one_order/";
	const std::string root_read = "{\"twRMRootIx\":1}";
	co_await seed_map(database, prefix, guest, "{}");
	MapHub first;
	first.database = database;
	first.prefix = prefix;
	first.guest = *guest;
	first.admin_key = GATE_ADMIN_KEY;
	MapHub second;
	second.database = database;
	second.prefix = prefix;
	second.guest = *guest;
	second.plant = plant;

	SessionOptions options;
	PipeConnection actor_connection(&first, "actor", options);
	PipeConnection reader_connection(&second, "reader", options);
	PipeClient actor(&actor_connection);
	PipeClient reader(&reader_connection);
	bool actor_up = co_await connect_pipe_client(&actor);
	bool reader_up = co_await connect_pipe_client(&reader);
	report->check("a client connects to each hub", actor_up && reader_up);
	if (!actor_up || !reader_up) {
		co_return;
	}
	std::string answer =
	    co_await ask_over_pipe(&actor, "login", std::string("{\"acToken64U_RP1\":\"") + GATE_ADMIN_KEY + "\"}");
	report->check("the actor logs in", answer.rfind("{\"nResult\":0,", 0) == 0);

	// A change made through one hub reaches a client of the other that asks nothing.
	answer = co_await ask_over_pipe(&actor, "RMRoot:rmpobject_open", expected_open_data("Stool"));
	report->check_text("the actor opens an object through the first hub",
	                   answer,
	                   "{\"nResult\":0,\"aResultSet\":[[{\"twRMPObjectIx\":1}]]}");
	co_await delay(30.0);
	report->check("the second hub's client was told of it unasked", reader.refreshes.size() == 1);
	if (reader.refreshes.size() == 1) {
		report->check_text("and told what the first hub's client was told",
		                   reader.refreshes[0],
		                   expected_open_event(1, 0, expected_members("Stool")));
	}

	// The two at once: opens through the first hub, reads of the root through the second.
	int opened = 0;
	Future<Void> opening = open_many(&actor, ORDER_OPENS, &opened);
	int reads = 0;
	while (!opening.isReady()) {
		co_await ask_over_pipe(&reader, "RMRoot:update", root_read);
		reads++;
	}
	co_await opening;
	co_await ask_over_pipe(&reader, "RMRoot:update", root_read);
	reads++;
	report->check("every open was answered", opened == ORDER_OPENS);
	report->check("the reader read while the actor wrote", reads > 2);

	// The reader's view: each read shows exactly the root's events it had been sent before that read's answer.
	int64_t told = 0;
	int64_t ahead = 0;
	int64_t behind = 0;
	int64_t answers = 0;
	for (const std::pair<bool, std::string>& seen : reader.observed) {
		if (!seen.first) {
			told += is_root_event(seen.second) ? 1 : 0;
			continue;
		}
		int64_t shown = root_events_in(seen.second);
		if (shown < 0) {
			continue;
		}
		answers++;
		ahead += shown > told ? 1 : 0;
		behind += shown < told ? 1 : 0;
	}
	std::printf("        one_order: %d reads, %lld judged, %lld ahead of their events, %lld behind them; %lld events\n",
	            reads,
	            static_cast<long long>(answers),
	            static_cast<long long>(ahead),
	            static_cast<long long>(behind),
	            static_cast<long long>(told));
	report->check("every read was judged", answers == reads);
	report->check("no read shows a change its client had not yet been told of", ahead == 0);
	report->check("no read is older than a change its client had already been told of", behind == 0);
	report->check("the reader was told of every open, once", told == ORDER_OPENS + 1);

	// The actor's view: the answer to its nth open comes when it has been told of n-1 opens, its own not yet.
	int64_t actor_told = 0;
	int64_t opens_seen = 0;
	bool answer_first = true;
	for (const std::pair<bool, std::string>& seen : actor.observed) {
		if (!seen.first) {
			actor_told += is_root_event(seen.second) ? 1 : 0;
		} else if (seen.second.find("\"twRMPObjectIx\":") != std::string::npos) {
			answer_first = answer_first && actor_told == opens_seen;
			opens_seen++;
		}
	}
	report->check("an open's answer comes before its own event, and after every event before it",
	              answer_first && opens_seen == ORDER_OPENS + 1);
	co_await delay(5.0);
	int64_t actor_events = 0;
	for (const std::string& event : actor.refreshes) {
		actor_events += is_root_event(event) ? 1 : 0;
	}
	report->check("the actor was told of every open, once", actor_events == ORDER_OPENS + 1);
	co_return;
}

} // namespace spatial_fabric

#endif

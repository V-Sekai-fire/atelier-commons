/*
 * procedures_suite.h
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

// The model's script, replayed. corpus/procedures_gold.txt is printed by the Lean model of the stock procedures
// (lean/ProcedureEmit.lean): one step a line, each with the acknowledgement and the texts the model says the
// step sends. Every step is run here in order on a freshly seeded map, and what the map answers and sends is
// compared with the model's, byte for byte.
//
// A step that is not `subscribe` or `unsubscribe` is run as its persona straight on the map, and what it
// pushed is what it appended to the event log. `subscribe` and `unsubscribe` are the session's, so they are
// asked over a real session, and what they pushed is the `recover` the session was sent before the answer.
// Two sessions stay connected throughout, and each must have been sent every event of the script, in order.
//
// `login` and `logout` are the session's too, and the script's steps of them are one session's, in order: a
// third session, which is nobody when it connects. The script gives each of those steps the persona the session
// has by then. After each, the session asks for a write on no object, which the map refuses for the persona
// before it refuses for the index, so the answer says who the map takes the session for.
//
// Plants, each of which must fail the run: `altered_gold` (one expected text of the gold file is changed
// before the replay), `drop_events` (the host appends none of one step's events), `lost_write` (the host
// applies none of one step's writes, so the counters and rows stay as they were), `no_recover` (a subscribe
// that succeeds sends its answer and no recover), `single_as_stored` (the host sends a single as its own digits
// and not as the stock database's text of it reads), `exchanged_cells` (the guest is the build that reads two
// cells of a terrestrial object's matrix into each other's place, as the stock text does; the test file names
// that guest), `exchanged_sine_cosine` (the host gives a sine where a cosine is asked for and a cosine for a
// sine), `identity_inverse` (the guest is the build that works no inverse matrix and keeps the identity for
// one; the test file names that guest), `stale_inverse` (the guest is the build whose transform writes an
// object's new matrix and leaves the inverse of the old one; the test file names that guest),
// `coerced_string` (the guest is the build that takes a string that writes a number for the number, as the stock
// database does; the test file names that guest), `logout_keeps_persona` (a session that logs out stays who it
// was).
#ifndef FDBSERVER_SPATIAL_FABRIC_SUITES_PROCEDURES_SUITE_H
#define FDBSERVER_SPATIAL_FABRIC_SUITES_PROCEDURES_SUITE_H

#include "fdbserver/spatial_fabric/suites/carrier_suite.h"
#include "fdbserver/spatial_fabric/suites/gate_support.h"

#include <cstdlib>
#include <string>
#include <vector>

namespace spatial_fabric {

// Between the texts one step pushes: a character canonical JSON never holds unescaped.
constexpr char GOLD_PUSHED_SEPARATOR = '\x1e';

struct GoldStep {
	int64_t persona = 0;
	std::string action;
	std::string data;
	std::string acknowledgement;
	std::string pushed; // the texts, joined by the separator; empty when nothing is pushed
};

// The steps of a gold file. False when a line that is not a comment does not have its five columns.
inline bool parse_procedures_gold(const std::string& text, std::vector<GoldStep>& steps) {
	size_t begin = 0;
	while (begin < text.size()) {
		size_t end = text.find('\n', begin);
		if (end == std::string::npos) {
			end = text.size();
		}
		std::string line = text.substr(begin, end - begin);
		begin = end + 1;
		if (!line.empty() && line.back() == '\r') {
			line.pop_back();
		}
		if (line.empty() || line[0] == '#') {
			continue;
		}
		std::vector<std::string> columns;
		size_t column = 0;
		for (;;) {
			size_t tab = line.find('\t', column);
			columns.push_back(line.substr(column, tab == std::string::npos ? std::string::npos : tab - column));
			if (tab == std::string::npos) {
				break;
			}
			column = tab + 1;
		}
		char* persona_end = nullptr;
		if (columns.size() != 5 || columns[0].empty()) {
			return false;
		}
		GoldStep step;
		step.persona = std::strtoll(columns[0].c_str(), &persona_end, 10);
		if (*persona_end != '\0') {
			return false;
		}
		step.action = std::move(columns[1]);
		step.data = std::move(columns[2]);
		step.acknowledgement = std::move(columns[3]);
		step.pushed = std::move(columns[4]);
		steps.push_back(std::move(step));
	}
	return true;
}

inline bool is_login_step(const GoldStep& step) {
	return step.action == "login" || step.action == "logout";
}

inline bool is_session_step(const GoldStep& step) {
	return step.action == "subscribe" || step.action == "unsubscribe" || is_login_step(step);
}

// Who the map takes a session for: 0 for nobody, 1 for somebody, -1 when the answer says neither. A write on
// root 0 changes nothing, and is refused for the persona first and for the index second.
inline Future<int64_t> session_persona(PipeClient* client) {
	std::string answer = co_await ask_over_pipe(client, "RMRoot:name", "{\"twRMRootIx\":0,\"Name_wsRMRootId\":\"\"}");
	if (answer.find("twRPersonaIx is invalid") != std::string::npos) {
		co_return 0;
	}
	co_return answer.find("twRMRootIx is invalid") != std::string::npos ? 1 : -1;
}

inline std::string join_pushed(const std::vector<std::string>& texts, size_t from = 0) {
	std::string joined;
	for (size_t index = from; index < texts.size(); index++) {
		if (index != from) {
			joined += GOLD_PUSHED_SEPARATOR;
		}
		joined += texts[index];
	}
	return joined;
}

// Every event in the map's log, in the order the cluster committed them.
inline Future<std::vector<std::string>> read_event_log(Database database, std::string prefix) {
	const std::string log = map_event_log_prefix();
	KeyValues rows = co_await read_map_keys(database, prefix, log);
	std::vector<std::string> events;
	for (std::pair<std::string, std::string>& row : rows) {
		if (row.first.size() == log.size() + LOG_PLACE_BYTES + 2) {
			events.push_back(std::move(row.second));
		}
	}
	co_return events;
}

// A session that keeps what it is pushed: each `recover` since last taken, and every `refresh`.
struct ProceduresSession {
	PipeConnection connection;
	PipeClient client;
	std::vector<std::string> recovers;

	ProceduresSession(MapHub* hub, std::string name) : connection(hub, name, SessionOptions()), client(&connection) {
		client.client.recovered = [this](std::string text) { recovers.push_back(std::move(text)); };
	}
	ProceduresSession(const ProceduresSession&) = delete;
};

inline Future<Void> run_procedures_suite(Database database,
                                         const std::vector<uint8_t>* guest,
                                         std::string gold,
                                         std::string plant,
                                         GateReport* report) {
	const std::string prefix = "procedures/";
	std::vector<GoldStep> steps;
	bool parsed = parse_procedures_gold(gold, steps);
	report->check("the gold file is steps of five columns", parsed && !steps.empty());
	if (!parsed || steps.empty()) {
		co_return;
	}
	// The step the planted defects are put in: the first that pushes an event.
	size_t planted_step = steps.size();
	for (size_t index = 0; index < steps.size(); index++) {
		if (!is_session_step(steps[index]) && !steps[index].pushed.empty()) {
			planted_step = index;
			break;
		}
	}
	report->check("a step of the gold file pushes an event", planted_step < steps.size());
	if (planted_step == steps.size()) {
		co_return;
	}
	if (plant == "altered_gold") {
		// One digit of one expected event: the count of events it carries.
		std::string& text = steps[planted_step].pushed;
		size_t digit = text.find("\"twEventIz\":");
		if (digit != std::string::npos && digit + 12 < text.size()) {
			text[digit + 12] = text[digit + 12] == '9' ? '8' : static_cast<char>(text[digit + 12] + 1);
		}
	}

	co_await seed_map(database, prefix, guest, "{}");
	MapHub hub;
	hub.database = database;
	hub.prefix = prefix;
	hub.guest = *guest;
	hub.admin_key = GATE_ADMIN_KEY;
	hub.plant = plant == "no_recover" || plant == "logout_keeps_persona" ? plant : "";
	hub.limits.plant_single_as_stored = plant == "single_as_stored";
	hub.limits.plant_exchanged_sine_cosine = plant == "exchanged_sine_cosine";
	ProceduresSession anonymous(&hub, "anonymous");
	ProceduresSession administrator(&hub, "administrator");
	ProceduresSession visitor(&hub, "visitor");
	bool anonymous_up = co_await connect_pipe_client(&anonymous.client);
	bool administrator_up = co_await connect_pipe_client(&administrator.client);
	bool visitor_up = co_await connect_pipe_client(&visitor.client);
	report->check("three sessions connect", anonymous_up && administrator_up && visitor_up);
	if (!anonymous_up || !administrator_up || !visitor_up) {
		co_return;
	}
	// The persona the script's rule gives the third session: a login that is answered 0 makes it 1, a logout
	// makes it 0, and nothing else changes it.
	int64_t visitor_persona = 0;
	std::string login = co_await ask_over_pipe(
	    &administrator.client, "login", std::string("{\"acToken64U_RP1\":\"") + GATE_ADMIN_KEY + "\"}");
	report->check("the second session logs in as persona 1", login.rfind("{\"nResult\":0,", 0) == 0);

	std::vector<std::string> expected_events;
	size_t events_seen = 0;
	size_t differing = 0;
	for (size_t index = 0; index < steps.size(); index++) {
		const GoldStep& step = steps[index];
		const std::string name = "step " + std::to_string(index + 1) + " " + step.action;
		std::string acknowledgement;
		std::string pushed;
		if (is_login_step(step)) {
			report->check(name + ": the script's session is the persona the step names",
			              visitor_persona == step.persona);
			std::string answer = co_await ask_over_pipe(&visitor.client, step.action, step.data);
			acknowledgement = std::move(answer);
			if (step.action == "logout") {
				visitor_persona = 0;
			} else if (acknowledgement.rfind("{\"nResult\":0,", 0) == 0) {
				visitor_persona = 1;
			}
			int64_t taken_for = co_await session_persona(&visitor.client);
			report->check(name + ": the map takes the session for the persona the script's rule leaves it",
			              taken_for == visitor_persona);
		} else if (is_session_step(step)) {
			// A session is nobody until it logs in, and logging in makes it persona 1: there is no other.
			ProceduresSession* session = step.persona == 0 ? &anonymous : step.persona == 1 ? &administrator : nullptr;
			report->check(name + ": a session can be its persona", session != nullptr);
			if (session == nullptr) {
				continue;
			}
			session->recovers.clear();
			std::string answer = co_await ask_over_pipe(&session->client, step.action, step.data);
			acknowledgement = std::move(answer);
			// The recover is sent before the answer, so it is here by now.
			pushed = join_pushed(session->recovers);
		} else {
			MapLimits limits;
			limits.plant_drop_events = plant == "drop_events" && index == planted_step;
			limits.plant_drop_writes = plant == "lost_write" && index == planted_step;
			limits.plant_single_as_stored = plant == "single_as_stored";
			limits.plant_exchanged_sine_cosine = plant == "exchanged_sine_cosine";
			MapOutcome outcome =
			    co_await act_on_map(database, prefix, guest, step.action, step.data, step.persona, limits);
			acknowledgement = std::move(outcome.result);
			// Read from the log and not from the run: a commit whose outcome was unknown is answered from the
			// kept answer, which holds no events.
			std::vector<std::string> log = co_await read_event_log(database, prefix);
			pushed = join_pushed(log, events_seen < log.size() ? events_seen : log.size());
			events_seen = log.size();
			if (!step.pushed.empty()) {
				expected_events.push_back(step.pushed);
			}
		}
		differing += acknowledgement != step.acknowledgement || pushed != step.pushed ? 1 : 0;
		report->check_text(name + ": acknowledgement", acknowledgement, step.acknowledgement);
		report->check_text(name + ": pushed", pushed, step.pushed);
	}
	std::printf("        procedures: %zu steps replayed, %zu differ from the model\n", steps.size(), differing);

	// Events go to every connected session. An answer comes after every event before it, so a read of each
	// session's own brings it up to date.
	co_await ask_over_pipe(&anonymous.client, "RMRoot:update", "{\"twRMRootIx\":1}");
	co_await ask_over_pipe(&administrator.client, "RMRoot:update", "{\"twRMRootIx\":1}");
	co_await ask_over_pipe(&visitor.client, "RMRoot:update", "{\"twRMRootIx\":1}");
	const std::string every_event = join_pushed(expected_events);
	report->check("the session that never logged in was sent every event of the script, in order",
	              join_pushed(anonymous.client.refreshes) == every_event);
	report->check("and so was the session that logged in", join_pushed(administrator.client.refreshes) == every_event);
	report->check("and so was the session that logged in and out",
	              join_pushed(visitor.client.refreshes) == every_event);
	co_return;
}

} // namespace spatial_fabric

#endif

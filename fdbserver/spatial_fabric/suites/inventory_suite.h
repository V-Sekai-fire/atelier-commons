/*
 * inventory_suite.h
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

// The gate's `inventory` suite: a person's things and logic as rows on their account, over the hub's HTTP face,
// while the simulator stops and restarts the cluster's machines and the hubs come and go.
//
// Plants: `inventory_no_owner`, rules whose inventory_may no longer asks whose the entry is, so another account
// takes from it; `inventory_uncommitted`, an entry that is acknowledged and not committed.
#ifndef FDBSERVER_SPATIAL_FABRIC_SUITES_INVENTORY_SUITE_H
#define FDBSERVER_SPATIAL_FABRIC_SUITES_INVENTORY_SUITE_H

#include "fdbserver/spatial_fabric/inventory_service.h"
#include "fdbserver/spatial_fabric/suites/directory_suite.h"

#include <memory>
#include <string>
#include <vector>

namespace spatial_fabric {

inline std::string entry_body(const std::string& name, const std::string& kind, const std::string& address) {
	JsonObjectText body;
	body.string("name", name);
	body.string("kind", kind);
	body.string("content_address", address);
	return body.done();
}

inline Future<HttpAnswer> ask_inventory(MapHub* hub,
                                        std::string method,
                                        std::string rest,
                                        std::string token,
                                        std::string body) {
	return ask_http(hub, method, "/api/v1/inventory" + rest, token.empty() ? json_headers() : bearer(token), body);
}

inline Future<std::string> add_entry(MapHub* hub, std::string token, std::string body) {
	HttpAnswer answer = co_await ask_inventory(hub, "POST", "", token, body);
	co_return answer.status == 200 ? json_string_at(answer.body, { "data", "id" }) : std::string();
}

// The names a whole listing gives, page by page, in the order it gives them.
inline Future<std::vector<std::string>> listed_names(MapHub* hub, std::string token) {
	std::vector<std::string> names;
	std::string after;
	for (;;) {
		HttpAnswer answer =
		    co_await ask_inventory(hub, "GET", after.empty() ? std::string() : "?after=" + after, token, "");
		rapidjson::Document document;
		document.Parse<JAVASCRIPT_PARSE>(answer.body.data(), answer.body.size());
		if (answer.status != 200 || !document.IsObject() || !document.HasMember("data")) {
			names.push_back("(status " + std::to_string(answer.status) + ")");
			co_return names;
		}
		for (rapidjson::SizeType place = 0; place < document["data"].Size(); place++) {
			names.push_back(document["data"][place]["name"].GetString());
		}
		after = json_string_at(answer.body, { "next" });
		if (after.empty()) {
			co_return names;
		}
	}
}

inline Future<Void> run_inventory_suite(Database database,
                                        const std::vector<uint8_t>* guest,
                                        std::string plant,
                                        GateReport* report) {
	const std::string prefix = "inventory/";
	const std::string not_found = "404 {\"message\":\"Not Found\",\"code\":\"not_found\"}";
	const std::string chair_address(64, '1');
	const std::string script_address(64, '2');
	co_await seed_map(database, prefix, guest, "{}");
	if (plant == "inventory_no_owner") {
		co_await put_map_rows(database, prefix, rules_without("inventory_may", "inventory_owner"));
	}
	std::unique_ptr<MapHub> hub = std::make_unique<MapHub>();
	set_up_accounts_hub(hub.get(), database, prefix, guest, plant);
	const char* names[] = { "ada", "bob" };
	for (const char* name : names) {
		AccountSeed person;
		person.username = name;
		person.email = std::string(name) + "@example.com";
		person.password = "correct horse";
		person.iterations = 3000;
		co_await seed_account(database, prefix, person);
	}
	const std::string ada = co_await sign_in(hub.get(), "ada", "correct horse");
	const std::string bob = co_await sign_in(hub.get(), "bob", "correct horse");
	report->check("two people sign in", ada.size() == 43 && bob.size() == 43);

	// ---- nobody's requests -----------------------------------------------------------------------------------
	{
		HttpAnswer none =
		    co_await ask_inventory(hub.get(), "POST", "", "", entry_body("chair", "thing", chair_address));
		report->control("nobody adds nothing", none.status == 401);
		HttpAnswer forged = co_await ask_inventory(hub.get(),
		                                           "POST",
		                                           "",
		                                           encode_base64(std::string(32, 'f'), true, false),
		                                           entry_body("chair", "thing", chair_address));
		report->control("nor does a forged token", forged.status == 403);
		KeyValues rows =
		    co_await read_map_keys(database, prefix, netphys::releng::encodeTuple({ "account", "inventory" }));
		report->check("and no row was written", rows.empty());
	}

	// ---- a thing and a piece of logic -----------------------------------------------------------------------
	std::vector<std::string> empty = co_await listed_names(hub.get(), ada);
	report->check("an inventory begins empty", empty.empty());
	JsonObjectText full;
	full.string("name", "chair");
	full.string("kind", "thing");
	full.string("content_address", chair_address);
	full.string("source", "https://content.example.com/chair");
	full.string("picture", std::string(64, '3'));
	const std::string chair = co_await add_entry(hub.get(), ada, full.done());
	const std::string script = co_await add_entry(hub.get(), ada, entry_body("greeter", "logic", script_address));
	report->check("a thing and a script are added", !chair.empty() && !script.empty() && chair != script);
	{
		HttpAnswer read = co_await ask_inventory(hub.get(), "GET", "/" + chair, ada, "");
		report->check("an entry reads as it was given",
		              read.status == 200 && json_string_at(read.body, { "data", "name" }) == "chair" &&
		                  json_string_at(read.body, { "data", "kind" }) == "thing" &&
		                  json_string_at(read.body, { "data", "content_address" }) == chair_address &&
		                  json_string_at(read.body, { "data", "source" }) == "https://content.example.com/chair" &&
		                  json_string_at(read.body, { "data", "picture" }) == std::string(64, '3'));
		const std::string unusable[] = { entry_body("", "thing", chair_address),
			                             entry_body("chair", "chair", chair_address),
			                             entry_body("chair", "thing", ""),
			                             entry_body("chair", "thing", std::string(63, '1')),
			                             entry_body("chair", "thing", std::string(64, 'A')),
			                             "{\"name\":\"chair\"}",
			                             "[" };
		bool refused = true;
		for (const std::string& body : unusable) {
			HttpAnswer answer = co_await ask_inventory(hub.get(), "POST", "", ada, body);
			refused = refused && answer.status == 400;
		}
		report->control("an entry with no name, no kind known, or no whole content address is refused", refused);
	}

	// ---- another's ------------------------------------------------------------------------------------------
	{
		HttpAnswer read = co_await ask_inventory(hub.get(), "GET", "/" + chair, bob, "");
		report->check_text(
		    "another account does not read an entry", std::to_string(read.status) + " " + read.body, not_found);
		HttpAnswer taken = co_await ask_inventory(hub.get(), "DELETE", "/" + chair, bob, "");
		report->check_text(
		    "another account does not take from it", std::to_string(taken.status) + " " + taken.body, not_found);
		std::vector<std::string> theirs = co_await listed_names(hub.get(), bob);
		report->check("nor is it in their listing", theirs.empty());
		const std::string same = co_await add_entry(hub.get(), bob, entry_body("my chair", "thing", chair_address));
		report->check("two people may hold one content, each by an entry of their own", !same.empty() && same != chair);
	}

	// ---- a hub that is lost, and a cluster that restarts under it ---------------------------------------------
	std::vector<std::string> expected = { "chair", "greeter" };
	for (int round = 0; round < 4; round++) {
		const std::string name = "round " + std::to_string(round);
		const std::string added = co_await add_entry(hub.get(), ada, entry_body(name, "thing", chair_address));
		if (!added.empty()) {
			expected.push_back(name);
		}
		// One more is on its way when the hub goes: it lands whole or not at all.
		Future<HttpAnswer> cut = ask_inventory(
		    hub.get(), "POST", "", ada, entry_body("cut " + std::to_string(round), "thing", chair_address));
		co_await delay(deterministicRandom()->random01() * 0.05);
		cut.cancel();
		hub.reset();
		co_await delay(15.0);
		hub = std::make_unique<MapHub>();
		set_up_accounts_hub(hub.get(), database, prefix, guest, plant);
	}
	{
		std::vector<std::string> there = co_await listed_names(hub.get(), ada);
		std::vector<std::string> kept;
		for (const std::string& name : there) {
			if (name.rfind("cut ", 0) != 0) {
				kept.push_back(name);
			}
		}
		std::sort(kept.begin(), kept.end());
		std::sort(expected.begin(), expected.end());
		report->check("everything acknowledged is there after the restarts, once",
		              expected.size() == 6 && kept == expected);
		KeyValues facts =
		    co_await read_map_keys(database, prefix, netphys::releng::encodeTuple({ "edb", "inventory_owner" }));
		KeyValues rows =
		    co_await read_map_keys(database, prefix, netphys::releng::encodeTuple({ "account", "inventory" }));
		report->check("and every entry has one owner", facts.size() == rows.size() && rows.size() == there.size() + 1);
	}

	// ---- taking out, once ----------------------------------------------------------------------------------
	{
		Future<HttpAnswer> one = ask_inventory(hub.get(), "DELETE", "/" + script, ada, "");
		Future<HttpAnswer> other = ask_inventory(hub.get(), "DELETE", "/" + script, ada, "");
		HttpAnswer first = co_await one;
		HttpAnswer second = co_await other;
		report->check("an entry is taken out by one of two requests at once",
		              first.status + second.status == 200 + 404);
		HttpAnswer read = co_await ask_inventory(hub.get(), "GET", "/" + script, ada, "");
		report->check("and is not there after", read.status == 404);
		KeyValues facts = co_await read_map_keys(
		    database, prefix, netphys::releng::encodeTuple({ "edb", "inventory_owner", script }));
		report->check("nor is its owner", facts.empty());
	}

	// ---- more than one page --------------------------------------------------------------------------------
	{
		std::vector<Future<std::string>> adding;
		for (int number = 0; number < INVENTORY_PAGE + 5; number++) {
			adding.push_back(add_entry(hub.get(), bob, entry_body("many", "thing", chair_address)));
		}
		co_await waitForAll(adding);
		std::vector<std::string> all = co_await listed_names(hub.get(), bob);
		report->check("a long inventory is listed whole", all.size() == static_cast<size_t>(INVENTORY_PAGE) + 6);
	}
	co_return;
}

} // namespace spatial_fabric

#endif

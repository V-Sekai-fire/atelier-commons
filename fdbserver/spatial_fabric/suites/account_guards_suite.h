/*
 * account_guards_suite.h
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

// What an account must be kept from. A map with accounts is laid over another that has none, as a map would be over
// somebody else's, and the lower plays the third party: what it is told and what it serves are what is judged.
#ifndef FDBSERVER_SPATIAL_FABRIC_SUITES_ACCOUNT_GUARDS_SUITE_H
#define FDBSERVER_SPATIAL_FABRIC_SUITES_ACCOUNT_GUARDS_SUITE_H

#include "fdbserver/spatial_fabric/suites/accounts_suite.h"
#include "fdbserver/spatial_fabric/suites/overlay_suite.h"

#include <cmath>
#include <memory>
#include <string>
#include <vector>

namespace spatial_fabric {

// A request as the far end `asker` sends it.
inline Future<HttpAnswer> ask_from(MapHub* hub,
                                   std::string asker,
                                   std::string method,
                                   std::string target,
                                   std::vector<HttpHeader> headers,
                                   std::string body) {
	PipeConnection connection(hub, "http", SessionOptions());
	connection.server.asker = asker;
	std::string written = co_await raw_exchange(&connection, http_request_bytes(method, target, headers, body));
	co_await delay(0);
	co_return http_answer_of(written);
}

inline std::string login_with(const std::string& token) {
	return "{\"acToken64U_RP1\":\"" + token + "\"}";
}

inline Future<Void> lock_account(Database database, std::string prefix, std::string identifier, bool locked) {
	KeyValues rows = co_await read_map_keys(database, prefix, account_row_key(identifier));
	AccountRow row;
	if (rows.size() == 1 && decode_account_row(rows[0].second, row)) {
		row.locked_at = locked ? account_clock() : 0;
		std::vector<MapRow> written = { MapRow{ rows[0].first, encode_account_row(row) } };
		co_await put_map_rows(database, prefix, written);
	}
}

inline Future<Void> run_account_guards_suite(Database database,
                                             const std::vector<uint8_t>* guest,
                                             std::string plant,
                                             GateReport* report) {
	const std::string lower_prefix = "guards/lower/";
	const std::string prefix = "guards/upper/";
	co_await seed_map(database, lower_prefix, guest, "{}");
	co_await seed_map(database, prefix, guest, "{}");
	std::vector<MapRow> lower_files = { file_row(
		"/page.html", "text/html", "<script>fetch('/api/v1/session')</script>") };
	co_await put_map_rows(database, lower_prefix, lower_files);
	std::vector<MapRow> upper_files = { file_row("/own.html", "text/html", "this map's own page") };
	co_await put_map_rows(database, prefix, upper_files);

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
		return std::make_shared<PipeLink>(&lower, "guards-" + std::to_string(links++), &cut, from_origin);
	};
	std::unique_ptr<MapHub> hub = std::make_unique<MapHub>();
	set_up_accounts_hub(hub.get(), database, prefix, guest, plant);
	hub->upstream = &origin;
	const double window_seconds = 120.0;
	hub->accounts.password_window = static_cast<int64_t>(window_seconds * 1000.0);
	std::string told; // everything the operator's log would hold
	hub->observe = [&told](std::string line) { told += line + "\n"; };

	AccountSeed administrator;
	administrator.username = "adminuser";
	administrator.email = "admin@example.com";
	administrator.password = "battery staple";
	administrator.is_admin = true;
	administrator.iterations = 3000;
	co_await seed_account(database, prefix, administrator);
	AccountSeed person;
	person.username = "regularuser";
	person.email = "admin@example.com";
	person.password = "correct horse";
	person.iterations = 3000;
	co_await seed_account(database, prefix, person);
	const std::string right = sign_in_body("username", "regularuser", "correct horse");
	const std::string wrong = sign_in_body("username", "regularuser", "a guess");
	{
		HttpAnswer by_email = co_await ask_http(hub.get(),
		                                        "POST",
		                                        "/api/v1/session",
		                                        json_headers(),
		                                        sign_in_body("email", "admin@example.com", "battery staple"));
		report->check("an address stays the first account's when a second is made with it", by_email.status == 200);
	}

	// ---- what the upstream is told --------------------------------------------------------------------------
	const std::string token = co_await sign_in(hub.get(), "adminuser", "battery staple");
	const std::string ended = co_await sign_in(hub.get(), "adminuser", "battery staple");
	HttpAnswer signed_out = co_await ask_http(hub.get(), "DELETE", "/api/v1/session", bearer(ended), "");
	report->check("an administrator is signed in", !token.empty() && signed_out.status == 200);
	SessionOptions options;
	PipeConnection connection(hub.get(), "administrator", options);
	PipeClient client(&connection);
	bool up = co_await connect_pipe_client(&client);
	report->check("a client connects", up);
	if (!up) {
		co_return;
	}
	std::string answer = co_await ask_over_pipe(&client, "login", login_with(GATE_ADMIN_KEY));
	report->control("this map's key logs in, and the upstream is not told it",
	                answer.rfind("{\"nResult\":0,", 0) == 0 && links == 0);
	answer = co_await ask_over_pipe(&client, "login", login_with(ended));
	report->control("a token that has ended logs nobody in, and the upstream is not told it",
	                answer == "{\"nResult\":-1}" && links == 0);
	answer = co_await ask_over_pipe(&client, "login", login_with(token));
	report->control("a session's token logs in, and the upstream is not told it",
	                answer.rfind("{\"nResult\":0,", 0) == 0 && links == 0);
	{
		PipeConnection other_connection(hub.get(), "other", options);
		PipeClient other(&other_connection);
		co_await connect_pipe_client(&other);
		answer = co_await ask_over_pipe(&other, "login", login_with("lower-key"));
		report->check("a key that is not this map's is still the upstream's to judge",
		              answer.rfind("{\"nResult\":0,", 0) == 0 && links == 1);
	}

	// ---- what the upstream serves ---------------------------------------------------------------------------
	{
		HttpResponse theirs = co_await get_file(hub.get(), "/page.html");
		report->check("a page of the upstream's is served", theirs.code == 200);
		report->control("in an origin of its own, where this host's cookie is not sent",
		                header_of(theirs, "content-security-policy") == "sandbox allow-scripts" &&
		                    header_of(theirs, "x-content-type-options") == "nosniff");
		HttpResponse own = co_await get_file(hub.get(), "/own.html");
		report->check("and this map's own page as it was",
		              own.code == 200 && header_of(own, "content-security-policy").empty());
	}

	// ---- a socket left open ---------------------------------------------------------------------------------
	const std::string open = expected_open_data("Stool");
	const std::string nobody = expected_error(1, "twRPersonaIx is invalid");
	answer = co_await ask_over_pipe(&client, "RMRoot:rmpobject_open", open);
	report->check("the administrator writes", answer.rfind("{\"nResult\":0,", 0) == 0);
	co_await ask_http(hub.get(), "DELETE", "/api/v1/session", bearer(token), "");
	answer = co_await ask_over_pipe(&client, "RMRoot:rmpobject_open", open);
	report->control("once signed out, the socket that was open writes nothing", answer == nobody);
	HttpAnswer signed_in = co_await ask_http(
	    hub.get(), "POST", "/api/v1/session", json_headers(), sign_in_body("username", "adminuser", "battery staple"));
	const std::string second = json_string_at(signed_in.body, { "data", "access_token" });
	const std::string identifier = json_string_at(signed_in.body, { "data", "user", "id" });
	answer = co_await ask_over_pipe(&client, "login", login_with(second));
	answer = co_await ask_over_pipe(&client, "RMRoot:rmpobject_open", open);
	report->check("signed in again, it writes", answer.rfind("{\"nResult\":0,", 0) == 0);

	// ---- a locked account -----------------------------------------------------------------------------------
	co_await lock_account(database, prefix, identifier, true);
	answer = co_await ask_over_pipe(&client, "RMRoot:rmpobject_open", open);
	report->control("once its account is locked, the open socket writes nothing", answer == nobody);
	{
		HttpAnswer read = co_await ask_http(hub.get(), "GET", "/api/v1/session", bearer(second), "");
		report->control("and the session does not read", read.status == 403);
		HttpAnswer renewed = co_await ask_http(hub.get(), "POST", "/api/v1/session/renew", bearer(second), "");
		report->control("nor renew", renewed.status == 401);
	}
	co_await lock_account(database, prefix, identifier, false);

	// ---- a body no row can hold -----------------------------------------------------------------------------
	{
		JsonObjectText body;
		body.string("client_id", std::string(120000, 'c'));
		HttpAnswer large =
		    co_await ask_from(hub.get(), "192.0.2.1", "POST", "/api/v1/device/code", json_headers(), body.done());
		report->control("a client's name of 120,000 bytes is refused", large.status == 413);
		// Shorter than the most a body may be, and longer than any key.
		HttpAnswer long_name = co_await ask_from(hub.get(),
		                                         "192.0.2.1",
		                                         "POST",
		                                         "/api/v1/session",
		                                         json_headers(),
		                                         sign_in_body("username", std::string(20000, 'n'), "a guess"));
		report->control("and a name longer than any key is answered",
		                long_name.status == 401 || long_name.status == 500);
	}

	// ---- another site's form --------------------------------------------------------------------------------
	{
		const std::string form = "user%5Busername%5D=regularuser&user%5Bpassword%5D=correct+horse";
		std::vector<HttpHeader> theirs = { HttpHeader{ "Content-Type", "application/x-www-form-urlencoded" },
			                               HttpHeader{ "Origin", "https://elsewhere.test" } };
		std::vector<HttpHeader> ours = { HttpHeader{ "Content-Type", "application/x-www-form-urlencoded" },
			                             HttpHeader{ "Origin", "https://map.test" } };
		HttpAnswer refused = co_await ask_http(hub.get(), "POST", "/api/v1/session", theirs, form);
		report->control("another site's form signs nobody in", refused.status == 403 && refused.cookie.empty());
		HttpAnswer taken = co_await ask_http(hub.get(), "POST", "/api/v1/session", ours, form);
		report->check("a form of this host's own does", taken.status == 200);
		// As many fields as a body holds, half of them inside one object. The first writer of a name wins.
		std::string crowded = form;
		for (int index = 0; crowded.size() < 60000; index++) {
			crowded += "&" + std::to_string(index) + "=1&user%5B" + std::to_string(index) + "%5D=1";
		}
		crowded += "&user%5Busername%5D=adminuser&user=text";
		taken = co_await ask_http(hub.get(), "POST", "/api/v1/session", ours, crowded);
		report->check_text("a form of thousands of fields is read, and its first name is the one signed in",
		                   json_string_at(taken.body, { "data", "user", "username" }),
		                   "regularuser");
	}

	// ---- a flood of passwords -------------------------------------------------------------------------------
	{
		// All at once, half to each of two hubs.
		MapHub beside;
		set_up_accounts_hub(&beside, database, prefix, guest, plant);
		beside.accounts.password_window = hub->accounts.password_window;
		// From the start of a window, so that the flood is within one.
		co_await delay(window_seconds + 1.0 - std::fmod(now(), window_seconds));
		std::vector<Future<HttpAnswer>> burst;
		for (int index = 0; index < 40; index++) {
			MapHub* asked = index % 2 == 0 ? hub.get() : &beside;
			burst.push_back(ask_from(asked, "198.51.100.7", "POST", "/api/v1/session", json_headers(), wrong));
		}
		HttpAnswer another =
		    co_await ask_from(hub.get(), "203.0.113.9", "POST", "/api/v1/session", json_headers(), right);
		report->check("in the middle of a flood, another address signs in", another.status == 200);
		int looked_at = 0;
		int refused = 0;
		for (Future<HttpAnswer>& one : burst) {
			HttpAnswer told = co_await one;
			looked_at += told.status == 401 ? 1 : 0;
			refused += told.status == 429 ? 1 : 0;
		}
		report->control("of forty passwords at once, ten at most are looked at", looked_at <= 10 && looked_at > 0);
		report->check("and every one is answered", looked_at + refused == 40);
		HttpAnswer after =
		    co_await ask_from(hub.get(), "198.51.100.7", "POST", "/api/v1/session", json_headers(), right);
		report->control("the address that sent them has no more tries, right or wrong", after.status == 429);
		co_await delay(window_seconds + 1.0 - std::fmod(now(), window_seconds));
		after = co_await ask_from(hub.get(), "198.51.100.7", "POST", "/api/v1/session", json_headers(), right);
		report->check("until the window is over", after.status == 200);
		KeyValues rows = co_await read_map_keys(database, prefix, account_password_attempt_prefix());
		report->check("and the counts of the time before are gone", rows.size() <= 2);
	}
	bool secret_told = told.find(ACCOUNT_SESSION_MARK) != std::string::npos;
	for (const std::string& secret : { token, ended, second, std::string(GATE_ADMIN_KEY) }) {
		secret_told = secret_told || told.find(secret) != std::string::npos;
	}
	for (const char* secret : { "correct horse", "correct+horse", "battery staple", "a guess" }) {
		secret_told = secret_told || told.find(secret) != std::string::npos;
	}
	report->check("the operator is told of all this",
	              told.find("route POST /api/v1/session -> 200") != std::string::npos);
	report->control("and of no token, key or password in it", !secret_told);
	co_return;
}

} // namespace spatial_fabric

#endif

/*
 * providers_suite.h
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

// The gate's `providers` suite: signing in through identity providers, each played by a script, over the hub's
// HTTP face. A browser signs in to the first; a native client signs in to the second and adds it to the same
// account.
//
// Plants: `login_forgets_asker` (who asked for the sign-in is forgotten, so a second provider makes a second
// account), `login_unbound` (a callback is taken from any browser), `login_clock_held` (a sign-in never runs
// out).
#ifndef FDBSERVER_SPATIAL_FABRIC_SUITES_PROVIDERS_SUITE_H
#define FDBSERVER_SPATIAL_FABRIC_SUITES_PROVIDERS_SUITE_H

#include "fdbserver/spatial_fabric/suites/accounts_suite.h"
#include "fdbserver/spatial_fabric/suites/scripted_provider.h"

#include <memory>
#include <string>
#include <vector>

namespace spatial_fabric {

// The value of one field of an address's query, or empty.
inline std::string query_field(const std::string& address, const std::string& name) {
	std::vector<FormField> fields;
	const size_t question = address.find('?');
	if (question == std::string::npos || !parse_form(std::string_view(address).substr(question + 1), fields)) {
		return std::string();
	}
	for (const FormField& field : fields) {
		if (field.name == name) {
			return field.value;
		}
	}
	return std::string();
}

// The path and query of an address of this host, as a browser asks for it.
inline std::string target_of(const std::string& address) {
	const std::string base = "https://map.test";
	return address.rfind(base, 0) == 0 ? address.substr(base.size()) : std::string("/not-this-host");
}

inline std::string cookie_value(const std::string& cookie) {
	const size_t equals = cookie.find('=');
	const size_t end = cookie.find(';');
	return equals == std::string::npos || end == std::string::npos ? std::string()
	                                                               : cookie.substr(equals + 1, end - equals - 1);
}

inline std::string shown_cookie(const std::string& cookie) {
	return cookie.substr(0, cookie.find(';'));
}

struct StartedLogin {
	int status = 0;
	std::string url;
	std::string state;
	std::string cookie; // the browser's, as it sends it back
	double made = 0;
};

inline Future<StartedLogin> start_login(MapHub* hub, std::string path, std::string token) {
	std::vector<HttpHeader> headers = token.empty() ? json_headers() : bearer(token);
	HttpAnswer answer = co_await ask_http(hub, "GET", "/api/v1/login/" + path, headers, "");
	StartedLogin login;
	login.status = answer.status;
	login.url = json_string_at(answer.body, { "url" });
	login.state = json_string_at(answer.body, { "state" });
	login.cookie = shown_cookie(answer.cookie);
	login.made = now();
	co_return login;
}

inline Future<HttpAnswer> follow_callback(MapHub* hub, std::string address, std::string cookie) {
	std::vector<HttpHeader> headers;
	if (!cookie.empty()) {
		headers.push_back(HttpHeader{ "Cookie", cookie });
	}
	return ask_http(hub, "GET", target_of(address), headers, "");
}

// A whole sign-in by a browser: the session's token, or empty.
inline Future<std::string> browser_login(MapHub* hub,
                                         ScriptedProvider* provider,
                                         std::string person,
                                         std::string token,
                                         HttpAnswer* whole) {
	StartedLogin login = co_await start_login(hub, provider->described.name, token);
	HttpAnswer answer = co_await follow_callback(hub, provider->approve(login.url, person), login.cookie);
	if (whole != nullptr) {
		*whole = answer;
	}
	co_return answer.cookie.rfind("session=", 0) == 0 ? cookie_value(answer.cookie) : std::string();
}

// The same by a native client up to the code its browser brings it.
inline Future<std::string> native_login(MapHub* hub,
                                        ScriptedProvider* provider,
                                        std::string person,
                                        std::string token,
                                        std::string verifier,
                                        HttpAnswer* whole) {
	StartedLogin login = co_await start_login(hub,
	                                          "native/" + provider->described.name +
	                                              "?port=49152&code_challenge=" + account_code_challenge(verifier),
	                                          token);
	HttpAnswer answer = co_await follow_callback(hub, provider->approve(login.url, person), "");
	if (whole != nullptr) {
		*whole = answer;
	}
	co_return query_field(answer.location, "code");
}

inline Future<HttpAnswer> redeem_login(MapHub* hub, std::string code, std::string verifier) {
	JsonObjectText body;
	body.string("code", code);
	body.string("code_verifier", verifier);
	return ask_http(hub, "POST", "/api/v1/login/native/token", json_headers(), body.done());
}

inline Future<std::string> account_of_token(MapHub* hub, std::string token) {
	HttpAnswer answer = co_await ask_http(hub, "GET", "/api/v1/session", bearer(token), "");
	co_return answer.status == 200 ? json_string_at(answer.body, { "user", "id" }) : std::string();
}

inline Future<size_t> count_accounts(Database database, std::string prefix) {
	KeyValues rows = co_await read_map_keys(database, prefix, netphys::releng::encodeTuple({ "account", "row" }));
	co_return rows.size();
}

inline Future<size_t> count_identities(Database database, std::string prefix, std::string account) {
	KeyValues rows = co_await read_map_keys(database, prefix, account_identity_index_prefix(account));
	co_return rows.size();
}

inline Future<Void> run_providers_suite(Database database,
                                        const std::vector<uint8_t>* guest,
                                        std::string plant,
                                        GateReport* report) {
	const std::string prefix = "providers/";
	// The ids and secrets of a scripted client. They open nothing.
	ScriptedProvider github(github_provider("scripted-client", "scripted-secret-of-github"));
	ScriptedProvider vroid(vroid_hub_provider("scripted-client", "scripted-secret-of-vroid"));
	std::unique_ptr<MapHub> hub = std::make_unique<MapHub>();
	set_up_accounts_hub(hub.get(), database, prefix, guest, plant);
	hub->accounts.providers = { github.described, vroid.described };
	MapHub second;
	set_up_accounts_hub(&second, database, prefix, guest, plant);
	second.accounts.providers = hub->accounts.providers;

	const std::string ada = scripted_github_person(583231, "ada", "");
	const std::string ada_at_vroid = scripted_vroid_person("7001", "Ada of the Hub");

	// ---- where a person is sent -----------------------------------------------------------------------------
	{
		HttpAnswer unknown = co_await ask_http(hub.get(), "GET", "/api/v1/login/nobody", {}, "");
		report->check_text("a provider the operator did not name",
		                   std::to_string(unknown.status) + " " + unknown.body,
		                   "400 {\"message\":\"Unknown provider\",\"code\":\"bad_request\"}");
		HttpAnswer wrong_way = co_await ask_http(hub.get(), "GET", "/api/v1/login/vroid", {}, "");
		report->check("a native client's provider is not a browser's", wrong_way.status == 400);
		HttpAnswer no_port = co_await ask_http(hub.get(), "GET", "/api/v1/login/native/vroid", {}, "");
		report->check("a native client says where it listens, and its challenge", no_port.status == 400);
		StartedLogin login = co_await start_login(hub.get(), "github", "");
		report->check("a sign-in is started", login.status == 200 && login.state.size() == 43);
		report->check_text("and the provider will send the person back here",
		                   query_field(login.url, "redirect_uri"),
		                   "https://map.test/api/v1/login/github/callback");
		report->check("and the browser that asked holds a cookie", login.cookie.rfind("login=", 0) == 0);
	}

	// ---- a callback nobody asked for ------------------------------------------------------------------------
	{
		KeyValues before = co_await account_rows(database, prefix);
		const int asked = github.asked;
		const std::string forged = "https://map.test/api/v1/login/github/callback?code=x&state=" +
		                           encode_base64(std::string(32, 'f'), true, false);
		HttpAnswer answer = co_await follow_callback(hub.get(), forged, "login=" + std::string(43, 'A'));
		report->control("a forged state signs nobody in",
		                answer.status == 302 && query_field(answer.location, "error") == "invalid_state" &&
		                    answer.cookie.rfind("session=", 0) != 0);
		KeyValues after = co_await account_rows(database, prefix);
		report->check("changes no row, and asks the provider nothing", before == after && github.asked == asked);
	}
	{
		// The person is led to finish a sign-in that somebody else started.
		StartedLogin theirs = co_await start_login(hub.get(), "github", "");
		StartedLogin own = co_await start_login(hub.get(), "github", "");
		const std::string address = github.approve(theirs.url, scripted_github_person(666, "mallory", ""));
		HttpAnswer answer = co_await follow_callback(hub.get(), address, own.cookie);
		report->control("a sign-in one browser started is not finished by another",
		                query_field(answer.location, "error") == "invalid_state" &&
		                    answer.cookie.rfind("session=", 0) != 0);
		size_t accounts = co_await count_accounts(database, prefix);
		report->check("and makes no account", accounts == 0);
	}

	// ---- the first provider makes the account, and finds it again -------------------------------------------
	const std::string first = co_await browser_login(hub.get(), &github, ada, "", nullptr);
	const std::string account = co_await account_of_token(hub.get(), first);
	report->check("a person nobody knows is given an account and signed in", !account.empty());
	{
		HttpAnswer read = co_await ask_http(hub.get(), "GET", "/api/v1/session", bearer(first), "");
		report->check("it has the name the provider gave, and no address made up",
		              json_string_at(read.body, { "user", "username" }) == "ada" &&
		                  read.body.find("\"email\":null") != std::string::npos);
		const std::string again = co_await browser_login(&second, &github, ada, "", nullptr);
		const std::string same = co_await account_of_token(hub.get(), again);
		size_t accounts = co_await count_accounts(database, prefix);
		report->check("the same person, at another hub, is the same account", same == account && accounts == 1);
		HttpAnswer no_password = co_await ask_http(
		    hub.get(), "POST", "/api/v1/session", json_headers(), sign_in_body("username", "ada", ""));
		report->control("an account with no password is not signed in to with an empty one", no_password.status == 401);
	}

	// ---- a second provider, added to the account by the person who is signed in to it -----------------------
	const std::string verifier = account_random_token();
	{
		HttpAnswer answer;
		const std::string code = co_await native_login(hub.get(), &vroid, ada_at_vroid, first, verifier, &answer);
		report->check("the browser brings the client a code, on the person's own machine",
		              answer.location.rfind("http://127.0.0.1:49152/?code=", 0) == 0 && code.size() == 43);
		bool given_away = false;
		for (const std::string& secret : vroid.secrets) {
			given_away = given_away || answer.location.find(secret) != std::string::npos;
		}
		report->check("and nothing the provider gave is in that address", !vroid.secrets.empty() && !given_away);
		HttpAnswer wrong = co_await redeem_login(hub.get(), code, account_random_token());
		report->control("a code without the client's verifier is nothing",
		                wrong.status == 400 && wrong.body == "{\"error\":\"invalid_grant\"}");
		HttpAnswer redeemed = co_await redeem_login(&second, code, verifier);
		const std::string native_token = json_string_at(redeemed.body, { "data", "access_token" });
		const std::string native_account = co_await account_of_token(hub.get(), native_token);
		report->check_text("two providers end on one account", native_account, account);
		size_t accounts = co_await count_accounts(database, prefix);
		size_t identities = co_await count_identities(database, prefix, account);
		report->check("no second account is made, and the one holds both", accounts == 1 && identities == 2);
		HttpAnswer twice = co_await redeem_login(hub.get(), code, verifier);
		report->control("a code is redeemed once", twice.status == 400);
	}
	{
		// Signed in through the second alone, with nobody signed in to begin with.
		const std::string code = co_await native_login(hub.get(), &vroid, ada_at_vroid, "", verifier, nullptr);
		HttpAnswer redeemed = co_await redeem_login(hub.get(), code, verifier);
		report->check_text("the second provider alone finds the same account",
		                   json_string_at(redeemed.body, { "data", "user", "id" }),
		                   account);
	}

	// ---- what is somebody else's ----------------------------------------------------------------------------
	{
		// Another person who happens to have the name.
		const std::string namesake = co_await browser_login(
		    hub.get(), &github, scripted_github_person(99, "ada", "ada@example.com"), "", nullptr);
		HttpAnswer read = co_await ask_http(hub.get(), "GET", "/api/v1/session", bearer(namesake), "");
		const std::string name = json_string_at(read.body, { "user", "username" });
		report->check("a namesake has an account of their own, under a name of its own",
		              json_string_at(read.body, { "user", "id" }) != account && name.rfind("ada_", 0) == 0);
		HttpAnswer taken;
		co_await native_login(hub.get(), &vroid, ada_at_vroid, namesake, verifier, &taken);
		report->control("an identity another account holds is not taken from it",
		                query_field(taken.location, "error") == "identity_taken");
		HttpAnswer conflict;
		const std::string by_address = co_await browser_login(
		    hub.get(), &github, scripted_github_person(100, "eve", "ada@example.com"), "", &conflict);
		report->control("an address another account has is no way in to it",
		                by_address.empty() && query_field(conflict.location, "error") == "conflict");
		size_t accounts = co_await count_accounts(database, prefix);
		report->check("and neither refusal made an account", accounts == 2);
		HttpAnswer forged = co_await ask_http(
		    hub.get(), "GET", "/api/v1/login/github", bearer(encode_base64(std::string(32, 'f'), true, false)), "");
		report->control("a forged token adds a provider to nobody's account", forged.status == 403);
	}

	// ---- once -----------------------------------------------------------------------------------------------
	{
		StartedLogin login = co_await start_login(hub.get(), "github", "");
		const std::string address = github.approve(login.url, ada);
		HttpAnswer once = co_await follow_callback(hub.get(), address, login.cookie);
		HttpAnswer twice = co_await follow_callback(&second, address, login.cookie);
		report->control("a callback is taken once",
		                once.cookie.rfind("session=", 0) == 0 &&
		                    query_field(twice.location, "error") == "invalid_state");
		login = co_await start_login(hub.get(), "github", "");
		HttpAnswer turned_down = co_await follow_callback(
		    hub.get(),
		    "https://map.test/api/v1/login/github/callback?error=access_denied&state=" + login.state,
		    login.cookie);
		report->check_text("a person who said no is sent back with that",
		                   turned_down.location,
		                   "https://map.test/login?provider=github&error=access_denied");
	}
	{
		// Two browsers finish a sign-in as one new person at one moment, at two hubs.
		const std::string newcomer = scripted_github_person(4242, "grace", "");
		size_t before = co_await count_accounts(database, prefix);
		StartedLogin one = co_await start_login(hub.get(), "github", "");
		StartedLogin other = co_await start_login(&second, "github", "");
		Future<HttpAnswer> one_answer = follow_callback(hub.get(), github.approve(one.url, newcomer), one.cookie);
		Future<HttpAnswer> other_answer = follow_callback(&second, github.approve(other.url, newcomer), other.cookie);
		HttpAnswer one_landed = co_await one_answer;
		HttpAnswer other_landed = co_await other_answer;
		const std::string one_account = co_await account_of_token(hub.get(), cookie_value(one_landed.cookie));
		const std::string other_account = co_await account_of_token(hub.get(), cookie_value(other_landed.cookie));
		size_t after = co_await count_accounts(database, prefix);
		report->check("one new person at two hubs at once is one account",
		              !one_account.empty() && one_account == other_account && after == before + 1);
	}

	// ---- a provider that does not answer, and a hub that is lost ----------------------------------------------
	{
		StartedLogin login = co_await start_login(hub.get(), "github", "");
		github.failing = true;
		HttpAnswer failed = co_await follow_callback(hub.get(), github.approve(login.url, ada), login.cookie);
		github.failing = false;
		report->check("a provider that fails signs nobody in", query_field(failed.location, "error") == "invalid_code");
		login = co_await start_login(hub.get(), "github", "");
		github.silent = true;
		failed = co_await follow_callback(hub.get(), github.approve(login.url, ada), login.cookie);
		github.silent = false;
		report->check("nor does one that says nothing", query_field(failed.location, "error") == "invalid_code");
		const std::string later = co_await browser_login(hub.get(), &github, ada, "", nullptr);
		const std::string same = co_await account_of_token(hub.get(), later);
		report->check("and the person signs in when it is back", same == account);
	}
	{
		const std::string newcomer = scripted_github_person(5151, "lin", "");
		size_t before = co_await count_accounts(database, prefix);
		StartedLogin login = co_await start_login(hub.get(), "github", "");
		const std::string address = github.approve(login.url, newcomer);
		{
			Future<HttpAnswer> cut = follow_callback(hub.get(), address, login.cookie);
			co_await delay(deterministicRandom()->random01() * 0.4);
			cut.cancel();
			hub.reset();
		}
		hub = std::make_unique<MapHub>();
		set_up_accounts_hub(hub.get(), database, prefix, guest, plant);
		hub->accounts.providers = second.accounts.providers;
		co_await delay(10.0);
		// The browser asks again, and then the person does.
		co_await follow_callback(hub.get(), address, login.cookie);
		const std::string token = co_await browser_login(hub.get(), &github, newcomer, "", nullptr);
		const std::string made = co_await account_of_token(hub.get(), token);
		size_t after = co_await count_accounts(database, prefix);
		size_t identities = co_await count_identities(database, prefix, made);
		report->check("a hub lost in the middle of a sign-in: the person signs in again, to one account",
		              !made.empty() && after == before + 1 && identities == 1);
	}

	// ---- time -----------------------------------------------------------------------------------------------
	{
		StartedLogin login = co_await start_login(hub.get(), "github", "");
		co_await delay(601.0);
		HttpAnswer late = co_await follow_callback(hub.get(), github.approve(login.url, ada), login.cookie);
		report->check("after ten minutes of the simulator's clock a sign-in has run out",
		              query_field(late.location, "error") == "invalid_state");
		const std::string code = co_await native_login(hub.get(), &vroid, ada_at_vroid, "", verifier, nullptr);
		co_await delay(61.0);
		HttpAnswer spent = co_await redeem_login(hub.get(), code, verifier);
		report->check("and after one minute so has a native client's code", code.size() == 43 && spent.status == 400);
		StartedLogin next = co_await start_login(hub.get(), "github", "");
		KeyValues waiting =
		    co_await read_map_keys(database, prefix, netphys::releng::encodeTuple({ "account", "login_state" }));
		KeyValues codes =
		    co_await read_map_keys(database, prefix, netphys::releng::encodeTuple({ "account", "login_by_code" }));
		report->check("and the next one started sweeps both away",
		              next.status == 200 && waiting.size() == 1 && codes.empty());
	}

	// ---- what is kept --------------------------------------------------------------------------------------
	{
		KeyValues rows = co_await account_rows(database, prefix);
		std::vector<std::string> secrets = github.secrets;
		secrets.insert(secrets.end(), vroid.secrets.begin(), vroid.secrets.end());
		secrets.push_back(github.described.client_secret);
		secrets.push_back(vroid.described.client_secret);
		secrets.push_back(first);
		bool kept = false;
		for (const std::pair<std::string, std::string>& row : rows) {
			for (const std::string& secret : secrets) {
				kept =
				    kept || row.first.find(secret) != std::string::npos || row.second.find(secret) != std::string::npos;
			}
		}
		report->check("no row holds a provider's code, a provider's token, a client's secret or a session's token",
		              !rows.empty() && !kept);
	}
	co_return;
}

} // namespace spatial_fabric

#endif

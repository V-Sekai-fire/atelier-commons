/*
 * accounts_suite.h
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

// The gate's `accounts` suite: signing in over the hub's HTTP face, the Socket.IO login with what that gave,
// and the device grant, against this cluster's storage and the simulator's clock.
//
// Plants: `session_any_password` (a wrong password signs in), `logout_keeps_session` (a session that was
// ended still reads), `login_any_token` (any text logs a session in), `device_clock_held` (a grant never runs
// out), `device_no_slow_down` (a device may poll as fast as it likes), `device_redeem_twice` (a grant that
// was redeemed is redeemed again).
#ifndef FDBSERVER_SPATIAL_FABRIC_SUITES_ACCOUNTS_SUITE_H
#define FDBSERVER_SPATIAL_FABRIC_SUITES_ACCOUNTS_SUITE_H

#include "fdbserver/spatial_fabric/suites/carrier_suite.h"
#include "fdbserver/spatial_fabric/suites/gate_support.h"

#include <openssl/evp.h>

#include <memory>
#include <string>
#include <vector>

namespace spatial_fabric {

struct HttpAnswer {
	int status = 0; // 0: no whole answer came
	std::string content_type;
	std::string cookie; // the last Set-Cookie header, if any
	std::string location;
	std::string body;
};

inline std::string http_request_bytes(const std::string& method,
                                      const std::string& target,
                                      const std::vector<HttpHeader>& headers,
                                      const std::string& body) {
	std::string bytes = method + " " + target + " HTTP/1.1\r\nHost: map.test\r\n";
	for (const HttpHeader& header : headers) {
		bytes += header.name + ": " + header.value + "\r\n";
	}
	if (!body.empty()) {
		bytes += "Content-Length: " + std::to_string(body.size()) + "\r\n";
	}
	return bytes + "\r\n" + body;
}

inline HttpAnswer http_answer_of(const std::string& written) {
	HttpAnswer answer;
	HttpResponse response = parse_http_response(written);
	if (response.status == ParseStatus::complete) {
		answer.status = response.code;
		answer.body = response.body;
		for (const HttpHeader& header : response.headers) {
			if (header.name == "content-type") {
				answer.content_type = header.value;
			} else if (header.name == "set-cookie") {
				answer.cookie = header.value;
			} else if (header.name == "location") {
				answer.location = header.value;
			}
		}
	}
	return answer;
}

// The bytes of one request on a connection of its own, handed across in pieces cut at seeded points, and
// the bytes the hub wrote back. Empty when it wrote none in ten minutes.
inline Future<std::string> exchange_http_bytes(MapHub* hub, std::string bytes) {
	PipeConnection connection(hub, "http", SessionOptions());
	FutureStream<std::string> writes = connection.writes.getFuture();
	size_t offset = 0;
	while (offset < bytes.size()) {
		size_t piece = static_cast<size_t>(deterministicRandom()->randomInt(1, 40));
		connection.deliver(bytes.substr(offset, piece));
		offset += piece;
	}
	std::string written;
	Future<Void> deadline = delay(600.0);
	co_await Choose()
	    .When(writes, [&written](std::string const& answer) { written = answer; })
	    .When(deadline, [](Void const&) {})
	    .run();
	// Go on from the event loop, not from inside the actor that answered.
	co_await delay(0);
	co_return written;
}

inline Future<HttpAnswer> ask_http(MapHub* hub,
                                   std::string method,
                                   std::string target,
                                   std::vector<HttpHeader> headers,
                                   std::string body) {
	std::string written = co_await exchange_http_bytes(hub, http_request_bytes(method, target, headers, body));
	co_return http_answer_of(written);
}

inline std::vector<HttpHeader> json_headers() {
	return { HttpHeader{ "Content-Type", "application/json" } };
}

inline std::vector<HttpHeader> bearer(const std::string& token) {
	return { HttpHeader{ "Authorization", "Bearer " + token }, HttpHeader{ "Content-Type", "application/json" } };
}

// The string at `path` of a JSON text, or empty.
inline std::string json_string_at(const std::string& text, std::vector<std::string> path) {
	rapidjson::Document document;
	document.Parse<JAVASCRIPT_PARSE>(text.data(), text.size());
	if (document.HasParseError()) {
		return std::string();
	}
	const rapidjson::Value* value = &document;
	for (const std::string& name : path) {
		if (!value->IsObject() || !value->HasMember(name.c_str())) {
			return std::string();
		}
		value = &(*value)[name.c_str()];
	}
	return value->IsString() ? std::string(value->GetString(), value->GetStringLength()) : std::string();
}

inline int64_t json_integer_at(const std::string& text, const std::string& name) {
	rapidjson::Document document;
	document.Parse<JAVASCRIPT_PARSE>(text.data(), text.size());
	int64_t integer = -1;
	if (document.HasParseError() || !document.IsObject() || !document.HasMember(name.c_str()) ||
	    !document[name.c_str()].IsNumber() || !js_safe_integer(document[name.c_str()].GetDouble(), integer)) {
		return -1;
	}
	return integer;
}

inline std::string sign_in_body(const std::string& field, const std::string& name, const std::string& password) {
	JsonObjectText user;
	user.string(field, name);
	user.string("password", password);
	JsonObjectText body;
	body.json("user", user.done());
	return body.done();
}

inline Future<std::string> sign_in(MapHub* hub, std::string username, std::string password) {
	HttpAnswer answer =
	    co_await ask_http(hub, "POST", "/api/v1/session", json_headers(), sign_in_body("username", username, password));
	co_return answer.status == 200 ? json_string_at(answer.body, { "data", "access_token" }) : std::string();
}

// Every row of the accounts but the counts of password attempts, which a refused sign-in is meant to raise.
inline Future<KeyValues> account_rows(Database database, std::string prefix) {
	KeyValues rows = co_await read_map_keys(database, prefix, netphys::releng::encodeTuple({ "account" }));
	const std::string attempts = account_password_attempt_prefix();
	KeyValues kept;
	for (std::pair<std::string, std::string>& row : rows) {
		if (row.first.rfind(attempts, 0) != 0) {
			kept.push_back(std::move(row));
		}
	}
	co_return kept;
}

inline Future<std::string> poll_device(MapHub* hub, std::string device_code, HttpAnswer* whole) {
	JsonObjectText body;
	body.string("grant_type", DEVICE_GRANT_TYPE);
	body.string("device_code", device_code);
	HttpAnswer answer = co_await ask_http(hub, "POST", "/api/v1/device/token", json_headers(), body.done());
	if (whole != nullptr) {
		*whole = answer;
	}
	if (answer.status == 200) {
		co_return std::string("ok");
	}
	co_return answer.status == 400 ? json_string_at(answer.body, { "error" }) : std::string("no answer");
}

struct DeviceCodes {
	std::string device_code;
	std::string user_code;
	std::string body;
	double made = 0; // the clock when the answer was in hand: the grant is no younger
};

inline Future<DeviceCodes> start_device(MapHub* hub, std::string client) {
	JsonObjectText body;
	body.string("client_id", client);
	HttpAnswer answer = co_await ask_http(hub, "POST", "/api/v1/device/code", json_headers(), body.done());
	DeviceCodes codes;
	codes.body = answer.body;
	codes.device_code = json_string_at(answer.body, { "device_code" });
	codes.user_code = json_string_at(answer.body, { "user_code" });
	codes.made = now();
	co_return codes;
}

inline Future<int> decide_device(MapHub* hub, std::string path, std::string token, std::string user_code) {
	JsonObjectText body;
	body.string("user_code", user_code);
	HttpAnswer answer = co_await ask_http(hub, "POST", "/api/v1/device/" + path, bearer(token), body.done());
	co_return answer.status;
}

inline void set_up_accounts_hub(MapHub* hub,
                                Database database,
                                const std::string& prefix,
                                const std::vector<uint8_t>* guest,
                                const std::string& plant) {
	hub->database = database;
	hub->prefix = prefix;
	hub->guest = *guest;
	hub->admin_key = GATE_ADMIN_KEY;
	hub->plant = plant;
	hub->accounts.enabled = true;
	hub->accounts.set_public_base("https://map.test/");
	hub->accounts.password_iterations = 3000;
}

inline std::string hex_of_key(const std::string& key) {
	return encode_hex(key);
}

inline Future<Void> run_accounts_suite(Database database,
                                       const std::vector<uint8_t>* guest,
                                       std::string plant,
                                       GateReport* report) {
	const std::string prefix = "accounts/";
	const std::string invalid_credentials = "{\"message\":\"Invalid credentials\",\"code\":\"unauthorized\"}";
	const std::string not_found = "{\"message\":\"Not Found\",\"code\":\"not_found\"}";
	co_await seed_map(database, prefix, guest, "{}");
	co_await put_map_rows(
	    database,
	    prefix,
	    { MapRow{ netphys::releng::encodeTuple({ "msf", "file", "/hello.txt" }), "text/plain\nhello" },
	      MapRow{ netphys::releng::encodeTuple({ "msf", "file", "/api/v1/held" }), "text/plain\nheld" } });

	// ---- the password's key: the slices against the library's one call, and RFC 7914's vectors -------------
	{
		std::string first = co_await derive_password_key("passwd", "salt", 1);
		report->check_text("PBKDF2-HMAC-SHA256 of RFC 7914's first vector",
		                   hex_of_key(first),
		                   "55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc");
		std::string second = co_await derive_password_key("Password", "NaCl", 80000);
		report->check_text("and of its second, eighty thousand iterations in slices",
		                   hex_of_key(second),
		                   "4ddcd8f60b98be21830cee5ef22701f9641a4418d04c0414aeff08876b34ab56");
		std::string long_key(100, 'k');
		std::string sliced = co_await derive_password_key(long_key, "a salt of some length", 2500);
		unsigned char whole[32];
		PKCS5_PBKDF2_HMAC(long_key.data(),
		                  static_cast<int>(long_key.size()),
		                  reinterpret_cast<const unsigned char*>("a salt of some length"),
		                  21,
		                  2500,
		                  EVP_sha256(),
		                  sizeof(whole),
		                  whole);
		report->check_text("a key longer than a block, against the library's one call",
		                   hex_of_key(sliced),
		                   encode_hex(std::string_view(reinterpret_cast<const char*>(whole), sizeof(whole))));
	}

	// ---- the router: off, every path is a file; on, the routes are served and the files are as before ------
	{
		MapHub off;
		off.database = database;
		off.prefix = prefix;
		off.guest = *guest;
		HttpAnswer file = co_await ask_http(&off, "GET", "/hello.txt", {}, "");
		report->check("with accounts off, a file is served", file.status == 200 && file.body == "hello");
		HttpAnswer held = co_await ask_http(&off, "GET", "/api/v1/held", {}, "");
		report->check("and a path under /api/v1 is a file like any other", held.status == 200 && held.body == "held");
		HttpAnswer post = co_await ask_http(&off, "POST", "/api/v1/session", json_headers(), "{}");
		report->check("and a POST is refused as it always was", post.status == 405);
	}
	std::unique_ptr<MapHub> hub = std::make_unique<MapHub>();
	set_up_accounts_hub(hub.get(), database, prefix, guest, plant);
	{
		HttpAnswer file = co_await ask_http(hub.get(), "GET", "/hello.txt", {}, "");
		report->check("with accounts on, a file is served the same",
		              file.status == 200 && file.body == "hello" && file.content_type == "text/plain");
		HttpAnswer post = co_await ask_http(hub.get(), "POST", "/hello.txt", {}, "");
		report->check("and a POST to a file is refused the same", post.status == 405);
		HttpAnswer missing = co_await ask_http(hub.get(), "GET", "/api/v1/profilx", {}, "");
		report->check("a path no route has is 404", missing.status == 404);
		report->check_text("with the refusal's body", missing.body, not_found);
		HttpAnswer wrong_method = co_await ask_http(hub.get(), "PUT", "/api/v1/session", {}, "");
		report->check("a route's wrong method is 404 too", wrong_method.status == 404);
		HttpAnswer escaped = co_await ask_http(hub.get(), "GET", "/api/v1/%zz", {}, "");
		report->check("a malformed escape in the path is 400", escaped.status == 400);
		HttpAnswer preflight = co_await ask_http(hub.get(), "OPTIONS", "/api/v1/session", {}, "");
		report->check("a preflight is answered", preflight.status == 204);
		HttpAnswer page = co_await ask_http(hub.get(), "GET", "/device?user_code=BCDF-GHJK", {}, "");
		report->check("the device page is served",
		              page.status == 200 && page.content_type == "text/html; charset=utf-8" &&
		                  page.body.find("/device/approve") != std::string::npos);
	}

	// ---- two accounts, made as an operator makes them -------------------------------------------------------
	AccountSeed person;
	person.username = "regularuser";
	person.email = "User@Example.com";
	person.display_name = "Regular User";
	person.password = "correct horse";
	person.iterations = 3000;
	AccountSeed administrator;
	administrator.username = "adminuser";
	administrator.email = "admin@example.com";
	administrator.password = "battery staple";
	administrator.is_admin = true;
	administrator.iterations = 3000;
	bool made = co_await seed_account(database, prefix, person);
	bool made_administrator = co_await seed_account(database, prefix, administrator);
	bool made_again = co_await seed_account(database, prefix, person);
	report->check("an account is made once", made && made_administrator && !made_again);

	// ---- a session ------------------------------------------------------------------------------------------
	HttpAnswer signed_in = co_await ask_http(
	    hub.get(), "POST", "/api/v1/session", json_headers(), sign_in_body("username", "regularuser", "correct horse"));
	const std::string token = json_string_at(signed_in.body, { "data", "access_token" });
	const std::string account_identifier = json_string_at(signed_in.body, { "data", "user", "id" });
	report->check("the right password signs in", signed_in.status == 200 && token.size() == 58);
	report->check("the renewal token is the access token",
	              json_string_at(signed_in.body, { "data", "renewal_token" }) == token);
	report->check("the answer names the account",
	              json_string_at(signed_in.body, { "data", "user", "username" }) == "regularuser" &&
	                  json_string_at(signed_in.body, { "data", "user", "email" }) == "user@example.com" &&
	                  json_string_at(signed_in.body, { "data", "user", "display_name" }) == "Regular User");
	report->check_text("the cookie is the token, for a week of seconds",
	                   signed_in.cookie,
	                   "session=" + token + "; Path=/; Max-Age=604800; HttpOnly; SameSite=Lax; Secure");
	{
		KeyValues rows = co_await account_rows(database, prefix);
		bool token_kept = false;
		bool password_kept = false;
		for (const std::pair<std::string, std::string>& row : rows) {
			token_kept =
			    token_kept || row.first.find(token) != std::string::npos || row.second.find(token) != std::string::npos;
			password_kept = password_kept || row.second.find("correct horse") != std::string::npos;
		}
		report->check("no row holds the token or the password", !rows.empty() && !token_kept && !password_kept);
	}
	HttpAnswer form = co_await ask_http(hub.get(),
	                                    "POST",
	                                    "/api/v1/session",
	                                    { HttpHeader{ "Content-Type", "application/x-www-form-urlencoded" } },
	                                    "user%5Bemail%5D=USER%40example.com&user[password]=correct+horse");
	report->check("a form signs in as JSON does, by e-mail in any case",
	              form.status == 200 && json_string_at(form.body, { "data", "user", "id" }) == account_identifier);
	HttpAnswer either = co_await ask_http(hub.get(),
	                                      "POST",
	                                      "/api/v1/session",
	                                      json_headers(),
	                                      sign_in_body("username_or_email", "user@example.com", "correct horse"));
	report->check("and so does a name or an e-mail", either.status == 200);

	HttpAnswer read = co_await ask_http(hub.get(), "GET", "/api/v1/session", bearer(token), "");
	int64_t expires_in = json_integer_at(read.body, "expires_in");
	report->check("the session reads", read.status == 200 && json_string_at(read.body, { "token_type" }) == "Bearer");
	report->check("and has at most a week left, in milliseconds", expires_in > 0 && expires_in <= 604800000);
	report->check("and names its account and token",
	              json_string_at(read.body, { "user", "username" }) == "regularuser" &&
	                  json_string_at(read.body, { "access_token" }) == token);
	HttpAnswer bare =
	    co_await ask_http(hub.get(), "GET", "/api/v1/session", { HttpHeader{ "Authorization", token } }, "");
	HttpAnswer by_cookie =
	    co_await ask_http(hub.get(), "GET", "/api/v1/session", { HttpHeader{ "Cookie", "a=b; session=" + token } }, "");
	report->check("the token is read bare and from the cookie too", bare.status == 200 && by_cookie.status == 200);

	// ---- refusals, and that a refusal commits nothing -------------------------------------------------------
	{
		KeyValues before = co_await account_rows(database, prefix);
		HttpAnswer wrong = co_await ask_http(hub.get(),
		                                     "POST",
		                                     "/api/v1/session",
		                                     json_headers(),
		                                     sign_in_body("username", "regularuser", "wrong horse"));
		report->check("a wrong password is 401", wrong.status == 401);
		report->check_text("with exactly the old service's body", wrong.body, invalid_credentials);
		HttpAnswer nobody = co_await ask_http(
		    hub.get(), "POST", "/api/v1/session", json_headers(), sign_in_body("username", "nobody", "correct horse"));
		report->check("a name nobody has is refused the same",
		              nobody.status == 401 && nobody.body == invalid_credentials);
		HttpAnswer no_user =
		    co_await ask_http(hub.get(), "POST", "/api/v1/session", json_headers(), "{\"username\":1}");
		report->check_text("no user object is a bad request",
		                   std::to_string(no_user.status) + " " + no_user.body,
		                   "400 {\"message\":\"Bad Request\",\"code\":\"bad_request\"}");
		HttpAnswer not_json = co_await ask_http(hub.get(), "POST", "/api/v1/session", json_headers(), "{\"user\":");
		report->check("and so is a body that is not JSON", not_json.status == 400);
		const std::string forged = encode_base64(std::string(32, 'f'), true, false);
		HttpAnswer forged_header = co_await ask_http(hub.get(), "GET", "/api/v1/session", bearer(forged), "");
		report->control("a forged token in the header",
		                forged_header.status == 403 && forged_header.body == "Unauthorized 403" &&
		                    forged_header.content_type == "text/plain; charset=utf-8");
		HttpAnswer forged_cookie =
		    co_await ask_http(hub.get(), "GET", "/api/v1/session", { HttpHeader{ "Cookie", "session=" + forged } }, "");
		report->control("a forged token in the cookie",
		                forged_cookie.status == 401 && forged_cookie.body == invalid_credentials);
		HttpAnswer none = co_await ask_http(hub.get(), "GET", "/api/v1/session", {}, "");
		report->control("no token at all", none.status == 401 && none.body == invalid_credentials);
		HttpAnswer forged_renew = co_await ask_http(hub.get(), "POST", "/api/v1/session/renew", bearer(forged), "");
		report->check_text("a forged token does not renew, in that route's own shape",
		                   std::to_string(forged_renew.status) + " " + forged_renew.body,
		                   "401 {\"error\":{\"status\":401,\"message\":\"Invalid token\"}}");
		HttpAnswer forged_delete = co_await ask_http(hub.get(), "DELETE", "/api/v1/session", bearer(forged), "");
		report->control("a forged token ends nothing", forged_delete.status == 403);
		JsonObjectText approve;
		approve.string("user_code", "BCDFGHJK");
		HttpAnswer forged_approve =
		    co_await ask_http(hub.get(), "POST", "/api/v1/device/approve", bearer(forged), approve.done());
		report->control("a forged token approves nothing", forged_approve.status == 403);
		KeyValues after = co_await account_rows(database, prefix);
		report->check("and none of those refusals changed a row", before == after);
	}

	// ---- the Socket.IO login, with the key and with a session's token ---------------------------------------
	{
		const std::string open = expected_open_data("Stool");
		const std::string administrator_token = co_await sign_in(hub.get(), "adminuser", "battery staple");
		SessionOptions options;
		PipeConnection person_connection(hub.get(), "person", options);
		PipeConnection administrator_connection(hub.get(), "administrator", options);
		PipeConnection key_connection(hub.get(), "key", options);
		PipeClient person_client(&person_connection);
		PipeClient administrator_client(&administrator_connection);
		PipeClient key_client(&key_connection);
		bool up = co_await connect_pipe_client(&person_client);
		bool administrator_up = co_await connect_pipe_client(&administrator_client);
		bool key_up = co_await connect_pipe_client(&key_client);
		report->check("three clients connect", up && administrator_up && key_up);
		if (up && administrator_up && key_up) {
			std::string answer =
			    co_await ask_over_pipe(&person_client, "login", "{\"acToken64U_RP1\":\"no such token\"}");
			report->control("a text that is no token logs nobody in", answer == "{\"nResult\":-1}");
			answer = co_await ask_over_pipe(&person_client, "RMRoot:rmpobject_open", open);
			report->check_text(
			    "so an open is refused as nobody's", answer, expected_error(1, "twRPersonaIx is invalid"));
			answer = co_await ask_over_pipe(&person_client, "login", "{\"acToken64U_RP1\":\"" + token + "\"}");
			report->check_text(
			    "a session's token logs in", answer, "{\"nResult\":0,\"sSessionToken\":\"" + token + "\"}");
			answer = co_await ask_over_pipe(&person_client, "RMRoot:rmpobject_open", open);
			report->check("and the session is the account's persona, which has no right to write",
			              answer.find("\"dwError\":4") != std::string::npos);
			answer = co_await ask_over_pipe(
			    &administrator_client, "login", "{\"acToken64U_RP1\":\"" + administrator_token + "\"}");
			report->check("an administrator's token logs in", answer.rfind("{\"nResult\":0,", 0) == 0);
			answer = co_await ask_over_pipe(&administrator_client, "RMRoot:rmpobject_open", open);
			report->check_text(
			    "and its persona may write", answer, "{\"nResult\":0,\"aResultSet\":[[{\"twRMPObjectIx\":1}]]}");
			answer = co_await ask_over_pipe(
			    &key_client, "login", std::string("{\"acToken64U_RP1\":\"") + GATE_ADMIN_KEY + "\"}");
			report->check_text("the host's key logs in as it always did",
			                   answer,
			                   std::string("{\"nResult\":0,\"sSessionToken\":\"") + GATE_ADMIN_KEY + "\"}");
			answer = co_await ask_over_pipe(&key_client, "RMRoot:rmpobject_open", open);
			report->check_text("and writes", answer, "{\"nResult\":0,\"aResultSet\":[[{\"twRMPObjectIx\":2}]]}");
			answer = co_await ask_over_pipe(&person_client, "logout", "{}");
			answer = co_await ask_over_pipe(&person_client, "RMRoot:rmpobject_open", open);
			report->check_text(
			    "after logout the session is nobody again", answer, expected_error(1, "twRPersonaIx is invalid"));
		}
	}

	// ---- a grant left to run out, while the rest goes on ----------------------------------------------------
	DeviceCodes aging = co_await start_device(hub.get(), "headset");

	// ---- renewal, and the end of a session ------------------------------------------------------------------
	{
		HttpAnswer renewed = co_await ask_http(hub.get(), "POST", "/api/v1/session/renew", bearer(token), "");
		const std::string successor = json_string_at(renewed.body, { "data", "access_token" });
		double renewed_at = now();
		report->check("a renewal gives another token",
		              renewed.status == 200 && successor.size() == 58 && successor != token &&
		                  json_string_at(renewed.body, { "data", "renewal_token" }) == successor);
		HttpAnswer old_read = co_await ask_http(hub.get(), "GET", "/api/v1/session", bearer(token), "");
		int64_t old_left = json_integer_at(old_read.body, "expires_in");
		// A request that took the whole minute left nothing to read: that is no defect.
		report->check("the old token reads for a minute more, and no longer",
		              now() - renewed_at >= 60.0 || (old_read.status == 200 && old_left > 0 && old_left <= 60000));
		HttpAnswer new_read = co_await ask_http(hub.get(), "GET", "/api/v1/session", bearer(successor), "");
		report->check("the new token reads, with its week", json_integer_at(new_read.body, "expires_in") > 600000000);
		co_await delay(61.0);
		old_read = co_await ask_http(hub.get(), "GET", "/api/v1/session", bearer(token), "");
		report->check("after the minute, by the simulator's clock, the old token is nobody's", old_read.status == 403);
		std::string answer;
		{
			PipeConnection connection(hub.get(), "expired", SessionOptions());
			PipeClient client(&connection);
			bool up = co_await connect_pipe_client(&client);
			if (up) {
				std::string login = co_await ask_over_pipe(&client, "login", "{\"acToken64U_RP1\":\"" + token + "\"}");
				answer = std::move(login);
			}
		}
		report->control("a token that ran out logs nobody in", answer == "{\"nResult\":-1}");

		HttpAnswer ended = co_await ask_http(hub.get(), "DELETE", "/api/v1/session", bearer(successor), "");
		report->check_text("signing out answers as the old service did",
		                   std::to_string(ended.status) + " " + ended.body,
		                   "200 {\"data\":{}}");
		report->check("and clears the cookie", ended.cookie.rfind("session=; Path=/; Max-Age=0;", 0) == 0);
		new_read = co_await ask_http(hub.get(), "GET", "/api/v1/session", bearer(successor), "");
		report->check("after signing out, the token no longer reads", new_read.status == 403);
	}

	// ---- an account that is locked --------------------------------------------------------------------------
	{
		AccountSeed locked;
		locked.username = "lockeduser";
		locked.email = "locked@example.com";
		locked.password = "open sesame";
		locked.iterations = 3000;
		co_await seed_account(database, prefix, locked);
		HttpAnswer first = co_await ask_http(hub.get(),
		                                     "POST",
		                                     "/api/v1/session",
		                                     json_headers(),
		                                     sign_in_body("username", "lockeduser", "open sesame"));
		const std::string identifier = json_string_at(first.body, { "data", "user", "id" });
		KeyValues rows = co_await read_map_keys(database, prefix, account_row_key(identifier));
		AccountRow row;
		if (rows.size() == 1 && decode_account_row(rows[0].second, row)) {
			row.locked_at = account_clock();
			co_await put_map_rows(database, prefix, { MapRow{ rows[0].first, encode_account_row(row) } });
		}
		HttpAnswer refused = co_await ask_http(hub.get(),
		                                       "POST",
		                                       "/api/v1/session",
		                                       json_headers(),
		                                       sign_in_body("username", "lockeduser", "open sesame"));
		report->check_text("a locked account does not sign in",
		                   std::to_string(refused.status) + " " + refused.body,
		                   "423 {\"message\":\"Account unavailable\",\"code\":\"locked\"}");
	}

	// ---- the device grant -----------------------------------------------------------------------------------
	const std::string approver = co_await sign_in(hub.get(), "regularuser", "correct horse");
	report->check("the person who approves is signed in", !approver.empty());
	{
		DeviceCodes codes = co_await start_device(hub.get(), "headset");
		bool letters = codes.user_code.size() == 9 && codes.user_code[4] == '-';
		for (size_t index = 0; letters && index < codes.user_code.size(); index++) {
			letters = index == 4 ||
			          std::string_view("BCDFGHJKLMNPQRSTVWXZ").find(codes.user_code[index]) != std::string_view::npos;
		}
		report->check("a device is given a code of 43 characters and a user code of eight consonants",
		              codes.device_code.size() == 43 && letters);
		report->check("ten minutes, and five seconds between polls",
		              json_integer_at(codes.body, "expires_in") == 600 && json_integer_at(codes.body, "interval") == 5);
		report->check_text("and where to go, built from the host's one address",
		                   json_string_at(codes.body, { "verification_uri_complete" }),
		                   "https://map.test/device?user_code=" + codes.user_code);
		{
			KeyValues rows = co_await account_rows(database, prefix);
			bool kept = false;
			for (const std::pair<std::string, std::string>& row : rows) {
				kept = kept || row.first.find(codes.device_code) != std::string::npos ||
				       row.second.find(codes.device_code) != std::string::npos;
			}
			report->check("no row holds the device code", !kept);
		}
		HttpAnswer no_client = co_await ask_http(hub.get(), "POST", "/api/v1/device/code", json_headers(), "{}");
		report->check_text("a start with no client is refused",
		                   std::to_string(no_client.status) + " " + no_client.body,
		                   "400 {\"message\":\"A client_id is required\",\"code\":\"bad_request\"}");

		// The refusals a poll can have before the grant is looked at, and with it.
		HttpAnswer wrong_type = co_await ask_http(hub.get(),
		                                          "POST",
		                                          "/api/v1/device/token",
		                                          json_headers(),
		                                          "{\"grant_type\":\"password\",\"device_code\":\"x\"}");
		report->check_text("another grant type",
		                   std::to_string(wrong_type.status) + " " + wrong_type.body,
		                   "400 {\"error\":\"unsupported_grant_type\"}");
		HttpAnswer no_code = co_await ask_http(hub.get(),
		                                       "POST",
		                                       "/api/v1/device/token",
		                                       json_headers(),
		                                       std::string("{\"grant_type\":\"") + DEVICE_GRANT_TYPE + "\"}");
		report->check_text("no device code", no_code.body, "{\"error\":\"invalid_request\"}");
		std::string unknown = co_await poll_device(hub.get(), "not-a-device-code", nullptr);
		report->check_text("a device code nobody was given", unknown, "invalid_grant");
		JsonObjectText other_client;
		other_client.string("grant_type", DEVICE_GRANT_TYPE);
		other_client.string("device_code", codes.device_code);
		other_client.string("client_id", "another");
		HttpAnswer wrong_client =
		    co_await ask_http(hub.get(), "POST", "/api/v1/device/token", json_headers(), other_client.done());
		report->check_text("another client's name", wrong_client.body, "{\"error\":\"invalid_client\"}");

		// A device that polls too soon is told to slow down, and its interval grows for good.
		int slowed = 0;
		std::string last;
		for (int attempt = 0; attempt < 8 && slowed == 0; attempt++) {
			std::string first = co_await poll_device(hub.get(), codes.device_code, nullptr);
			std::string second = co_await poll_device(hub.get(), codes.device_code, nullptr);
			slowed += first == "slow_down" ? 1 : 0;
			slowed += second == "slow_down" ? 1 : 0;
			last = second;
			if (slowed == 0) {
				co_await delay(6.0);
			}
		}
		report->check_text("a second poll on the heels of the first is told to slow down", last, "slow_down");
		{
			KeyValues rows =
			    co_await read_map_keys(database, prefix, account_device_key(account_token_digest(codes.device_code)));
			DeviceGrantMachine grant;
			if (rows.size() == 1) {
				decode_device_row(rows[0].second, grant);
			}
			report->check("and the interval grew by five seconds for each", grant.interval_seconds == 5 + 5 * slowed);
		}
		co_await delay(5.0 + 5.0 * slowed + 1.0);
		std::string waited = co_await poll_device(hub.get(), codes.device_code, nullptr);
		report->check_text("a poll that waited the interval is told to go on waiting", waited, "authorization_pending");

		// The person: looks the code up as typed, approves it once.
		HttpAnswer unsigned_look =
		    co_await ask_http(hub.get(), "GET", "/api/v1/device?user_code=" + codes.user_code, {}, "");
		report->control("a look by nobody", unsigned_look.status == 401);
		std::string typed = to_lowercase(codes.user_code.substr(0, 4) + codes.user_code.substr(5));
		HttpAnswer look =
		    co_await ask_http(hub.get(), "GET", "/api/v1/device?user_code=" + typed, bearer(approver), "");
		report->check("the code is found in lower case and without its dash",
		              look.status == 200 && json_string_at(look.body, { "data", "client_id" }) == "headset");
		int approved = co_await decide_device(hub.get(), "approve", approver, codes.user_code);
		report->check("the person approves", approved == 200);
		int approved_again = co_await decide_device(hub.get(), "approve", approver, codes.user_code);
		int denied_after = co_await decide_device(hub.get(), "deny", approver, codes.user_code);
		report->control("a code is not approved twice, nor denied once approved",
		                approved_again == 404 && denied_after == 404);

		// The hub goes away with the grant approved and not yet redeemed. Another takes its place.
		hub.reset();
		hub = std::make_unique<MapHub>();
		set_up_accounts_hub(hub.get(), database, prefix, guest, plant);
		co_await delay(5.0 + 5.0 * slowed + 1.0);
		HttpAnswer redeemed;
		std::string outcome = co_await poll_device(hub.get(), codes.device_code, &redeemed);
		const std::string device_token = json_string_at(redeemed.body, { "data", "access_token" });
		report->check_text("after the hub is replaced, the next poll is the device's session", outcome, "ok");
		report->check("which is the approver's account",
		              json_string_at(redeemed.body, { "data", "user", "id" }) == account_identifier);
		HttpAnswer device_read = co_await ask_http(hub.get(), "GET", "/api/v1/session", bearer(device_token), "");
		report->check("and reads like any other session", device_read.status == 200);
		co_await delay(5.0 + 5.0 * slowed + 1.0);
		std::string again = co_await poll_device(hub.get(), codes.device_code, nullptr);
		report->check_text("a device code redeems once", again, "invalid_grant");
	}
	{
		// Denied: told so once, and then the code is spent.
		DeviceCodes codes = co_await start_device(hub.get(), "console");
		int denied = co_await decide_device(hub.get(), "deny", approver, codes.user_code);
		std::string told = co_await poll_device(hub.get(), codes.device_code, nullptr);
		co_await delay(6.0);
		std::string spent = co_await poll_device(hub.get(), codes.device_code, nullptr);
		report->check("a denied device is told so, and then its code is spent",
		              denied == 200 && told == "access_denied" && spent == "invalid_grant");
	}
	{
		// The hub goes away in the middle of an approval. Whether or not the approval landed, the grant is
		// redeemed once: by going on from where it was, or by approving again.
		DeviceCodes codes = co_await start_device(hub.get(), "headset");
		KeyValues before = co_await read_map_keys(database, prefix, account_session_index_prefix(account_identifier));
		{
			JsonObjectText body;
			body.string("user_code", codes.user_code);
			Future<HttpAnswer> cut =
			    ask_http(hub.get(), "POST", "/api/v1/device/approve", bearer(approver), body.done());
			co_await delay(deterministicRandom()->random01() * 0.02);
			cut.cancel();
			hub.reset();
		}
		hub = std::make_unique<MapHub>();
		set_up_accounts_hub(hub.get(), database, prefix, guest, plant);
		co_await delay(10.0);
		int resumed = co_await decide_device(hub.get(), "approve", approver, codes.user_code);
		report->check("after a hub lost mid-approval, the code is approved again or was already",
		              resumed == 200 || resumed == 404);
		std::string first = co_await poll_device(hub.get(), codes.device_code, nullptr);
		co_await delay(6.0);
		std::string second = co_await poll_device(hub.get(), codes.device_code, nullptr);
		KeyValues after = co_await read_map_keys(database, prefix, account_session_index_prefix(account_identifier));
		report->check_text("and it is redeemed", first, "ok");
		report->control("and not a second time", second == "invalid_grant");
		report->check("so the account has one session more, not two", after.size() == before.size() + 1);
	}

	// ---- the grant started long ago: it waits until its ten minutes are up, and not a second longer ---------
	{
		if (now() < aging.made + 300.0) {
			co_await delay(aging.made + 300.0 - now());
		}
		std::string halfway = co_await poll_device(hub.get(), aging.device_code, nullptr);
		report->control("a grant halfway through its time has not run out", halfway == "authorization_pending");
		co_await delay(aging.made + 601.0 - now());
		std::string late = co_await poll_device(hub.get(), aging.device_code, nullptr);
		report->check_text("after ten minutes of the simulator's clock it has", late, "expired_token");
		int too_late = co_await decide_device(hub.get(), "approve", approver, aging.user_code);
		report->check("and can no longer be approved", too_late == 404);
		// The next start clears it away.
		DeviceCodes next = co_await start_device(hub.get(), "headset");
		KeyValues rows =
		    co_await read_map_keys(database, prefix, account_device_key(account_token_digest(aging.device_code)));
		report->check("and the next grant started sweeps its rows", !next.device_code.empty() && rows.empty());
	}
	co_return;
}

} // namespace spatial_fabric

#endif

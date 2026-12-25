/*
 * scripted_provider.h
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

// An identity provider that plays a script, for the gate's `providers` suite. No real provider is asked by a
// gate, and nothing here says how one behaves beyond what this host relies on: the two calls, the names of
// their fields, a code taken once, and a verifier checked against its challenge.
//
// The person at the provider is `approve`: it reads the address a person is sent to, as their browser would,
// and gives back the address the provider then sends the browser to.
#ifndef FDBSERVER_SPATIAL_FABRIC_SUITES_SCRIPTED_PROVIDER_H
#define FDBSERVER_SPATIAL_FABRIC_SUITES_SCRIPTED_PROVIDER_H

#include "fdbserver/spatial_fabric/account_provider.h"
#include "fdbserver/spatial_fabric/account_secret.h"
#include "fdbserver/spatial_fabric/http_route.h"
#include "fdbserver/spatial_fabric/state_machine.h"

#include "flow/IRandom.h"
#include "flow/flow.h"

#include <map>
#include <memory>
#include <string>
#include <vector>

namespace spatial_fabric {

struct ScriptedGrant {
	std::string person; // the answer to who they are, JSON
	std::string callback;
	std::string challenge;
};

struct ScriptedProvider {
	IdentityProvider described;
	std::map<std::string, ScriptedGrant> codes; // given to a browser and not yet taken
	std::map<std::string, std::string> tokens; // a token, and whose answer it reads
	std::vector<std::string> secrets; // every code and token it ever gave: none may be found in a row
	bool silent = false; // takes requests and answers none
	bool failing = false; // answers every request with a 500
	int asked = 0;

	explicit ScriptedProvider(IdentityProvider provider) : described(std::move(provider)) {
		described.token_origin = origin_of("token." + described.name + ".test");
		described.person_origin = origin_of("person." + described.name + ".test");
	}
	ScriptedProvider(const ScriptedProvider&) = delete;

	// Where the browser is sent after the person says yes. Empty when the address is not one this provider takes.
	std::string approve(const std::string& address, const std::string& person) {
		std::vector<FormField> fields;
		const size_t question = address.find('?');
		if (address.rfind(described.authorize_url + "?", 0) != 0 ||
		    !parse_form(std::string_view(address).substr(question + 1), fields)) {
			return std::string();
		}
		std::map<std::string, std::string> given;
		for (const FormField& field : fields) {
			given[field.name] = field.value;
		}
		if (given["response_type"] != "code" || given["client_id"] != described.client_id ||
		    given["scope"] != described.scope || given["code_challenge_method"] != "S256" || given["state"].empty()) {
			return std::string();
		}
		const std::string code = account_random_token();
		secrets.push_back(code);
		codes[code] = ScriptedGrant{ person, given["redirect_uri"], given["code_challenge"] };
		return given["redirect_uri"] + "?code=" + percent_encode(code) + "&state=" + percent_encode(given["state"]);
	}

	std::string answer(const HttpRequest& request) {
		asked++;
		if (failing) {
			return respond(500, "{\"message\":\"scripted failure\"}");
		}
		for (const HttpHeader& expected : described.headers) {
			const std::string* sent = find_header(request, to_lowercase(expected.name));
			if (sent == nullptr || *sent != expected.value) {
				return respond(400, "{\"error\":\"a header is missing\"}");
			}
		}
		if (request.method == "POST" && request.path == described.token_path) {
			rapidjson::Document given;
			std::string code;
			std::string client;
			std::string secret;
			std::string callback;
			std::string verifier;
			if (!request_parameters(request, given) || !parameter_text(given, "code", code) ||
			    !parameter_text(given, "client_id", client) || !parameter_text(given, "client_secret", secret) ||
			    !parameter_text(given, "redirect_uri", callback) || !parameter_text(given, "code_verifier", verifier)) {
				return respond(400, "{\"error\":\"invalid_request\"}");
			}
			std::map<std::string, ScriptedGrant>::iterator grant = codes.find(code);
			if (grant == codes.end() || client != described.client_id || secret != described.client_secret ||
			    callback != grant->second.callback || account_code_challenge(verifier) != grant->second.challenge) {
				return respond(400, "{\"error\":\"invalid_grant\"}");
			}
			const std::string token = account_random_token();
			secrets.push_back(token);
			tokens[token] = grant->second.person;
			codes.erase(grant);
			JsonObjectText body;
			body.string("access_token", token);
			body.string("token_type", "bearer");
			body.string("scope", described.scope);
			return respond(200, body.done());
		}
		if (request.method == "GET" && request.path == described.person_path) {
			const std::string* sent = find_header(request, "authorization");
			std::map<std::string, std::string>::const_iterator token =
			    sent != nullptr && sent->rfind("Bearer ", 0) == 0 ? tokens.find(sent->substr(7)) : tokens.end();
			return token == tokens.end() ? respond(401, "{\"message\":\"Bad credentials\"}")
			                             : respond(200, token->second);
		}
		return respond(404, "{}");
	}

private:
	// As a length or in chunks, as the seed has it: a real one does either.
	static std::string respond(int status, const std::string& body) {
		if (deterministicRandom()->coinflip()) {
			return format_http_response(
			    status, http_reason(status), { HttpHeader{ "Content-Type", "application/json" } }, body);
		}
		std::string text = "HTTP/1.1 " + std::to_string(status) + " " + http_reason(status) +
		                   "\r\nContent-Type: application/json\r\nTransfer-Encoding: chunked\r\n\r\n";
		size_t offset = 0;
		while (offset < body.size()) {
			const std::string piece = body.substr(offset, static_cast<size_t>(deterministicRandom()->randomInt(1, 40)));
			char length[16];
			std::snprintf(length, sizeof(length), "%zx", piece.size());
			text += std::string(length) + "\r\n" + piece + "\r\n";
			offset += piece.size();
		}
		return text + "0\r\n\r\n";
	}

	// One connection. What arrives waits in its mailbox, and the answer goes back a little later.
	struct Link final : ByteLink {
		PromiseStream<std::string> arrived;
		Future<Void> actor;

		Link(ScriptedProvider* provider, Address<std::string> to_host) {
			actor = run(provider, arrived.getFuture(), std::move(to_host));
		}
		~Link() override { actor.cancel(); }
		void write(std::string bytes) override { arrived.send(std::move(bytes)); }

		static Future<Void> run(ScriptedProvider* provider,
		                        FutureStream<std::string> arrived,
		                        Address<std::string> to_host) {
			std::string received;
			for (;;) {
				co_await Choose().When(arrived, [&received](std::string const& bytes) { received += bytes; }).run();
				HttpParseResult parsed = parse_http_request(received);
				if (parsed.status == ParseStatus::incomplete) {
					continue;
				}
				co_await delay(0.001 + deterministicRandom()->random01() * 0.2);
				if (provider->silent) {
					co_return;
				}
				std::string answer =
				    parsed.status == ParseStatus::complete ? provider->answer(parsed.request) : respond(400, "{}");
				size_t offset = 0;
				while (offset < answer.size()) {
					size_t piece = static_cast<size_t>(deterministicRandom()->randomInt(1, 200));
					to_host(answer.substr(offset, piece));
					offset += piece;
					co_await delay(0);
				}
				co_return;
			}
		}
	};

	std::shared_ptr<UpstreamOrigin> origin_of(std::string host) {
		std::shared_ptr<UpstreamOrigin> origin = std::make_shared<UpstreamOrigin>();
		origin->host = std::move(host);
		origin->connect = [this](Address<std::string> to_host) -> std::shared_ptr<ByteLink> {
			return std::make_shared<Link>(this, std::move(to_host));
		};
		return origin;
	}
};

inline std::string scripted_github_person(int64_t id, const std::string& login, const std::string& email) {
	JsonObjectText person;
	person.string("login", login);
	person.integer("id", id);
	if (email.empty()) {
		person.null("email");
	} else {
		person.string("email", email);
	}
	return person.done();
}

inline std::string scripted_vroid_person(const std::string& id, const std::string& name) {
	JsonObjectText user;
	user.string("id", id);
	user.string("name", name);
	JsonObjectText detail;
	detail.json("user", user.done());
	JsonObjectText data;
	data.json("user_detail", detail.done());
	JsonObjectText person;
	person.json("data", data.done());
	return person.done();
}

} // namespace spatial_fabric

#endif

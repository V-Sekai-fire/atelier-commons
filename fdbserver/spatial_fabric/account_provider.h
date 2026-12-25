/*
 * account_provider.h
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

// An identity provider as this host meets it (RFC 6749's authorisation code, with RFC 7636's verifier): the
// address a person is sent to, and the two calls that turn the code they come back with into who they are.
//
// The calls go out through the client an upstream origin is reached by (upstream_origin.h), so a role gives a
// provider a TLS connection and a gate gives it a scripted one. What a provider hands over, its access token
// above all, lives in one call here and is kept nowhere.
//
// github_provider and vroid_hub_provider hold what the two providers publish. The client's id and secret are
// the operator's, given when a host is started, and are in no file of the tree. No provider is asked unless
// the operator named it.
#ifndef FDBSERVER_SPATIAL_FABRIC_ACCOUNT_PROVIDER_H
#define FDBSERVER_SPATIAL_FABRIC_ACCOUNT_PROVIDER_H

#include "fdbserver/spatial_fabric/canonical_json.h"
#include "fdbserver/spatial_fabric/http_route.h"
#include "fdbserver/spatial_fabric/object_json.h"
#include "fdbserver/spatial_fabric/upstream_origin.h"

#include "flow/flow.h"

#include "rapidjson/document.h"

#include <memory>
#include <string>
#include <string_view>
#include <vector>

namespace spatial_fabric {

struct IdentityProvider {
	std::string name;
	bool native = false; // signed in to by a client that opens a browser, not by the browser itself
	std::string client_id;
	std::string client_secret;
	std::string authorize_url;
	std::string scope;
	std::shared_ptr<UpstreamOrigin> token_origin;
	std::string token_path;
	std::shared_ptr<UpstreamOrigin> person_origin;
	std::string person_path;
	std::vector<HttpHeader> headers; // sent with both calls
	// Where the person's answer holds what the provider calls them for good, and, if it says, a name and an
	// address. The first is never a name: a name can be given up and taken by somebody else.
	std::vector<std::string> subject_member;
	std::vector<std::string> name_member;
	std::vector<std::string> email_member;
};

inline IdentityProvider github_provider(std::string client_id, std::string client_secret) {
	IdentityProvider provider;
	provider.name = "github";
	provider.client_id = std::move(client_id);
	provider.client_secret = std::move(client_secret);
	provider.authorize_url = "https://github.com/login/oauth/authorize";
	provider.scope = "read:user";
	provider.token_path = "/login/oauth/access_token"; // of github.com
	provider.person_path = "/user"; // of api.github.com
	provider.headers = { HttpHeader{ "User-Agent", "spatial-fabric" } };
	provider.subject_member = { "id" };
	provider.name_member = { "login" };
	provider.email_member = { "email" };
	return provider;
}

inline IdentityProvider vroid_hub_provider(std::string client_id, std::string client_secret) {
	IdentityProvider provider;
	provider.name = "vroid";
	provider.native = true;
	provider.client_id = std::move(client_id);
	provider.client_secret = std::move(client_secret);
	provider.authorize_url = "https://hub.vroid.com/oauth/authorize";
	provider.scope = "default";
	provider.token_path = "/oauth/token";
	provider.person_path = "/api/account";
	provider.headers = { HttpHeader{ "X-Api-Version", "11" }, HttpHeader{ "User-Agent", "spatial-fabric" } };
	provider.subject_member = { "data", "user_detail", "user", "id" };
	provider.name_member = { "data", "user_detail", "user", "name" };
	return provider;
}

inline std::string provider_authorize_address(const IdentityProvider& provider,
                                              std::string_view callback,
                                              std::string_view state,
                                              std::string_view challenge) {
	return provider.authorize_url + "?response_type=code&client_id=" + percent_encode(provider.client_id) +
	       "&redirect_uri=" + percent_encode(callback) + "&scope=" + percent_encode(provider.scope) +
	       "&state=" + percent_encode(state) + "&code_challenge=" + percent_encode(challenge) +
	       "&code_challenge_method=S256";
}

// Who the provider says the person is.
struct ProviderPerson {
	bool found = false;
	std::string subject;
	std::string name; // may be empty
	std::string email; // may be empty
};

// The text at `path` of a JSON object. A whole number is read as its decimal text: one provider numbers people
// and another names them.
inline std::string provider_member(const rapidjson::Value& document, const std::vector<std::string>& path) {
	const rapidjson::Value* value = &document;
	for (const std::string& name : path) {
		if (!value->IsObject()) {
			return std::string();
		}
		rapidjson::Value::ConstMemberIterator member = value->FindMember(name.c_str());
		if (member == value->MemberEnd()) {
			return std::string();
		}
		value = &member->value;
	}
	int64_t integer = 0;
	if (!path.empty() && value->IsString()) {
		return std::string(value->GetString(), value->GetStringLength());
	}
	if (!path.empty() && value->IsNumber() && js_safe_integer(value->GetDouble(), integer)) {
		return std::to_string(integer);
	}
	return std::string();
}

inline std::string provider_request(const IdentityProvider& provider,
                                    const UpstreamOrigin& origin,
                                    std::string_view method,
                                    std::string_view path,
                                    std::vector<HttpHeader> headers,
                                    std::string_view body) {
	std::string text = std::string(method) + " " + std::string(path) + " HTTP/1.1\r\nHost: " + origin.host +
	                   "\r\nAccept: application/json\r\nConnection: close\r\n";
	headers.insert(headers.end(), provider.headers.begin(), provider.headers.end());
	for (const HttpHeader& header : headers) {
		text += header.name + ": " + header.value + "\r\n";
	}
	if (!body.empty()) {
		text += "Content-Type: application/x-www-form-urlencoded\r\nContent-Length: " + std::to_string(body.size()) +
		        "\r\n";
	}
	return text + "\r\n" + std::string(body);
}

// Hands the provider the code a person came back with, and asks who they are. A provider takes a code once, so
// nothing here is tried again: a call that fails, or that is not answered in time, finds nobody.
inline Future<ProviderPerson> ask_provider_for_person(IdentityProvider provider,
                                                      std::string code,
                                                      std::string callback,
                                                      std::string verifier) {
	ProviderPerson person;
	if (!provider.token_origin || !provider.person_origin) {
		co_return person;
	}
	const std::string form =
	    "grant_type=authorization_code&code=" + percent_encode(code) + "&redirect_uri=" + percent_encode(callback) +
	    "&client_id=" + percent_encode(provider.client_id) +
	    "&client_secret=" + percent_encode(provider.client_secret) + "&code_verifier=" + percent_encode(verifier);
	HttpResponse granted = co_await exchange_with_origin(
	    provider.token_origin.get(),
	    provider_request(provider, *provider.token_origin, "POST", provider.token_path, {}, form));
	rapidjson::Document document;
	document.Parse<JAVASCRIPT_PARSE>(granted.body.data(), granted.body.size());
	if (granted.code != 200 || document.HasParseError()) {
		co_return person;
	}
	const std::string token = provider_member(document, { "access_token" });
	// A line end in it would begin a header of the provider's choosing.
	if (token.empty() || token.find_first_of("\r\n") != std::string::npos) {
		co_return person;
	}
	std::vector<HttpHeader> bearer_header = { HttpHeader{ "Authorization", "Bearer " + token } };
	HttpResponse told = co_await exchange_with_origin(
	    provider.person_origin.get(),
	    provider_request(provider, *provider.person_origin, "GET", provider.person_path, bearer_header, ""));
	document.SetNull();
	document.Parse<JAVASCRIPT_PARSE>(told.body.data(), told.body.size());
	if (told.code != 200 || document.HasParseError()) {
		co_return person;
	}
	person.subject = provider_member(document, provider.subject_member);
	person.name = provider_member(document, provider.name_member);
	person.email = to_lowercase(provider_member(document, provider.email_member));
	person.found = !person.subject.empty();
	co_return person;
}

} // namespace spatial_fabric

#endif

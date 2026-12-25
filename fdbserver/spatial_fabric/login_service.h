/*
 * login_service.h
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

// Signing in through an identity provider (design/accounts.md): the routes under /api/v1/login. What each
// step decides is login_machine.h's; here its row is read, its actions are carried out in the transaction that
// read it, and the provider is asked between the two transactions of a callback.
//
// Every outcome of a sign-in is one commit: the identity, the account when one is made, the session or the
// native client's code, and the end of the sign-in itself. So two callbacks for one new identity, at two hubs,
// make one account: both read the identity's row, the cluster commits one, and the other finds it held.
#ifndef FDBSERVER_SPATIAL_FABRIC_LOGIN_SERVICE_H
#define FDBSERVER_SPATIAL_FABRIC_LOGIN_SERVICE_H

#include "fdbserver/spatial_fabric/account_provider.h"
#include "fdbserver/spatial_fabric/account_service.h"
#include "fdbserver/spatial_fabric/login_machine.h"

#include "flow/flow.h"

#include <cstdint>
#include <optional>
#include <string>
#include <utility>
#include <vector>

namespace spatial_fabric {

inline const IdentityProvider* find_provider(const AccountService* service, std::string_view name, bool native) {
	for (const IdentityProvider& provider : service->providers) {
		if (provider.name == name && provider.native == native) {
			return &provider;
		}
	}
	return nullptr;
}

inline std::string provider_callback_address(const AccountService* service, const IdentityProvider& provider) {
	return service->public_base + "/api/v1/login/" + (provider.native ? "native/" : "") + provider.name + "/callback";
}

inline HttpHeader login_cookie(const AccountService* service, std::string_view binding) {
	std::string value = "login=" + std::string(binding) +
	                    "; Path=/api/v1/login; Max-Age=" + std::to_string(binding.empty() ? 0 : LOGIN_LIFETIME / 1000) +
	                    "; HttpOnly; SameSite=Lax";
	if (service->public_base.rfind("https://", 0) == 0) {
		value += "; Secure";
	}
	return HttpHeader{ "Set-Cookie", value };
}

inline RouteResponse redirect_response(std::string address) {
	RouteResponse response;
	response.status = 302;
	response.headers.push_back(HttpHeader{ "Location", std::move(address) });
	response.headers.push_back(HttpHeader{ "Cache-Control", "no-store" });
	return response;
}

// Where a browser goes when its sign-in is over, with why if it failed. The page there is the front door's.
inline RouteResponse login_ended(const AccountService* service, std::string_view provider, std::string_view failure) {
	std::string address = service->public_base + "/login?provider=" + percent_encode(provider);
	if (!failure.empty()) {
		address += "&error=" + percent_encode(failure);
	}
	RouteResponse response = redirect_response(std::move(address));
	response.headers.push_back(login_cookie(service, ""));
	return response;
}

// Where a native client's browser goes: the client itself, listening on the person's own machine.
inline RouteResponse native_login_ended(int port, std::string_view name, std::string_view value) {
	return redirect_response("http://127.0.0.1:" + std::to_string(port) + "/?" + std::string(name) + "=" +
	                         percent_encode(value));
}

inline void write_login(MapTransaction* writer,
                        const std::string& digest,
                        const LoginMachine& login,
                        const std::string& code_digest) {
	writer->set(account_login_key(digest), encode_login_row(login));
	writer->set(account_login_by_expiry_key(login.expires_at, digest), digest + code_digest);
	if (!code_digest.empty()) {
		writer->set(account_login_by_code_key(code_digest), digest);
	}
}

inline void clear_login(MapTransaction* writer,
                        const std::string& digest,
                        const LoginMachine& login,
                        const std::string& code_digest) {
	writer->clear(account_login_key(digest));
	writer->clear(account_login_by_expiry_key(login.expires_at, digest));
	if (!code_digest.empty()) {
		writer->clear(account_login_by_code_key(code_digest));
	}
}

inline Future<Void> read_login(MapTransaction* reader, std::string digest, LoginMachine* login) {
	std::optional<std::string> text = co_await reader->get(account_login_key(digest));
	login->state = LoginMachine::State::none;
	if (text.has_value()) {
		decode_login_row(text.value(), *login);
	}
	co_return;
}

// Clears the sign-ins that ran out, a hundred at most. A value is the sign-in's digest and then, when a native
// client was handed a code, the code's.
inline Future<Void> sweep_logins(MapTransaction* writer, int64_t now) {
	netphys::RangeResult expired = co_await writer->getRange(
	    account_login_by_expiry_prefix(),
	    netphys::releng::encodeTuple({ "account", "login_by_expiry", account_decimal(now + 1) }),
	    100);
	for (const netphys::KeyValue& row : expired) {
		writer->clear(row.key);
		writer->clear(account_login_key(row.value.substr(0, 64)));
		if (row.value.size() > 64) {
			writer->clear(account_login_by_code_key(row.value.substr(64)));
		}
	}
	co_return;
}

// The number a decimal text names, or 0 when it names no port.
inline int port_of(const std::string& text) {
	int port = 0;
	for (char digit : text) {
		if (digit < '0' || digit > '9' || port > 65535) {
			return 0;
		}
		port = port * 10 + (digit - '0');
	}
	return port <= 65535 ? port : 0;
}

// Starts a sign-in. Asked by somebody who is signed in, it adds the provider to their account.
inline Future<RouteResponse> serve_login_start(AccountContext context,
                                               HttpRequest request,
                                               std::string provider_name,
                                               bool native) {
	const IdentityProvider* named = find_provider(context.service, provider_name, native);
	if (named == nullptr) {
		co_return json_refusal(400, "Unknown provider", "bad_request");
	}
	const IdentityProvider provider = *named;
	rapidjson::Document parameters;
	if (!request_parameters(request, parameters)) {
		co_return refuse_bad_request();
	}
	const std::string binding = account_random_token();
	const std::string state = account_random_token();
	const std::string digest = account_token_digest(state);
	const int64_t now = grant_clock(context);
	LoginMachine login;
	login.provider = provider.name;
	login.native = native;
	login.verifier = account_random_token();
	if (native) {
		std::string port;
		parameter_text(parameters, "port", port);
		parameter_text(parameters, "code_challenge", login.proof);
		login.port = port_of(port);
		std::string challenge_bytes;
		if (login.port == 0 || !decode_base64(login.proof, true, challenge_bytes) || challenge_bytes.size() != 32) {
			co_return refuse_bad_request();
		}
	} else {
		login.proof = account_token_digest(binding);
	}
	LoginMachine::Event start;
	start.kind = LoginMachine::EventKind::start;
	start.now = now;
	login.handle_event(start);

	const RequestToken token = request_token(request);
	Transaction transaction(context.database);
	MapTransaction writer{ &transaction, context.prefix };
	for (;;) {
		int failure = 0;
		try {
			SessionLookup lookup = co_await read_session_of_token(&writer, token.token, account_clock());
			const bool signed_in = lookup.found && lookup.account.locked_at == 0;
			// A token that was stated must be good. A cookie may be a browser's old one, and then nobody is signed in.
			if (token.has_header && !signed_in) {
				co_return refuse_unauthenticated(token);
			}
			login.asker = signed_in ? lookup.account.id : std::string();
			co_await sweep_logins(&writer, now);
			write_login(&writer, digest, login, "");
			co_await writer.commit();
			break;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error.code();
		}
		co_await writer.onError(failure);
	}
	const std::string callback = provider_callback_address(context.service, provider);
	JsonObjectText body;
	body.string("url", provider_authorize_address(provider, callback, state, account_code_challenge(login.verifier)));
	body.string("state", state);
	body.string("callback_url", callback);
	RouteResponse response = json_response(200, body.done());
	response.headers.push_back(HttpHeader{ "Cache-Control", "no-store" });
	if (!native) {
		response.headers.push_back(login_cookie(context.service, binding));
	}
	co_return response;
}

// What a sign-in came to: the word for why it failed, or none.
struct LoginOutcome {
	std::string failure;
	LoginMachine login; // as it stood when it was read
};

// The first half of a callback: this request, and no other, is to ask the provider. With `turned_down`, the
// provider says the person refused, and the sign-in ends here.
inline Future<LoginOutcome> claim_login(AccountContext context,
                                        std::string digest,
                                        std::string provider_name,
                                        std::string binding_digest,
                                        std::string name,
                                        bool turned_down) {
	const int64_t now = grant_clock(context);
	LoginOutcome outcome;
	Transaction transaction(context.database);
	MapTransaction writer{ &transaction, context.prefix };
	for (int attempt = 0;; attempt++) {
		int failure = 0;
		try {
			outcome.failure.clear();
			if (attempt > 0 && turned_down) {
				std::optional<std::string> landed = co_await writer.get(account_outcome_key(now, name));
				if (landed.has_value()) {
					outcome.failure = landed.value();
					co_return outcome;
				}
			}
			LoginMachine login;
			co_await read_login(&writer, digest, &login);
			login.plant_unbound = context.plant == "login_unbound";
			const LoginMachine before = login;
			LoginMachine::Event callback;
			callback.kind = LoginMachine::EventKind::callback;
			callback.now = now;
			callback.provider = provider_name;
			callback.proof = binding_digest;
			callback.claim = name;
			bool changed = false;
			for (const LoginMachine::Action& action : login.handle_event(callback)) {
				if (action.kind == LoginMachine::ActionKind::refuse) {
					outcome.failure = action.text;
				}
				changed = changed || action.kind == LoginMachine::ActionKind::write;
			}
			outcome.login = login;
			if (!outcome.failure.empty()) {
				co_return outcome;
			}
			if (turned_down) {
				clear_login(&writer, digest, before, "");
				outcome.failure = "access_denied";
				write_outcome(&writer, now, name, outcome.failure);
				co_await writer.commit();
			} else if (changed) {
				write_login(&writer, digest, login, "");
				co_await writer.commit();
			}
			co_return outcome;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error.code();
		}
		co_await writer.onError(failure);
	}
}

// Ends a sign-in the provider said nothing good of.
inline Future<Void> abandon_login(AccountContext context, std::string digest, std::string name) {
	Transaction transaction(context.database);
	MapTransaction writer{ &transaction, context.prefix };
	for (;;) {
		int failure = 0;
		try {
			LoginMachine login;
			co_await read_login(&writer, digest, &login);
			const LoginMachine before = login;
			LoginMachine::Event abandon;
			abandon.kind = LoginMachine::EventKind::abandon;
			abandon.now = grant_clock(context);
			abandon.claim = name;
			for (const LoginMachine::Action& action : login.handle_event(abandon)) {
				if (action.kind == LoginMachine::ActionKind::clear) {
					clear_login(&writer, digest, before, "");
					co_await writer.commit();
				}
			}
			co_return;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error.code();
		}
		co_await writer.onError(failure);
	}
}

// Fills in a new account for a person a provider names, under the first of `names` that is nobody's. False
// when the address the provider gave is another account's: that account's owner signs in to it, and adds the
// provider there. An address is no proof of who somebody is here, so no account is found by it.
inline Future<bool> name_new_account(MapTransaction* reader,
                                     std::vector<std::string> names,
                                     std::string email,
                                     AccountRow* account) {
	if (!email.empty()) {
		std::optional<std::string> holder = co_await reader->get(account_by_email_key(email));
		if (holder.has_value()) {
			co_return false;
		}
	}
	account->email = email;
	for (const std::string& name : names) {
		std::optional<std::string> holder = co_await reader->get(account_by_username_key(name));
		if (!holder.has_value()) {
			account->username = name;
			co_return true;
		}
	}
	co_return false;
}

// What the second half of a callback makes, drawn before its first attempt.
struct LoginDraws {
	std::string name; // of the request that claimed the sign-in
	std::string session_digest; // a browser's session
	std::string code_digest; // a native client's code
	std::string account; // the id of an account, should one be made
	std::vector<std::string> usernames;
};

// The second half of a callback: the person is who the provider says, and the sign-in ends on an account.
inline Future<std::string> settle_login(AccountContext context,
                                        std::string digest,
                                        ProviderPerson person,
                                        std::string provider_name,
                                        LoginDraws draws) {
	const int64_t now = grant_clock(context);
	const std::string outcome_name = draws.name + "-settled";
	Transaction transaction(context.database);
	MapTransaction writer{ &transaction, context.prefix };
	for (int attempt = 0;; attempt++) {
		int failure = 0;
		try {
			if (attempt > 0) {
				std::optional<std::string> landed = co_await writer.get(account_outcome_key(now, outcome_name));
				if (landed.has_value()) {
					co_return landed.value() == "ok" ? std::string() : landed.value();
				}
			}
			LoginMachine login;
			co_await read_login(&writer, digest, &login);
			login.plant_forgets_asker = context.plant == "login_forgets_asker";
			const LoginMachine before = login;
			const std::string identity = account_identity_key(provider_name, person.subject);
			std::optional<std::string> holder = co_await writer.get(identity);
			LoginMachine::Event settle;
			settle.kind = LoginMachine::EventKind::settle;
			settle.now = now;
			settle.claim = draws.name;
			settle.holder = holder.has_value() ? holder.value() : std::string();
			if (!login.asker.empty()) {
				AccountRow asker;
				bool held = co_await read_account(&writer, login.asker, &asker);
				settle.asker_stands = held && asker.locked_at == 0;
			}
			const std::vector<LoginMachine::Action> actions = login.handle_event(settle);
			std::string failed;
			for (const LoginMachine::Action& action : actions) {
				if (action.kind == LoginMachine::ActionKind::refuse) {
					failed = action.text;
				}
			}
			if (failed == "invalid_state") {
				co_return failed;
			}
			AccountRow account;
			bool makes = false;
			bool links = false;
			for (const LoginMachine::Action& action : actions) {
				makes = makes || action.kind == LoginMachine::ActionKind::make;
				links = links || action.kind == LoginMachine::ActionKind::link;
			}
			if (failed.empty() && makes) {
				bool named = co_await name_new_account(&writer, draws.usernames, person.email, &account);
				if (named) {
					account.id = draws.account;
					account.display_name = person.name.empty() ? account.username : person.name;
					account.created_at = account_clock();
					account.email_confirmed_at = account.email.empty() ? 0 : account.created_at;
					login.account = account.id;
				} else {
					failed = "conflict";
				}
			} else if (failed.empty()) {
				bool held = co_await read_account(&writer, login.account, &account);
				if (!held || account.locked_at > 0) {
					failed = "locked";
				}
			}
			clear_login(&writer, digest, before, "");
			if (failed.empty()) {
				if (makes) {
					co_await write_new_account(&writer, &account);
				}
				if (makes || links) {
					writer.set(identity, account.id);
					writer.set(account_identity_index_key(account.id, provider_name, person.subject), "");
				}
				if (login.native) {
					write_login(&writer, digest, login, draws.code_digest);
				} else {
					write_new_session(&writer, draws.session_digest, account.id, account_clock());
				}
			}
			write_outcome(&writer, now, outcome_name, failed.empty() ? "ok" : failed);
			co_await writer.commit();
			co_return failed;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error.code();
		}
		co_await writer.onError(failure);
	}
}

// The provider sends the person's browser here.
inline Future<RouteResponse> serve_login_callback(AccountContext context,
                                                  HttpRequest request,
                                                  std::string provider_name,
                                                  bool native) {
	const IdentityProvider* named = find_provider(context.service, provider_name, native);
	if (named == nullptr) {
		co_return json_refusal(400, "Unknown provider", "bad_request");
	}
	const IdentityProvider provider = *named;
	rapidjson::Document parameters;
	if (!request_parameters(request, parameters)) {
		co_return refuse_bad_request();
	}
	std::string state;
	std::string code;
	std::string error_code;
	std::string binding;
	parameter_text(parameters, "state", state);
	parameter_text(parameters, "code", code);
	const bool turned_down = parameter_text(parameters, "error", error_code) || code.empty();
	request_cookie(request, "login", binding);
	const std::string digest = account_token_digest(state);
	const std::string token = account_session_token();
	const std::string handed = account_random_token();
	LoginDraws draws;
	draws.name = encode_hex(account_random_bytes(12));
	draws.session_digest = account_token_digest(token);
	draws.code_digest = account_token_digest(handed);
	draws.account = account_random_identifier();

	LoginOutcome claimed =
	    co_await claim_login(context, digest, provider.name, account_token_digest(binding), draws.name, turned_down);
	std::string failed = claimed.failure;
	if (failed == "invalid_state") {
		// Nothing here is this browser's, not even where to send it.
		co_return login_ended(context.service, provider.name, failed);
	}
	if (failed.empty()) {
		ProviderPerson person = co_await ask_provider_for_person(
		    provider, code, provider_callback_address(context.service, provider), claimed.login.verifier);
		if (person.found) {
			const std::string wanted = person.name.empty() ? provider.name : person.name;
			if (!person.name.empty()) {
				draws.usernames.push_back(wanted);
			}
			for (int candidate = 0; candidate < 8; candidate++) {
				draws.usernames.push_back(wanted + "_" + encode_hex(account_random_bytes(4)));
			}
			std::string settled = co_await settle_login(context, digest, person, provider.name, draws);
			failed = std::move(settled);
		} else {
			co_await abandon_login(context, digest, draws.name);
			failed = "invalid_code";
		}
	}
	if (native) {
		co_return failed.empty() ? native_login_ended(claimed.login.port, "code", handed)
		                         : native_login_ended(claimed.login.port, "error", failed);
	}
	RouteResponse response = login_ended(context.service, provider.name, failed);
	if (failed.empty()) {
		response.headers.push_back(session_cookie(context.service, token));
	}
	co_return response;
}

// A native client changes the code its browser brought it for a session, by showing the verifier it kept.
inline Future<RouteResponse> serve_login_redeem(AccountContext context, HttpRequest request) {
	rapidjson::Document parameters;
	std::string code;
	std::string verifier;
	if (!request_parameters(request, parameters)) {
		co_return refuse_bad_request();
	}
	if (!parameter_text(parameters, "code", code) || !parameter_text(parameters, "code_verifier", verifier)) {
		co_return device_error("invalid_request");
	}
	const std::string code_digest = account_token_digest(code);
	const std::string token = account_session_token();
	const std::string token_digest = account_token_digest(token);
	const int64_t now = grant_clock(context);
	AccountRow account;
	Transaction transaction(context.database);
	MapTransaction writer{ &transaction, context.prefix };
	for (;;) {
		int failure = 0;
		try {
			// There already: an earlier attempt's commit landed.
			SessionMachine landed;
			co_await read_session(&writer, token_digest, &landed);
			if (landed.state != SessionMachine::State::none) {
				co_await read_account(&writer, landed.account, &account);
				break;
			}
			std::optional<std::string> digest = co_await writer.get(account_login_by_code_key(code_digest));
			LoginMachine login;
			if (digest.has_value()) {
				co_await read_login(&writer, digest.value(), &login);
			}
			const LoginMachine before = login;
			LoginMachine::Event redeem;
			redeem.kind = LoginMachine::EventKind::redeem;
			redeem.now = now;
			redeem.proof = account_code_challenge(verifier);
			bool signs_in = false;
			for (const LoginMachine::Action& action : login.handle_event(redeem)) {
				signs_in = signs_in || action.kind == LoginMachine::ActionKind::sign_in;
			}
			bool held = false;
			if (signs_in) {
				bool read = co_await read_account(&writer, before.account, &account);
				held = read && account.locked_at == 0;
			}
			if (!held) {
				co_return device_error("invalid_grant");
			}
			clear_login(&writer, digest.value(), before, code_digest);
			write_new_session(&writer, token_digest, account.id, account_clock());
			co_await writer.commit();
			break;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error.code();
		}
		co_await writer.onError(failure);
	}
	co_return signed_in_response(context, account, token);
}

} // namespace spatial_fabric

#endif

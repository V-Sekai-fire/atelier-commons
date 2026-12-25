/*
 * account_service.h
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

// Signing in, served by the map's own listener: the sessions and the device grant under /api/v1, and the page
// at /device (design/accounts.md). Signing in through a provider is login_service.h's. The routes, their bodies and
// their refusals are those of the Godot backend this replaces, so that a client written for it signs in here unchanged.
//
// A request is one transaction, as an action on the map is. The machine of the token or the grant it names
// (account_machine.h) is made from its row, handed the request as one event with the time in it, and its
// actions are carried out in that transaction. A request that is refused commits nothing.
//
// A commit's outcome may be unknown, and the request is then tried again. So that it is never done twice,
// whatever a request needs drawn (a token, a code, a name for itself) is drawn before its first attempt. A
// request that makes a session finds, on a later attempt, the row its own token names. Any other request
// that writes also writes one word under its name, and a later attempt looks for that word first.
#ifndef FDBSERVER_SPATIAL_FABRIC_ACCOUNT_SERVICE_H
#define FDBSERVER_SPATIAL_FABRIC_ACCOUNT_SERVICE_H

#include "fdbserver/spatial_fabric/account_machine.h"
#include "fdbserver/spatial_fabric/account_provider.h"
#include "fdbserver/spatial_fabric/account_rows.h"
#include "fdbserver/spatial_fabric/account_secret.h"
#include "fdbserver/spatial_fabric/http_route.h"
#include "fdbserver/spatial_fabric/map_host.h"
#include "fdbserver/spatial_fabric/map_rules.h"
#include "fdbserver/spatial_fabric/state_machine.h"

#include "fdbclient/NativeAPI.h"
#include "flow/flow.h"

#include <cstdint>
#include <cstdlib>
#include <optional>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace spatial_fabric {

// Checks passwords one at a time. A check is long by design, so the run loop is asked for one slice at a time.
// Those that wait stand in one line for each asker, and the lines take turns: however many one asker sends,
// another's is behind one of them and no more.
class PasswordDesk {
public:
	enum class Verdict { wrong, right, busy }; // busy: the asker has as many checks waiting as it may
	enum class State { waiting, checking };
	enum class EventKind { check, checked };
	struct Event {
		EventKind kind = EventKind::checked;
		std::string asker;
		std::string password;
		PasswordRecord record;
		Promise<Verdict> answer;
	};
	struct Action {
		bool refuse = false; // answer `busy`; otherwise derive the key and answer
		Event check;
	};

	State state = State::waiting;
	bool plant_no_limit = false; // the planted defect `burst_passes`
	bool stopped() const { return false; }

	static bool timer_request(const Action&, int&, double&) { return false; }
	static Event timeout_event(int) { return Event(); }

	std::vector<Action> handle_event(const Event& event) {
		std::vector<Action> actions;
		if (event.kind == EventKind::check) {
			size_t held = state == State::checking && checking == event.asker ? 1 : 0;
			Line* line = nullptr;
			for (Line& standing : lines) {
				if (standing.asker == event.asker) {
					line = &standing;
				}
			}
			held += line == nullptr ? 0 : line->checks.size();
			if (held >= PASSWORD_CHECKS_OF_ONE_ASKER && !plant_no_limit) {
				actions.push_back(Action{ true, event });
				return actions;
			}
			if (line == nullptr) {
				lines.push_back(Line{ event.asker, {} });
				line = &lines.back();
			}
			line->checks.push_back(event);
		} else {
			state = State::waiting;
		}
		if (state == State::waiting && !lines.empty()) {
			Line line = std::move(lines.front());
			lines.erase(lines.begin());
			state = State::checking;
			checking = line.asker;
			actions.push_back(Action{ false, std::move(line.checks.front()) });
			line.checks.erase(line.checks.begin());
			if (!line.checks.empty()) {
				lines.push_back(std::move(line));
			}
		}
		return actions;
	}

private:
	static constexpr size_t PASSWORD_CHECKS_OF_ONE_ASKER = 4;

	struct Line {
		std::string asker;
		std::vector<Event> checks;
	};
	std::vector<Line> lines; // none empty, the next to be served first
	std::string checking;
};

// Wrong passwords in one window of time: for one name from one asker, and from one asker for any name. A name
// is not limited over every asker together: anybody could then keep its owner out.
constexpr int64_t PASSWORD_ATTEMPT_WINDOW = 15 * 60 * 1000; // unless a gate says otherwise
constexpr int64_t PASSWORD_ATTEMPTS_OF_NAME = 10;
constexpr int64_t PASSWORD_ATTEMPTS_OF_ASKER = 100;

// What a token names: its session and the session's account, when it has them.
struct SessionLookup {
	bool found = false;
	SessionMachine session;
	AccountRow account;
};

// One hub's accounts: whether it serves them, and the actor its password checks wait at.
struct AccountService {
	bool enabled = false; // off: every path is a file of the map
	// The address people reach this host at, with no slash at its end. Every address the host hands out is
	// this and a path that begins with a slash.
	std::string public_base = "http://localhost:8480";
	int password_iterations = PASSWORD_ITERATIONS; // of an account made here
	int64_t password_window = PASSWORD_ATTEMPT_WINDOW;
	// The request header in which a proxy the operator runs in front of this host writes who asked, in lowercase.
	// Empty: nobody's word is taken for it, and the asker is the far end of the connection.
	std::string address_header;
	std::vector<IdentityProvider> providers; // those the operator named; none unless told

	PasswordDesk desk;
	PromiseStream<PasswordDesk::Event> desk_mailbox;
	Future<Void> desk_actor;
	int64_t held_clock =
	    -1; // the planted defects `device_clock_held` and `login_clock_held`: the first time read, kept
	std::vector<std::pair<std::string, SessionLookup>> planted_cache; // of `session_cached`, and no other

	AccountService() = default;
	AccountService(const AccountService&) = delete;
	~AccountService() { desk_actor.cancel(); }

	void set_public_base(std::string base) {
		while (!base.empty() && base.back() == '/') {
			base.pop_back();
		}
		public_base = std::move(base);
	}

	Future<PasswordDesk::Verdict> check_password(std::string asker, std::string password, PasswordRecord record) {
		if (!desk_actor.isValid()) {
			desk_actor = run_state_machine(&desk, desk_mailbox.getFuture(), this);
		}
		PasswordDesk::Event check;
		check.kind = PasswordDesk::EventKind::check;
		check.asker = std::move(asker);
		check.password = std::move(password);
		check.record = std::move(record);
		Future<PasswordDesk::Verdict> answer = check.answer.getFuture();
		desk_mailbox.send(check);
		return answer;
	}

	Future<Void> perform(const PasswordDesk::Action& action, std::vector<PasswordDesk::Event>& next) {
		if (action.refuse) {
			action.check.answer.send(PasswordDesk::Verdict::busy);
			co_return;
		}
		bool right = false;
		const PasswordRecord& record = action.check.record;
		if (record.scheme == PASSWORD_SCHEME && record.iterations > 0) {
			std::string key = co_await derive_password_key(action.check.password, record.salt, record.iterations);
			right = account_secret_equal(key, record.key);
		}
		action.check.answer.send(right ? PasswordDesk::Verdict::right : PasswordDesk::Verdict::wrong);
		next.push_back(PasswordDesk::Event());
		co_return;
	}
};

// What a request is served against: the hub's cluster, prefix and planted defect, and its accounts.
struct AccountContext {
	Database database;
	std::string prefix;
	std::string plant;
	AccountService* service = nullptr;
};

// The Flow clock in milliseconds: read once for a request, and handed to the machine in its event.
inline int64_t account_clock() {
	return static_cast<int64_t>(now() * 1000.0);
}

// The clock a grant and a sign-in through a provider run out by.
inline int64_t grant_clock(const AccountContext& context) {
	if (context.plant != "device_clock_held" && context.plant != "login_clock_held") {
		return account_clock();
	}
	if (context.service->held_clock < 0) {
		context.service->held_clock = account_clock();
	}
	return context.service->held_clock;
}

// ---- the token a request carries ------------------------------------------------------------------------

struct RequestToken {
	bool has_header = false; // it came, or should have, in Authorization
	std::string token; // empty: the request carries none
};

inline RequestToken request_token(const HttpRequest& request) {
	RequestToken found;
	const std::string* header = find_header(request, "authorization");
	if (header != nullptr) {
		found.has_header = true;
		found.token = header->rfind("Bearer ", 0) == 0 ? header->substr(7) : *header;
		return found;
	}
	request_cookie(request, "session", found.token);
	return found;
}

inline RouteResponse refuse_unauthenticated(const RequestToken& token) {
	if (token.has_header) {
		return text_response(403, "text/plain; charset=utf-8", "Unauthorized 403");
	}
	return json_refusal(401, "Invalid credentials", "unauthorized");
}

inline RouteResponse refuse_not_found() {
	return json_refusal(404, "Not Found", "not_found");
}

inline RouteResponse refuse_bad_request() {
	return json_refusal(400, "Bad Request", "bad_request");
}

inline HttpHeader session_cookie(const AccountService* service, std::string_view token) {
	std::string value = "session=" + std::string(token) +
	                    "; Path=/; Max-Age=" + std::to_string(token.empty() ? 0 : SESSION_LIFETIME / 1000) +
	                    "; HttpOnly; SameSite=Lax";
	if (service->public_base.rfind("https://", 0) == 0) {
		value += "; Secure";
	}
	return HttpHeader{ "Set-Cookie", value };
}

// The answer to a sign-in, a renewal and a redeemed grant.
inline RouteResponse signed_in_response(const AccountContext& context,
                                        const AccountRow& account,
                                        std::string_view token) {
	JsonObjectText data;
	data.string("access_token", token);
	data.string("renewal_token", token);
	data.json("user", account_user_json(account));
	data.json("user_privilege_ruleset", account_ruleset_json(account));
	JsonObjectText body;
	body.json("data", data.done());
	RouteResponse response = json_response(200, body.done());
	response.headers.push_back(session_cookie(context.service, token));
	response.headers.push_back(HttpHeader{ "Cache-Control", "no-store" });
	return response;
}

// ---- reads and writes inside a transaction --------------------------------------------------------------

inline Future<bool> read_account(MapTransaction* reader, std::string account, AccountRow* row) {
	std::optional<std::string> text = co_await reader->get(account_row_key(account));
	co_return text.has_value() && decode_account_row(text.value(), *row);
}

inline Future<Void> read_session(MapTransaction* reader, std::string digest, SessionMachine* session) {
	std::optional<std::string> text = co_await reader->get(account_session_key(digest));
	session->state = SessionMachine::State::none;
	if (text.has_value()) {
		decode_session_row(text.value(), *session);
	}
	co_return;
}

inline void write_session(MapTransaction* writer, const std::string& digest, const SessionMachine& session) {
	writer->set(account_session_key(digest), encode_session_row(session));
	writer->set(account_session_index_key(session.account, session.expires_at, digest), digest);
}

// `session` as its row had it.
inline void clear_session(MapTransaction* writer, const std::string& digest, const SessionMachine& session) {
	writer->clear(account_session_key(digest));
	writer->clear(account_session_index_key(session.account, session.expires_at, digest));
}

inline void write_new_session(MapTransaction* writer,
                              const std::string& digest,
                              const std::string& account,
                              int64_t now) {
	SessionMachine session;
	SessionMachine::Event sign_in;
	sign_in.kind = SessionMachine::EventKind::sign_in;
	sign_in.now = now;
	sign_in.account = account;
	session.handle_event(sign_in);
	write_session(writer, digest, session);
}

// Clears the account's sessions that have run out, the oldest hundred at most.
inline Future<Void> sweep_sessions(MapTransaction* writer, std::string account, int64_t now) {
	const std::string prefix = account_session_index_prefix(account);
	const std::string end =
	    netphys::releng::encodeTuple({ "account", "session_by_account", account, account_decimal(now + 1) });
	netphys::RangeResult rows = co_await writer->getRange(prefix, end, 100);
	for (const netphys::KeyValue& row : rows) {
		writer->clear(row.key);
		writer->clear(account_session_key(row.value));
	}
	co_return;
}

constexpr int64_t OUTCOME_KEPT = 600 * 1000;

// Writes the request's word, and clears the words of requests long since answered.
inline void write_outcome(MapTransaction* writer, int64_t now, const std::string& name, const std::string& word) {
	writer->set(account_outcome_key(now, name), word);
	if (now > OUTCOME_KEPT) {
		Key begin = writer->full_key(account_outcome_prefix());
		Key end = writer->full_key(
		    netphys::releng::encodeTuple({ "account", "outcome", account_decimal(now - OUTCOME_KEPT) }));
		writer->transaction->clear(KeyRangeRef(begin, end));
	}
}

// ---- making an account ----------------------------------------------------------------------------------

struct AccountSeed {
	std::string username;
	std::string email;
	std::string display_name;
	std::string password;
	bool is_admin = false;
	int iterations = PASSWORD_ITERATIONS;
};

// Writes a new account's rows, with the next persona in it. An administrator is given the fact that lets its
// persona write the map. The caller has looked that the name is nobody's. An address that is somebody's stays theirs,
// and the new account has none.
inline Future<Void> write_new_account(MapTransaction* writer, AccountRow* account) {
	if (!account->email.empty()) {
		std::optional<std::string> holder = co_await writer->get(account_by_email_key(account->email));
		if (holder.has_value() && holder.value() != account->id) {
			account->email.clear();
			account->email_confirmed_at = 0;
		}
	}
	std::optional<std::string> counter = co_await writer->get(account_persona_counter_key());
	// Persona 1 is the host key's.
	int64_t last = counter.has_value() ? std::strtoll(counter.value().c_str(), nullptr, 10) : 1;
	account->persona = last + 1;
	writer->set(account_persona_counter_key(), std::to_string(account->persona));
	writer->set(account_row_key(account->id), encode_account_row(*account));
	writer->set(account_by_username_key(account->username), account->id);
	if (!account->email.empty()) {
		writer->set(account_by_email_key(account->email), account->id);
	}
	if (account->is_admin) {
		std::vector<MapRow> facts;
		append_map_fact(facts, "msf_admin", account_decimal(account->persona), "yes");
		for (const MapRow& fact : facts) {
			writer->set(fact.key, fact.value);
		}
	}
	co_return;
}

// Makes the account unless its username is taken. True when this call made it.
inline Future<bool> seed_account(Database database, std::string prefix, AccountSeed seed) {
	AccountRow account;
	account.id = account_random_identifier();
	account.username = seed.username;
	account.email = to_lowercase(seed.email);
	account.display_name = seed.display_name.empty() ? seed.username : seed.display_name;
	account.password.scheme = PASSWORD_SCHEME;
	account.password.iterations = seed.iterations;
	account.password.salt = account_random_bytes(16);
	std::string key = co_await derive_password_key(seed.password, account.password.salt, seed.iterations);
	account.password.key = std::move(key);
	account.created_at = account_clock();
	account.email_confirmed_at = account.created_at;
	account.is_admin = seed.is_admin;
	account.can_upload_avatars = seed.is_admin;
	account.can_upload_maps = seed.is_admin;
	account.can_upload_props = seed.is_admin;
	account.can_upload_shared_files = seed.is_admin;

	Transaction transaction(database);
	MapTransaction writer{ &transaction, prefix };
	for (;;) {
		int failure = 0;
		try {
			std::optional<std::string> taken = co_await writer.get(account_by_username_key(account.username));
			if (taken.has_value()) {
				co_return taken.value() == account.id;
			}
			co_await write_new_account(&writer, &account);
			co_await writer.commit();
			co_return true;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error.code();
		}
		co_await writer.onError(failure);
	}
}

// ---- sessions -------------------------------------------------------------------------------------------

// Inside the caller's own transaction: the session `token` names at `now`, if it has one, and its account.
// This is all there is to checking a token, and it needs no hub: any code with a transaction on the cluster
// may ask, and what it is told is as of that transaction, so a session ended before it commits is not
// accepted by it.
// The session of an account that is locked is nobody's. `plant_locked_reads` is a gate's defect.
inline Future<SessionLookup> read_session_of_digest(MapTransaction* reader,
                                                    std::string digest,
                                                    int64_t now,
                                                    bool plant_locked_reads = false) {
	SessionLookup lookup;
	co_await read_session(reader, digest, &lookup.session);
	SessionMachine::Event read;
	read.kind = SessionMachine::EventKind::read;
	read.now = now;
	std::vector<SessionMachine::Action> actions = lookup.session.handle_event(read);
	if (actions[0].kind == SessionMachine::ActionKind::answer) {
		bool held = co_await read_account(reader, lookup.session.account, &lookup.account);
		lookup.found = held && (lookup.account.locked_at == 0 || plant_locked_reads);
	}
	co_return lookup;
}

inline Future<SessionLookup> read_session_of_token(MapTransaction* reader,
                                                   std::string token,
                                                   int64_t now,
                                                   bool plant_locked_reads = false) {
	if (token.empty()) {
		return SessionLookup();
	}
	return read_session_of_digest(reader, account_token_digest(token), now, plant_locked_reads);
}

// The same in a transaction of its own, for a caller that has none: true as of the read, and no later.
inline Future<SessionLookup> verify_session_token(Database database, std::string prefix, std::string token) {
	const int64_t now = account_clock();
	Transaction transaction(database);
	MapTransaction reader{ &transaction, prefix };
	for (;;) {
		int failure = 0;
		try {
			SessionLookup lookup = co_await read_session_of_token(&reader, token, now);
			co_return lookup;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error.code();
		}
		co_await reader.onError(failure);
	}
}

// The session `token` names, read for this request in a transaction of its own. Nothing of a session is kept
// in a hub's memory: a session ended through one hub is nobody's at every other on its next request.
inline Future<SessionLookup> lookup_session(AccountContext context, std::string token, int64_t now) {
	// The planted defect: what a hub once read, it goes on believing.
	if (context.plant == "session_cached") {
		for (const std::pair<std::string, SessionLookup>& kept : context.service->planted_cache) {
			if (kept.first == token) {
				co_return kept.second;
			}
		}
	}
	SessionLookup lookup;
	Transaction transaction(context.database);
	MapTransaction reader{ &transaction, context.prefix };
	for (;;) {
		int failure = 0;
		try {
			SessionLookup read =
			    co_await read_session_of_token(&reader, token, now, context.plant == "locked_session_reads");
			lookup = std::move(read);
			break;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error.code();
		}
		co_await reader.onError(failure);
	}
	if (lookup.found && context.plant == "session_cached") {
		context.service->planted_cache.emplace_back(token, lookup);
	}
	co_return lookup;
}

// The persona a Socket.IO session takes when it logs in with `token`: the account's, or 0 for nobody.
inline Future<int64_t> persona_of_session_token(AccountContext context, std::string token) {
	// The planted defect: whatever is offered is somebody.
	if (context.plant == "login_any_token") {
		co_return 2;
	}
	SessionLookup lookup = co_await lookup_session(context, token, account_clock());
	co_return lookup.found&& lookup.account.locked_at == 0 ? lookup.account.persona : 0;
}

inline RouteResponse refuse_too_many_attempts(int64_t now, int64_t window) {
	RouteResponse response = json_refusal(429, "Too Many Requests", "too_many_requests");
	const int64_t left = window - now % window;
	response.headers.push_back(HttpHeader{ "Retry-After", std::to_string(left / 1000 + 1) });
	return response;
}

inline Future<int64_t> read_password_attempts(MapTransaction* reader, std::string key) {
	std::optional<std::string> count = co_await reader->get(key);
	co_return count.has_value() ? std::strtoll(count.value().c_str(), nullptr, 10) : 0;
}

inline Future<RouteResponse> serve_session_create(AccountContext context, HttpRequest request) {
	rapidjson::Document parameters;
	if (!request_parameters(request, parameters)) {
		co_return refuse_bad_request();
	}
	const rapidjson::Value* user = parameter_object(parameters, "user");
	if (user == nullptr) {
		co_return refuse_bad_request();
	}
	// The first of these that the request names is the one used.
	std::string name;
	std::vector<std::string> index_keys;
	if (parameter_text(*user, "username", name)) {
		index_keys.push_back(account_by_username_key(name));
	} else if (parameter_text(*user, "username_or_email", name)) {
		index_keys.push_back(account_by_username_key(name));
		index_keys.push_back(account_by_email_key(name));
	} else if (parameter_text(*user, "email", name)) {
		index_keys.push_back(account_by_email_key(name));
	}
	std::string password;
	if (index_keys.empty() || !parameter_text(*user, "password", password)) {
		co_return json_refusal(401, "Invalid credentials", "unauthorized");
	}
	const int64_t asked_at = account_clock();
	const int64_t window = asked_at / context.service->password_window;
	const std::string asker_attempts =
	    account_password_attempt_key(window, account_token_digest("asker " + request.asker));
	const std::string name_attempts =
	    account_password_attempt_key(window, account_token_digest("name " + request.asker + " " + name));
	const bool limited = context.plant != "burst_passes";
	context.service->desk.plant_no_limit = !limited;

	AccountRow account;
	bool found = false;
	Transaction transaction(context.database);
	MapTransaction writer{ &transaction, context.prefix };
	for (;;) {
		int failure = 0;
		try {
			// An attempt is counted, and the count is in the cluster, before the password is looked at. So however
			// many are sent at once, and to however many hubs, no more are looked at than may be.
			if (limited) {
				const int64_t of_asker = co_await read_password_attempts(&writer, asker_attempts);
				const int64_t of_name = co_await read_password_attempts(&writer, name_attempts);
				if (of_asker >= PASSWORD_ATTEMPTS_OF_ASKER || of_name >= PASSWORD_ATTEMPTS_OF_NAME) {
					co_return refuse_too_many_attempts(asked_at, context.service->password_window);
				}
				writer.set(asker_attempts, std::to_string(of_asker + 1));
				writer.set(name_attempts, std::to_string(of_name + 1));
				Key begin = writer.full_key(account_password_attempt_prefix());
				Key end = writer.full_key(
				    netphys::releng::encodeTuple({ "account", "password_attempt", account_decimal(window) }));
				transaction.clear(KeyRangeRef(begin, end));
			}
			found = false;
			for (size_t index = 0; index < index_keys.size() && !found; index++) {
				std::optional<std::string> identifier = co_await writer.get(index_keys[index]);
				if (identifier.has_value()) {
					bool held = co_await read_account(&writer, identifier.value(), &account);
					found = held;
				}
			}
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

	// A name nobody has, and an account with no password, cost what a wrong password costs, so the time taken
	// says nothing of which it was.
	PasswordRecord record;
	const bool has_password = found && account.password.scheme == PASSWORD_SCHEME;
	if (has_password) {
		record = account.password;
	} else {
		record.scheme = PASSWORD_SCHEME;
		record.iterations = context.service->password_iterations;
		record.salt = std::string(16, '\0');
		record.key = std::string(32, '\0');
	}
	const PasswordDesk::Verdict verdict = co_await context.service->check_password(request.asker, password, record);
	if (verdict == PasswordDesk::Verdict::busy) {
		co_return refuse_too_many_attempts(asked_at, context.service->password_window);
	}
	bool right = verdict == PasswordDesk::Verdict::right;
	// The planted defect: the password is not looked at.
	if (context.plant == "session_any_password") {
		right = true;
	}
	if (!has_password || !right) {
		co_return json_refusal(401, "Invalid credentials", "unauthorized");
	}
	if (account.locked_at > 0) {
		co_return json_refusal(423, "Account unavailable", "locked");
	}

	const std::string token = account_session_token();
	const std::string digest = account_token_digest(token);
	const int64_t now = account_clock();
	bool changed = false;
	writer.reset();
	for (;;) {
		int failure = 0;
		try {
			// There already: an earlier attempt's commit landed.
			std::optional<std::string> landed = co_await writer.get(account_session_key(digest));
			if (!landed.has_value()) {
				// The check took a while: the account may have been locked since, or its password changed.
				AccountRow current;
				const bool held = co_await read_account(&writer, account.id, &current);
				changed = !held || current.locked_at > 0 || current.password.key != account.password.key;
				if (changed) {
					break;
				}
				if (limited) {
					const int64_t of_asker = co_await read_password_attempts(&writer, asker_attempts);
					writer.set(asker_attempts, std::to_string(of_asker > 0 ? of_asker - 1 : 0));
					writer.clear(name_attempts);
				}
				write_new_session(&writer, digest, account.id, now);
				co_await sweep_sessions(&writer, account.id, now);
				co_await writer.commit();
			}
			break;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error.code();
		}
		co_await writer.onError(failure);
	}
	if (changed) {
		co_return json_refusal(401, "Invalid credentials", "unauthorized");
	}
	co_return signed_in_response(context, account, token);
}

inline Future<RouteResponse> serve_session_read(AccountContext context, HttpRequest request) {
	RequestToken token = request_token(request);
	const int64_t now = account_clock();
	SessionLookup lookup = co_await lookup_session(context, token.token, now);
	if (!lookup.found) {
		co_return refuse_unauthenticated(token);
	}
	JsonObjectText body;
	body.json("user", account_user_json(lookup.account));
	body.string("access_token", token.token);
	body.string("token_type", "Bearer");
	body.integer("expires_in", lookup.session.expires_at - now);
	RouteResponse response = json_response(200, body.done());
	response.headers.push_back(HttpHeader{ "Cache-Control", "no-store" });
	co_return response;
}

inline Future<RouteResponse> serve_session_renew(AccountContext context, HttpRequest request) {
	RequestToken token = request_token(request);
	JsonObjectText error;
	error.integer("status", 401);
	error.string("message", "Invalid token");
	JsonObjectText refusal;
	refusal.json("error", error.done());
	if (token.token.empty()) {
		co_return json_response(401, refusal.done());
	}
	const std::string digest = account_token_digest(token.token);
	const std::string successor = account_session_token();
	const std::string successor_digest = account_token_digest(successor);
	const int64_t now = account_clock();
	AccountRow account;
	Transaction transaction(context.database);
	MapTransaction writer{ &transaction, context.prefix };
	for (;;) {
		int failure = 0;
		try {
			SessionMachine landed;
			co_await read_session(&writer, successor_digest, &landed);
			if (landed.state != SessionMachine::State::none) {
				bool held = co_await read_account(&writer, landed.account, &account);
				if (held) {
					break;
				}
			}
			SessionMachine session;
			co_await read_session(&writer, digest, &session);
			session.plant_renews_again = context.plant == "renew_mints_twice";
			const SessionMachine before = session;
			SessionMachine::Event renew;
			renew.kind = SessionMachine::EventKind::renew;
			renew.now = now;
			bool refused = false;
			for (const SessionMachine::Action& action : session.handle_event(renew)) {
				switch (action.kind) {
				case SessionMachine::ActionKind::write_successor: {
					SessionMachine next;
					next.state = SessionMachine::State::live;
					next.account = session.account;
					next.created_at = now;
					next.expires_at = action.expires_at;
					write_session(&writer, successor_digest, next);
					break;
				}
				case SessionMachine::ActionKind::write:
					clear_session(&writer, digest, before);
					write_session(&writer, digest, session);
					break;
				case SessionMachine::ActionKind::refuse:
					refused = true;
					break;
				case SessionMachine::ActionKind::clear:
				case SessionMachine::ActionKind::answer:
					break;
				}
			}
			bool held = false;
			if (!refused) {
				bool read = co_await read_account(&writer, session.account, &account);
				held = read && (account.locked_at == 0 || context.plant == "locked_session_reads");
			}
			if (refused || !held) {
				co_return json_response(401, refusal.done());
			}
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
	co_return signed_in_response(context, account, successor);
}

inline Future<RouteResponse> serve_session_delete(AccountContext context, HttpRequest request) {
	RequestToken token = request_token(request);
	if (token.token.empty()) {
		co_return refuse_unauthenticated(token);
	}
	const std::string digest = account_token_digest(token.token);
	const std::string name = encode_hex(account_random_bytes(12));
	const int64_t now = account_clock();
	Transaction transaction(context.database);
	MapTransaction writer{ &transaction, context.prefix };
	for (int attempt = 0;; attempt++) {
		int failure = 0;
		try {
			bool landed = false;
			if (attempt > 0) {
				std::optional<std::string> word = co_await writer.get(account_outcome_key(now, name));
				landed = word.has_value();
			}
			if (!landed) {
				SessionMachine session;
				co_await read_session(&writer, digest, &session);
				const SessionMachine before = session;
				SessionMachine::Event sign_out;
				sign_out.kind = SessionMachine::EventKind::sign_out;
				sign_out.now = now;
				std::vector<SessionMachine::Action> actions = session.handle_event(sign_out);
				if (actions[0].kind == SessionMachine::ActionKind::refuse) {
					co_return refuse_unauthenticated(token);
				}
				// The planted defect: the answer says it is gone, and the row stays.
				if (context.plant != "logout_keeps_session") {
					clear_session(&writer, digest, before);
				}
				write_outcome(&writer, now, name, "ok");
				co_await writer.commit();
			}
			break;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error.code();
		}
		co_await writer.onError(failure);
	}
	RouteResponse response = json_response(200, "{\"data\":{}}");
	response.headers.push_back(session_cookie(context.service, ""));
	co_return response;
}

// ---- the device grant -----------------------------------------------------------------------------------

constexpr const char* DEVICE_GRANT_TYPE = "urn:ietf:params:oauth:grant-type:device_code";

inline void write_device(MapTransaction* writer, const std::string& digest, const DeviceGrantMachine& grant) {
	writer->set(account_device_key(digest), encode_device_row(grant));
	writer->set(account_device_by_user_code_key(grant.user_code), digest);
	writer->set(account_device_by_expiry_key(grant.expires_at, digest), digest + grant.user_code);
}

inline void clear_device(MapTransaction* writer, const std::string& digest, const DeviceGrantMachine& grant) {
	writer->clear(account_device_key(digest));
	writer->clear(account_device_by_user_code_key(grant.user_code));
	writer->clear(account_device_by_expiry_key(grant.expires_at, digest));
}

inline Future<Void> read_device(MapTransaction* reader, std::string digest, DeviceGrantMachine* grant) {
	std::optional<std::string> text = co_await reader->get(account_device_key(digest));
	grant->state = DeviceGrantMachine::State::none;
	if (text.has_value()) {
		decode_device_row(text.value(), *grant);
	}
	co_return;
}

inline RouteResponse device_error(std::string_view code) {
	JsonObjectText body;
	body.string("error", code);
	return json_response(400, body.done());
}

inline Future<RouteResponse> serve_device_code(AccountContext context, HttpRequest request) {
	rapidjson::Document parameters;
	std::string client;
	if (!request_parameters(request, parameters)) {
		co_return refuse_bad_request();
	}
	if (!parameter_text(parameters, "client_id", client) || client.empty()) {
		co_return json_refusal(400, "A client_id is required", "bad_request");
	}
	const std::string device_code = account_random_token();
	const std::string digest = account_token_digest(device_code);
	std::vector<std::string> candidates;
	for (int index = 0; index < 8; index++) {
		candidates.push_back(account_random_user_code());
	}
	const int64_t now = grant_clock(context);
	std::string user_code;
	Transaction transaction(context.database);
	MapTransaction writer{ &transaction, context.prefix };
	for (;;) {
		int failure = 0;
		try {
			// The grants whose time ran out, a hundred at most. A value is the digest and then the user code.
			const std::string by_expiry = account_device_by_expiry_prefix();
			netphys::RangeResult expired = co_await writer.getRange(
			    by_expiry,
			    netphys::releng::encodeTuple({ "account", "device_by_expiry", account_decimal(now + 1) }),
			    100);
			for (const netphys::KeyValue& row : expired) {
				if (row.value.size() > 64) {
					writer.clear(row.key);
					writer.clear(account_device_key(row.value.substr(0, 64)));
					writer.clear(account_device_by_user_code_key(row.value.substr(64)));
				}
			}
			user_code.clear();
			for (size_t index = 0; index < candidates.size() && user_code.empty(); index++) {
				std::optional<std::string> holder =
				    co_await writer.get(account_device_by_user_code_key(candidates[index]));
				// Its own: an earlier attempt's commit landed.
				if (!holder.has_value() || holder.value() == digest) {
					user_code = candidates[index];
				}
			}
			if (user_code.empty()) {
				co_return json_refusal(503, "Service Unavailable", "service_unavailable");
			}
			DeviceGrantMachine grant;
			DeviceGrantMachine::Event start;
			start.kind = DeviceGrantMachine::EventKind::start;
			start.now = now;
			start.user_code = user_code;
			start.client = client;
			grant.handle_event(start);
			write_device(&writer, digest, grant);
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
	const std::string shown = user_code.substr(0, 4) + "-" + user_code.substr(4);
	const std::string address = context.service->public_base + "/device";
	JsonObjectText body;
	body.string("device_code", device_code);
	body.string("user_code", shown);
	body.string("verification_uri", address);
	body.string("verification_uri_complete", address + "?user_code=" + percent_encode(shown));
	body.integer("expires_in", DEVICE_GRANT_LIFETIME / 1000);
	body.integer("interval", DEVICE_GRANT_INTERVAL_SECONDS);
	RouteResponse response = json_response(200, body.done());
	response.headers.push_back(HttpHeader{ "Cache-Control", "no-store" });
	co_return response;
}

inline Future<RouteResponse> serve_device_token(AccountContext context, HttpRequest request) {
	rapidjson::Document parameters;
	std::string grant_type;
	std::string device_code;
	std::string client;
	if (!request_parameters(request, parameters)) {
		co_return refuse_bad_request();
	}
	if (!parameter_text(parameters, "grant_type", grant_type) || grant_type != DEVICE_GRANT_TYPE) {
		co_return device_error("unsupported_grant_type");
	}
	if (!parameter_text(parameters, "device_code", device_code)) {
		co_return device_error("invalid_request");
	}
	const bool has_client = parameter_text(parameters, "client_id", client);
	const std::string digest = account_token_digest(device_code);
	const std::string name = encode_hex(account_random_bytes(12));
	const std::string token = account_session_token();
	const std::string token_digest = account_token_digest(token);
	const int64_t now = grant_clock(context);
	std::string word;
	AccountRow account;
	Transaction transaction(context.database);
	MapTransaction writer{ &transaction, context.prefix };
	for (int attempt = 0;; attempt++) {
		int failure = 0;
		try {
			if (attempt > 0) {
				std::optional<std::string> landed = co_await writer.get(account_outcome_key(now, name));
				if (landed.has_value()) {
					word = landed.value();
					if (word == "ok") {
						SessionMachine session;
						co_await read_session(&writer, token_digest, &session);
						co_await read_account(&writer, session.account, &account);
					}
					break;
				}
			}
			DeviceGrantMachine grant;
			co_await read_device(&writer, digest, &grant);
			grant.plant_no_slow_down = context.plant == "device_no_slow_down";
			DeviceGrantMachine::Event poll;
			poll.kind = DeviceGrantMachine::EventKind::poll;
			poll.now = now;
			poll.has_client = has_client;
			poll.client = client;
			if (grant.state == DeviceGrantMachine::State::approved) {
				bool held = co_await read_account(&writer, grant.account, &account);
				poll.account_locked = !held || account.locked_at > 0;
			}
			// The rows are cleared as they stood when read: the machine's fields move as it decides.
			const DeviceGrantMachine before = grant;
			bool refused = false;
			for (const DeviceGrantMachine::Action& action : grant.handle_event(poll)) {
				switch (action.kind) {
				case DeviceGrantMachine::ActionKind::refuse:
					refused = true;
					word = action.text;
					break;
				case DeviceGrantMachine::ActionKind::write:
					write_device(&writer, digest, grant);
					break;
				case DeviceGrantMachine::ActionKind::clear:
					// The planted defect: a grant that was redeemed is still there to redeem.
					if (context.plant != "device_redeem_twice" || before.state != DeviceGrantMachine::State::approved) {
						clear_device(&writer, digest, before);
					}
					break;
				case DeviceGrantMachine::ActionKind::grant:
					write_new_session(&writer, token_digest, before.account, account_clock());
					break;
				case DeviceGrantMachine::ActionKind::answer:
					word = action.text;
					break;
				}
			}
			if (refused) {
				co_return device_error(word);
			}
			write_outcome(&writer, now, name, word);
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
	if (word != "ok") {
		co_return device_error(word);
	}
	co_return signed_in_response(context, account, token);
}

// A code as a person may type it: either case, with or without its dash.
inline std::string normal_user_code(std::string_view typed) {
	std::string code;
	for (char character : typed) {
		if (character >= 'a' && character <= 'z') {
			code += static_cast<char>(character - 'a' + 'A');
		} else if (character >= 'A' && character <= 'Z') {
			code += character;
		}
	}
	return code;
}

// `look` says which client a code belongs to; `approve` and `deny` decide it. All three are a signed-in
// person's, and all three find nothing in a code that is unknown, has run out, or is already decided.
inline Future<RouteResponse> serve_device_decision(AccountContext context,
                                                   HttpRequest request,
                                                   DeviceGrantMachine::EventKind kind) {
	RequestToken token = request_token(request);
	rapidjson::Document parameters;
	std::string typed;
	if (!request_parameters(request, parameters)) {
		co_return refuse_bad_request();
	}
	parameter_text(parameters, "user_code", typed);
	const std::string user_code = normal_user_code(typed);
	const std::string session_digest = account_token_digest(token.token);
	const std::string name = encode_hex(account_random_bytes(12));
	const int64_t now = account_clock();
	const int64_t grant_now = grant_clock(context);
	const bool writes = kind != DeviceGrantMachine::EventKind::look;
	DeviceGrantMachine grant;
	Transaction transaction(context.database);
	MapTransaction writer{ &transaction, context.prefix };
	for (int attempt = 0;; attempt++) {
		int failure = 0;
		try {
			if (attempt > 0 && writes) {
				std::optional<std::string> landed = co_await writer.get(account_outcome_key(now, name));
				if (landed.has_value()) {
					break;
				}
			}
			SessionMachine session;
			if (!token.token.empty()) {
				co_await read_session(&writer, session_digest, &session);
			}
			SessionMachine::Event read;
			read.kind = SessionMachine::EventKind::read;
			read.now = now;
			AccountRow account;
			bool signed_in = session.handle_event(read)[0].kind == SessionMachine::ActionKind::answer;
			if (signed_in) {
				bool held = co_await read_account(&writer, session.account, &account);
				signed_in = held && account.locked_at == 0;
			}
			if (!signed_in) {
				co_return refuse_unauthenticated(token);
			}
			std::optional<std::string> digest;
			if (!user_code.empty()) {
				std::optional<std::string> held = co_await writer.get(account_device_by_user_code_key(user_code));
				digest = std::move(held);
			}
			if (!digest.has_value()) {
				co_return refuse_not_found();
			}
			co_await read_device(&writer, digest.value(), &grant);
			grant.plant_approves_again = context.plant == "device_approve_twice";
			DeviceGrantMachine::Event event;
			event.kind = kind;
			event.now = grant_now;
			event.account = account.id;
			bool refused = false;
			bool changed = false;
			for (const DeviceGrantMachine::Action& action : grant.handle_event(event)) {
				refused = refused || action.kind == DeviceGrantMachine::ActionKind::refuse;
				changed = changed || action.kind == DeviceGrantMachine::ActionKind::write;
			}
			if (refused) {
				co_return refuse_not_found();
			}
			if (changed) {
				write_device(&writer, digest.value(), grant);
				write_outcome(&writer, now, name, "ok");
				co_await writer.commit();
			}
			break;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error.code();
		}
		co_await writer.onError(failure);
	}
	JsonObjectText data;
	if (!writes) {
		data.string("client_id", grant.client);
		data.string("expires_at", account_iso_time(grant.expires_at));
	}
	JsonObjectText body;
	body.json("data", data.done());
	RouteResponse response = json_response(200, body.done());
	response.headers.push_back(HttpHeader{ "Cache-Control", "no-store" });
	co_return response;
}

// The page a phone opens from the code a device shows. One document, with nothing fetched from elsewhere:
// it asks this host's own routes, and writes what they answer as text, never as markup.
inline const char* const DEVICE_PAGE =
    "<!doctype html>\n"
    "<html lang=\"en\">\n"
    "<head>\n"
    "<meta charset=\"utf-8\">\n"
    "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n"
    "<title>Approve a device</title>\n"
    "<style>\n"
    "body{font-family:system-ui,sans-serif;max-width:28rem;margin:2rem auto;padding:0 1rem}\n"
    "input,button{font-size:1.2rem;padding:.5rem;margin:.3rem 0;width:100%;box-sizing:border-box}\n"
    "#code{letter-spacing:.2em;text-transform:uppercase}\n"
    "</style>\n"
    "</head>\n"
    "<body>\n"
    "<h1>Approve a device</h1>\n"
    "<p id=\"say\">Enter the code the device shows.</p>\n"
    "<form id=\"ask\">\n"
    "<label>Code <input id=\"code\" autocomplete=\"off\" maxlength=\"9\" required></label>\n"
    "<button>Continue</button>\n"
    "</form>\n"
    "<form id=\"sign\" hidden>\n"
    "<label>Name or e-mail <input id=\"name\" autocomplete=\"username\" required></label>\n"
    "<label>Password <input id=\"password\" type=\"password\" autocomplete=\"current-password\" required></label>\n"
    "<button>Sign in</button>\n"
    "</form>\n"
    "<div id=\"decide\" hidden>\n"
    "<button id=\"approve\">Approve</button>\n"
    "<button id=\"deny\">Deny</button>\n"
    "</div>\n"
    "<script>\n"
    "const part = (name) => document.getElementById(name);\n"
    "const say = (text) => { part('say').textContent = text; };\n"
    "const show = (name) => { for (const each of ['ask', 'sign', 'decide']) part(each).hidden = each !== name; };\n"
    "const call = (method, path, body) => fetch('/api/v1' + path, {\n"
    "  method, credentials: 'same-origin',\n"
    "  headers: body ? { 'Content-Type': 'application/json' } : {},\n"
    "  body: body ? JSON.stringify(body) : undefined });\n"
    "let code = new URLSearchParams(location.search).get('user_code') || '';\n"
    "part('code').value = code;\n"
    "async function look() {\n"
    "  const answer = await call('GET', '/device?user_code=' + encodeURIComponent(code));\n"
    "  if (answer.status === 401 || answer.status === 403) { show('sign'); say('Sign in to approve ' + code + '.'); "
    "return; }\n"
    "  if (!answer.ok) { show('ask'); say('That code is not waiting. Check it and try again.'); return; }\n"
    "  const data = (await answer.json()).data;\n"
    "  show('decide'); say(data.client_id + ' asks to sign in as you, with the code ' + code + '.');\n"
    "}\n"
    "async function decide(path, done) {\n"
    "  const answer = await call('POST', path, { user_code: code });\n"
    "  show(''); say(answer.ok ? done : 'That code is no longer waiting.');\n"
    "}\n"
    "part('ask').addEventListener('submit', (event) => { event.preventDefault(); code = part('code').value; look(); "
    "});\n"
    "part('sign').addEventListener('submit', async (event) => {\n"
    "  event.preventDefault();\n"
    "  const answer = await call('POST', '/session',\n"
    "    { user: { username_or_email: part('name').value, password: part('password').value } });\n"
    "  if (answer.ok) { look(); } else { say('That name and password did not sign in.'); }\n"
    "});\n"
    "part('approve').addEventListener('click', () => decide('/device/approve', 'Approved. Go back to the device.'));\n"
    "part('deny').addEventListener('click', () => decide('/device/deny', 'Denied.'));\n"
    "if (code) look();\n"
    "</script>\n"
    "</body>\n"
    "</html>\n";

} // namespace spatial_fabric

#endif

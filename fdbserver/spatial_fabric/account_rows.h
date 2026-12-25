/*
 * account_rows.h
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

// The rows of an account, of its sessions and of a device grant: their keys under a hub's prefix and the
// JSON of their values (design/accounts.md has the table). A time is milliseconds of the Flow clock; in a
// key it is twenty decimal digits, so key order is time order.
//
// No row holds a password, a session token, a device code or anything a provider gave: a password is its
// derived key, and a token or a code of this host's is its digest.
#ifndef FDBSERVER_SPATIAL_FABRIC_ACCOUNT_ROWS_H
#define FDBSERVER_SPATIAL_FABRIC_ACCOUNT_ROWS_H

#include "fdbserver/netphys/RelEngine.h"
#include "fdbserver/spatial_fabric/account_machine.h"
#include "fdbserver/spatial_fabric/byte_text.h"
#include "fdbserver/spatial_fabric/http_route.h"
#include "fdbserver/spatial_fabric/login_machine.h"

#include "rapidjson/document.h"

#include <cstdint>
#include <cstdio>
#include <string>
#include <string_view>

namespace spatial_fabric {

inline std::string account_decimal(int64_t value) {
	char text[32];
	std::snprintf(text, sizeof(text), "%020llu", static_cast<unsigned long long>(value < 0 ? 0 : value));
	return text;
}

inline std::string account_row_key(std::string_view account) {
	return netphys::releng::encodeTuple({ "account", "row", account });
}
inline std::string account_by_username_key(std::string_view username) {
	return netphys::releng::encodeTuple({ "account", "by_username", username });
}
inline std::string account_by_email_key(std::string_view email) {
	return netphys::releng::encodeTuple({ "account", "by_email", to_lowercase(email) });
}
inline std::string account_persona_counter_key() {
	return netphys::releng::encodeTuple({ "account", "persona_counter" });
}
inline std::string account_session_key(std::string_view digest) {
	return netphys::releng::encodeTuple({ "account", "session", digest });
}
inline std::string account_session_index_prefix(std::string_view account) {
	return netphys::releng::encodeTuple({ "account", "session_by_account", account });
}
// In the order the sessions run out, so that a sweep finds the ones that have without reading the rest.
inline std::string account_session_index_key(std::string_view account, int64_t expires_at, std::string_view digest) {
	return netphys::releng::encodeTuple(
	    { "account", "session_by_account", account, account_decimal(expires_at), digest });
}
inline std::string account_password_attempt_prefix() {
	return netphys::releng::encodeTuple({ "account", "password_attempt" });
}
inline std::string account_password_attempt_key(int64_t window, std::string_view subject) {
	return netphys::releng::encodeTuple({ "account", "password_attempt", account_decimal(window), subject });
}
inline std::string account_device_key(std::string_view digest) {
	return netphys::releng::encodeTuple({ "account", "device", digest });
}
inline std::string account_device_by_user_code_key(std::string_view user_code) {
	return netphys::releng::encodeTuple({ "account", "device_by_user_code", user_code });
}
inline std::string account_device_by_expiry_prefix() {
	return netphys::releng::encodeTuple({ "account", "device_by_expiry" });
}
inline std::string account_device_by_expiry_key(int64_t expires_at, std::string_view digest) {
	return netphys::releng::encodeTuple({ "account", "device_by_expiry", account_decimal(expires_at), digest });
}
// The account that holds an identity: what a provider calls a person, under the provider's name.
inline std::string account_identity_key(std::string_view provider, std::string_view subject) {
	return netphys::releng::encodeTuple({ "account", "identity", provider, subject });
}
inline std::string account_identity_index_prefix(std::string_view account) {
	return netphys::releng::encodeTuple({ "account", "identity_by_account", account });
}
inline std::string account_identity_index_key(std::string_view account,
                                              std::string_view provider,
                                              std::string_view subject) {
	return netphys::releng::encodeTuple({ "account", "identity_by_account", account, provider, subject });
}
inline std::string account_login_key(std::string_view digest) {
	return netphys::releng::encodeTuple({ "account", "login_state", digest });
}
inline std::string account_login_by_code_key(std::string_view digest) {
	return netphys::releng::encodeTuple({ "account", "login_by_code", digest });
}
inline std::string account_login_by_expiry_prefix() {
	return netphys::releng::encodeTuple({ "account", "login_by_expiry" });
}
inline std::string account_login_by_expiry_key(int64_t expires_at, std::string_view digest) {
	return netphys::releng::encodeTuple({ "account", "login_by_expiry", account_decimal(expires_at), digest });
}
inline std::string account_outcome_prefix() {
	return netphys::releng::encodeTuple({ "account", "outcome" });
}
inline std::string account_outcome_key(int64_t now, std::string_view name) {
	return netphys::releng::encodeTuple({ "account", "outcome", account_decimal(now), name });
}

// Milliseconds since 1970 as ISO 8601 in UTC, to the second: what a client of the old service was sent.
inline std::string account_iso_time(int64_t milliseconds) {
	int64_t seconds = milliseconds / 1000;
	int64_t days = seconds / 86400;
	int64_t second_of_day = seconds % 86400;
	// Days to a civil date, by the era of 400 years that begins on 1 March.
	days += 719468;
	int64_t era = days / 146097;
	int64_t day_of_era = days - era * 146097;
	int64_t year_of_era = (day_of_era - day_of_era / 1460 + day_of_era / 36524 - day_of_era / 146096) / 365;
	int64_t day_of_year = day_of_era - (365 * year_of_era + year_of_era / 4 - year_of_era / 100);
	int64_t month_from_march = (5 * day_of_year + 2) / 153;
	int64_t day = day_of_year - (153 * month_from_march + 2) / 5 + 1;
	int64_t month = month_from_march < 10 ? month_from_march + 3 : month_from_march - 9;
	int64_t year = year_of_era + era * 400 + (month <= 2 ? 1 : 0);
	char text[40];
	std::snprintf(text,
	              sizeof(text),
	              "%04lld-%02lld-%02lldT%02lld:%02lld:%02lldZ",
	              static_cast<long long>(year),
	              static_cast<long long>(month),
	              static_cast<long long>(day),
	              static_cast<long long>(second_of_day / 3600),
	              static_cast<long long>(second_of_day / 60 % 60),
	              static_cast<long long>(second_of_day % 60));
	return text;
}

struct PasswordRecord {
	std::string scheme;
	int iterations = 0;
	std::string salt; // bytes
	std::string key; // bytes
};

struct AccountRow {
	std::string id;
	std::string username;
	std::string email;
	std::string display_name;
	int64_t persona = 0;
	PasswordRecord password;
	int64_t locked_at = 0; // 0: not locked
	int64_t email_confirmed_at = 0; // 0: not confirmed
	bool email_notifications = false;
	int64_t created_at = 0;
	bool is_admin = false;
	bool can_upload_avatars = false;
	bool can_upload_maps = false;
	bool can_upload_props = false;
	bool can_upload_shared_files = false;
};

inline bool row_text(const rapidjson::Value& object, const char* name, std::string& text) {
	rapidjson::Value::ConstMemberIterator member = object.FindMember(name);
	if (member == object.MemberEnd() || !member->value.IsString()) {
		return false;
	}
	text.assign(member->value.GetString(), member->value.GetStringLength());
	return true;
}

inline int64_t row_integer(const rapidjson::Value& object, const char* name, int64_t otherwise) {
	rapidjson::Value::ConstMemberIterator member = object.FindMember(name);
	int64_t integer = 0;
	if (member == object.MemberEnd() || !member->value.IsNumber() ||
	    !js_safe_integer(member->value.GetDouble(), integer)) {
		return otherwise;
	}
	return integer;
}

inline bool row_boolean(const rapidjson::Value& object, const char* name) {
	rapidjson::Value::ConstMemberIterator member = object.FindMember(name);
	return member != object.MemberEnd() && member->value.IsTrue();
}

inline std::string canonical_row(const JsonObjectText& object) {
	std::string written;
	canonical_json(object.done(), written);
	return written;
}

inline std::string encode_account_row(const AccountRow& account) {
	JsonObjectText password;
	password.string("scheme", account.password.scheme);
	password.integer("iterations", account.password.iterations);
	password.string("salt", encode_base64(account.password.salt, true, false));
	password.string("key", encode_base64(account.password.key, true, false));
	JsonObjectText privileges;
	privileges.boolean("is_admin", account.is_admin);
	privileges.boolean("can_upload_avatars", account.can_upload_avatars);
	privileges.boolean("can_upload_maps", account.can_upload_maps);
	privileges.boolean("can_upload_props", account.can_upload_props);
	privileges.boolean("can_upload_shared_files", account.can_upload_shared_files);
	JsonObjectText object;
	object.string("id", account.id);
	object.string("username", account.username);
	object.string("email", account.email);
	object.string("display_name", account.display_name);
	object.integer("persona", account.persona);
	object.json("password", password.done());
	object.integer("locked_at", account.locked_at);
	object.integer("email_confirmed_at", account.email_confirmed_at);
	object.boolean("email_notifications", account.email_notifications);
	object.integer("created_at", account.created_at);
	object.json("privileges", privileges.done());
	return canonical_row(object);
}

inline bool decode_account_row(std::string_view text, AccountRow& account) {
	rapidjson::Document document;
	document.Parse<JAVASCRIPT_PARSE>(text.data(), text.size());
	if (document.HasParseError() || !document.IsObject()) {
		return false;
	}
	rapidjson::Value::ConstMemberIterator password = document.FindMember("password");
	rapidjson::Value::ConstMemberIterator privileges = document.FindMember("privileges");
	std::string salt;
	std::string key;
	if (!row_text(document, "id", account.id) || !row_text(document, "username", account.username) ||
	    !row_text(document, "email", account.email) || !row_text(document, "display_name", account.display_name) ||
	    password == document.MemberEnd() || !password->value.IsObject() || privileges == document.MemberEnd() ||
	    !privileges->value.IsObject() || !row_text(password->value, "scheme", account.password.scheme) ||
	    !row_text(password->value, "salt", salt) || !row_text(password->value, "key", key) ||
	    !decode_base64(salt, true, account.password.salt) || !decode_base64(key, true, account.password.key)) {
		return false;
	}
	account.password.iterations = static_cast<int>(row_integer(password->value, "iterations", 0));
	account.persona = row_integer(document, "persona", 0);
	account.locked_at = row_integer(document, "locked_at", 0);
	account.email_confirmed_at = row_integer(document, "email_confirmed_at", 0);
	account.email_notifications = row_boolean(document, "email_notifications");
	account.created_at = row_integer(document, "created_at", 0);
	account.is_admin = row_boolean(privileges->value, "is_admin");
	account.can_upload_avatars = row_boolean(privileges->value, "can_upload_avatars");
	account.can_upload_maps = row_boolean(privileges->value, "can_upload_maps");
	account.can_upload_props = row_boolean(privileges->value, "can_upload_props");
	account.can_upload_shared_files = row_boolean(privileges->value, "can_upload_shared_files");
	return account.persona > 0;
}

inline std::string encode_session_row(const SessionMachine& session) {
	JsonObjectText object;
	object.string("account", session.account);
	object.string("state", session.state == SessionMachine::State::renewed ? "renewed" : "live");
	object.integer("expires_at", session.expires_at);
	object.integer("created_at", session.created_at);
	return canonical_row(object);
}

// A row that does not read is no session.
inline void decode_session_row(std::string_view text, SessionMachine& session) {
	rapidjson::Document document;
	document.Parse<JAVASCRIPT_PARSE>(text.data(), text.size());
	std::string state;
	session.state = SessionMachine::State::none;
	if (document.HasParseError() || !document.IsObject() || !row_text(document, "account", session.account) ||
	    !row_text(document, "state", state)) {
		return;
	}
	session.expires_at = row_integer(document, "expires_at", 0);
	session.created_at = row_integer(document, "created_at", 0);
	if (state == "live") {
		session.state = SessionMachine::State::live;
	} else if (state == "renewed") {
		session.state = SessionMachine::State::renewed;
	}
}

inline std::string encode_device_row(const DeviceGrantMachine& grant) {
	JsonObjectText object;
	object.string("user_code", grant.user_code);
	object.string("client_id", grant.client);
	object.string("state",
	              grant.state == DeviceGrantMachine::State::approved ? "approved"
	              : grant.state == DeviceGrantMachine::State::denied ? "denied"
	                                                                 : "pending");
	object.string("account", grant.account);
	object.integer("interval", grant.interval_seconds);
	object.integer("polled_at", grant.polled_at);
	object.integer("expires_at", grant.expires_at);
	return canonical_row(object);
}

inline void decode_device_row(std::string_view text, DeviceGrantMachine& grant) {
	rapidjson::Document document;
	document.Parse<JAVASCRIPT_PARSE>(text.data(), text.size());
	std::string state;
	grant.state = DeviceGrantMachine::State::none;
	if (document.HasParseError() || !document.IsObject() || !row_text(document, "user_code", grant.user_code) ||
	    !row_text(document, "client_id", grant.client) || !row_text(document, "account", grant.account) ||
	    !row_text(document, "state", state)) {
		return;
	}
	grant.interval_seconds = row_integer(document, "interval", DEVICE_GRANT_INTERVAL_SECONDS);
	grant.polled_at = row_integer(document, "polled_at", -1);
	grant.expires_at = row_integer(document, "expires_at", 0);
	if (state == "pending") {
		grant.state = DeviceGrantMachine::State::pending;
	} else if (state == "approved") {
		grant.state = DeviceGrantMachine::State::approved;
	} else if (state == "denied") {
		grant.state = DeviceGrantMachine::State::denied;
	}
}

inline std::string encode_login_row(const LoginMachine& login) {
	const char* state = login.state == LoginMachine::State::claimed  ? "claimed"
	                    : login.state == LoginMachine::State::handed ? "handed"
	                                                                 : "waiting";
	JsonObjectText object;
	object.string("provider", login.provider);
	object.string("state", state);
	object.boolean("native", login.native);
	object.string("proof", login.proof);
	object.string("asker", login.asker);
	object.string("account", login.account);
	object.string("claim", login.claim);
	object.string("verifier", login.verifier);
	object.integer("port", login.port);
	object.integer("expires_at", login.expires_at);
	return canonical_row(object);
}

inline void decode_login_row(std::string_view text, LoginMachine& login) {
	rapidjson::Document document;
	document.Parse<JAVASCRIPT_PARSE>(text.data(), text.size());
	std::string state;
	login.state = LoginMachine::State::none;
	if (document.HasParseError() || !document.IsObject() || !row_text(document, "provider", login.provider) ||
	    !row_text(document, "state", state) || !row_text(document, "proof", login.proof) ||
	    !row_text(document, "asker", login.asker) || !row_text(document, "account", login.account) ||
	    !row_text(document, "claim", login.claim) || !row_text(document, "verifier", login.verifier)) {
		return;
	}
	login.native = row_boolean(document, "native");
	login.port = static_cast<int>(row_integer(document, "port", 0));
	login.expires_at = row_integer(document, "expires_at", 0);
	if (state == "waiting") {
		login.state = LoginMachine::State::waiting;
	} else if (state == "claimed") {
		login.state = LoginMachine::State::claimed;
	} else if (state == "handed") {
		login.state = LoginMachine::State::handed;
	}
}

// The account as its owner is sent it. What the old service kept and this one does not yet is null.
inline std::string account_ruleset_json(const AccountRow& account) {
	JsonObjectText ruleset;
	ruleset.boolean("is_admin", account.is_admin);
	ruleset.boolean("can_upload_avatars", account.can_upload_avatars);
	ruleset.boolean("can_upload_maps", account.can_upload_maps);
	ruleset.boolean("can_upload_props", account.can_upload_props);
	return ruleset.done();
}

inline std::string account_user_json(const AccountRow& account) {
	JsonObjectText user;
	user.string("id", account.id);
	user.string("username", account.username);
	user.string("display_name", account.display_name);
	user.null("icon");
	user.null("banner");
	user.null("biography");
	user.string("status", "offline");
	user.null("status_message");
	// A provider may give no address, and none is made up.
	if (account.email.empty()) {
		user.null("email");
	} else {
		user.string("email", account.email);
	}
	if (account.email_confirmed_at > 0) {
		user.string("email_confirmed_at", account_iso_time(account.email_confirmed_at));
	} else {
		user.null("email_confirmed_at");
	}
	user.boolean("email_notifications", account.email_notifications);
	user.json("user_privilege_ruleset", account_ruleset_json(account));
	user.string("created_at", account_iso_time(account.created_at));
	return user.done();
}

} // namespace spatial_fabric

#endif

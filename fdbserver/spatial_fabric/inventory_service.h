/*
 * inventory_service.h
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

// A person's inventory: the things and the logic that are theirs, as rows on their account
// (layers/vsekaiCommons/design/inventory.md). An entry holds no content. It names it, by the content address,
// and says where it is fetched from, so what many people hold is kept once.
//
// Who may read an entry and who may take it out is the rule inventory_may's to say, asked in the transaction
// that acts on the answer. An entry the rule says nothing of is answered as one that is not there, so nobody
// learns of another's.
//
// The rows, under the map's prefix; the fact is what the rule reads:
//
//   ("account", "inventory", account, entry)   the entry, JSON
//   inventory_owner(Entry, Account)            whose it is
#ifndef FDBSERVER_SPATIAL_FABRIC_INVENTORY_SERVICE_H
#define FDBSERVER_SPATIAL_FABRIC_INVENTORY_SERVICE_H

#include "fdbserver/netphys/RelEngine.h"
#include "fdbserver/spatial_fabric/account_service.h"
#include "fdbserver/spatial_fabric/map_rules.h"

#include "flow/flow.h"

#include <cstdint>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace spatial_fabric {

constexpr int INVENTORY_PAGE = 100; // entries in one answer; the rest are asked for from its `next`
constexpr size_t INVENTORY_ENTRY_BYTES = 90000; // under the cluster's own limit on a value
constexpr int INVENTORY_RULE_FUEL = 1000;

struct InventoryEntry {
	std::string id;
	std::string owner; // an account
	std::string name;
	std::string kind; // "thing" or "logic"
	std::string content_address; // SHA-512/256 of the content's casync index, lowercase hexadecimal
	std::string source; // where a client gets it by a plain GET; empty when it is not said
	std::string picture; // the content address of a small picture; empty for none
	int64_t created_at = 0;
};

inline std::string inventory_entry_key(std::string_view account, std::string_view entry) {
	return netphys::releng::encodeTuple({ "account", "inventory", account, entry });
}
inline std::string inventory_prefix(std::string_view account) {
	return netphys::releng::encodeTuple({ "account", "inventory", account });
}

inline std::string encode_inventory_entry(const InventoryEntry& entry) {
	JsonObjectText object;
	object.string("id", entry.id);
	object.string("name", entry.name);
	object.string("kind", entry.kind);
	object.string("content_address", entry.content_address);
	object.string("source", entry.source);
	object.string("picture", entry.picture);
	object.integer("created_at", entry.created_at);
	return canonical_row(object);
}

inline bool decode_inventory_entry(std::string_view text, InventoryEntry& entry) {
	rapidjson::Document document;
	document.Parse<JAVASCRIPT_PARSE>(text.data(), text.size());
	entry.created_at = document.HasParseError() || !document.IsObject() ? 0 : row_integer(document, "created_at", 0);
	return !document.HasParseError() && document.IsObject() && row_text(document, "id", entry.id) &&
	       row_text(document, "name", entry.name) && row_text(document, "kind", entry.kind) &&
	       row_text(document, "content_address", entry.content_address) && row_text(document, "source", entry.source) &&
	       row_text(document, "picture", entry.picture);
}

inline std::string inventory_entry_json(const InventoryEntry& entry) {
	JsonObjectText object;
	object.string("id", entry.id);
	object.string("name", entry.name);
	object.string("kind", entry.kind);
	object.string("content_address", entry.content_address);
	if (entry.source.empty()) {
		object.null("source");
	} else {
		object.string("source", entry.source);
	}
	if (entry.picture.empty()) {
		object.null("picture");
	} else {
		object.string("picture", entry.picture);
	}
	object.string("created_at", account_iso_time(entry.created_at));
	return object.done();
}

// 32 bytes as lowercase hexadecimal: one address has one spelling, so equal content is seen to be equal.
inline bool is_content_address(std::string_view text) {
	return text.size() == 64 && text.find_first_not_of("0123456789abcdef") == std::string_view::npos;
}

// Reads the entry a request gives. False when it is not one.
inline bool inventory_entry_given(const rapidjson::Document& parameters, InventoryEntry& entry) {
	if (!parameter_text(parameters, "name", entry.name) || !parameter_text(parameters, "kind", entry.kind) ||
	    !parameter_text(parameters, "content_address", entry.content_address)) {
		return false;
	}
	const bool has_source = parameter_text(parameters, "source", entry.source);
	const bool has_picture = parameter_text(parameters, "picture", entry.picture);
	return !entry.name.empty() && (entry.kind == "thing" || entry.kind == "logic") &&
	       is_content_address(entry.content_address) && (!has_picture || is_content_address(entry.picture)) &&
	       (!has_source || entry.source.rfind("https://", 0) == 0);
}

inline RouteResponse inventory_response(std::string body) {
	RouteResponse response = json_response(200, std::move(body));
	response.headers.push_back(HttpHeader{ "Cache-Control", "no-store" });
	return response;
}

inline RouteResponse inventory_entry_response(const InventoryEntry& entry) {
	JsonObjectText body;
	body.json("data", inventory_entry_json(entry));
	return inventory_response(body.done());
}

// Whether the rules let an account do this with an entry. A search that was cut short allows nothing.
inline Future<bool> inventory_may(MapTransaction* reader, std::string account, std::string entry, std::string act) {
	const std::vector<std::optional<std::string>> asked = { account, entry, act };
	std::vector<std::vector<std::string>> solutions;
	bool complete = false;
	co_await netphys::RelEngine<MapTransaction>::queryComplete(
	    *reader, "inventory_may", asked, solutions, complete, INVENTORY_RULE_FUEL);
	co_return complete && !solutions.empty();
}

// The account an entry is on, or empty.
inline Future<std::string> inventory_owner(MapTransaction* reader, std::string entry) {
	const std::string prefix = netphys::releng::encodeTuple({ "edb", "inventory_owner", entry });
	netphys::RangeResult rows = co_await reader->getRange(prefix, netphys::releng::strinc(prefix), 1);
	co_return rows.empty() ? std::string() : netphys::releng::decodeTrailingElement(rows.front().key, prefix);
}

// What an inventory route does once it knows who asks. One request is one transaction, and what a request that
// writes will need (an entry's id, the request's name) is drawn before its first attempt.
enum class InventoryAct { list, add, read, take };

inline Future<RouteResponse> serve_inventory(AccountContext context,
                                             HttpRequest request,
                                             InventoryAct act,
                                             std::string entry_id) {
	const RequestToken token = request_token(request);
	rapidjson::Document parameters;
	if (!request_parameters(request, parameters)) {
		co_return refuse_bad_request();
	}
	InventoryEntry given;
	const bool usable = act != InventoryAct::add || inventory_entry_given(parameters, given);
	std::string after;
	parameter_text(parameters, "after", after);
	const std::string request_name = encode_hex(account_random_bytes(12));
	const int64_t now = account_clock();
	given.id = account_random_identifier();
	given.created_at = now;

	Transaction transaction(context.database);
	MapTransaction writer{ &transaction, context.prefix };
	for (int attempt = 0;; attempt++) {
		int failure = 0;
		try {
			SessionLookup lookup = co_await read_session_of_token(&writer, token.token, account_clock());
			if (!lookup.found || lookup.account.locked_at > 0) {
				co_return refuse_unauthenticated(token);
			}
			const std::string account = lookup.account.id;
			if (!usable) {
				co_return refuse_bad_request();
			}
			if (attempt > 0 && (act == InventoryAct::add || act == InventoryAct::take)) {
				// The last attempt's commit may have landed: its outcome is then the entry it added or took.
				std::optional<std::string> landed = co_await writer.get(account_outcome_key(now, request_name));
				InventoryEntry done;
				if (landed.has_value() && decode_inventory_entry(landed.value(), done)) {
					co_return inventory_entry_response(done);
				}
			}
			if (act == InventoryAct::list) {
				const std::string prefix = inventory_prefix(account);
				const std::string begin = after.empty() ? prefix : inventory_entry_key(account, after) + '\0';
				netphys::RangeResult rows =
				    co_await writer.getRange(begin, netphys::releng::strinc(prefix), INVENTORY_PAGE + 1);
				std::string entries = "[";
				std::string last;
				for (size_t place = 0; place < rows.size() && place < INVENTORY_PAGE; place++) {
					InventoryEntry entry;
					if (!decode_inventory_entry(rows[place].value, entry)) {
						co_return json_refusal(500, "An entry could not be read", "internal");
					}
					entries += (place == 0 ? "" : ",") + inventory_entry_json(entry);
					last = entry.id;
				}
				JsonObjectText body;
				body.json("data", entries + "]");
				if (rows.size() > INVENTORY_PAGE) {
					body.string("next", last);
				} else {
					body.null("next");
				}
				co_return inventory_response(body.done());
			}
			if (act == InventoryAct::add) {
				const std::string row = encode_inventory_entry(given);
				if (row.size() > INVENTORY_ENTRY_BYTES) {
					co_return refuse_bad_request();
				}
				std::vector<MapRow> facts;
				append_map_fact(facts, "inventory_owner", given.id, account);
				for (const MapRow& fact : facts) {
					writer.set(fact.key, fact.value);
				}
				writer.set(inventory_entry_key(account, given.id), row);
				write_outcome(&writer, now, request_name, row);
				// The planted defect: the entry is acknowledged and was never committed.
				if (context.plant != "inventory_uncommitted") {
					co_await writer.commit();
				}
				co_return inventory_entry_response(given);
			}
			bool allowed =
			    co_await inventory_may(&writer, account, entry_id, act == InventoryAct::take ? "take" : "read");
			std::string owner = co_await inventory_owner(&writer, entry_id);
			std::optional<std::string> row = co_await writer.get(inventory_entry_key(owner, entry_id));
			InventoryEntry entry;
			if (!allowed || !row.has_value() || !decode_inventory_entry(row.value(), entry)) {
				co_return refuse_not_found();
			}
			if (act == InventoryAct::take) {
				std::vector<MapRow> facts;
				append_map_fact(facts, "inventory_owner", entry_id, owner);
				for (const MapRow& fact : facts) {
					writer.clear(fact.key);
				}
				writer.clear(inventory_entry_key(owner, entry_id));
				write_outcome(&writer, now, request_name, row.value());
				co_await writer.commit();
			}
			co_return inventory_entry_response(entry);
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error.code();
		}
		co_await writer.onError(failure);
	}
}

} // namespace spatial_fabric

#endif

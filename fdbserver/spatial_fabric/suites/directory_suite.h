/*
 * directory_suite.h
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

// The gate's `directory` suite: a zone is a map object, and a reader of the map learns from it which zone to
// join and where. The person walks the map over the real carrier as any client does; the zones' authorities
// announce themselves and are lost.
//
// Plants: `map_guest_any_zone.elf`, a guest that takes an object naming no zone for one that names zone 0;
// `announcement_forever`, rules whose directory_open leaves out the comparison of the times.
#ifndef FDBSERVER_SPATIAL_FABRIC_SUITES_DIRECTORY_SUITE_H
#define FDBSERVER_SPATIAL_FABRIC_SUITES_DIRECTORY_SUITE_H

#include "fdbserver/spatial_fabric/directory_service.h"
#include "fdbserver/spatial_fabric/suites/accounts_suite.h"

#include <string>
#include <vector>

namespace spatial_fabric {

// The model's rules for one predicate with one condition left out of each: how a gate plants a rule that no
// longer asks what it should.
inline std::vector<MapRow> rules_without(const std::string& predicate, const std::string& condition) {
	std::vector<MapRow> changed;
	const std::string of_predicate = netphys::releng::encodeTuple({ "rule", predicate });
	for (const MapRow& row : map_rule_rows()) {
		netphys::releng::Rule rule;
		if (row.key.rfind(of_predicate, 0) != 0 || !netphys::releng::deserializeRule(row.value, rule)) {
			continue;
		}
		const size_t conditions = rule.body.size();
		std::erase_if(rule.body,
		              [&condition](const netphys::releng::Literal& literal) { return literal.predicate == condition; });
		if (rule.body.size() != conditions) {
			changed.push_back(MapRow{ row.key, netphys::releng::serializeRule(rule) });
		}
	}
	return changed;
}

inline std::string thing_open_data(const std::string& name, const std::string& reference) {
	const std::string stool = "/objects/stool.glb";
	std::string data = expected_open_data(name);
	return data.replace(data.find(stool), stool.size(), reference);
}

// A thing opened under the map's root by the administrator, with this resource reference. Returns its index.
inline Future<int64_t> open_referring_thing(Database database,
                                            std::string prefix,
                                            const std::vector<uint8_t>* guest,
                                            std::string name,
                                            std::string reference) {
	MapOutcome outcome = co_await act_on_map(
	    database, prefix, guest, "RMRoot:rmpobject_open", thing_open_data(name, reference), 1, MapLimits());
	rapidjson::Document document;
	document.Parse<JAVASCRIPT_PARSE>(outcome.result.data(), outcome.result.size());
	if (!document.IsObject() || !document.HasMember("aResultSet") || document["aResultSet"].Empty() ||
	    document["aResultSet"][0].Empty() || !document["aResultSet"][0][0].HasMember("twRMPObjectIx")) {
		co_return 0;
	}
	co_return document["aResultSet"][0][0]["twRMPObjectIx"].GetInt64();
}

inline Future<std::string> ask_directory(MapHub* hub, std::string object) {
	HttpAnswer answer = co_await ask_http(hub, "GET", "/api/v1/directory/" + object, {}, "");
	co_return std::to_string(answer.status) + " " + answer.body;
}

inline ZoneAnnouncement scripted_zone(uint32_t zone, const std::string& holder, int64_t lease) {
	ZoneAnnouncement announcement;
	announcement.zone = zone;
	announcement.holder = holder;
	announcement.lease = lease;
	announcement.url = "https://" + holder + ".test:4433/zone";
	announcement.certificate_hash = std::string(64, 'a');
	return announcement;
}

inline std::string joined(uint32_t zone, const std::string& holder) {
	return "200 {\"zone\":\"" + std::to_string(zone) + "\",\"address\":{\"certificate_hash\":\"" +
	       std::string(64, 'a') + "\",\"url\":\"https://" + holder + ".test:4433/zone\"}}";
}

inline Future<Void> run_directory_suite(Database database,
                                        const std::vector<uint8_t>* guest,
                                        std::string plant,
                                        GateReport* report) {
	const std::string prefix = "directory/";
	const std::string no_zone = "404 {\"message\":\"The object names no zone\",\"code\":\"no_zone\"}";
	const std::string closed = "503 {\"message\":\"The zone is not open\",\"code\":\"zone_closed\"}";
	MapHub hub;
	set_up_accounts_hub(&hub, database, prefix, guest, plant);
	MapHub second;
	set_up_accounts_hub(&second, database, prefix, guest, plant);
	co_await seed_map(database, prefix, guest, "{}");
	if (plant == "announcement_forever") {
		co_await put_map_rows(database, prefix, rules_without("directory_open", "lt"));
	}

	const int64_t world = co_await open_referring_thing(database, prefix, guest, "world", "zone:7777");
	const int64_t other = co_await open_referring_thing(database, prefix, guest, "other", "zone:7778");
	const int64_t statue = co_await open_referring_thing(database, prefix, guest, "statue", "action://statue.glb");
	report->check("the zones and a statue are map objects", world > 0 && other > 0 && statue > 0);
	const std::string world_path = "73/" + std::to_string(world);

	// ---- a zone nobody holds, then one that is held ---------------------------------------------------------
	report->check_text("a zone nobody has announced is not open", co_await ask_directory(&hub, world_path), closed);
	PromiseStream<ZoneAnnouncer::Event> first_mailbox;
	Future<Void> first = run_zone_announcer(database, prefix, scripted_zone(7777, "first", 1), first_mailbox);
	// Zone 0 is open too: it is where an object that names no zone would lead, were it let.
	PromiseStream<ZoneAnnouncer::Event> zero_mailbox;
	Future<Void> zero = run_zone_announcer(database, prefix, scripted_zone(0, "zero", 1), zero_mailbox);
	co_await delay(2.0);
	{
		PipeConnection connection(&hub, "reader", SessionOptions());
		PipeClient reader(&connection);
		bool up = co_await connect_pipe_client(&reader);
		report->check("a reader connects", up);
		std::string walked = co_await ask_over_pipe(&reader, "RMRoot:update", "{\"twRMRootIx\":1}");
		report->check("a reader of the map finds the object, and the zone it names, under the root",
		              walked.find("\\\"sReference\\\":\\\"zone:7777\\\"") != std::string::npos);
		report->check_text("and is told the zone and the address to join",
		                   co_await ask_directory(&hub, world_path),
		                   joined(7777, "first"));
		report->check_text("by any hub of the map", co_await ask_directory(&second, world_path), joined(7777, "first"));
		std::string asked =
		    co_await ask_over_pipe(&reader, "msf:directory_join", "{\"wClass\":73,\"twObjectIx\":1,\"tmNow\":0}");
		report->check_text("the host's own read is not a socket's to ask", asked, "{\"nResult\":-1}");
	}

	// ---- what is not joined -----------------------------------------------------------------------------------
	report->check_text("a map object that names no zone is refused",
	                   co_await ask_directory(&hub, "73/" + std::to_string(statue)),
	                   no_zone);
	const char* not_zones[] = { "",          "zone:",      "zone:7777x",
		                        "zone:-1",   "zone:07777", "zone:4294967296",
		                        "ZONE:7777", "zone:7777 ", "https://zone:7777" };
	bool all_refused = true;
	int number = 0;
	for (const char* reference : not_zones) {
		const int64_t index =
		    co_await open_referring_thing(database, prefix, guest, "near" + std::to_string(number++), reference);
		std::string answer = co_await ask_directory(&hub, "73/" + std::to_string(index));
		all_refused = all_refused && index > 0 && answer == no_zone;
	}
	report->control("nor does a reference that is almost a zone's name one", all_refused);
	report->check_text("an object that is not there",
	                   co_await ask_directory(&hub, "73/999"),
	                   "404 {\"message\":\"No such object\",\"code\":\"not_found\"}");
	std::string garbled = co_await ask_directory(&hub, "73/5x");
	report->check("an index that is no number is a bad request", garbled.rfind("400 ", 0) == 0);
	report->check_text(
	    "a zone whose authority never came", co_await ask_directory(&hub, "73/" + std::to_string(other)), closed);

	// ---- an authority that is lost, and the one that follows it -----------------------------------------------
	co_await delay(60.0);
	report->check_text("a zone stays open for as long as it is announced",
	                   co_await ask_directory(&hub, world_path),
	                   joined(7777, "first"));
	first.cancel();
	co_await delay(2.0 * static_cast<double>(ZONE_ANNOUNCEMENT_LIFETIME) / 1000.0);
	report->check_text("a zone whose authority is lost is not open", co_await ask_directory(&hub, world_path), closed);
	PromiseStream<ZoneAnnouncer::Event> next_mailbox;
	Future<Void> next = run_zone_announcer(database, prefix, scripted_zone(7777, "next", 2), next_mailbox);
	co_await delay(2.0);
	report->check_text(
	    "it is joined at the authority that follows", co_await ask_directory(&hub, world_path), joined(7777, "next"));
	bool late = co_await announce_zone(database, prefix, scripted_zone(7777, "first", 1), false);
	bool same_lease = co_await announce_zone(database, prefix, scripted_zone(7777, "third", 2), false);
	report->control("the holder of an earlier lease does not take it back", !late);
	report->control("nor does another under the same lease", !same_lease);
	report->check_text("and changes nothing by asking", co_await ask_directory(&hub, world_path), joined(7777, "next"));
	KeyValues addresses =
	    co_await read_map_keys(database, prefix, netphys::releng::encodeTuple({ "edb", "directory_at", "7777" }));
	report->check("a zone has one address, whoever held it before", addresses.size() == 1);
	next_mailbox.send(ZoneAnnouncer::Event{ ZoneAnnouncer::EventKind::leave, true });
	co_await next;
	report->check_text("an authority that leaves closes its zone", co_await ask_directory(&hub, world_path), closed);
	late = co_await announce_zone(database, prefix, scripted_zone(7777, "first", 1), false);
	report->control("and an earlier lease does not open it again", !late);

	// ---- the map decides -----------------------------------------------------------------------------------
	PromiseStream<ZoneAnnouncer::Event> other_mailbox;
	Future<Void> other_authority = run_zone_announcer(database, prefix, scripted_zone(7778, "other", 1), other_mailbox);
	co_await delay(2.0);
	co_await act_on_map(database,
	                    prefix,
	                    guest,
	                    "RMPObject:resource",
	                    "{\"twRMPObjectIx\":" + std::to_string(world) +
	                        ",\"Resource_qwResource\":0,\"Resource_sName\":\"\",\"Resource_sReference\":\"zone:7778\"}",
	                    1,
	                    MapLimits());
	report->check_text("an object that is given another zone leads to that one",
	                   co_await ask_directory(&hub, world_path),
	                   joined(7778, "other"));
	other_authority.cancel();
	zero.cancel();
	co_return;
}

} // namespace spatial_fabric

#endif

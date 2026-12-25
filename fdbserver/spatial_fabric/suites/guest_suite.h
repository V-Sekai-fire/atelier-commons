/*
 * guest_suite.h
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

// The map guest, run by the host on the interpreter against the cluster, judged by the texts in
// expected_texts.h.
//
// Planted controls: an action that answers with errors must leave the map's keys as they were; a persona
// with no admin fact is refused; with the rule that grants writing removed even the admin is refused; a
// rules search starved of fuel must fail the action rather than read as a refusal or a pass; a guest out
// of instructions or calls, and a truncated guest, each fail and write nothing.
#ifndef FDBSERVER_SPATIAL_FABRIC_SUITES_GUEST_SUITE_H
#define FDBSERVER_SPATIAL_FABRIC_SUITES_GUEST_SUITE_H

#include "fdbserver/spatial_fabric/expected_texts.h"
#include "fdbserver/spatial_fabric/suites/gate_support.h"

namespace spatial_fabric {

// The map's keys with the kept answers left out: those record that an action ran, not what the map holds.
inline Future<KeyValues> map_contents(Database database, std::string prefix) {
	KeyValues all = co_await read_map_keys(database, prefix, "");
	std::string kept = netphys::releng::encodeTuple({ "msf", "done" });
	KeyValues contents;
	for (std::pair<std::string, std::string>& row : all) {
		if (row.first.rfind(kept, 0) != 0) {
			contents.push_back(std::move(row));
		}
	}
	co_return contents;
}

inline std::string value_of(const KeyValues& contents, const std::string& key) {
	for (const std::pair<std::string, std::string>& row : contents) {
		if (row.first == key) {
			return row.second;
		}
	}
	return std::string("(no such key)");
}

// The text of the map's nth event, counted from one in the order the cluster committed them.
inline std::string event_at(const KeyValues& contents, size_t number) {
	const std::string log = map_event_log_prefix();
	size_t seen = 0;
	for (const std::pair<std::string, std::string>& row : contents) {
		if (row.first.size() == log.size() + 12 && row.first.compare(0, log.size(), log) == 0 && ++seen == number) {
			return row.second;
		}
	}
	return std::string();
}

// A row of a layout the guest does not know is refused with a message and is left as it is, whatever is asked of it.
// Before this was held, a row from an older map was read as nonsense and written back as that.
inline Future<Void> check_row_layouts(Database database,
                                      std::string prefix,
                                      const std::vector<uint8_t>* guest,
                                      GateReport* report) {
	const std::string refused = expected_error(100, "A stored row has a layout this map does not know");
	co_await seed_map(database, prefix, guest, "{}");
	co_await act_on_map(database, prefix, guest, "RMRoot:rmpobject_open", expected_open_data("Stool"), 1, MapLimits());
	struct Row {
		const char* object_class;
		const char* read;
		const char* write;
		std::string stored;
	};
	std::vector<Row> rows = {
		{ "70",
		  "RMRoot:update {\"twRMRootIx\":1}",
		  "RMRoot:name {\"twRMRootIx\":1,\"Name_wsRMRootId\":\"Other\"}",
		  "" },
		{ "73",
		  "RMPObject:update {\"twRMPObjectIx\":1}",
		  "RMPObject:name {\"twRMPObjectIx\":1,\"Name_wsRMPObjectId\":\"Other\"}",
		  "" },
		// No object of these two is opened here: a row of nothing but zeros is as unknown as any.
		{ "71",
		  "RMCObject:update {\"twRMCObjectIx\":1}",
		  "RMCObject:name {\"twRMCObjectIx\":1,\"Name_wsRMCObjectId\":\"Other\"}",
		  std::string(400, '\0') },
		{ "72",
		  "RMTObject:update {\"twRMTObjectIx\":1}",
		  "RMTObject:name {\"twRMTObjectIx\":1,\"Name_wsRMTObjectId\":\"Other\"}",
		  std::string(400, '\0') },
	};
	for (Row& row : rows) {
		const std::string key =
		    netphys::releng::encodeTuple({ "msf", "object", row.object_class, decimal_text(1, 20) });
		std::vector<std::string> unknown;
		if (row.stored.empty()) {
			KeyValues held = co_await read_map_keys(database, prefix, key);
			row.stored = held.at(0).second;
			report->check("a row begins with its layout's number", row.stored[0] == 1);
			// As a map wrote it before a row had the number; of the next layout; with a column more; cut short; and
			// longer than any row.
			unknown.push_back(row.stored.substr(1));
			unknown.push_back("\x02" + row.stored.substr(1));
			unknown.push_back(row.stored + '\0');
			unknown.push_back(row.stored.substr(0, row.stored.size() - 1));
			unknown.push_back(row.stored + std::string(5000, '\0'));
		} else {
			unknown.push_back(row.stored);
			row.stored.clear();
		}
		for (const std::string& stored : unknown) {
			std::vector<MapRow> planted;
			planted.push_back(MapRow{ key, stored });
			co_await put_map_rows(database, prefix, planted);
			KeyValues before = co_await map_contents(database, prefix);
			for (const char* asked : { row.read, row.write }) {
				const std::string request = asked;
				size_t space = request.find(' ');
				const std::string action = request.substr(0, space);
				const std::string data = request.substr(space + 1);
				MapOutcome outcome = co_await act_on_map(database, prefix, guest, action, data, 1, MapLimits());
				report->check_text("a row of another layout is refused: " + action, outcome.result, refused);
			}
			KeyValues after = co_await map_contents(database, prefix);
			report->check("and is left as it was", before == after);
		}
		if (row.stored.empty()) {
			co_await clear_map_key(database, prefix, key);
		} else {
			std::vector<MapRow> whole;
			whole.push_back(MapRow{ key, row.stored });
			co_await put_map_rows(database, prefix, whole);
		}
	}
	const std::string root = "{\"twRMRootIx\":1}";
	MapOutcome read = co_await act_on_map(database, prefix, guest, "RMRoot:update", root, 0, MapLimits());
	report->check("the rows put back are read again", read.result.rfind("{\"nResult\":0,", 0) == 0);
	co_return;
}

inline size_t times_in(const std::string& text, const std::string& part) {
	size_t times = 0;
	for (size_t at = text.find(part); at != std::string::npos; at = text.find(part, at + part.size())) {
		times++;
	}
	return times;
}

// An object with more children of one class than a page of them holds, and more than the 4096 the guest once had room
// for, is read, counted and searched like any other. The planted guest takes one page for all.
inline Future<Void> check_many_children(Database database,
                                        std::string prefix,
                                        const std::vector<uint8_t>* guest,
                                        std::string plant,
                                        GateReport* report) {
	const uint64_t count = 4500;
	const uint64_t few = 200;
	co_await seed_map(database, prefix, guest, "{}");
	co_await act_on_map(database, prefix, guest, "RMRoot:rmpobject_open", expected_open_data("Stool"), 1, MapLimits());
	co_await copy_children(database, prefix, 73, 1, 73, 1, 2, few);
	// One read at a time, a big object takes longer than a transaction lasts. Without the reads sent ahead the rest
	// would be tried for ever, so the planted defect ends here.
	MapLimits ahead;
	if (plant == "reads_one_by_one") {
		ahead.expected = 0;
	}
	MapOutcome together =
	    co_await act_on_map(database, prefix, guest, "RMPObject:update", "{\"twRMPObjectIx\":1}", 0, ahead);
	report->check("an object with 200 children is read in few journeys to the storage",
	              times_in(together.result, "{\"Object\":") == few + 1 && together.reads_alone < 20);
	if (together.reads_alone >= 20) {
		co_return;
	}
	// More than a page of them, closed in one action. All 4500 would be more than one transaction
	// holds, and such an action is answered as one that failed.
	co_await copy_children(database, prefix, 73, 1, 73, 1, 2 + few, 1000);
	MapOutcome closed = co_await act_on_map(database,
	                                        prefix,
	                                        guest,
	                                        "RMRoot:rmpobject_close",
	                                        "{\"twRMRootIx\":1,\"twRMPObjectIx_Close\":1,\"bDeleteAll\":1}",
	                                        1,
	                                        MapLimits());
	report->check_text("an object with 1200 children is closed", closed.result, "{\"nResult\":0,\"aResultSet\":[]}");
	KeyValues left = co_await read_map_keys(database, prefix, netphys::releng::encodeTuple({ "msf", "object", "73" }));
	report->check("and none of them is left", left.empty());

	co_await act_on_map(database, prefix, guest, "RMRoot:rmpobject_open", expected_open_data("Stool"), 1, MapLimits());
	co_await copy_children(database, prefix, 73, 2, 73, 2, 3, count);
	MapOutcome read =
	    co_await act_on_map(database, prefix, guest, "RMPObject:update", "{\"twRMPObjectIx\":2}", 0, MapLimits());
	report->check("an object with 4500 children is read with all of them",
	              times_in(read.result, "{\"Object\":") == count + 1);
	report->check("the last of them included",
	              times_in(read.result, "\\\"twObjectIx\\\":" + std::to_string(count + 2) + "}") == 1);
	report->check("and with their number", times_in(read.result, "\\\"nChildren\\\":4500}") == 1);

	// A star with as many planets, searched through the walk that keeps every object still to be looked at.
	const std::string star = celestial_open_data("twRMRootIx", "Star", 9);
	const std::string planet = celestial_open_data("twRMCObjectIx", "Planet", 10);
	co_await act_on_map(database, prefix, guest, "RMRoot:rmcobject_open", star, 1, MapLimits());
	co_await act_on_map(database, prefix, guest, "RMCObject:rmcobject_open", planet, 1, MapLimits());
	co_await copy_children(database, prefix, 71, 1, 71, 2, 3, count);
	MapOutcome found = co_await act_on_map(database,
	                                       prefix,
	                                       guest,
	                                       "RMCObject:search",
	                                       "{\"twRMCObjectIx\":1,\"dX\":0,\"dY\":0,\"dZ\":0,\"sText\":\"Comet\"}",
	                                       0,
	                                       MapLimits());
	report->check("an object with 4500 children is searched to the last",
	              found.result.rfind("{\"nResult\":0,", 0) == 0 && found.calls > 3 * count);
	co_return;
}

// `count` objects, each the only child of the one before, from object 2 on. Object 1 holds the first. Each is a copy
// of object 1's row with its own parent in it.
inline Future<Void> grow_chain(Database database, std::string prefix, uint64_t object_class, uint64_t count) {
	const std::string class_text = decimal_text(object_class, 2);
	KeyValues source = co_await read_map_keys(
	    database, prefix, netphys::releng::encodeTuple({ "msf", "object", class_text, decimal_text(1, 20) }));
	ASSERT(source.size() == 1);
	// After the byte of the layout, a row begins with its parent: two bytes of the class and eight of the index.
	const size_t parent_at = 1;
	std::vector<MapRow> rows;
	for (uint64_t index = 2; index < 2 + count; index++) {
		std::string row = source[0].second;
		for (size_t byte = 0; byte < 2; byte++) {
			row[parent_at + byte] = static_cast<char>(object_class >> (8 * byte));
		}
		for (size_t byte = 0; byte < 8; byte++) {
			row[parent_at + 2 + byte] = static_cast<char>((index - 1) >> (8 * byte));
		}
		rows.push_back(MapRow{ netphys::releng::encodeTuple({ "msf", "object", class_text, decimal_text(index, 20) }),
		                       std::move(row) });
		rows.push_back(MapRow{
		    netphys::releng::encodeTuple(
		        { "msf", "child", class_text, decimal_text(index - 1, 20), class_text, decimal_text(index, 20) }),
		    std::string() });
	}
	co_await put_map_rows(database, prefix, rows);
	co_return;
}

// The stock database refuses a close when something is 1000 levels below the object closed, and deletes a tree one
// level less deep. The model counts so too (lean/MapLevels.lean).
inline Future<Void> check_levels(Database database,
                                 std::string prefix,
                                 const std::vector<uint8_t>* guest,
                                 GateReport* report) {
	struct Tree {
		uint64_t object_class;
		std::string open;
		std::string data;
		std::string close;
		std::string index;
	};
	const std::vector<Tree> trees = {
		{ 73, "RMRoot:rmpobject_open", expected_open_data("Stool"), "RMRoot:rmpobject_close", "twRMPObjectIx_Close" },
		{ 71,
		  "RMRoot:rmcobject_open",
		  celestial_open_data("twRMRootIx", "Star", 9),
		  "RMRoot:rmcobject_close",
		  "twRMCObjectIx_Close" },
	};
	for (const Tree& tree : trees) {
		const std::string own = prefix + std::to_string(tree.object_class) + "/";
		const std::string objects =
		    netphys::releng::encodeTuple({ "msf", "object", decimal_text(tree.object_class, 2) });
		const std::string what = "of class " + std::to_string(tree.object_class);
		const std::string close_first = "{\"twRMRootIx\":1,\"" + tree.index + "\":1,\"bDeleteAll\":1}";
		const std::string close_second = "{\"twRMRootIx\":1,\"" + tree.index + "\":2,\"bDeleteAll\":1}";
		co_await seed_map(database, own, guest, "{}");
		co_await act_on_map(database, own, guest, tree.open, tree.data, 1, MapLimits());
		co_await grow_chain(database, own, tree.object_class, 1000);
		KeyValues before = co_await map_contents(database, own);
		MapOutcome closed = co_await act_on_map(database, own, guest, tree.close, close_first, 1, MapLimits());
		KeyValues after = co_await map_contents(database, own);
		report->check_text(
		    "a tree " + what + " with an object 1000 levels down is not closed", closed.result, MAP_FAILED_RESULT);
		report->check("and is left as it was", before == after);
		// Which limit refused it: the guest ran to its end and said so.
		report->check("by the count and by no limit of the host", closed.failure == MapFailure::none);
		closed = co_await act_on_map(database, own, guest, tree.close, close_second, 1, MapLimits());
		report->check_text(
		    "the tree one level less deep is closed", closed.result, "{\"nResult\":0,\"aResultSet\":[]}");
		KeyValues left = co_await read_map_keys(database, own, objects);
		report->check("and all of it is gone", left.size() == 1);
	}
	co_return;
}

inline Future<Void> run_guest_suite(Database database,
                                    const std::vector<uint8_t>* guest,
                                    std::string plant,
                                    GateReport* report) {
	const std::string prefix = "guest/";
	const MapLimits limits;
	const std::string open = expected_open_data("Stool");
	const std::string members = expected_members("Stool");
	co_await seed_map(database, prefix, guest, "{}");
	co_await check_many_children(database, "guest_children/", guest, plant, report);
	co_await check_row_layouts(database, "guest_layouts/", guest, report);
	co_await check_levels(database, "guest_levels/", guest, report);

	KeyValues once = co_await map_contents(database, prefix);
	co_await act_on_map(database, prefix, guest, "msf:seed", "{}", 0, limits);
	KeyValues twice = co_await map_contents(database, prefix);
	report->check("seeding twice changes nothing", once == twice);

	// get_RMRoot_Update: the root in full, then its celestial, terrestrial and physical children.
	MapOutcome read = co_await act_on_map(database, prefix, guest, "RMRoot:update", "{\"twRMRootIx\":1}", 0, limits);
	report->check_text("the root, read by anyone",
	                   read.result,
	                   "{\"nResult\":0,\"aResultSet\":[[" + expected_object_row(expected_root_text(0)) +
	                       "],[],[],[]]}");
	read = co_await act_on_map(database, prefix, guest, "RMRoot:update", "{\"twRMRootIx\":999}", 0, limits);
	report->check_text("a root that is not there", read.result, expected_error(3, "Root does not exist"));
	read = co_await act_on_map(database, prefix, guest, "RMRoot:update", "{\"twRMRootIx\":0}", 0, limits);
	report->check_text("a root index of zero", read.result, expected_error(2, "Root is invalid"));
	// IFNULL (twRMRootIx, 0) upstream: a null index is index zero.
	read = co_await act_on_map(database, prefix, guest, "RMRoot:update", "{\"twRMRootIx\":null}", 0, limits);
	report->check_text("a null root index is zero", read.result, expected_error(2, "Root is invalid"));
	read = co_await act_on_map(database, prefix, guest, "RMRoot:update", "{}", 0, limits);
	report->check_text("a missing parameter cannot be made into a call", read.result, MAP_FAILED_RESULT);
	read = co_await act_on_map(database, prefix, guest, "RMRoot:nothing", "{}", 0, limits);
	report->check_text("an action that is no stock action", read.result, "{\"nResult\":-1}");
	read = co_await act_on_map(database, prefix, guest, "RMPObject:update", "{\"twRMPObjectIx\":7}", 0, limits);
	report->check_text("a physical object that is not there", read.result, expected_error(3, "PObject does not exist"));

	// call_RMRoot_Validate: persona, then index, then existence, then rights, one error at most.
	KeyValues before = co_await map_contents(database, prefix);
	MapOutcome opened = co_await act_on_map(database, prefix, guest, "RMRoot:rmpobject_open", open, 0, limits);
	report->check_text("nobody may open", opened.result, expected_error(1, "twRPersonaIx is invalid"));
	opened = co_await act_on_map(database, prefix, guest, "RMRoot:rmpobject_open", open, 2, limits);
	report->check_text("a persona that is no admin may not open", opened.result, expected_error(4, "Invalid rights"));
	KeyValues after = co_await map_contents(database, prefix);
	report->control("two refused opens leave the map as it was", before == after);

	opened = co_await act_on_map(database, prefix, guest, "RMRoot:rmpobject_open", open, 1, limits);
	report->check_text(
	    "an admin opens the first object", opened.result, "{\"nResult\":0,\"aResultSet\":[[{\"twRMPObjectIx\":1}]]}");
	KeyValues contents = co_await map_contents(database, prefix);
	// call_RMRoot_Event_RMPObject_Open: the event sits on the parent, carries the child whole, flag OPEN,
	// and the parent's event count as it was before this event.
	report->check_text("its event", event_at(contents, 1), expected_open_event(1, 0, members));
	report->check("the event head holds a commit's ten-byte stamp",
	              value_of(contents, map_event_head_key()).size() == 10);
	opened = co_await act_on_map(database, prefix, guest, "RMRoot:rmpobject_open", open, 1, limits);
	report->check_text("a second object takes the next index",
	                   opened.result,
	                   "{\"nResult\":0,\"aResultSet\":[[{\"twRMPObjectIx\":2}]]}");
	contents = co_await map_contents(database, prefix);
	report->check_text("its event is the second, with the parent's count now one",
	                   event_at(contents, 2),
	                   expected_open_event(2, 1, members));

	// call_RMPObject_Select: full for the object asked for, partial for a child listed under its parent.
	read = co_await act_on_map(database, prefix, guest, "RMPObject:update", "{\"twRMPObjectIx\":1}", 0, limits);
	report->check_text("the object, read back in full",
	                   read.result,
	                   "{\"nResult\":0,\"aResultSet\":[[" +
	                       expected_object_row(expected_physical_text(1, 32, 0, members, 0)) + "],[]]}");
	read = co_await act_on_map(database, prefix, guest, "RMRoot:update", "{\"twRMRootIx\":1}", 0, limits);
	report->check_text("the root now lists both, in index order, and has counted two events",
	                   read.result,
	                   "{\"nResult\":0,\"aResultSet\":[[" + expected_object_row(expected_root_text(2)) + "],[],[],[" +
	                       expected_object_row(expected_physical_text(1, 16, 0, members, 0)) + "," +
	                       expected_object_row(expected_physical_text(2, 16, 0, members, 0)) + "]]}");

	// The facts are written with the row. Asked of the engine directly, the root's subtree is both objects.
	{
		Transaction transaction(database);
		MapTransaction reader{ &transaction, prefix };
		std::vector<std::vector<std::string>> solutions;
		bool complete = false;
		for (;;) {
			int failure = 0;
			try {
				solutions.clear();
				co_await netphys::RelEngine<MapTransaction>::queryComplete(
				    reader, "msf_descendant", { map_object_name(70, 1), std::nullopt }, solutions, complete);
				break;
			} catch (Error& error) {
				if (error.code() == error_code_actor_cancelled) {
					throw;
				}
				failure = error.code();
			}
			co_await reader.onError(failure);
		}
		report->check("the rules see both objects under the root",
		              complete && solutions.size() == 2 && solutions[0][1] == map_object_name(73, 1) &&
		                  solutions[1][1] == map_object_name(73, 2));
	}
	report->check("an object's type fact is written both ways round",
	              value_of(contents, map_fact_key("msf_type", map_object_name(73, 1), "001")).empty() &&
	                  value_of(contents, map_reverse_fact_key("msf_type", map_object_name(73, 1), "001")).empty());

	// Every field check runs and each failure is its own row: call_RMPObject_Validate_Type, then _Bound.
	before = co_await map_contents(database, prefix);
	std::string bad = open;
	bad.replace(bad.find("\"Type_bFiction\":0"), 17, "\"Type_bFiction\":2");
	bad.replace(bad.find("\"Type_bMovable\":1"), 17, "\"Type_bMovable\":null");
	bad.replace(bad.find("\"Bound_dX\":0.25"), 15, "\"Bound_dX\":-0.25");
	opened = co_await act_on_map(database, prefix, guest, "RMRoot:rmpobject_open", bad, 1, limits);
	report->check_text(
	    "three bad fields are three errors, in the procedures' order",
	    opened.result,
	    "{\"nResult\":-4,\"aResultSet\":[[{\"dwError\":21,\"sError\":\"Type_bFiction is invalid\"},"
	    "{\"dwError\":21,\"sError\":\"Type_bMovable is NULL\"},{\"dwError\":21,\"sError\":\"Bound_dX is invalid\"}]]}");
	std::string too_long = expected_open_data(std::string(49, 'n'));
	opened = co_await act_on_map(database, prefix, guest, "RMRoot:rmpobject_open", too_long, 1, limits);
	report->check_text("a name longer than its column is the database's error", opened.result, MAP_FAILED_RESULT);
	std::string wrong_kind = open;
	wrong_kind.replace(wrong_kind.find("\"Type_bType\":1"), 14, "\"Type_bType\":\"one\"");
	opened = co_await act_on_map(database, prefix, guest, "RMRoot:rmpobject_open", wrong_kind, 1, limits);
	report->check_text(
	    "a string that writes no number, given for a number, is refused", opened.result, MAP_FAILED_RESULT);
	// A member is of the type JavaScript's `typeof` gives it. The stock database would read this string as 1.
	read = co_await act_on_map(database, prefix, guest, "RMPObject:update", "{\"twRMPObjectIx\":\"1\"}", 0, limits);
	report->check_text("and so is a string that writes one", read.result, MAP_FAILED_RESULT);
	MapOutcome numbered = co_await act_on_map(
	    database, prefix, guest, "RMPObject:name", "{\"twRMPObjectIx\":1,\"Name_wsRMPObjectId\":5}", 1, limits);
	report->check_text("a number, given for a name, is refused", numbered.result, MAP_FAILED_RESULT);
	// The database rounds a number where it wants an integer.
	read = co_await act_on_map(database, prefix, guest, "RMPObject:update", "{\"twRMPObjectIx\":1.5}", 0, limits);
	report->check_text("an index with a fraction is rounded, a half going up",
	                   read.result,
	                   "{\"nResult\":0,\"aResultSet\":[[" +
	                       expected_object_row(expected_physical_text(2, 32, 0, members, 0)) + "],[]]}");

	const std::string rename = "{\"twRMPObjectIx\":1,\"Name_wsRMPObjectId\":\"Seat\"}";
	MapOutcome named = co_await act_on_map(database, prefix, guest, "RMPObject:name", rename, 0, limits);
	report->check_text("nobody may rename", named.result, expected_error(1, "twRPersonaIx is invalid"));
	named = co_await act_on_map(
	    database, prefix, guest, "RMPObject:name", "{\"twRMPObjectIx\":9,\"Name_wsRMPObjectId\":\"Seat\"}", 1, limits);
	report->check_text(
	    "an object that is not there cannot be renamed", named.result, expected_error(3, "twRMPObjectIx is unknown"));
	named = co_await act_on_map(
	    database, prefix, guest, "RMPObject:name", "{\"twRMPObjectIx\":1,\"Name_wsRMPObjectId\":null}", 1, limits);
	report->check_text("a null name", named.result, expected_error(21, "Name_wsRMPObjectId is NULL"));
	after = co_await map_contents(database, prefix);
	report->control("six refused actions leave the map as it was", before == after);

	named = co_await act_on_map(database, prefix, guest, "RMPObject:name", rename, 1, limits);
	report->check_text("an admin renames", named.result, "{\"nResult\":0,\"aResultSet\":[]}");
	contents = co_await map_contents(database, prefix);
	// call_RMPObject_Event_Name: on the object itself, no child, flag PARTIAL, the count before the event.
	report->check_text("its event", event_at(contents, 3), expected_name_event(1, 0, "Seat"));
	read = co_await act_on_map(database, prefix, guest, "RMPObject:update", "{\"twRMPObjectIx\":1}", 0, limits);
	report->check_text("the object carries the new name and has counted one event",
	                   read.result,
	                   "{\"nResult\":0,\"aResultSet\":[[" +
	                       expected_object_row(expected_physical_text(1, 32, 1, expected_members("Seat"), 0)) +
	                       "],[]]}");

	// What must fail closed.
	const std::string other = "{\"twRMPObjectIx\":2,\"Name_wsRMPObjectId\":\"Other\"}";
	before = co_await map_contents(database, prefix);

	MapLimits starved = limits;
	starved.query_fuel = 1;
	MapOutcome cut = co_await act_on_map(database, prefix, guest, "RMPObject:name", other, 1, starved);
	after = co_await map_contents(database, prefix);
	report->control("a rules search starved of fuel fails the action; it is neither a refusal nor a pass",
	                cut.result == MAP_FAILED_RESULT && cut.failure == MapFailure::none && before == after);

	MapLimits brief = limits;
	brief.instructions = 200;
	MapOutcome stopped = co_await act_on_map(database, prefix, guest, "RMPObject:name", other, 1, brief);
	after = co_await map_contents(database, prefix);
	report->control("a guest out of instructions fails and writes nothing",
	                stopped.failure == MapFailure::out_of_fuel && stopped.result == MAP_FAILED_RESULT &&
	                    before == after);

	MapLimits few_calls = limits;
	few_calls.calls = 2;
	MapOutcome throttled = co_await act_on_map(database, prefix, guest, "RMPObject:name", other, 1, few_calls);
	after = co_await map_contents(database, prefix);
	report->control("a guest out of calls fails and writes nothing",
	                throttled.failure == MapFailure::out_of_fuel && before == after);

	MapLimits cut_short = limits;
	cut_short.plant_cut_answer = true;
	cut_short.plant_apply_unread = plant == "apply_unread";
	MapOutcome unread = co_await act_on_map(database, prefix, guest, "RMPObject:name", other, 1, cut_short);
	after = co_await map_contents(database, prefix);
	report->control("an answer that is no JSON fails the action, and nothing it wrote is kept",
	                unread.failure == MapFailure::bad_result && unread.result == MAP_FAILED_RESULT &&
	                    unread.writes.empty() && unread.events.empty() && before == after);

	std::vector<uint8_t> truncated_guest(guest->begin(), guest->begin() + 40);
	MapOutcome truncated = co_await act_on_map(database, prefix, &truncated_guest, "RMPObject:name", other, 1, limits);
	after = co_await map_contents(database, prefix);
	report->control("a truncated guest fails and writes nothing",
	                truncated.failure == MapFailure::bad_guest && before == after);

	MapRequest request;
	report->control("data that is a list is not a request",
	                !map_request_from_json("RMPObject:name", "[1]", 1, request));
	report->control("data with a nested object is not a request",
	                !map_request_from_json("RMPObject:name", "{\"a\":{}}", 1, request));

	// With the rule that grants writing gone, the admin is refused: the right is the rule's to give.
	co_await clear_map_key(database, prefix, netphys::releng::encodeTuple({ "rule", "msf_may_write", "000" }));
	MapOutcome ruleless = co_await act_on_map(database, prefix, guest, "RMPObject:name", other, 1, limits);
	after = co_await map_contents(database, prefix);
	report->control("with the rule that grants writing gone, the admin is refused",
	                ruleless.result == expected_error(4, "Invalid rights") && after.size() + 1 == before.size());
	co_await put_map_rows(database, prefix, map_rule_rows());

	// The plant: the rule is left out for good, so the rename below must fail and take the run with it.
	if (plant == "no_write_rule") {
		co_await clear_map_key(database, prefix, netphys::releng::encodeTuple({ "rule", "msf_may_write", "000" }));
	}
	named = co_await act_on_map(database, prefix, guest, "RMPObject:name", other, 1, limits);
	report->check_text("after all of that the rename still works", named.result, "{\"nResult\":0,\"aResultSet\":[]}");
	co_return;
}

} // namespace spatial_fabric

#endif

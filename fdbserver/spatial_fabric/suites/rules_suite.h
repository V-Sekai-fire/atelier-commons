/*
 * rules_suite.h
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

// The map's rule set (map_rules.h), run by the relational engine over this cluster's storage, against
// answers worked by hand from the stock stored procedures.
//
// The world is small enough to check on paper:
//
//   root R1
//   +- celestial C1  type 12 (Planet)  subtype 0
//      +- celestial C2  type 20 (Surface)  subtype 0
//         +- terrestrial T1  type 3 (Land)  subtype 0
//            +- terrestrial T2  type 11 (Parcel)  subtype 0
//               +- physical P1
//                  +- physical P2
//
// Each expectation names the lines of call_RM{C,T,P}Object_Validate_Type.sql it follows
// (MetaversalCorp/MSF_Map_Db at 2bbea1a0, MySQL/Procedures). Those were read, not run.
//
// Planted controls, each in a world of its own with one defect: a rule dropped, a rule with its
// comparison's arguments swapped, a reverse row missing. And the ones that matter most for rules whose "no
// answer" means "allowed": a search cut short by fuel, by depth, by a cycle, by a numeral that is not one,
// or by a rule row that does not decode, must report itself incomplete.
//
// Plant: `no_type_rule` leaves the first type rule out of the main world, so its first check must fail.
#ifndef FDBSERVER_SPATIAL_FABRIC_SUITES_RULES_SUITE_H
#define FDBSERVER_SPATIAL_FABRIC_SUITES_RULES_SUITE_H

#include "fdbserver/spatial_fabric/fabric_document.h"
#include "fdbserver/spatial_fabric/suites/gate_support.h"

#include <algorithm>

namespace spatial_fabric {

struct RuleAnswer {
	bool complete = false;
	std::vector<std::string> values; // the one unbound column, sorted
};

using RulePattern = std::vector<std::optional<std::string>>;

inline Future<RuleAnswer> ask_rules(Database database,
                                    std::string prefix,
                                    std::string predicate,
                                    RulePattern pattern,
                                    int fuel) {
	Transaction transaction(database);
	MapTransaction reader{ &transaction, prefix };
	for (;;) {
		int failure = 0;
		try {
			RuleAnswer answer;
			std::vector<std::vector<std::string>> solutions;
			co_await netphys::RelEngine<MapTransaction>::queryComplete(
			    reader, predicate, pattern, solutions, answer.complete, fuel);
			size_t output = 0;
			while (output < pattern.size() && pattern[output].has_value()) {
				output++;
			}
			for (const std::vector<std::string>& solution : solutions) {
				answer.values.push_back(output < solution.size() ? solution[output] : std::string("(held)"));
			}
			std::sort(answer.values.begin(), answer.values.end());
			co_return answer;
		} catch (Error& error) {
			if (error.code() == error_code_actor_cancelled) {
				throw;
			}
			failure = error.code();
		}
		co_await reader.onError(failure);
	}
}

inline bool is_exactly(const RuleAnswer& answer, std::vector<std::string> expected) {
	std::sort(expected.begin(), expected.end());
	return answer.complete && answer.values == expected;
}

inline Future<RuleAnswer> ask_violations(Database database,
                                         std::string prefix,
                                         std::string parent_class,
                                         std::string parent,
                                         std::string child_class,
                                         unsigned type,
                                         unsigned subtype,
                                         int fuel) {
	return ask_rules(
	    database,
	    prefix,
	    "msf_type_violation",
	    { parent_class, parent, child_class, map_small_number(type), map_small_number(subtype), std::nullopt },
	    fuel);
}

inline Future<Void> make_rule_world(Database database, std::string prefix) {
	std::vector<MapRow> rows = map_rule_rows();
	for (MapRow& row : map_table_rows()) {
		rows.push_back(std::move(row));
	}
	append_map_object_facts(rows, 70, 1, false, 0, 0, 0, 0);
	append_map_object_facts(rows, 71, 1, true, 70, 1, 12, 0);
	append_map_object_facts(rows, 71, 2, true, 71, 1, 20, 0);
	append_map_object_facts(rows, 72, 1, true, 71, 2, 3, 0);
	append_map_object_facts(rows, 72, 2, true, 72, 1, 11, 0);
	append_map_object_facts(rows, 73, 1, true, 72, 2, 1, 0);
	append_map_object_facts(rows, 73, 2, true, 73, 1, 2, 0);
	append_map_fact(rows, "msf_admin", "00000000000000000001", "yes");
	append_map_fact(rows, "inventory_owner", "chair", "ada");
	append_map_fact(rows, "directory_at", "7777", "gate.test:4433");
	append_map_fact(rows, "directory_until", "7777", "00000000000000002000");
	append_map_fact(rows, "directory_at", "7778", "late.test:4433");
	append_map_fact(rows, "directory_until", "7778", "00000000000000001000");
	co_await put_map_rows(database, prefix, rows);
	co_return;
}

struct SceneEdge {
	const FabricNode* parent;
	const FabricNode* child;
};

inline void collect_scene_edges(const FabricNode& node, std::vector<SceneEdge>& edges) {
	for (const FabricNode& child : node.children) {
		edges.push_back(SceneEdge{ &node, &child });
		collect_scene_edges(child, edges);
	}
}

inline void append_scene_facts(const FabricNode& node, const FabricNode* parent, std::vector<MapRow>& facts) {
	append_map_object_facts(facts,
	                        node.object_class,
	                        node.index,
	                        parent != nullptr,
	                        parent != nullptr ? parent->object_class : 0,
	                        parent != nullptr ? parent->index : 0,
	                        static_cast<unsigned>(node.type),
	                        static_cast<unsigned>(node.subtype));
	if (parent == nullptr) {
		// The scene's top node has no parent in the file; it still has a type the rules read.
		std::string name = map_object_name(node.object_class, node.index);
		append_map_fact(facts, "msf_type", name, map_small_number(static_cast<unsigned>(node.type)));
		append_map_fact(facts, "msf_subtype", name, map_small_number(static_cast<unsigned>(node.subtype)));
	}
	for (const FabricNode& child : node.children) {
		append_scene_facts(child, &node, facts);
	}
}

// A stock deployment's own scene, loaded as facts: 49 celestial objects written by someone else. Every
// parent and child is put to the rules and the engine's answer compared with the stock procedure's
// condition worked directly on the two nodes. The two are the same reading of the same source, so this
// does not show the reading is right; it shows the engine, the rule rows and the fact rows agree with it
// on real data.
inline Future<Void> run_stock_scene(Database database, std::string fabric_text, GateReport* report) {
	const std::string prefix = "rules/stock/";
	FabricDocument document;
	std::string error;
	bool parsed = parse_fabric_document(fabric_text, document, error) && document.has_scene;
	report->check("the stock fabric is readable", parsed);
	if (!parsed) {
		co_return;
	}
	std::vector<MapRow> rows = map_rule_rows();
	append_scene_facts(document.scene, nullptr, rows);
	co_await put_map_rows(database, prefix, rows);

	std::vector<SceneEdge> edges;
	collect_scene_edges(document.scene, edges);
	size_t agreed = 0;
	size_t refused = 0;
	for (const SceneEdge& edge : edges) {
		std::vector<std::string> expected;
		if (edge.child->type < edge.parent->type) {
			expected.push_back(MAP_MESSAGE_TYPE_BELOW_PARENT);
		} else if (edge.child->type == edge.parent->type && edge.child->subtype <= edge.parent->subtype) {
			expected.push_back(MAP_MESSAGE_SUBTYPE_NOT_GREATER);
		}
		RuleAnswer answer = co_await ask_violations(database,
		                                            prefix,
		                                            "071",
		                                            map_object_name(71, edge.parent->index),
		                                            "071",
		                                            static_cast<unsigned>(edge.child->type),
		                                            static_cast<unsigned>(edge.child->subtype),
		                                            10000);
		agreed += is_exactly(answer, expected) ? 1 : 0;
		refused += expected.empty() ? 0 : 1;
	}
	std::printf(
	    "        stock scene: %zu parent-child pairs, %zu the type rules would refuse\n", edges.size(), refused);
	report->check("48 pairs, the engine agreeing with the direct reading on each",
	              edges.size() == 48 && agreed == edges.size());
	// A fabric file is not a database: this one holds comet systems typed 135 over comets typed 14, which
	// the stock database's own rule would refuse. Pinned so that a change in either is seen.
	report->check("three of them are pairs the stock database would refuse", refused == 3);
	RuleAnswer all = co_await ask_rules(
	    database, prefix, "msf_descendant", { map_object_name(71, document.scene.index), std::nullopt }, 100000);
	report->check("everything under the top node, from a complete search", all.complete && all.values.size() == 48);
	co_return;
}

// The model's questions put to the engine. Each line of the gold file is a question the logic language's model
// (lean/LogicLanguage.lean) answered: the engine must give the same rows in the same order and agree on whether
// the search ran to its end. The model is the meaning; this is what holds the C++ engine to it.
inline Future<Void> run_rules_gold(Database database, std::string gold, GateReport* report) {
	size_t questions = 0;
	size_t agreed = 0;
	size_t offset = 0;
	while (offset < gold.size()) {
		size_t line_end = gold.find('\n', offset);
		if (line_end == std::string::npos) {
			line_end = gold.size();
		}
		std::string line = gold.substr(offset, line_end - offset);
		offset = line_end + 1;
		if (line.empty() || line[0] == '#') {
			continue;
		}
		std::vector<std::string> fields;
		size_t field_begin = 0;
		for (;;) {
			size_t tab = line.find('\t', field_begin);
			fields.push_back(
			    line.substr(field_begin, tab == std::string::npos ? std::string::npos : tab - field_begin));
			if (tab == std::string::npos) {
				break;
			}
			field_begin = tab + 1;
		}
		questions++;
		if (fields.size() != 6) {
			continue;
		}
		RulePattern pattern;
		size_t argument_begin = 0;
		for (;;) {
			size_t bar = fields[3].find('|', argument_begin);
			std::string argument =
			    fields[3].substr(argument_begin, bar == std::string::npos ? std::string::npos : bar - argument_begin);
			if (argument == "?") {
				pattern.emplace_back();
			} else {
				pattern.emplace_back(argument.substr(1));
			}
			if (bar == std::string::npos) {
				break;
			}
			argument_begin = bar + 1;
		}
		std::string prefix = fields[0] == "deep" ? "rules/deep/" : "rules/world/";
		Transaction transaction(database);
		MapTransaction reader{ &transaction, prefix };
		std::vector<std::vector<std::string>> solutions;
		bool complete = false;
		for (;;) {
			int failure = 0;
			try {
				solutions.clear();
				co_await netphys::RelEngine<MapTransaction>::queryComplete(
				    reader, fields[1], pattern, solutions, complete, std::atoi(fields[2].c_str()));
				break;
			} catch (Error& error) {
				if (error.code() == error_code_actor_cancelled) {
					throw;
				}
				failure = error.code();
			}
			co_await reader.onError(failure);
		}
		std::string rows;
		for (size_t row = 0; row < solutions.size(); row++) {
			rows += row == 0 ? "" : ";";
			for (size_t column = 0; column < solutions[row].size(); column++) {
				rows += column == 0 ? "" : "|";
				rows += solutions[row][column];
			}
		}
		if ((complete ? "1" : "0") == fields[4] && rows == fields[5]) {
			agreed++;
		} else {
			std::printf("        engine and model differ on %s in %s: engine %d %s, model %s %s\n",
			            fields[1].c_str(),
			            fields[0].c_str(),
			            complete ? 1 : 0,
			            rows.c_str(),
			            fields[4].c_str(),
			            fields[5].c_str());
		}
	}
	std::printf("        model differential: %zu questions, the engine agreeing on %zu\n", questions, agreed);
	report->check("the model's questions were read", questions >= 20);
	report->check("the engine gives the model's answer to every one, row for row", agreed == questions);
	co_return;
}

inline Future<Void> run_rules_suite(Database database,
                                    std::string stock_fabric,
                                    std::string gold,
                                    std::string plant,
                                    GateReport* report) {
	using netphys::releng::compareDecimal;
	report->check("numerals compare by value across widths",
	              compareDecimal("017", "17") == 0 && compareDecimal("9", "10") < 0 &&
	                  compareDecimal("100", "099") > 0);
	report->check("what is not a numeral",
	              !netphys::releng::isDecimal("") && !netphys::releng::isDecimal("1x") &&
	                  netphys::releng::isDecimal("000"));
	// Byte order would put "9" above "10": the reason `lt` is not a string comparison.
	report->control("byte order is not value order",
	                std::string("9") > std::string("10") && compareDecimal("9", "10") < 0);

	const std::string world = "rules/world/";
	const std::string root = map_object_name(70, 1);
	const std::string planet = map_object_name(71, 1);
	const std::string surface = map_object_name(71, 2);
	const std::string land = map_object_name(72, 1);
	const std::string parcel = map_object_name(72, 2);
	const std::string thing = map_object_name(73, 1);
	const std::string part = map_object_name(73, 2);
	const std::string first_type_rule = netphys::releng::encodeTuple({ "rule", "msf_type_violation", "000" });
	co_await make_rule_world(database, world);
	if (plant == "no_type_rule") {
		co_await clear_map_key(database, world, first_type_rule);
	}

	// call_RMCObject_Validate_Type.sql: "Type_bType < Parent_bType", else "Type_bType = Parent_bType AND
	// Type_bSubtype <= Parent_bSubtype", both only when the parent is celestial.
	RuleAnswer answer = co_await ask_violations(database, world, "071", planet, "071", 11, 0, 10000);
	report->check("a celestial ranked above its parent", is_exactly(answer, { MAP_MESSAGE_TYPE_BELOW_PARENT }));
	answer = co_await ask_violations(database, world, "071", planet, "071", 12, 0, 10000);
	report->check("a celestial of its parent's type and subtype",
	              is_exactly(answer, { MAP_MESSAGE_SUBTYPE_NOT_GREATER }));
	answer = co_await ask_violations(database, world, "071", planet, "071", 12, 1, 10000);
	report->check("a celestial of its parent's type and a greater subtype", is_exactly(answer, {}));
	answer = co_await ask_violations(database, world, "071", planet, "071", 13, 0, 10000);
	report->check("a celestial ranked below its parent", is_exactly(answer, {}));
	answer = co_await ask_violations(database, world, "070", root, "071", 1, 0, 10000);
	report->check("a celestial under the root answers to no type rule", is_exactly(answer, {}));
	// call_RMTObject_Validate_Type.sql: under a celestial, "Parent_bType <> MVO_RMCOBJECT_TYPE_SURFACE";
	// under a terrestrial, the same two orderings.
	answer = co_await ask_violations(database, world, "071", planet, "072", 3, 0, 10000);
	report->check("land on a planet that is not a surface", is_exactly(answer, { MAP_MESSAGE_PARENT_NOT_SURFACE }));
	answer = co_await ask_violations(database, world, "071", surface, "072", 3, 0, 10000);
	report->check("land on a surface", is_exactly(answer, {}));
	answer = co_await ask_violations(database, world, "072", land, "072", 2, 0, 10000);
	report->check("a terrestrial ranked above its parent", is_exactly(answer, { MAP_MESSAGE_TYPE_BELOW_PARENT }));
	answer = co_await ask_violations(database, world, "072", land, "072", 3, 0, 10000);
	report->check("a terrestrial of its parent's type and subtype",
	              is_exactly(answer, { MAP_MESSAGE_SUBTYPE_NOT_GREATER }));
	answer = co_await ask_violations(database, world, "072", land, "072", 4, 0, 10000);
	report->check("a terrestrial ranked below its parent", is_exactly(answer, {}));
	// call_RMPObject_Validate_Type.sql: under a terrestrial, "Parent_bType <> MVO_RMTOBJECT_TYPE_PARCEL".
	// The ordering under a physical parent is commented out upstream, so there is none.
	answer = co_await ask_violations(database, world, "072", land, "073", 1, 0, 10000);
	report->check("a thing on land that is not a parcel", is_exactly(answer, { MAP_MESSAGE_PARENT_NOT_PARCEL }));
	answer = co_await ask_violations(database, world, "072", parcel, "073", 1, 0, 10000);
	report->check("a thing on a parcel", is_exactly(answer, {}));
	answer = co_await ask_violations(database, world, "073", thing, "073", 0, 0, 10000);
	report->check("a thing under a thing, whatever its type", is_exactly(answer, {}));
	// A parent that does not exist leaves Parent_bType NULL upstream, and a comparison with NULL raises
	// nothing: existence is another procedure's error.
	answer = co_await ask_violations(database, world, "071", map_object_name(71, 99), "071", 1, 0, 10000);
	report->check("a parent that is not there raises no type error", is_exactly(answer, {}));

	answer = co_await ask_rules(
	    database, world, "msf_may_write", { std::string("00000000000000000001"), std::nullopt }, 10000);
	report->check("an admin may write", is_exactly(answer, { "yes" }));
	answer = co_await ask_rules(
	    database, world, "msf_may_write", { std::string("00000000000000000002"), std::nullopt }, 10000);
	report->check("anyone else gets no answer, from a complete search", is_exactly(answer, {}));
	answer = co_await ask_rules(database, world, "msf_lists", { root, std::nullopt }, 10000);
	report->check("the root lists all three classes", is_exactly(answer, { "071", "072", "073" }));
	answer = co_await ask_rules(database, world, "msf_lists", { planet, std::nullopt }, 10000);
	report->check("a planet lists celestials", is_exactly(answer, { "071" }));
	answer = co_await ask_rules(database, world, "msf_lists", { surface, std::nullopt }, 10000);
	report->check("a surface lists terrestrials", is_exactly(answer, { "072" }));
	answer = co_await ask_rules(database, world, "msf_lists", { land, std::nullopt }, 10000);
	report->check("land lists terrestrials", is_exactly(answer, { "072" }));
	answer = co_await ask_rules(database, world, "msf_lists", { parcel, std::nullopt }, 10000);
	report->check("a parcel lists things", is_exactly(answer, { "073" }));
	answer = co_await ask_rules(database, world, "msf_lists", { thing, std::nullopt }, 10000);
	report->check("a thing lists things", is_exactly(answer, { "073" }));
	answer = co_await ask_rules(database, world, "msf_may_contain", { std::string("072"), std::nullopt }, 10000);
	report->check("nothing celestial sits under land", is_exactly(answer, { "072", "073" }));
	answer = co_await ask_rules(database, world, "msf_descendant", { planet, std::nullopt }, 10000);
	report->check("everything under the planet", is_exactly(answer, { surface, land, parcel, thing, part }));
	answer = co_await ask_rules(database, world, "msf_descendant", { part, std::nullopt }, 10000);
	report->check("nothing under a leaf", is_exactly(answer, {}));

	// Worlds with one defect each.
	const std::string dropped = "rules/dropped/";
	co_await make_rule_world(database, dropped);
	co_await clear_map_key(database, dropped, first_type_rule);
	answer = co_await ask_violations(database, dropped, "071", planet, "071", 11, 0, 10000);
	report->control("the first type rule dropped", !is_exactly(answer, { MAP_MESSAGE_TYPE_BELOW_PARENT }));

	const std::string swapped = "rules/swapped/";
	co_await make_rule_world(database, swapped);
	// The printed rule, read back and written again with its comparison's arguments the other way round.
	netphys::releng::Rule below;
	for (const MapRow& row : map_rule_rows()) {
		if (row.key == first_type_rule) {
			netphys::releng::deserializeRule(row.value, below);
		}
	}
	ASSERT(below.body.size() == 2 && below.body[1].predicate == "lt");
	std::swap(below.body[1].arguments[0], below.body[1].arguments[1]);
	// A row list is named before the co_await: a braced list inside one is a temporary the compiler warns of.
	std::vector<MapRow> swapped_rule;
	swapped_rule.push_back(MapRow{ first_type_rule, netphys::releng::serializeRule(below) });
	co_await put_map_rows(database, swapped, swapped_rule);
	answer = co_await ask_violations(database, swapped, "071", planet, "071", 11, 0, 10000);
	RuleAnswer other = co_await ask_violations(database, swapped, "071", planet, "071", 13, 0, 10000);
	report->control("the comparison's arguments swapped: the wrong side is refused",
	                !is_exactly(answer, { MAP_MESSAGE_TYPE_BELOW_PARENT }) && !is_exactly(other, {}));

	// The engine reads children through the reverse row. A writer that forgets one hides a whole subtree.
	const std::string unindexed = "rules/unindexed/";
	co_await make_rule_world(database, unindexed);
	co_await clear_map_key(database, unindexed, map_reverse_fact_key("msf_parent", land, surface));
	answer = co_await ask_rules(database, unindexed, "msf_descendant", { planet, std::nullopt }, 10000);
	report->control("a reverse row missing", !is_exactly(answer, { surface, land, parcel, thing, part }));

	// With fuel for one goal the rules are never reached. The answer is empty, and must not be taken for
	// "no violation".
	answer = co_await ask_violations(database, world, "071", planet, "071", 13, 0, 1);
	report->control("too little fuel reports itself", !answer.complete);

	const std::string deep = "rules/deep/";
	co_await make_rule_world(database, deep);
	std::vector<MapRow> chain;
	for (uint64_t index = 100; index < 140; index++) {
		append_map_object_facts(chain, 73, index + 1, true, 73, index, 0, 0);
	}
	co_await put_map_rows(database, deep, chain);
	answer = co_await ask_rules(database, deep, "msf_descendant", { map_object_name(73, 100), std::nullopt }, 10000);
	report->control("a subtree deeper than the depth bound reports itself",
	                !answer.complete && answer.values.size() < 40);
	answer = co_await ask_rules(database, deep, "msf_descendant", { map_object_name(73, 130), std::nullopt }, 10000);
	report->check("a subtree within the bound is whole", answer.complete && answer.values.size() == 10);

	const std::string looped = "rules/looped/";
	co_await make_rule_world(database, looped);
	std::vector<MapRow> loop;
	append_map_fact(loop, "msf_parent", root, part);
	co_await put_map_rows(database, looped, loop);
	answer = co_await ask_rules(database, looped, "msf_descendant", { planet, std::nullopt }, 10000);
	report->control("a cycle ends, and reports itself", !answer.complete);

	const std::string garbled = "rules/garbled/";
	co_await make_rule_world(database, garbled);
	co_await clear_map_key(database, garbled, map_fact_key("msf_type", planet, map_small_number(12)));
	std::vector<MapRow> garbled_type;
	garbled_type.push_back(MapRow{ map_fact_key("msf_type", planet, "1x"), "" });
	co_await put_map_rows(database, garbled, garbled_type);
	answer = co_await ask_violations(database, garbled, "071", planet, "071", 11, 0, 10000);
	report->control("a type that is not a numeral reports itself", !answer.complete);

	const std::string broken = "rules/broken/";
	co_await make_rule_world(database, broken);
	std::vector<MapRow> broken_rule;
	broken_rule.push_back(MapRow{ netphys::releng::encodeTuple({ "rule", "msf_type_violation", "999" }), "\x05" });
	co_await put_map_rows(database, broken, broken_rule);
	answer = co_await ask_violations(database, broken, "071", planet, "071", 13, 0, 10000);
	report->control("a rule row that does not decode reports itself", !answer.complete);

	RulePattern unbound_type = { std::string("071"),  planet,
		                         std::string("071"),  std::nullopt,
		                         map_small_number(0), std::string(MAP_MESSAGE_TYPE_BELOW_PARENT) };
	answer = co_await ask_rules(database, world, "msf_type_violation", unbound_type, 10000);
	report->control("a comparison over an unbound argument reports itself", !answer.complete);

	co_await run_rules_gold(database, gold, report);
	co_await run_stock_scene(database, stock_fabric, report);
	co_return;
}

} // namespace spatial_fabric

#endif

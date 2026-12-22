/*
 * map_rules.h
 *
 * This source file is part of the FoundationDB open source project
 *
 * Copyright 2013-2026 Apple Inc. and the FoundationDB project authors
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

// What the stock map database decides in stored procedures, as rules and facts for the relational engine
// (fdbserver/netphys/RelEngine.h). This header only builds the rows; nothing here evaluates anything. The
// rows are data in the cluster, so the map's rules can be read, checked and replaced without a new binary.
//
// Facts (binary, each written with its reverse row):
//
//   msf_class(Object, Class)        Class is "070" .. "073"
//   msf_parent(Object, Parent)
//   msf_type(Object, Type)          the object's bType, three decimal digits
//   msf_subtype(Object, Subtype)
//   msf_admin(Persona, "yes")
//   msf_may_contain(ParentClass, ChildClass)   the fixed table of which class may sit under which
//
// Rules:
//
//   msf_may_write(Persona, "yes")
//   msf_type_violation(ParentClass, Parent, ChildClass, Type, Subtype, Message)
//       every argument but Message is asked bound: the type and subtype are the ones proposed, which are
//       not stored yet. One rule per error, the stock message text the constant in its head, so several
//       errors come back as several answers. From call_RM{C,T,P}Object_Validate_Type.sql
//       (MetaversalCorp/MSF_Map_Db at 2bbea1a0, Apache-2.0).
//   msf_lists(Parent, ChildClass)   which class of child an `update` of Parent returns
//   msf_descendant(Ancestor, Object)   for a close that deletes a subtree
//
// Numbers are fixed-width decimal text, so a prefix scan for one cannot match a longer one, and so that
// `lt` and `le` have numerals to compare. An object is named "<class>:<index>", for example
// "73:00000000000000000005".
//
// A query's answers are only to be acted on when the engine reports the search complete. The depth bound
// is the one to know about: msf_descendant goes one level of rules per level of the tree, so a subtree
// deeper than about thirty levels comes back incomplete and its close is refused rather than half done.
#ifndef FDBSERVER_SPATIAL_FABRIC_MAP_RULES_H
#define FDBSERVER_SPATIAL_FABRIC_MAP_RULES_H

#include "fdbserver/netphys/RelEngine.h"

#include <cstdint>
#include <cstdio>
#include <initializer_list>
#include <string>
#include <string_view>
#include <vector>

namespace spatial_fabric {

struct MapRow {
	std::string key;
	std::string value;
};

inline std::string map_small_number(unsigned value) {
	char text[8];
	std::snprintf(text, sizeof(text), "%03u", value % 1000);
	return text;
}

inline std::string map_object_name(uint16_t object_class, uint64_t index) {
	char text[32];
	std::snprintf(text,
	              sizeof(text),
	              "%02u:%020llu",
	              static_cast<unsigned>(object_class % 100),
	              static_cast<unsigned long long>(index));
	return text;
}

inline std::string map_fact_key(std::string_view relation, std::string_view first, std::string_view second) {
	return netphys::releng::encodeTuple({ std::string_view("edb"), relation, first, second });
}

inline std::string map_reverse_fact_key(std::string_view relation, std::string_view first, std::string_view second) {
	return netphys::releng::encodeTuple({ std::string_view("edbr"), relation, second, first });
}

inline void append_map_fact(std::vector<MapRow>& rows,
                            std::string_view relation,
                            std::string_view first,
                            std::string_view second) {
	rows.push_back(MapRow{ map_fact_key(relation, first, second), std::string() });
	rows.push_back(MapRow{ map_reverse_fact_key(relation, first, second), std::string() });
}

inline netphys::releng::Term map_variable(int index) {
	netphys::releng::Term term;
	term.isVariable = true;
	term.variableIndex = index;
	return term;
}

inline netphys::releng::Term map_constant(std::string_view text) {
	netphys::releng::Term term;
	term.constant = std::string(text);
	return term;
}

inline netphys::releng::Literal map_literal(const char* predicate,
                                            std::initializer_list<netphys::releng::Term> arguments) {
	netphys::releng::Literal literal;
	literal.predicate = predicate;
	literal.arguments = arguments;
	return literal;
}

inline constexpr const char* MAP_MESSAGE_TYPE_BELOW_PARENT =
    "Type_bType must be greater than or equal to its parent's Type_bType";
inline constexpr const char* MAP_MESSAGE_SUBTYPE_NOT_GREATER =
    "Type_bSubtype must be greater than its parent's Type_bType";
inline constexpr const char* MAP_MESSAGE_PARENT_NOT_SURFACE =
    "Parent's Type_bType must be equal to SURFACE when its parent's class is RMCOBJECT";
inline constexpr const char* MAP_MESSAGE_PARENT_NOT_PARCEL =
    "Parent's Type_bType must be equal to PARCEL when its parent's class is RMTOBJECT";

constexpr unsigned MAP_TYPE_SURFACE = 17;
constexpr unsigned MAP_TYPE_PARCEL = 11;

// The rules, in the order their ids are given. Ids are per head predicate and fixed-width, so the engine,
// which reads rules in key order, tries them in this order.
inline std::vector<netphys::releng::Rule> map_rules() {
	using netphys::releng::Rule;
	std::vector<Rule> rules;
	const netphys::releng::Term parent = map_variable(0);
	const netphys::releng::Term type = map_variable(1);
	const netphys::releng::Term subtype = map_variable(2);
	const netphys::releng::Term parent_type = map_variable(3);
	const netphys::releng::Term parent_subtype = map_variable(4);

	Rule may_write;
	may_write.head = map_literal("msf_may_write", { map_variable(0), map_constant("yes") });
	may_write.body = { map_literal("msf_admin", { map_variable(0), map_constant("yes") }) };
	rules.push_back(may_write);

	// A celestial under a celestial, and a terrestrial under a terrestrial, may not rank above its parent.
	for (const char* same_class : { "071", "072" }) {
		Rule below;
		below.head = map_literal("msf_type_violation",
		                         { map_constant(same_class),
		                           parent,
		                           map_constant(same_class),
		                           type,
		                           subtype,
		                           map_constant(MAP_MESSAGE_TYPE_BELOW_PARENT) });
		below.body = { map_literal("msf_type", { parent, parent_type }), map_literal("lt", { type, parent_type }) };
		rules.push_back(below);

		Rule not_greater;
		not_greater.head = map_literal("msf_type_violation",
		                               { map_constant(same_class),
		                                 parent,
		                                 map_constant(same_class),
		                                 type,
		                                 subtype,
		                                 map_constant(MAP_MESSAGE_SUBTYPE_NOT_GREATER) });
		not_greater.body = { map_literal("msf_type", { parent, type }),
			                 map_literal("msf_subtype", { parent, parent_subtype }),
			                 map_literal("le", { subtype, parent_subtype }) };
		rules.push_back(not_greater);
	}

	// The two bridges between classes: land sits only on a surface, a thing only on a parcel.
	Rule not_surface;
	not_surface.head = map_literal("msf_type_violation",
	                               { map_constant("071"),
	                                 parent,
	                                 map_constant("072"),
	                                 type,
	                                 subtype,
	                                 map_constant(MAP_MESSAGE_PARENT_NOT_SURFACE) });
	not_surface.body = { map_literal("msf_type", { parent, parent_type }),
		                 map_literal("ne", { parent_type, map_constant(map_small_number(MAP_TYPE_SURFACE)) }) };
	rules.push_back(not_surface);

	Rule not_parcel;
	not_parcel.head = map_literal("msf_type_violation",
	                              { map_constant("072"),
	                                parent,
	                                map_constant("073"),
	                                type,
	                                subtype,
	                                map_constant(MAP_MESSAGE_PARENT_NOT_PARCEL) });
	not_parcel.body = { map_literal("msf_type", { parent, parent_type }),
		                map_literal("ne", { parent_type, map_constant(map_small_number(MAP_TYPE_PARCEL)) }) };
	rules.push_back(not_parcel);

	// What an update lists under each kind of parent.
	for (const char* child_class : { "071", "072", "073" }) {
		Rule under_root;
		under_root.head = map_literal("msf_lists", { parent, map_constant(child_class) });
		under_root.body = { map_literal("msf_class", { parent, map_constant("070") }) };
		rules.push_back(under_root);
	}
	struct Bridge {
		const char* parent_class;
		unsigned bridge_type;
		const char* across;
	};
	for (const Bridge& bridge : { Bridge{ "071", MAP_TYPE_SURFACE, "072" }, Bridge{ "072", MAP_TYPE_PARCEL, "073" } }) {
		Rule at_bridge;
		at_bridge.head = map_literal("msf_lists", { parent, map_constant(bridge.across) });
		at_bridge.body = { map_literal("msf_class", { parent, map_constant(bridge.parent_class) }),
			               map_literal("msf_type", { parent, map_constant(map_small_number(bridge.bridge_type)) }) };
		rules.push_back(at_bridge);

		Rule elsewhere;
		elsewhere.head = map_literal("msf_lists", { parent, map_constant(bridge.parent_class) });
		elsewhere.body = { map_literal("msf_class", { parent, map_constant(bridge.parent_class) }),
			               map_literal("msf_type", { parent, parent_type }),
			               map_literal("ne", { parent_type, map_constant(map_small_number(bridge.bridge_type)) }) };
		rules.push_back(elsewhere);
	}
	Rule under_physical;
	under_physical.head = map_literal("msf_lists", { parent, map_constant("073") });
	under_physical.body = { map_literal("msf_class", { parent, map_constant("073") }) };
	rules.push_back(under_physical);

	// Right-recursive: the fact is asked first, with the ancestor bound, so each level is one index scan.
	const netphys::releng::Term ancestor = map_variable(0);
	const netphys::releng::Term object = map_variable(1);
	const netphys::releng::Term between = map_variable(2);
	Rule child;
	child.head = map_literal("msf_descendant", { ancestor, object });
	child.body = { map_literal("msf_parent", { object, ancestor }) };
	rules.push_back(child);
	Rule deeper;
	deeper.head = map_literal("msf_descendant", { ancestor, object });
	deeper.body = { map_literal("msf_parent", { between, ancestor }),
		            map_literal("msf_descendant", { between, object }) };
	rules.push_back(deeper);
	return rules;
}

inline std::vector<MapRow> map_rule_rows() {
	std::vector<MapRow> rows;
	std::vector<netphys::releng::Rule> rules = map_rules();
	std::vector<std::string> heads;
	std::vector<unsigned> counts;
	for (const netphys::releng::Rule& rule : rules) {
		size_t slot = 0;
		while (slot < heads.size() && heads[slot] != rule.head.predicate) {
			slot++;
		}
		if (slot == heads.size()) {
			heads.push_back(rule.head.predicate);
			counts.push_back(0);
		}
		std::string identifier = map_small_number(counts[slot]++);
		rows.push_back(MapRow{
		    netphys::releng::encodeTuple(
		        { std::string_view("rule"), std::string_view(rule.head.predicate), std::string_view(identifier) }),
		    netphys::releng::serializeRule(rule) });
	}
	return rows;
}

// Which class may sit under which. Root takes all three; a thing takes only things.
inline std::vector<MapRow> map_table_rows() {
	std::vector<MapRow> rows;
	struct Pair {
		const char* parent_class;
		const char* child_class;
	};
	for (const Pair& pair : { Pair{ "070", "071" },
	                          Pair{ "070", "072" },
	                          Pair{ "070", "073" },
	                          Pair{ "071", "071" },
	                          Pair{ "071", "072" },
	                          Pair{ "072", "072" },
	                          Pair{ "072", "073" },
	                          Pair{ "073", "073" } }) {
		append_map_fact(rows, "msf_may_contain", pair.parent_class, pair.child_class);
	}
	return rows;
}

// The facts one object contributes. A root has no parent and no type; pass `has_parent` false for it.
inline void append_map_object_facts(std::vector<MapRow>& rows,
                                    uint16_t object_class,
                                    uint64_t index,
                                    bool has_parent,
                                    uint16_t parent_class,
                                    uint64_t parent_index,
                                    unsigned type,
                                    unsigned subtype) {
	std::string name = map_object_name(object_class, index);
	append_map_fact(rows, "msf_class", name, map_small_number(object_class));
	if (has_parent) {
		append_map_fact(rows, "msf_parent", name, map_object_name(parent_class, parent_index));
		append_map_fact(rows, "msf_type", name, map_small_number(type));
		append_map_fact(rows, "msf_subtype", name, map_small_number(subtype));
	}
}

} // namespace spatial_fabric

#endif

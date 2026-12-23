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

// The rows a map's rules and facts are stored as, for the relational engine (fdbserver/netphys/RelEngine.h).
//
// The rules themselves are not written here. They are written once, in the logic language's model
// (lean/MapRules.lean), and printed to map_rules_gen.h, which this header hands on. What is here is what
// a map writes as it changes: the facts of its objects.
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
#include "fdbserver/spatial_fabric/map_rules_gen.h"

#include <cstdint>
#include <cstdio>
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

template <size_t count>
std::vector<MapRow> rows_of(const GeneratedRow (&generated)[count]) {
	std::vector<MapRow> rows;
	rows.reserve(count);
	for (const GeneratedRow& row : generated) {
		rows.push_back(MapRow{ std::string(row.key, row.key_length), std::string(row.value, row.value_length) });
	}
	return rows;
}

// The map's rules, as the model printed them.
inline std::vector<MapRow> map_rule_rows() {
	return rows_of(MAP_RULE_ROWS);
}

// Which class may sit under which, as the model printed it.
inline std::vector<MapRow> map_table_rows() {
	return rows_of(MAP_TABLE_ROWS);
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

/*
 * fabric_document.h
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

// A spatial fabric document read into a node tree: what the stock map.wasm module asks its host to do with
// Data.Scene, done directly, so that a headless client needs no WebAssembly runtime.
//
// This reads the Head.Self node format the published guides teach (omb.wiki/guides/fabric-json). The
// engine carries a newer format too and converts this one on load; that converter is the reference for
// the field names here (MetaversalCorp/Sneeze at d54bba67, src/context/msf/MsfConvert.cpp).
//
// A node names itself "<letter>-<index>": R, C, T, N and L are classes 70, 71, 72, 74 and 75, any other
// letter is a physical object, 73. An index of ? asks for one to be assigned; assignment here is the
// lowest unused index of that class, in document order, which is a choice of this reader and not something
// the stock engine promises.
#ifndef FDBSERVER_SPATIAL_FABRIC_FABRIC_DOCUMENT_H
#define FDBSERVER_SPATIAL_FABRIC_FABRIC_DOCUMENT_H

#include "fdbserver/spatial_fabric/socket_io.h"

#include "rapidjson/document.h"

#include <cstdint>
#include <string>
#include <string_view>
#include <vector>

namespace spatial_fabric {

constexpr uint16_t CLASS_ROOT = 70;
constexpr uint16_t CLASS_CELESTIAL = 71;
constexpr uint16_t CLASS_TERRESTRIAL = 72;
constexpr uint16_t CLASS_PHYSICAL = 73;
constexpr uint16_t CLASS_PANEL = 74;
constexpr uint16_t CLASS_LIGHT = 75;

struct FabricModule {
	std::string url;
	std::string hash;
};

struct FabricService {
	std::string name;
	std::string json; // the whole service object
	// The fields a map service carries; empty or zero when the service has none.
	std::string name_space;
	std::string service;
	std::string connect;
	std::string root_url;
	bool authenticate = false;
	uint16_t object_class = 0;
	uint64_t object_index = 0;
};

struct FabricNode {
	uint16_t object_class = CLASS_PHYSICAL;
	uint64_t index = 0;
	bool index_assigned = false; // the document said ?
	std::string name;
	std::string reference;
	double position[3] = { 0, 0, 0 };
	double rotation[4] = { 0, 0, 0, 1 };
	double scale[3] = { 1, 1, 1 };
	bool has_type = false;
	int64_t type = 0;
	int64_t subtype = 0;
	bool has_bound = false;
	double bound[3] = { 0, 0, 0 };
	std::string orbit; // JSON text, or empty
	std::string properties; // JSON text, or empty
	std::vector<FabricNode> children;
};

struct FabricDocument {
	std::string container;
	std::string successor;
	std::vector<FabricService> services;
	std::vector<FabricModule> modules;
	bool has_primary = false;
	bool has_scene = false;
	FabricNode scene;
};

constexpr int FABRIC_MAXIMUM_DEPTH = 64;

inline uint16_t class_of_letter(char letter) {
	switch (letter) {
	case 'R':
		return CLASS_ROOT;
	case 'C':
		return CLASS_CELESTIAL;
	case 'T':
		return CLASS_TERRESTRIAL;
	case 'N':
		return CLASS_PANEL;
	case 'L':
		return CLASS_LIGHT;
	default:
		return CLASS_PHYSICAL;
	}
}

inline bool read_number_list(const rapidjson::Value& parent, const char* key, double* out, size_t count) {
	if (!parent.HasMember(key)) {
		return true;
	}
	const rapidjson::Value& list = parent[key];
	if (!list.IsArray() || list.Size() != count) {
		return false;
	}
	for (rapidjson::SizeType index = 0; index < count; index++) {
		if (!list[index].IsNumber()) {
			return false;
		}
		out[index] = list[index].GetDouble();
	}
	return true;
}

inline std::string string_member(const rapidjson::Value& parent, const char* key) {
	if (parent.IsObject() && parent.HasMember(key) && parent[key].IsString()) {
		return std::string(parent[key].GetString(), parent[key].GetStringLength());
	}
	return std::string();
}

inline bool read_fabric_node(const rapidjson::Value& value, int depth, FabricNode& node, std::string& error) {
	if (depth > FABRIC_MAXIMUM_DEPTH) {
		error = "the scene nests deeper than " + std::to_string(FABRIC_MAXIMUM_DEPTH);
		return false;
	}
	if (!value.IsObject() || !value.HasMember("Head") || !value["Head"].IsObject() ||
	    !value["Head"].HasMember("Self")) {
		error = "a node has no Head.Self";
		return false;
	}
	const rapidjson::Value& self = value["Head"]["Self"];
	if (self.IsUint64()) {
		// The composed form: the class in the top 16 bits, the index in the rest.
		node.object_class = static_cast<uint16_t>(self.GetUint64() >> 48);
		node.index = self.GetUint64() & 0x0000FFFFFFFFFFFFull;
	} else if (self.IsString()) {
		std::string_view text(self.GetString(), self.GetStringLength());
		if (text.size() < 3 || text[1] != '-') {
			error = "Head.Self is not <letter>-<index>: " + std::string(text);
			return false;
		}
		node.object_class = class_of_letter(text[0]);
		std::string_view digits = text.substr(2);
		if (digits == "?") {
			node.index_assigned = true;
		} else {
			if (digits.size() > 15) {
				error = "Head.Self index is too long: " + std::string(text);
				return false;
			}
			for (char digit : digits) {
				if (digit < '0' || digit > '9') {
					error = "Head.Self index is not decimal: " + std::string(text);
					return false;
				}
				node.index = node.index * 10 + static_cast<uint64_t>(digit - '0');
			}
		}
	} else {
		error = "Head.Self is neither text nor a number";
		return false;
	}
	node.name = string_member(value, "Name");
	if (value.HasMember("Resource")) {
		node.reference = string_member(value["Resource"], "sReference");
	}
	if (value.HasMember("Transform")) {
		const rapidjson::Value& transform = value["Transform"];
		if (!transform.IsObject() || !read_number_list(transform, "Position", node.position, 3) ||
		    !read_number_list(transform, "Rotation", node.rotation, 4) ||
		    !read_number_list(transform, "Scale", node.scale, 3)) {
			error = "a Transform is not lists of 3, 4 and 3 numbers";
			return false;
		}
	}
	if (value.HasMember("Type") && value["Type"].IsObject() && value["Type"].HasMember("bType") &&
	    value["Type"]["bType"].IsInt64()) {
		node.has_type = true;
		node.type = value["Type"]["bType"].GetInt64();
		if (value["Type"].HasMember("bSubtype") && value["Type"]["bSubtype"].IsInt64()) {
			node.subtype = value["Type"]["bSubtype"].GetInt64();
		}
	}
	if (value.HasMember("Bound")) {
		if (!value["Bound"].IsObject() || !value["Bound"].HasMember("Max") ||
		    !read_number_list(value["Bound"], "Max", node.bound, 3)) {
			error = "a Bound is not a Max of 3 numbers";
			return false;
		}
		node.has_bound = true;
	}
	if (value.HasMember("Orbit")) {
		node.orbit = serialize_json(value["Orbit"]);
	}
	if (value.HasMember("Properties")) {
		node.properties = serialize_json(value["Properties"]);
	}
	if (value.HasMember("aChildren")) {
		const rapidjson::Value& children = value["aChildren"];
		if (!children.IsArray()) {
			error = "aChildren is not an array";
			return false;
		}
		node.children.resize(children.Size());
		for (rapidjson::SizeType index = 0; index < children.Size(); index++) {
			if (!read_fabric_node(children[index], depth + 1, node.children[index], error)) {
				return false;
			}
		}
	}
	return true;
}

struct IndexInUse {
	uint16_t object_class;
	uint64_t index;
};

inline void collect_indexes(const FabricNode& node, std::vector<IndexInUse>& used) {
	if (!node.index_assigned) {
		used.push_back(IndexInUse{ node.object_class, node.index });
	}
	for (const FabricNode& child : node.children) {
		collect_indexes(child, used);
	}
}

inline void assign_indexes(FabricNode& node, std::vector<IndexInUse>& used) {
	if (node.index_assigned) {
		uint64_t candidate = 1;
		bool taken = true;
		while (taken) {
			taken = false;
			for (const IndexInUse& entry : used) {
				if (entry.object_class == node.object_class && entry.index == candidate) {
					taken = true;
					candidate++;
					break;
				}
			}
		}
		node.index = candidate;
		used.push_back(IndexInUse{ node.object_class, candidate });
	}
	for (FabricNode& child : node.children) {
		assign_indexes(child, used);
	}
}

inline size_t count_fabric_nodes(const FabricNode& node) {
	size_t count = 1;
	for (const FabricNode& child : node.children) {
		count += count_fabric_nodes(child);
	}
	return count;
}

inline void read_fabric_service(const std::string& name, const rapidjson::Value& value, FabricService& service) {
	service.name = name;
	service.json = serialize_json(value);
	service.name_space = string_member(value, "sNamespace");
	service.service = string_member(value, "sService");
	service.connect = string_member(value, "sConnect");
	service.root_url = string_member(value, "sRootUrl");
	if (value.IsObject()) {
		service.authenticate = value.HasMember("bAuth") && value["bAuth"].IsBool() && value["bAuth"].GetBool();
		if (value.HasMember("wClass") && value["wClass"].IsUint()) {
			service.object_class = static_cast<uint16_t>(value["wClass"].GetUint());
		}
		if (value.HasMember("twObjectIx") && value["twObjectIx"].IsUint64()) {
			service.object_index = value["twObjectIx"].GetUint64();
		}
	}
}

inline bool parse_fabric_document(std::string_view json, FabricDocument& document, std::string& error) {
	document = FabricDocument();
	rapidjson::Document root;
	root.Parse(json.data(), json.size());
	if (root.HasParseError() || !root.IsObject()) {
		error = "the fabric is not a JSON object";
		return false;
	}
	document.container = string_member(root, "Container");
	document.successor = string_member(root, "sSuccessor");
	if (root.HasMember("Services")) {
		const rapidjson::Value& services = root["Services"];
		// An array is the older spelling of "no named services"; the engine reads it as an empty object.
		if (services.IsObject()) {
			for (rapidjson::Value::ConstMemberIterator member = services.MemberBegin(); member != services.MemberEnd();
			     ++member) {
				FabricService service;
				read_fabric_service(
				    std::string(member->name.GetString(), member->name.GetStringLength()), member->value, service);
				document.services.push_back(std::move(service));
			}
		} else if (!services.IsArray()) {
			error = "Services is neither an object nor an array";
			return false;
		}
	}
	if (root.HasMember("Modules")) {
		const rapidjson::Value& modules = root["Modules"];
		if (!modules.IsArray()) {
			error = "Modules is not an array";
			return false;
		}
		for (rapidjson::SizeType index = 0; index < modules.Size(); index++) {
			FabricModule module;
			module.url = string_member(modules[index], "sUrl");
			module.hash = string_member(modules[index], "sHash");
			if (module.url.empty()) {
				error = "a module has no sUrl";
				return false;
			}
			document.modules.push_back(std::move(module));
		}
	}
	document.has_primary = root.HasMember("Primary") && root["Primary"].IsObject();
	if (root.HasMember("Data") && root["Data"].IsObject() && root["Data"].HasMember("Scene")) {
		if (!read_fabric_node(root["Data"]["Scene"], 0, document.scene, error)) {
			return false;
		}
		document.has_scene = true;
		std::vector<IndexInUse> used;
		collect_indexes(document.scene, used);
		assign_indexes(document.scene, used);
	}
	return true;
}

// Resolves a module or resource reference against the address the fabric was fetched from. Covers what a
// fabric uses: an absolute address, a path from the host's root, and a path beside the fabric.
inline std::string resolve_fabric_reference(std::string_view fabric_url, std::string_view reference) {
	if (reference.find("://") != std::string_view::npos) {
		return std::string(reference);
	}
	size_t scheme_end = fabric_url.find("://");
	size_t host_begin = scheme_end == std::string_view::npos ? 0 : scheme_end + 3;
	size_t path_begin = fabric_url.find('/', host_begin);
	std::string_view origin = path_begin == std::string_view::npos ? fabric_url : fabric_url.substr(0, path_begin);
	if (!reference.empty() && reference[0] == '/') {
		return std::string(origin) + std::string(reference);
	}
	std::string_view path =
	    path_begin == std::string_view::npos ? std::string_view("/") : fabric_url.substr(path_begin);
	size_t query = path.find_first_of("?#");
	if (query != std::string_view::npos) {
		path = path.substr(0, query);
	}
	size_t last_slash = path.rfind('/');
	return std::string(origin) + std::string(path.substr(0, last_slash + 1)) + std::string(reference);
}

} // namespace spatial_fabric

#endif

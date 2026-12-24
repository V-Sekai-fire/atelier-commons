# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## What a VRM file says of itself, read from its JSON without the add-on, for checks to hold a scene against.


## The JSON chunk of a binary glTF, or {} when the file is not one.
static func json(p_path: String) -> Dictionary:
	var file := FileAccess.open(p_path, FileAccess.READ)
	if file == null or file.get_length() < 20:
		return {}
	file.seek(12)
	var length := file.get_32()
	file.get_32()
	var parsed: Variant = JSON.parse_string(file.get_buffer(length).get_string_from_utf8())
	return parsed if parsed is Dictionary else {}


## The file's first person annotations: mesh node name -> "auto", "both", "thirdPersonOnly" or "firstPersonOnly".
## VRM 1.0 names a node and VRM 0.x a mesh, whose nodes are then named; 0.x spells the kinds with a capital.
static func first_person(p_json: Dictionary) -> Dictionary:
	var kinds := {}
	var extensions: Dictionary = p_json.get("extensions", {})
	var nodes: Array = p_json.get("nodes", [])
	for annotation: Dictionary in extensions.get("VRMC_vrm", {}).get("firstPerson", {}).get("meshAnnotations", []):
		kinds[nodes[int(annotation["node"])]["name"]] = annotation.get("type", "auto")
	for annotation: Dictionary in extensions.get("VRM", {}).get("firstPerson", {}).get("meshAnnotations", []):
		var kind := String(annotation.get("firstPersonFlag", "Auto"))
		for node: Dictionary in nodes:
			if node.has("mesh") and int(node["mesh"]) == int(annotation.get("mesh", -1)):
				kinds[node["name"]] = kind.left(1).to_lower() + kind.substr(1)
	return kinds


## Whether a scene's mesh instance is the mesh of the file's node p_node_name, or a copy the add-on made of it:
## the node's own name, or that name followed by a space, an underscore or a number.
static func is_of_node(p_instance_name: String, p_node_name: String) -> bool:
	if p_instance_name == p_node_name:
		return true
	if not p_instance_name.begins_with(p_node_name):
		return false
	var rest := p_instance_name.trim_prefix(p_node_name)
	return rest.begins_with(" ") or rest.begins_with("_") or rest.is_valid_int()

# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## Reads the files that editor/src/physics/strands/file.js writes: settings and named arrays.

const MARK := "ATELIER1"
const WIDTHS := { f64 = 8, f32 = 4, i32 = 4, u16 = 2, u8 = 1 }

var settings := {}
var _arrays := {}
var _bytes: PackedByteArray


static func open(p_path: String) -> RefCounted:
	return read(FileAccess.get_file_as_bytes(p_path))


## Null for bytes that are no such file, or only a part of one.
static func read(p_bytes: PackedByteArray) -> RefCounted:
	if p_bytes.size() < 12 or p_bytes.slice(0, 8).get_string_from_ascii() != MARK:
		return null
	var header: Variant = JSON.parse_string(p_bytes.slice(12, 12 + p_bytes.decode_u32(8)).get_string_from_utf8())
	if not header is Dictionary or not header.get("arrays") is Dictionary or not header.get("settings") is Dictionary:
		return null
	var file: RefCounted = (load("res://avbd_hair/array_file.gd") as GDScript).new()
	file._bytes = p_bytes
	file.settings = header.settings
	file._arrays = header.arrays
	for entry: Array in header.arrays.values():
		if int(entry[1]) + int(entry[2]) * int(WIDTHS[entry[0]]) > p_bytes.size():
			return null
	return file


func has(p_name: String) -> bool:
	return _arrays.has(p_name)


func bytes(p_name: String) -> PackedByteArray:
	var entry: Array = _arrays[p_name]
	var width: int = WIDTHS[entry[0]]
	return _bytes.slice(int(entry[1]), int(entry[1]) + int(entry[2]) * width)


func floats(p_name: String) -> PackedFloat32Array:
	return bytes(p_name).to_float32_array()

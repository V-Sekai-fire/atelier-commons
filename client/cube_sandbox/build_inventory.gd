# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## The pieces this person kept, on this computer: one file each, holding the piece's own BUILT command as it came from
## the authority, and after it the MAKER command if there was one, so its maker and what it was made from are kept with it. A file is named by the SHA-256 of
## that, and one whose contents are not what its name says is left out. This is local: no account and no server
## holds it, and it is not the content address of the contract (layers/vsekaiCommons/design/hashing.md).

const BuildCommand := preload("build_command.gd")
const EntityPacket := preload("entity_packet.gd")
const NAME_FILE := "my_name.txt"

var directory := "user://kept_pieces"


static func _name_of(p_command: PackedByteArray) -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(p_command)
	return hashing.finish().hex_encode() + ".piece"


## Keeps a piece, with its maker's name if p_maker is not {}. False when it cannot be written.
func keep(p_piece: Dictionary, p_maker := {}) -> bool:
	var command := BuildCommand.encode_piece(BuildCommand.BUILT, p_piece)
	if not p_maker.is_empty():
		command.append_array(BuildCommand.encode_maker(p_maker))
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		return false
	return _write(directory.path_join(_name_of(command)), command)


static func _write(p_path: String, p_bytes: PackedByteArray) -> bool:
	# Written beside and renamed, so that a full disk or a crash leaves no half of a piece.
	var file := FileAccess.open(p_path + ".new", FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(p_bytes)
	var stored := file.get_error() == OK
	file.close()
	return stored and DirAccess.rename_absolute(p_path + ".new", p_path) == OK


## What was kept, oldest first. Beside its own fields each has file, and maker: the maker as decoded, or {}.
func kept() -> Array[Dictionary]:
	var dated: Array = []
	for name in DirAccess.get_files_at(directory) if DirAccess.dir_exists_absolute(directory) else PackedStringArray():
		if not name.ends_with(".piece"):
			continue
		var command := FileAccess.get_file_as_bytes(directory.path_join(name))
		var piece := BuildCommand.decode_piece(BuildCommand.BUILT, command.slice(0, EntityPacket.SIZE))
		if not piece.is_empty() and _name_of(command) == name:
			piece.file = name
			piece.maker = BuildCommand.decode_maker(command.slice(EntityPacket.SIZE))
			dated.append([FileAccess.get_modified_time(directory.path_join(name)), name, piece])
	dated.sort()
	var pieces: Array[Dictionary] = []
	for entry: Array in dated:
		pieces.append(entry[2])
	return pieces


func discard(p_piece: Dictionary) -> void:
	DirAccess.remove_absolute(directory.path_join(p_piece.file))


## What this person is called on what they build; "" when they never said.
func my_name() -> String:
	var path := directory.path_join(NAME_FILE)
	return BuildCommand.fit_name(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else ""


func set_my_name(p_name: String) -> void:
	if DirAccess.make_dir_recursive_absolute(directory) == OK:
		_write(directory.path_join(NAME_FILE), p_name.to_utf8_buffer())

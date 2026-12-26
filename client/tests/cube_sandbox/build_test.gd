# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Building, with no server:
##   godot --headless --path . --script res://tests/cube_sandbox/build_test.gd [-- --golden=FILE]
## The commands against the table the authority is held to (fdbserver/netphys/tools/build_golden.csv, which a third
## program writes); what the client shows of pieces it was told of; what the tool sends; and what is kept.
## A line with "control" is a planted fault, which must be caught.

const Blake3 := preload("res://cube_sandbox/blake3.gd")
const BuildCommand := preload("res://cube_sandbox/build_command.gd")
const BuildPieces := preload("res://cube_sandbox/build_pieces.gd")
const BuildTool := preload("res://cube_sandbox/build_tool.gd")
const BuildInventory := preload("res://cube_sandbox/build_inventory.gd")
const EntityPacket := preload("res://cube_sandbox/entity_packet.gd")
const RoundTrip := preload("res://cube_sandbox/round_trip.gd")
const GOLDEN := "../fdbserver/netphys/tools/build_golden.csv"


class Wire:
	var sent: Array[PackedByteArray] = []
	func send_datagram(p_bytes: PackedByteArray) -> void:
		sent.append(p_bytes)


var _checks := 0
var _problems := 0


func _check(p_what: String, p_holds: bool) -> void:
	_checks += 1
	if not p_holds:
		_problems += 1
	print("%s %s" % ["ok  " if p_holds else "FAIL", p_what])


static func _golden_path() -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--golden="):
			return argument.trim_prefix("--golden=")
	return ProjectSettings.globalize_path("res://").path_join(GOLDEN)


static func _piece_of(p_fields: Array) -> Dictionary:
	return {
		zone = p_fields[0], player = p_fields[1], number = p_fields[2], circle = p_fields[3], creator = p_fields[4],
		op = p_fields[5], colour = p_fields.slice(6, 9), sizes = p_fields.slice(9, 12),
		position_micrometres = p_fields.slice(12, 15), turn = p_fields.slice(15, 18), from_zone = p_fields[18],
		from_gid = p_fields[19],
	}


func _golden() -> void:
	var rows := 0
	var encodes := true
	var decodes := true
	var refused := 0
	var altered := 0
	for line in FileAccess.get_file_as_string(_golden_path()).split("\n", false).slice(1):
		var cells := line.strip_edges().split(",")
		var words := cells[1].split(" ")
		var fields: Array = Array(words.slice(0, 2) if cells[0] == "maker" else words).map(func(p_text: String) -> int: return int(p_text))
		var bytes := cells[2].hex_decode()
		var want: Dictionary
		var made: PackedByteArray
		var read: Callable
		match cells[0]:
			"build", "built":
				var type := BuildCommand.BUILD if cells[0] == "build" else BuildCommand.BUILT
				want = _piece_of(fields)
				made = BuildCommand.encode_piece(type, want)
				read = func(p_bytes: PackedByteArray) -> Dictionary: return BuildCommand.decode_piece(type, p_bytes)
			"remove":
				want = { zone = fields[0], player = fields[1], gid = fields[2], number = fields[3] }
				made = BuildCommand.encode_removal(want)
				read = BuildCommand.decode_removal
			"standing":
				want = { zone = fields[0] }
				made = BuildCommand.encode_standing(want)
				read = BuildCommand.decode_standing
			"maker":
				want = { zone = fields[0], player = fields[1], circle = "" if words[2] == "-" else words[2].hex_decode().get_string_from_utf8(),
						creator_name = words[3].hex_decode().get_string_from_utf8() }
				made = BuildCommand.encode_maker(want)
				read = BuildCommand.decode_maker
			"answer":
				want = { zone = fields[0], player = fields[1], number = fields[2], gid = fields[3], code = fields[4] }
				made = BuildCommand.encode_answer(want)
				read = BuildCommand.decode_answer
		rows += 1
		encodes = encodes and made == bytes
		decodes = decodes and read.call(bytes) == want
		# The velocity bytes of the header that no command defines, the length, the type, and a cut packet.
		for index in [0, 40, 52, 54, 98, 99]:
			var broken := bytes.duplicate()
			broken[index] ^= 1
			altered += 1
			refused += int((read.call(broken) as Dictionary).is_empty())
		altered += 1
		refused += int((read.call(bytes.slice(0, 99)) as Dictionary).is_empty())
	_check("the golden table was read (%d rows)" % rows, rows == 17)
	_check("every row encodes to its bytes", encodes)
	_check("every row decodes to its fields", decodes)
	_check("control: %d altered packets are refused" % altered, refused == altered and altered > 0)
	var turning := "Ann" + String.chr(0x202e) + "\n" + "灯".repeat(20)
	var fitted := BuildCommand.fit_name(turning)
	_check("a name is cut to what fits, and loses what may not be shown", fitted == "Ann" + "灯".repeat(10))
	_check("control: a name that may not be shown is not read", BuildCommand.decode_maker(
			BuildCommand.encode_maker({ zone = 1, player = 2, circle = "", creator_name = "Ann" + String.chr(0x202e) })).is_empty())


static func _some_piece(p_gid: int, p_op := BuildCommand.BOX) -> Dictionary:
	return {
		zone = 7777, player = 201, number = p_gid, circle = 201, creator = 201, op = p_op, colour = [200, 90, 40],
		sizes = (BuildTool.FIRST_SIZES[p_op] as Array).duplicate(), position_micrometres = [100_000 * p_gid, 500_000, 0],
		turn = [4000, 0, 9000], from_zone = 0, from_gid = 0,
	}


func _told() -> void:
	var pieces := BuildPieces.new()
	root.add_child(pieces)
	var first := BuildCommand.encode_piece(BuildCommand.BUILT, _some_piece(1))
	pieces.receive_datagram(first)
	pieces.receive_datagram(BuildCommand.encode_piece(BuildCommand.BUILT, _some_piece(2)))
	pieces.receive_datagram(first)
	_check("a piece told of twice is drawn once", pieces.pieces.size() == 2 and pieces.get_child_count() == 2)
	pieces.receive_datagram(BuildCommand.encode_removal({ zone = 7777, player = 201, gid = 2, number = 9 }))
	pieces.receive_datagram(BuildCommand.encode_piece(BuildCommand.BUILT, _some_piece(2)))
	_check("a removed piece goes, and an old packet does not bring it back", not pieces.pieces.has("7777:2"))
	for frame in 1200:
		pieces.advance(false)
	pieces.begin_session()
	for frame in 1200:
		pieces.advance(true)
	_check("nothing is forgotten in silence, nor when a session comes up", pieces.pieces.has("7777:1"))
	pieces.receive_datagram(BuildCommand.encode_piece(BuildCommand.BUILT, _some_piece(3)))
	pieces.receive_datagram(BuildCommand.encode_standing({ zone = 7778 }))
	_check("that another zone is all told says nothing of this one", pieces.pieces.size() == 2)
	pieces.receive_datagram(BuildCommand.encode_standing({ zone = 7777 }))
	_check("control: told that this is all, what was not told of again is gone", pieces.pieces.keys() == ["7777:3"])
	pieces.receive_datagram(BuildCommand.encode_maker({ zone = 7777, player = 201, circle = "", creator_name = "灯の人" }))
	_check("a maker's name is known", pieces.makers["7777:201"].creator_name == "灯の人")
	pieces.free()


## Every primitive's drawn mesh reaches as far as its sizes say, and stands on the floor it is placed on.
func _drawn() -> void:
	var tool := BuildTool.new()
	root.add_child(tool)
	tool.setup(RoundTrip.new())
	var pieces := BuildPieces.new()
	root.add_child(pieces)
	var stands := true
	var misses := 0
	for op: int in BuildTool.FIRST_SIZES:
		for lean in [Quaternion.IDENTITY, Quaternion(Vector3(1, 0, 0.3).normalized(), 0.7), Quaternion(Vector3.UP, 1.1)]:
			var from := _some_piece(1, op)
			from.turn = EntityPacket.rotation_codes(Basis(lean))
			tool.begin_from(from)
			tool.aim(Vector3(0, 2, 0), Vector3(0.1, -1, 0).normalized(), pieces)
			var placed: Dictionary = tool._piece_at(tool.ghost_place(), 7777, 201)
			var lowest := _lowest_corner(placed)
			stands = stands and absf(lowest) < 0.002
			placed.sizes[0] += 20_000
			misses += int(absf(_lowest_corner(placed)) > 0.002)
	_check("each shape, upright, leaning and turned, stands on the floor", stands)
	_check("control: a larger piece at the same place sinks into it (%d of 12)" % misses, misses >= 8)

	# On another piece: a ball on a box stands on its top.
	pieces.receive_datagram(BuildCommand.encode_piece(BuildCommand.BUILT, {
		zone = 7777, player = 201, number = 5, circle = 1, creator = 1, op = BuildCommand.BOX, colour = [1, 2, 3],
		sizes = [200_000, 200_000, 200_000], position_micrometres = [0, 200_000, 0], turn = [0, 0, 0], from_zone = 0, from_gid = 0 }))
	tool.begin_new(BuildCommand.SPHERE)
	tool.active = true
	tool.aim(Vector3(0.05, 3, 0.05), Vector3.DOWN, pieces)
	_check("a ball aimed at the top of a box stands on it", (tool.ghost_place() as Vector3).distance_to(Vector3(0.05, 0.55, 0.05)) < 1e-4)
	tool.aim(Vector3(0, 1, 0), Vector3.UP, pieces)
	_check("aimed at the sky there is nothing to place", tool.ghost_place() == null)

	# Asking: again until answered, always under one number, and see-through until the piece is in the world.
	var numbers := {}
	for draw in 1000:
		numbers[BuildTool._new_number()] = true
	_check("a thousand requests have a thousand numbers, each of 32 bits and none 0", numbers.size() == 1000
			and numbers.keys().min() > 0 and numbers.keys().max() <= 0xffffffff)
	var wire := Wire.new()
	tool.aim(Vector3(0.05, 3, 0.05), Vector3.DOWN, pieces)
	var number := tool.place(wire, 7777, 201)
	tool.beat(wire)
	_check("one beat of the island is no reason to ask again", wire.sent.size() == 1)
	for beat in 5:
		tool.beat(wire)
	var one_number := true
	for command in wire.sent:
		one_number = one_number and BuildCommand.decode_piece(BuildCommand.BUILD, command).number == number
	_check("an unanswered build is asked again (%d times), all under one number" % wire.sent.size(), wire.sent.size() >= 3 and one_number)
	tool.receive_datagram(BuildCommand.encode_answer({ zone = 7777, player = 202, number = number, gid = 9, code = 0 }), 201)
	_check("another person's answer is not taken for it", tool.pending[number].gid == 0)
	tool.receive_datagram(BuildCommand.encode_answer({ zone = 7777, player = 201, number = number, gid = 9, code = 0 }), 201)
	var asked := wire.sent.size()
	for beat in 8:
		tool.beat(wire)
	tool.settle(pieces)
	_check("answered, it is not asked again, and is still see-through until it is told of", wire.sent.size() == asked and tool.pending.has(number))
	pieces.receive_datagram(BuildCommand.encode_piece(BuildCommand.BUILT, _some_piece(9, BuildCommand.SPHERE)))
	tool.settle(pieces)
	_check("told of, the piece itself is shown in its place", tool.pending.is_empty())
	var said := []
	tool.told.connect(func(p_text: String) -> void: said.append(p_text))
	tool.aim(Vector3(0.6, 3, 0), Vector3.DOWN, pieces)
	number = tool.place(wire, 7777, 201)
	tool.receive_datagram(BuildCommand.encode_answer({ zone = 7777, player = 201, number = number, gid = 0, code = 1 }), 201)
	_check("a refused build goes, and the person is told why", tool.pending.is_empty() and said == ["Not built: you may not build here"])
	tool.aim(Vector3(0.6, 3, 0), Vector3.DOWN, pieces)
	number = tool.place(wire, 7777, 201)
	pieces.receive_datagram(BuildCommand.encode_removal({ zone = 7777, player = 201, gid = 10, number = 3 }))
	tool.receive_datagram(BuildCommand.encode_answer({ zone = 7777, player = 201, number = number, gid = 10, code = 0 }), 201)
	tool.settle(pieces)
	_check("a build answered after its piece was removed leaves nothing behind", tool.pending.is_empty())
	tool.say_name(wire, { zone = 7777, player = 201, circle = "", creator_name = "Ann" })
	asked = wire.sent.size()
	tool.beat(wire)
	tool.beat(wire)
	_check("a name is said again until it is answered", wire.sent.size() == asked + 1)
	tool.receive_datagram(BuildCommand.encode_answer({ zone = 7777, player = 201, number = 0, gid = 0, code = 0 }), 201)
	tool.beat(wire)
	tool.beat(wire)
	_check("and not after", wire.sent.size() == asked + 1)
	tool.free()
	pieces.free()


static func _lowest_corner(p_piece: Dictionary) -> float:
	var transform := BuildPieces.transform_of(p_piece)
	var lowest := INF
	for vertex: Vector3 in BuildPieces.mesh_of(p_piece).get_mesh_arrays()[Mesh.ARRAY_VERTEX]:
		lowest = minf(lowest, (transform * vertex).y)
	return lowest


## The reference answers: the input of length n is the bytes 0, 1, ... 250, 0, 1, ...
func _hashed() -> void:
	var vectors: Array = JSON.parse_string(FileAccess.get_file_as_string(
			ProjectSettings.globalize_path("res://").path_join("../contrib/blake3/test/test_vectors.json"))).cases
	var right := 0
	var asked := 0
	var changed := 0
	for vector: Dictionary in vectors:
		if int(vector.input_len) > Blake3.BYTES_MOST:
			continue
		var bytes := PackedByteArray()
		for index in int(vector.input_len):
			bytes.append(index % 251)
		asked += 1
		right += int(Blake3.hex(bytes) == (vector.hash as String).left(64))
		bytes.append(0)
		changed += int(Blake3.hex(bytes) != (vector.hash as String).left(64))
	_check("BLAKE3 gives the reference answers (%d inputs, up to one chunk)" % asked, asked >= 15 and right == asked)
	_check("control: with one byte more, none of them", changed == asked)


func _kept() -> void:
	var inventory := BuildInventory.new()
	inventory.directory = "user://build_test_%d" % Time.get_ticks_usec()
	var piece := _some_piece(4, BuildCommand.TORUS)
	piece.from_zone = 7777
	piece.from_gid = 1
	var maker := { zone = 7777, player = 201, circle = "Second circle", creator_name = "Ann" }
	_check("a piece is kept", inventory.keep(piece, maker) and inventory.keep(piece, maker))
	var again := BuildInventory.new()
	again.directory = inventory.directory
	_check("it is there once, whole, for a client that starts later", again.kept().size() == 1
			and again.kept()[0].merged(piece, true) == again.kept()[0] and again.kept()[0].maker == maker)
	var kept: Dictionary = again.kept()[0]
	inventory.set_my_name("灯の人")
	_check("a person's own name is remembered, and is not a kept piece", again.my_name() == "灯の人" and again.kept().size() == 1)
	DirAccess.remove_absolute(inventory.directory.path_join(BuildInventory.NAME_FILE))
	var name := DirAccess.get_files_at(inventory.directory)[0]
	var bytes := FileAccess.get_file_as_bytes(inventory.directory.path_join(name))
	bytes[25] ^= 1 # another colour or size: a sound command, and not the one that was kept
	var file := FileAccess.open(inventory.directory.path_join(name), FileAccess.WRITE)
	file.store_buffer(bytes)
	file.close()
	_check("control: a changed file is not taken for the kept piece", again.kept().is_empty())
	inventory.discard(kept)
	_check("it can be let go", DirAccess.get_files_at(inventory.directory).is_empty())
	DirAccess.remove_absolute(inventory.directory)


func _process(_delta: float) -> bool:
	_golden()
	_told()
	_drawn()
	_hashed()
	_kept()
	print("BUILD_%s %d checks, %d problems" % ["PASS" if _problems == 0 else "FAIL", _checks, _problems])
	quit(0 if _problems == 0 else 1)
	return true

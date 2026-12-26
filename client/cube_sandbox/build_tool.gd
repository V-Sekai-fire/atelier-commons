# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends Node3D
## What a person builds with: the piece they have chosen, shown see-through where it would stand, and the requests
## they have sent. A request is asked again when the island has beaten twice since without an answer, and under the same
## number, so it makes one piece however often it is sent. While the island is silent nothing is sent. A piece sent and not yet seen back stays see-through: it is not in the world yet.

signal told(p_text: String)

const BuildCommand := preload("build_command.gd")
const BuildPieces := preload("build_pieces.gd")
const EntityPacket := preload("entity_packet.gd")
const RoundTrip := preload("round_trip.gd")

const ASK_AGAIN_BEATS := 2
const AIM_ALPHA := 0.45
const PENDING_ALPHA := 0.7
## A piece is placed no farther from the eye than this.
const REACH_METRES := 12.0
## The sizes a new piece starts with, in micrometres.
const FIRST_SIZES := {
	BuildCommand.SPHERE: [150_000, 0, 0],
	BuildCommand.BOX: [150_000, 150_000, 150_000],
	BuildCommand.CAPSULE: [150_000, 80_000, 0],
	BuildCommand.TORUS: [200_000, 60_000, 0],
}

## Building, or not: the ghost is shown, and a click places.
var active := false:
	set(p_active):
		active = p_active
		_ghost.visible = false
var op := BuildCommand.BOX:
	set(p_op):
		op = p_op
		sizes = (FIRST_SIZES[p_op] as Array).duplicate()
		made_from = {}
var sizes: Array = (FIRST_SIZES[BuildCommand.BOX] as Array).duplicate()
var colour := Color("#dd817a")
## The turn about the upright axis, in radians, on top of _tilt: how the piece this one is made from stands.
var turn := 0.0
var _tilt := Basis.IDENTITY
## The piece this one is made from, or {}: its zone and gid go with the build.
var made_from := {}
## number -> {command, beats, resends, piece, node, sent_usec, gid} for requests not yet seen in the world.
var pending := {}
var _removing := {}
## The request that says this person's name, while it is not answered: number 0, or {}.
var _naming := {}
var _ghost := MeshInstance3D.new()
var _ghost_of := []
var _aimed: Variant = null
var _round_trip: RoundTrip


func setup(p_round_trip: RoundTrip) -> void:
	_round_trip = p_round_trip
	_ghost.name = "Ghost"
	_ghost.visible = false
	_ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # it is not there yet
	add_child(_ghost)


## The number of a request is drawn, not counted: a client that starts again must not repeat a number it used, or it
## would be answered with the piece that number made. 0 is the number of a name. (randi_range takes 32-bit bounds with a sign, so it cannot
## draw these.)
static func _new_number() -> int:
	return maxi(randi(), 1)


## Start from a piece that exists: its shape, sizes, colour and tilt, and what is built is made from it.
func begin_from(p_piece: Dictionary) -> void:
	op = p_piece.op
	sizes = (p_piece.sizes as Array).duplicate()
	colour = Color8(p_piece.colour[0], p_piece.colour[1], p_piece.colour[2])
	turn = 0.0
	_tilt = EntityPacket.rotation_basis(p_piece.turn)
	made_from = { zone = p_piece.zone, gid = p_piece.number }
	active = true


## Start from nothing.
func begin_new(p_op: int) -> void:
	op = p_op
	turn = 0.0
	_tilt = Basis.IDENTITY


## The chosen piece as it would be built at a place.
func _piece_at(p_position: Vector3, p_zone: int, p_player: int) -> Dictionary:
	return {
		zone = p_zone, player = p_player, number = 0, circle = p_player, creator = p_player, op = op,
		colour = [colour.r8, colour.g8, colour.b8], sizes = sizes.duplicate(),
		position_micrometres = [roundi(p_position.x * 1e6), roundi(p_position.y * 1e6), roundi(p_position.z * 1e6)],
		turn = EntityPacket.rotation_codes(Basis(Vector3.UP, turn) * _tilt),
		from_zone = made_from.get("zone", 0), from_gid = made_from.get("gid", 0),
	}


## Aim along a ray: the ghost stands on the piece or the floor the ray meets. No ghost when it meets neither.
func aim(p_origin: Vector3, p_direction: Vector3, p_pieces: BuildPieces) -> void:
	_aimed = null
	_ghost.visible = false
	if not active:
		return
	var hit := p_pieces.meet(p_origin, p_direction)
	if p_direction.y < -1e-6:
		var floor_at := p_origin + p_direction * (p_origin.y / -p_direction.y)
		if p_origin.y > 0.0 and (hit.is_empty() or p_origin.distance_to(floor_at) < p_origin.distance_to(hit.position)):
			hit = { position = floor_at, normal = Vector3.UP }
	if hit.is_empty() or p_origin.distance_to(hit.position) > REACH_METRES:
		return
	var piece := _piece_at(Vector3.ZERO, 0, 0)
	_aimed = (hit.position as Vector3) + (hit.normal as Vector3) * BuildPieces.reach_along(piece, hit.normal)
	var shape := [op, sizes.duplicate(), colour]
	if _ghost_of != shape:
		_ghost_of = shape
		_ghost.mesh = BuildPieces.mesh_of(piece)
		_ghost.material_override = _see_through(piece, AIM_ALPHA)
	_ghost.transform = Transform3D(EntityPacket.rotation_basis(piece.turn), _aimed)
	_ghost.visible = true


static func _see_through(p_piece: Dictionary, p_alpha: float) -> StandardMaterial3D:
	var material := BuildPieces.material_of(p_piece)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	material.albedo_color.a = p_alpha
	return material


func ghost_place() -> Variant:
	return _aimed


## Ask for the piece where the ghost stands. The number of the request, or 0 when nothing is aimed at.
func place(p_transport: Object, p_zone: int, p_player: int) -> int:
	if _aimed == null:
		return 0
	var piece := _piece_at(_aimed, p_zone, p_player)
	piece.number = _new_number()
	var node := MeshInstance3D.new()
	node.mesh = BuildPieces.mesh_of(piece)
	node.material_override = _see_through(piece, PENDING_ALPHA)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.transform = BuildPieces.transform_of(piece)
	add_child(node)
	var request := _ask(p_transport, BuildCommand.encode_piece(BuildCommand.BUILD, piece))
	request.merge({ piece = piece, node = node, sent_usec = Time.get_ticks_usec(), gid = 0 })
	pending[piece.number] = request
	return piece.number


## Ask for one of this person's own pieces to be taken away.
func remove(p_transport: Object, p_piece: Dictionary, p_player: int) -> void:
	var removal := { zone = p_piece.zone, player = p_player, gid = p_piece.number, number = _new_number() }
	_removing[removal.number] = _ask(p_transport, BuildCommand.encode_removal(removal))


## Say what this person is called on what they build.
func say_name(p_transport: Object, p_maker: Dictionary) -> void:
	_naming = _ask(p_transport, BuildCommand.encode_maker(p_maker))


static func _ask(p_transport: Object, p_command: PackedByteArray) -> Dictionary:
	p_transport.send_datagram(p_command)
	return { command = p_command, beats = 0, resends = 0 }


## True when the datagram was an answer to a request.
func receive_datagram(p_bytes: PackedByteArray, p_player: int) -> bool:
	if BuildCommand.type_of(p_bytes) != BuildCommand.ANSWER:
		return false
	var answer := BuildCommand.decode_answer(p_bytes)
	if answer.is_empty() or answer.player != p_player:
		return true
	if answer.number == 0:
		_naming = {}
	elif _removing.has(answer.number):
		_removing.erase(answer.number)
		if answer.code != BuildCommand.COMMITTED:
			told.emit("Not removed: %s" % ("it is not yours" if answer.code == 1 else BuildCommand.REFUSALS.get(answer.code, "refused")))
	elif pending.has(answer.number):
		var request: Dictionary = pending[answer.number]
		if answer.code == BuildCommand.COMMITTED:
			if request.resends == 0 and request.gid == 0:
				_round_trip.note((Time.get_ticks_usec() - int(request.sent_usec)) / 1e6)
			request.gid = answer.gid
		else:
			_drop(answer.number)
			told.emit("Not built: %s" % BuildCommand.REFUSALS.get(answer.code, "refused"))
	return true


func _drop(p_number: int) -> void:
	(pending[p_number].node as Node).queue_free()
	pending.erase(p_number)


## A request the authority has answered goes when its piece is in the world, or is known to have been removed since.
func settle(p_pieces: BuildPieces) -> void:
	for number: int in pending.keys():
		var piece_key := BuildPieces.key(pending[number].piece.zone, pending[number].gid)
		if pending[number].gid != 0 and (p_pieces.node_of(piece_key) != null or p_pieces.was_removed(piece_key)):
			_drop(number)


## The island beat: it is there, so what it has not answered by the second beat was lost on the way.
func beat(p_transport: Object) -> void:
	var open: Array = pending.values().filter(func(p_request: Dictionary) -> bool: return p_request.gid == 0) + _removing.values()
	if not _naming.is_empty():
		open.append(_naming)
	for request: Dictionary in open:
		request.beats += 1
		if request.beats >= ASK_AGAIN_BEATS:
			request.beats = 0
			request.resends += 1
			p_transport.send_datagram(request.command)


func hide_ghost() -> void:
	_aimed = null
	_ghost.visible = false

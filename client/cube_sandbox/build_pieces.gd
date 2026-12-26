# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends Node3D
## The pieces people built, as the authority tells of them, drawn where it says they are. In each session it tells
## a newcomer of every standing piece, and then that this is all. Only then does a piece go that was drawn before and
## was not told of again: until then, and while there is no session, nothing is forgotten.

const BuildCommand := preload("build_command.gd")
const EntityPacket := preload("entity_packet.gd")

## A maker's name has come or has changed.
signal named
## The zone's pieces are all told of in this session.
signal all_told(p_zone: int)

## "zone:gid" -> the piece as decoded.
var pieces := {}
## "zone:player" -> the maker as decoded.
var makers := {}
## "zone:gid" of what was told of in this session.
var _told := {}
## "zone:gid" of removed pieces: a gid is never given twice, so a later BUILT of one is an old packet.
var _removed := {}
var _nodes := {}
## "zone:gid" -> the triangles of the node's mesh, for rays.
var _triangles := {}
var _frozen := false


static func key(p_zone: int, p_gid: int) -> String:
	return "%d:%d" % [p_zone, p_gid]


## A session has come up. What the last one told may be out of date.
func begin_session() -> void:
	_told.clear()


## True when the datagram was about a piece or its maker.
func receive_datagram(p_bytes: PackedByteArray) -> bool:
	match BuildCommand.type_of(p_bytes):
		BuildCommand.BUILT:
			var piece := BuildCommand.decode_piece(BuildCommand.BUILT, p_bytes)
			if not piece.is_empty():
				_stand(piece)
			return true
		BuildCommand.REMOVE:
			var removal := BuildCommand.decode_removal(p_bytes)
			if not removal.is_empty():
				_removed[key(removal.zone, removal.gid)] = true
				_fall(key(removal.zone, removal.gid))
			return true
		BuildCommand.MAKER:
			var maker := BuildCommand.decode_maker(p_bytes)
			if not maker.is_empty():
				makers[key(maker.zone, maker.player)] = maker
				named.emit()
			return true
		BuildCommand.STANDING:
			var standing := BuildCommand.decode_standing(p_bytes)
			if not standing.is_empty():
				for piece_key: String in pieces.keys():
					if pieces[piece_key].zone == standing.zone and not _told.has(piece_key):
						_fall(piece_key)
				all_told.emit(standing.zone)
			return true
	return false


func _stand(p_piece: Dictionary) -> void:
	var piece_key := key(p_piece.zone, p_piece.number)
	if _removed.has(piece_key):
		return
	_told[piece_key] = true
	if not pieces.has(piece_key):
		var node := MeshInstance3D.new()
		node.name = "Piece_%d_%d" % [p_piece.zone, p_piece.number]
		node.mesh = mesh_of(p_piece)
		node.material_override = material_of(p_piece)
		node.transform = transform_of(p_piece)
		node.set_meta("piece_key", piece_key)
		add_child(node)
		_nodes[piece_key] = node
		_triangles[piece_key] = node.mesh.generate_triangle_mesh()
	pieces[piece_key] = p_piece


func _fall(p_piece_key: String) -> void:
	if _nodes.has(p_piece_key):
		(_nodes[p_piece_key] as Node).queue_free()
	_nodes.erase(p_piece_key)
	_triangles.erase(p_piece_key)
	pieces.erase(p_piece_key)


## One frame. While the session is down the pieces stay and turn grey, as the cubes do: a dead link never looks live.
func advance(p_session_up: bool) -> void:
	if _frozen == p_session_up:
		_frozen = not p_session_up
		for piece_key: String in _nodes:
			(_nodes[piece_key] as MeshInstance3D).material_override = material_of(pieces[piece_key])
			if _frozen:
				(_nodes[piece_key].material_override as StandardMaterial3D).albedo_color = Color(0.25, 0.26, 0.28)


func was_removed(p_piece_key: String) -> bool:
	return _removed.has(p_piece_key)


func node_of(p_piece_key: String) -> MeshInstance3D:
	return _nodes.get(p_piece_key)


## What a ray meets first: {position, normal, piece_key}, or {} when it meets no piece.
func meet(p_origin: Vector3, p_direction: Vector3) -> Dictionary:
	var nearest := {}
	var nearest_distance := INF
	for piece_key: String in _nodes:
		var node: MeshInstance3D = _nodes[piece_key]
		var inverse := node.global_transform.affine_inverse()
		var from := inverse * p_origin
		var along := (inverse.basis * p_direction).normalized()
		if node.get_aabb().intersects_ray(from, along) == null:
			continue
		var hit: Dictionary = (_triangles[piece_key] as TriangleMesh).intersect_ray(from, along)
		if hit.is_empty():
			continue
		var position := node.global_transform * (hit.position as Vector3)
		var distance := p_origin.distance_to(position)
		if distance < nearest_distance:
			nearest_distance = distance
			var normal := (node.global_basis * (hit.normal as Vector3)).normalized()
			nearest = { position = position, normal = normal if normal.dot(p_direction) < 0.0 else -normal, piece_key = piece_key }
	return nearest


static func transform_of(p_piece: Dictionary) -> Transform3D:
	return Transform3D(EntityPacket.rotation_basis(p_piece.turn), EntityPacket.position_metres(p_piece.position_micrometres))


static func material_of(p_piece: Dictionary) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color8(p_piece.colour[0], p_piece.colour[1], p_piece.colour[2])
	material.roughness = 0.7
	return material


## The engine's own mesh of the primitive. A capsule's half-height is that of its straight part, as in a signed
## distance function, where the engine's height is of the whole.
static func mesh_of(p_piece: Dictionary) -> PrimitiveMesh:
	var a := float(p_piece.sizes[0]) / 1e6
	var b := float(p_piece.sizes[1]) / 1e6
	var c := float(p_piece.sizes[2]) / 1e6
	match int(p_piece.op):
		BuildCommand.SPHERE:
			var sphere := SphereMesh.new()
			sphere.radius = a
			sphere.height = 2.0 * a
			return sphere
		BuildCommand.CAPSULE:
			var capsule := CapsuleMesh.new()
			# The engine keeps height >= 2 * radius, so the height goes first.
			capsule.height = 2.0 * (a + b)
			capsule.radius = b
			return capsule
		BuildCommand.TORUS:
			var torus := TorusMesh.new()
			torus.outer_radius = a + b
			torus.inner_radius = a - b
			torus.rings = 64
			torus.ring_segments = 32
			return torus
	var box := BoxMesh.new()
	box.size = Vector3(a, b, c) * 2.0
	return box


## How far a piece reaches from its middle along a direction: what it is raised by to stand on a surface.
static func reach_along(p_piece: Dictionary, p_direction: Vector3) -> float:
	var local := EntityPacket.rotation_basis(p_piece.turn).inverse() * p_direction.normalized()
	var a := float(p_piece.sizes[0]) / 1e6
	var b := float(p_piece.sizes[1]) / 1e6
	var c := float(p_piece.sizes[2]) / 1e6
	match int(p_piece.op):
		BuildCommand.SPHERE:
			return a
		BuildCommand.CAPSULE:
			return a * absf(local.y) + b
		BuildCommand.TORUS:
			return a * sqrt(maxf(0.0, 1.0 - local.y * local.y)) + b
	return a * absf(local.x) + b * absf(local.y) + c * absf(local.z)

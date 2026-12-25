# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends MeshInstance3D
## An avatar's own hair mesh, moved by the solver's guides instead of by bones: each vertex goes as far as the knots
## near it have gone, so the hair keeps its own material, light and cover. The file says which knots, and where the
## vertices are at rest on the head; what is no hair on that mesh, as a tie, has the same knots for all its vertices.
## The normals stay those of the rest.

const UV_ERROR := 1e-3

var _solvers: RefCounted
## The share of the motion that is drawn; below 0 when there is newer motion to draw.
var _drawn := 0.0


## p_from: the avatar's instance, p_surface: its surface that is hair. False when the file was made for another mesh.
func setup(p_file: RefCounted, p_from: MeshInstance3D, p_surface: int, p_solvers: RefCounted) -> bool:
	var arrays := p_from.mesh.surface_get_arrays(p_surface)
	var order := _order(p_file, arrays)
	if order.is_empty():
		return false
	var count: int = p_file.bytes("shell_uv").size() / 8
	var rest := _in_order(p_file.bytes("shell_rest"), order, count).to_float32_array()
	var points := PackedVector3Array()
	for at in range(0, rest.size(), 3):
		points.append(Vector3(rest[at], rest[at + 1], rest[at + 2]))
	var normals := _in_order(p_file.bytes("shell_normals"), order, count).to_float32_array()
	var turned := PackedVector3Array()
	for at in range(0, normals.size(), 3):
		turned.append(Vector3(normals[at], normals[at + 1], normals[at + 2]))
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = turned
	arrays[Mesh.ARRAY_TANGENT] = null
	arrays[Mesh.ARRAY_BONES] = null
	arrays[Mesh.ARRAY_WEIGHTS] = null
	var hair := ArrayMesh.new()
	hair.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE)
	hair.surface_set_material(0, p_from.mesh.surface_get_material(p_surface))
	mesh = hair
	set_surface_override_material(0, p_from.get_surface_override_material(p_surface))
	layers = p_from.layers
	cast_shadow = p_from.cast_shadow
	# Hair can swing as far as it is long.
	custom_aabb = hair.get_aabb().grow(hair.get_aabb().get_longest_axis_size())
	_solvers = p_solvers
	_solvers.bind(rest.to_byte_array(), _in_order(p_file.bytes("shell_links"), order, count))
	return true


## For each vertex the engine made, the one of the file; nothing when this is not the mesh the file was made from. The
## engine merges vertices that are equal and turns each triangle round, and leaves the triangles in their order.
static func _order(p_file: RefCounted, p_arrays: Array) -> PackedInt32Array:
	var indices: PackedInt32Array = p_arrays[Mesh.ARRAY_INDEX]
	var from: PackedInt32Array = (p_file.bytes("shell_indices") as PackedByteArray).to_int32_array()
	if indices.size() != from.size():
		return []
	var uv: PackedVector2Array = p_arrays[Mesh.ARRAY_TEX_UV]
	var uv_from: PackedFloat32Array = p_file.floats("shell_uv")
	var order := PackedInt32Array()
	order.resize(uv.size())
	for corner in indices.size():
		var there := from[corner + [0, 1, -1][corner % 3]]
		if absf(uv[indices[corner]].x - uv_from[2 * there]) + absf(uv[indices[corner]].y - uv_from[2 * there + 1]) > UV_ERROR:
			return []
		order[indices[corner]] = there
	return order


static func _in_order(p_bytes: PackedByteArray, p_order: PackedInt32Array, p_count: int) -> PackedByteArray:
	var out := PackedByteArray()
	var width := p_bytes.size() / p_count
	for vertex in p_order:
		out.append_array(p_bytes.slice(vertex * width, (vertex + 1) * width))
	return out


## The same moving mesh once more, seen as p_from is.
func add_copy(p_from: MeshInstance3D) -> void:
	var copy := MeshInstance3D.new()
	copy.mesh = mesh
	copy.set_surface_override_material(0, get_surface_override_material(0))
	copy.layers = p_from.layers
	copy.cast_shadow = p_from.cast_shadow
	copy.custom_aabb = custom_aabb
	add_child(copy)


func take(_solvers_done: RefCounted) -> void:
	_drawn = -1.0


## How much of the motion is shown, from 0, the hair at rest, to 1. Called when the solver is not at work.
func show_motion(p_share: float) -> void:
	if p_share == _drawn:
		return
	_drawn = p_share
	RenderingServer.mesh_surface_update_vertex_region(mesh.get_rid(), 0, 0, _solvers.draped(p_share))

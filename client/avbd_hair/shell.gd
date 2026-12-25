# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends MeshInstance3D
## An avatar's own hair mesh, moved by the solver's guides instead of by bones: each vertex goes as far as the knots
## near it have gone, so the hair keeps its own material, light and cover. The file says which knots, and where the
## vertices are at rest on the head; what is no hair on that mesh, as a tie, has the same knots for all its vertices.
## The normals stay those of the rest.

var _solvers: RefCounted
## The share of the motion that is drawn; below 0 when there is newer motion to draw.
var _drawn := 0.0


## p_from: the avatar's instance, p_surface: its surface that is hair. False when the file was made for another mesh.
func setup(p_file: RefCounted, p_from: MeshInstance3D, p_surface: int, p_solvers: RefCounted) -> bool:
	var arrays := p_from.mesh.surface_get_arrays(p_surface)
	var rest: PackedFloat32Array = p_file.floats("shell_rest")
	if rest.size() != 3 * (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size():
		return false
	var points := PackedVector3Array()
	for at in range(0, rest.size(), 3):
		points.append(Vector3(rest[at], rest[at + 1], rest[at + 2]))
	var normals: PackedFloat32Array = p_file.floats("shell_normals")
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
	_solvers.bind(p_file.bytes("shell_rest"), p_file.bytes("shell_links"))
	return true


func take(_solvers_done: RefCounted) -> void:
	_drawn = -1.0


## How much of the motion is shown, from 0, the hair at rest, to 1. Called when the solver is not at work.
func show_motion(p_share: float) -> void:
	if p_share == _drawn:
		return
	_drawn = p_share
	RenderingServer.mesh_surface_update_vertex_region(mesh.get_rid(), 0, 0, _solvers.draped(p_share))

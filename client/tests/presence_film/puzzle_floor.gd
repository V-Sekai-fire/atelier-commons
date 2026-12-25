# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends Node3D
## A floor that is one PuzzleBoard, a single cut of the 501 x 501 master with no repeat and no seam, and posts that
## are PuzzlePoles (the patterns are CC0, PStelldinger/PuzzleBoard), drawn by puzzle_pattern.gdshader.
## Seen from above with -Z up the board is as it is printed: its columns run along +X and its rows along +Z, and a
## master corner that the caller names is the world's origin.

const PuzzleCode := preload("puzzle_code.gd")
const FLOOR_SQUARES := 500
const SQUARE_METRES := 0.25
## The master corner (column, row) at the world's origin: the middle of the board, if no other is asked for.
const MIDDLE := Vector2(250, 250)
## A layer of its own, so that a camera can be shown the floor alone.
const FLOOR_LAYER := 1 << 18
const POST_SQUARES_AROUND := 24
const POST_START_ROW := 75
const POST_SQUARE_METRES := 0.08
const POST_SQUARES_HIGH := 36
const POST_SIDES := 48
## The gate: two posts at each radius of the origin, about +X, or so far to its side. None hides another from there.
const GATE: Array = [[50.0, -1.5], [50.0, 1.5], [52.0, -2.6], [52.0, 2.6],
	[200.0, -1.5], [200.0, 1.5], [208.0, -3.0], [208.0, 3.0]]
const DARK := Color(0.40, 0.42, 0.45)
const LIGHT := Color(0.86, 0.87, 0.88)
var _posts_material := pattern_material(POST_SQUARES_AROUND, POST_START_ROW)


static func pattern_material(p_rows_around := 0, p_start_row := 0, p_dark := DARK, p_light := LIGHT) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = preload("puzzle_pattern.gdshader")
	material.set_shader_parameter("code", PuzzleCode.texture())
	material.set_shader_parameter("dark", p_dark)
	material.set_shader_parameter("light", p_light)
	material.set_shader_parameter("rows_around", p_rows_around)
	material.set_shader_parameter("start_row", p_start_row)
	return material


## With squares of 0.5 m and its origin at column 70 one board reaches from 35 m behind the viewer to 215 m before them.
## p_shift_squares moves the board and p_mirrored turns it over: the two controls of the reading.
func setup(p_floor: ShaderMaterial, p_shift_squares := 0, p_mirrored := false, p_square_metres := SQUARE_METRES, p_origin := MIDDLE) -> Node3D:
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * FLOOR_SQUARES * p_square_metres
	var arrays := plane.get_mesh_arrays()
	for index in arrays[Mesh.ARRAY_TEX_UV].size():
		var at: Vector2 = arrays[Mesh.ARRAY_TEX_UV][index]
		arrays[Mesh.ARRAY_TEX_UV][index] = Vector2(1.0 - at.x if p_mirrored else at.x, at.y) * FLOOR_SQUARES
	var board := MeshInstance3D.new()
	board.mesh = ArrayMesh.new()
	(board.mesh as ArrayMesh).add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	board.material_override = p_floor
	board.layers = FLOOR_LAYER
	board.position = Vector3(MIDDLE.x - p_origin.x + p_shift_squares, 0.0, MIDDLE.y - p_origin.y) * p_square_metres
	add_child(board)
	var beyond := MeshInstance3D.new()
	beyond.mesh = PlaneMesh.new()
	(beyond.mesh as PlaneMesh).size = Vector2.ONE * 2000.0
	beyond.position.y = -0.05
	beyond.layers = FLOOR_LAYER
	var plain := StandardMaterial3D.new()
	plain.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	plain.albedo_color = DARK.srgb_to_linear().lerp(LIGHT.srgb_to_linear(), 0.5).linear_to_srgb()
	beyond.material_override = plain
	add_child(beyond)
	return self


static func gate_place(p_number: int, p_middle_metres := 0.0) -> Vector3:
	var radius: float = GATE[p_number][0]
	var turn := asin((GATE[p_number][1] + p_middle_metres) / radius)
	return Vector3(cos(turn), 0.0, sin(turn)) * radius


## A pole with p_number's own squares of the sheet, so that it can be told from the others.
func add_post(p_place: Vector3, p_number: int) -> void:
	var radius := POST_SQUARES_AROUND * POST_SQUARE_METRES / TAU
	var height := POST_SQUARES_HIGH * POST_SQUARE_METRES
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for side in POST_SIDES + 1:
		var turn := float(side) / POST_SIDES
		var out := Vector3(sin(turn * TAU), 0.0, cos(turn * TAU))
		for top in 2:
			tool.set_uv(Vector2(p_number * POST_SQUARES_HIGH + top * POST_SQUARES_HIGH, POST_START_ROW + turn * POST_SQUARES_AROUND))
			tool.set_normal(out)
			tool.add_vertex(out * radius + Vector3.UP * height * top)
	var post := MeshInstance3D.new()
	post.mesh = tool.commit()
	post.material_override = _posts_material
	post.position = p_place
	add_child(post)

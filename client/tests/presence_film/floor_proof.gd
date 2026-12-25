# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Pictures of the floor and of the posts for read_floor.py to read: places all over the board from straight above, the
## same with the floor mirrored and with it shifted by one square, and each post from the viewer's place through a long
## lens. In client/, with a window: godot --path . --script res://tests/presence_film/floor_proof.gd -- --out=DIR

const PuzzleFloor := preload("puzzle_floor.gd")
const SIZE := 244
const FOOT_METRES := 2.75
const PLACES: Array[Vector2] = [Vector2(0, 0), Vector2(49.9, 0), Vector2(50.0, 0.0), Vector2(-54, 0), Vector2(0, 52.1), Vector2(36.84, 36.84),
	Vector2(-36.013, 48.027), Vector2(58, 2), Vector2(-60.9, -60.9), Vector2(60.9, 60.9), Vector2(12.3456, -33.3333), Vector2(-0.111, 0.222)]

## The long floor: the same cut of the master with larger squares and its origin near one side.
const LONG_SQUARE_METRES := 0.5
const LONG_ORIGIN := Vector2(70, 250)
const LONG_PLACES: Array[Vector2] = [Vector2(0, 0), Vector2(50, 0), Vector2(52, 0), Vector2(125.7, 1.3), Vector2(200, 0), Vector2(207.9, -0.4), Vector2(211.5, 0), Vector2(-30, 12)]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			out = argument.trim_prefix("--out=")
	var list := FileAccess.open(out.path_join("places.tsv"), FileAccess.WRITE)
	list.store_line("file\tx\tz\tmetres_across\tkind")
	for lane: String in ["floor", "mirrored", "shifted", "long"]:
		var view := SubViewport.new()
		view.size = Vector2i(SIZE, SIZE)
		view.own_world_3d = true
		view.msaa_3d = Viewport.MSAA_4X
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(view)
		var ground: Node3D = PuzzleFloor.new().setup(PuzzleFloor.pattern_material(), int(lane == "shifted"), lane == "mirrored",
				LONG_SQUARE_METRES if lane == "long" else PuzzleFloor.SQUARE_METRES, LONG_ORIGIN if lane == "long" else PuzzleFloor.MIDDLE)
		view.add_child(ground)
		var camera := Camera3D.new()
		view.add_child(camera)
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		var across := FOOT_METRES * (2.0 if lane == "long" else 1.0)
		camera.size = across
		camera.rotation = Vector3(-PI / 2.0, 0.0, 0.0)
		var places := LONG_PLACES if lane == "long" else PLACES
		for index in places.size():
			camera.position = Vector3(places[index].x, 5.0, places[index].y)
			await _save(view, list, out, "%s_%02d" % [lane, index], places[index], across, lane)
		if lane == "floor":
			view.size = Vector2i(400, 400)
			camera.projection = Camera3D.PROJECTION_PERSPECTIVE
			camera.far = 400.0
			for number in PuzzleFloor.GATE.size():
				var place := PuzzleFloor.gate_place(number)
				ground.add_post(place, number)
				camera.look_at_from_position(Vector3(0.0, 1.6, 0.0), place + Vector3.UP * 1.5)
				camera.fov = rad_to_deg(2.0 * atan(1.0 / place.length()))
				await _save(view, list, out, "post_%d" % number, Vector2(place.x, place.z), 0.0, "post")
		view.queue_free()
	list.close()
	quit()


func _save(p_view: SubViewport, p_list: FileAccess, p_out: String, p_name: String, p_place: Vector2, p_metres: float, p_lane: String) -> void:
	for wait in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	p_view.get_texture().get_image().save_png(p_out.path_join(p_name + ".png"))
	p_list.store_line("%s.png\t%.6f\t%.6f\t%.4f\t%s" % [p_name, p_place.x, p_place.y, p_metres, p_lane])

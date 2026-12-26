# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends SceneTree
## Once round the game loop, against a live netphysd, by two people at flat clients driven only through the mouse:
##   godot --path . --script res://tests/cube_sandbox/build_session.gd --
##     --gw=https://127.0.0.1:7690/zone --disc=http://127.0.0.1:7691/cert-hash --zone=7801 --restart=COMMAND [--capture=DIR]
## The first (201) opens the panel, makes a wide low box and places it with a click. The second (202) sees it, clicks
## it, reads who made it, keeps it, builds a changed one from it on top, and the first sees that. COMMAND kills and
## starts the server, and both pieces must still be there, the same, with their makers. The first then removes a third
## piece of their own, and must not be offered the second's. Each step is a click or a drag at the place on the
## screen where the thing is. Control: before the first has placed anything the second must see nothing.
## With --capture=DIR and a window, what each person saw at each step is saved. Prints BUILD_SESSION_PASS or _FAIL.

const SCENE_PATH := "res://cube_sandbox/cube_sandbox.tscn"
const BuildCommand := preload("res://cube_sandbox/build_command.gd")
const STEP_SECONDS_MOST := 15.0
const NAMES: Array[String] = ["first", "second"]

var _people: Array[Node] = []
var _views: Array[SubViewport] = []
var _problems := PackedStringArray()
var _capture := ""
var _restart := ""
var _picture := 0
## How many sessions told each person of all that stands.
var _all_told := [0, 0]


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--capture="):
			_capture = argument.trim_prefix("--capture=")
		elif argument.begins_with("--restart="):
			_restart = argument.trim_prefix("--restart=")
	for player: int in [201, 202]:
		var view := SubViewport.new()
		view.size = Vector2i(1280, 720)
		view.own_world_3d = true # or each would see the other's lights and ghost
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(view)
		var person: Node = (load(SCENE_PATH) as PackedScene).instantiate()
		person.player = player
		person.inventory.directory = "user://build_session_%d_%d" % [player, Time.get_ticks_usec()]
		view.add_child(person)
		_views.append(view)
		var index := _people.size()
		person.pieces.all_told.connect(func(_p_zone: int) -> void: _all_told[index] += 1)
		_people.append(person)
	_play()


## The pieces a person's client shows.
func _shown(p_person: int) -> Dictionary:
	var out := {}
	for piece_key: String in _people[p_person].pieces.pieces:
		out[piece_key] = (_people[p_person].pieces.pieces[piece_key] as Dictionary).duplicate()
	return out


func _until(p_what: String, p_holds: Callable, p_seconds := STEP_SECONDS_MOST) -> bool:
	var started := Time.get_ticks_msec()
	while not p_holds.call():
		if Time.get_ticks_msec() - started > p_seconds * 1000.0:
			_problems.append(p_what)
			print("BUILD FAIL %s" % p_what)
			return false
		await process_frame
	print("BUILD ok   %s (%d ms)" % [p_what, Time.get_ticks_msec() - started])
	return true


func _require(p_what: String, p_holds: bool) -> void:
	print("BUILD %s %s" % ["ok  " if p_holds else "FAIL", p_what])
	if not p_holds:
		_problems.append(p_what)


func _frames(p_count: int) -> void:
	for frame in p_count:
		await process_frame


func _move(p_person: int, p_at: Vector2, p_held := 0) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = p_at
	motion.global_position = p_at
	motion.button_mask = p_held
	_views[p_person].push_input(motion, true)
	await process_frame


func _button(p_person: int, p_at: Vector2, p_pressed: bool) -> void:
	var button := InputEventMouseButton.new()
	button.position = p_at
	button.global_position = p_at
	button.button_index = MOUSE_BUTTON_LEFT
	button.pressed = p_pressed
	button.button_mask = MOUSE_BUTTON_MASK_LEFT if p_pressed else 0
	_views[p_person].push_input(button, true)
	await process_frame


func _click(p_person: int, p_at: Vector2) -> void:
	await _move(p_person, p_at)
	await _button(p_person, p_at, true)
	await _button(p_person, p_at, false)


## A control that a person can reach: all of it inside the window, and nothing over it.
func _reachable(p_person: int, p_control: Control) -> bool:
	var inside := Rect2(Vector2.ZERO, _views[p_person].size).encloses(p_control.get_global_rect())
	return p_control.is_visible_in_tree() and inside


## Types a name into the panel's field, key by key.
func _type_name(p_person: int, p_name: String) -> void:
	var field: LineEdit = _people[p_person].build_panel._name
	_require("%s can reach the field for their name" % NAMES[p_person], _reachable(p_person, field))
	await _click(p_person, field.get_global_rect().get_center())
	for index in p_name.length():
		var typed := InputEventKey.new()
		typed.pressed = true
		typed.unicode = p_name.unicode_at(index)
		_views[p_person].push_input(typed, true)
	await process_frame


## Presses the panel's button with this text, where it is on the screen.
func _press(p_person: int, p_text: String) -> void:
	for button: Button in _people[p_person].build_panel.find_children("*", "Button", true, false):
		if button.text.begins_with(p_text) and _reachable(p_person, button):
			await _click(p_person, button.get_global_rect().get_center())
			await _frames(2)
			return
	_require("%s can press \"%s\"" % [NAMES[p_person], p_text], false)


## Drags the slider of a size to a part of its way.
func _drag_slider(p_person: int, p_index: int, p_part: float) -> void:
	var slider: HSlider = _people[p_person].build_panel._sliders.get_child(p_index).get_child(1)
	_require("%s can reach slider %d" % [NAMES[p_person], p_index], _reachable(p_person, slider))
	var rect := slider.get_global_rect()
	var from := Vector2(rect.position.x + rect.size.x * slider.ratio, rect.get_center().y)
	var to := Vector2(rect.position.x + rect.size.x * p_part, rect.get_center().y)
	await _move(p_person, from)
	await _button(p_person, from, true)
	for step in 5:
		await _move(p_person, from.lerp(to, (step + 1) / 5.0), MOUSE_BUTTON_MASK_LEFT)
	await _button(p_person, to, false)


func _on_screen(p_person: int, p_place: Vector3) -> Vector2:
	return (_people[p_person].get_node("Camera") as Camera3D).unproject_position(p_place)


func _photograph(p_what: String) -> void:
	if _capture.is_empty():
		return
	await _frames(3)
	await RenderingServer.frame_post_draw
	_picture += 1
	for person in 2:
		_views[person].get_texture().get_image().save_png(_capture.path_join("%02d_%s_%s.png" % [_picture, p_what, NAMES[person]]))


func _play() -> void:
	if not await _until("both are in the world", func() -> bool:
			return not _people[0].cube_nodes().is_empty() and not _people[1].cube_nodes().is_empty(), 30.0):
		return _finish()
	await _frames(60)
	var before := _shown(1).size()
	_require("control: with nothing built yet, the second sees nothing new", _shown(1) == _shown(0))

	# The first builds.
	await _press(0, "Build something")
	await _type_name(0, "Ann of Tidepool")
	await _press(0, "Box")
	await _drag_slider(0, 0, 0.75)
	await _drag_slider(0, 1, 0.35)
	await _drag_slider(0, 2, 0.7)
	var floor_place := Vector3(-0.55, 0.0, 1.75)
	await _move(0, _on_screen(0, floor_place))
	await _frames(3)
	_require("the ghost stands where the pointer is", _people[0].build_tool.ghost_place() != null
			and Vector3(_people[0].build_tool.ghost_place() * Vector3(1, 0, 1)).distance_to(floor_place) < 0.05)
	await _photograph("aim")
	await _click(0, _on_screen(0, floor_place))
	if not await _until("the second sees the first's piece", func() -> bool: return _shown(1).size() == before + 1):
		return _finish()
	await _until("the first's own is solid", func() -> bool: return _people[0].build_tool.pending.is_empty() and _shown(0).size() == before + 1)
	_require("both see the same piece", _shown(0) == _shown(1))
	await _photograph("seen")

	# The second keeps it and builds a changed one from it.
	var first_key: String = _shown(1).keys().back()
	var first: Dictionary = _shown(1)[first_key]
	await _click(1, _on_screen(1, _people[1].pieces.node_of(first_key).global_position))
	_require("the second clicked it and reads who made it", _people[1].chosen_piece == first_key
			and _people[1].build_panel._chosen_text.text == "Box by Ann of Tidepool")
	await _frames(2)
	_require("the second isn't offered to remove it", not _people[1].build_panel._remove.is_visible_in_tree())
	await _photograph("chosen")
	await _press(1, "Keep")
	_require("it is kept", _people[1].inventory.kept().size() == 1 and _people[1].inventory.kept()[0].merged(first, true) == _people[1].inventory.kept()[0]
			and _people[1].inventory.kept()[0].maker.creator_name == "Ann of Tidepool")
	await _press(1, "Build from it")
	await _type_name(1, "灯の人")
	await _drag_slider(1, 0, 0.45)
	await _drag_slider(1, 1, 0.6)
	await _click(1, _people[1].build_panel._swatches[6].get_global_rect().get_center())
	var top: Vector3 = _people[1].pieces.node_of(first_key).global_position + Vector3.UP * first.sizes[1] / 1e6
	await _move(1, _on_screen(1, top))
	await _frames(3)
	await _photograph("changed")
	await _click(1, _on_screen(1, top))
	if not await _until("the first sees the second's piece", func() -> bool: return _shown(0).size() == before + 2):
		return _finish()
	await _until("the second's own is solid", func() -> bool: return _people[1].build_tool.pending.is_empty())
	_require("both see the same two", _shown(0) == _shown(1))
	var second_key: String = _shown(0).keys().filter(func(p_key: String) -> bool: return _shown(0)[p_key].from_gid == first.number).back()
	var second: Dictionary = _shown(0)[second_key]
	_require("it is the second's, made from the first's, and another colour", second.player == 202 and second.colour != first.colour)
	_require("it stands on the first's piece", absf(second.position_micrometres[1] - second.sizes[1]
			- first.position_micrometres[1] - first.sizes[1]) < 2000)
	await _press(1, "Stop building")
	await _photograph("both")

	# The server dies and comes back.
	var together := _shown(0)
	if not _restart.is_empty():
		var process := OS.create_process("cmd.exe", ["/c", _restart])
		await _until("both clients see that the server is gone", func() -> bool: return _people[0]._phase != 3 and _people[1]._phase != 3, 20.0)
		_require("no ghost is shown without a server", _people[0].build_tool.ghost_place() == null)
		await _photograph("gone")
		await _until("both are back", func() -> bool: return _people[0]._phase == 3 and _people[1]._phase == 3, 30.0)
		OS.kill(process)
		await _until("both were told by the new server of all that stands", func() -> bool: return _all_told[0] == 2 and _all_told[1] == 2)
		_require("both pieces stand, the same, with their makers", _shown(0) == together and _shown(1) == together)
		await _photograph("after")

	# Somebody takes their own away.
	await _press(0, "Stop building")
	await _click(0, _on_screen(0, _people[0].pieces.node_of(second_key).global_position))
	_require("the first reads that the second made theirs from it", _people[0].build_panel._chosen_text.text == "Box by 灯の人, from one by you")
	await _photograph("credit")
	var edge: Vector3 = _people[0].pieces.node_of(first_key).global_transform * Vector3(first.sizes[0] * 0.9e-6, 0.0, first.sizes[2] * 1e-6)
	await _click(0, _on_screen(0, edge))
	_require("the first clicked their own", _people[0].chosen_piece == first_key)
	await _frames(2)
	await _press(0, "Remove")
	await _until("it is gone for both", func() -> bool: return not _shown(0).has(first_key) and not _shown(1).has(first_key))
	_require("the piece made from it still stands", _shown(0).has(second_key) and _shown(1).has(second_key))
	await _photograph("removed")
	_finish()


func _finish() -> void:
	for person in _people:
		for piece: Dictionary in person.inventory.kept():
			person.inventory.discard(piece)
		DirAccess.remove_absolute(person.inventory.directory.path_join("my_name.txt"))
		DirAccess.remove_absolute(person.inventory.directory)
	print("BUILD_SESSION_%s %s" % ["PASS" if _problems.is_empty() else "FAIL", "; ".join(_problems)])
	quit(0 if _problems.is_empty() else 1)

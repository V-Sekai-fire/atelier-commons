# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends Control
## What is drawn over the cameras' pictures: the words, and the dots, rings and lines on the map. `state` has all of
## it, and presence_film.gd fills it from the tape and from the judge's table.

const REGULAR := preload("res://cube_sandbox/fonts/IBMPlexSans-Regular.woff2")
const MEDIUM := preload("res://cube_sandbox/fonts/IBMPlexSans-Medium.woff2")
const INK := Color("1c2330")
const QUIET := Color("5b6472")
const PAPER := Color("f6f7f9")
const RIGHT := Color("17683a")
const WRONG := Color("c81e1e")
const RING_SEEN := Color("17683a")
const RING_GONE := Color("9a3412")
const MAIN := Rect2(16, 96, 1280, 684)
const ZOOM := Rect2(880, 112, 400, 400)
const OTHER := Rect2(1312, 96, 592, 334)
const MAP := Rect2(1312, 446, 592, 592)
const FEET: Array[Rect2] = [Rect2(16, 794, 244, 244), Rect2(272, 794, 244, 244)]
const MAP_METRES := 126.0

var state := {}


func _words(p_at: Vector2, p_text: String, p_size: int, p_colour := INK, p_font: Font = MEDIUM, p_width := -1.0, p_align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(p_font, p_at, p_text, p_align, p_width, p_size, p_colour)


func _label(p_box: Rect2, p_text: String) -> void:
	var width := MEDIUM.get_string_size(p_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 20.0
	draw_rect(Rect2(p_box.position, Vector2(width, 34)), Color(PAPER, 0.92))
	_words(p_box.position + Vector2(10, 25), p_text, 22)


func _on_map(p_place: Vector3) -> Vector2:
	return MAP.position + MAP.size / 2.0 + Vector2(p_place.x, p_place.z) * MAP.size.x / MAP_METRES


func _draw() -> void:
	if state.is_empty():
		return
	if state.has("card"):
		_draw_card()
		return
	_words(Vector2(16, 66), state.title, 46, WRONG if state.planted else INK)
	if not state.stamp.is_empty():
		var width := MEDIUM.get_string_size(state.stamp, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
		draw_rect(Rect2(1904 - width - 28, 24, width + 28, 46), WRONG)
		_words(Vector2(1904 - width - 14, 57), state.stamp, 26, Color.WHITE)
	for box: Rect2 in [MAIN, OTHER, MAP]:
		draw_rect(box, QUIET, false, 2.0)
	_label(MAIN, state.main_label)
	_label(OTHER, state.other_label)
	if state.zoom:
		draw_rect(ZOOM, Color.WHITE, false, 4.0)
		_label(ZOOM, state.zoom_label)
	for mark: Array in state.marks:
		_draw_mark(mark)
	_draw_map()
	_draw_feet()
	_draw_verdict()
	_words(Vector2(16, 1068), state.footer, 22, QUIET, REGULAR)


func _draw_mark(p_mark: Array) -> void:
	var tall := 30 if p_mark[3] else 20
	var width := MEDIUM.get_string_size(p_mark[1], HORIZONTAL_ALIGNMENT_LEFT, -1, tall).x + 12.0
	var box := Rect2(p_mark[0] - Vector2(width / 2.0, tall + 12.0), Vector2(width, tall + 4.0))
	draw_rect(box, p_mark[2] if p_mark[3] else Color(PAPER, 0.9))
	_words(box.position + Vector2(6.0, tall * 0.94), p_mark[1], tall, Color.WHITE if p_mark[3] else p_mark[2])


func _draw_map() -> void:
	var viewer: Variant = state.people.get(state.viewer)
	if viewer != null:
		var centre := _on_map(viewer.place)
		for person: Dictionary in state.people.values():
			if person.sent:
				draw_line(centre, _on_map(person.place), WRONG if person.wrong else RING_SEEN, 4.0 if person.wrong else 2.5, true)
			elif person.wrong:
				draw_dashed_line(centre, _on_map(person.place), WRONG, 4.0, 10.0)
		draw_arc(centre, 50.0 * MAP.size.x / MAP_METRES, 0.0, TAU, 128, RING_SEEN, 2.5, true)
		draw_arc(centre, 52.0 * MAP.size.x / MAP_METRES, 0.0, TAU, 128, RING_GONE, 2.5, true)
	for person: Dictionary in state.people.values():
		var at := _on_map(person.place)
		var large: bool = person.large
		draw_circle(at, 15.0 if large else 6.0, Color.WHITE)
		draw_circle(at, 13.0 if large else 4.5, person.colour)
		if large:
			_words(at + Vector2(-20, 8), person.letter, 22, Color.WHITE, MEDIUM, 40.0, HORIZONTAL_ALIGNMENT_CENTER)
	_label(MAP, "From above: rings at 50 m and 52 m of A")
	draw_rect(Rect2(MAP.position + Vector2(0, 558), Vector2(592, 34)), Color(PAPER, 0.92))
	_words(MAP.position + Vector2(10, 583), "Line: the server is sending A this person", 21)


func _draw_feet() -> void:
	for index in state.feet.size():
		var foot: Dictionary = state.feet[index]
		draw_rect(FEET[index], QUIET, false, 2.0)
		draw_circle(FEET[index].get_center(), 7.0, foot.colour)
		_label(FEET[index], "Floor under %s" % foot.letter)


func _draw_verdict() -> void:
	var at := Vector2(536 if not state.feet.is_empty() else 16, 794)
	_words(at + Vector2(0, 52), state.large, 54, INK)
	var y := 104.0
	for line: Array in state.lines:
		_words(at + Vector2(0, y), line[0], line[2], line[1])
		y += line[2] * 1.32


func _draw_card() -> void:
	draw_rect(Rect2(0, 0, 1920, 1080), PAPER)
	var y := 190.0
	for line: Array in state.card:
		_words(Vector2(140, y), line[0], line[1], line[2])
		y += line[1] * 1.55
	if not state.stamp.is_empty():
		_words(Vector2(140, 100), state.stamp, 40, WRONG)
	_words(Vector2(16, 1068), state.footer, 22, QUIET, REGULAR)

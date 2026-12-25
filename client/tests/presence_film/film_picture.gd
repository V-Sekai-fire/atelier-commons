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
const MAIN := Rect2(16, 96, 1280, 560)
const ZOOM := Rect2(880, 112, 400, 400)
const STRIP := Rect2(16, 926, 1888, 116)
const STRIP_SECONDS := 10.0
const STRIP_METRES := 0.25
const OTHER := Rect2(1312, 96, 592, 334)
const MAP := Rect2(1312, 446, 592, 466)
const FEET: Array[Rect2] = [Rect2(16, 668, 244, 244), Rect2(272, 668, 244, 244)]
const RINGS: Array[Color] = [Color("17683a"), Color("9a3412"), Color("17683a"), Color("9a3412")]

var state := {}


func _words(p_at: Vector2, p_text: String, p_size: int, p_colour := INK, p_font: Font = MEDIUM, p_width := -1.0, p_align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(p_font, p_at, p_text, p_align, p_width, p_size, p_colour)


func _label(p_box: Rect2, p_text: String) -> void:
	var width := MEDIUM.get_string_size(p_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 20.0
	draw_rect(Rect2(p_box.position, Vector2(width, 34)), Color(PAPER, 0.92))
	_words(p_box.position + Vector2(10, 25), p_text, 22)


func _pixels_a_metre() -> float:
	return MAP.size.x / state.map_metres


func _on_map(p_place: Vector3) -> Vector2:
	return MAP.position + MAP.size / 2.0 + Vector2(p_place.x - state.map_middle, p_place.z) * _pixels_a_metre()


func _draw() -> void:
	if state.is_empty():
		return
	if state.has("card"):
		_draw_card()
		return
	_words(Vector2(16, 66), state.title, 46, WRONG if state.planted else INK)
	if not state.stamp[0].is_empty():
		var width := MEDIUM.get_string_size(state.stamp[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
		draw_rect(Rect2(1904 - width - 28, 24, width + 28, 46), state.stamp[1])
		_words(Vector2(1904 - width - 14, 57), state.stamp[0], 26, Color.WHITE)
	for box: Rect2 in [MAIN, OTHER, MAP]:
		draw_rect(box, QUIET, false, 2.0)
	_label(MAIN, state.main_label)
	if state.has("stamp_speed"):
		draw_rect(Rect2(MAIN.position + Vector2(12, 500), Vector2(400, 48)), PAPER)
		_words(MAIN.position + Vector2(24, 536), state.stamp_speed, 34, INK)
	_label(OTHER, state.other_label)
	if state.zoom:
		draw_rect(ZOOM, Color.WHITE, false, 4.0)
		_label(ZOOM, state.zoom_label)
	# The letters first, and a post's word only where nothing is in its way.
	var taken: Array[Rect2] = []
	for letters: bool in [true, false]:
		for mark: Array in state.marks:
			if mark[3] != letters:
				continue
			var box := _mark_box(mark)
			if letters or not taken.any(func(p_other: Rect2) -> bool: return p_other.grow(4.0).intersects(box)):
				taken.append(box)
				_draw_mark(mark, box)
	_draw_map()
	_draw_feet()
	_draw_verdict()
	_draw_strip()
	_words(Vector2(16, 1068), state.footer, 22, QUIET, REGULAR)


func _mark_box(p_mark: Array) -> Rect2:
	var tall := 30 if p_mark[3] else 20
	var width := MEDIUM.get_string_size(p_mark[1], HORIZONTAL_ALIGNMENT_LEFT, -1, tall).x + 12.0
	return Rect2(p_mark[0] - Vector2(width / 2.0, tall + 12.0), Vector2(width, tall + 4.0))


func _draw_mark(p_mark: Array, p_box: Rect2) -> void:
	var tall := 30 if p_mark[3] else 20
	draw_rect(p_box, p_mark[2] if p_mark[3] else Color(PAPER, 0.9))
	_words(p_box.position + Vector2(6.0, tall * 0.94), p_mark[1], tall, Color.WHITE if p_mark[3] else p_mark[2])


## Only what of a ring is on the map.
func _ring(p_centre: Vector2, p_radius: float, p_colour: Color) -> void:
	for step in 256:
		var one := p_centre + Vector2.from_angle(TAU * step / 256.0) * p_radius
		var next := p_centre + Vector2.from_angle(TAU * (step + 1) / 256.0) * p_radius
		if MAP.has_point(one) and MAP.has_point(next):
			draw_line(one, next, p_colour, 2.5, true)


func _draw_map() -> void:
	var viewer: Variant = state.people.get(state.viewer)
	if viewer != null:
		var centre := _on_map(viewer.place)
		for person: Dictionary in state.people.values():
			if person.sent:
				draw_line(centre, _on_map(person.place), WRONG if person.wrong else RING_SEEN, 4.0 if person.wrong else 2.5, true)
			elif person.wrong:
				draw_dashed_line(centre, _on_map(person.place), WRONG, 4.0, 10.0)
		for index in state.rings.size():
			_ring(centre, state.rings[index] * _pixels_a_metre(), RINGS[index])
	for person: Dictionary in state.people.values():
		var at := _on_map(person.place)
		var large: bool = person.large
		draw_circle(at, 15.0 if large else 6.0, Color.WHITE)
		draw_circle(at, 13.0 if large else 4.5, person.colour)
		if large:
			_words(at + Vector2(-20, 8), person.letter, 22, Color.WHITE, MEDIUM, 40.0, HORIZONTAL_ALIGNMENT_CENTER)
	_label(MAP, "From above: rings at %s m" % " and ".join(state.rings.map(func(p_ring: float) -> String: return "%d" % p_ring)))
	draw_rect(Rect2(MAP.position + Vector2(0, 432), Vector2(592, 34)), Color(PAPER, 0.92))
	_words(MAP.position + Vector2(10, 457), "Line: A's client draws this person", 21)


func _draw_feet() -> void:
	for index in state.feet.size():
		var foot: Dictionary = state.feet[index]
		draw_rect(FEET[index], QUIET, false, 2.0)
		draw_arc(FEET[index].get_center(), 14.0, 0.0, TAU, 32, INK, 2.0, true)
		_label(FEET[index], "Floor under %s" % foot.letter)


func _draw_verdict() -> void:
	var at := Vector2(536 if not state.feet.is_empty() else 16, 668)
	_words(at + Vector2(0, 52), state.large, 54, INK)
	var y := 52.0
	for line: Array in state.lines:
		y += line[2] * 1.24
		_words(at + Vector2(0, y), line[0], line[2], line[1])


## For each person how far the client has them from the server's place, newest at the right, and a dot for each packet.
func _draw_strip() -> void:
	draw_rect(STRIP, Color.WHITE)
	draw_rect(STRIP, QUIET, false, 2.0)
	_words(STRIP.position + Vector2(10, 22), "How far A's client has each person from the server's place, last %d s; full height %d cm. Dots: packets. Red: too far, too old, or not drawn" % [STRIP_SECONDS, STRIP_METRES * 100.0], 19, QUIET)
	var rows: Array = state.arrivals
	if rows.is_empty():
		return
	var left := STRIP.position.x + 48.0
	var right := STRIP.end.x - 8.0
	var tall := minf((STRIP.size.y - 32.0) / rows.size(), 72.0)
	for index in rows.size():
		var row: Dictionary = rows[index]
		var foot := STRIP.position.y + 28.0 + tall * (index + 1)
		var dots := 8.0 if tall >= 18.0 else 0.0
		if tall >= 18.0:
			_words(Vector2(STRIP.position.x + 14, foot - 10), row.letter, int(minf(tall, 26.0)), row.colour)
		for point: Array in row.points:
			var x: float = right - point[0] / STRIP_SECONDS * (right - left)
			var high := tall - dots if point[1] < 0.0 else clampf(point[1] / STRIP_METRES, 0.0, 1.0) * (tall - dots)
			if point[2]:
				high = maxf(high, 0.4 * (tall - dots)) # whoever is only too old is where they should be, and is red all the same
			draw_rect(Rect2(x - 3.0, foot - dots - maxf(high, 1.0), 3.2, maxf(high, 1.0)), WRONG if point[2] else row.colour)
		if dots > 0.0:
			for age: float in row.packets:
				draw_rect(Rect2(right - age / STRIP_SECONDS * (right - left) - 1.0, foot - 5.0, 2.0, 5.0), INK)


func _draw_card() -> void:
	draw_rect(Rect2(0, 0, 1920, 1080), PAPER)
	var y := 190.0
	for line: Array in state.card:
		_words(Vector2(140, y), line[0], line[1], line[2])
		y += line[1] * 1.55
	if not state.stamp[0].is_empty():
		_words(Vector2(140, 100), state.stamp[0], 40, state.stamp[1])
	_words(Vector2(16, 1068), state.footer, 22, QUIET, REGULAR)

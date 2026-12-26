# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends PanelContainer
## The building panel: what to build (shape, sizes, colour, turn), the pieces this person kept, and the piece they
## clicked, with who made it and what may be done with it.

signal build_toggled(p_on: bool)
signal shape_chosen(p_op: int)
signal changed
signal keep_pressed
signal build_from_pressed(p_piece: Dictionary)
signal remove_pressed
signal discard_pressed(p_piece: Dictionary)
signal name_given(p_name: String)

const BuildCommand := preload("build_command.gd")
const Schemes := preload("cube_sandbox_schemes.gd")
const WIDTH := 300.0
## Under the status line at the top right, and this far from the bottom of the window.
const TOP := 72.0
const MARGIN := 16.0
const SHAPES := [[BuildCommand.BOX, "Box"], [BuildCommand.SPHERE, "Ball"], [BuildCommand.CAPSULE, "Pill"], [BuildCommand.TORUS, "Ring"]]
## What each size is called, and how many times the size a person reads is the one on the wire: a ball is named by
## how wide it is, and the wire has its radius.
const SIZE_NAMES := {
	BuildCommand.BOX: [["Wide", 2.0], ["High", 2.0], ["Deep", 2.0]],
	BuildCommand.SPHERE: [["Across", 2.0]],
	BuildCommand.CAPSULE: [["Straight part", 2.0], ["Thick", 2.0]],
	BuildCommand.TORUS: [["Ring across", 2.0], ["Thick", 2.0]],
}
const SLIDER_LEAST_METRES := 0.02
const SLIDER_MOST_METRES := 2.0

var tool: Node3D
var _scheme := Schemes.DEFAULT
var _font_plain: Font = _font("IBMPlexSans-Regular.woff2")
var _font_strong: Font = _font("IBMPlexSans-Medium.woff2")
var _scroll := ScrollContainer.new()
var _column := VBoxContainer.new()
var _toggle := Button.new()
var _name := LineEdit.new()
var _making := VBoxContainer.new()
var _shape_buttons := {}
var _sliders := VBoxContainer.new()
var _swatches: Array[Button] = []
var _turn := HSlider.new()
var _from := Label.new()
var _kept_title := Label.new()
var _kept := VBoxContainer.new()
var _chosen := VBoxContainer.new()
var _chosen_text := Label.new()
var _chosen_buttons := HBoxContainer.new()
var _remove := Button.new()
var _message := Label.new()
var _message_seconds := 0.0


static func _font(p_file: String) -> Font:
	return load("res://cube_sandbox/fonts/" + p_file)


func setup(p_tool: Node3D) -> void:
	tool = p_tool
	custom_minimum_size.x = WIDTH
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	offset_right = -MARGIN
	offset_left = -MARGIN - WIDTH
	offset_top = TOP
	var column := _column
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 10)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.add_child(column)
	add_child(_scroll)
	column.minimum_size_changed.connect(_fit)
	get_viewport().size_changed.connect(_fit)
	_toggle.toggle_mode = true
	_toggle.toggled.connect(func(p_on: bool) -> void: build_toggled.emit(p_on))
	column.add_child(_toggle)

	_making.add_theme_constant_override("separation", 8)
	column.add_child(_making)
	_name.placeholder_text = "Your name, shown on what you build"
	_name.max_length = BuildCommand.NAME_BYTES
	_name.text_submitted.connect(func(_p_text: String) -> void: _name.release_focus())
	_name.focus_exited.connect(take_name)
	_making.add_child(_name)
	var shapes := HBoxContainer.new()
	_making.add_child(shapes)
	for shape: Array in SHAPES:
		var button := Button.new()
		button.text = shape[1]
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(func() -> void: shape_chosen.emit(shape[0]))
		_shape_buttons[shape[0]] = button
		shapes.add_child(button)
	_making.add_child(_sliders)
	var colours := GridContainer.new()
	colours.columns = 12
	colours.add_theme_constant_override("h_separation", 3)
	_making.add_child(colours)
	for index in Schemes.CUBE_COLORS.size():
		var swatch := Button.new()
		swatch.custom_minimum_size = Vector2(19, 24)
		swatch.tooltip_text = "Colour %d" % (index + 1)
		swatch.pressed.connect(func() -> void:
			tool.colour = Schemes.CUBE_COLORS[index]
			refresh())
		_swatches.append(swatch)
		colours.add_child(swatch)
	_turn.min_value = -180
	_turn.max_value = 180
	_turn.step = 5
	_turn.value_changed.connect(func(p_degrees: float) -> void:
		tool.turn = deg_to_rad(p_degrees)
		refresh())
	_making.add_child(_labelled("Turn", _turn, "0°"))
	_from.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_making.add_child(_from)
	_making.add_child(HSeparator.new())
	var labs := Label.new()
	labs.name = "Labs"
	labs.text = "🧪 Labs: cubes still pass through what you build."
	labs.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_making.add_child(labs)

	column.add_child(_chosen)
	_chosen_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_chosen.add_child(_chosen_text)
	_chosen.add_child(_chosen_buttons)
	var keep := Button.new()
	keep.text = "Keep"
	keep.pressed.connect(func() -> void: keep_pressed.emit())
	var from := Button.new()
	from.text = "Build from it"
	from.pressed.connect(func() -> void: build_from_pressed.emit({}))
	_remove.text = "Remove"
	_remove.pressed.connect(func() -> void: remove_pressed.emit())
	for button: Button in [keep, from, _remove]:
		_chosen_buttons.add_child(button)

	_kept_title.text = "Kept pieces"
	column.add_child(_kept_title)
	var scroll := ScrollContainer.new()
	_kept.minimum_size_changed.connect(func() -> void: scroll.custom_minimum_size.y = minf(_kept.get_combined_minimum_size().y, 110.0))
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_kept.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_kept)
	column.add_child(scroll)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.visible = false
	column.add_child(_message)
	show_chosen("", false)
	show_kept([], Callable())
	set_scheme(_scheme)
	refresh()


## As high as its contents, and never past the bottom of the window: then it scrolls.
func _fit() -> void:
	var room := get_viewport_rect().size.y - TOP - MARGIN - 28.0
	_scroll.custom_minimum_size.y = minf(_column.get_combined_minimum_size().y, room)
	reset_size()


func show_name(p_name: String) -> void:
	_name.text = p_name


## What stands in the field is this person's name, whether or not they pressed Enter.
func take_name() -> void:
	var fitted := BuildCommand.fit_name(_name.text)
	if _name.text != fitted:
		_name.text = fitted
	name_given.emit(fitted)


## A name, a slider and what it reads.
func _labelled(p_name: String, p_slider: HSlider, p_value: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	var name_label := Label.new()
	name_label.text = p_name
	name_label.custom_minimum_size.x = 86
	p_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var value_label := Label.new()
	value_label.name = "Value"
	value_label.text = p_value
	value_label.custom_minimum_size.x = 52
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for part: Control in [name_label, p_slider, value_label]:
		row.add_child(part)
	return row


## Everything the tool's state decides. The sliders are made again only when the shape is another.
func refresh() -> void:
	_toggle.set_pressed_no_signal(tool.active)
	_toggle.text = "Stop building" if tool.active else "Build something"
	_making.visible = tool.active
	var names: Array = SIZE_NAMES[tool.op]
	if _sliders.get_meta("op", -1) != tool.op:
		_sliders.set_meta("op", tool.op)
		for child in _sliders.get_children():
			_sliders.remove_child(child)
			child.queue_free()
		for index in names.size():
			var slider := HSlider.new()
			slider.name = "Slider"
			slider.min_value = SLIDER_LEAST_METRES
			slider.max_value = SLIDER_MOST_METRES
			slider.step = 0.01
			slider.exp_edit = true
			slider.value_changed.connect(func(p_metres: float) -> void: _resize_piece(index, p_metres))
			_sliders.add_child(_labelled(names[index][0], slider, ""))
	for index in names.size():
		var metres: float = float(tool.sizes[index]) / 1e6 * float(names[index][1])
		var row := _sliders.get_child(index)
		(row.get_child(1) as HSlider).set_value_no_signal(metres)
		(row.get_child(2) as Label).text = "%d cm" % roundi(metres * 100.0)
	_turn.set_value_no_signal(rad_to_deg(tool.turn))
	(_turn.get_parent().get_child(2) as Label).text = "%d°" % roundi(rad_to_deg(tool.turn))
	_from.visible = not tool.made_from.is_empty()
	var c: Dictionary = Schemes.SCHEMES[_scheme]
	for shape: int in _shape_buttons:
		_style_button(_shape_buttons[shape], shape == tool.op)
	for index in _swatches.size():
		var picked: bool = (tool.colour as Color).is_equal_approx(Schemes.CUBE_COLORS[index])
		for state: String in ["normal", "hover", "pressed", "focus"]:
			_swatches[index].add_theme_stylebox_override(state, _box(Schemes.CUBE_COLORS[index], c.ink if picked else Color.TRANSPARENT, 2, 4, Vector2(2, 2)))
	_style_button(_toggle, tool.active)
	changed.emit()


func _resize_piece(p_index: int, p_metres: float) -> void:
	tool.sizes[p_index] = roundi(p_metres * 1e6 / float(SIZE_NAMES[tool.op][p_index][1]))
	# The hole of a ring stays open: the ring grows with its thickness, and is thinned when it is made small.
	if tool.op == BuildCommand.TORUS and tool.sizes[1] > tool.sizes[0] - BuildCommand.SIZE_LEAST:
		if p_index == 1:
			tool.sizes[0] = tool.sizes[1] + BuildCommand.SIZE_LEAST
		else:
			tool.sizes[0] = maxi(tool.sizes[0], 2 * BuildCommand.SIZE_LEAST)
			tool.sizes[1] = tool.sizes[0] - BuildCommand.SIZE_LEAST
	refresh()


func set_from(p_text: String) -> void:
	_from.text = p_text


## The piece that was clicked; "" for none.
func show_chosen(p_text: String, p_mine: bool) -> void:
	_chosen.visible = not p_text.is_empty()
	_chosen_text.text = p_text
	_remove.visible = p_mine


## p_describe gives the line of a piece.
func show_kept(p_pieces: Array, p_describe: Callable) -> void:
	for child in _kept.get_children():
		_kept.remove_child(child)
		child.queue_free()
	_kept_title.visible = not p_pieces.is_empty()
	(_kept.get_parent() as Control).visible = not p_pieces.is_empty()
	for piece: Dictionary in p_pieces:
		var row := HBoxContainer.new()
		var build := Button.new()
		build.text = p_describe.call(piece)
		build.clip_text = true
		build.tooltip_text = "Build from %s" % build.text
		build.alignment = HORIZONTAL_ALIGNMENT_LEFT
		build.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		build.icon = _colour_icon(Color8(piece.colour[0], piece.colour[1], piece.colour[2]))
		build.pressed.connect(func() -> void: build_from_pressed.emit(piece))
		var discard := Button.new()
		discard.text = "×"
		discard.tooltip_text = "Stop keeping it"
		discard.pressed.connect(func() -> void: discard_pressed.emit(piece))
		row.add_child(build)
		row.add_child(discard)
		_kept.add_child(row)
		_style_button(build, false)
		_style_button(discard, false)


static func _colour_icon(p_colour: Color) -> ImageTexture:
	var image := Image.create(14, 14, false, Image.FORMAT_RGBA8)
	image.fill(p_colour)
	return ImageTexture.create_from_image(image)


func say(p_text: String) -> void:
	_message.text = p_text
	_message.visible = true
	_message_seconds = 6.0


func _process(p_delta: float) -> void:
	if _message.visible:
		_message_seconds -= p_delta
		_message.visible = _message_seconds > 0.0


func set_scheme(p_scheme: String) -> void:
	_scheme = p_scheme
	var c: Dictionary = Schemes.SCHEMES[_scheme]
	add_theme_stylebox_override("panel", _box(c.card, c.rule, 1, 10, Vector2(16, 14)))
	for label: Label in find_children("*", "Label", true, false):
		label.add_theme_font_override("font", _font_plain)
		label.add_theme_font_size_override("font_size", 13)
		label.add_theme_color_override("font_color", c.ink)
	(_making.get_node("Labs") as Label).add_theme_color_override("font_color", c.mute)
	_message.add_theme_color_override("font_color", c.lit_hi)
	_name.add_theme_font_override("font", _font_plain)
	_name.add_theme_font_size_override("font_size", 13)
	_name.add_theme_color_override("font_color", c.ink)
	_name.add_theme_color_override("caret_color", c.ink)
	_name.add_theme_color_override("font_placeholder_color", c.mute)
	for state: String in ["normal", "focus"]:
		_name.add_theme_stylebox_override(state, _box(Color.TRANSPARENT, c.lit if state == "focus" else c.rule, 1, 6, Vector2(10, 6)))
	_kept_title.add_theme_font_override("font", _font_strong)
	for button: Button in find_children("*", "Button", true, false):
		if not _swatches.has(button):
			_style_button(button, false)
	if tool != null:
		refresh()


func _style_button(p_button: Button, p_picked: bool) -> void:
	var c: Dictionary = Schemes.SCHEMES[_scheme]
	p_button.add_theme_font_override("font", _font_strong)
	p_button.add_theme_font_size_override("font_size", 13)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		p_button.add_theme_color_override(state, c.button_text if p_picked else c.ink)
	var plain := _box(c.lit if p_picked else Color.TRANSPARENT, c.lit if p_picked else c.rule, 1, 6, Vector2(10, 6))
	var hover := _box(c.lit if p_picked else Color(c.lit, 0.15), c.lit, 1, 6, Vector2(10, 6))
	for state: String in ["normal", "pressed", "focus", "disabled"]:
		p_button.add_theme_stylebox_override(state, plain)
	for state: String in ["hover", "hover_pressed"]:
		p_button.add_theme_stylebox_override(state, hover)


static func _box(p_fill: Color, p_border: Color, p_width: int, p_radius: int, p_padding: Vector2) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = p_fill
	box.border_color = p_border
	box.set_border_width_all(p_width)
	box.set_corner_radius_all(p_radius)
	box.content_margin_left = p_padding.x
	box.content_margin_right = p_padding.x
	box.content_margin_top = p_padding.y
	box.content_margin_bottom = p_padding.y
	return box

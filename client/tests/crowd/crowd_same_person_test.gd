# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends "crowd_view.gd"
## A person keeps the colour of their hair and clothes when another drawing of them takes over. It needs a graphics card:
##   godot --path . --script res://tests/crowd/crowd_same_person_test.gd -- --baked=FILE --avatars=FILE [--out=DIR]
## The whole avatar, each mesh of the crowd and the one of far_people.gd stand side by side in one light, all as the same person. What is hair and what
## is clothes is found in the picture itself: it is what turns dark when that colour is made black. The mean colour of
## each must be within COLOUR_MOST of the whole avatar's, in each of red, green and blue of 0 to 1 as shown. Two controls,
## which must fail: the crowd in the colours of another person, and one whole avatar that was never dyed.

const Looks := preload("res://cube_sandbox/person_looks.gd")
const COLOUR_MOST := 0.05
const PERSONS := 12
const FarPeople := preload("res://cube_sandbox/far_people.gd")
const DRAWINGS := Crowd.LEVELS + 2
const PIXELS_A_METRE := 300
const APART_METRES := 1.2
const TURNS_DARK := 0.02
const FEWEST_PIXELS := 400

var _problems := PackedStringArray()
var _view := SubViewport.new()
var _avatar: Node3D
var _meshes: Array = []
var _far: MultiMeshInstance3D
var _slot := 0


func _run() -> void:
	_options.people = 1
	_options.seconds = 1.0
	if not build():
		quit(1)
		return
	for node in world.get_children():
		if node is MeshInstance3D or node.get_script() == PuzzleFloor:
			node.visible = false
	crowd._nodes[-1].visible = false
	_view.size = Vector2i(int(DRAWINGS * APART_METRES * PIXELS_A_METRE), 2 * PIXELS_A_METRE)
	_view.msaa_3d = Viewport.MSAA_4X
	_view.world_3d = root.find_world_3d()
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_view)
	var camera := Camera3D.new()
	_view.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.0
	camera.position = Vector3((DRAWINGS - 1) * APART_METRES / 2.0, 0.95, 3.0)
	var parts: Array = []
	for index in 3:
		parts.append(preload("res://cube_sandbox/peer_bodies.gd").Part.new())
		parts[index].valid = true
	var files: PackedStringArray = _options.avatars.split(",", false)
	for kind in files.size():
		_avatar = Avatar.new()
		world.add_child(_avatar)
		if not _avatar.setup(files[kind], Avatar.HEAD_WHOLE, true):
			_problems.append("no avatar")
			break
		var model: Node3D = Avatar.load_model(files[kind])
		world.add_child(model)
		_far = FarPeople.new()
		world.add_child(_far)
		if not _far.make(model):
			_problems.append("no far mesh")
			break
		model.queue_free()
		_slot = _far.take_slot()
		_far.put(_slot, Vector3((DRAWINGS - 1) * APART_METRES, 0.0, 0.0), PI, 1.0, 0.0, 0.0, 1.0)
		_meshes = _avatar.find_children("*", "GeometryInstance3D", true, false)
		Looks.wear(_meshes, 1)
		var skeleton: Skeleton3D = _avatar.skeleton
		var head := skeleton.get_bone_global_rest(skeleton.find_bone("Head")).origin.y
		parts[0].pose = Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, head, 0.0))
		parts[1].pose.origin = Vector3(0.25, 0.75, 0.0)
		parts[2].pose.origin = Vector3(-0.25, 0.75, 0.0)
		crowd.level_by_number = true
		for index in Crowd.LEVELS:
			crowd.dress(index + 1, kind)
			crowd.heard(index + 1, [roundi((index + 1) * APART_METRES * 1e6), 0, 0], [0, 0, 0], 0)
			crowd.hold(index + 1, Vector3((index + 1) * APART_METRES, 0.0, 0.0), PI)
		for frame in 90:
			_avatar.follow(parts, 0.0, FRAME_SECONDS)
			crowd.step(camera.global_position, { 0: 0.0 }, FRAME_SECONDS)
			await process_frame
		await _compare(files[kind].get_file())
		_avatar.queue_free()
		_far.queue_free()
	print("CROWD_SAME_PERSON_PASS" if _problems.is_empty() else "CROWD_SAME_PERSON_FAIL " + ", ".join(_problems))
	quit(0 if _problems.is_empty() else 1)


## Everybody in the picture in these two colours, but the whole avatar in p_whole when that is given.
func _picture(p_hair: Vector3, p_clothes: Vector3, p_whole: Array = []) -> Image:
	var whole := [p_hair, p_clothes] if p_whole.is_empty() else p_whole
	for mesh: GeometryInstance3D in _meshes:
		mesh.set_instance_shader_parameter(&"hair_dye", whole[0])
		mesh.set_instance_shader_parameter(&"clothes_dye", whole[1])
	for index in Crowd.LEVELS:
		var at: int = crowd._slots[index + 1] * Crowd.HEARD_NUMBERS
		crowd._heard[at + 14] = Looks.packed(p_hair)
		crowd._heard[at + 15] = Looks.packed(p_clothes)
	crowd._changed = true
	_far.dye(_slot, [Looks.packed(p_hair), Looks.packed(p_clothes)])
	_far.show_all()
	for frame in 3:
		crowd.step(Vector3(0.0, 1.0, 3.0), { 0: 0.0 }, 0.0)
		await RenderingServer.frame_post_draw
	var picture := _view.get_texture().get_image()
	picture.convert(Image.FORMAT_RGBF)
	return picture


## For each of the drawings, the pixels that are darker in p_dark than in p_light.
func _parts_of(p_light: Image, p_dark: Image) -> Array:
	var found: Array = []
	var wide := int(APART_METRES * PIXELS_A_METRE)
	for index in DRAWINGS:
		var pixels: Array[Vector2i] = []
		for y in p_light.get_height():
			for x in range(index * wide, (index + 1) * wide):
				if p_light.get_pixel(x, y).get_luminance() - p_dark.get_pixel(x, y).get_luminance() > TURNS_DARK:
					pixels.append(Vector2i(x, y))
		found.append(pixels)
	return found


static func _mean(p_picture: Image, p_pixels: Array) -> Vector3:
	var sum := Vector3.ZERO
	for pixel: Vector2i in p_pixels:
		var colour := p_picture.get_pixelv(pixel)
		sum += Vector3(colour.r, colour.g, colour.b)
	return sum / maxf(p_pixels.size(), 1.0)


static func _apart(p_one: Vector3, p_other: Vector3) -> float:
	var off := (p_one - p_other).abs()
	return maxf(off.x, maxf(off.y, off.z))


## Of p_from, the one least like p_colour.
static func _unlike(p_from: Array[Vector3], p_colour: Vector3) -> Vector3:
	var best := p_from[0]
	for colour in p_from:
		if colour.distance_to(p_colour) > best.distance_to(p_colour):
			best = colour
	return best


func _compare(p_name: String) -> void:
	var one := Vector3.ONE
	var light := await _picture(one, one)
	var where := { hair = _parts_of(light, await _picture(Vector3.ZERO, one)), clothes = _parts_of(light, await _picture(one, Vector3.ZERO)) }
	for part: String in where:
		for index in DRAWINGS:
			if where[part][index].size() < FEWEST_PIXELS:
				_problems.append("%s: %d pixels of %s in drawing %d" % [p_name, where[part][index].size(), part, index])
	var worst := { hair = 0.0, clothes = 0.0 }
	var least_of_control := { hair = INF, clothes = INF }
	var least_undyed := { hair = 0.0, clothes = 0.0 }
	Looks.tinted = true
	for person in range(1, PERSONS + 1):
		var dyes := Looks.dyes_of(person)
		var hair := Looks.unpacked(dyes[0])
		var clothes := Looks.unpacked(dyes[1])
		var same := await _picture(hair, clothes)
		var other := await _picture(_unlike(Looks.HAIR, hair), _unlike(Looks.CLOTHES, clothes), [hair, clothes])
		var undyed := await _picture(hair, clothes, [one, one])
		for part: String in where:
			var whole := _mean(same, where[part][0])
			var control := 0.0
			for index in range(1, DRAWINGS):
				worst[part] = maxf(worst[part], _apart(whole, _mean(same, where[part][index])))
				control = maxf(control, _apart(whole, _mean(other, where[part][index])))
				least_undyed[part] = maxf(least_undyed[part], _apart(_mean(undyed, where[part][0]), _mean(undyed, where[part][index])))
			least_of_control[part] = minf(least_of_control[part], control)
		if person == 1 and not String(_options.out).is_empty():
			same.save_png(_options.out.path_join("same_person.png"))
	for part: String in where:
		var holds: bool = worst[part] <= COLOUR_MOST and least_of_control[part] > COLOUR_MOST and least_undyed[part] > COLOUR_MOST
		print("  %s %s, %s of %d persons: the other drawings are at most %.3f from the whole avatar (limit %.2f); control, another person's colours: at least %.3f; control, a whole avatar never dyed: %.3f" % [
				"ok   " if holds else "WRONG", p_name, part, PERSONS, worst[part], COLOUR_MOST, least_of_control[part], least_undyed[part]])
		if not holds:
			_problems.append("%s of %s" % [part, p_name])

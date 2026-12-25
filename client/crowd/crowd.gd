# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends Node3D
## Everybody who has no skeleton: up to MOST people, all of them always drawn, with less detail the farther they are and
## never none. They walk, stand and turn without springs, and their feet keep to the ground.
##
## The main thread touches a person only when a packet of theirs is heard(). Between packets the graphics card takes
## each on by the authority's own step, plants their feet and chooses their mesh (crowd_step.glsl), and draws them
## (crowd_body.gdshader) from poses made once from the avatars that near people wear (crowd_bake.gd). There are up
## to KINDS_MOST kinds of avatar, each with its own meshes and its own length of stride.

const Bake := preload("crowd_bake.gd")
const Packets := preload("res://cube_sandbox/player_packets.gd")
const Looks := preload("res://cube_sandbox/person_looks.gd")
const BODY := preload("crowd_body.gdshader")
const BODY_TOON := preload("crowd_body_toon.gdshader")
const STEP := preload("crowd_step.glsl")
const BAKE := preload("crowd_bake.glsl")
const MOST := 4096
const LEVELS := Bake.LEVELS
const KINDS_MOST := 8
const SHADES := LEVELS * KINDS_MOST # the row of the shades in the list, after every kind's levels
const SHADE := preload("crowd_shade.gdshader")
const HEARD_NUMBERS := 16
const PERSON_BYTES := 224
const ZONES := 64
const ROWS := 8
const RANK_BYTES := 256 + 32 + (SHADES + 1) * 4 + 8 + 4
const COUNTS_AT := 256 + 32
const FRAME_BYTES := 64 + 16 * 16 + KINDS_MOST * 16 + 32 * 4 + ZONES * 16
const EYES_MOST := 4
const MICROMETRES := 1_000_000
const PRESENT := 1
const COVERED := 2
const HELD := 4
const NUMBER_SHIFT := 16
const KIND_SHIFT := 4
const ZONE_SHIFT := 8
## A clock that goes on by more ticks than this in a frame has been set anew.
const CLOCK_LEAP_TICKS := 8.0
const CLOCK_SETTLES_SECONDS := 0.1
const GONE_SECONDS := 0.6
## A level goes as far as a person of this height is Bake.PIXELS_TALL there, and with no more people in it and before it
## than this: HITMAN 2 has 25, 75 and 300 to 7, 15 and 22 m.
const TALL_METRES := 1.65
const PEOPLE_MOST: Array[int] = [10, 50, 150, 300, 600]
## But so far each goes whoever is there, however many that is: nobody close by is ever without their own mesh.
const LEAST_METRES: Array[float] = [2.0, 4.0, 8.0, 8.0, 8.0]
enum Fault { NONE, WRONG_PACE, UNPLANTED, ONE_LEFT_OUT, AT_ONCE, OVER_THE_FLOOR }

## Something wrong on purpose, for a check that has to see it.
var control := Fault.NONE
## For a check that sees the levels side by side.
var level_by_number := false
## Metres for each level but the last instead of what the pixels say; for a check.
var farthest: Array[float] = []
## How many pixels high the picture of an eye is.
var pixels_high := 2208
var people_most := PEOPLE_MOST
var least := LEAST_METRES
## Microseconds that the last step() took of the main thread, and all the heard() since the one before.
var microseconds := 0
var heard_microseconds := 0
## One for each kind, in the order of prepare().
var bakes: Array[RefCounted] = []
var _heard := PackedInt32Array()
var _slots := {} # player -> slot
var _dressed := {} # player -> kind
var _free := PackedInt32Array()
var _going := [] # [slot, seconds left, player]
var _zones := {} # zone -> index of its clock
var _clocks: Array = [] # [tick drawn, ticks a second], or null
var _seconds := 0.0
var _count := 0
var _changed := false
var _strides := PackedByteArray()
var _tall := PackedFloat32Array()
var _anchor := Vector3i.ZERO
var _anchored := false
var _nodes: Array[MultiMeshInstance3D] = []
var _materials: Array[ShaderMaterial] = []
# Of the render thread.
var _device: RenderingDevice
var _owned: Array[RID] = []
var _heard_buffer: RID
var _people_buffer: RID
var _rank_buffer: RID
var _frame_buffer: RID
var _pipeline: RID
var _set: RID
var _people_texture: RID
var _list_texture: RID
var _commands: Array[RID] = []


func _init() -> void:
	name = "Crowd"


func _exit_tree() -> void:
	for material in _materials:
		for parameter: StringName in [&"places", &"normals", &"people", &"list"]:
			material.set_shader_parameter(parameter, null)
	RenderingServer.call_on_render_thread(_release)


## Makes ready to draw people who wear the avatars of p_baked, at most KINDS_MOST: files of tools/bake_crowd_kinds.gd, for
## making one of an avatar takes many seconds.
func prepare(p_baked: PackedStringArray) -> bool:
	if RenderingServer.get_rendering_device() == null:
		print("crowd: no graphics device; nobody is drawn")
		return false
	for file in p_baked.slice(0, KINDS_MOST):
		var bake := Bake.new()
		var problem: String = bake.read(file)
		if problem.is_empty():
			bake.images.clear() # the graphics card has them
			bakes.append(bake)
		else:
			print("crowd: %s" % problem)
	if bakes.is_empty():
		return false
	var strides := PackedFloat32Array()
	for bake in bakes:
		strides.append_array(bake.strides)
		_tall.append(bake.tall)
	strides.resize(KINDS_MOST * 4)
	while _tall.size() < KINDS_MOST:
		_tall.append(TALL_METRES)
	_strides = strides.to_byte_array()
	_begin()
	for bake in bakes:
		var toon: bool = bake.shade_colours[0].w > 0.5
		for level in LEVELS:
			var material := ShaderMaterial.new()
			material.shader = BODY_TOON if toon else BODY
			material.set_shader_parameter(&"row", _nodes.size())
			material.set_shader_parameter(&"painted", level >= 3)
			for parameter: StringName in [&"pictures", &"roughness", &"colours", &"shade_colours", &"edges"]:
				material.set_shader_parameter(parameter, bake.get(parameter))
			_draw(bake.meshes[level], material)
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2.ONE * 1.4
	var shade := ShaderMaterial.new()
	shade.shader = SHADE
	shade.set_shader_parameter(&"row", SHADES)
	_draw(floor_mesh, shade)
	RenderingServer.call_on_render_thread(_make)
	return true


func _begin() -> void:
	_heard.resize(MOST * HEARD_NUMBERS)
	for slot in range(MOST - 1, -1, -1):
		_free.append(slot)
	_clocks.resize(ZONES)


## The row of the list that the node of this index draws.
func _row_of(p_index: int) -> int:
	return SHADES if p_index == bakes.size() * LEVELS else p_index


func _draw(p_mesh: Mesh, p_material: ShaderMaterial) -> void:
	_materials.append(p_material)
	var node := MultiMeshInstance3D.new()
	node.multimesh = MultiMesh.new()
	node.multimesh.mesh = p_mesh
	node.material_override = p_material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3.ONE * -1e5, Vector3.ONE * 2e5)
	add_child(node)
	_nodes.append(node)
	RenderingServer.multimesh_allocate_data(node.multimesh.get_rid(), MOST, RenderingServer.MULTIMESH_TRANSFORM_3D, false, false, true)
	var still := PackedFloat32Array()
	still.resize(MOST * 12)
	for index in MOST:
		still[index * 12] = 1.0
		still[index * 12 + 5] = 1.0
		still[index * 12 + 10] = 1.0
	RenderingServer.multimesh_set_buffer(node.multimesh.get_rid(), still)


func _texture_from(p_rid: RID) -> Texture2DRD:
	var texture := Texture2DRD.new()
	texture.texture_rd_rid = p_rid
	return texture


func _keep(p_rid: RID) -> RID:
	_owned.append(p_rid)
	return p_rid


func _new_texture(p_width: int, p_height: int, p_format: RenderingDevice.DataFormat) -> RID:
	var format := RDTextureFormat.new()
	format.width = p_width
	format.height = p_height
	format.format = p_format
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	return _keep(_device.texture_create(format, RDTextureView.new()))


static func _uniform(p_binding: int, p_type: RenderingDevice.UniformType, p_rid: RID) -> RDUniform:
	var uniform := RDUniform.new()
	uniform.binding = p_binding
	uniform.uniform_type = p_type
	uniform.add_id(p_rid)
	return uniform


func _make() -> void:
	_device = RenderingServer.get_rendering_device()
	var storage := RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	var image := RenderingDevice.UNIFORM_TYPE_IMAGE
	var baker := _keep(_device.shader_create_from_spirv(BAKE.get_spirv()))
	var baking := _device.compute_pipeline_create(baker)
	for index in bakes.size() * LEVELS:
		var made: Array = bakes[index / LEVELS].textures[index % LEVELS]
		var rest := _device.storage_buffer_create(made[0].size(), made[0])
		var bones := _device.storage_buffer_create(made[1].size(), made[1])
		var rows := ceili(made[2] / float(Bake.WIDE))
		var wide := mini(made[2], Bake.WIDE)
		var places := _new_texture(wide, Bake.POSES * rows, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT)
		var normals := _new_texture(wide, Bake.POSES * rows, RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM)
		var uniforms := _device.uniform_set_create([_uniform(0, storage, rest), _uniform(1, storage, bones), _uniform(2, image, places), _uniform(3, image, normals)], baker, 0)
		var sizes := PackedInt32Array([made[2], Bake.POSES, made[3], rows]).to_byte_array()
		var compute := _device.compute_list_begin()
		_device.compute_list_bind_compute_pipeline(compute, baking)
		_device.compute_list_bind_uniform_set(compute, uniforms, 0)
		_device.compute_list_set_push_constant(compute, sizes, sizes.size())
		_device.compute_list_dispatch(compute, ceili(made[2] / 64.0), Bake.POSES, 1)
		_device.compute_list_end()
		for buffer: RID in [rest, bones]:
			_device.free_rid(buffer)
		_materials[index].set_shader_parameter.call_deferred(&"rows", rows)
		_materials[index].set_shader_parameter.call_deferred(&"places", _texture_from(places))
		_materials[index].set_shader_parameter.call_deferred(&"normals", _texture_from(normals))
		_commands.append(RenderingServer.multimesh_get_command_buffer_rd_rid(_nodes[index].multimesh.get_rid()))
	_people_texture = _new_texture(MOST, ROWS, RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT)
	_list_texture = _new_texture(MOST, SHADES + 1, RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT)
	_commands.append(RenderingServer.multimesh_get_command_buffer_rd_rid(_nodes[-1].multimesh.get_rid()))
	for material in _materials:
		material.set_shader_parameter.call_deferred(&"people", _texture_from(_people_texture))
		material.set_shader_parameter.call_deferred(&"list", _texture_from(_list_texture))
	var none := PackedByteArray()
	none.resize(MOST * PERSON_BYTES)
	_people_buffer = _keep(_device.storage_buffer_create(none.size(), none))
	none.resize(MOST * HEARD_NUMBERS * 4)
	_heard_buffer = _keep(_device.storage_buffer_create(none.size(), none))
	none.resize(RANK_BYTES)
	_rank_buffer = _keep(_device.storage_buffer_create(none.size(), none))
	none.resize(FRAME_BYTES)
	_frame_buffer = _keep(_device.uniform_buffer_create(none.size(), none))
	var feet := PackedByteArray()
	for bake in bakes:
		bake.textures.clear()
		feet.append_array(bake.feet.to_byte_array())
	var feet_buffer := _keep(_device.storage_buffer_create(feet.size(), feet))
	var stepper := _keep(_device.shader_create_from_spirv(STEP.get_spirv()))
	_pipeline = _device.compute_pipeline_create(stepper)
	_set = _device.uniform_set_create([_uniform(0, storage, _heard_buffer), _uniform(1, storage, _people_buffer), _uniform(2, storage, feet_buffer),
			_uniform(3, storage, _rank_buffer), _uniform(4, image, _people_texture), _uniform(5, image, _list_texture),
			_uniform(6, RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, _frame_buffer)], stepper, 0)


func _release() -> void:
	for rid in _owned:
		_device.free_rid(rid)
	_owned.clear()
	_set = RID()


## A packet of p_player's: their root in micrometres after p_tick of the island p_zone, and their velocity codes. It is
## drawn by from that tick of step() on. False when there is no room, and somebody else has to draw them.
func heard(p_player: int, p_position_micrometres: Array, p_velocity_codes: Array, p_tick: int, p_zone := 0) -> bool:
	var before := Time.get_ticks_usec()
	var zone := _clock_of(p_zone)
	if zone < 0:
		return false
	var slot: int = _slots.get(p_player, -1)
	if slot < 0:
		slot = _slot_for(p_player)
		if slot < 0:
			return false
	var at := slot * HEARD_NUMBERS
	for axis in 3:
		var place: int = p_position_micrometres[axis]
		var rest := posmod(place, MICROMETRES)
		_heard[at + axis] = (place - rest) / MICROMETRES
		_heard[at + 4 + axis] = rest
		_heard[at + 8 + axis] = Packets.tick_micrometres(p_velocity_codes[axis])
	_heard[at + 7] = _wrapped(p_tick)
	_heard[at + 3] = _next_number(_heard[at + 3]) & ~(HELD | (ZONES - 1) << ZONE_SHIFT) | PRESENT | zone << ZONE_SHIFT
	_changed = true
	heard_microseconds += Time.get_ticks_usec() - before
	return true


## Somebody who comes back while they still fade out is that one again.
func _slot_for(p_player: int) -> int:
	var slot := -1
	for index in _going.size():
		if _going[index][2] == p_player:
			slot = _going[index][0]
			_going.remove_at(index)
			break
	if slot < 0:
		if _free.is_empty():
			return -1
		slot = _free[_free.size() - 1]
		_free.resize(_free.size() - 1)
		var at := slot * HEARD_NUMBERS
		_heard[at + 3] = kind_of(p_player) << KIND_SHIFT
		_heard[at + 11] = _bits(first_turn_of(p_player))
		_heard[at + 12] = _wrapped(hash(p_player))
		_heard[at + 13] = _bits(1.0)
		var dyes := Looks.dyes_of(p_player)
		_heard[at + 14] = dyes[0]
		_heard[at + 15] = dyes[1]
	_slots[p_player] = slot
	_count = maxi(_count, slot + 1)
	return slot


## Which clock is an island's, or -1 when there are too many islands at once.
func _clock_of(p_zone: int) -> int:
	var index: int = _zones.get(p_zone, -1)
	if index >= 0:
		return index
	if _zones.size() >= ZONES:
		var used := {}
		for slot: int in _slots.values():
			used[_heard[slot * HEARD_NUMBERS + 3] >> ZONE_SHIFT & ZONES - 1] = true
		for zone: int in _zones.keys():
			if not used.has(_zones[zone]):
				_zones.erase(zone)
		if _zones.size() >= ZONES:
			return -1
	var taken := _zones.values()
	index = 0
	while taken.has(index):
		index += 1
	_zones[p_zone] = index
	_clocks[index] = null
	return index


static func _bits(p_number: float) -> int:
	return PackedFloat32Array([p_number]).to_byte_array().decode_s32(0)


## Which way p_player faces about +Y, 0 being -Z, before they have walked: by their number, the same for everybody who looks.
static func first_turn_of(p_player: int) -> float:
	return Looks.drawn(p_player, 4, 1000) / 1000.0 * TAU - PI


## Draws p_player so much larger than their avatar.
func resize(p_player: int, p_size: float) -> void:
	var at: int = _slots.get(p_player, -1) * HEARD_NUMBERS + 13
	if at > 0 and _heard[at] != _bits(p_size):
		_heard[at] = _bits(p_size)
		_changed = true


## Which of the avatars given to prepare() p_player wears: the one of dress(), or one by their number, the same everywhere.
func kind_of(p_player: int) -> int:
	return _dressed.get(p_player, posmod(hash(p_player), maxi(bakes.size(), 1)))


## Gives p_player the avatar p_kind, before or after they are heard.
func dress(p_player: int, p_kind: int) -> void:
	_dressed[p_player] = clampi(p_kind, 0, bakes.size() - 1)
	if _slots.has(p_player):
		var at: int = _slots[p_player] * HEARD_NUMBERS + 3
		_heard[at] = _heard[at] & ~((KINDS_MOST - 1) << KIND_SHIFT) | _dressed[p_player] << KIND_SHIFT
		_changed = true


## The low 32 bits, as the signed number that they are.
static func _wrapped(p_value: int) -> int:
	return ((p_value + 0x80000000) & 0xffffffff) - 0x80000000


static func _next_number(p_flags: int) -> int:
	return (p_flags & 0xffff) | ((((p_flags >> NUMBER_SHIFT) + 1) & 0x7fff) << NUMBER_SHIFT)


## Fades p_player out where they are.
func leave(p_player: int) -> void:
	if not _slots.has(p_player):
		return
	var slot: int = _slots[p_player]
	_slots.erase(p_player)
	_heard[slot * HEARD_NUMBERS + 3] &= ~PRESENT
	_going.append([slot, GONE_SECONDS, p_player])
	_changed = true


## p_player is drawn by somebody else, with a skeleton, and here not: from one to the other in a quarter of a second.
func cover(p_player: int, p_covered: bool) -> void:
	var at: int = _slots.get(p_player, -1) * HEARD_NUMBERS + 3
	if at < 0 or bool(_heard[at] & COVERED) == p_covered:
		return
	_heard[at] = _heard[at] | COVERED if p_covered else _heard[at] & ~COVERED
	_changed = true


## Draws p_player at p_root now, when the tick p_tick of their island is drawn, going on from there as their last packet
## says, and turned p_turn about +Y with 0 facing -Z, until the next hold() or heard().
func hold(p_player: int, p_root: Vector3, p_turn: float, p_tick := 0.0) -> void:
	var slot: int = _slots.get(p_player, -1)
	if slot < 0:
		return
	var at := slot * HEARD_NUMBERS
	var whole := floori(p_tick)
	for axis in 3:
		var place := roundi(p_root[axis] * MICROMETRES - _heard[at + 8 + axis] * (p_tick - whole))
		var rest := posmod(place, MICROMETRES)
		_heard[at + axis] = (place - rest) / MICROMETRES
		_heard[at + 4 + axis] = rest
	_heard[at + 7] = _wrapped(whole)
	_heard[at + 11] = _bits(p_turn)
	_heard[at + 3] = _next_number(_heard[at + 3]) | HELD | PRESENT
	_changed = true


func is_there(p_player: int) -> bool:
	return _slots.has(p_player)


func is_held(p_player: int) -> bool:
	return _slots.has(p_player) and _heard[_slots[p_player] * HEARD_NUMBERS + 3] & HELD != 0


func is_drawn(p_player: int) -> bool:
	return _slots.has(p_player) and _heard[_slots[p_player] * HEARD_NUMBERS + 3] & COVERED == 0


## Where p_player is by their newest packet when p_tick of their island is drawn.
func place_of(p_player: int, p_tick: float) -> Vector3:
	var at: int = _slots[p_player] * HEARD_NUMBERS
	var whole := floori(p_tick)
	var moves := _wrapped(whole - _heard[at + 7]) + p_tick - whole
	return Vector3(_heard[at] + (_heard[at + 4] + _heard[at + 8] * moves) * 1e-6, _heard[at + 1] + (_heard[at + 5] + _heard[at + 9] * moves) * 1e-6,
			_heard[at + 2] + (_heard[at + 6] + _heard[at + 10] * moves) * 1e-6)


## Where p_player is by the clock of the island they were last heard from, as of the last step().
func place_shown(p_player: int) -> Vector3:
	var clock: Variant = _clocks[_heard[_slots[p_player] * HEARD_NUMBERS + 3] >> ZONE_SHIFT & ZONES - 1]
	return place_of(p_player, clock[0] if clock != null else float(_heard[_slots[p_player] * HEARD_NUMBERS + 7]))


## Draws everybody as of p_ticks, the tick of each island by its number, for somebody whose head is at p_eyes. Once a frame, for both eyes together: a person
## has one pose and one mesh in the two. p_seen: [Transform3D, Projection] of each eye, and of every other camera there
## is, at most EYES_MOST; who is in the sight of none of them is not drawn. Without it everybody is drawn, wherever a
## camera looks.
func step(p_eyes: Vector3, p_ticks: Dictionary, p_delta: float, p_seen := []) -> void:
	var before := Time.get_ticks_usec()
	for index in range(_going.size() - 1, -1, -1):
		_going[index][1] -= p_delta
		if _going[index][1] <= 0.0:
			_free.append(_going[index][0])
			_going.remove_at(index)
	_seconds += p_delta
	# Places are counted from whole metres near the eyes, where a graphics card's numbers are fine enough.
	var anchor := Vector3i(p_eyes.floor())
	if not _anchored:
		_anchored = true
		_anchor = anchor
	var moved := anchor - _anchor
	_anchor = anchor
	var eyes := p_eyes - Vector3(anchor)
	for node in _nodes:
		node.global_position = Vector3(anchor)
	var frame := PackedInt32Array([anchor.x, anchor.y, anchor.z, _wrapped(roundi(_seconds * 1e6)), moved.x, moved.y, moved.z, _count]).to_byte_array()
	frame.append_array(PackedFloat32Array([eyes.x, eyes.y, eyes.z, p_delta]).to_byte_array())
	frame.append_array(PackedInt32Array([control, int(level_by_number), p_seen.size() if p_seen.size() <= EYES_MOST else 0, 0]).to_byte_array())
	frame.append_array(_sides_of(p_seen, anchor))
	frame.append_array(_strides)
	# std140 has a list of numbers in fours: a level's people, metres at most and at least, and a kind's height.
	var reaches := farthest if not farthest.is_empty() else reaches_of(pixels_high, p_seen)
	for index in 8:
		var level := mini(index, LEVELS - 2)
		frame.append_array(PackedFloat32Array([people_most[level], reaches[level], least[level], _tall[index] / TALL_METRES]).to_byte_array())
	frame.append_array(_clocks_at(p_ticks, p_delta))
	RenderingServer.call_on_render_thread(_dispatch.bind(frame, _heard.slice(0, _count * HEARD_NUMBERS).to_byte_array() if _changed else PackedByteArray(), _count))
	_changed = false
	microseconds = Time.get_ticks_usec() - before


func _clocks_at(p_ticks: Dictionary, p_delta: float) -> PackedByteArray:
	var numbers := PackedByteArray()
	numbers.resize(ZONES * 16)
	for zone: int in _zones:
		var index: int = _zones[zone]
		var clock: Variant = _clocks[index]
		if p_ticks.has(zone):
			var tick: float = p_ticks[zone]
			var rate := float(Packets.TICK_HZ)
			if clock != null and absf(tick - clock[0]) <= CLOCK_LEAP_TICKS:
				rate = lerpf(clock[1], (tick - clock[0]) / p_delta, 1.0 - exp(-p_delta / CLOCK_SETTLES_SECONDS)) if p_delta > 0.0 else clock[1]
			clock = [tick, rate]
			_clocks[index] = clock
		if clock != null:
			var whole := floori(clock[0])
			numbers.encode_s32(index * 16, _wrapped(whole))
			numbers.encode_float(index * 16 + 4, clock[0] - whole)
			numbers.encode_float(index * 16 + 8, clock[1])
	return numbers


## How far each level but the last goes in a picture so many pixels high that is seen with the first of p_seen.
static func reaches_of(p_pixels_high: int, p_seen: Array) -> Array[float]:
	# Without it: half of a headset's 96 degrees.
	var pixels_a_radian := p_pixels_high / 2.0 * (absf((p_seen[0][1] as Projection).y.y) if not p_seen.is_empty() else 0.9)
	var found: Array[float] = []
	for pixels in Bake.PIXELS_TALL:
		found.append(TALL_METRES * pixels_a_radian / pixels)
	return found


## The four sides of what each sees, each looking inward: a normal and how far the anchor is within it.
static func _sides_of(p_seen: Array, p_anchor: Vector3i) -> PackedByteArray:
	var numbers := PackedFloat32Array()
	if p_seen.size() <= EYES_MOST:
		for seen: Array in p_seen:
			var place: Transform3D = seen[0]
			for side: Projection.Planes in [Projection.PLANE_LEFT, Projection.PLANE_TOP, Projection.PLANE_RIGHT, Projection.PLANE_BOTTOM]:
				# The engine's planes look outward.
				var plane := place * (seen[1] as Projection).get_projection_plane(side)
				numbers.append_array([-plane.normal.x, -plane.normal.y, -plane.normal.z, plane.d - plane.normal.dot(Vector3(p_anchor))])
	numbers.resize(16 * 4)
	return numbers.to_byte_array()


func _dispatch(p_frame: PackedByteArray, p_heard: PackedByteArray, p_count: int) -> void:
	if not _set.is_valid() or p_count == 0:
		return
	if not p_heard.is_empty():
		_device.buffer_update(_heard_buffer, 0, p_heard.size(), p_heard)
	_device.buffer_update(_frame_buffer, 0, p_frame.size(), p_frame)
	_device.capture_timestamp("crowd_from")
	var compute := _device.compute_list_begin()
	_device.compute_list_bind_compute_pipeline(compute, _pipeline)
	_device.compute_list_bind_uniform_set(compute, _set, 0)
	for stage in 3:
		var push := PackedInt32Array([stage, 0, 0, 0]).to_byte_array()
		_device.compute_list_set_push_constant(compute, push, push.size())
		_device.compute_list_dispatch(compute, 1 if stage == 1 else ceili(p_count / 64.0), 1, 1)
		_device.compute_list_add_barrier(compute)
	_device.compute_list_end()
	for index in _commands.size():
		_device.buffer_copy(_rank_buffer, _commands[index], COUNTS_AT + _row_of(index) * 4, 4, 4)
	_device.capture_timestamp("crowd_to")


## What the last measured frame's stages took of the graphics card.
func _compute_milliseconds() -> float:
	var from := 0
	var to := 0
	for index in _device.get_captured_timestamps_count():
		var said := _device.get_captured_timestamp_name(index)
		if said == "crowd_from":
			from = _device.get_captured_timestamp_gpu_time(index)
		elif said == "crowd_to":
			to = _device.get_captured_timestamp_gpu_time(index)
	return (to - from) / 1e6


## For checks, on the render thread, and slow: { reach, counts of each level, drawn }, and every person's rows of
## people_texture.
func read_back() -> Dictionary:
	var milliseconds := _compute_milliseconds() # reading a buffer forgets them
	var rank := _device.buffer_get_data(_rank_buffer)
	var counts := PackedInt32Array([0, 0, 0, 0, 0, 0])
	for row in SHADES:
		counts[row % LEVELS] += rank.decode_u32(COUNTS_AT + row * 4)
	var after := COUNTS_AT + SHADES * 4
	return { reach = rank.slice(256, COUNTS_AT).to_float32_array(), counts = counts, drawn = rank.decode_u32(after), there = rank.decode_u32(after + 8),
		compute_milliseconds = milliseconds,
		people = _device.texture_get_data(_people_texture, 0).to_float32_array(), state = _device.buffer_get_data(_people_buffer),
		list = _device.texture_get_data(_list_texture, 0).to_float32_array(), anchor = _anchor }

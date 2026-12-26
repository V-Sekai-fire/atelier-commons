# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## The colours of a person's hair and clothes, by their number alone: the same in a whole avatar, in the crowd and in
## what the wearer sees of themselves, on every client. Nobody is given a height so: that would take a tracked person's
## eyes and hands from where they are, and of somebody far away nothing says whether they are tracked.
##
## They are a stand-in until a message says what a person has chosen, which goes before them.

## Off, everybody wears the avatar's own colours. It stays off until tests/crowd/crowd_same_person_test.gd has passed on a
## graphics card: that a person stays the same goes before that people differ.
static var tinted := false

## Linear, and gentle: the first is none.
const CLOTHES: Array[Vector3] = [Vector3(1.0, 1.0, 1.0), Vector3(0.70, 0.86, 1.25), Vector3(1.25, 0.80, 0.78), Vector3(0.80, 1.12, 0.84), Vector3(1.18, 1.0, 0.76),
	Vector3(0.86, 1.0, 1.16), Vector3(1.16, 0.84, 1.0), Vector3(0.80, 0.80, 0.82), Vector3(1.22, 0.96, 0.66), Vector3(0.98, 0.88, 1.18)]
## Of hair that is white to begin with: white, ash, straw, copper, chestnut, brown, dark brown, black.
const HAIR: Array[Vector3] = [Vector3(1.0, 1.0, 1.0), Vector3(0.42, 0.40, 0.38), Vector3(0.72, 0.52, 0.27), Vector3(0.42, 0.16, 0.06), Vector3(0.20, 0.085, 0.04),
	Vector3(0.12, 0.062, 0.035), Vector3(0.055, 0.032, 0.022), Vector3(0.022, 0.019, 0.020)]
enum Part { OTHER, HAIR, CLOTHES, FEET }
## What makers call the parts of an avatar; VRoid's own names have CLOTH in them, for shoes too.
const NAMED: Array = [[Part.FEET, ["shoe", "stocking", "boots", "socks"]], [Part.HAIR, ["hair", "sheep"]],
	[Part.CLOTHES, ["cloth", "dress", "spats", "tops", "bottoms", "skirt", "huku", "fuku", "wear"]]]
## A colour is ten bits of each part of light, so many of them being 1.
const STEPS := 512.0


## What a material of this name is on. Only hair and clothes are tinted.
static func part_of(p_material_name: String) -> Part:
	var lower := p_material_name.to_lower()
	for named: Array in NAMED:
		for word: String in named[1]:
			if lower.contains(word):
				return named[0]
	return Part.OTHER


## How much of a linear colour on p_part is dyed. Horns and ribbons among the hair have a colour of their own. The shaders
## have the same rule: dye_on() of mtoon_common.gdshaderinc, and crowd_body.gdshaderinc.
static func dyed_share(p_part: Part, p_colour: Color) -> float:
	if p_part == Part.CLOTHES:
		return 1.0
	if p_part != Part.HAIR:
		return 0.0
	return 1.0 - smoothstep(0.15, 0.35, maxf(p_colour.r, maxf(p_colour.g, p_colour.b)) - minf(p_colour.r, minf(p_colour.g, p_colour.b)))


## [what the hair is multiplied by, what the clothes are], each packed.
static func dyes_of(p_player: int) -> PackedInt32Array:
	if not tinted:
		return [packed(Vector3.ONE), packed(Vector3.ONE)]
	var strength := 0.88 + 0.16 * drawn(p_player, 3, 1000) / 999.0
	return [packed(HAIR[drawn(p_player, 1, HAIR.size())]), packed(CLOTHES[drawn(p_player, 2, CLOTHES.size())] * strength)]


## One of p_count by a person's number, by whole numbers alone, so that no engine's version changes it.
static func drawn(p_player: int, p_which: int, p_count: int) -> int:
	var mixed := (p_player & 0xffffffff) ^ p_which * 0x9e3779b1 & 0xffffffff
	for times in 2:
		mixed = (mixed ^ mixed >> 16) * 0x45d9f3b & 0xffffffff
	return (mixed ^ mixed >> 16) % p_count


static func packed(p_colour: Vector3) -> int:
	var steps := Vector3i((p_colour * STEPS).round())
	return steps.x | steps.y << 10 | steps.z << 20


static func unpacked(p_packed: int) -> Vector3:
	return Vector3(p_packed & 1023, p_packed >> 10 & 1023, p_packed >> 20 & 1023) / STEPS


## Colours p_meshes, those of a model with MToon's materials, as p_player's. Other materials keep their colours, and the
## crowd leaves the same ones alone.
static func wear(p_meshes: Array, p_player: int) -> void:
	var dyes := dyes_of(p_player)
	for mesh: Node in p_meshes:
		if mesh is not MeshInstance3D or mesh.mesh == null:
			continue
		for surface in mesh.mesh.get_surface_count():
			var material: Material = mesh.get_active_material(surface)
			var part := part_of(material.resource_name) if material != null else Part.OTHER
			while material is ShaderMaterial:
				material.set_shader_parameter(&"_DyedPart", part)
				material = material.next_pass
		mesh.set_instance_shader_parameter(&"hair_dye", unpacked(dyes[0]))
		mesh.set_instance_shader_parameter(&"clothes_dye", unpacked(dyes[1]))

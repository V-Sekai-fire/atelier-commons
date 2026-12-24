# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends Node3D
## Where the party is and when it moves, shown: a pillar and a ring of the party's radius at its point, and beside
## the viewer's wrist an arrow lying level that points the way, with the distance and the seconds to the next
## move. The point is the seeded schedule's (party_schedule.gd), worked out here from a seed given at launch: no
## authority announces a party yet, so this is a local preview and says so.

const PartySchedule := preload("party_schedule.gd")
const PREVIEW_NOTE := "local preview"
const PILLAR_HEIGHT_METRES := 60.0
const ARROW_LENGTH_METRES := 0.12
## The island's tick in the contract, a second (core.json world.tick_hz).
const TICK_HZ := 32

var seed_value := 0
var period := -1
## The party's point, [x, z] micrometres, and the same in metres on the ground.
var point_micrometres := PackedInt64Array([0, 0])
var point_metres := Vector3.ZERO
var seconds_to_move := 0.0
var distance_metres := 0.0
var featured_lines := PackedStringArray()

var _pillar := MeshInstance3D.new()
var _ring := MeshInstance3D.new()
var arrow := MeshInstance3D.new()
var label := Label3D.new()


func _init() -> void:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(1.0, 0.72, 0.2)
	var pillar := CylinderMesh.new()
	pillar.top_radius = 0.5
	pillar.bottom_radius = 0.5
	pillar.height = PILLAR_HEIGHT_METRES
	_pillar.mesh = pillar
	_pillar.material_override = material
	var ring := TorusMesh.new()
	ring.inner_radius = PartySchedule.RADIUS_METRES - 0.3
	ring.outer_radius = PartySchedule.RADIUS_METRES
	_ring.mesh = ring
	_ring.material_override = material
	# A cone whose tip is the arrow's -Z end.
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = ARROW_LENGTH_METRES / 4.0
	cone.height = ARROW_LENGTH_METRES
	arrow.mesh = cone
	arrow.material_override = material
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size = 0.0008
	label.no_depth_test = true
	for node: Node3D in [_pillar, _ring, arrow, label]:
		node.top_level = true
		add_child(node)


## p_contract_tick: the island's tick, in the contract's ticks. p_wrist: where the arrow is shown, in the world.
func update(p_contract_tick: int, p_wrist: Vector3) -> void:
	var now_period := PartySchedule.period_of_tick(p_contract_tick)
	if now_period != period:
		var bound := (PartySchedule.REGION_HALF_METRES - PartySchedule.MARGIN_METRES) * PartySchedule.MICROMETRES_PER_METRE
		var jump := PartySchedule.MAX_JUMP_METRES * PartySchedule.MICROMETRES_PER_METRE
		if period < 0 or now_period < period:
			period = 0
			point_micrometres = PartySchedule.step(seed_value, 0, point_micrometres, jump, bound)
		while period < now_period:
			period += 1
			point_micrometres = PartySchedule.step(seed_value, period, point_micrometres, jump, bound)
		point_metres = Vector3(point_micrometres[0] / 1e6, 0.0, point_micrometres[1] / 1e6)
	seconds_to_move = float(PartySchedule.ticks_to_next_move(p_contract_tick)) / TICK_HZ
	_pillar.global_position = point_metres + Vector3.UP * PILLAR_HEIGHT_METRES / 2.0
	_ring.global_position = point_metres
	var level := Vector3(point_metres.x - p_wrist.x, 0.0, point_metres.z - p_wrist.z)
	distance_metres = level.length()
	if distance_metres > 1e-6:
		# The cone's tip is its +Y: laid level with the tip toward the party.
		var forward := level / distance_metres
		arrow.global_transform = Transform3D(Basis(forward.cross(Vector3.UP), forward, Vector3.UP), p_wrist)
	label.global_position = p_wrist + Vector3.UP * 0.08
	label.text = "Party %d m, moves in %d s (%s)" % [roundi(distance_metres), ceili(seconds_to_move), PREVIEW_NOTE]
	if not featured_lines.is_empty():
		label.text += "\nFeatured:\n" + "\n".join(featured_lines)


## The way the arrow points, level, in the world.
func arrow_direction() -> Vector3:
	return arrow.global_basis.y

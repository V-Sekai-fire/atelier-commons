# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends Label3D
## A name over a person, turned to the one who looks. Its letters keep one apparent size between two sizes in the
## world, so that they can be read in a headset across a room and do not fill the view up close, and it fades out when
## the two are face to face and when they are far apart.

const LETTER_PIXELS := 64
## The letters' height over the distance: 1.3 degrees, which is about 25 pixels of a headset.
const LETTER_PER_METRE := 0.023
const LETTER_LEAST_METRES := 0.045
const LETTER_MOST_METRES := 0.16
## Gone nearer than the first, whole from the second to the third, gone beyond the fourth.
const NEAR_GONE_METRES := 0.6
const NEAR_WHOLE_METRES := 1.1
const FAR_WHOLE_METRES := 14.0
const FAR_GONE_METRES := 20.0
const ABOVE_HEAD_METRES := 0.36
const FADE_STEPS := 16


func _init() -> void:
	name = "Nameplate"
	top_level = true
	font_size = LETTER_PIXELS
	pixel_size = 1.0 / LETTER_PIXELS
	outline_size = 18
	modulate = Color.WHITE
	outline_modulate = Color(0.04, 0.05, 0.12)
	shaded = false
	double_sided = false
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visible = false


static func letter_metres(p_distance: float) -> float:
	return clampf(p_distance * LETTER_PER_METRE, LETTER_LEAST_METRES, LETTER_MOST_METRES)


static func strength(p_distance: float) -> float:
	return smoothstep(NEAR_GONE_METRES, NEAR_WHOLE_METRES, p_distance) * (1.0 - smoothstep(FAR_WHOLE_METRES, FAR_GONE_METRES, p_distance))


## Over p_head, seen from p_eyes; p_share fades it with the person it belongs to.
func place(p_head: Vector3, p_eyes: Vector3, p_share := 1.0) -> void:
	var distance := p_head.distance_to(p_eyes)
	var shown := strength(distance) * p_share
	visible = shown > 0.01
	if not visible:
		return
	var at := p_head + Vector3.UP * (ABOVE_HEAD_METRES + letter_metres(distance) * 0.5)
	var toward := p_eyes - at
	toward.y = 0.0
	# The size is the node's scale, and the fade goes in steps: a Label3D whose own size or colour is set makes its mesh
	# again, which took a millisecond a frame for each person.
	var turned := Basis.IDENTITY if toward.length() < 0.01 else Basis(Vector3.UP, atan2(toward.x, toward.z))
	global_transform = Transform3D(turned.scaled(Vector3.ONE * letter_metres(distance)), at)
	var step := snappedf(shown, 1.0 / FADE_STEPS)
	if step != modulate.a:
		modulate.a = step
		outline_modulate.a = step

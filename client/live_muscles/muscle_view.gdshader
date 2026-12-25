// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;
#include "muscle_ramp.gdshaderinc"

// A row for each muscle and a column for each point along it: its place, and in alpha the muscle's activation.
uniform sampler2D before : filter_nearest, repeat_disable;
uniform sampler2D last : filter_nearest, repeat_disable;
uniform float share = 1.0;
uniform float work = 1.0; // 0: all of them calm
uniform float size = 1.0;
const float TENDON = 0.0025;

varying vec3 paint;

vec4 point_at(int point, int muscle) {
	return mix(texelFetch(before, ivec2(point, muscle), 0), texelFetch(last, ivec2(point, muscle), 0), share);
}

void vertex() {
	int point = int(UV.x + 0.5);
	int muscle = int(UV.y + 0.5);
	vec4 here = point_at(point, muscle);
	vec3 along = point_at(min(point + 1, 7), muscle).xyz - point_at(max(point - 1, 0), muscle).xyz;
	along = length(along) > 1e-6 ? normalize(along) : vec3(0.0, 1.0, 0.0);
	vec3 side = normalize(cross(along, abs(along.x) < 0.9 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 0.0, 1.0)));
	float thick = length(UV2);
	vec3 out_from = (side * UV2.x + cross(along, side) * UV2.y) / thick;
	float activation = clamp(here.a, 0.0, 1.0) * work;
	float belly = sin(3.14159265 * UV.x / 7.0);
	VERTEX = here.xyz + out_from * size * mix(TENDON, thick * (0.85 + 0.3 * activation), belly);
	NORMAL = out_from;
	// Flat, with a little light from above so that the spindles tell from each other.
	paint = muscle_ramp(sqrt(activation)) * (0.78 + 0.22 * out_from.y);
}

void fragment() {
	ALBEDO = paint;
}

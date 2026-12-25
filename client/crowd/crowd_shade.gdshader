// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// The dark on the floor under one person of a crowd: a soft one under the body and one under each foot that is down.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled, cull_disabled;
uniform sampler2D people : filter_nearest, repeat_disable;
uniform sampler2D list : filter_nearest, repeat_disable;
const int ROW = 40; // after the levels of eight kinds
varying vec2 at;
varying flat vec4 soles; // the middle of each foot, x and z
varying flat vec3 dark; // of the left foot, of the right, how much of the person is there

vec2 turned(vec2 place, float turn) {
	return vec2(place.x * cos(turn) + place.y * sin(turn), place.y * cos(turn) - place.x * sin(turn));
}

void vertex() {
	vec4 entry = texelFetch(list, ivec2(INSTANCE_ID, ROW), 0);
	int person = int(entry.x);
	vec4 root = texelFetch(people, ivec2(person, 0), 0);
	float heading = texelFetch(people, ivec2(person, 1), 0).x;
	vec4 left = texelFetch(people, ivec2(person, 2), 0);
	vec4 right = texelFetch(people, ivec2(person, 3), 0);
	vec4 ankles = texelFetch(people, ivec2(person, 4), 0);
	soles = ankles + vec4(left.xz, right.xz) + vec4(turned(vec2(0.0, 0.05), left.w), turned(vec2(0.0, 0.05), right.w));
	vec4 rows = texelFetch(people, ivec2(person, 5), 0);
	dark = vec3(rows.z, rows.w, entry.y);
	at = VERTEX.xz;
	VERTEX = root.xyz + vec3(turned(at, heading), 0.004).xzy * root.w;
}

void fragment() {
	float body = 0.34 * exp(-dot(at, at) * 9.0);
	float left = 0.45 * dark.x * exp(-dot(at - soles.xy, at - soles.xy) * 110.0);
	float right = 0.45 * dark.y * exp(-dot(at - soles.zw, at - soles.zw) * 110.0);
	ALBEDO = vec3(0.02, 0.02, 0.03);
	ALPHA = (1.0 - (1.0 - body) * (1.0 - left) * (1.0 - right)) * dark.z * smoothstep(0.7, 0.5, length(at));
}

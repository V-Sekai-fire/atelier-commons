// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// Hair as strands: the material of the editor's strands (editor/src/hair-studio/render.js, the path without
// strandDetail), number for number. One instance is one strand of 24 knots; its mesh carries nothing.
shader_type spatial;
// What the material assumes of the blending, for whoever changes that:
// - "Over", in linear light: colour * ALPHA + behind * (1 - ALPHA), a strand at a time. ALBEDO is not multiplied.
// - Depth is tested and never written, so bodies hide strands and strands do not hide each other.
// - Strands come in the order of their instances, which is the editor's and is not by depth. Nothing sorts them, and a
//   blending by depth is as good: neither colour nor coverage looks at what is behind.
// - Some twenty to forty strands lie over a pixel, most with ALPHA below 1. What is behind them must come through as
//   the product of all (1 - ALPHA), and near strands must count for more than far ones; an average over all of them
//   shows as grey, light hair.
// - The coverage is changed for one layer over skin (`background`, below). ALPHA is therefore larger or smaller than
//   the share of the pixel the strand covers, by a factor that depends on the strand's colour only.
// blend_premul_alpha with rendering/oit/enabled drew blocks of white.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled, fog_disabled;

// Per strand and knot: the place at rest and the taper. A row holds `per_row` strands.
uniform highp sampler2D centers : filter_nearest, repeat_disable;
// Per strand: the guide it follows, its shade, its accent and its width.
uniform highp sampler2D fibers : filter_nearest, repeat_disable;
// Per guide and knot: how far it has moved.
uniform highp sampler2D motion : filter_nearest, repeat_disable;
uniform int per_row = 40;
// How much of that is shown: 0 is the hair at rest.
uniform float moving = 0.0;
// The skin about `skull` as a radius by direction, and the body as distances in a box: 0.5 mm a step from 128.
uniform sampler2D skin_radius : filter_linear, repeat_enable;
uniform highp sampler3D body_field : filter_linear, repeat_disable;
uniform bool has_field = false;
uniform vec3 skull = vec3(0.0, 1.61, 0.01);
uniform vec3 field_origin;
uniform vec3 field_size;
uniform float field_cell;

// Half width in metres, gloss, darkness of the roots, lightness of the tips.
uniform vec4 finish;
uniform vec3 tint;
uniform vec3 accent;
uniform vec3 sun;
uniform float power = 1.0;
// How light the lower half is against the upper: the editor's dark hair lies in its own shade there.
uniform float lower = 0.32;
// The editor lays strands over each other in display values and the engine in linear ones, where a dark strand
// covers less. The coverage is changed so that both give the same over what is behind it, which a shader cannot
// know: 0.75 is assumed, the display brightness of fair skin in light. Over anything darker the hair covers a little
// more or less than in the editor.
uniform float background = 0.75;

varying vec4 fiber_color;
varying vec2 hair;

const int KNOTS = 24;

vec4 center(int p_strand, int p_knot) {
	return texelFetch(centers, ivec2((p_strand % per_row) * KNOTS + clamp(p_knot, 0, KNOTS - 1), p_strand / per_row), 0);
}

vec3 moved(int p_guide, int p_knot) {
	return texelFetch(motion, ivec2(clamp(p_knot, 0, KNOTS - 1), p_guide), 0).xyz * moving;
}

float gap(vec3 p_place) {
	return (textureLod(body_field, p_place, 0.0).r * 255.0 - 128.0) * 0.0005;
}

vec3 drape(vec3 p) {
	if (p.y > 1.53) {
		return p;
	}
	for (int turn = 0; turn < 3; turn++) {
		vec3 q = ((p - field_origin) / field_cell + 0.5) / field_size;
		if (any(lessThan(q, vec3(0.01))) || any(greaterThan(q, vec3(0.99)))) {
			break;
		}
		float distance_to_body = gap(q);
		if (distance_to_body >= 0.0059) {
			break;
		}
		vec3 h = 1.0 / field_size;
		vec3 g = vec3(gap(q + vec3(h.x, 0.0, 0.0)) - gap(q - vec3(h.x, 0.0, 0.0)),
				gap(q + vec3(0.0, h.y, 0.0)) - gap(q - vec3(0.0, h.y, 0.0)),
				gap(q + vec3(0.0, 0.0, h.z)) - gap(q - vec3(0.0, 0.0, h.z)));
		float r = length(g);
		p += r < 1e-6 ? vec3(0.0, 0.012, 0.0) : g / r * min(0.025, (0.006 - distance_to_body) * min(1.4, 0.012 / r));
	}
	return p;
}

vec3 outside_skin(vec3 p, float station) {
	vec3 r = p - skull;
	float len = length(r);
	if (station == 0.0 || len > 0.2 || len < 1e-6 || r.y < -0.135) {
		return p;
	}
	float margin = mix(0.00055, 0.0028, smoothstep(0.0, 4.0, station));
	float horizontal = length(r.xz);
	float neck = 0.0;
	if (r.y < -0.041 && horizontal > 0.0001) {
		float face = smoothstep(0.3, 0.7, r.z / horizontal) * smoothstep(-0.114, -0.084, r.y);
		neck = smoothstep(0.041, 0.067, -r.y) * (1.0 - face);
	}
	float latitude = atan(r.y, horizontal);
	float angle = mix(latitude, max(latitude, -0.91), neck);
	vec2 uv = vec2(0.5 + atan(r.x, r.z + 1e-7) / 6.2831853, 0.5 + angle / 3.14159265);
	float skin = 0.2 * textureLod(skin_radius, uv, 0.0).r;
	float radial = max(0.0, (skin + margin) / len - 1.0);
	vec3 fitted = p + r * radial;
	if (neck == 0.0) {
		return fitted;
	}
	float radius = skin * max(0.6137457894, horizontal / len) + margin;
	float side = smoothstep(-0.135, -0.121, r.y) * max(0.0, radius / horizontal - 1.0);
	return fitted + neck * (vec3(r.x, 0.0, r.z) * side - r * radial);
}

vec3 display_of(vec3 c) {
	return mix(1.055 * pow(max(c, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055, 12.92 * c, lessThanEqual(c, vec3(0.0031308)));
}

vec3 linear_of(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThanEqual(c, vec3(0.04045)));
}

void vertex() {
	int strand = INSTANCE_ID;
	int j = VERTEX_ID / 2;
	float across = VERTEX_ID % 2 == 0 ? -1.0 : 1.0;
	vec4 fiber = texelFetch(fibers, ivec2(strand % 1024, strand / 1024), 0);
	int guide = int(fiber.x);
	vec4 here = center(strand, j);
	vec3 rest = here.xyz;
	vec3 p = rest;
	vec3 along = center(strand, j + 1).xyz - center(strand, j - 1).xyz;
	if (moving > 0.0) {
		p += moved(guide, j);
		along += moved(guide, j + 1) - moved(guide, j - 1);
	}
	if (has_field && j > 0) {
		p = drape(p);
	}
	float station = float(j);
	float t = station / 23.0;
	p = outside_skin(p, station);
	mat3 turn = mat3(MODELVIEW_MATRIX);
	vec3 place = (MODELVIEW_MATRIX * vec4(p, 1.0)).xyz;
	vec3 T = normalize(turn * along + vec3(1e-8));
	// Each eye has a place of its own: the strand is turned to the one that is drawn.
	vec3 V = normalize(EYE_OFFSET - place);
	vec3 lateral = normalize(cross(T, V) + vec3(1e-8));
	float width = finish.x * here.w * fiber.w * (1.0 - 0.95 * smoothstep(0.69, 1.0, t));
	// A physical half width in pixels, and the edge a filter's radius outside it.
	float pixels = 0.5 * VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1]) / max(0.001, -place.z);
	float radius = width * pixels;
	float edge = across * (radius + 0.72);
	place += lateral * (edge / pixels);
	hair = vec2(edge, radius);
	VERTEX = place;
	NORMAL = V;

	vec3 n = normalize(turn * vec3(rest.x, max(0.0, rest.y - skull.y), rest.z - skull.z) + vec3(1e-8));
	vec3 l = normalize(mat3(VIEW_MATRIX) * sun);
	float facing = clamp(dot(n, l) * 0.55 + 0.54, 0.09, 1.0);
	float diffuse = sqrt(max(0.0, 1.0 - pow(abs(dot(T, l)), 2.0)));
	float h = dot(T, normalize(l + V));
	float a = exp(-pow(abs(h - 0.06) * 6.0, 2.0));
	float b = exp(-pow(abs(h + 0.21) * 4.0, 2.0));
	float studio = exp(-pow(abs(dot(T, normalize(V + vec3(0.32, 0.58, 0.3)))) * 5.0, 2.0));
	float occlusion = mix(1.0 - finish.z, 1.0, smoothstep(0.0, 0.18, t));
	vec3 pigment = mix(tint, accent, fiber.z * smoothstep(0.14, 0.44, t));
	vec3 c = pigment * (0.63 + diffuse * facing * 1.25) * (1.0 + finish.w * t);
	c += finish.y * facing * (a * vec3(0.23, 0.217, 0.204) + b * (sqrt(pigment) * 0.32));
	float facing_view = dot(n, V);
	c += vec3(0.021, 0.023, 0.03) * pow(1.0 - abs(facing_view), 4.0) * diffuse;
	c *= mix(1.0, lower, smoothstep(0.34, 0.67, t));
	c += finish.y * studio * vec3(0.127, 0.13, 0.135) * (0.3 + 0.7 * max(0.0, facing_view));
	float visibility = mix(0.28, 1.0, smoothstep(-0.42, 0.28, facing_view));
	visibility *= mix(smoothstep(-0.08, 0.2, facing_view), 1.0, smoothstep(0.15, 0.42, t));
	fiber_color = vec4(c * occlusion * fiber.y * power * 0.87, mix(visibility, 1.0, smoothstep(0.53, 0.84, t)));
}

void fragment() {
	float r = hair.y;
	float coverage = clamp(min(2.0 * r, r + 0.72 - abs(hair.x)) / 1.44, 0.0, 1.0) * fiber_color.a;
	float shown = dot(display_of(fiber_color.rgb), vec3(0.2126, 0.7152, 0.0722));
	float over = linear_of(vec3(mix(background, shown, coverage))).r;
	float from = linear_of(vec3(background)).r;
	float to = linear_of(vec3(shown)).r;
	ALBEDO = fiber_color.rgb;
	ALPHA = abs(to - from) < 1e-4 ? coverage : clamp((over - from) / (to - from), 0.0, 1.0);
}

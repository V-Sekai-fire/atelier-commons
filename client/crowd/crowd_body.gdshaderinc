// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// One person of a crowd: the baked poses of crowd_bake.gd, blended, on the feet and at the place that crowd_step.glsl
// worked out. An instance is only its number in the list of its mesh level.
// With TOON it is lit as MToon lights the avatars that near people wear, without its outline.
render_mode cull_disabled;
uniform sampler2D places : filter_nearest, repeat_disable;
uniform sampler2D normals : filter_nearest, repeat_disable;
uniform sampler2D people : filter_nearest, repeat_disable;
uniform sampler2D list : filter_nearest, repeat_disable;
uniform sampler2DArray pictures : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform int row = 0; // of the list: five for each kind of avatar, a level each
uniform int rows = 1; // of a pose in those textures
uniform bool dyes = true;
uniform bool marks = false; // for a check: each point has its own place at rest for a colour
uniform float roughness[24];
uniform vec4 colours[24];
uniform vec4 shade_colours[24]; // w: 1 with MToon
uniform vec3 edges[24]; // where the shade begins, how hard it is, the least alpha
uniform bool painted = false; // the colours are the vertices' own
varying flat vec3 shares; // how much of the person is there; the change of level; which side of it
varying flat vec4 tints;
varying flat float layer;
varying vec3 rest;
varying flat float number;
varying vec3 facing_eye;

const int STANDING = 4;
const int PHASES = 32;

vec3 turned(vec3 at, float turn) {
	float c = cos(turn);
	float s = sin(turn);
	return vec3(at.x * c + at.z * s, at.y, at.z * c - at.x * s);
}

const int WIDE = 4096;

ivec2 kept(int vertex_id, int pose) {
	return ivec2(vertex_id % WIDE, pose * rows + vertex_id / WIDE);
}

void vertex() {
	rest = VERTEX;
	vec4 entry = texelFetch(list, ivec2(INSTANCE_ID, row), 0);
	int person = int(entry.x);
	number = entry.x;
	vec4 root = texelFetch(people, ivec2(person, 0), 0);
	vec4 moves = texelFetch(people, ivec2(person, 1), 0); // heading, phase, walk, jog
	vec4 looks = texelFetch(people, ivec2(person, 5), 0); // standing pose, sway, tints
	float at = moves.y * float(PHASES);
	int phase = int(at) % PHASES;
	int next = (phase + 1) % PHASES;
	vec3 place = texelFetch(places, kept(VERTEX_ID, int(looks.x)), 0).xyz;
	vec3 normal = texelFetch(normals, kept(VERTEX_ID, int(looks.x)), 0).xyz;
	if (moves.z > 0.0) {
		vec3 going = mix(texelFetch(places, kept(VERTEX_ID, STANDING + phase), 0).xyz, texelFetch(places, kept(VERTEX_ID, STANDING + next), 0).xyz, fract(at));
		vec3 facing = texelFetch(normals, kept(VERTEX_ID, STANDING + phase), 0).xyz;
		if (moves.w > 0.0) {
			going = mix(going, mix(texelFetch(places, kept(VERTEX_ID, STANDING + PHASES + phase), 0).xyz,
					texelFetch(places, kept(VERTEX_ID, STANDING + PHASES + next), 0).xyz, fract(at)), moves.w);
			facing = mix(facing, texelFetch(normals, kept(VERTEX_ID, STANDING + PHASES + phase), 0).xyz, moves.w);
		}
		place = mix(place, going, moves.z);
		normal = mix(normal, facing, clamp(moves.z, 0.0, 1.0));
	}
	// The foot stays on its print, and the leg goes with it by how far down the leg a vertex is.
	float leg = UV2.x;
	if (leg != 0.0) {
		vec4 off = texelFetch(people, ivec2(person, leg > 0.0 ? 2 : 3), 0);
		vec4 ankles = texelFetch(people, ivec2(person, 4), 0);
		vec3 ankle = leg > 0.0 ? vec3(ankles.x, 0.0, ankles.y) : vec3(ankles.z, 0.0, ankles.w);
		place += (turned(place - ankle, off.w) + ankle - place + off.xyz) * abs(leg);
	}
	float still = 1.0 - clamp(moves.z, 0.0, 1.0);
	place.x += sin(looks.y) * 0.007 * place.y * place.y * still;
	place.z += sin(looks.y * 1.7) * 0.004 * place.y * place.y * still;
	VERTEX = root.xyz + turned(place, moves.x) * root.w;
	NORMAL = turned(normalize(normal * 2.0 - 1.0), moves.x);
	shares = entry.yzw;
	tints = texelFetch(people, ivec2(person, 6), 0);
	layer = UV2.y;
}

// Linear, and gentle: the first is none.
const vec3 CLOTHES[10] = { vec3(1.0), vec3(0.70, 0.86, 1.25), vec3(1.25, 0.80, 0.78), vec3(0.80, 1.12, 0.84), vec3(1.18, 1.0, 0.76),
	vec3(0.86, 1.0, 1.16), vec3(1.16, 0.84, 1.0), vec3(0.80, 0.80, 0.82), vec3(1.22, 0.96, 0.66), vec3(0.98, 0.88, 1.18) };

float noise(vec2 at) {
	return fract(52.9829189 * fract(dot(floor(at), vec2(0.06711056, 0.00583715))));
}

void fragment() {
	if (shares.x < 1.0 && shares.x <= noise(FRAGCOORD.yx + 17.0)) {
		discard;
	}
	if (shares.y < 1.0 && (noise(FRAGCOORD.xy) < shares.y) != (shares.z > 0.5)) {
		discard;
	}
	int surface = int(layer + 0.5);
	vec4 texel = painted ? vec4(COLOR.rgb, 1.0) : texture(pictures, vec3(UV, layer)) * colours[surface];
	if (!painted && texel.a < edges[surface].z) {
		discard;
	}
	vec3 colour = texel.rgb;
	if (dyes && int(COLOR.a * 4.0 + 0.5) == 2) {
		colour *= CLOTHES[int(tints.z)] * tints.w;
	}
	ALBEDO = colour;
	ROUGHNESS = roughness[surface];
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
#ifdef TOON
	facing_eye = NORMAL;
	if (shade_colours[surface].w > 0.5) {
		ALBEDO = max(colour, vec3(0.0001)) * 0.82; // what MToon takes of the light from all around
		ROUGHNESS = 1.0;
		SPECULAR = 0.0;
	}
#endif
	if (marks) {
		ALBEDO = vec3(0.0);
		SPECULAR = 0.0; // or the light on a sole would be read as its place
		ROUGHNESS = 1.0;
		EMISSION = vec3(rest.xz + 0.5, 1.0 + number);
	}
}

#ifdef TOON
void light() {
	int surface = int(layer + 0.5);
	float falls = dot(normalize(facing_eye), LIGHT);
	if (marks || shade_colours[surface].w < 0.5) {
		DIFFUSE_LIGHT += max(falls, 0.0) * ATTENUATION * LIGHT_COLOR / PI;
	} else {
		float lit = (falls * 0.5 + 0.5) * ATTENUATION * 2.0 - 1.0;
		vec3 edge = edges[surface];
		lit = clamp((lit - edge.x) / max(0.00001, mix(1.0, edge.x, edge.y) - edge.x), 0.0, 1.0);
		// The shade's colour is of the picture, and what is drawn is multiplied by ALBEDO.
		vec3 dark = shade_colours[surface].rgb / max(colours[surface].rgb, vec3(0.0001));
		DIFFUSE_LIGHT += mix(dark, vec3(1.0), lit) * LIGHT_COLOR / PI;
	}
}
#endif

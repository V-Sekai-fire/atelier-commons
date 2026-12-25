#[compute]
#version 450
// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// Skins every vertex of a crowd mesh in every pose, once, into two textures: a column a vertex, `rows` rows a pose.
layout(local_size_x = 64) in;
const int WIDE = 4096;
layout(set = 0, binding = 0, std430) readonly buffer Rest { vec4 rest[]; }; // a vertex: place, normal, bones, weights
layout(set = 0, binding = 1, std430) readonly buffer Bones { mat4 bones[]; }; // a pose, a bone
layout(set = 0, binding = 2, rgba16f) uniform restrict writeonly image2D places;
layout(set = 0, binding = 3, rgba8) uniform restrict writeonly image2D normals;
layout(push_constant) uniform Sizes { int vertices; int poses; int bone_count; int rows; };

void main() {
	int vertex = int(gl_GlobalInvocationID.x);
	int pose = int(gl_GlobalInvocationID.y);
	if (vertex >= vertices || pose >= poses) {
		return;
	}
	ivec4 held = ivec4(rest[vertex * 4 + 2]);
	vec4 weight = rest[vertex * 4 + 3];
	mat4 turn = mat4(0.0);
	for (int k = 0; k < 4; k++) {
		turn += bones[pose * bone_count + held[k]] * weight[k];
	}
	imageStore(places, ivec2(vertex % WIDE, pose * rows + vertex / WIDE), vec4((turn * vec4(rest[vertex * 4].xyz, 1.0)).xyz, 1.0));
	imageStore(normals, ivec2(vertex % WIDE, pose * rows + vertex / WIDE), vec4(normalize(mat3(turn) * rest[vertex * 4 + 1].xyz) * 0.5 + 0.5, 0.0));
}

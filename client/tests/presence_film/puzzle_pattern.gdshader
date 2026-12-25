// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// The PuzzleBoard, drawn from its two code tables (puzzle_code.gd), so that it is exact at every distance: UV is in
// squares of the 501 x 501 master, columns along U and rows along V. Where a pixel covers much of a square the
// pattern goes to the mean of its two colours by the area that the pixel covers, so it does not shimmer.
shader_type spatial;
render_mode unshaded, cull_disabled;

uniform sampler2D code : filter_nearest, repeat_disable;
uniform vec4 dark : source_color;
uniform vec4 light : source_color;
// A PuzzlePole comes round to itself after so many rows, counted from start_row; 0 for a board.
uniform int rows_around = 0;
uniform int start_row = 0;
varying vec2 square;

const float DOT_RADIUS = 1.0 / 6.0;

void vertex() {
	square = UV;
}

// The integral of a square wave of period 2 that is -1 and then 1.
vec2 wave_sum(vec2 at) {
	return abs(fract(at * 0.5) * 2.0 - 1.0);
}

int turned(int row) {
	return rows_around == 0 ? row : start_row + ((row - start_row) % rows_around + rows_around) % rows_around;
}

void fragment() {
	vec2 wide = max(max(abs(dFdx(square)), abs(dFdy(square))), vec2(1e-5));
	// Wider where squares are about as small as pixels: a box as wide as the pixel alone still beats with the grid.
	wide *= 1.0 + smoothstep(vec2(0.1), vec2(0.5), wide);
	vec2 waves = (wave_sum(square + wide * 0.5) - wave_sum(square - wide * 0.5)) / wide;
	float share = 0.5 - 0.5 * waves.x * waves.y; // black where the column and the row are both even
	// The nearest edge between two squares, and the dot in the middle of it.
	vec2 whole = floor(square);
	vec2 inside = square - whole - 0.5;
	bool sideways = abs(inside.x) > abs(inside.y);
	vec2 dot_at = sideways ? vec2(whole.x + step(0.0, inside.x), whole.y + 0.5) : vec2(whole.x + 0.5, whole.y + step(0.0, inside.y));
	int column = int(whole.x) - (sideways && inside.x < 0.0 ? 1 : 0);
	int row = turned(int(whole.y) - (!sideways && inside.y < 0.0 ? 1 : 0));
	int along = sideways ? column : row;
	int turn = sideways ? row : column;
	vec2 bits = texelFetch(code, ivec2(((along % 167) + 167) % 167, ((turn % 3) + 3) % 3), 0).rg;
	float value = sideways ? bits.r : bits.g;
	float pixel = max(wide.x, wide.y);
	float covered = smoothstep(DOT_RADIUS + pixel * 0.5, DOT_RADIUS - pixel * 0.5, distance(square, dot_at)) * (1.0 - smoothstep(0.25, 0.6, pixel));
	ALBEDO = mix(dark.rgb, light.rgb, mix(share, value, covered));
}

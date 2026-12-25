// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// From calm to active, darker to lighter all the way. A muscle at work in a walk uses a few hundredths of what it has,
// so the ramp goes by the root of the activation; the legend has its marks at the same places.
vec3 muscle_ramp(float root) {
	const vec3 CALM = vec3(0.035, 0.055, 0.19);
	const vec3 SOME = vec3(0.42, 0.10, 0.36);
	const vec3 MUCH = vec3(0.92, 0.30, 0.09);
	const vec3 FULL = vec3(1.0, 0.86, 0.32);
	root = clamp(root, 0.0, 1.0);
	return root < 0.22 ? mix(CALM, SOME, root / 0.22) : root < 0.5 ? mix(SOME, MUCH, (root - 0.22) / 0.28) : mix(MUCH, FULL, (root - 0.5) / 0.5);
}

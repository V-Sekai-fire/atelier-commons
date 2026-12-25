#[compute]
#version 450
// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// Moves everybody of a crowd one frame on, in three stages: STEP goes on from each person's last packet and plants
// their feet; RANK says how far each mesh level goes, so that no level holds more people than it may; LIST writes who
// is drawn by which level.
//
// Where a person is after n ticks is root + n * step in whole micrometres, which is step_root of
// cube_sandbox/player_packets.gd taken n times: its step is rounded once a tick, and is the same in each. What is
// drawn goes there from where it was along a cubic that sets out at the speed it has, so that a late packet is no leap.
layout(local_size_x = 64) in;
const int LEVELS = 6, KINDS_MOST = 8, SHADES = LEVELS * KINDS_MOST, ZONES = 64;

struct Heard { // whole numbers, written by crowd.gd
	ivec3 metres; int flags;
	ivec3 micrometres; int tick;
	ivec3 step; int turn; // micrometres a tick; the turn of one who is held or has not walked yet, as a float's bits
	int seed; int size; int hair; int clothes; // the size over the avatar's own, as a float's bits; two colours of person_looks.gd
};
struct Person {
	vec4 drawn; // from the anchor; w: the heading
	vec4 speed; // of what is drawn; w: the phase of the stride
	vec4 off; // from where the packets have them; w: the walk
	vec4 off_speed; // w: the jog
	vec4 left; // how far the left foot is from its place in the pose, about the world's axes; w: its turn from the heading
	vec4 right;
	vec4 ankles; // where the pose had each ankle
	vec4 stepping; // of one who stands: the time in a step of the left foot and the right; fade; covered
	ivec4 level; // to, from, packet number, 1 once seen
	vec4 change; // of level, 0 to 1; seconds until off has run out; the size
	Heard now; // what they are drawn by: the newest heard whose tick has come
};
layout(set = 0, binding = 0, std430) readonly buffer HeardBuffer { Heard heard[]; };
layout(set = 0, binding = 1, std430) buffer PeopleBuffer { Person persons[]; };
layout(set = 0, binding = 2, std430) readonly buffer FeetBuffer { vec4 feet[]; }; // a pose, a foot: ankle x, z, on the ground, share of the swing
layout(set = 0, binding = 3, std430) buffer RankBuffer { uint bins[64]; float reach[8]; uint counts[SHADES + 1]; uint ranked; uint there; };
layout(set = 0, binding = 4, rgba32f) uniform restrict writeonly image2D people_out;
layout(set = 0, binding = 5, rgba32f) uniform restrict writeonly image2D list_out;
layout(set = 0, binding = 6, std140) uniform Frame {
	ivec4 anchor; // whole metres; w: a time in microseconds
	ivec4 moved; // the anchor's own move since the last frame; w: how many people
	vec4 eyes; // from the anchor; w: seconds since the last frame
	ivec4 wrong; // a control, or 0; y: 1 puts each person in a level by their number; z: eyes
	vec4 planes[16]; // four sides of what each eye sees, about the anchor, looking in
	vec4 strides_of[KINDS_MOST]; // metres of a walk, of a jog, their speeds, on the mesh as it is
	// For each level but the last: people, metres to which it goes at most, and whoever is there. w is a kind's: how much
	// taller than most.
	vec4 levels[8];
	ivec4 clocks[ZONES]; // of each island: the tick drawn, its fraction and how many go by in a second, as floats' bits
};
layout(push_constant) uniform Stage { int stage; int a; int b; int c; };

const int PRESENT = 1, COVERED = 2, HELD = 4;
const int NUMBER_SHIFT = 16, KIND_SHIFT = 4, ZONE_SHIFT = 8;
const int STANDING = 4, PHASES = 32, POSES = STANDING + 2 * PHASES;
const float PI = 3.14159265358979;
// As player_feed.gd corrects a near person: BLEND_SECONDS and BLEND_MOST_METRES.
const float BLEND_SECONDS = 0.3;
const float LEAP_METRES = 3.0;
const float CLOCK_LEAP_METRES = 0.25;
const float COMES_SECONDS = 0.3, COVER_SECONDS = 0.25, LEVEL_SECONDS = 0.18;
const float STEP_SECONDS = 0.45;
const float TIDY_METRES = 0.07, TIDY_TURN = 0.45;
const float REACH_METRES = 0.30, REACH_TURN = 0.9;

float hash(uint n) {
	n = (n ^ 61u) ^ (n >> 16);
	n *= 9u;
	n ^= n >> 4;
	n *= 0x27d4eb2du;
	n ^= n >> 15;
	return float(n & 0xffffffu) / 16777216.0;
}

float wrapped(float turn) {
	return turn - 2.0 * PI * floor((turn + PI) / (2.0 * PI));
}

vec2 turned(vec2 at, float turn) { // x and z about +Y
	float c = cos(turn), s = sin(turn);
	return vec2(at.x * c + at.y * s, at.y * c - at.x * s);
}

vec4 foot_at(int kind, int cycle, float phase, int side) {
	float at = phase * float(PHASES);
	int one = int(at) % PHASES;
	vec4 from = feet[(kind * POSES + STANDING + cycle * PHASES + one) * 2 + side];
	vec4 to = feet[(kind * POSES + STANDING + cycle * PHASES + (one + 1) % PHASES) * 2 + side];
	if (to.w < from.w) {
		to.w = 1.0; // the swing ends in that row
	}
	return vec4(mix(from.xy, to.xy, fract(at)), from.z, mix(from.w, to.w, fract(at)));
}

float size_of(int who) {
	return intBitsToFloat(heard[who].size);
}

vec4 colour_of(int packed) {
	return vec4(ivec3(packed, packed >> 10, packed >> 20) & 1023, 512.0) / 512.0;
}

// As far as one of the usual height is who looks as tall.
float looks_far(vec3 place, int who, int kind) {
	return length(place - eyes.xyz) / (size_of(who) * levels[kind].w);
}

void step_person(int who) {
	Heard news = heard[who];
	Person p = persons[who];
	bool present = (news.flags & PRESENT) != 0;
	if (!present && p.level.w == 0) {
		return;
	}
	float seconds = eyes.w;
	int kind = (news.flags >> KIND_SHIFT) & (KINDS_MOST - 1);
	vec4 strides = strides_of[kind];
	// Somebody who is measured does not grow in one frame.
	float size = p.level.w == 0 ? size_of(who) : p.change.z + clamp(size_of(who) - p.change.z, -0.1 * eyes.w, 0.1 * eyes.w);
	p.change.z = size;
	uint seed = uint(news.seed);

	// What is said of a tick to come is taken when it comes; what another island says goes by that one's clock at once.
	int zone = (news.flags >> ZONE_SHIFT) & (ZONES - 1);
	bool held = (news.flags & HELD) != 0;
	bool was_held = (p.now.flags & HELD) != 0;
	bool taken = p.level.w == 0;
	if (!taken && (news.flags >> NUMBER_SHIFT) != (p.now.flags >> NUMBER_SHIFT)) {
		taken = held || was_held || zone != ((p.now.flags >> ZONE_SHIFT) & (ZONES - 1)) || clocks[zone].x - news.tick >= 0;
	}
	if (taken) {
		p.now = news;
	}
	held = (p.now.flags & HELD) != 0;

	// Where the packets have them: whole ticks in whole micrometres, and the part of a tick there is.
	ivec4 clock = clocks[(p.now.flags >> ZONE_SHIFT) & (ZONES - 1)];
	vec3 target = vec3(p.now.metres - anchor.xyz) + vec3(p.now.micrometres + (clock.x - p.now.tick) * p.now.step) * 1e-6 + vec3(p.now.step) * intBitsToFloat(clock.y) * 1e-6;
	vec3 going = vec3(p.now.step) * intBitsToFloat(clock.z) * 1e-6;

	vec3 before = p.drawn.xyz - vec3(moved.xyz);
	bool anew = p.level.w == 0;
	vec3 apart = before - (target - going * seconds);
	// A clock that starts again, or stood, moves everybody as a late packet does one.
	bool leapt = !held && length(apart - p.off.xyz) > CLOCK_LEAP_METRES;
	if (!anew && (taken && !(held && was_held) || leapt)) {
		p.off.xyz = apart;
		p.off_speed.xyz = p.speed.xyz - going;
		p.change.y = BLEND_SECONDS;
		anew = length(p.off.xyz) > LEAP_METRES;
		if (anew) {
			p.stepping.z = 0.0;
		}
	}
	if (anew) {
		p.off.xyz = p.off_speed.xyz = vec3(0.0);
		p.left = p.right = vec4(0.0);
		p.stepping.xy = vec2(0.0);
		p.change.y = 0.0;
		p.drawn.w = length(going.xz) > 0.1 ? atan(going.x, going.z) : intBitsToFloat(p.now.turn) + PI;
		if (p.level.w == 0) {
			p.speed.w = hash(seed * 7u + 3u);
			p.stepping.zw = vec2(0.0, (news.flags & COVERED) != 0 ? 1.0 : 0.0);
			p.off.w = length(going.xz) > 0.1 ? 1.0 : 0.0;
			p.level.xy = ivec2(-1);
			p.change.x = 1.0;
		}
	}
	if (p.change.y > seconds) {
		// The rest of a cubic is the cubic from here to the same end.
		float to = seconds / p.change.y;
		vec3 off = p.off.xyz * (1.0 - smoothstep(0.0, 1.0, to)) + p.off_speed.xyz * p.change.y * to * (1.0 - to) * (1.0 - to);
		p.off_speed.xyz = p.off.xyz * 6.0 * to * (to - 1.0) / p.change.y + p.off_speed.xyz * (1.0 - to) * (1.0 - 3.0 * to);
		p.off.xyz = off;
		p.change.y -= seconds;
	} else {
		p.off.xyz = p.off_speed.xyz = vec3(0.0);
		p.change.y = 0.0;
	}
	vec3 drawn = target + p.off.xyz;
	vec3 went = anew ? vec3(0.0) : drawn - before;
	p.speed.xyz = held && seconds > 0.0 ? mix(p.speed.xyz, went / seconds, 1.0 - exp(-seconds / 0.12)) : going + p.off_speed.xyz;
	float speed = length(p.speed.xz);

	// They face the way they go, and turn no faster than a person does.
	float heading = p.drawn.w;
	if (held) {
		float way = wrapped(intBitsToFloat(p.now.turn) + PI - heading);
		heading += way * (1.0 - exp(-seconds / 0.05));
	} else if (speed > 0.15) {
		float way = wrapped(atan(p.speed.x, p.speed.z) - heading);
		heading += clamp(way * (1.0 - exp(-seconds / 0.16)), -4.5 * seconds, 4.5 * seconds);
	}
	heading = wrapped(heading);

	float jog_to = smoothstep(strides.z * 1.55, strides.w * 0.95, speed / size);
	p.off_speed.w += clamp(jog_to - p.off_speed.w, -3.0 * seconds, 3.0 * seconds);
	float jog = p.off_speed.w;
	// A slower walk is of shorter steps, not only of fewer.
	float amount = mix(clamp(sqrt(speed / size / strides.z), 0.55, 1.12), clamp(sqrt(speed / size / strides.w), 0.8, 1.15), jog);
	float walk_to = speed > 0.12 ? amount : 0.0;
	p.off.w += clamp(walk_to - p.off.w, -4.0 * seconds, 4.0 * seconds);
	float walk = p.off.w;
	float paces = speed / (size * mix(strides.x, strides.y, jog) * amount);
	if (wrong.x == 1) {
		paces *= 1.35; // a control: feet at a pace that is not the body's
	}
	p.speed.w = fract(p.speed.w + paces * seconds);

	int stand = int(hash(seed * 7u + 4u) * 3.999);
	vec4 ankles;
	vec2 down;
	bool other_steps = false;
	for (int side = 0; side < 2; side++) {
		vec4 walks = foot_at(kind, 0, p.speed.w, side);
		vec4 jogs = foot_at(kind, 1, p.speed.w, side);
		vec4 stands = feet[(kind * POSES + stand) * 2 + side];
		vec2 ankle = mix(stands.xy, mix(walks.xy, jogs.xy, jog), walk);
		vec4 off = side == 0 ? p.left : p.right;
		vec2 had = side == 0 ? p.ankles.xy : p.ankles.zw;
		vec4 moment = jog > 0.5 ? jogs : walks;
		float stepped = p.stepping[side];
		if (anew) {
			had = ankle;
			p.drawn.w = heading;
		}
		bool planted = walk < 0.2 || moment.z > 0.5;
		if (walk > 0.3) {
			stepped = 0.0;
		} else if (stepped > 0.0) {
			// One who stands lifts one foot, and then the other, to where the pose has it.
			float was = smoothstep(0.0, 1.0, stepped);
			stepped = min(stepped + seconds / STEP_SECONDS, 1.0);
			float share = was < 1.0 ? (1.0 - smoothstep(0.0, 1.0, stepped)) / (1.0 - was) : 0.0;
			off.xzw *= share;
			off.y = 0.05 * sin(PI * stepped);
			planted = false;
			if (stepped >= 1.0) {
				stepped = 0.0;
				off.y = 0.0;
			}
		} else if (walk < 0.05 && !other_steps && p.stepping[1 - side] <= 0.0 && (length(off.xz) > TIDY_METRES || abs(off.w) > TIDY_TURN)) {
			stepped = 1e-4;
		}
		other_steps = other_steps || stepped > 0.0;
		if (planted && wrong.x != 1 && wrong.x != 2) {
			// The print does not move, so the foot goes back in the pose by as much as the body and the pose go on.
			off.xz -= went.xz + (turned(ankle, heading) - turned(had, p.drawn.w)) * size;
			off.w = wrapped(off.w - (heading - p.drawn.w));
			float far = length(off.xz) / (REACH_METRES * size);
			off.xz /= max(far, 1.0);
			off.w = clamp(off.w, -REACH_TURN, REACH_TURN);
			off.y *= exp(-seconds / 0.05);
		} else if (stepped <= 0.0) {
			float share_now = 1.0 - smoothstep(0.0, 0.95, moment.w);
			float rate = seconds * max(paces, 0.8) / 0.4;
			float before_share = 1.0 - smoothstep(0.0, 0.95, max(moment.w - rate, 0.0));
			off.xzw *= before_share > 0.0 ? clamp(share_now / before_share, 0.0, 1.0) : 0.0;
			off.y *= exp(-seconds / 0.05);
		}
		down[side] = mix(1.0, foot_at(kind, 0, p.speed.w, side).z, clamp(walk, 0.0, 1.0)) * (stepped > 0.0 ? 0.4 : 1.0);
		p.stepping[side] = stepped;
		if (side == 0) {
			p.left = off;
			ankles.xy = ankle;
		} else {
			p.right = off;
			ankles.zw = ankle;
		}
	}
	p.ankles = ankles;
	p.drawn = vec4(drawn, heading);
	p.stepping.z = clamp(p.stepping.z + (present ? seconds : -seconds) / COMES_SECONDS, 0.0, 1.0);
	p.stepping.w = clamp(p.stepping.w + ((news.flags & COVERED) != 0 ? seconds : -seconds) / COVER_SECONDS, 0.0, 1.0);
	p.level.w = present || p.stepping.z > 0.0 ? 1 : 0;

	imageStore(people_out, ivec2(who, 0), vec4(drawn + vec3(0.0, wrong.x == 5 ? 0.015 : 0.0, 0.0), size));
	imageStore(people_out, ivec2(who, 1), vec4(heading, p.speed.w, walk, jog));
	imageStore(people_out, ivec2(who, 2), vec4(turned(p.left.xz, -heading) / size, p.left.y, p.left.w).xzyw);
	imageStore(people_out, ivec2(who, 3), vec4(turned(p.right.xz, -heading) / size, p.right.y, p.right.w).xzyw);
	imageStore(people_out, ivec2(who, 4), ankles);
	imageStore(people_out, ivec2(who, 5), vec4(float(stand), hash(seed * 7u + 5u) * 6.0 + float(anchor.w & 0x3ffffff) * 1e-6 * 0.8, down));
	imageStore(people_out, ivec2(who, 6), colour_of(news.hair));
	imageStore(people_out, ivec2(who, 7), colour_of(news.clothes));
	persons[who] = p;
	if (p.level.w != 0 && p.stepping.w < 1.0) {
		atomicAdd(bins[min(int(looks_far(drawn, who, kind) * 2.0), 63)], 1u);
	}
}

// How far each level goes: to its farthest, or to where it is full.
void rank() {
	uint so_far = 0u;
	float to[LEVELS - 1];
	for (int k = 0; k < LEVELS - 1; k++) {
		to[k] = levels[k].y;
	}
	for (int bin = 0; bin < 64; bin++) {
		so_far += bins[bin];
		for (int k = 0; k < LEVELS - 1; k++) {
			if (float(so_far) > levels[k].x) {
				to[k] = min(to[k], float(bin) * 0.5);
			}
		}
		bins[bin] = 0u;
	}
	for (int k = 0; k < LEVELS - 1; k++) {
		reach[k] = ranked == 0u ? to[k] : mix(reach[k], to[k], 1.0 - exp(-eyes.w / 0.5));
	}
	ranked = 1u;
	there = 0u;
	for (int k = 0; k <= SHADES; k++) {
		counts[k] = 0u;
	}
}

void put(int row, int who, vec3 shares) {
	uint at = atomicAdd(counts[row], 1u);
	imageStore(list_out, ivec2(int(at), row), vec4(float(who), shares));
}

// In any eye's sight, with room for a person and their shade; with no eyes given, everywhere.
bool seen(vec3 root) {
	bool found = wrong.z == 0;
	for (int eye = 0; eye < wrong.z; eye++) {
		bool inside = true;
		for (int side = 0; side < 4; side++) {
			vec4 plane = planes[eye * 4 + side];
			inside = inside && dot(plane.xyz, root + vec3(0.0, 0.9, 0.0)) + plane.w > -1.3;
		}
		found = found || inside;
	}
	return found;
}

void list(int who) {
	Person p = persons[who];
	if (p.level.w == 0) {
		return;
	}
	float metres = length(p.drawn.xyz - eyes.xyz);
	int kind = (heard[who].flags >> KIND_SHIFT) & (KINDS_MOST - 1);
	float looks = looks_far(p.drawn.xyz, who, kind);
	int to = 0;
	while (to < LEVELS - 1 && looks >= reach[to] && metres >= levels[to].z) {
		to++;
	}
	if (wrong.y == 1) {
		to = who % LEVELS; // a check sees each level beside the others
	}
	if (p.level.x < 0) {
		p.level.xy = ivec2(to);
	} else if (p.change.x >= 1.0 && to != p.level.x) {
		// Not back and forth at the edge.
		int between = min(to, p.level.x);
		float over = min(looks / reach[between], metres / max(levels[between].z, 0.01));
		if (abs(to - p.level.x) > 1 || abs(over - 1.0) > 0.04) {
			p.level.y = p.level.x;
			p.level.x = to;
			p.change.x = 0.0;
		}
	}
	p.change.x = wrong.x == 4 ? 1.0 : min(p.change.x + eyes.w / LEVEL_SECONDS, 1.0);
	persons[who] = p;
	if (wrong.x == 3 && who == 0) {
		return;
	}
	atomicAdd(there, 1u);
	if (!seen(p.drawn.xyz)) {
		return;
	}
	// The shade under everybody, whoever draws their body.
	put(SHADES, who, vec3(p.stepping.z, 1.0, 1.0));
	float share = p.stepping.z * (1.0 - p.stepping.w);
	if (share <= 0.0) {
		return;
	}
	int first = kind * LEVELS;
	put(first + p.level.x, who, vec3(share, p.change.x, 1.0));
	if (p.change.x < 1.0 && p.level.y != p.level.x) {
		put(first + p.level.y, who, vec3(share, p.change.x, 0.0));
	}
}

void main() {
	int who = int(gl_GlobalInvocationID.x);
	if (stage == 1) {
		if (who == 0) {
			rank();
		}
		return;
	}
	if (who >= moved.w) {
		return;
	}
	if (stage == 0) {
		step_person(who);
	} else {
		list(who);
	}
}

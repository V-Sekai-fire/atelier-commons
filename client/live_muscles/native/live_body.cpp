/*
 * live_body.cpp
 * SPDX-License-Identifier: MIT
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 */
#include "live_body.h"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstring>

namespace live_muscles {

namespace {

constexpr int JOINTS = walk_clips::JOINTS;
const char* const PART_BODIES[JOINTS] = { "pelvis", "head_neck", "hand_l", "hand_r", "femur_l", "tibia_l", "talus_l", "toes_l",
	"femur_r", "tibia_r", "talus_r", "toes_r" };
constexpr double AFTER_GIVING_UP_SECONDS = 3.0;
constexpr double FADE_SECONDS = 0.25;

double machine_clock() {
	return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
}

// MuJoCo has x ahead, y to the left and z up; the clips and the engine have x to the left, y up and z ahead.
void to_engine(const double* from, double* to) {
	to[0] = from[1];
	to[1] = from[2];
	to[2] = from[0];
}

} // namespace

LiveBody::~LiveBody() {
	stop();
}

void LiveBody::stop() {
	{
		const std::lock_guard<std::mutex> held(lock);
		stopping = true;
	}
	wake.notify_all();
	if (thread.joinable()) {
		thread.join();
	}
	stopping = false;
}

std::string LiveBody::open(const std::vector<unsigned char>& model, const std::vector<unsigned char>& motion_bytes,
	const std::vector<unsigned char>& clip_bytes) {
	std::string error;
	if (body.model != nullptr) {
		return "the muscle body is open already";
	}
	if (mj_version() != mjVERSION_HEADER) {
		return "the MuJoCo library is not of the version this was built with";
	}
	if (!body.load(model.data(), static_cast<int>(model.size()), error)) {
		return error;
	}
	walk = walk_clips::read(clip_bytes.data(), clip_bytes.size());
	if (walk.empty()) {
		return "the walk's clips do not read";
	}
	// "MUSCLMO1", then 32-bit integers: clips, numbers a frame; a clip: a 32-byte name, 32-bit frames, and its frames.
	const size_t places = body.model->nq;
	int counts[2] = {};
	size_t at = 16;
	if (motion_bytes.size() < at || std::memcmp(motion_bytes.data(), "MUSCLMO1", 8) != 0) {
		return "the muscle body's motions do not read";
	}
	std::memcpy(counts, motion_bytes.data() + 8, 8);
	motion_of.assign(walk.size(), Motion());
	for (int index = 0; index < counts[0]; index++) {
		char name[33] = {};
		Motion motion;
		if (counts[1] != static_cast<int>(places) || motion_bytes.size() < at + 36) {
			return "the muscle body's motions do not read";
		}
		std::memcpy(name, motion_bytes.data() + at, 32);
		std::memcpy(&motion.frames, motion_bytes.data() + at + 32, 4);
		at += 36;
		const size_t numbers = motion.frames * places;
		if (motion.frames < 4 || motion_bytes.size() < at + numbers * 4) {
			return "the muscle body's motions do not read";
		}
		motion.first = motions.size();
		motions.resize(motion.first + numbers);
		std::memcpy(&motions[motion.first], motion_bytes.data() + at, numbers * 4);
		at += numbers * 4;
		for (size_t clip = 0; clip < walk.size(); clip++) {
			if (walk[clip].name == name) {
				motion_of[clip] = motion;
			}
		}
	}
	for (int part = 0; part < JOINTS; part++) {
		part_body[part] = mj_name2id(body.model, mjOBJ_BODY, PART_BODIES[part]);
		if (part_body[part] < 0) {
			return std::string("the muscle body has no ") + PART_BODIES[part];
		}
	}
	// The skeleton's own heights, standing: hips and neck over its soles.
	mjData* rest = mj_makeData(body.model);
	mj_kinematics(body.model, rest);
	double sole = 1e9;
	for (int geom = 0; geom < body.model->ngeom; geom++) {
		if (body.model->geom_type[geom] == mjGEOM_CAPSULE && body.model->geom_contype[geom] != 0) {
			const double half = body.model->geom_size[3 * geom + 1] * std::fabs(rest->geom_xmat[9 * geom + 8]);
			sole = std::min(sole, rest->geom_xpos[3 * geom + 2] - half - body.model->geom_size[3 * geom]);
		}
	}
	rest_hips = rest->xpos[3 * part_body[4] + 2] - sole;
	rest_neck = rest->xpos[3 * part_body[1] + 2] - sole;
	mj_deleteData(rest);
	place.resize(places);
	before.resize(places);
	after.resize(places);
	velocity.resize(body.model->nv);
	acceleration.resize(body.model->nv);
	left.resize(body.model->nv);
	right.resize(body.model->nv);
	return "";
}

void LiveBody::sample(int clip, double seconds, double* to) const {
	const Motion& motion = motion_of[clip];
	const int places = body.model->nq;
	const double at = std::clamp(seconds / TICK_SECONDS, 0.0, motion.frames - 1.0);
	const int first = std::min(static_cast<int>(at), motion.frames - 2);
	const double part = at - first;
	const float* a = &motions[motion.first + static_cast<size_t>(first) * places];
	const float* b = a + places;
	for (int index = 0; index < places; index++) {
		to[index] = a[index] + (static_cast<double>(b[index]) - a[index]) * part;
	}
	mju_normalize4(to + 3);
}

// Places, speeds and accelerations of the motion. Near a clip's end those of the last moment that has both sides.
void LiveBody::motion_at(int clip, double seconds) {
	const double end = (motion_of[clip].frames - 1) * TICK_SECONDS;
	const double middle = std::clamp(seconds, TICK_SECONDS, end - TICK_SECONDS);
	sample(clip, middle - TICK_SECONDS, before.data());
	sample(clip, middle, place.data());
	sample(clip, middle + TICK_SECONDS, after.data());
	mj_differentiatePos(body.model, left.data(), TICK_SECONDS, before.data(), place.data());
	mj_differentiatePos(body.model, right.data(), TICK_SECONDS, place.data(), after.data());
	for (int dof = 0; dof < body.model->nv; dof++) {
		velocity[dof] = 0.5 * (left[dof] + right[dof]);
		acceleration[dof] = (right[dof] - left[dof]) / TICK_SECONDS;
	}
	if (middle != seconds) {
		sample(clip, seconds, place.data());
	}
}

// The clips are kept in place with their turning taken out, and the motions are not: this turns the skeleton's space, in the
// engine's axes, so that its pelvis faces as the clip's hips do.
void LiveBody::face_clip(int clip, double seconds) {
	float own[JOINTS * 12];
	walk_clips::pose_at(walk[clip], static_cast<float>(seconds), own);
	const double* turn = body.motion->xmat + 9 * part_body[0];
	const double angle = std::atan2(own[2], own[8]) - std::atan2(turn[3], turn[0]);
	const double up[3] = { 0.0, 1.0, 0.0 };
	double about[4];
	mju_axisAngle2Quat(about, up, angle);
	mju_quat2Mat(facing, about);
}

void LiveBody::measure(Drawn& to, double fade) {
	for (int part = 0; part < JOINTS; part++) {
		const int which = row(part);
		double apart[3], turn[4], back[4], turned[4];
		mju_sub3(apart, body.data->xpos + 3 * which, body.motion->xpos + 3 * which);
		double engine[3];
		to_engine(apart, engine);
		mju_mulMatVec3(to.places[part], facing, engine);
		mju_scl3(to.places[part], to.places[part], fade);
		mju_negQuat(back, body.motion->xquat + 4 * which);
		mju_mulQuat(turn, body.data->xquat + 4 * which, back);
		if (turn[0] < 0) {
			mju_scl(turn, turn, -1.0, 4);
		}
		turned[0] = 1.0 - fade + turn[0] * fade;
		double axis[3];
		to_engine(turn + 1, engine);
		mju_mulMatVec3(axis, facing, engine);
		mju_scl3(turned + 1, axis, fade);
		mju_normalize4(turned);
		mju_copy4(to.turns[part], turned);
	}
}

// The figure is given the wearer's own heights: what is under the hips is scaled to their legs, what is over them to their
// trunk, and a hand's breadth between goes from one to the other.
void LiveBody::fit(double hips, double* point) const {
	constexpr double BLEND = 0.08;
	const double legs = wearer_hips > 0.0 ? wearer_hips / rest_hips : 1.0;
	const double trunk = wearer_neck > wearer_hips ? (wearer_neck - wearer_hips) / (rest_neck - rest_hips) : 1.0;
	const double over = std::clamp((point[1] - hips) / BLEND * 0.5 + 0.5, 0.0, 1.0);
	const double part = over * over * (3.0 - 2.0 * over);
	const double low = point[1] * legs, high = hips * legs + (point[1] - hips) * trunk;
	point[1] = low + part * (high - low);
	point[0] *= legs + part * (trunk - legs);
	point[2] *= legs + part * (trunk - legs);
}

void LiveBody::draw_points(const Played& played) {
	const mjModel* model = body.model;
	const mjData* data = body.data;
	std::vector<float>& to = fibres[0];
	to.resize(static_cast<size_t>(model->nu) * MUSCLE_POINTS * 4);
	double pelvis[3];
	to_engine(data->xpos + 3 * part_body[0], pelvis);
	const double hips = 0.5 * (data->xpos[3 * part_body[4] + 2] + data->xpos[3 * part_body[8] + 2]);
	std::vector<double> path, along;
	for (int muscle = 0; muscle < model->nu; muscle++) {
		const int tendon = model->actuator_trnid[2 * muscle];
		path.clear();
		along.assign(1, 0.0);
		for (int point = data->ten_wrapadr[tendon]; point < data->ten_wrapadr[tendon] + data->ten_wrapnum[tendon]; point++) {
			if (data->wrap_obj[point] == -2) {
				continue;
			}
			const double* here = data->wrap_xpos + 3 * point;
			if (!path.empty()) {
				along.push_back(along.back() + mju_dist3(here, &path[path.size() - 3]));
			}
			path.insert(path.end(), here, here + 3);
		}
		size_t segment = 0;
		for (int step = 0; step < MUSCLE_POINTS; step++) {
			double here[3] = {}, engine[3], faced[3], world[3];
			if (along.size() > 1) {
				const double wanted = along.back() * step / (MUSCLE_POINTS - 1.0);
				while (segment + 2 < along.size() && along[segment + 1] < wanted) {
					segment++;
				}
				const double length = along[segment + 1] - along[segment];
				const double part = length > 0.0 ? (wanted - along[segment]) / length : 0.0;
				for (int axis = 0; axis < 3; axis++) {
					here[axis] = path[3 * segment + axis] + part * (path[3 * segment + 3 + axis] - path[3 * segment + axis]);
				}
			}
			to_engine(here, engine);
			engine[0] -= pelvis[0];
			engine[2] -= pelvis[2];
			fit(hips, engine);
			mju_mulMatVec3(faced, facing, engine);
			mju_mulMatVec3(world, played.space, faced);
			float* out = &to[(static_cast<size_t>(muscle) * MUSCLE_POINTS + step) * 4];
			for (int axis = 0; axis < 3; axis++) {
				out[axis] = static_cast<float>(world[axis]);
			}
			out[3] = static_cast<float>(data->act[muscle]);
		}
	}
}

void LiveBody::give_up(const std::string& why, double clock) {
	standing = false;
	resume_clock = clock + AFTER_GIVING_UP_SECONDS;
	fade_from = clock;
	faded = drawn[1];
	const std::lock_guard<std::mutex> held(lock);
	now.given_up++;
	now.message = why;
}

// What the body was off the clip before it was set down or given up dies away; the clip itself is not mixed with another.
void LiveBody::fade_out(Drawn& to, double clock) const {
	const double gone = (clock - fade_from) / FADE_SECONDS;
	if (fade_from < 0.0 || gone >= 1.0) {
		return;
	}
	const double kept = 1.0 - gone * gone * (3.0 - 2.0 * gone);
	for (int part = 0; part < JOINTS; part++) {
		mju_addToScl3(to.places[part], faded.places[part], kept);
		double old[4], turned[4];
		mju_scl(old, faded.turns[part], kept, 4);
		old[0] += 1.0 - kept;
		mju_normalize4(old);
		mju_mulQuat(turned, old, to.turns[part]);
		mju_copy4(to.turns[part], turned);
	}
}

// One tick: it gives the pose of `clock`.
void LiveBody::tick(const Played& played, double clock) {
	const bool has_motion = played.clip >= 0 && motion_of[played.clip].frames > 0;
	Drawn next;
	next.clock = clock;
	Shown shown = Shown::Nothing;
	TickReport report;
	if (has_motion) {
		motion_at(played.clip, played.seconds);
		if (standing && played.switched) {
			// The matcher's poses do not meet at a change of clip, and muscles cannot jump: the body is set on the new clip.
			standing = false;
			fade_from = clock;
			faded = drawn[1];
			set_down++;
		}
		if (simulate && clock >= resume_clock) {
			if (!standing) {
				body.restart(place.data(), velocity.data());
				standing = true;
			}
			report = body.tick(Mode::Simulated, place.data(), velocity.data(), acceleration.data());
			if (!(report.joint_error < error_mean) || !(report.joint_error_most < error_most)) {
				give_up("the simulated body left the motion; the clip is shown", clock);
			} else {
				shown = Shown::Simulated;
				face_clip(played.clip, played.seconds);
				measure(next, 1.0);
				fade_out(next, clock);
			}
		} else {
			standing = false;
		}
		if (shown != Shown::Simulated) {
			report = body.tick(Mode::Computed, place.data(), velocity.data(), acceleration.data());
			shown = Shown::ComputedOnly;
			face_clip(played.clip, played.seconds);
			measure(next, 0.0);
			fade_out(next, clock);
		}
	} else {
		standing = false;
	}
	const bool draw = show_points && has_motion;
	if (draw) {
		draw_points(played);
	}
	const double spent = report.control_seconds + report.step_seconds;
	times.push_back(spent);
	if (times.size() > 100) {
		times.erase(times.begin());
	}
	const std::lock_guard<std::mutex> held(lock);
	drawn[0] = drawn[1];
	drawn[1] = next;
	if (!has_motion) {
		drawn[0].clock = drawn[1].clock = -1.0;
	}
	if (draw) {
		std::swap(fibres[0], fibres[1]);
		fibres_new = true;
	}
	now.shown = shown;
	now.last = report;
	now.set_down = set_down;
	now.ticks++;
	now.tick_mean = 0.0;
	now.tick_most = 0.0;
	for (const double value : times) {
		now.tick_mean += value / times.size();
		now.tick_most = std::max(now.tick_most, value);
	}
	if (threaded && machine_clock() > clock) {
		now.late++;
	}
}

void LiveBody::run() {
	int over = 0;
	std::unique_lock<std::mutex> held(lock);
	while (!stopping) {
		if (target_clock < 0.0 || machine_clock() - target_clock > 0.5) { // nobody asks
			next_clock = -1.0;
			wake.wait_for(held, std::chrono::milliseconds(100));
			continue;
		}
		const double clock = machine_clock();
		if (next_clock < 0.0 || clock > next_clock + 0.1) {
			next_clock = clock + TICK_SECONDS;
		}
		const double starts = next_clock - TICK_SECONDS;
		if (clock < starts) {
			wake.wait_for(held, std::chrono::duration<double>(starts - clock));
			continue;
		}
		Played played = target;
		played.switched = target_switched;
		target_switched = false;
		played.seconds += next_clock - target_clock;
		held.unlock();
		tick(played, next_clock);
		next_clock += TICK_SECONDS;
		held.lock();
		over = budget_seconds > 0.0 && times.size() >= 100 && now.tick_mean > budget_seconds ? over + 1 : 0;
		if (over > 200) {
			too_slow = true;
			now.message = "the muscle body is slower than its limit and was turned off";
			now.shown = Shown::Nothing;
			drawn[0].clock = drawn[1].clock = -1.0;
			break;
		}
	}
}

std::vector<double> LiveBody::follow(const Played& played, double clock) {
	if (played.clip < 0) { // nothing is asked for: the thread waits, and the next motion begins anew
		const std::lock_guard<std::mutex> held(lock);
		target_clock = -1.0;
		if (!threaded) {
			next_clock = -1.0;
		}
		drawn[0].clock = drawn[1].clock = -1.0;
		return {};
	}
	if (body.model == nullptr || played.clip >= static_cast<int>(walk.size())) {
		return {};
	}
	if (threaded) {
		clock = machine_clock();
		const std::lock_guard<std::mutex> held(lock);
		target = played;
		target_clock = clock;
		target_switched = target_switched || played.switched;
		if (!thread.joinable()) {
			thread = std::thread(&LiveBody::run, this);
		}
	} else {
		// A film's own clock: the ticks that are due by now, of the clip as it is now.
		if (next_clock < 0.0 || clock > next_clock + 0.1) {
			next_clock = clock;
		}
		bool switched = played.switched || target_switched;
		while (next_clock < clock + TICK_SECONDS) {
			Played due = played;
			due.switched = switched;
			due.seconds += next_clock - clock;
			switched = false;
			tick(due, next_clock);
			next_clock += TICK_SECONDS;
		}
		// A frame without a tick keeps the change of clip for the next one.
		target_switched = switched;
	}
	const walk_clips::Clip& clip = walk[played.clip];
	float own[JOINTS * 12];
	walk_clips::pose_at(clip, static_cast<float>(played.seconds), own);
	Drawn ends[2];
	double part_of_way = 0.0;
	{
		const std::lock_guard<std::mutex> held(lock);
		ends[0] = drawn[0];
		ends[1] = drawn[1];
	}
	const bool moved = ends[1].clock >= 0.0;
	if (moved) {
		if (ends[0].clock < 0.0) {
			ends[0] = ends[1];
		}
		const double gap = ends[1].clock - ends[0].clock;
		part_of_way = gap > 0.0 ? std::clamp((clock - TICK_SECONDS - ends[0].clock) / gap, 0.0, 1.0) : 1.0;
	}
	std::vector<double> out(JOINTS * 12 + 2);
	for (int part = 0; part < JOINTS; part++) {
		double turn[9], at[3], full[9], world[3];
		for (int index = 0; index < 9; index++) {
			turn[index] = own[part * 12 + index];
		}
		for (int axis = 0; axis < 3; axis++) {
			at[axis] = own[part * 12 + 9 + axis];
		}
		if (moved) {
			double mixed[4], matrix[9], turned[9];
			for (int index = 0; index < 4; index++) {
				mixed[index] = ends[0].turns[part][index] + part_of_way * (ends[1].turns[part][index] - ends[0].turns[part][index]);
			}
			mju_normalize4(mixed);
			mju_quat2Mat(matrix, mixed);
			mju_mulMatMat(turned, matrix, turn, 3, 3, 3);
			mju_copy(turn, turned, 9);
			for (int axis = 0; axis < 3; axis++) {
				at[axis] += ends[0].places[part][axis] + part_of_way * (ends[1].places[part][axis] - ends[0].places[part][axis]);
			}
		}
		mju_mulMatMat(full, played.space, turn, 3, 3, 3);
		mju_mulMatVec3(world, played.space, at);
		mju_copy(&out[part * 12], full, 9);
		for (int axis = 0; axis < 3; axis++) {
			out[part * 12 + 9 + axis] = world[axis] * played.size + played.origin[axis];
		}
	}
	out[JOINTS * 12] = clip.ankle_height * played.size;
	out[JOINTS * 12 + 1] = clip.toe_height * played.size;
	return out;
}

double LiveBody::share(double clock) const {
	const std::lock_guard<std::mutex> held(lock);
	const double gap = drawn[1].clock - drawn[0].clock;
	if (drawn[0].clock < 0.0 || gap <= 0.0) {
		return 1.0;
	}
	return std::clamp(((threaded ? machine_clock() : clock) - TICK_SECONDS - drawn[0].clock) / gap, 0.0, 1.0);
}

std::vector<float> LiveBody::points() {
	const std::lock_guard<std::mutex> held(lock);
	if (!fibres_new) {
		return {};
	}
	fibres_new = false;
	return fibres[1];
}

Status LiveBody::status() {
	const std::lock_guard<std::mutex> held(lock);
	return now;
}

std::string LiveBody::muscles() const {
	std::string out;
	for (int muscle = 0; muscle < body.model->nu; muscle++) {
		out += std::string(mj_id2name(body.model, mjOBJ_ACTUATOR, muscle)) + " " + std::to_string(body.model->actuator_gainprm[muscle * mjNGAIN + 2]) + "\n";
	}
	return out;
}

std::string LiveBody::stopped() {
	const std::lock_guard<std::mutex> held(lock);
	return too_slow ? now.message : std::string();
}

std::vector<double> LiveBody::parts_apart(int clip, double seconds) {
	float own[JOINTS * 12];
	walk_clips::pose_at(walk[clip], static_cast<float>(seconds), own);
	std::vector<double> out(JOINTS);
	for (int part = 0; part < JOINTS; part++) {
		double from_hips[3], engine[3], here[3];
		mju_sub3(from_hips, body.motion->xpos + 3 * row(part), body.motion->xpos + 3 * row(0));
		to_engine(from_hips, engine);
		mju_mulMatVec3(here, facing, engine);
		const double there[3] = { own[part * 12 + 9] - own[9], own[part * 12 + 10] - own[10], own[part * 12 + 11] - own[11] };
		out[part] = mju_dist3(here, there);
	}
	return out;
}

int LiveBody::row(int part) const {
	constexpr int LEFT_FOOT = 6, RIGHT_FOOT = 10;
	return part_body[!swap_rows ? part : part == LEFT_FOOT ? RIGHT_FOOT : part == RIGHT_FOOT ? LEFT_FOOT : part];
}

} // namespace live_muscles

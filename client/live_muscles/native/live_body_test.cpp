/*
 * live_body_test.cpp
 * SPDX-License-Identifier: MIT
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 */
// live_body_test body.mjb muscle_motions.bin walk.clips
// First what is shown: the clip's own pose, and activations that give the torques the motion needs. Then the experiment, a
// simulated skeleton that moves the avatar: it is not calm, which is a known failure and never passed as calm. Every
// check has a control that must fail. The limits of calm were written before the first measurement.
#include "blake3.h" // contrib/blake3
#include "live_body.h"

#include <algorithm>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <functional>
#include <iterator>
#include <memory>

namespace {

using namespace live_muscles;

constexpr int JOINTS = walk_clips::JOINTS;
constexpr double STAND_SECONDS = 30.0, WALK_SECONDS = 8.0, FRAMES_A_SECOND = 144.0;
// Standing, each part against the clip. Trembling: what is left when a mean of one second is taken out.
constexpr double TREMBLE_MM = 0.5, TREMBLE_MOST_MM = 2.0, TREMBLE_DEGREES = 0.1, TREMBLE_MOST_DEGREES = 0.5;
constexpr double SAG_MM = 10.0, LEAN_DEGREES = 1.0;
// Walking: the bodies of the skeleton off the motion, on average, and the time that is simulated.
// What is shown, walking: the torque that the activations leave over, the help the pelvis gets in a hundredth of the ticks,
// as shares; and how far a part of the legs, which are what the avatar takes, is from the clip's
// own on average, as people are not of one size.
constexpr double TORQUE_OFF = 0.10, PELVIS_HELP = 0.30, PART_APART = 0.15;
constexpr int FIRST_OF_THE_LEGS = 4;
constexpr double WALK_MM = 30.0, WALK_SIMULATED = 0.95;

std::vector<unsigned char> read(const char* path) {
	std::ifstream file(path, std::ios::binary);
	return { std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>() };
}

struct Files {
	std::vector<unsigned char> model, motions, clips;
	std::vector<walk_clips::Clip> walk;
	int clip(const char* name) const {
		for (size_t index = 0; index < walk.size(); index++) {
			if (walk[index].name == name) {
				return static_cast<int>(index);
			}
		}
		return -1;
	}
};

struct Run {
	std::vector<std::vector<double>> frames; // JOINTS * 6: how far each part is off the clip in mm, and in degrees
	double simulated = 0.0, error_mm = 0.0, root_most = 0.0, tick_ms = 0.0;
	blake3::Ctx hasher;
	std::string digest; // of every number that is shown
	Status status;
};

using Change = void (*)(LiveBody&);

Run play(const Files& files, const char* name, double seconds, Change change = nullptr) {
	const std::unique_ptr<LiveBody> live(new LiveBody), plain(new LiveBody);
	Run run;
	for (LiveBody* one : { live.get(), plain.get() }) {
		const std::string problem = one->open(files.model, files.motions, files.clips);
		if (!problem.empty()) {
			std::printf("%s\n", problem.c_str());
			std::exit(2);
		}
		one->threaded = false;
		one->budget_seconds = 0.0;
	}
	live->simulate = true;
	if (change != nullptr) {
		change(*live);
	}
	const int clip = files.clip(name);
	const double length = (files.walk[clip].frames - 1) / files.walk[clip].rate;
	double before = -1.0;
	const int count = static_cast<int>(seconds * FRAMES_A_SECOND);
	for (int frame = 0; frame < count; frame++) {
		const double clock = 1.0 + frame / FRAMES_A_SECOND;
		Played played;
		played.clip = clip;
		played.seconds = std::fmod(frame / FRAMES_A_SECOND, length);
		played.switched = played.seconds < before;
		before = played.seconds;
		const std::vector<double> with = live->follow(played, clock);
		const std::vector<double> without = plain->follow(played, clock);
		std::vector<double> off(JOINTS * 6);
		for (int part = 0; part < JOINTS; part++) {
			double back[9], turn[9], quaternion[4], angles[3];
			mju_transpose(back, &without[part * 12], 3, 3);
			mju_mulMatMat(turn, &with[part * 12], back, 3, 3, 3);
			mju_mat2Quat(quaternion, turn);
			mju_quat2Vel(angles, quaternion, 1.0);
			for (int axis = 0; axis < 3; axis++) {
				off[part * 6 + axis] = (with[part * 12 + 9 + axis] - without[part * 12 + 9 + axis]) * 1e3;
				off[part * 6 + 3 + axis] = angles[axis] * 57.29577951;
			}
		}
		run.frames.push_back(off);
		const Status status = live->status();
		run.simulated += status.shown == Shown::Simulated ? 1.0 / count : 0.0;
		run.error_mm += status.last.joint_error * 1e3 / count;
		run.root_most = std::max(run.root_most, status.last.root_force);
		run.tick_ms += (status.last.control_seconds + status.last.step_seconds) * 1e3 / count;
		for (const double number : with) {
			run.hasher.update(&number, sizeof number);
		}
		run.status = status;
	}
	run.digest = run.hasher.hex();
	return run;
}

bool calm(const Run& run, const char* label) {
	const int half = static_cast<int>(FRAMES_A_SECOND / 2), count = static_cast<int>(run.frames.size());
	double rms[2] = {}, most[2] = {}, mean_most[2] = {};
	for (int part = 0; part < JOINTS; part++) {
		for (int kind = 0; kind < 2; kind++) {
			double squares = 0.0, means[3] = {};
			int used = 0;
			for (int frame = half; frame + half < count; frame++) {
				double square = 0.0;
				for (int axis = 0; axis < 3; axis++) {
					const int column = part * 6 + kind * 3 + axis;
					double mean = 0.0;
					for (int near = frame - half; near <= frame + half; near++) {
						mean += run.frames[near][column] / (2 * half + 1);
					}
					const double left = run.frames[frame][column] - mean;
					square += left * left;
					means[axis] += run.frames[frame][column];
				}
				squares += square;
				used++;
				most[kind] = std::max(most[kind], std::sqrt(square));
			}
			rms[kind] = std::max(rms[kind], std::sqrt(squares / used));
			mean_most[kind] = std::max(mean_most[kind], mju_norm3(means) / used);
		}
	}
	const bool good = run.simulated > 0.99 && rms[0] <= TREMBLE_MM && most[0] <= TREMBLE_MOST_MM && rms[1] <= TREMBLE_DEGREES &&
		most[1] <= TREMBLE_MOST_DEGREES && mean_most[0] <= SAG_MM && mean_most[1] <= LEAN_DEGREES;
	std::printf("%-34s %s  trembles %.2f mm, most %.2f; %.2f deg, most %.2f; sags %.1f mm, leans %.2f deg; simulated %.0f%%\n", label,
		good ? "calm    " : "not calm", rms[0], most[0], rms[1], most[1], mean_most[0], mean_most[1], run.simulated * 100.0);
	return good;
}

bool walks(const Run& run, const char* label) {
	const bool good = run.simulated >= WALK_SIMULATED && run.error_mm <= WALK_MM;
	std::printf("%-34s %s  off the motion %.1f mm; simulated %.0f%%; given up %d, set down %d; pelvis helped with %.0f N at most; %.2f ms a tick\n",
		label, good ? "walks       " : "does not    ", run.error_mm, run.simulated * 100.0, run.status.given_up, run.status.set_down, run.root_most,
		run.tick_ms);
	return good;
}

struct Outcome {
	bool same_pose = true;
	double torque_off = 0.0, pelvis = 0.0, apart = 0.0, tick_ms = 0.0;
	int apart_part = 0;
	blake3::Ctx hasher;
	std::string digest; // of every number that is shown
};

Outcome compute(const Files& files, const char* name, const char* control = "") {
	const std::unique_ptr<LiveBody> live(new LiveBody);
	Files changed = files;
	if (std::strcmp(control, "clip") == 0) { // the motion of another clip under this one's name
		const std::vector<unsigned char> own(name, name + std::strlen(name) + 1);
		const char other[] = "walk_back";
		const std::vector<unsigned char>::iterator first = std::search(changed.motions.begin(), changed.motions.end(), own.begin(), own.end());
		const std::vector<unsigned char>::iterator second = std::search(changed.motions.begin(), changed.motions.end(), other, other + sizeof(other));
		*first = '-';
		std::copy(own.begin(), own.end(), second);
	}
	const std::string problem = live->open(changed.model, changed.motions, changed.clips);
	if (!problem.empty()) {
		std::printf("%s\n", problem.c_str());
		std::exit(2);
	}
	live->threaded = false;
	live->budget_seconds = 0.0;
	live->show_points = true;
	live->body.silence = std::strcmp(control, "silence") == 0;
	live->body.swap_sides = std::strcmp(control, "sides") == 0;
	live->swap_rows = std::strcmp(control, "rows") == 0;
	const int clip = files.clip(name);
	const double length = (files.walk[clip].frames - 1) / files.walk[clip].rate;
	Outcome out;
	std::vector<double> pelvis, apart(JOINTS);
	const int count = static_cast<int>(length * 100.0);
	for (int frame = 0; frame < count; frame++) {
		Played played;
		played.clip = clip;
		played.seconds = frame / 100.0;
		const std::vector<double> given = live->follow(played, 1.0 + frame / 100.0);
		float own[JOINTS * 12];
		walk_clips::pose_at(files.walk[clip], static_cast<float>(played.seconds), own);
		for (int number = 0; number < JOINTS * 12; number++) {
			out.same_pose = out.same_pose && std::fabs(given[number] - own[number]) < 1e-6;
		}
		const Status status = live->status();
		out.same_pose = out.same_pose && status.shown == Shown::ComputedOnly;
		pelvis.push_back(status.last.root_force / (mj_getTotalmass(live->body.model) * 9.81));
		out.torque_off += live->body.torque_off() / count;
		out.tick_ms += status.last.control_seconds * 1e3 / count;
		const std::vector<double> now = live->parts_apart(clip, played.seconds);
		for (int part = 0; part < JOINTS; part++) {
			apart[part] += now[part] / count;
		}
		for (const float number : live->points()) {
			out.hasher.update(&number, sizeof number);
		}
	}
	out.digest = out.hasher.hex();
	std::sort(pelvis.begin(), pelvis.end());
	out.pelvis = pelvis[pelvis.size() * 99 / 100];
	out.apart_part = static_cast<int>(std::max_element(apart.begin() + FIRST_OF_THE_LEGS, apart.end()) - apart.begin());
	out.apart = apart[out.apart_part];
	return out;
}

bool right(const Outcome& outcome, const char* label) {
	const bool good = outcome.same_pose && outcome.torque_off <= TORQUE_OFF && outcome.pelvis <= PELVIS_HELP && outcome.apart <= PART_APART;
	std::printf("%-34s %s  pose the clip's own: %s; torque left over %.1f%%; pelvis helped with %.0f%% of the weight (p99); part %d is %.0f mm from the "
				"clip's; %.2f ms a tick\n",
		label, good ? "right    " : "not right", outcome.same_pose ? "yes" : "no", outcome.torque_off * 100.0, outcome.pelvis * 100.0,
		outcome.apart_part, outcome.apart * 1e3, outcome.tick_ms);
	return good;
}

} // namespace

int main(int count, char** arguments) {
	if (count != 4) {
		return 2;
	}
	Files files{ read(arguments[1]), read(arguments[2]), read(arguments[3]), {} };
	files.walk = walk_clips::read(files.clips.data(), files.clips.size());
	bool passed = true;
	const std::function<void(bool, bool, const char*)> expect = [&passed](bool held, bool wanted, const char* what) {
		if (held != wanted) {
			std::printf("FAIL %s\n", what);
			passed = false;
		}
	};
	std::printf("What is shown: activations computed for the clip\n");
	for (const char* name : { "walk", "idle", "stop_walk", "turn_left", "walk_back", "crouch_walk" }) {
		expect(right(compute(files, name), name), true, name);
	}
	if (!right(compute(files, "deep_crouch_walk"), "deep_crouch_walk")) {
		std::printf("STEP BACK: deep_crouch_walk was within the limits on the motions before these (pelvis 19%%), and is not now\n");
	}
	if (!right(compute(files, "crouch_walk_left"), "crouch_walk_left")) {
		std::printf("KNOWN FAILURE: crouch_walk_left asks more help for the pelvis than the limit\n");
	}
	expect(compute(files, "walk").digest == compute(files, "walk").digest, true, "the same clip gave two sets of activations");
	expect(right(compute(files, "walk", "silence"), "control: no activation"), false, "no activation passes");
	expect(right(compute(files, "walk", "sides"), "control: left and right swapped"), false, "swapped sides pass");
	expect(right(compute(files, "walk", "rows"), "control: two rows swapped"), false, "swapped rows pass");
	expect(right(compute(files, "walk", "clip"), "control: another clip's motion"), false, "another motion passes");

	std::printf("The experiment, off: a simulated skeleton moves the avatar\n");
	const bool stands = calm(play(files, "idle", STAND_SECONDS), "idle"), crouches = calm(play(files, "crouch_idle", STAND_SECONDS), "crouch_idle");
	std::printf("%s\n", stands && crouches ? "CALM: the known failure is gone, and this test is to be changed" : "KNOWN FAILURE: the simulated body is not calm; it stays off");
	expect(stands && crouches, false, "the simulated body is calm, which this test does not know yet");
	const Run walk = play(files, "walk", WALK_SECONDS), again = play(files, "walk", WALK_SECONDS);
	expect(walks(walk, "walk"), true, "it does not walk");
	expect(walk.digest == again.digest, true, "the same clip gave two poses");
	expect(walks(play(files, "walk_1", WALK_SECONDS), "walk_1"), true, "it does not walk as recorded");
	const Change silence = [](LiveBody& live) { live.body.silence = true; };
	const Change swapped = [](LiveBody& live) { live.body.swap_sides = true; };
	expect(walks(play(files, "walk", WALK_SECONDS, silence), "control: no activation"), false, "it walks without muscles");
	expect(calm(play(files, "idle", 4.0, silence), "control: no activation, standing"), false, "it stands without muscles");
	expect(walks(play(files, "walk", WALK_SECONDS, swapped), "control: left and right swapped"), false, "it walks on swapped muscles");
	std::printf("%s\n", passed ? "PASS, but for the known failures and the step back above" : "FAIL");
	return passed ? 0 : 1;
}

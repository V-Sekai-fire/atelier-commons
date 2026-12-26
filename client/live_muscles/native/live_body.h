/*
 * live_body.h
 * SPDX-License-Identifier: MIT
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 */
#pragma once

#include "../../motion_matching/native/clips.hpp"
#include "muscle_body.h"

#include <atomic>
#include <condition_variable>
#include <mutex>
#include <thread>

// The muscle body of one person, a tick each hundredth of a second, beside the frames that are drawn. It lives in the
// space of the clip that the motion matcher plays, so that a clip shifted under the person's feet does not push it; at
// a change of clip it is set on the new one, as the poses of two clips do not meet, and what it was off dies away.
//
// What it gives the avatar is the clip's own pose, moved and turned by as much as the simulated bones are off the
// motion they follow. So the errors of putting the clip on another skeleton stay out, and when nothing is simulated
// the pose is the clip's, number for number. That difference is drawn between the last two finished ticks, one tick
// late; the clip's own part is not late.
namespace live_muscles {

constexpr double TICK_SECONDS = 0.01;
constexpr int MUSCLE_POINTS = 8; // along each muscle, evenly

struct Played { // by the matcher, in one drawn frame
	int clip = -1; // its place in walk.clips
	double seconds = 0.0;
	bool switched = false;
	double space[9] = { 1, 0, 0, 0, 1, 0, 0, 0, 1 }; // takes the clip to the world, by rows: a turn about the vertical
	double size = 1.0;
	double origin[3] = { 0, 0, 0 };
};

enum class Shown { // what the avatar and the numbers are
	Nothing,
	ComputedOnly, // the pose is the clip's; the activations are what it would take
	Simulated,
};

struct Status {
	Shown shown = Shown::Nothing;
	TickReport last;
	double tick_mean = 0.0, tick_most = 0.0; // seconds, over the last hundred ticks
	long long ticks = 0;
	long long late = 0; // ticks begun after the pose they give was wanted
	int given_up = 0; // how often the simulation was left for the clip
	int set_down = 0; // how often the body was set on a new clip
	std::string message;
};

class LiveBody {
public:
	~LiveBody();
	std::string open(const std::vector<unsigned char>& model, const std::vector<unsigned char>& motions,
		const std::vector<unsigned char>& clips);
	// The frame's clip and time, at a time of the clock; the clock of the program is the machine's, that of a film or a
	// test its own, and then the ticks are run here and now.
	std::vector<double> follow(const Played& played, double clock);
	// Each muscle's points, x y z in the world's turn from the floor under the pelvis, of the wearer's
	// size, and its activation; the tick
	// before and the last. Empty when they were given already.
	std::vector<float> points();
	double share(double clock) const; // from the tick before to the last one, for what is drawn now
	Status status();
	std::string muscles() const; // a line for each muscle: its name, and the newtons it has at most
	std::string stopped(); // why nothing runs any more, or nothing
	double neck_height() const { return rest_neck; }
	void stop();

	std::atomic<bool> threaded{ true };
	// Off, as standing is not calm enough for an avatar (live_body_test.cpp has the limits): the pose is then the clip's.
	std::atomic<bool> simulate{ false };
	std::atomic<bool> show_points{ false };
	std::atomic<double> wearer_hips{ 0.0 }; // metres over the floor, standing: the figure is drawn to these heights
	std::atomic<double> wearer_neck{ 0.0 };
	std::atomic<double> budget_seconds{ 0.0025 }; // a tick, on average; over it the body is given up. 0: any
	std::atomic<double> error_most{ 0.35 }; // metres, any body off the motion, and
	std::atomic<double> error_mean{ 0.08 }; // all of them on average: then it is given up
	std::atomic<bool> swap_rows{ false }; // a control: the left foot is taken for the right one
	MuscleBody body;
	// How far each part of the skeleton is from the clip's own in the last tick, both from their hips, in
	// metres. Two people are not of one size, but a part is nearer to its own than to another.
	std::vector<double> parts_apart(int clip, double seconds);

private:
	struct Drawn {
		double clock = -1.0;
		double places[walk_clips::JOINTS][3] = {};
		double turns[walk_clips::JOINTS][4] = {};
	};
	struct Motion {
		int frames = 0;
		size_t first = 0;
	};

	int row(int part) const;
	void run();
	void tick(const Played& played, double clock);
	void sample(int clip, double seconds, double* place) const;
	void motion_at(int clip, double seconds);
	void fade_out(Drawn& to, double clock) const;
	void face_clip(int clip, double seconds);
	void measure(Drawn& drawn, double fade);
	void fit(double hips, double* point) const;
	void draw_points(const Played& played);
	void give_up(const std::string& why, double clock);

	std::vector<walk_clips::Clip> walk;
	std::vector<Motion> motion_of; // by the clip's place in walk
	std::vector<float> motions;
	std::vector<double> place, before, after, velocity, acceleration, left, right;
	int part_body[walk_clips::JOINTS] = {};
	double rest_hips = 1.0, rest_neck = 1.5;

	mutable std::mutex lock;
	std::condition_variable wake;
	std::thread thread;
	bool stopping = false;
	bool too_slow = false;
	Played target;
	double target_clock = -1.0;
	bool target_switched = false;
	Drawn drawn[2];
	std::vector<float> fibres[2];
	bool fibres_new = false;
	Status now;

	// The thread's own.
	int set_down = 0;
	bool standing = false; // the simulated body is where it was left by the last tick
	double next_clock = -1.0;
	double resume_clock = 0.0;
	double fade_from = -1.0;
	Drawn faded;
	std::vector<double> times;
	double facing[9] = { 1, 0, 0, 0, 1, 0, 0, 0, 1 };
};

} // namespace live_muscles

/*
 * carried_cube_proof.cpp
 *
 * This source file is part of the V-Sekai fork of FoundationDB.
 *
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

// carried_cube_proof GUEST_ELF
//
// How far a carried cube is from the hand that carries it, for a minute of real time in which the hand goes straight
// on. The guest lets a held cube go 1.25 times as fast as its hand and 3 m/s at least, in the time of the guest, which
// is a 64th of a second a step. So a server that makes fewer than 51 steps a second loses a cube from a hand that
// walks. This shows it at the rates netphysd had, and holds the island authority's own steps to 5 cm.

#include "fdbserver/islandauthority/island_physics.h"
#include "fdbserver/netphys/NetphysHold.h"
#include "fdbserver/netphys/TranslatedGuest.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <fstream>
#include <iterator>
#include <memory>
#include <string>
#include <vector>

using island_authority::GuestProgram;
using island_authority::IslandPhysics;
using island_authority::STEPS_A_TICK;
using island_authority::STEPS_A_TICK_MOST;
using island_authority::WorldCommand;
using island_authority::WorldCube;
using island_authority::WorldStart;
using island_authority::WorldTick;

namespace {

constexpr double SECONDS = 60, STARTING_SECONDS = 0.5, HAND_HEIGHT = 1.2, CUBE_SIDE = 0.2;
constexpr double APART_MOST_MILLIMETRES = 50;

int failures = 0;
void check(bool p_holds, std::string const& p_what) {
	std::printf("%s  %s\n", p_holds ? "PASS" : "FAIL", p_what.c_str());
	failures += p_holds ? 0 : 1;
}

struct Guest {
	GuestProgram program;
	std::string name;
	netphys::FlowRV::NativeProgram const* translated = nullptr;
};

netphys::EntityPacket pose_at(uint32_t p_gid, double p_x, double p_y, double p_z, double p_speed = 0) {
	netphys::EntityPacket pose;
	pose.gid = p_gid;
	pose.posUm[0] = (int64_t)std::llround(p_x * 1e6);
	pose.posUm[1] = (int64_t)std::llround(p_y * 1e6);
	pose.posUm[2] = (int64_t)std::llround(p_z * 1e6);
	pose.vel[0] = netphys_velocity_code_from_um_per_tick(p_speed * 1e6 / netphys::TICK_HZ);
	return pose;
}

// The carried cubes in the air, side by side, and the rest in heaps on the floor behind them.
std::vector<WorldCommand> scene(uint32_t p_cubes, uint32_t p_carried) {
	std::vector<WorldStart> start;
	for (uint32_t gid = 1; gid <= p_cubes; gid++) {
		if (gid <= p_carried) {
			start.push_back(WorldStart{ gid, 1, pose_at(gid, (gid - 1) * CUBE_SIDE, HAND_HEIGHT, 0) });
			continue;
		}
		uint32_t at = gid - 1;
		start.push_back(
		    WorldStart{ gid, 0, pose_at(gid, -3 - (at % 4) * 0.21, 0.1 + (at / 16) * 0.21, (at / 4 % 4) * 0.21) });
	}
	return island_authority::commands_of_new_world(start);
}

bool finish(IslandPhysics& r_world) {
	IslandPhysics::Progress progress = IslandPhysics::Progress::running;
	while (progress == IslandPhysics::Progress::running) {
		progress = r_world.advance();
	}
	return progress == IslandPhysics::Progress::done;
}

struct Apart {
	bool ran = false;
	double most = 0, last = 0; // millimetres
	double after = 0; // the most, had the hand been shown as late as the cube is
	int awake_most = 0;
};

double millimetres(WorldCube const& p_cube, double p_x) {
	double x = (double)p_cube.position[0] / 1e3 - p_x * 1e3, y = (double)p_cube.position[1] / 1e3 - HAND_HEIGHT * 1e3;
	return std::sqrt(x * x + y * y + std::pow((double)p_cube.position[2] / 1e3, 2));
}

// Where the hand of a person who sets off at tick 0 is, in metres.
double walked(double p_speed, int p_tick) {
	double seconds = p_tick / 32.0;
	return seconds < STARTING_SECONDS ? p_speed * seconds * seconds / 2 / STARTING_SECONDS
	                                  : p_speed * (seconds - STARTING_SECONDS / 2);
}

// The island authority: 32 ticks a second of two steps each, the hand pushed each tick. The tick that shows a step is
// the one after the hand that the step was given (IslandMachine::take_tick). Each p_late_every'th step takes longer
// than a tick, so that the next begins a tick later and makes up for it.
Apart carried_by_the_role(Guest const& p_guest, uint32_t p_cubes, double p_speed, int p_late_every = 0) {
	Apart apart;
	std::unique_ptr<IslandPhysics> world = std::make_unique<IslandPhysics>();
	if (!world->load(p_guest.program, p_guest.name, p_guest.translated) || !finish(*world)) {
		return apart;
	}
	std::vector<WorldCommand> commands = scene(p_cubes, 1);
	int steps = STEPS_A_TICK;
	for (int tick = 0, begun = 1; tick < (int)(SECONDS * 32); tick++, begun++) {
		double hand = walked(p_speed, tick), speed = p_speed * std::min(1.0, tick / 32.0 / STARTING_SECONDS);
		if (tick > 0) {
			commands.assign(
			    1,
			    WorldCommand{ WorldCommand::Kind::hand,
			                  1,
			                  island_authority::hand_as_shown(pose_at(1, hand, HAND_HEIGHT, 0, speed), steps) });
		}
		if (!world->begin_tick(commands, steps) || !finish(*world)) {
			return apart;
		}
		steps = STEPS_A_TICK;
		if (p_late_every != 0 && begun % p_late_every == 0) { // shown a tick later than it was meant to be
			tick++;
			steps = STEPS_A_TICK_MOST;
			continue;
		}
		WorldTick state = world->result();
		apart.last = millimetres(state.cubes[0], walked(p_speed, tick + 1));
		apart.most = std::max(apart.most, apart.last);
		apart.after = std::max(apart.after, millimetres(state.cubes[0], hand));
		int awake = (int)std::count_if(
		    state.cubes.begin(), state.cubes.end(), [](WorldCube const& p_cube) { return !p_cube.asleep; });
		apart.awake_most = std::max(apart.awake_most, awake);
	}
	apart.ran = true;
	return apart;
}

struct NoTransaction {
	template <class T>
	using Result = T;
};
struct Driver final : netphys::IIoDriver {
	uint64_t now_us() override { return 0; }
	void entropy_feed(const uint8_t*, size_t) override {}
	void random_fill(uint8_t* r_buffer, size_t p_count) override { std::memset(r_buffer, 0, p_count); }
	size_t udp_poll(uint32_t*, uint16_t*, uint8_t*, size_t) override { return 0; }
	void udp_send(uint32_t, uint16_t, const uint8_t*, size_t) override {}
};

// netphysd's way: p_rate commits in a second of real time, each with p_steps steps before it, and the newest push
// before them. The cubes lie side by side along the way, and each has a hand with its own speed. They at the end, or
// none.
std::vector<netphys::CubePose> carried_by_netphysd(Guest const& p_guest,
                                                   std::vector<double> const& p_speeds,
                                                   double p_rate,
                                                   int p_steps,
                                                   double p_seconds) {
	uint32_t carried = (uint32_t)p_speeds.size();
	using Core = netphys::NetphysCore<NoTransaction>;
	Driver driver;
	std::unique_ptr<Core> core = std::make_unique<Core>(driver);
	std::vector<netphys::CubePose> poses;
	uint64_t digest = 0;
	core->setGuest("mujoco-guest", "", (uint64_t)256 * 1024 * 1024, 8000000000ull);
	if (!core->startResidentWorld(p_guest.program.program())) {
		return poses;
	}
	core->useTranslated(p_guest.translated);
	if (core->runWorldSlice(8000000000ull) != Core::WorldRun::AT_TICK) {
		return poses;
	}
	std::vector<netphys::WorldOp> world, hands;
	for (WorldCommand const& command : scene(carried, carried)) {
		bool makes = command.kind == WorldCommand::Kind::reset || command.kind == WorldCommand::Kind::place;
		(makes ? world : hands).push_back(island_authority::operation_of(command));
	}
	if (core->stepWorldTick(world, poses, digest) < 0) {
		return poses;
	}
	for (int commit = 0; commit < (int)(p_seconds * p_rate); commit++) {
		for (uint32_t gid = 1; gid <= carried; gid++) {
			double speed = p_speeds[gid - 1], x = (gid - 1) * CUBE_SIDE + speed * commit / p_rate;
			hands.push_back(island_authority::operation_of(
			    WorldCommand{ WorldCommand::Kind::hand, gid, pose_at(gid, x, HAND_HEIGHT, 0, speed) }));
		}
		for (int step = 0; step < p_steps; step++) {
			if (core->stepWorldTick(hands, poses, digest) < 0) {
				poses.clear();
				return poses;
			}
			hands.clear();
		}
	}
	return poses;
}

} // namespace

int main(int p_count, char** p_arguments) {
	if (p_count != 2) {
		std::printf("usage: carried_cube_proof GUEST_ELF\n");
		return 2;
	}
	std::ifstream file(p_arguments[1], std::ios::binary);
	std::vector<uint8_t> bytes((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
	Guest guest;
	guest.program.append(bytes.data(), bytes.size());
	guest.name = guest.program.name();
	char const* reason = "";
	guest.translated = netphys::translated_guest(guest.name, reason);
	if (guest.translated == nullptr) {
		std::printf("the guest is interpreted: %s\n", reason);
	}

	struct Rate {
		double commits;
		int steps;
	};
	for (Rate const& rate :
	     { Rate{ 64, 1 }, Rate{ 35, 1 }, Rate{ 29.4, 1 }, Rate{ 32, 2 }, Rate{ 26, 2 }, Rate{ 20, 2 } }) {
		for (double speed : { 4.0, 6.0 }) {
			std::vector<netphys::CubePose> end =
			    carried_by_netphysd(guest, { speed }, rate.commits, rate.steps, SECONDS);
			if (end.empty()) {
				check(false, "netphysd's way runs");
				continue;
			}
			double hand = speed * ((int)(SECONDS * rate.commits) - 1) / rate.commits;
			std::printf("measure: %.1f commits a second of %d steps, a hand at %.0f m/s: the cube goes %.2f m/s and is "
			            "%.3f m behind after %.0f s\n",
			            rate.commits,
			            rate.steps,
			            speed,
			            end[0].pos[0] / SECONDS,
			            hand - end[0].pos[0],
			            SECONDS);
			if (rate.commits == 35) {
				check(hand - end[0].pos[0] > 10, "control: this proof sees a cube that is left behind");
			}
		}
	}

	struct Hands {
		char const* what;
		std::vector<double> speeds;
	};
	for (Hands const& hands : { Hands{ "the first leaves the others", { -4, 0, 0 } },
	                            Hands{ "the first goes through the others", { 4, 0, 0 } },
	                            Hands{ "the others go through the first", { 0, -4, -4 } },
	                            Hands{ "all go one way", { 4, 4, 4 } } }) {
		std::vector<netphys::CubePose> end = carried_by_netphysd(guest, hands.speeds, 64, 1, 10);
		if (end.size() != 3) {
			check(false, "three hands run");
			continue;
		}
		double from[3];
		for (int index = 0; index < 3; index++) {
			from[index] = std::fabs(end[index].pos[0] - index * CUBE_SIDE - hands.speeds[index] * 639 / 64);
		}
		std::printf("measure: three cubes held side by side for 10 s, %s: %.3f, %.3f and %.3f m from their hands\n",
		            hands.what,
		            from[0],
		            from[1],
		            from[2]);
	}

	for (uint32_t cubes : { 1u, 64u }) {
		for (double speed : { 4.0, 6.0 }) {
			Apart apart = carried_by_the_role(guest, cubes, speed);
			std::printf("measure: the role, %u cubes (%d awake at most), a hand at %.0f m/s for %.0f s: the cube is at "
			            "most %.1f mm from the hand of the tick that shows it, %.1f mm at the end; %.1f mm from the "
			            "hand its step was given\n",
			            cubes,
			            apart.awake_most,
			            speed,
			            SECONDS,
			            apart.most,
			            apart.last,
			            apart.after);
			check(apart.ran && apart.most <= APART_MOST_MILLIMETRES, "the role keeps the cube at the hand");
		}
	}
	Apart late = carried_by_the_role(guest, 1, 6, 5);
	std::printf("measure: the role, each fifth step a tick late: the tick after it at most %.1f mm from the hand\n",
	            late.most);
	check(late.ran && late.most <= APART_MOST_MILLIMETRES, "a world that was late makes up for it with the next step");
	std::printf("carried_cube_proof: %s\n", failures == 0 ? "PASS" : "FAIL");
	return failures == 0 ? 0 : 1;
}

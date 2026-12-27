/*
 * tick_catch_up_proof.cpp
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

// tick_catch_up_proof GUEST_ELF
//
// netphysd's ticks (tick_catch_up.h) when they come later than 64 a second: the world keeps up with real time and a
// cube with the hand that carries it, holds last as long as they are to, a silent island owes nothing, and a ghost that
// takes the logged ticks has the same world. Each check has a control beside it that must fail.

#include "fdbserver/netphys/NetphysSilent.h"
#include "fdbserver/netphys/NetphysSnapshot.h"
#include "fdbserver/netphys/tick_catch_up.h"

#include <cmath>
#include <cstdio>
#include <fstream>
#include <iterator>
#include <memory>
#include <string>

using namespace netphys;

namespace {

constexpr char const* GUEST = "e4a431642e22a7a654865cd3057b37bf72a52bbd32566c1bb96234ca0b715bf6";

int failures = 0;
void check(bool p_holds, std::string const& p_what) {
	std::printf("%s  %s\n", p_holds ? "PASS" : "FAIL", p_what.c_str());
	failures += p_holds ? 0 : 1;
}

struct NoTransaction {
	template <class T>
	using Result = T;
};
struct Driver final : IIoDriver {
	uint64_t now_us() override { return 0; }
	void entropy_feed(const uint8_t*, size_t) override {}
	void random_fill(uint8_t* r_buffer, size_t p_count) override { std::memset(r_buffer, 0, p_count); }
	size_t udp_poll(uint32_t*, uint16_t*, uint8_t*, size_t) override { return 0; }
	void udp_send(uint32_t, uint16_t, const uint8_t*, size_t) override {}
};

struct World {
	Driver driver;
	NetphysCore<NoTransaction> core{ driver };
	HeldHands held;
	std::vector<CubePose> poses, previous;
	uint64_t digest = 0;

	bool load(std::vector<uint8_t> const& p_guest, uint32_t p_cubes) {
		std::unique_ptr<FlowRV> machine = std::make_unique<FlowRV>();
		machine->STACK_BYTES = (uint64_t)256 * 1024 * 1024;
		if (!machine->loadElf(p_guest)) {
			return false;
		}
		machine->begin(driver);
		if (machine->runSlice(driver, 8000000000ull) != FlowRV::R_TICK) {
			return false;
		}
		core.setGuest("mujoco-guest", "", (uint64_t)256 * 1024 * 1024, 8000000000ull);
		core.attachWorld(std::move(machine));
		WorldOp reset;
		reset.opcode = WORLD_RESET;
		reset.p[0] = p_cubes;
		std::vector<WorldOp> ops = { reset };
		for (uint32_t gid = 1; gid <= p_cubes; gid++) { // the first in the air, to be carried away from the others
			WorldOp place;
			place.opcode = WORLD_PLACE;
			place.gid = gid;
			place.p[0] = gid == 1 ? 0 : -2;
			place.p[1] = gid == 1 ? 1.2 : 0.1 + (gid - 2) * 0.25;
			place.p[3] = 1;
			ops.push_back(place);
		}
		return core.stepWorldTick(ops, poses, digest) >= 0;
	}
};

EntityPacket push_of(double p_x, double p_speed) {
	EntityPacket push;
	push.gid = 1;
	push.classOwner = 7;
	push.posUm[0] = (int64_t)std::llround(p_x * 1e6);
	push.posUm[1] = 1200000;
	push.vel[0] = netphys_velocity_code_from_um_per_tick(p_speed * 1e6 / TICK_HZ);
	return push;
}

struct Carried {
	bool ran = false;
	double most_behind = 0; // metres, of the ticks' ends
	uint64_t steps = 0, lost = 0;
	uint64_t frames_wrong = 0; // whose cube moves otherwise than the frame's velocity says
	std::vector<uint64_t> digests;
	std::vector<ByteString> log;
	World world;
};

// p_seconds of a hand that walks, with a commit every p_microseconds and, in every fifth, a quarter as much again. With
// p_catches_up false each tick is one step, as it was.
void carry(std::vector<uint8_t> const& p_guest,
           double p_speed,
           uint64_t p_microseconds,
           double p_seconds,
           bool p_catches_up,
           Carried& r_run) {
	World& world = r_run.world;
	if (!world.load(p_guest, 4)) {
		return;
	}
	uint64_t stepped_to = 0, now = TICK_PERIOD_US;
	int unmade = 0;
	std::vector<WorldOp> ops;
	beginHold(world.held, 1, 7, world.poses[0].pos, world.poses[0].quat);
	appendGrabOps(1, world.poses[0].pos, world.poses[0].quat, ops);
	double walked = 0;
	for (uint64_t tick = 0; (double)now < p_seconds * 1e6; tick++) {
		catch_up::Due due = catch_up::due(stepped_to, now, false, unmade);
		due.steps = p_catches_up ? due.steps : 1;
		// A person who sets off takes half a second to be at their pace.
		double seconds = (double)now / 1e6, speed = p_speed * std::min(1.0, seconds * 2);
		walked = seconds < 0.5 ? p_speed * seconds * seconds : p_speed * (seconds - 0.25);
		EntityPacket push = push_of(walked, speed);
		moveHandToPush(world.held, push);
		appendPushOps(world.held, push, ops);
		r_run.log.push_back(catch_up::log_entry(GUEST, ops, due.steps));
		catch_up::Stepped stepped =
		    catch_up::step(world.core, world.held, ops, due.steps, world.poses, world.previous, world.digest);
		if (stepped.awake < 0) {
			return;
		}
		ops.clear();
		r_run.steps += (uint64_t)due.steps;
		r_run.lost += due.lost;
		r_run.digests.push_back(world.digest);
		r_run.most_behind = std::max(r_run.most_behind, std::fabs(walked - world.poses[0].pos[0]));
		if (seconds > 1 && due.steps > 1) {
			double moved = (world.poses[0].pos[0] - world.previous[0].pos[0]) * (double)TICK_HZ;
			r_run.frames_wrong += moved > 3 * p_speed ? 1 : 0;
		}
		now += p_microseconds + (tick % 5 == 4 ? p_microseconds / 4 : 0);
	}
	r_run.ran = true;
}

size_t ghost_differs(std::vector<uint8_t> const& p_guest, Carried const& p_owner, bool p_steps_forgotten) {
	std::unique_ptr<World> ghost = std::make_unique<World>();
	if (!ghost->load(p_guest, 4)) {
		return ~(size_t)0;
	}
	size_t differs = 0;
	for (size_t tick = 0; tick < p_owner.log.size(); tick++) {
		ByteString entry = p_owner.log[tick];
		if (p_steps_forgotten) {
			entry =
			    catch_up::log_entry(GUEST, deserializeWorldOps(ByteView(entry).substr(catch_up::ENTRY_HEAD_BYTES)), 1);
		}
		catch_up::replay(ghost->core, ghost->held, GUEST, entry, ghost->poses, ghost->digest);
		differs += ghost->digest != p_owner.digests[tick] ? 1 : 0;
	}
	bool same_holds = ghost->held.size() == p_owner.world.held.size() &&
	                  ghost->held.at(1).ticksSinceRenewed == p_owner.world.held.at(1).ticksSinceRenewed;
	return differs + (same_holds ? 0 : 1);
}

void check_due() {
	uint64_t stepped_to = 0, steps = 0, lost = 0;
	int unmade = 0;
	for (uint64_t now = 28571; now <= 60000000; now += 28571) { // 35 a second
		catch_up::Due due = catch_up::due(stepped_to, now, false, unmade);
		steps += (uint64_t)due.steps;
		lost += due.lost;
	}
	check(lost == 0 && steps >= 3838 && steps <= 3840,
	      "a minute of ticks at 35 a second is 3840 steps, the parts of steps carried on: " + std::to_string(steps));

	stepped_to = 0;
	catch_up::Due due = catch_up::due(stepped_to, 100000, false, unmade); // 6.4 steps
	check(due.steps == 4 && due.lost == 2, "of 6 steps owed 4 are made, and 2 are said to be lost");
	due = catch_up::due(stepped_to, 100000 + 2 * TICK_PERIOD_US, false, unmade);
	check(due.steps == 2 && due.lost == 0, "the lost ones aren't owed again");
	due = catch_up::due(stepped_to, 100000 + 3 * TICK_PERIOD_US, false, unmade);
	unmade = due.steps; // the tick went into the commit before it
	due = catch_up::due(stepped_to, 100000 + 4 * TICK_PERIOD_US, false, unmade);
	check(due.steps == 2 && unmade == 0, "a tick that ended before its step is made up for by the next");

	// A grab 0.9 s after an island's last tick, while it slept.
	silent::IslandState state;
	state.simTicks = 10;
	check(silent::isSilent(state), "an island that sleeps is silent");
	state.pendingOps = true;
	stepped_to = 1000000;
	due = catch_up::due(stepped_to, 1900000, true, unmade);
	check(due.steps == 1 && due.lost == 0 && stepped_to == 1900000,
	      "the grab that wakes it takes one step, and nothing is lost");
	stepped_to = 1000000;
	due = catch_up::due(stepped_to, 1900000, false, unmade);
	check(due.lost > 0, "control: an island that was awake would owe that time");
}

// A ghost of another version or guest takes nothing of the log.
void check_refusal(std::vector<uint8_t> const& p_guest) {
	std::unique_ptr<World> ghost = std::make_unique<World>();
	if (!ghost->load(p_guest, 1)) {
		check(false, "the guest runs");
		return;
	}
	ByteString entry = catch_up::log_entry(GUEST, {}, 2);
	uint64_t digest = 0;
	check(catch_up::replay(ghost->core, ghost->held, "another guest", entry, ghost->poses, digest) ==
	              catch_up::REPLAY_REFUSED &&
	          digest == 0,
	      "a ghost with another guest refuses the log and steps nothing");
	check(catch_up::replay(ghost->core, ghost->held, GUEST, serializeWorldOps({}), ghost->poses, digest) ==
	              catch_up::REPLAY_REFUSED &&
	          digest == 0,
	      "and one of this version refuses a log of the version before");
	check(catch_up::replay(ghost->core, ghost->held, GUEST, entry, ghost->poses, digest) >= 0 && digest != 0,
	      "control: its own it takes");
}

void check_hold_lease(std::vector<uint8_t> const& p_guest) {
	std::unique_ptr<World> world = std::make_unique<World>();
	if (!world->load(p_guest, 1)) {
		check(false, "the guest runs");
		return;
	}
	std::vector<WorldOp> ops;
	beginHold(world->held, 1, 7, world->poses[0].pos, world->poses[0].quat);
	appendGrabOps(1, world->poses[0].pos, world->poses[0].quat, ops);
	uint64_t stepped_to = 0, now = 0;
	int unmade = 0;
	while (lapsedHolds(world->held).empty() && now < 5000000) {
		now += 33333;
		catch_up::Due due = catch_up::due(stepped_to, now, false, unmade);
		catch_up::step(world->core, world->held, ops, due.steps, world->poses, world->previous, world->digest);
		ops.clear();
	}
	check(now >= 1000000 && now <= 1070000,
	      "a hold nobody pushes lapses after its second at 30 ticks a second too: " + std::to_string(now / 1000) +
	          " ms");
}

// A cube that comes to rest in the first of a tick's steps has a new place, and sleeps.
void check_settled(std::vector<uint8_t> const& p_guest) {
	std::unique_ptr<World> world = std::make_unique<World>();
	if (!world->load(p_guest, 4)) {
		check(false, "the guest runs");
		return;
	}
	int said = 0, unsaid = 0;
	for (int tick = 0; tick < 400; tick++) {
		std::vector<CubePose> before = world->poses;
		catch_up::Stepped stepped =
		    catch_up::step(world->core, world->held, {}, 3, world->poses, world->previous, world->digest);
		bool new_and_asleep = false;
		for (size_t cube = 0; cube < before.size(); cube++) {
			bool moved = false;
			for (int axis = 0; axis < 3; axis++) {
				moved = moved || before[cube].pos[axis] != world->poses[cube].pos[axis];
			}
			new_and_asleep = new_and_asleep || (moved && (world->poses[cube].flags & 1u) != 0);
		}
		said += stepped.settled ? 1 : 0;
		unsaid += new_and_asleep && !stepped.settled ? 1 : 0;
	}
	check(unsaid == 0,
	      "no cube has a new place and sleeps without that being said (said " + std::to_string(said) + " times)");
}

} // namespace

int main(int p_count, char** p_arguments) {
	if (p_count != 2) {
		std::printf("usage: tick_catch_up_proof GUEST_ELF\n");
		return 2;
	}
	std::ifstream file(p_arguments[1], std::ios::binary);
	std::vector<uint8_t> guest((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
	check_due();
	check_refusal(guest);
	check_hold_lease(guest);
	check_settled(guest);

	for (uint64_t microseconds : { 15625, 25974, 31046, 45455 }) { // some 64, 35, 29 and 20 ticks a second
		for (double speed : { 4.0, 6.0 }) {
			std::unique_ptr<Carried> run = std::make_unique<Carried>();
			carry(guest, speed, microseconds, 60, true, *run);
			std::printf("measure: a tick each %llu us, a hand at %.0f m/s for a minute: %.1f mm from the hand at most, "
			            "%llu steps, %llu lost\n",
			            (unsigned long long)microseconds,
			            speed,
			            run->most_behind * 1000,
			            (unsigned long long)run->steps,
			            (unsigned long long)run->lost);
			check(run->ran && run->most_behind <= speed / (double)TICK_HZ && run->lost == 0 && run->frames_wrong == 0,
			      "the cube is less than one step's way from the hand, and its frames say a step's motion");
			if (speed == 6 && microseconds != 15625) {
				check(ghost_differs(guest, *run, false) == 0,
				      "a ghost of the logged ticks has the same world and holds at each");
			}
		}
	}
	std::unique_ptr<Carried> run = std::make_unique<Carried>();
	carry(guest, 4, 31046, 10, true, *run);
	check(ghost_differs(guest, *run, true) > 0, "control: a ghost that is not told of the steps is seen to differ");
	run = std::make_unique<Carried>();
	carry(guest, 4, 31046, 10, false, *run);
	check(run->most_behind > 1, "control: a step a tick is seen to leave the cube behind");
	run = std::make_unique<Carried>();
	carry(guest, 4, 100000, 10, true, *run);
	check(run->lost > 0, "a server too slow for that says how much it lost");
	std::printf("tick_catch_up_proof: %s\n", failures == 0 ? "PASS" : "FAIL");
	return failures == 0 ? 0 : 1;
}

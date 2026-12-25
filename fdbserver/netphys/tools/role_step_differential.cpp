/*
 * role_step_differential.cpp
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

// role_step_differential -- the recruited island authority steps the physics guest as netphysd does.
//
// The run of netphysd_steps.h is taken twice: by netphysd's bookkeeping and NetphysCore::stepWorldTick, and by the
// role's world commands through IslandPhysics (island_physics.h), in slices. After every island tick each cube's motion
// sample and spin, and the guest's digest, must be the same, bit for bit, whatever the size of a slice.
//
// Then the island's holder is lost, at moments that differ in what moves. A new world made from what the rows have must
// be the same world, bit for bit, each time it is made. It is not the lost one bit for bit, because the rows have no
// contacts of the solver: what is promised is that no cube jumps. The limits were written before the first run, and two
// losses are over them. They are KNOWN FAILURES, named as such with what was measured, and are not passes: a worse one
// fails, and so does one that has come within the limits and is still on the list.
//
// An island that sleeps is not stepped (IslandMachine::world_rests), so its new holder moves nothing. What a step of it
// would do is measured here in netphysd's world too, which any touch wakes.
//
// Planted, and each must be seen: one push that is a millimetre elsewhere, a tick that is left out, a guest that is not
// the one its name says, and a new holder that forgets the committed velocities.
//
//   role_step_differential <guest.elf> <sha256>
//   role_step_differential <guest.elf> <sha256> timing
//
// The second is a measurement for a quiet machine: 1, 8, 16 and 32 awake cubes in two layers, twenty seconds of the
// island each, stepped by netphysd's core and by the role in turn within each tick. A cube is kept awake by a throw at
// the velocity it has. It fails when the two worlds differ or a cube slept.
#include "fdbserver/islandauthority/island_physics.h"
#include "fdbserver/netphys/tools/netphysd_steps.h"

#include <cmath>
#include <ctime>
#include <fstream>
#include <optional>

using island_authority::GuestProgram;
using island_authority::IslandPhysics;
using island_authority::WorldCommand;
using island_authority::WorldCube;
using island_authority::WorldStart;
using island_authority::WorldTick;
using netphysd_steps::CHANGED_TICK;
using netphysd_steps::GRAB_TICK;
using netphysd_steps::HELD;
using netphysd_steps::RELEASE_TICK;
using netphysd_steps::TICKS;
using Kind = WorldCommand::Kind;

namespace {

// The most that a cube may be from where the lost holder would have had it, in the first tick of the new holder and at
// the end of a durability window, which is about when a client has stopped joining the two.
constexpr double JUMP_MOST_MILLIMETRES = 5;
constexpr double WINDOW_MOST_MILLIMETRES = 25;
constexpr uint64_t WINDOW_TICKS = 8;
struct Loss {
	uint64_t tick; // the last committed one
	const char* when;
	// Of a known failure, the most it was measured to be.
	double known_jump = 0;
	double known_window = 0;
};
constexpr Loss LOSSES[] = { { 6, "falling" },
	                        { 12, "landing" },
	                        { 30, "settling" },
	                        { 60, "one carried", 5.56, 58.96 },
	                        { 91, "one thrown", 5.36, 111.56 } };
constexpr uint64_t REST_TICK = 150;
constexpr uint32_t WOKEN = 1; // a cube at the foot of the pile

int failures = 0;
void check(bool p_holds, std::string const& p_what) {
	std::printf("%s  %s\n", p_holds ? "PASS" : "FAIL", p_what.c_str());
	failures += p_holds ? 0 : 1;
}

struct Faults {
	bool push_changed = false;
	bool tick_left_out = false;
};

std::vector<WorldTick> run_reference(std::vector<uint8_t> const& p_guest) {
	std::vector<WorldTick> ticks;
	for (netphysd_steps::Tick const& tick : netphysd_steps::run(p_guest)) {
		WorldTick state;
		state.digest = tick.digest;
		for (size_t index = 0; index < tick.frames.size(); index++) {
			netphys::EntityPacket const& frame = tick.frames[index];
			WorldCube cube;
			cube.gid = frame.gid;
			cube.asleep = tick.asleep[index];
			std::copy(std::begin(frame.posUm), std::end(frame.posUm), std::begin(cube.position));
			std::copy(std::begin(frame.vel), std::end(frame.vel), std::begin(cube.velocity));
			std::copy(std::begin(frame.rot), std::end(frame.rot), std::begin(cube.rotation));
			for (int axis = 0; axis < 3; axis++) {
				cube.angular_velocity[axis] = island_authority::spin_of(frame, axis);
			}
			state.cubes.push_back(cube);
		}
		ticks.push_back(state);
	}
	return ticks;
}
bool held_at(uint64_t p_tick) {
	return p_tick >= GRAB_TICK && p_tick < RELEASE_TICK;
}
// As the island frames it: a held cube carries its hand's velocity.
void carry_hand(uint64_t p_tick, WorldTick& r_state) {
	if (held_at(p_tick)) {
		netphys::EntityPacket hand = netphysd_steps::push_at(p_tick);
		std::copy(std::begin(hand.vel), std::end(hand.vel), std::begin(r_state.cubes[HELD - 1].velocity));
	}
}

struct Timing {
	uint64_t slices = 0;
	double longest_slice = 0;
	double longest_tick = 0;
	double total = 0;
	uint64_t instructions = 0;
};
double processor_seconds() {
	timespec spent = {};
	clock_gettime(CLOCK_THREAD_CPUTIME_ID, &spent);
	return (double)spent.tv_sec + (double)spent.tv_nsec / 1e9;
}
bool finish(IslandPhysics& r_world, uint64_t p_slice, Timing* r_timing = nullptr) {
	double began = processor_seconds();
	for (;;) {
		double slice_began = processor_seconds();
		IslandPhysics::Progress progress = r_world.advance(p_slice);
		if (r_timing != nullptr) {
			r_timing->slices++;
			r_timing->longest_slice = std::max(r_timing->longest_slice, processor_seconds() - slice_began);
		}
		if (progress != IslandPhysics::Progress::running) {
			if (r_timing != nullptr) {
				double took = processor_seconds() - began;
				r_timing->longest_tick = std::max(r_timing->longest_tick, took);
				r_timing->total += took;
			}
			return progress == IslandPhysics::Progress::done;
		}
	}
}

std::vector<WorldCommand> commands_at(uint64_t p_tick, std::vector<WorldCube> const& p_cubes, Faults p_faults) {
	std::vector<WorldCommand> commands;
	if (p_tick == 1) {
		std::vector<WorldStart> start;
		for (netphys::EntityPacket const& pose : netphysd_steps::scene()) {
			start.push_back(WorldStart{ pose.gid, 0, pose });
		}
		commands = island_authority::commands_of_new_world(start);
	}
	if (p_tick == GRAB_TICK) {
		WorldCommand take{ Kind::take, HELD, {} };
		std::copy(std::begin(p_cubes[HELD - 1].position), std::end(p_cubes[HELD - 1].position), take.pose.posUm);
		std::copy(std::begin(p_cubes[HELD - 1].rotation), std::end(p_cubes[HELD - 1].rotation), take.pose.rot);
		commands.push_back(take);
	}
	if (netphysd_steps::pushes_at(p_tick)) {
		commands.push_back(WorldCommand{ Kind::hand, HELD, netphysd_steps::push_at(p_tick, p_faults.push_changed) });
	}
	if (p_tick == RELEASE_TICK) {
		commands.push_back(WorldCommand{ Kind::let_go, HELD, netphysd_steps::push_at(p_tick) });
	}
	return commands;
}

std::vector<WorldTick> run_role(GuestProgram const& p_guest,
                                std::string const& p_name,
                                uint64_t p_slice,
                                Faults p_faults = {},
                                Timing* r_timing = nullptr) {
	std::vector<WorldTick> ticks;
	std::unique_ptr<IslandPhysics> world = std::make_unique<IslandPhysics>();
	if (!world->load(p_guest, p_name) || !finish(*world, p_slice == 1 ? 1000 : p_slice)) {
		return ticks;
	}
	uint64_t before = world->instructions();
	for (uint64_t tick = 1; tick <= TICKS; tick++) {
		if (p_faults.tick_left_out && tick == GRAB_TICK + 1) {
			ticks.push_back(ticks.back());
			continue;
		}
		std::vector<WorldCommand> commands =
		    commands_at(tick, ticks.empty() ? std::vector<WorldCube>() : ticks.back().cubes, p_faults);
		if (!world->begin_tick(commands) || !finish(*world, p_slice, r_timing)) {
			return ticks;
		}
		ticks.push_back(world->result());
		carry_hand(tick, ticks.back());
	}
	if (r_timing != nullptr) {
		r_timing->instructions = world->instructions() - before;
	}
	return ticks;
}

// The first tick at which two runs differ, or nothing.
std::optional<uint64_t> first_difference(std::vector<WorldTick> const& p_one, std::vector<WorldTick> const& p_other) {
	for (size_t index = 0; index < std::max(p_one.size(), p_other.size()); index++) {
		if (index >= p_one.size() || index >= p_other.size() || p_one[index].digest != p_other[index].digest ||
		    p_one[index].cubes != p_other[index].cubes) {
			return index + 1;
		}
	}
	return std::nullopt;
}

// A new holder's world from the rows of a tick, up to p_until. The holder of a cube goes on pushing to the new one.
std::vector<WorldTick> run_restored(GuestProgram const& p_guest,
                                    std::string const& p_name,
                                    WorldTick const& p_committed,
                                    uint64_t p_lost,
                                    uint64_t p_until,
                                    uint64_t p_slice,
                                    bool p_velocities_forgotten = false) {
	std::vector<WorldTick> ticks;
	std::unique_ptr<IslandPhysics> world = std::make_unique<IslandPhysics>();
	if (!world->load(p_guest, p_name) || !finish(*world, p_slice)) {
		return ticks;
	}
	std::vector<WorldStart> start;
	for (WorldCube const& cube : p_committed.cubes) {
		WorldStart row{ cube.gid, cube.gid == HELD && held_at(p_lost) ? netphysd_steps::PLAYER : 0, {} };
		std::copy(std::begin(cube.position), std::end(cube.position), row.pose.posUm);
		std::copy(std::begin(cube.rotation), std::end(cube.rotation), row.pose.rot);
		for (int axis = 0; axis < 3 && !p_velocities_forgotten; axis++) {
			row.pose.vel[axis] = cube.velocity[axis];
			island_authority::set_spin(row.pose, axis, cube.angular_velocity[axis]);
		}
		start.push_back(row);
	}
	std::vector<WorldCommand> commands = island_authority::commands_of_new_world(start);
	for (uint64_t tick = p_lost + 1; tick <= p_until; tick++) {
		std::vector<WorldCommand> sent = commands_at(tick, ticks.empty() ? p_committed.cubes : ticks.back().cubes, {});
		commands.insert(commands.end(), sent.begin(), sent.end());
		if (!world->begin_tick(commands) || !finish(*world, p_slice)) {
			return ticks;
		}
		commands.clear();
		ticks.push_back(world->result());
	}
	return ticks;
}

double furthest_apart_millimetres(WorldTick const& p_one, WorldTick const& p_other) {
	double furthest = 0;
	for (size_t index = 0; index < std::min(p_one.cubes.size(), p_other.cubes.size()); index++) {
		for (int axis = 0; axis < 3; axis++) {
			double apart = (double)(p_one.cubes[index].position[axis] - p_other.cubes[index].position[axis]);
			furthest = std::max(furthest, std::abs(apart) / 1000.0);
		}
	}
	return furthest;
}

// The scene until it sleeps, p_asleep_ticks more, and then a touch that gives one cube no motion, as netphysd's THROW
// of nothing would: the ticks from the touch on.
std::vector<WorldTick> run_woken(GuestProgram const& p_guest, std::string const& p_name, uint64_t p_asleep_ticks) {
	std::vector<WorldTick> ticks;
	std::unique_ptr<IslandPhysics> world = std::make_unique<IslandPhysics>();
	if (!world->load(p_guest, p_name) || !finish(*world, 200000)) {
		return ticks;
	}
	std::vector<WorldCube> cubes;
	for (uint64_t tick = 1; tick <= REST_TICK + p_asleep_ticks; tick++) {
		if (!world->begin_tick(commands_at(tick, cubes, {})) || !finish(*world, 200000)) {
			return ticks;
		}
		cubes = world->result().cubes;
	}
	for (uint64_t tick = 1; tick <= 64; tick++) {
		std::vector<WorldCommand> commands;
		if (tick == 1) {
			commands.push_back(WorldCommand{ Kind::move, WOKEN, {} });
		}
		if (!world->begin_tick(commands) || !finish(*world, 200000)) {
			return {};
		}
		ticks.push_back(world->result());
	}
	return ticks;
}

constexpr uint32_t TIMED_CUBES[] = { 1, 8, 16, 32 };
constexpr uint64_t TIMED_TICKS = 640;
constexpr uint64_t TIMED_FROM = 96; // the pile has fallen by then
constexpr uint64_t TOUCH_EVERY = 8; // under the 16 ticks in which a cube falls asleep

double wall_seconds() {
	timespec at = {};
	clock_gettime(CLOCK_MONOTONIC, &at);
	return (double)at.tv_sec + (double)at.tv_nsec / 1e9;
}

// NetphysCore::stepWorldTick twice a tick, as netphysd's island steps.
struct NetphysdWorld {
	netphysd_steps::Driver driver;
	netphys::NetphysCore<netphysd_steps::NoTransaction> core{ driver };
	std::vector<netphys::CubePose> poses;
	uint64_t digest = 0;

	bool load(std::vector<uint8_t> const& p_guest) {
		std::unique_ptr<netphys::FlowRV> machine = std::make_unique<netphys::FlowRV>();
		machine->STACK_BYTES = (uint64_t)256 * 1024 * 1024;
		if (!machine->loadElf(p_guest)) {
			return false;
		}
		machine->begin(driver);
		if (machine->runSlice(driver, 8000000000ull) != netphys::FlowRV::R_TICK) {
			return false;
		}
		core.setGuest("mujoco-guest", "", (uint64_t)256 * 1024 * 1024, 8000000000ull);
		core.attachWorld(std::move(machine));
		return true;
	}
	bool tick(std::vector<netphys::WorldOp> const& p_operations) {
		return core.stepWorldTick(p_operations, poses, digest) >= 0 && core.stepWorldTick({}, poses, digest) >= 0;
	}
};

double at_share(std::vector<double> p_times, double p_share) {
	std::sort(p_times.begin(), p_times.end());
	return p_times[(size_t)((double)(p_times.size() - 1) * p_share)] * 1000;
}
void print_times(uint32_t p_cubes,
                 const char* p_way,
                 std::vector<double> const& p_wall,
                 std::vector<double> const& p_processor) {
	std::printf("timing: %2u cubes, %-8s  median %6.2f ms, 95th %6.2f ms, longest %6.2f ms; of processor time %6.2f "
	            "and %6.2f ms\n",
	            p_cubes,
	            p_way,
	            at_share(p_wall, 0.5),
	            at_share(p_wall, 0.95),
	            at_share(p_wall, 1),
	            at_share(p_processor, 0.5),
	            at_share(p_processor, 0.95));
}

void time_awake(GuestProgram const& p_guest,
                std::string const& p_name,
                std::vector<uint8_t> const& p_bytes,
                uint32_t p_cubes) {
	std::unique_ptr<NetphysdWorld> netphysd = std::make_unique<NetphysdWorld>();
	std::unique_ptr<IslandPhysics> role = std::make_unique<IslandPhysics>();
	std::string const cubes = std::to_string(p_cubes) + " cubes: ";
	if (!netphysd->load(p_bytes) || !role->load(p_guest, p_name) || !finish(*role, IslandPhysics::SLICE_INSTRUCTIONS)) {
		check(false, cubes + "the guest starts");
		return;
	}
	std::vector<double> times[2][2]; // netphysd's and the role's, by the clock and of the processor
	bool alike = true;
	bool awake = true;
	uint64_t instructions = 0;
	for (uint64_t tick = 1; tick <= TIMED_TICKS && alike; tick++) {
		std::vector<WorldCommand> commands;
		if (tick == 1) {
			std::vector<WorldStart> start;
			for (netphys::EntityPacket const& pose : netphysd_steps::scene()) {
				if (pose.gid <= p_cubes) {
					start.push_back(WorldStart{ pose.gid, 0, pose });
				}
			}
			commands = island_authority::commands_of_new_world(start);
		} else if (tick % TOUCH_EVERY == 0) {
			for (WorldCube const& cube : role->result().cubes) {
				WorldCommand touch{ Kind::move, cube.gid, {} };
				for (int axis = 0; axis < 3; axis++) {
					touch.pose.vel[axis] = cube.velocity[axis];
					island_authority::set_spin(touch.pose, axis, cube.angular_velocity[axis]);
				}
				commands.push_back(touch);
			}
		}
		std::vector<netphys::WorldOp> operations;
		for (WorldCommand const& command : commands) {
			operations.push_back(island_authority::operation_of(command));
		}
		if (tick == 1) { // a new world is made in a step of its own
			alike = netphysd->core.stepWorldTick(operations, netphysd->poses, netphysd->digest) >= 0;
			operations.clear();
		}
		uint64_t before = role->instructions();
		for (int turn = 0; turn < 2; turn++) {
			int way = (int)((tick + (uint64_t)turn) % 2); // neither always has the warm cache
			double wall = wall_seconds();
			double processor = processor_seconds();
			bool stepped = way == 0 ? netphysd->tick(operations)
			                        : role->begin_tick(commands) && finish(*role, IslandPhysics::SLICE_INSTRUCTIONS);
			alike = alike && stepped;
			if (tick > TIMED_FROM) {
				times[way][0].push_back(wall_seconds() - wall);
				times[way][1].push_back(processor_seconds() - processor);
			}
		}
		alike = alike && netphysd->digest == role->result().digest;
		if (tick > TIMED_FROM) {
			instructions += role->instructions() - before;
			for (WorldCube const& cube : role->result().cubes) {
				awake = awake && !cube.asleep;
			}
		}
	}
	check(alike, cubes + "both ways make one world");
	check(awake, cubes + "every cube was awake in every timed tick");
	if (!alike) {
		return;
	}
	print_times(p_cubes, "netphysd", times[0][0], times[0][1]);
	print_times(p_cubes, "role", times[1][0], times[1][1]);
	std::printf("timing: %2u cubes, %.2f million instructions a tick\n",
	            p_cubes,
	            (double)instructions / (double)(TIMED_TICKS - TIMED_FROM) / 1e6);
}

} // namespace

int main(int p_count, char** p_arguments) {
	bool timed = p_count == 4 && std::string(p_arguments[3]) == "timing";
	if (p_count != 3 && !timed) {
		std::printf("usage: role_step_differential <guest.elf> <sha256> [timing]\n");
		return 2;
	}
	std::ifstream file(p_arguments[1], std::ios::binary);
	std::vector<uint8_t> bytes((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
	GuestProgram guest;
	guest.append(bytes.data(), bytes.size() / 3);
	guest.append(bytes.data() + bytes.size() / 3, bytes.size() - bytes.size() / 3);
	std::string name = p_arguments[2];
	if (timed) {
		for (uint32_t cubes : TIMED_CUBES) {
			time_awake(guest, name, bytes, cubes);
		}
		std::printf("role_step_differential timing: %s\n", failures == 0 ? "PASS" : "FAIL");
		return failures == 0 ? 0 : 1;
	}

	std::vector<WorldTick> reference = run_reference(bytes);
	check(reference.size() == TICKS, "netphysd's path takes every tick");
	if (reference.size() != TICKS) {
		return 1;
	}
	check(furthest_apart_millimetres(reference.front(), reference.back()) > 100, "the scene moves");

	Timing timing;
	std::vector<WorldTick> role = run_role(guest, name, IslandPhysics::SLICE_INSTRUCTIONS, {}, &timing);
	check(!first_difference(reference, role).has_value(), "the role's ticks are netphysd's, at the role's slice");
	check(!first_difference(reference, run_role(guest, name, 7919)).has_value(), "and at a slice of 7919");
	check(!first_difference(reference, run_role(guest, name, 100000000)).has_value(), "and with a step in one slice");
	std::printf("measure: %.0f instructions a tick, %.1f million a second of processor time, a tick %.2f ms (longest "
	            "%.2f), a slice of %" PRIu64 " %.2f ms (longest %.2f)\n",
	            (double)timing.instructions / (double)TICKS,
	            (double)timing.instructions / timing.total / 1e6,
	            timing.total / (double)TICKS * 1000,
	            timing.longest_tick * 1000,
	            IslandPhysics::SLICE_INSTRUCTIONS,
	            timing.total / (double)timing.slices * 1000,
	            timing.longest_slice * 1000);

	for (Loss const& loss : LOSSES) {
		WorldTick const& committed = reference[loss.tick - 1];
		uint64_t until = loss.tick + WINDOW_TICKS;
		std::vector<WorldTick> one = run_restored(guest, name, committed, loss.tick, until, 200000);
		std::vector<WorldTick> other = run_restored(guest, name, committed, loss.tick, until, 31337);
		std::string when = std::string("a holder lost at tick ") + std::to_string(loss.tick) + " (" + loss.when + "): ";
		check(one.size() == WINDOW_TICKS && !first_difference(one, other).has_value(),
		      when + "two new holders make one world of its rows");
		if (one.size() != WINDOW_TICKS) {
			continue;
		}
		double jump = furthest_apart_millimetres(one.front(), reference[loss.tick]);
		double window = furthest_apart_millimetres(one.back(), reference[until - 1]);
		std::printf("measure: from the lost world %.3f mm after one tick, %.3f mm after %" PRIu64 "\n",
		            jump,
		            window,
		            WINDOW_TICKS);
		bool within = jump <= JUMP_MOST_MILLIMETRES && window <= WINDOW_MOST_MILLIMETRES;
		if (loss.known_jump == 0) {
			check(within, when + "no cube jumps");
			continue;
		}
		std::printf("KNOWN FAILURE  %sa cube jumps, over the limits of %.0f mm and %.0f mm\n",
		            when.c_str(),
		            JUMP_MOST_MILLIMETRES,
		            WINDOW_MOST_MILLIMETRES);
		check(!within && jump <= loss.known_jump && window <= loss.known_window,
		      when + "it is still a known failure, and no worse");
	}

	WorldTick const& at_rest = reference[REST_TICK - 1];
	bool all_asleep = true;
	for (WorldCube const& cube : at_rest.cubes) {
		all_asleep = all_asleep && cube.asleep;
	}
	check(all_asleep, "the pile sleeps");
	std::vector<WorldTick> touched = run_woken(guest, name, 0);
	std::vector<WorldTick> touched_later = run_woken(guest, name, 40);
	check(!touched.empty() && !first_difference(touched, touched_later).has_value(),
	      "a sleeping world that was not stepped for 40 ticks is the one that was");
	if (!touched.empty()) {
		std::printf(
		    "measure: netphysd's own pile, woken by a touch that moves nothing: %.3f mm after one tick, %.3f mm "
		    "after %" PRIu64 ", %.3f mm after %zu\n",
		    furthest_apart_millimetres(touched.front(), at_rest),
		    furthest_apart_millimetres(touched[WINDOW_TICKS - 1], at_rest),
		    WINDOW_TICKS,
		    furthest_apart_millimetres(touched.back(), at_rest),
		    touched.size());
	}
	std::vector<WorldTick> restored = run_restored(guest, name, at_rest, REST_TICK, REST_TICK + WINDOW_TICKS, 200000);
	std::printf("measure: and a new holder's, if it were stepped: %.3f mm after one tick, %.3f mm after %" PRIu64 "\n",
	            furthest_apart_millimetres(restored.front(), at_rest),
	            furthest_apart_millimetres(restored.back(), at_rest),
	            WINDOW_TICKS);

	Loss const& falling = LOSSES[0];
	std::vector<WorldTick> forgetful =
	    run_restored(guest, name, reference[falling.tick - 1], falling.tick, falling.tick + WINDOW_TICKS, 200000, true);
	double forgotten = furthest_apart_millimetres(forgetful.front(), reference[falling.tick]);
	check(forgotten > JUMP_MOST_MILLIMETRES, "planted: a new holder that forgets the velocities is seen");
	Faults changed_push;
	changed_push.push_changed = true;
	std::optional<uint64_t> seen = first_difference(reference, run_role(guest, name, 1000000, changed_push));
	check(seen == CHANGED_TICK, "planted: a push one millimetre elsewhere is seen at its own tick");
	Faults left_out;
	left_out.tick_left_out = true;
	seen = first_difference(reference, run_role(guest, name, 1000000, left_out));
	check(seen == GRAB_TICK + 1, "planted: a tick left out is seen at that tick");
	IslandPhysics refused;
	bytes[bytes.size() / 2] ^= 1;
	GuestProgram altered;
	altered.append(bytes.data(), bytes.size());
	check(!refused.load(altered, name) && refused.instructions() == 0,
	      "planted: a guest with one bit changed never runs");
	std::string other_name = name;
	other_name[0] = other_name[0] == '0' ? '1' : '0';
	check(!refused.load(guest, other_name) && !refused.begin_tick({}),
	      "planted: a guest under another's name never runs");

	std::printf("role_step_differential: %s\n", failures == 0 ? "PASS" : "FAIL");
	return failures == 0 ? 0 : 1;
}
